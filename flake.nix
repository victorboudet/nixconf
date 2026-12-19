{
  description = "legion: NixOS agent hub (Hyprland + Quickshell + microVM agents)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    nixos-hardware.url = "github:NixOS/nixos-hardware";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    microvm = {
      url = "github:microvm-nix/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, ... }@inputs:
    let
      palette = import ./theme/palette.nix;
    in
    {
      nixosConfigurations.legion = nixpkgs.lib.nixosSystem {
        specialArgs = { inherit inputs palette; };
        modules = [ ./hosts/legion ];
      };
    };
}
