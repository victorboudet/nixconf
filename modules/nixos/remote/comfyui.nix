# ComfyUI on the RTX 5070 Ti, for image generation and editing from Open WebUI.
#
# Started on demand, so the dGPU sleeps the rest of the time:
#   127.0.0.1:8188  a systemd socket; the first connection starts ComfyUI
#   127.0.0.1:8189  ComfyUI itself, stopped after 15 minutes without traffic
#
# 12 GiB of VRAM are shared with Ollama. ComfyUI offloads to RAM when it has to, Ollama
# does not: if an image fails with "out of memory", unload the chat model (control page).
#
# Models are not in this repo (multi-GB, some need a licence click-through). Put them in
# /var/lib/comfyui/models/<kind>/; see README, "Images".
{ config, lib, pkgs, inputs, ... }:
let
  cfg = config.hub.comfyui;
  # A CUDA build of ComfyUI (and torch) only, not of the whole system. It is in the
  # nixos-cuda cache (base.nix), nothing is compiled locally.
  cudaPkgs = import inputs.nixpkgs {
    inherit (pkgs.stdenv.hostPlatform) system;
    config = { allowUnfree = true; cudaSupport = true; };
  };
in
{
  options.hub.comfyui = {
    port = lib.mkOption { type = lib.types.port; default = 8188; description = "Socket clients use."; };
    backendPort = lib.mkOption { type = lib.types.port; default = 8189; };
    idleStop = lib.mkOption { type = lib.types.str; default = "15min"; };
  };

  config = lib.mkIf config.hub.remote.enable {
    services.comfyui = {
      enable = true;
      package = cudaPkgs.comfyui;
      listen = [ "127.0.0.1" ];
      port = cfg.backendPort;
    };

    systemd.services.comfyui = {
      wantedBy = lib.mkForce [ ];
      unitConfig.StopWhenUnneeded = true; # stops when the proxy below exits
      # "started" only once it answers, so the first request is not refused.
      postStart = ''
        until (exec 3<>/dev/tcp/127.0.0.1/${toString cfg.backendPort}) 2>/dev/null; do sleep 1; done
      '';
      serviceConfig.TimeoutStartSec = 300;
    };

    systemd.sockets.comfyui-proxy = {
      description = "ComfyUI, started on demand";
      wantedBy = [ "sockets.target" ];
      listenStreams = [ "127.0.0.1:${toString cfg.port}" ];
    };
    systemd.services.comfyui-proxy = {
      description = "ComfyUI on-demand proxy";
      requires = [ "comfyui.service" "comfyui-proxy.socket" ];
      after = [ "comfyui.service" "comfyui-proxy.socket" ];
      serviceConfig = {
        ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd --exit-idle-time=${cfg.idleStop} 127.0.0.1:${toString cfg.backendPort}";
        DynamicUser = true;
        PrivateNetwork = false;
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
      };
    };
  };
}
