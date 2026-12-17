{
  description = "Vladimir's Core NixOS Ecosystem Configuration";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    nix-bin = {
      url = "github:withoutboat/nix-bin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-hyprland = {
      url = "github:withoutboat/nix-hyprland";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-neovim = {
      url = "github:withoutboat/nix-neovim";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-ks3-infra = {
      url = "github:withoutboat/nix-ks3-infra";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-home = {
      url = "github:withoutboat/nix-home";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
      inputs.sops-nix.follows = "sops-nix";
      inputs.nur.follows = "nur";
      inputs.nix-hyprland.follows = "nix-hyprland";
      inputs.nix-bin.follows = "nix-bin";
      inputs.nix-neovim.follows = "nix-neovim";
      inputs.nix-ks3-infra.follows = "nix-ks3-infra";
    };

    nur = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, nix-home, nix-hyprland, sops-nix, nur, ... }@inputs:
  let
    system = "x86_64-linux";
    pkgs = import nixpkgs {
      inherit system;
      config.allowUnfree = true;
      overlays = [ nur.overlays.default ];
    };
  in
  {
    nixosModules = {
      yubikey = import ./modules/yubikey.nix;
      wireproxy = import ./modules/wireproxy.nix;
      system = import ./modules/system.nix;
      vial = import ./modules/vial.nix;
      default = self.nixosModules.yubikey;
    };

    packages.${system}.iso-installer = (nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix"
        { nixpkgs.pkgs = pkgs; }
        ./hosts/iso-installer/default.nix
      ];
    }).config.system.build.isoImage;

    nixosConfigurations.pc-th = nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = { inherit inputs self; };
      modules = [
        { nixpkgs.pkgs = pkgs; }
        ./hosts/pc-th/default.nix
        nix-home.nixosModules.home-manager
        sops-nix.nixosModules.sops
      ];
    };

    nixosConfigurations.lp-lecoo = nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = { inherit inputs self; };
      modules = [
        { nixpkgs.pkgs = pkgs; }
        ./hosts/lp-lecoo/default.nix
        nix-home.nixosModules.home-manager
        sops-nix.nixosModules.sops
      ];
    };
  };
}
