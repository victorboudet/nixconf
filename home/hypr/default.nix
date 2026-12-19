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
}
