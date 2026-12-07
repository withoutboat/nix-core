{ pkgs, lib, inputs, ... }:

let
  generatedConfiguration = ./configuration.nix;
  generatedHardware = ./hardware.nix;
  hasGeneratedConfiguration = builtins.pathExists generatedConfiguration;
  hasGeneratedHardware = builtins.pathExists generatedHardware;
in
{
  imports = [
    ../../modules/greetd.nix
    ../../modules/user.nix
    ../../modules/hardware-drivers.nix
    ../../modules/networks.nix
    ../../modules/amneziawg.nix
    ../../modules/yubikey.nix
    ../../modules/vial.nix
    ../../modules/logitech.nix
    ../../modules/terminal.nix
    inputs.nix-hyprland.nixosModules.default
    ../../modules/sops.nix
    ../../modules/system.nix
  ]
  ++ lib.optional hasGeneratedConfiguration generatedConfiguration
  ++ lib.optional hasGeneratedHardware generatedHardware;

  assertions = lib.optional (hasGeneratedConfiguration && !hasGeneratedHardware) {
    assertion = false;
    message = ''
      hosts/lp-lecoo/hardware.nix is required once hosts/lp-lecoo/configuration.nix has been generated.
      Run nixos-bootstrapper again so it writes both files before using nixos-install --flake .#lp-lecoo.
    '';
  };

  networking.hostName = "lp-lecoo";
  networking.networkmanager.enable = true;

  time.timeZone = "Asia/Yekaterinburg";
  services.timesyncd.enable = true;
  i18n.defaultLocale = "en_US.UTF-8";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.efiSysMountPoint = "/efi";
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 5;
  boot.loader.systemd-boot.editor = false;

  boot.initrd = {
    systemd.enable = true;
    availableKernelModules = [ "xhci_pci" "ahci" "nvme" "usb_storage" "sd_mod" "usbhid" "hid_generic" ];
    luks.devices."cryptroot" = pkgs.lib.mkForce {
      device = "/dev/disk/by-partlabel/disk-main-luks";
      preLVM = true;
      # FIDO2 PIN and user-presence requirements are stored in the LUKS2
      # systemd-fido2 token by systemd-cryptenroll during bootstrap.
      crypttabExtraOpts = [ "fido2-device=auto" ];
    };
  };

  environment.systemPackages = with pkgs; [
    git curl home-manager
    inputs.nix-bin.packages.${pkgs.system}.scripts
  ];

  system.stateVersion = "26.11";
}
