# Local models on the RTX 5070 Ti.
# Not started at boot: start it from the agent panel (SUPER+A) or `agent ollama start`.
# Models unload after OLLAMA_KEEP_ALIVE, then the dGPU goes back to sleep.
#
# Reachable from the host (127.0.0.1:11434) and from the agent VMs (10.77.0.1:11434).
# The firewall only opens that port on the VM interfaces, never on Wi-Fi.
{ pkgs, lib, ... }:
{
  services.ollama = {
    enable = true;
    package = pkgs.ollama-cuda;
    host = "0.0.0.0";
    port = 11434;
    environmentVariables = {
      OLLAMA_KEEP_ALIVE = "5m";
    };
  };

  systemd.services.ollama.wantedBy = lib.mkForce [ ];
}
