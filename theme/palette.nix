# One palette for the whole system: Hyprland, hyprlock, Quickshell, kitty, and tmux in
# the agent VMs (restart a VM to pick up a change there).
# "Minimal mono" base (near-black, flat) with Tokyo Night accents.
# Change a value here, rebuild, and everything follows.
{
  colors = {
    bg = "0b0c10"; # main background (bar, terminal)
    bgAlt = "111219"; # panels, popups
    surface = "1a1b26"; # hovered / selected items
    overlay = "24283b"; # pressed / active items
    border = "292e42"; # hairlines
    muted = "565f89"; # secondary text
    subtle = "737aa2";
    fgDim = "a9b1d6";
    fg = "c0caf5"; # main text

    accent = "7aa2f7"; # tokyo blue
    accent2 = "bb9af7"; # tokyo purple
    cyan = "7dcfff";
    green = "9ece6a";
    yellow = "e0af68";
    orange = "ff9e64";
    red = "f7768e";
  };

  fonts = {
    mono = "JetBrainsMono Nerd Font";
    ui = "Inter";
    size = 11;
  };

  ui = {
    radius = 6;
    gapsIn = 3;
    gapsOut = 6;
    borderSize = 2;
    barHeight = 30;
  };
}
