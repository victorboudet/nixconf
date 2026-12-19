{ inputs, lib, pkgs, palette, ... }:
let
  # Public key only. Used to SSH into the agent VMs (and into this machine).
  sshKey = lib.removeSuffix "\n" (builtins.readFile ../../keys/admin.pub);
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
    ../../modules/agents
  ];

  networking.hostName = "legion";
  time.timeZone = "Europe/Paris";

  users.users.admin = {
    isNormalUser = true;
    description = "Victor";
    extraGroups = [ "wheel" "networkmanager" "video" "render" "audio" "input" ];
    shell = pkgs.fish;
    # First login password. Change it right away with `passwd`.
    initialPassword = "changeme";
    openssh.authorizedKeys.keys = [ sshKey ];
  };

  # ---- Agent hub ------------------------------------------------------------
  # Each entry is one isolated microVM (own kernel, own disk, own login).
  # Shared with the host: only /srv/agents/<name> (mounted at /workspace in the VM).
  # They can reach the internet and Ollama on the host, and nothing else
  # (no LAN, no other VM, no other host port).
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
