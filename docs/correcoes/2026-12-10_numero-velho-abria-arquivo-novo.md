# Fix: an old inode number could open the file that took over its record (10/12/2026)

`driver/patches/0012-sequencia-conferida-ao-abrir.patch`. No kext change (no new approval or restart); the driver in
the package has to be rebuilt and reinstalled.

## Symptom

On a real NTFS card (SDXC "Meow", formatted by Windows), Archive Utility expanding `node-v18.16.0-linux-armv7l.tar.xz`
failed twice out of four tries with "Unable to expand … (Error 22 - Invalid argument)". `ArchiveService` logged
"Couldn't read the header of the entry" (POSIX 94, then 22), and at the same moments the driver logged
`Record 4187 has wrong SeqNo (1 <> 2)` (and records 4194, 4500); record 4187 failed twice, a minute apart.

## Cause

1. NTFS reuses a deleted file's MFT record for a later file, and `ntfs_mft_record_free()` bumps the record's sequence
   number at the moment of the delete (`libntfs-3g/mft.c`, "Increment the sequence number").
2. Since patch 0004 the inode number given to the kernel is `MK_MREF(record, sequence)`, and the kext keeps vnodes of
   deleted files (`vnode_recycle` is commented out in `fuse_vnop_remove`). macOS daemons use them right after a delete:
   in a debug log of `tar` extract-and-delete rounds, **fseventsd** and **mds** (Spotlight) sent `LOOKUP` with the
   number of a folder `tar` had just removed.
3. `ntfs_inode_open()` serves inodes from a cache keyed on the record number only (`CACHE_NIDATA_SIZE` 64,
   `idata_cache_compare` compares `inum = MREF(mref)`). **Cache hit:** the old number got the new file, with no check:
   a lookup through a still-open handle to a deleted folder read a file of the folder that had taken over its record
   (5 of 5 trials, `GETATTR`/`LOOKUP` with the old number answered "success"). **Cache miss:**
   `ntfs_file_record_read()` checks the sequence ("wrong SeqNo") but answers `EIO`.
4. The kext drops a vnode only when the driver answers `ENOENT` (`fuse_internal_vnode_disappear` from `getattr` and
   `access`; `cache_purge` from `open`). Nothing in it reacts to `EIO`, so the stale vnode stayed and kept failing until
   the volume was remounted; `ESTALE` would not help either (the kext only produces it itself, `fuse_node.c`, on a
   generation change in a lookup reply).

The 17/10 fix ([2026-10-17](2026-10-17_dados-errados-ao-reaproveitar-registro.md)) stated that `ntfs_inode_open()`
checks the sequence; that holds only on a cache miss.

## What Tuxera does

From the 17/10 analysis (REA, not redone for this fix): Tuxera's kext discards the vnode and returns `ESTALE` on a
generation change, and its driver hands out the record number without the sequence plus the sequence as generation.

## Fix

`ntfs_fuse_abrir_ino()` in `src/lowntfs-3g.c` opens the inode for a kernel number by record number only, so cache hits
and misses take the same path, then compares the record's sequence with the number's. A mismatch means the file the
kernel refers to no longer exists: `ENOENT`, which the kext turns into dropping the vnode. All 40 opens by a kernel
number (`ntfs_inode_open(ctx->vol, INODE(x))`) use it. Numbers without a sequence (root, records with sequence 0, and
`ntfs_fuse_inode_lookup()`, which strips it from folder-index results) are opened as before, and opens driven by folder
indexes keep `ntfs_inode_open()`, so a folder index pointing at a reused record (real damage) still gets `EIO`.
`ntfs_file_record_read()` is unchanged: `ntfsfix`, `ntfsresize`, `ntfsclone` and `utils.c` rely on its `EIO`.

Same batch: `driver/patches/0013-sem-avisos-de-compilacao.patch` fixes every warning of the NTFS-3G build, two of them
real bugs ([2026-12-10_avisos-de-compilacao.md](2026-12-10_avisos-de-compilacao.md)), including `daemon(3)` replaced by
`ntfs_daemonize()`.

## How it was checked

Installed driver (before) and the driver rebuilt with 0012 and 0013 (after), each on disposable image files with the
loaded kext (no `hdiutil`, never the real card):

| Test | Before | After |
|---|---|---|
| Folder `A` kept open, deleted, 20 new folders (one takes over A's record), lookup of `x` through `A`, 5 trials | found the other folder's `x`, 5/5 | `ENOENT`, 5/5 |
| `tar -xJf` of the node archive into `Cumberlands/Access Control`, delete, 3 rounds (debug log) | 14 "wrong SeqNo", 14 `EIO` (to fseventsd/mds) | 0 and 0 |
| `scripts/estresse.py`, 1500 operations, product options and `nosfmconv,windows_names` | — | no divergence, both |
| Detached mount as the product does it (no `no_detach`) | — | launcher returns at once; driver parent 1, cwd `/`, stdin `/dev/null`, logs to the system log, exits on unmount |

All images read clean with `ntfsfix -n` afterwards. `lowntfs-3g.c` compiles with no warnings. Level 2
(`scripts/testar-driver-kext.sh`, section 3) now runs the first test; it fails until the package is rebuilt with 0012.

Not checked: Archive Utility itself on an image (it is sandboxed and would not write into the test folder); its failure
was only seen on the real card, together with the "wrong SeqNo" lines this patch removes.

## How to revert

Delete `driver/patches/0012-sequencia-conferida-ao-abrir.patch`, rebuild
(`bash scripts/compilar.sh`) and reinstall.
