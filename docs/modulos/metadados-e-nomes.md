# Finder metadata, names with characters that Windows forbids, and upper/lower case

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
- **A new name that cannot make the round trip is refused** (`driver/patches/0010-sfm-recusa-nome-sem-volta.patch`,
  10/12/2026): with `sfmconv`, creating a file, folder, symlink or link, or renaming to a name that contains
  U+F001–U+F027 anywhere, or U+F028/U+F029 as the last character, gives *Invalid argument*. Before, the symmetric
  swap wrote such a name to disk with the real forbidden character (`lit` U+F022 `x` became `lit:x`, which Windows
  cannot open), and U+F028/U+F029 at the end collided with a name really ending in a space or dot. U+F02A and
  U+F8FF still swap with each other and come back identical. Looking up, opening, changing, deleting and renaming
  away from a name keep the symmetric swap, so files that already have `:` and the like on disk (made on Linux,
  for example; shown on the Mac with U+F022 etc.) keep working. Finding #9 of
  [the fuse-t test](../testes/2026-12-10_driver-no-fuse-t.md).
- It applies to file and folder names (lookup, create, rename, delete, list). It does not apply to symbolic link
  targets, xattr names or the label.
- `.` and `..` are never swapped. Applied before the `windows_names` check.
- `EnableSFMConversions` preference (default 1, like Tuxera): the util passes `sfmconv` and does not pass
  `windows_names`. Turned off: `nosfmconv,windows_names` (names with those characters are refused, as before).
  In the driver the option is off by default.

## Upper and lower case — `driver/patches/0011-maiusculas-sem-diferenca.patch`

Since 10/12/2026 the volume is **case-insensitive and case-preserving**, like Windows, Tuxera and APFS: `Report.txt`
and `report.txt` are the same file, and the name keeps the case it was created with. Before, the driver used the
POSIX namespace and both names could exist side by side (finding #3 of
[the fuse-t test](../testes/2026-12-10_driver-no-fuse-t.md)); Windows then shows two files and opens only one.

- `montar.c` always passes NTFS-3G's `ignore_case` option: lookups compare names through the volume's `$UpCase`
  table.
- Upstream `ignore_case` lists every name in lower case. 0011 lists the names as stored on macOS (`libntfs-3g/dir.c`).
- With `ignore_case` the driver sets `FUSE_CASE_INSENSITIVE` in INIT; the kext then clears `VOL_CAP_FMT_CASE_SENSITIVE`
  (`fuse_vfsops.c:821`) and answers `pathconf(_PC_CASE_SENSITIVE)` with 0 (`fuse_vnops.c:2686`).
- **Case-only rename** (`Report.txt` → `report.txt`): both names designate the same inode. The generic "target
  exists" path moved the target aside, removed it, linked the source name and removed the old name, which resolved to
  the new one, so **the file was deleted**. 0011 handles a case-only rename in the same folder through a temporary name
  instead (link temp, remove old, link new, remove temp: the file always keeps a name).
- **Two hard links of the same file** renamed onto each other (`h1` → `h2`, or the same name in another folder): 0011
  does nothing and reports success. POSIX `rename()` requires this ("perform no other action"), and HFS+ does the same
  on a case-insensitive volume (`hfs_vnop_renamex`, "matching hardlink, nothing to do"); APFS too. With the kext this
  rename reaches the driver: XNU skips a same-file rename itself only when the volume says it is case-sensitive
  (`renameat_internal`), and `fuse_vnop_rename` forwards it unchanged.
- A folder made on Linux may hold names that differ only by case (`Foo`, `foo`): both are listed, and a lookup reaches
  one of them; the other stays reachable from Linux or Windows.

Over fuse-t (no kext) the case-only rename never reaches the driver: fuse-t does not report case-insensitivity, so
the Mac's NFS client sees source and target as the same file and does nothing. With the kext, macOS knows the
volume is case-insensitive and sends the rename. **The rename path has not been run against the kext yet.**

## Names longer than 255 bytes — `driver/patches/0009-nomes-longos-no-macos.patch`

NTFS allows 255 UTF-16 units; macOS allows 255 UTF-8 bytes (`MAXNAMLEN`; the kext fails the whole listing with *EIO*
for a longer name, `fuse_internal.c:908`). Upstream NTFS-3G cuts longer names to 255 bytes in `readdir`, even in the
middle of a character (85+ CJK characters, an emoji at the cut), giving the kernel invalid UTF-8. Since 10/12/2026
the cut backs off to a whole character. The shortened name still cannot be opened (lookup refuses names of 256
bytes or more and the shortened one does not exist on disk), but the rest of the folder lists normally. Finding #1
of [the fuse-t test](../testes/2026-12-10_driver-no-fuse-t.md).

## Test

`bash scripts/testar-finder-sfm.sh` (no sudo, with a disk image): flags, creation date, label, SFM names on
disk (`ntfsls`) and Tuxera's `ntfsck`. Separate regression: `python3 -I scripts/estresse.py <empty_folder> <volume> 1500`,
with and without `sfmconv`.

Result on 18/10/2026 (driver from `build/out`, disk image): `hidden` shows up, persists and becomes HIDDEN in NTFS;
a folder does not become immutable; a read-only file becomes `uchg` and `rm` gives *Operation not permitted*; creation date read,
written and kept; SFM names go and come back and show up in the private area through `ntfsls`; without `sfmconv`, `windows_names`
refuses `a:b`; Tuxera's `ntfsck` 101 (no error). Stress test of 1500 operations with no divergence on the block device
with and without `sfmconv` and on raw with `sfmconv`. Renaming the volume failed (see the table).
