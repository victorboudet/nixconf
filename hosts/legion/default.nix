{ inputs, lib, pkgs, palette, ... }:
let
  # Public key only. It is what the agent VMs accept for `ssh agent-<name>`.
  # It is also authorized for admin here; sshd listens on Tailscale only (hub.remote).
  sshKey = lib.removeSuffix "\n" (builtins.readFile ../../keys/admin.pub);
  # Your phone's public key, for SSH over Tailscale. Optional: `git add keys/phone.pub`
  # (a flake only sees files git tracks), then rebuild.
  phoneKey = ../../keys/phone.pub;
in
{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.nixos-hardware.nixosModules.lenovo-legion-16iax10h
    inputs.home-manager.nixosModules.home-manager

    ./disko.nix
    ./hardware.nix

    ../../modules/nixos/base.nix
    ../../modules/nixos/gpu.nix
    ../../modules/nixos/desktop.nix
    ../../modules/nixos/ollama.nix
    ../../modules/nixos/snapshots.nix
    ../../modules/nixos/remote
    ../../modules/agents
  ];

  networking.hostName = "legion";
  time.timeZone = "Europe/Paris";

  users.users.admin = {
    isNormalUser = true;
    uid = 1000; # the agent VMs use the same uid, so /workspace files stay yours
    description = "Victor";
    extraGroups = [ "wheel" "networkmanager" "video" "render" "audio" "input" ];
    shell = pkgs.fish;
    # No password in this repo (it would be world-readable in /nix/store). Set it during
    # install with nixos-enter, see README, Install step 4.
    openssh.authorizedKeys.keys = [ sshKey ];
  };

  # ---- Agent hub ------------------------------------------------------------
  # Each entry is one isolated microVM (own kernel, own disk, own login).
  # Shared with the host: only /srv/agents/<name> (mounted at /workspace in the VM).
  # They can reach the internet and the Ollama gateway on the host, and nothing else
  # (no LAN, no other VM, no other host port). Inside `team`, Claude and Codex share
  # one account, so treat them as one trust domain.
  hub.agents = {
    enable = true;
    sshKeys = [ sshKey ];
    vms = {
      claude = {
        index = 10;
        description = "Claude Code, solo";
        tools = [ pkgs.claude-code ];
      };
      codex = {
        index = 11;
        description = "Codex, solo";
        tools = [ pkgs.codex ];
      };
      # Collaboration setup: both CLIs in ONE VM, same /workspace,
      # so they can hand work to each other (e.g. claude calling `codex exec`).
      team = {
        index = 12;
        description = "Claude + Codex together";
        tools = [ pkgs.claude-code pkgs.codex ];
        vcpu = 6;
        memory = 8192;
      };
    };
  };

  # ---- Phone control (Tailscale only) ---------------------------------------------
  # SSH, the control page (http://legion:8800) and Open WebUI (http://legion:8080).
  hub.remote = {
    enable = true;
    sshKeys = lib.optional (builtins.pathExists phoneKey)
      (lib.removeSuffix "\n" (builtins.readFile phoneKey));
  };

  # ---- Home (dotfiles) -------------------------------------------------------
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "hm-bak";
    extraSpecialArgs = { inherit inputs palette; };
    users.admin = import ../../home;
  };

  # Read the NixOS manual before changing this; it is NOT the NixOS version you run.
  system.stateVersion = "26.05";
}
