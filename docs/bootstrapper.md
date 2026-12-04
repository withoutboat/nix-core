# NixOS Bootstrapper USB

This guide describes the USB layout expected by the ISO installer when the
bootstrapper is loaded from removable media instead of being embedded in the
ISO.

## USB layout

The USB drive contains two parts:

- The bootable NixOS installer ISO, written to the whole device.
- A separate writable data partition labelled `BOOTSTRAPPER`.

Place the bootstrapper files at the root of that data partition:

```text
BOOTSTRAPPER/
└── bootstrapper/
    ├── nixos-bootstrapper
    └── hosts.json
```

Example `hosts.json`:

```json
{
  "hosts": [
    "pc-th",
    "lp-lecoo"
  ]
}
```

The ISO-side launcher is expected to look for
`/bootstrapper/nixos-bootstrapper` and `/bootstrapper/hosts.json` on the
mounted `BOOTSTRAPPER` partition. The launcher implementation must be present
in the ISO for this layout to work; placing these files on a USB by itself does
not change an already-built ISO.

## Write the ISO on macOS

1. Identify the USB device:

   ```sh
   diskutil list
   ```

2. Unmount it (replace `diskN` with the whole-disk identifier, not a partition):

   ```sh
   diskutil unmountDisk /dev/diskN
   ```

3. Write the ISO to the whole device. This destroys all existing data on it:

   ```sh
   sudo dd if=/path/to/nixos-custom-installer.iso of=/dev/rdiskN bs=4m
   sync
   ```

4. Add a writable ExFAT partition in the remaining free space:

   ```sh
   sudo diskutil addPartition diskN ExFAT BOOTSTRAPPER 0
   ```

   This requires a GPT partition map and unallocated space after the ISO
   partitions. If `diskutil` reports that no suitable space is available, stop
   here; do not repartition or erase the disk, because that would destroy the
   bootable ISO layout.

5. Check the result and mount the new partition:

   ```sh
   diskutil list diskN
   diskutil mountDisk diskN
   ```

   The new volume should be mounted as `/Volumes/BOOTSTRAPPER`.

## Write the ISO on Linux

1. Identify the USB device carefully:

   ```sh
   lsblk -o NAME,SIZE,MODEL,TRAN,FSTYPE,MOUNTPOINTS
   ```

2. Unmount any mounted partitions belonging to it, then write the ISO to the
   whole device (replace `/dev/sdX`; do not use a partition such as
   `/dev/sdX1`). This destroys all existing data on the device:

   ```sh
   sudo umount /dev/sdX?* 2>/dev/null || true
   sudo dd if=/path/to/nixos-custom-installer.iso of=/dev/sdX bs=4M status=progress conv=fsync
   ```

3. If the ISO image contains a GPT partition map and the USB has unallocated
   space after the ISO partitions, relocate the backup GPT header and create a
   new partition in the remaining space:

   ```sh
   sudo sgdisk -e /dev/sdX
   sudo sgdisk -n 0:0:0 -t 0:0700 -c 0:BOOTSTRAPPER /dev/sdX
   sudo partprobe /dev/sdX
   lsblk -o NAME,SIZE,FSTYPE,LABEL /dev/sdX
   ```

   Identify the newly created partition from the output (for example,
   `/dev/sdX3`). Do not assume its number.

4. Format only that new partition as ExFAT:

   ```sh
   sudo mkfs.exfat -n BOOTSTRAPPER /dev/sdXN
   ```

   Replace `/dev/sdXN` with the partition identified in the previous step.

If the ISO does not contain a GPT partition map, or there is no unallocated
space available, do not run the partition commands above. The partition layout
must be inspected and handled specifically rather than recreating the
partition table blindly.

## Copy or update the bootstrapper

Mount the writable `BOOTSTRAPPER` volume and create the directory:

```sh
mkdir -p /path/to/BOOTSTRAPPER/bootstrapper
```

Copy the Linux AMD64 release binary and host list:

```sh
cp ./nixos-bootstrapper /path/to/BOOTSTRAPPER/bootstrapper/nixos-bootstrapper
cp ./hosts.json /path/to/BOOTSTRAPPER/bootstrapper/hosts.json
chmod +x /path/to/BOOTSTRAPPER/bootstrapper/nixos-bootstrapper
```

To update the bootstrapper or add a host later, replace the binary or edit
`hosts.json` on this writable partition. There is no need to rewrite the ISO
for those changes.

## Important

- The USB device is completely overwritten when the ISO is written with
  `dd`. Verify the target device before running the command.
- Keep the ISO boot partitions intact. Do not run `diskutil partitionDisk`,
  `fdisk`, or a whole-disk formatting command after writing the ISO.
- The binary must match the architecture supported by the installer
  (currently Linux AMD64).
- This guide documents the intended removable-media contract. It becomes
  operational only after the ISO launcher is changed to discover and execute
  the bootstrapper from the `BOOTSTRAPPER` partition.
