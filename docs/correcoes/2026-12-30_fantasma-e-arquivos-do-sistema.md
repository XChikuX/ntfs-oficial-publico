# Fix: a file deleted while open lost its data, and the system files could be opened for writing (30/12/2026)

`driver/patches/0014-fantasma-e-arquivos-do-sistema.patch`. No kext change (no new approval or restart); the driver
in the package has to be rebuilt and reinstalled.

Found by Daniel Manske (he maintains NTFS Oficial) in December 2026, in his own tree, which has the same patch 0004.
His notes: on 1.0.0 a program that kept writing to a deleted file wrote into the new file that took its record
(26 of 600 new files damaged); with the sequence check of patch 0012 the write fails instead, but the open file still
loses its data. Both were reproduced here before the fix.

## Symptom

| | What happens |
|---|---|
| 1 | A program deletes a file it still has open (editors, download managers, `tmpfile()`-style patterns) and goes on writing to it. The driver answers "no such file" (`ENOENT`, patch 0012), and everything written before the delete is lost as well. On a POSIX file system, and with NTFS-3G on Linux, the file stays readable and writable under a hidden name until the last handle is closed. |
| 2 | `$UpCase`, `$Bitmap` and `$Boot` can be opened for writing, written to and truncated, and new entries can be created inside `$Extend` (folders, files, symlinks, devices). Upstream refuses all of that with `EPERM`. |

## Cause

Patch [0004](2026-10-17_dados-errados-ao-reaproveitar-registro.md) made the inode number handed to the kernel
`MK_MREF(record, sequence)`, to tell the kext a reused record from the file that had it before. Five comparisons in
`src/lowntfs-3g.c` kept the plain record number on one side, so they never matched again:

| Where | Comparison | Effect |
|---|---|---|
| `ntfs_fuse_rm()` | `of->ino == ino`: `of->ino` is the kernel number (record + sequence), `ino` the plain record from the folder index | The file being unlinked was never found among the open files, so no ghost name was created and `ntfs_delete()` freed its MFT record under the open handles |
| `ntfs_fuse_open()` | `ino < FILE_first_user` | Metadata files could be opened for writing |
| `ntfs_fuse_trunc()` | `ino < FILE_first_user` | Metadata files could be truncated |
| `ntfs_fuse_create()` | `parent == FILE_Extend` | Files, folders, symlinks and devices could be created in `$Extend` |
| `ntfs_fuse_rm()` | `parent == FILE_Extend` | Entries could be removed from `$Extend` |

The metadata files have sequence numbers like every record (`$UpCase` is record 10 with sequence 1, so its kernel
number is 2⁴⁸ + 10), and `$Extend` likewise. The check that refuses to *unlink* a metadata file kept working: it uses
the plain record number that came from the folder index.

## What Tuxera does

Not checked with REA for this fix.

## Fix

- `ntfs_fuse_rm()`: the number the kernel holds for the file is computed from the opened record (`NO_FUSE_NI`, the
  same macro of patch 0004) and compared with `of->ino`. The open files are found again, each gets its ghost name in
  the folder of the name being removed, and the record is freed only when the last handle is closed
  (`ntfs_fuse_release()`). A handle to a file that no longer exists (the record was reused, so its sequence number is
  higher) still does not match, which is right: there is nothing left to keep for it.
- `ntfs_fuse_open()` and `ntfs_fuse_trunc()`: the test uses `ni->mft_no`, the record actually opened.
- `ntfs_fuse_create()` and `ntfs_fuse_rm()`: the test uses `MREF(parent)`; `ntfs_fuse_abrir_ino()` (patch 0012)
  still checks the sequence of the parent right after.

No kext change (no need to approve or restart).

**Not changed:** a hard link or a rename *into* `$Extend` is still accepted (`ntfs_fuse_newlink()`). Upstream
NTFS-3G has no check there either, so this is not the sequence mismatch; it is left as upstream has it.

## How it was checked

Driver with patches 0001–0013 (before) and with 0014 (after), each on disposable image files (no `hdiutil`, never a
real disk): through the kext (driver linked to our static libfuse) and over fuse-t 1.2.9. Mount options: those of
`montar.c` minus the kext-only ones, plus `ignore_case`.

| Test | Before | After |
|---|---|---|
| **Kext.** `a.txt` opened, 4 KiB written, unlinked; ghost name in the folder | none | `.ghost-ntfs-3g-00000000000000000001` |
| 4 KiB more written through the open handle, then read back | write: `ENOENT` | 8 KiB read back, both parts intact |
| 200 new files created while the handle is open: how many took `a.txt`'s record (66) | 1 | 0 |
| New files with wrong content | 0 (patch 0012) | 0 |
| Handle closed: ghost name | — | gone; on disk afterwards no `a.txt` and no ghost (`ntfsls -a`) |
| **Kext and fuse-t.** `$UpCase`, `$Bitmap`, `$Boot`: `open(O_WRONLY)`, `open("r+b")` | allowed, all six | refused, `EPERM`, all six |
| One byte written into `$UpCase`; `$UpCase` truncated to 0 | allowed | refused, `EPERM` |
| `$Extend`: `mkdir`, create a file, a symlink, a fifo | allowed, all four | refused, `EPERM`, all four |
| `unlink $UpCase` | refused, `EPERM` | refused, `EPERM` (unchanged) |
| `ntfsfix -n` after every unmount | clean | clean |

The ghost test cannot run over fuse-t: its NFS server renames an open file to `.nfs.*` before the unlink, so the
driver sees a rename, never an unlink-while-open.

Level 2 (`scripts/testar-driver-kext.sh`) has two new sections: "A file unlinked while open" and "The system files
refuse writing". With the driver of 0001–0013 both fail (14 ok, 2 failed, `--rapido`); with 0014 the whole level
passes: 16 ok, 0 failed, 1500 stress operations with no divergence.

All 14 patches apply to a clean `terceiros/ntfs-3g` (`7f0f841f`) with `patch -p1 --forward`, and give exactly the
edited tree. `lowntfs-3g.c` compiles with no warnings.

Not checked: Finder or Spotlight doing this on a real disk (they were not involved here); a program that depends on
the old behaviour (there is none to depend on: it lost data).

## How to revert

Delete `driver/patches/0014-fantasma-e-arquivos-do-sistema.patch`, rebuild (`bash scripts/compilar.sh`) and reinstall.
Both problems come back.
