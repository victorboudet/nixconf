{ ... }:
{
  programs.fish = {
    enable = true;
    interactiveShellInit = ''
      set -g fish_greeting
    '';
    shellAbbrs = {
      # system
      rebuild = "sudo nixos-rebuild switch --flake ~/nixconf#legion";
      rebuild-test = "sudo nixos-rebuild test --flake ~/nixconf#legion";
      update = "nix flake update --flake ~/nixconf";
      clean = "sudo nix-collect-garbage --delete-older-than 14d";
      # agents
      a = "agent";
      al = "agent ls";
      aa = "agent attach";
      # cli
      ls = "eza --icons --group-directories-first";
      ll = "eza -la --icons --git --group-directories-first";
      lt = "eza --tree --level=2 --icons";
      cat = "bat --plain";
      g = "git";
      gs = "git status -sb";
    };
  };

  programs.starship = {
    enable = true;
    enableFishIntegration = true;
    # Your existing Tokyo Night prompt, kept as-is.
    settings = builtins.fromTOML (builtins.readFile ./starship.toml);
  };

  programs.zoxide = { enable = true; enableFishIntegration = true; };
  programs.fzf = { enable = true; enableFishIntegration = true; };
}
