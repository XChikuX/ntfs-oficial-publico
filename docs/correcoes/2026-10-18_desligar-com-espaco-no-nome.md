# Fix: a disk with a space in its name was not unmounted at shutdown (18/10/2026)

## Symptom

Found during the check with Ghidra (comparing with `tuxera_ntfs_daemon`). The service that unmounts the volumes at
shutdown read the `mount` line splitting on spaces:

```
mount -t ntfsoficial | while read -r dispositivo _ ponto _
```

With the volume `/Volumes/My Disk`, `ponto` became `/Volumes/My` (tested with `printf | read`), and the three
attempts (`diskutil unmount`, `diskutil unmount force`, `umount -f`) failed. The disk shut down without being
unmounted and came back "dirty". HDs that already come as NTFS have a space in the name ("My Passport", "Seagate Expansion
Drive"). The same pattern was in `scripts/desinstalar.sh` and `pacote/desinstalar-ntfs-oficial.command`.

## Fix

- `pacote/desmontar-ao-desligar.sh`: uses the device (1st field of the line, no space; `diskutil` and `umount`
  accept a device in place of the mount point).
- Like `tuxera_ntfs_daemon` (`_sigterm_execute`, REA): `sync`, normal unmount and then forced, repeating every
  1 s until no volume is left. Tuxera's repeats without a limit; here it stops at 25 s, because launchd terminates the service at
  30 s (`ExitTimeOut` of the plist).
- `--agora` runs the unmount once and exits (to test without shutting the Mac down).
- `scripts/desinstalar.sh` and `pacote/desinstalar-ntfs-oficial.command`: also by device.

## Verification

- With fake `mount`, `diskutil` and `umount`: a volume with a space unmounted by device; two volumes; a volume
  that only leaves when forced; a volume that does not leave (stops at the limit and returns 1); SIGTERM in service mode.
- With a real volume: see `docs/planos/PENDENCIAS.md`.

## How to revert

`git checkout` of the three files (the problem with names that contain a space comes back).
