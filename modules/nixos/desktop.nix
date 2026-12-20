{ pkgs, lib, ... }:
let
  # Session launcher used by the greeter. Pins Hyprland to the iGPU when the symlink exists.
  # External monitor on a port wired to the NVIDIA GPU (usually HDMI on Legions)? Then use
  #   AQ_DRM_DEVICES=/dev/dri/igpu:/dev/dri/dgpu
  # (the dGPU then stays awake while that monitor is plugged in).
  hubSession = pkgs.writeShellScriptBin "hub-session" ''
    if [ -e /dev/dri/igpu ]; then
      export AQ_DRM_DEVICES=/dev/dri/igpu
    fi
    if command -v start-hyprland >/dev/null 2>&1; then
      exec start-hyprland
    fi
    exec Hyprland
  '';
in
{
  programs.hyprland.enable = true;
  programs.hyprlock.enable = true;

  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
  };

  # Login screen: minimal TUI greeter, then Hyprland.
  services.greetd = {
    enable = true;
    useTextGreeter = true; # keeps boot messages from drawing over tuigreet
    settings.default_session = {
      user = "greeter";
      command = lib.concatStringsSep " " [
        "${pkgs.tuigreet}/bin/tuigreet"
        "--time --remember --asterisks"
        "--greeting 'legion / agent hub'"
        "--theme 'border=blue;text=gray;prompt=blue;time=magenta;action=blue;button=magenta;input=white'"
        "--cmd ${hubSession}/bin/hub-session"
      ];
    };
  };

  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1"; # Electron apps (Discord, Obsidian, VS Code...) on native Wayland
  };

  programs.thunar.enable = true;
  programs.firefox.enable = true;
  programs.dconf.enable = true;

  fonts = {
    packages = with pkgs; [
      nerd-fonts.jetbrains-mono
      inter
      noto-fonts
      noto-fonts-color-emoji
    ];
    fontconfig.defaultFonts = {
      monospace = [ "JetBrainsMono Nerd Font" ];
      sansSerif = [ "Inter" "Noto Sans" ];
      emoji = [ "Noto Color Emoji" ];
    };
  };

  environment.systemPackages = [ hubSession ];
}
