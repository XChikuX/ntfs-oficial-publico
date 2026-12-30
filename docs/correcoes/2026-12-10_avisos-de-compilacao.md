# Fix: the NTFS-3G build warnings, two of them real bugs (10/12/2026)

`driver/patches/0013-sem-avisos-de-compilacao.patch`, plus `LT_MULTI_MODULE=1` in the configure calls of
`scripts/compilar-usuario.sh` and `scripts/testar-driver-fuse-t.sh`. No kext change.

## Symptom

The NTFS-3G part of the build printed 21 distinct warnings (`build/ntfs-3g.log`, `build/fuse-t/build.log`): 18 from the
compiler, 2 obsolete autoconf macros, and libtool's `-single_module` probe line. They were left as "upstream". The
project's rule is to fix warnings at the source, not to silence them.

## Causes and fixes

| Where | Warning | Cause | Fix |
|---|---|---|---|
| `libntfs-3g/ea.c:90` | uninitialized `dummy` passed as const pointer | **bug:** the new `$EA_INFORMATION` was created from one uninitialized byte, which `ntfs_attr_add()` copies as `sizeof(EA_INFORMATION)` = 8 bytes (`memcpy` / `ntfs_attr_pwrite`): a read past it on the stack | a zeroed constant of that size; larger sizes refused (callers pass 8 and 0) |
| `src/ntfs-3g.c:2148` | `ni` used uninitialized | **bug** (high-level driver, not shipped): with `--disable-plugins`, creating in a folder with a reparse point left `ni` unset, then tested it | `ni = NULL`, as `lowntfs-3g.c` does |
| `src/lowntfs-3g.c`, `src/ntfs-3g.c` | `daemon` deprecated | Apple deprecates `daemon(3)` because it moves the process to the root Mach bootstrap | `ntfs_daemonize()` in `ntfs-3g_common.c`: the steps of Apple's own `daemon()` (Libc `gen/FreeBSD/daemon.c`) minus the private `move_to_root_bootstrap()`; `daemon()` elsewhere |
| `src/lowntfs-3g.c:305` | `unpriv_fuseblk_msg` unused | patch 0001 turned its only use off on macOS | definition under the same condition |
| `libntfs-3g/attrib.c:1557, 1628` | `n` set but not used | counted runs, never read | removed; the walks stay |
| `collate.c:230, 232`, `dir.c:334, 455`, `unistr.c:432` | address of packed member | `(ntfschar*)&x->file_name` | `x->file_name`, as the rest of libntfs-3g writes it; same pointer, 2-byte aligned (offset 0x42 in 8-byte-aligned records and keys) |
| `object_id.c:401`, `reparse.c:1227` | uninitialized `dummy` | value passed with size 0 (never read) | zero constant |
| `libntfs-3g/ioctl.c:412` | `#warning Trimming not supported` | `FITRIM`/`BLKDISCARD` are Linux (fstrim) | macOS case stated in the source; warning kept for other systems |
| `ntfsprogs/ntfswipe.c:1389, 1498` | VLA folded to constant | `const int` is not a constant expression in C | `enum` constants |
| `ntfsprogs/utils.c:914` | `col` set but not used | only fed `ntfs_log_debug()`, empty without `DEBUG` | computed inside the call |
| `configure.ac:189` | `AC_GNU_SOURCE` obsolete | — | `AC_USE_SYSTEM_EXTENSIONS`, which is what autoconf 2.73 maps it to (`specific.m4`); `AC_PREREQ` 2.59 → 2.60 |
| `configure.ac:475` | `AC_HEADER_STDC` obsolete | — | removed: `STDC_HEADERS` is not used, `AC_CHECK_HEADERS` brings the default includes itself |
| configure | `ld: -single_module is obsolete` | libtool's probe (`libtool.m4`, `lt_cv_apple_cc_single_mod`) prints the linker's line and concludes "no"; the flag only matters for shared libraries, both builds are static | `LT_MULTI_MODULE=1`, libtool's documented switch that skips the probe (result stays "no") |

## How it was checked

- `driver/patches/0001`–`0013` apply to a clean `terceiros/ntfs-3g` and give exactly the edited tree; level 0 passes.
- Product-style build (static osxfuse libfuse, x86_64): the changed files recompile with **0 warnings**.
- Level 1 rebuilt everything from scratch against fuse-t, autogen and configure included: **no warning** in
  `build/fuse-t/build.log` (the probe now prints `checking for -single_module linker flag... no`), and its tests pass:
  57 ok, 0 failed, 6 skipped.
- With the patched driver, on disposable images and the loaded kext: detached mount (launcher returns at once; driver
  parent 1, cwd `/`, stdin `/dev/null`; exits on unmount); `system.ntfs_ea` set on a new file goes through
  `ntfs_need_ea()` and reads back byte for byte, `$EA_INFORMATION` 8 bytes and `$EA` 20 bytes on disk; patch 0012's
  stale-handle and `tar` tests; `scripts/estresse.py` 1500 operations with two option sets, no divergence; `ntfsfix -n`
  clean on every image.

## Not done (osxfuse's libfuse, `build/libfuse.log`)

- `pthread_setugid_np` is deprecated (`threadid.c`, reported 90 times): Apple discourages per-thread security
  contexts and offers no drop-in replacement, so it is a design change in how libfuse acts as the calling user.
- `AC_PROG_LIBTOOL` is obsolete in its `configure.ac` (would be a kext patch). Its `-single_module` line is gone with
  `LT_MULTI_MODULE=1`.

## How to revert

Delete `driver/patches/0013-sem-avisos-de-compilacao.patch` and the `LT_MULTI_MODULE=1` settings, rebuild
(`bash scripts/compilar.sh`) and reinstall.
