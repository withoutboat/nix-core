# NixOS Bootstrapper USB

This guide explains how to create the installer USB and install/update the
external Linux bootstrapper on its writable `BOOTSTRAP` ExFAT partition.

The USB has two parts:

- The bootable NixOS installer image written to the whole USB device.
- A writable ExFAT partition labelled `BOOTSTRAP`.

The label is deliberately `BOOTSTRAP`: ExFAT volume names are limited to
11 UTF-16 characters, while `BOOTSTRAPPER` is 12 characters.

The ISO launcher searches for a USB partition with this label and loads
`bootstrapper/nixos-bootstrapper` from it. The bootstrapper discovers host
profiles from directories in `nix-core/hosts/` after networking is configured;
a `hosts.json` file is not used.

## macOS: write the ISO and prepare the data partition

The custom installer ISO uses a hybrid ISO9660/MBR layout. Do not use
`diskutil addPartition` or recreate the partition map: add an MBR partition
in the space after the ISO image while preserving the existing boot data.

1. Find the USB device:

   ```sh
   diskutil list
   ```

2. Set the whole-disk identifier and ISO path. Use the disk identifier (for
   example `disk4`), not a partition identifier:

   ```sh
   export USB_DISK="diskN"
   export ISO="$HOME/Downloads/nixos-custom-installer.iso"
   export USB_RAW_DISK="/dev/r${USB_DISK}"
   ```

   Double-check the selected device before continuing:

   ```sh
   diskutil info "/dev/${USB_DISK}"
   ```

3. Unmount the USB device and write the ISO. **This erases all data on the
   selected USB device.**

   ```sh
   diskutil unmountDisk "/dev/${USB_DISK}"
   sudo dd if="${ISO}" of="${USB_RAW_DISK}" bs=4m
   sync
   ```

4. Calculate a 1 MiB-aligned start sector immediately after the ISO image.
   The sector size is 512 bytes:

   ```sh
   ISO_BYTES=$(stat -f%z "${ISO}")
   ISO_SECTORS=$(((ISO_BYTES + 511) / 512))
   START_SECTOR=$((((ISO_SECTORS + 2047) / 2048) * 2048))
   echo "Create the data partition at sector: ${START_SECTOR}"
   ```

5. Add MBR partition 3 with type `07` (Microsoft basic data). Open the
   interactive editor:

   ```sh
   sudo fdisk -e "/dev/${USB_DISK}"
   ```

   At the `fdisk` prompt, enter the following commands, substituting the
   calculated value of `START_SECTOR` when prompted:

   - `edit 3`
   - Partition ID: `07`
   - CHS mode: `n`
   - Partition offset: the value of `START_SECTOR`
   - Partition size: press Enter to use the remaining space
   - `print`

   Before writing, verify that partition 2 (the existing EFI entry) is
   unchanged and partition 3 starts at `START_SECTOR` with type `07`.
   Do not edit partition 1 or 2. Do not run `update`, `reinit`, or `auto`:
   these can overwrite boot code from the ISO.

   If the table looks correct, enter:

   ```text
   write
   quit
   ```

6. Unmount the disk again and format only the newly added third partition.
   The raw partition device is used for formatting:

   ```sh
   diskutil unmountDisk "/dev/${USB_DISK}"
   sudo newfs_exfat -v BOOTSTRAP "/dev/r${USB_DISK}s3"
   diskutil mount "/dev/${USB_DISK}s3"
   ```

   Confirm that the mounted volume is named `BOOTSTRAP` and uses ExFAT:

   ```sh
   diskutil info "/dev/${USB_DISK}s3"
   ```

7. Set the mount path for the installation commands below:

   ```sh
   export BOOTSTRAP_MOUNT="/Volumes/BOOTSTRAP"
   ```

## Linux: write the ISO and prepare the data partition

The custom installer ISO uses a hybrid ISO9660/MBR layout. The commands below
add partition 3 to the existing MBR; they do not create a new partition table.

1. Identify the USB device:

   ```sh
   lsblk -o NAME,SIZE,MODEL,TRAN,FSTYPE,LABEL,MOUNTPOINTS
   ```

2. Set the whole-disk device and ISO path (never use a partition as
   `USB_DISK`):

   ```sh
   export USB_DISK="/dev/sdX"
   export ISO="$HOME/Downloads/nixos-custom-installer.iso"
   ```

   Verify the selected device carefully:

   ```sh
   lsblk "${USB_DISK}"
   ```

3. Unmount its mounted partitions and write the ISO. **This erases all data on
   the selected USB device.**

   ```sh
   while read -r partition; do
     sudo umount "$partition"
   done < <(lsblk -lnpo NAME,MOUNTPOINT "${USB_DISK}" | awk 'NF > 1 {print $1}')
   sudo dd if="${ISO}" of="${USB_DISK}" bs=4M status=progress conv=fsync
   ```

4. Calculate the 1 MiB-aligned start sector after the ISO image:

   ```sh
   ISO_BYTES=$(stat -c%s "${ISO}")
   ISO_SECTORS=$(((ISO_BYTES + 511) / 512))
   START_SECTOR=$((((ISO_SECTORS + 2047) / 2048) * 2048))
   echo "Create the data partition at sector: ${START_SECTOR}"
   ```

5. Use `fdisk` to add MBR partition 3. Do not use `o`, `g`, or any command
   that creates a new partition table. In the interactive editor:

   - `n` — create a partition
   - `p` — primary partition
   - `3` — partition number
   - First sector — enter `START_SECTOR`
   - Last sector — press Enter to use the remaining space
   - `t`, then `3`, then `7` — set partition 3 type to Microsoft basic data
   - `p` — inspect the table and verify the existing ISO entries are unchanged
   - `w` — write the partition table

   If the existing table differs from the expected hybrid MBR layout, stop
   and inspect it rather than applying these steps.

6. Ask the kernel to reread the partition table, then format only partition 3:

   ```sh
   sudo partprobe "${USB_DISK}"
   lsblk -o NAME,SIZE,FSTYPE,LABEL "${USB_DISK}"
   export BOOTSTRAP_PARTITION="${USB_DISK}3"
   sudo mkfs.exfat -n BOOTSTRAP "${BOOTSTRAP_PARTITION}"
   ```

   Check the actual partition name in `lsblk`; on devices such as NVMe or
   MMC, it may have a different suffix. Set `BOOTSTRAP_PARTITION` accordingly.

7. Mount the new partition:

   ```sh
   export BOOTSTRAP_MOUNT="/mnt/BOOTSTRAP"
   sudo mkdir -p "${BOOTSTRAP_MOUNT}"
   sudo mount "${BOOTSTRAP_PARTITION}" "${BOOTSTRAP_MOUNT}"
   ```

## Install or update the bootstrapper

Download the Linux AMD64 release archive from the
[nixos-bootstrapper Releases](https://github.com/withoutboat/nixos-bootstrapper/releases).
The archive contains the executable `nixos-bootstrapper` at its root. The current release is available from the [latest release download](https://github.com/withoutboat/nixos-bootstrapper/releases/latest/download/nixos-bootstrapper-linux-amd64.tar.gz).

Set the archive path to the file you downloaded:

```sh
export BOOTSTRAPPER_ARCHIVE="$HOME/Downloads/nixos-bootstrapper-linux-amd64.tar"
```

Create the expected directory and extract the archive:

```sh
mkdir -p "${BOOTSTRAP_MOUNT}/bootstrapper"
tar -xf "${BOOTSTRAPPER_ARCHIVE}" -C "${BOOTSTRAP_MOUNT}/bootstrapper"
chmod +x "${BOOTSTRAP_MOUNT}/bootstrapper/nixos-bootstrapper"
sync
```

The resulting layout must be:

```text
BOOTSTRAP/
└── bootstrapper/
    └── nixos-bootstrapper
```

Check the result:

```sh
ls -l "${BOOTSTRAP_MOUNT}/bootstrapper/nixos-bootstrapper"
```

On macOS, safely eject the USB when finished:

```sh
diskutil eject "${USB_DISK}"
```

On Linux:

```sh
sync
sudo umount "${BOOTSTRAP_MOUNT}"
sudo eject "${USB_DISK}"
```

### Update an existing USB bootstrapper

A bootstrapper already installed on the USB does **not** gain self-update
capability just because a newer release exists. The automatic updater was
introduced in **v0.2.22**. Therefore, an older USB bootstrapper (for example,
v0.2.20 or v0.2.21) needs this one-time manual replacement.

You do not need to rewrite the installer ISO or recreate/format the
`BOOTSTRAP` partition. Keep the existing USB layout and mount its
`BOOTSTRAP` ExFAT volume.

1. Set `BOOTSTRAP_MOUNT` to the already-mounted volume:

   macOS:

   ```sh
   export BOOTSTRAP_MOUNT="/Volumes/BOOTSTRAP"
   ```

   Linux (use the actual mount point if yours differs):

   ```sh
   export BOOTSTRAP_MOUNT="/mnt/BOOTSTRAP"
   ```

2. Download the latest stable Linux AMD64 release and its checksum into a
   temporary directory:

   ```sh
   TMP_DIR=$(mktemp -d)
   RELEASE_BASE="https://github.com/withoutboat/nixos-bootstrapper/releases/latest/download"
   ARCHIVE="nixos-bootstrapper-linux-amd64.tar.gz"

   curl -fL "${RELEASE_BASE}/${ARCHIVE}" -o "${TMP_DIR}/${ARCHIVE}"
   curl -fL "${RELEASE_BASE}/${ARCHIVE}.sha256" -o "${TMP_DIR}/${ARCHIVE}.sha256"
   ```

3. Verify the downloaded archive before extracting it.

   macOS:

   ```sh
   (cd "${TMP_DIR}" && shasum -a 256 -c "${ARCHIVE}.sha256")
   ```

   Linux:

   ```sh
   (cd "${TMP_DIR}" && sha256sum -c "${ARCHIVE}.sha256")
   ```

   **Do not install the binary if checksum verification fails.**

4. Extract the binary and replace the existing file on the USB. The temporary
   file is created on the same ExFAT volume so the final rename replaces the
   old executable without leaving a partially copied binary:

   ```sh
   tar -xzf "${TMP_DIR}/${ARCHIVE}" -C "${TMP_DIR}" nixos-bootstrapper
   sudo install -m 0755 "${TMP_DIR}/nixos-bootstrapper" \
     "${BOOTSTRAP_MOUNT}/bootstrapper/nixos-bootstrapper.new"
   sudo mv -f "${BOOTSTRAP_MOUNT}/bootstrapper/nixos-bootstrapper.new" \
     "${BOOTSTRAP_MOUNT}/bootstrapper/nixos-bootstrapper"
   sync
   ```

5. Confirm that the new executable is present:

   ```sh
   ls -l "${BOOTSTRAP_MOUNT}/bootstrapper/nixos-bootstrapper"
   ```

   Eject/unmount the USB safely before removing it. On the next boot, the
   bootstrapper checks GitHub for the latest stable release before showing the
   installer. If a newer release is available, it verifies the release
   checksum, updates the executable on the writable `BOOTSTRAP` volume, and
   restarts itself.

After this one-time migration, routine bootstrapper updates happen at startup;
you no longer need to manually replace the USB executable for each release.
There is no need to rewrite the ISO for bootstrapper updates.

## Important

- Verify `USB_DISK` before running `dd`: it overwrites the selected whole
  device.
- Never run `newfs_exfat` or `mkfs.exfat` against the whole disk; format
  only the newly created data partition.
- Preserve the ISO's existing MBR entries and boot code. Do not recreate the
  partition table after writing the ISO.
- The current release workflow produces a Linux AMD64 binary. It is for
  x86-64 Intel/AMD machines, not ARM64.
- Creating the data partition does not by itself prove that the USB boots on
  the target firmware. Test the finished USB on the target machine.
