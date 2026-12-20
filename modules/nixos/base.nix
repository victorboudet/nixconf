{ pkgs, lib, ... }:
{
  # ---- Nix itself --------------------------------------------------------------
  nixpkgs.config.allowUnfree = true; # NVIDIA, CUDA, Discord, Spotify, Obsidian, claude-code...

  nix = {
    settings = {
      experimental-features = [ "nix-command" "flakes" ];
      auto-optimise-store = true;
      # No `trusted-users = [ "@wheel" ]`: that is root-equivalent, and the desktop user
      # is in wheel. Builds and the caches below work without it (default: root only).
      # CUDA is unfree, so the official cache does not build it. Without these,
      # ollama-cuda & co. would be compiled locally (hours).
      substituters = [
        "https://cache.nixos.org"
        "https://nix-community.cachix.org"
        "https://cuda-maintainers.cachix.org"
      ];
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        "cuda-maintainers.cachix.org-1:0dq3bujKpuEPMCX6U4WylrUDZ9JyUG0VpVZa7CNfq5E="
      ];
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
  };

  # ---- Boot ------------------------------------------------------------------------
  boot = {
    kernelPackages = pkgs.linuxPackages_latest; # Arrow Lake + Blackwell want a recent kernel
    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 15;
        consoleMode = "max";
        # Windows is on the other NVMe with its own ESP: pick it from the
        # Legion boot menu (F12). To get a systemd-boot entry instead, see README.
        edk2-uefi-shell.enable = true;
      };
      efi.canTouchEfiVariables = true;
      timeout = 3;
    };
    plymouth.enable = true; # Lenovo logo + password prompt at boot
    consoleLogLevel = 3;
    kernelParams = [ "quiet" "splash" "udev.log_level=3" ];
  };

  zramSwap.enable = true;

  # Snapshots live on the same disk; a scrub at least detects silent corruption.
  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
    fileSystems = [ "/" ];
  };

  # ---- Base system ---------------------------------------------------------------
  networking.networkmanager.enable = true;
  networking.nftables.enable = true;
  networking.firewall.enable = true;

  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "us";

  security.sudo.wheelNeedsPassword = true;
  security.rtkit.enable = true;

  services = {
    pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
      wireplumber.enable = true;
    };
    upower.enable = true;
    power-profiles-daemon.enable = true;
    fwupd.enable = true;
    fstrim.enable = true;
    gvfs.enable = true;
    tumbler.enable = true;
    gnome.gnome-keyring.enable = true;
  };
  hardware.bluetooth.enable = true;

  # Run downloaded Linux binaries (npm/pip native deps, random tools) without patching.
  programs.nix-ld.enable = true;

  # Containers for CUDA/Python work: rootless (the docker group = root, so no docker group).
  virtualisation.docker.rootless = {
    enable = true;
    setSocketVariable = true;
    daemon.settings.features.cdi = true; # `docker run --device nvidia.com/gpu=all ...`
  };

  programs.fish.enable = true;
  programs.git.enable = true;

  environment.systemPackages = with pkgs; [
    vim wget curl git jq ripgrep fd unzip file pciutils usbutils
    btop nvtop lm_sensors
  ];
}
