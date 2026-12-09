# Performance

How NTFS Oficial reaches its current speed, and why. Measured on 17/10/2026 on the Kingston SA400 SSD (USB,
"Filmes") with `bash scripts/medir-velocidade.sh /Volumes/Filmes 2048` (random 2 GB file, `cp` + `sync`;
read after unmounting and mounting; hash checked).

| Step | Write | Read |
|---|---|---|
| Start (block device, synchronous, `f_iosize` 16 KB) | 21.1 MB/s | 92.8 MB/s |
| + asynchronous (`nosyncwrites`) | 21.3 | 91.4 |
| + raw device with aligned I/O | 9.7 | 256.1 |
| **+ `f_iosize` of 1 MiB (current, raw)** | **202.4** | **267.4** |
| same with the block device | 46.4 | 88.6 |
| SSD limit (direct read of `/dev/rdisk`) | — | 326 |

## The three pieces

1. **Raw device** (`EnableRawDevices = 1`, the default; Tuxera does the same). The dispatcher swaps `/dev/diskN` for
   `/dev/rdiskN` (`ferramentas/ntfsoficial_util/montar.c`). The raw device only accepts I/O in multiples of the sector; patch
   `driver/patches/0002` does read-modify-write on misaligned requests, like Tuxera's `aligned_io.c`
   ("High Performance NTFS Driver [built with USE_CBCIO USE_ALIGNED_IO USE_LOCK]", REA). Patch `0005` reports
   `/dev/diskN` as the volume source, so the Finder associates it with the disk.
2. **Optimal transfer size of 1 MiB** (`driver/patches/0006`). macOS's `copyfile` (`cp`, Finder) uses
   the volume's `f_iosize` as its buffer. NTFS-3G reported the cluster size (4 KB → 16 KB in the kext), and each
   16 KB chunk generated ~4 small control writes: **327,749 writes (1,792 MB) and 131,147 reads
   to copy 1 GB** (count with a diagnostic build). With 1 MiB: ~11 thousand.
3. **Asynchronous writes** (`EnableCaching = 1` → `nosyncwrites`). On its own it did not change the speed. *Corrected on
   18/10/2026 (Ghidra): Tuxera's kext does **not** mount asynchronously without an option — the `vfs_setflags 0x40` only runs with
   `nosyncwrites`, which no Tuxera program passes (the `mount_tuxera_ntfs` help calls the option
   "dangerous"). Tuxera mounts synchronously and has the `cbcio` cache in the driver. Asynchronous is our choice: the data
   stays in memory until it goes to the disk, and pulling the cable without ejecting loses more. Comparison of the two modes with raw +
   1 MiB: `bash scripts/medir-modos.sh /Volumes/Filmes` (result below, once measured).*

## What can still be improved

- Writing at 202 MB/s; reading is close to the SSD's limit. Still to measure: direct writing to the SSD (destructive
  on raw — only on a test disk) to know the ceiling.
- Tuxera has its own block cache (`cbcio`) and its kext declares 8 MB in `io_maxreadcnt/maxwritecnt`
  (`vfs_setioattr`, REA); ours declares the `iosize` (1 MiB).
- Many small files (copy, search, list, read, delete) had never been measured; on raw ours has no
  cache at all for the MFT and indexes. Script: `bash scripts/medir-arquivos-pequenos.sh <volume> [count]`.

## Measurement of 18/10/2026: synchronous × asynchronous and small files

`bash scripts/medir-modos.sh /Volumes/Filmes 2048 3000` (Kingston SA400 USB SSD, raw, `iosize` 1 MiB; small files =
3,000 of 1 to 64 KB, 102 MB, in 30 folders; each read after unmounting and mounting):

| Step | Asynchronous (`nosyncwrites`, default) | Synchronous (how Tuxera mounts) |
|---|---|---|
| Write 2 GB | **201.3 MB/s** | 44.2 MB/s |
| Read 2 GB | 277.1 MB/s | 267.9 MB/s |
| Copy 3,000 files | 56.0 s | 55.7 s |
| Search / list / read all / delete | 2.7 / 4.0 / 6.1 / 13.6 s | 1.7 / 2.1 / 6.2 / 11.3 s |

- **Decision: stays asynchronous.** Synchronous writes 4.5× slower on raw. Tuxera is synchronous, but has the `cbcio` cache
  in the driver; we do not.
- **Small files are the weak point**: ~53 files/s (1.8 MB/s) when copying, in both modes. On a disk image, the
  same copy took 6.4–7.6 s on raw and 1.9 s on the block device (delete: 2.8–3.5 s × 0.4 s): what is missing is a cache.
- **What Tuxera does (REA, `ntfs_device_unix_io_open`, FUN_10004c28c of driver 2027.0.1):** with `cbcio` and only on a
  character device (raw), it opens a block cache (`CSBlockCachingStream`): 16 MiB blocks (`0x1000000`),
  32 blocks, write every 1000 ms, 2 pinned blocks, limited to 1/4 of RAM (`hw.memsize`; it halves the block size down to
  1 MiB). It also locks the device with `flock`.
- The "ERROR: content differs" of the first version of the script was just `diff -r` comparing accented names byte by byte
  (the volume returns NFD, as macOS expects); content checked identical. The script now compares after normalizing.
- Paragon NTFS 18 (`build/rea/pacotes/paragon_18`, extracted without installing) uses an NTFS driver inside the kernel
  (`ufsd_NTFS.kext`), without FUSE.

## Preferences

`/Library/Preferences/com.danielmanske.ntfsoficial.plist` (`sudo defaults write … <Key> -int <value>`):
`EnableRawDevices` (1), `EnableCaching` (1), `IOSize` (1048576). Per disk: `/.NTFS-Oficial/disable-caching`.
