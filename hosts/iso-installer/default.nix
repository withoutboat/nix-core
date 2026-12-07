{ pkgs, modulesPath, ... }:

let
  bootstrapperLauncher = pkgs.writeShellApplication {
    name = "nixos-bootstrapper-launcher";
    runtimeInputs = [ pkgs.util-linux pkgs.coreutils ];
    text = ''
      mount_point="/run/nixos-bootstrapper"
      device=""
      loop_device=""

      # Search every matching label; do not accidentally use an internal disk.
      while IFS= read -r candidate; do
        parent="$(lsblk -ndo PKNAME "$candidate" 2>/dev/null || true)"
        if [ -n "$parent" ] &&
          [ "$(lsblk -ndo TRAN "/dev/$parent" 2>/dev/null || true)" = "usb" ]; then
          device="$candidate"
          break
        fi
      done < <(blkid -t LABEL=BOOTSTRAP -o device 2>/dev/null || true)

      if [ -z "$device" ]; then
        echo "BOOTSTRAP USB partition not found."
        echo "Expected a USB partition labelled BOOTSTRAP."
        exit 1
      fi

      parent="$(lsblk -ndo PKNAME "$device")"
      parent_device="/dev/$parent"
      partition_name="''${device##*/}"
      start_sector="$(cat "/sys/class/block/$partition_name/start")"
      size_bytes="$(blockdev --getsize64 "$device")"
      offset_bytes=$((start_sector * 512))

      # The ISO9660 filesystem is mounted from the whole USB device. Opening
      # its partition node directly can fail with EBUSY, so expose that byte
      # range through a read-only loop device instead.
      loop_device="$(losetup --find --show --read-only \
        --offset "$offset_bytes" \
        --sizelimit "$size_bytes" \
        "$parent_device")"

      mkdir -p "$mount_point"
      # Keep the loop device and mount alive while the bootstrapper runs.
      # Release both so the tty1 login hook can be invoked again safely.
      trap 'umount "$mount_point" 2>/dev/null || true; losetup --detach "$loop_device" 2>/dev/null || true' EXIT

      if ! mount -o ro,exec,nosuid,nodev "$loop_device" "$mount_point"; then
        echo "Failed to mount BOOTSTRAP partition from $device."
        exit 1
      fi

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
    sops
    age
    age-plugin-yubikey
    openssh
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
