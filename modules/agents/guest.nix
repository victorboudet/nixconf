# Agent hub, inside every VM.
# `agent` (name, ip, tools, ...) and `hub` (hostIP, sshKeys) come from ./default.nix.
{ lib, pkgs, agent, hub, ... }:
{
  system.stateVersion = "26.05";
  networking.hostName = agent.name;

  microvm = {
    hypervisor = "cloud-hypervisor";
    vcpu = agent.vcpu;
    mem = agent.memory;
    vsock.cid = agent.index + 100; # lets systemd know when the VM has finished booting

    interfaces = [{
      type = "tap";
      id = "vm-${agent.name}";
      inherit (agent) mac;
    }];

    shares = [
      {
        # The host's store, read-only: the VM needs no copy of its own packages.
        proto = "virtiofs";
        tag = "ro-store";
        source = "/nix/store";
        mountPoint = "/nix/.ro-store";
      }
      {
        # The ONLY host directory the agent sees.
        proto = "virtiofs";
        tag = "workspace";
        source = "/srv/agents/${agent.name}";
        mountPoint = "/workspace";
      }
    ];

    volumes = [
      {
        # Persistent: logins (~/.claude, ~/.codex), shell history, npm/pip caches.
        image = "home.img";
        mountPoint = "/home";
        size = agent.homeSize;
      }
      {
        # Persistent: SSH host key, logs.
        image = "var.img";
        mountPoint = "/var";
        size = 4096;
      }
    ];
  };

  # ---- Network: static, routed via the host ----------------------------------------------
  networking.useNetworkd = true;
  networking.useDHCP = false;
  systemd.network.networks."10-uplink" = {
    matchConfig.MACAddress = agent.mac;
    address = [ "${agent.ip}/32" ];
    routes = [
      { Destination = "${hub.hostIP}/32"; GatewayOnLink = true; }
      { Destination = "0.0.0.0/0"; Gateway = hub.hostIP; GatewayOnLink = true; }
    ];
    networkConfig.DNS = [ "1.1.1.1" "9.9.9.9" ];
  };
  networking.firewall.enable = true; # only sshd (22) is open

  # ---- Access ----------------------------------------------------------------------------
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
    hostKeys = [{ path = "/var/lib/ssh/ssh_host_ed25519_key"; type = "ed25519"; }];
  };

  users.users.agent = {
    isNormalUser = true;
    uid = 1000; # same uid as you on the host: files in /workspace stay yours
    shell = pkgs.fish;
    openssh.authorizedKeys.keys = hub.sshKeys;
  };
  # No sudo, no root login: the agent cannot change its own VM.
  security.sudo.enable = false;

  # ---- Tools -----------------------------------------------------------------------------
  programs.fish = {
    enable = true;
    interactiveShellInit = ''
      set -g fish_greeting
      if test "$PWD" = "$HOME"; and test -d /workspace
        cd /workspace
      end
    '';
  };
  programs.nix-ld.enable = true; # prebuilt binaries from npm/pip work
  programs.tmux = {
    enable = true;
    terminal = "tmux-256color";
    historyLimit = 50000;
    extraConfig = ''
      set -g mouse on
      set -g status-style "bg=#0b0c10,fg=#565f89"
      set -g status-left "#[fg=#7aa2f7,bold] ${agent.name} #[fg=#292e42]│ "
      set -g status-right "#[fg=#565f89]%H:%M "
      set -g window-status-current-style "fg=#c0caf5"
      set -g pane-active-border-style "fg=#7aa2f7"
      set -g pane-border-style "fg=#292e42"
    '';
  };

  environment.systemPackages = agent.tools ++ (with pkgs; [
    git gh curl wget jq ripgrep fd tree unzip htop
    nodejs python3 uv gcc gnumake
  ]);

  environment.variables = {
    OLLAMA_HOST = "http://${hub.hostIP}:11434"; # local models on the host GPU
    DISABLE_AUTOUPDATER = "1"; # claude-code is updated by the flake, not by itself
  };

  # The store is the host's (read-only): no nix inside the VM.
  nix.enable = false;
  documentation.enable = false;
}
