{ config, pkgs, lib, palette, osConfig, ... }:
let
  c = palette.colors;
  h = x: "#${x}";

  wallpaper = pkgs.writeShellApplication {
    name = "hub-wallpaper";
    runtimeInputs = with pkgs; [ swaybg findutils coreutils procps ];
    text = ''
      # Random picture from ~/Pictures/Wallpapers (only pictures you put there on purpose),
      # else a plain background.
      pkill -x swaybg || true
      pic=$(find "$HOME/Pictures/Wallpapers" -type f \
        \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \) 2>/dev/null | shuf -n 1 || true)
      if [ -n "$pic" ]; then
        swaybg -i "$pic" -m fill &
      else
        swaybg -c '${h c.bg}' &
      fi
    '';
  };

  # Your old picture.sh: a webcam shot, saved to ~/Pictures/Camera (private, kept 30 days).
  # Off by default: set `selfieAtLogin = true` just below to take one at every login,
  # or run `hub-selfie` yourself.
  # Camera shots are never used as wallpapers.
  selfie = pkgs.writeShellApplication {
    name = "hub-selfie";
    runtimeInputs = with pkgs; [ mpv coreutils findutils ];
    text = ''
      cam=/dev/v4l/by-id/usb-8SSC21Q29968V1SR54N601S_Integrated_Camera_01.00.00-video-index0
      out="$HOME/Pictures/Camera"
      [ -e "$cam" ] || { echo "hub-selfie: no camera at $cam" >&2; exit 0; }
      install -d -m 0700 "$out"
      dir=$(mktemp -d)
      trap 'rm -rf "$dir"' EXIT
      (cd "$dir" && timeout 15 mpv "av://v4l2:$cam" --vo=image --frames=5 --really-quiet) || true
      if [ -f "$dir/00000005.jpg" ]; then
        install -m 0600 "$dir/00000005.jpg" "$out/$(date '+%F_%H-%M-%S').jpg"
      fi
      find "$out" -maxdepth 1 -type f -name '*.jpg' -mtime +30 -delete
    '';
  };
  selfieAtLogin = false;

  screenshot = pkgs.writeShellApplication {
    name = "hub-screenshot";
    runtimeInputs = with pkgs; [ grim slurp wl-clipboard libnotify coreutils ];
    text = ''
      dir="$HOME/Pictures/Screenshots"; mkdir -p "$dir"
      file="$dir/$(date '+%F_%H-%M-%S.%3N').png"
      if [ "''${1:-region}" = "full" ]; then
        grim "$file"
      else
        geometry=$(slurp) || exit 0   # Esc in slurp = cancelled, take nothing
        [ -n "$geometry" ] || exit 0
        grim -g "$geometry" "$file"
      fi
      wl-copy < "$file"
      notify-send -a screenshot "Screenshot" "Copied, saved to $file"
    '';
  };

  # SUPER+SHIFT+L: lock like SUPER+L, but stay awake (no idle suspend; lid and suspend key
  # ignored) until you unlock. To leave the laptop running for the phone, even on battery.
  # Uses hub-awake (modules/nixos/remote); if it was already on, unlocking leaves it on.
  lockAwake = pkgs.writeShellApplication {
    name = "hub-lock-awake";
    runtimeInputs = with pkgs; [ systemd procps libnotify ];
    text = ''
      was_on=0
      if systemctl is-active --quiet hub-awake.service; then was_on=1; fi
      if ! systemctl start hub-awake.service; then
        notify-send -u critical "Lock" "Could not block sleep; locking normally"
      fi
      pidof hyprlock >/dev/null || hyprlock -c "$HOME/.config/hypr/hyprlock-awake.conf"
      if [ "$was_on" = 0 ]; then systemctl stop hub-awake.service || true; fi
    '';
  };
in
{
  imports = [
    ./fish.nix
    ./hypr
    ./maintenance.nix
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
    wallpaper selfie screenshot lockAwake
    # cli
    eza bat fzf zoxide fastfetch
  ];

  # Palette for Quickshell (read live, see home/quickshell/Theme.qml).
  xdg.configFile."hub/palette.json".text = builtins.toJSON (c // {
    monoFont = palette.fonts.mono;
    uiFont = palette.fonts.ui;
    fontSize = palette.fonts.size;
  } // palette.ui);

  # Quickshell config comes from the store, like everything else: it follows rebuilds and
  # rollbacks, and editing or checking out the repo does not change the running shell.
  # To hack on it live:  systemctl --user stop quickshell; qs -p ~/nixconf/home/quickshell
  xdg.configFile."quickshell".source = ./quickshell;

  # Supervised, so a crash does not take the bar, launcher and notifications away.
  systemd.user.services.quickshell = {
    Unit = {
      Description = "Quickshell (bar, launcher, notifications, agent panel)";
      PartOf = [ "hyprland-session.target" ];
      After = [ "hyprland-session.target" ];
      X-Restart-Triggers = [ "${./quickshell}" ];
    };
    Service = {
      ExecStart = "${pkgs.quickshell}/bin/qs";
      Restart = "on-failure";
      RestartSec = 2;
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };

  systemd.user.services.hub-selfie = lib.mkIf selfieAtLogin {
    Unit = {
      Description = "Webcam shot at login";
      After = [ "hyprland-session.target" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${selfie}/bin/hub-selfie";
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };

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

  # Config only: the hypridle user service itself comes from NixOS (programs.hyprlock
  # enables it), so there is exactly one unit. Its PATH has hyprland, hyprlock and procps;
  # anything else is called by absolute path.
  services.hypridle = {
    enable = true;
    package = null;
    settings = {
      general = {
        lock_cmd = "pidof hyprlock || hyprlock";
        before_sleep_cmd = "loginctl lock-session";
      };
      listener = [
        { timeout = 240; on-timeout = "${pkgs.brightnessctl}/bin/brightnessctl -s set 10%"; on-resume = "${pkgs.brightnessctl}/bin/brightnessctl -r"; }
        { timeout = 300; on-timeout = "loginctl lock-session"; }
        # With hub.remote.stayAwakeOnAC: no idle suspend on AC (you may be on it from your phone).
        {
          timeout = 1200;
          on-timeout = lib.optionalString (osConfig.hub.remote.stayAwakeOnAC or false)
            "${pkgs.systemd}/bin/systemd-ac-power || " + "systemctl suspend";
        }
      ];
    };
  };

  xdg.userDirs = { enable = true; createDirectories = true; };
}
