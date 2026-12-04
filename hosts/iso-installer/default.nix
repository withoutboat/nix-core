{ pkgs, modulesPath, ... }:

let
  bootstrapperLauncher = pkgs.writeShellApplication {
    name = "nixos-bootstrapper-launcher";
    runtimeInputs = [ pkgs.util-linux pkgs.coreutils ];
    text = ''
      mount_point="/run/nixos-bootstrapper"
      device=""

      # Search every matching label; do not accidentally use an internal disk.
      while IFS= read -r candidate; do
        parent="$(lsblk -ndo PKNAME "$candidate" 2>/dev/null || true)"
        if [ -n "$parent" ] &&
          [ "$(lsblk -ndo TRAN "/dev/$parent" 2>/dev/null || true)" = "usb" ]; then
          device="$candidate"
          break
        fi
      done < <(blkid -t LABEL=BOOTSTRAPPER -o device 2>/dev/null || true)

      if [ -z "$device" ]; then
        echo "BOOTSTRAPPER USB partition not found."
        echo "Expected a USB partition labelled BOOTSTRAPPER."
        exit 1
      fi

      mkdir -p "$mount_point"
      if ! mount -o ro,exec,nosuid,nodev "$device" "$mount_point"; then
        echo "Failed to mount $device."
        exit 1
      fi

      # Keep the partition mounted while the bootstrapper runs, then release it
      # so the login hook can be safely invoked again after the child exits.
      trap 'umount "$mount_point" || true' EXIT

      binary="$mount_point/bootstrapper/nixos-bootstrapper"

      if [ ! -x "$binary" ]; then
        echo "Bootstrapper binary is missing or not executable."
        echo "Expected: $binary"
        exit 1
      fi

      "$binary"
    '';
  };
in
{
  imports = [
    "${modulesPath}/profiles/installation-device.nix"
    ../../modules/yubikey.nix
  ];

  networking.hostName = "nixos-core-installer";
  networking.networkmanager.enable = true;

  services.resolved.enable = true;

  boot.supportedFilesystems = [ "exfat" ];

  environment.systemPackages = with pkgs; [
    git
    cryptsetup
    zfs
    parted
    gptfdisk
    dosfstools
    e2fsprogs
    pciutils
    bootstrapperLauncher
  ];

  users.users.greeter = {
    isSystemUser = true;
    group = "greeter";
  };
  users.groups.greeter = {};

  services.getty.autologinUser = pkgs.lib.mkForce "root";

  programs.bash.loginShellInit = ''
    if [ "$(tty)" = "/dev/tty1" ]; then
      exec nixos-bootstrapper-launcher
    fi
  '';

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
}
