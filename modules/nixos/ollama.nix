# Local models on the RTX 5070 Ti.
# Started at boot with hub.remote (always reachable from the phone), else on demand from
# the agent panel (SUPER+A) or `agent ollama start`. An idle daemon leaves the dGPU asleep.
# Models unload after OLLAMA_KEEP_ALIVE; the dGPU can then go back to sleep
# (the daemon itself keeps running until you stop it).
#
# Two endpoints:
#   127.0.0.1:11434  the full Ollama API, for the host only (pull, rm, create...).
#   10.77.0.1:11434  a filtering gateway for the agent VMs: list models, chat,
#                    generate, embed. Model management is refused, so a guest cannot
#                    download or delete models. Opened on the VM interfaces only.
{ config, pkgs, lib, ... }:
let
  gatewayIP = "10.77.0.1";
  port = 11434;

  # The only API routes the agents may use. Add a route here if a client needs it.
  allowed = [
    "GET /api/version"
    "GET /api/tags"
    "GET /api/ps"
    "POST /api/show"
    "POST /api/chat"
    "POST /api/generate"
    "POST /api/embed"
    "POST /api/embeddings"
    "GET /v1/models"
    "POST /v1/chat/completions"
    "POST /v1/completions"
    "POST /v1/embeddings"
  ];
  route = r:
    let
      parts = lib.splitString " " r;
      method = builtins.elemAt parts 0;
      path = builtins.elemAt parts 1;
    in ''
      location = ${path} {
        limit_except ${method} { deny all; }
        proxy_pass http://127.0.0.1:${toString port};
      }
    '';
in
{
  services.ollama = {
    enable = true;
    package = pkgs.ollama-cuda;
    host = "127.0.0.1";
    inherit port;
    environmentVariables = {
      OLLAMA_KEEP_ALIVE = "5m";
      OLLAMA_MAX_LOADED_MODELS = "1"; # 12 GiB of VRAM: one model at a time
      OLLAMA_NUM_PARALLEL = "2";
      OLLAMA_MAX_QUEUE = "16";
    };
  };

  systemd.services.ollama.wantedBy = lib.mkForce (lib.optional config.hub.remote.enable "multi-user.target");

  # battery-saver boot: no NVIDIA driver, so run the CPU build instead of a CUDA one
  # that cannot find its GPU.
  specialisation.battery-saver.configuration = {
    services.ollama.package = lib.mkForce pkgs.ollama;
  };

  # ---- Gateway for the agent VMs ---------------------------------------------------
  # 10.77.0.1 only exists while a VM's tap is up, so allow binding it before that.
  boot.kernel.sysctl."net.ipv4.ip_nonlocal_bind" = 1;

  services.nginx = {
    enable = true;
    # No recommendedProxySettings: Ollama checks the Host header on a loopback listener,
    # and proxy_pass already sends Host: 127.0.0.1:11434.
    appendHttpConfig = ''
      limit_conn_zone $binary_remote_addr zone=ollama_per_vm:1m;
    '';
    virtualHosts."ollama-gateway" = {
      listen = [{ addr = gatewayIP; inherit port; }];
      extraConfig = ''
        client_max_body_size 32m;
        limit_conn ollama_per_vm 4;
        proxy_http_version 1.1;
        proxy_buffering off;          # streamed tokens
        proxy_read_timeout 600s;
        proxy_send_timeout 600s;

        location / { return 403; }
        ${lib.concatMapStrings route allowed}
      '';
    };
  };
}
