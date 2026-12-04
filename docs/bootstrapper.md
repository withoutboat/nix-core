# NixOS Bootstrapper USB

This guide explains how to create the installer USB and install/update the
external Linux bootstrapper on its writable `BOOTSTRAPPER` partition.

The USB has two parts:

- The bootable NixOS installer image written to the whole USB device.
- A writable ExFAT partition labelled `BOOTSTRAPPER`.

The ISO launcher loads `bootstrapper/nixos-bootstrapper` from that partition.
The bootstrapper discovers host profiles from directories in
`nix-core/hosts/` after networking is configured; a `hosts.json` file is
not used.

## macOS: write the ISO and prepare the data partition

1. Find the USB device:

   ```sh
   diskutil list
   ```

2. Set the whole-disk identifier once. Use the disk identifier (for example
   `disk4`), not a partition identifier such as `disk4s1`:

   ```sh
   export USB_DISK="diskN"
   export USB_RAW_DISK="/dev/r${USB_DISK}"
   ```

   Double-check the selected device before continuing:

   ```sh
   diskutil info "/dev/${USB_DISK}"
   ```

3. Unmount the whole USB device and write the ISO. **This erases all data on
   the selected USB device.**

   ```sh
   diskutil unmountDisk "/dev/${USB_DISK}"
   sudo dd if="/path/to/nixos-custom-installer.iso" of="${USB_RAW_DISK}" bs=4m
   sync
   ```

4. Add an ExFAT partition in the remaining free space and label it
   `BOOTSTRAPPER`:

   ```sh
   sudo diskutil addPartition "${USB_DISK}" ExFAT BOOTSTRAPPER 0
   ```

   This only works when the written ISO leaves unallocated space and the
   partition map supports adding a partition. If the command cannot find
   suitable free space, stop. Do not erase or repartition the whole disk.

5. Mount the new partition and store its mount path in an environment variable:

   ```sh
   diskutil list "${USB_DISK}"
   diskutil mountDisk "${USB_DISK}"
   export BOOTSTRAPPER_MOUNT="/Volumes/BOOTSTRAPPER"
   ```

   Confirm that `${BOOTSTRAPPER_MOUNT}` is the mounted ExFAT volume before
   copying files.

## Linux: write the ISO and prepare the data partition

1. Identify the USB device:

   ```sh
   lsblk -o NAME,SIZE,MODEL,TRAN,FSTYPE,LABEL,MOUNTPOINTS
   ```

2. Set the whole-disk device (for example `/dev/sdX`, never a partition):

   ```sh
   export USB_DISK="/dev/sdX"
   ```

   Verify it carefully:

   ```sh
   lsblk "${USB_DISK}"
   ```

3. Unmount its mounted partitions and write the ISO. **This erases all data on
   the selected USB device.**

   ```sh
   while read -r partition; do
     sudo umount "$partition"
   done < <(lsblk -lnpo NAME,MOUNTPOINT "${USB_DISK}" | awk 'NF > 1 {print $1}')
   sudo dd if="/path/to/nixos-custom-installer.iso" of="${USB_DISK}" bs=4M status=progress conv=fsync
   ```

4. If the ISO has a GPT partition map and leaves unallocated space after its
   partitions, create a new partition in that space:

   ```sh
   sudo sgdisk -e "${USB_DISK}"
   sudo sgdisk -n 0:0:0 -t 0:0700 -c 0:BOOTSTRAPPER "${USB_DISK}"
   sudo partprobe "${USB_DISK}"
   lsblk -o NAME,SIZE,FSTYPE,LABEL "${USB_DISK}"
   ```

   Identify the new partition from the output; do not assume its number. Set it
   explicitly, for example:

   ```sh
   export BOOTSTRAPPER_PARTITION="/dev/sdX3"
   ```

5. Format **only the newly created partition** as ExFAT:

   ```sh
   sudo mkfs.exfat -n BOOTSTRAPPER "${BOOTSTRAPPER_PARTITION}"
   ```

6. Mount it and save the mount path:

   ```sh
   export BOOTSTRAPPER_MOUNT="/mnt/BOOTSTRAPPER"
   sudo mkdir -p "${BOOTSTRAPPER_MOUNT}"
   sudo mount "${BOOTSTRAPPER_PARTITION}" "${BOOTSTRAPPER_MOUNT}"
   ```

   If the ISO has no GPT partition map or leaves no unallocated space, stop
   and inspect the actual layout. Do not recreate the partition table blindly.

## Extract and install the bootstrapper archive

Download the release asset
`nixos-bootstrapper-linux-amd64.tar.gz` from the
[nixos-bootstrapper Releases](https://github.com/withoutboat/nixos-bootstrapper/releases).
The archive contains the executable at its root.

Set the archive path (adjust it if the browser saved it elsewhere):

```sh
export BOOTSTRAPPER_ARCHIVE="$HOME/Downloads/nixos-bootstrapper-linux-amd64.tar.gz"
```

Create the expected directory and extract the archive directly into it:

```sh
mkdir -p "${BOOTSTRAPPER_MOUNT}/bootstrapper"
tar -xzf "${BOOTSTRAPPER_ARCHIVE}" -C "${BOOTSTRAPPER_MOUNT}/bootstrapper"
chmod +x "${BOOTSTRAPPER_MOUNT}/bootstrapper/nixos-bootstrapper"
sync
```

The resulting layout must be:

```text
BOOTSTRAPPER/
└── bootstrapper/
    └── nixos-bootstrapper
```

Check the result:

```sh
ls -l "${BOOTSTRAPPER_MOUNT}/bootstrapper/nixos-bootstrapper"
```

On macOS, safely eject the USB when finished:

```sh
diskutil eject "${USB_DISK}"
```

On Linux:

```sh
sync
sudo umount "${BOOTSTRAPPER_MOUNT}"
sudo eject "${USB_DISK}"
```

To update the bootstrapper later, mount the existing `BOOTSTRAPPER` volume
and repeat only the archive extraction commands. There is no need to rewrite
the ISO.

## Important

- Verify `USB_DISK` before running `dd`: the command overwrites the selected
  whole device.
- Never run `mkfs.exfat` against `USB_DISK`; format only the new
  `BOOTSTRAPPER_PARTITION`.
- Keep the ISO boot partitions intact. Do not run whole-disk formatting or
  partition-table recreation after writing the ISO.
- This release workflow currently produces a Linux AMD64 binary. It is for
  x86-64 Intel/AMD machines, not ARM64.
