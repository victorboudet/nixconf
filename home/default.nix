{ config, pkgs, lib, palette, ... }:
let
  c = palette.colors;
  h = x: "#${x}";

  wallpaper = pkgs.writeShellApplication {
    name = "hub-wallpaper";
    runtimeInputs = with pkgs; [ swaybg findutils coreutils procps ];
    text = ''
      # Random picture from ~/Pictures/Wallpapers or ~/Pictures/Camera, else a plain background.
      pkill -x swaybg || true
      pic=$(find "$HOME/Pictures/Wallpapers" "$HOME/Pictures/Camera" -type f \
        \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \) 2>/dev/null | shuf -n 1 || true)
      if [ -n "$pic" ]; then
        swaybg -i "$pic" -m fill &
      else
        swaybg -c '${h c.bg}' &
      fi
    '';
  };

  # Your old picture.sh: a webcam shot at login, saved to ~/Pictures/Camera.
  selfie = pkgs.writeShellApplication {
    name = "hub-selfie";
    runtimeInputs = with pkgs; [ mpv coreutils ];
    text = ''
      cam=/dev/v4l/by-id/usb-8SSC21Q29968V1SR54N601S_Integrated_Camera_01.00.00-video-index0
      [ -e "$cam" ] || exit 0
      dir=$(mktemp -d)
      mkdir -p "$HOME/Pictures/Camera"
      (cd "$dir" && mpv "av://v4l2:$cam" --vo=image --frames=5 --really-quiet) || true
      [ -f "$dir/00000005.jpg" ] && mv "$dir/00000005.jpg" "$HOME/Pictures/Camera/$(date '+%F_%H-%M-%S').jpg"
      rm -rf "$dir"
    '';
  };

  screenshot = pkgs.writeShellApplication {
    name = "hub-screenshot";
    runtimeInputs = with pkgs; [ grim slurp wl-clipboard libnotify coreutils ];
    text = ''
      dir="$HOME/Pictures/Screenshots"; mkdir -p "$dir"
      file="$dir/$(date '+%F_%H-%M-%S').png"
      if [ "''${1:-region}" = "full" ]; then grim "$file"; else grim -g "$(slurp)" "$file"; fi
      wl-copy < "$file"
      notify-send -a screenshot "Screenshot" "Copied, saved to $file"
    '';
  };
in
{
  imports = [
    ./fish.nix
    ./hypr
  ];

  home.username = "admin";
  home.homeDirectory = "/home/admin";
  home.stateVersion = "26.05";

  home.packages = with pkgs; [
    # apps
    zed-editor discord spotify obsidian mpv
    claude-code # on the host, for working on this repo; the agents live in their VMs
    # desktop plumbing
    quickshell swaybg grim slurp wl-clipboard libnotify brightnessctl playerctl pavucontrol
    networkmanagerapplet
    wallpaper selfie screenshot
    # cli
    eza bat fzf zoxide fastfetch
  ];

  # Palette for Quickshell (read live, see home/quickshell/Theme.qml).
  xdg.configFile."hub/palette.json".text = builtins.toJSON (c // {
    monoFont = palette.fonts.mono;
    uiFont = palette.fonts.ui;
    fontSize = palette.fonts.size;
  } // palette.ui);

  # Quickshell config is linked straight from this repo (not copied to the store):
  # edit ~/nixconf/home/quickshell/*.qml and the shell reloads instantly, no rebuild.
  xdg.configFile."quickshell".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixconf/home/quickshell";

  # ---- Terminal ---------------------------------------------------------------------------
  programs.kitty = {
    enable = true;
    font = { name = palette.fonts.mono; size = palette.fonts.size; };
    settings = {
      window_padding_width = 10;
      confirm_os_window_close = 0;
      enable_audio_bell = false;
      cursor_shape = "beam";
      cursor_trail = 3;
      scrollback_lines = 20000;

      foreground = h c.fg;
      background = h c.bg;
      selection_foreground = h c.bg;
      selection_background = h c.accent;
      cursor = h c.fg;
      url_color = h c.cyan;
      active_border_color = h c.accent;
      inactive_border_color = h c.border;

      color0 = h c.surface; color8 = h c.muted;
      color1 = h c.red; color9 = h c.red;
      color2 = h c.green; color10 = h c.green;
      color3 = h c.yellow; color11 = h c.yellow;
      color4 = h c.accent; color12 = h c.accent;
      color5 = h c.accent2; color13 = h c.accent2;
      color6 = h c.cyan; color14 = h c.cyan;
      color7 = h c.fgDim; color15 = h c.fg;
    };
  };

  programs.git = {
    enable = true;
    settings = {
      user.name = "Victor Boudet";
      user.email = "victor.boudet@epitech.eu";
      init.defaultBranch = "master";
      core.editor = "vim";
    };
  };

  programs.btop = {
    enable = true;
    settings = { color_theme = "tokyo-night"; theme_background = false; vim_keys = true; };
  };

  programs.direnv = { enable = true; nix-direnv.enable = true; }; # per-project dev shells

  # ---- GTK / Qt / cursor -------------------------------------------------------------------
  home.pointerCursor = {
    enable = true;
    package = pkgs.bibata-cursors;
    name = "Bibata-Modern-Classic";
    size = 24;
    gtk.enable = true;
  };

  gtk = {
    enable = true;
    theme = { name = "adw-gtk3-dark"; package = pkgs.adw-gtk3; };
    iconTheme = { name = "Papirus-Dark"; package = pkgs.papirus-icon-theme; };
    font = { name = palette.fonts.ui; size = palette.fonts.size; };
  };
  dconf.settings."org/gnome/desktop/interface".color-scheme = "prefer-dark";

  qt = {
    enable = true;
    platformTheme.name = "gtk3";
  };

  # ---- Session services -----------------------------------------------------------------------
  # Hyprland starts this target (see hypr/hyprland.lua) so these services follow the session.
  systemd.user.targets.hyprland-session.Unit = {
    Description = "Hyprland session";
    BindsTo = [ "graphical-session.target" ];
    Wants = [ "graphical-session-pre.target" ];
    After = [ "graphical-session-pre.target" ];
  };

  services.hyprpolkitagent.enable = true;

  services.hypridle = {
    enable = true;
    settings = {
      general = {
        lock_cmd = "pidof hyprlock || hyprlock";
        before_sleep_cmd = "loginctl lock-session";
      };
      listener = [
        { timeout = 240; on-timeout = "brightnessctl -s set 10%"; on-resume = "brightnessctl -r"; }
        { timeout = 300; on-timeout = "loginctl lock-session"; }
        { timeout = 1200; on-timeout = "systemctl suspend"; }
      ];
    };
  };

  xdg.userDirs = { enable = true; createDirectories = true; };
}
