{ lib, inputs, ... }:
{
  # Keep Home Manager's package set independent from the NixOS module system,
  # while resolving it from the same nixpkgs flake input.
  home-manager.useGlobalPkgs = lib.mkForce false;

  # Preserve the NUR overlay that is applied to the system package set.
  home-manager.sharedModules = [
    ({ ... }: {
      nixpkgs.overlays = [ inputs.nur.overlays.default ];
    })
  ];
}
