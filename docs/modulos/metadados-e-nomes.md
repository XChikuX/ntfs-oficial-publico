# Finder metadata and names with characters that Windows forbids

Two driver patches (18/10/2026), from the check with Ghidra on Tuxera's driver
(`docs/design/REFERENCIA_TUXERA.md` section 14). Our own code on top of the open NTFS-3G.

## Finder metadata — `driver/patches/0007-metadados-do-finder.patch`

| NTFS | macOS | Note |
|---|---|---|
| Hidden | `hidden` (`UF_HIDDEN`): the Finder hides it | `$RECYCLE.BIN`, `System Volume Information`, `desktop.ini` disappear from the Finder |
| Read-only, on a file | `uchg` (`UF_IMMUTABLE`): lock; writing and deleting give a permission error, as in Windows | |
| Read-only, on a folder | nothing | **Different from Tuxera**, which sets the lock too. Windows uses this attribute on customized folders (with `desktop.ini`) and it does not prevent writing; with the lock macOS would refuse to create files in the folder |
| Without the Archive attribute | `arch` (`SF_ARCHIVED`) | only outside directories, like Tuxera |
| Creation date | `st_birthtime` (`stat -f %B`), and written back (`setattrlist`, copy by the Finder) | |
| Backup date | always 0 | NTFS has none; Tuxera stores it in the `AFP_AfpInfo` stream (pending) |
| Volume label | `setvolname` in the driver (up to 128 characters; a read-only volume refuses) + `kext/patches/0005-renomear-volume.patch` | Without 0005, `setattrlist(ATTR_VOL_NAME)` gives *Invalid argument* (tested on 18/10/2026): the kext did not advertise `VOL_CAP_INT_VOL_RENAME` (it was commented out, "Not yet"). The kext's `fuse_vfsop_setattr` already handled the name and sent `FUSE_SETVOLNAME`; 0005 only turns the advertisement on when the driver implements it. Kext 0.1.1: requires approving and restarting |

- `chflags hidden|nohidden|uchg|nouchg` writes back to the NTFS attributes. Bits with no equivalent (`nodump`, `opaque`)
  are ignored; Tuxera refuses the whole request in that case.
- NTFS system records (MFT < 16) neither gain nor lose flags.
- Implementation: `getstat` calls `ntfs_fuse_getstat_finder`; macOS uses `setattr_x` (libfuse prefers it over
  `setattr`), which reuses the body of `setattr` (mode, owner, size, dates) and handles the extra flags and dates;
  `getxtimes` and `setvolname` (the kext only uses them if INIT advertises `FUSE_XTIMES`/`FUSE_VOL_RENAME`,
  `fuse_internal.c:1939-1946`).

## SFM-style names — `driver/patches/0008-nomes-sfm.patch`

Windows forbids `" * : < > ? \ |` and control characters in names; macOS accepts them (and the Finder's `/` is `:`
underneath). With the `sfmconv` option, those characters are stored in the Unicode private area, in the Services
for Macintosh format — the same as Tuxera and macOS SMB sharing. In Windows they appear as different symbols,
but the file opens normally.

| On the Mac | On disk |
|---|---|
| 0x01–0x1F | U+F001–U+F01F |
| `"` `*` `:` `<` `>` `?` `\` `\|` | U+F020 to U+F027, in that order |
| U+F8FF (Apple symbol) | U+F02A |
| `.` or space at the **end** of the name | U+F029 / U+F028 |

- The swap is symmetric (Tuxera's table, extracted from its binary: FUN_100046e80/46f50, tables at 0x10006b450
  and 0x10004d548); a name goes and comes back identical.
- It applies to file and folder names (lookup, create, rename, delete, list). It does not apply to symbolic link
  targets, xattr names or the label.
- `.` and `..` are never swapped. Applied before the `windows_names` check.
- `EnableSFMConversions` preference (default 1, like Tuxera): the util passes `sfmconv` and does not pass
  `windows_names`. Turned off: `nosfmconv,windows_names` (names with those characters are refused, as before).
  In the driver the option is off by default.

## Test

`bash scripts/testar-finder-sfm.sh` (no sudo, with a disk image): flags, creation date, label, SFM names on
disk (`ntfsls`) and Tuxera's `ntfsck`. Separate regression: `python3 -I scripts/estresse.py <empty_folder> <volume> 1500`,
with and without `sfmconv`.

Result on 18/10/2026 (driver from `build/out`, disk image): `hidden` shows up, persists and becomes HIDDEN in NTFS;
a folder does not become immutable; a read-only file becomes `uchg` and `rm` gives *Operation not permitted*; creation date read,
written and kept; SFM names go and come back and show up in the private area through `ntfsls`; without `sfmconv`, `windows_names`
refuses `a:b`; Tuxera's `ntfsck` 101 (no error). Stress test of 1500 operations with no divergence on the block device
with and without `sfmconv` and on raw with `sfmconv`. Renaming the volume failed (see the table).
