# Hyprland (Lua config, 0.57+) and hyprlock. The files next to this one are plain
# config files; @name@ placeholders are filled from theme/palette.nix at build time.
{ palette, lib, ... }:
let
  vars = palette.colors // {
    monoFont = palette.fonts.mono;
    uiFont = palette.fonts.ui;
  } // lib.mapAttrs (_: toString) palette.ui;
  fill = file: builtins.replaceStrings
    (map (k: "@${k}@") (builtins.attrNames vars))
    (builtins.attrValues vars)
    (builtins.readFile file);
in
{
  xdg.configFile."hypr/hyprland.lua".text = fill ./hyprland.lua;
  xdg.configFile."hypr/hyprlock.conf".text = fill ./hyprlock.conf;

  # SUPER+SHIFT+L (hub-lock-awake): same lock, but yellow/cyan instead of blue/purple
  # and a "stay awake" banner, so you can tell it from SUPER+L at a glance.
  xdg.configFile."hypr/hyprlock-awake.conf".text = fill (builtins.toFile "hyprlock-awake.conf"
    (builtins.replaceStrings
      [ "rgba(@accent@ee) rgba(@accent2@ee)" ]
      [ "rgba(@yellow@ee) rgba(@cyan@ee)" ]
      (builtins.readFile ./hyprlock.conf) + ''

        # Stay-awake banner
        label {
            monitor =
            text = ● STAY AWAKE · no sleep, lid ignored
            color = rgba(@yellow@ff)
            font_size = 14
            font_family = @monoFont@ Bold
            position = 0, -110
            halign = center
            valign = center
        }
      ''));
}
