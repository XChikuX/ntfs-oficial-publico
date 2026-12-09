# Fix: the Hackintosh restarted (kernel panic) when another Mac opened an NTFS disk over the network (20/10/2026)

Version 0.2.2, kext 0.1.2 (`kext/patches/0007-sem-leitura-nem-escrita-e-so-leitura.patch`). The same kext carries the
fix for the disk that hung when a program was killed ([2026-10-20_disco-travado-ao-encerrar-programa.md](2026-10-20_disco-travado-ao-encerrar-programa.md)).

## Symptom

From the Hackintosh to the MacBook Air, file sharing worked. From the MacBook Air to the Hackintosh, it gave a
"network error": the Hackintosh went down and restarted. The panic report (Hackintosh, macOS 26.6 `25G83`, `MacPro7,1`):

```
panic(cpu 4 caller 0xffffff7f96975a8d): ntfsoficial: What kind of a flag is this (208000)?
Panicked task 0xffffff9178af29a0: 5 threads: pid 35251: smbd
  … com.danielmanske.ntfsoficial.filesystems.ntfsoficial : _fuse_isnoreadahead
  … com.danielmanske.ntfsoficial.filesystems.ntfsoficial : _fuse_biglock_vnop_open + 0x5c
  … mach_kernel : _vn_open_auth + 0x9ce
  … mach_kernel : _open + 0x187
Kernel Extensions in backtrace: com.danielmanske.ntfsoficial.filesystems.ntfsoficial(0.1.1)
```

(`_fuse_isnoreadahead` is just the nearest exported symbol: the real function is `fuse_vnop_open`, with the flag
translation built in.)

The first panic of the day (14:12, also `smbd`) has the flag `0x8100`; the second (19:14), the `0x208000` above. Both with the
system up for more than 4 h (uptime 16099 s and 17844 s).

Checked on 22/10/2026 on the x86_64 kext of Release 0.2.1, UUID `71E49789-…` (the same as in the report; `otool -tV`,
file addresses = report address − base `0xffffff7f9696b000`):

- `0x…71824 − base = 0x6824`: the instruction right after the `callq _fuse_vnop_open` in `_fuse_biglock_vnop_open`
  (`0x67c8 + 0x5c`).
- `0x…75a8d − base = 0xaa8d`: the `callq _panic` at `0xaa88` is the **last instruction** of `_fuse_vnop_open` (`panic` does not
  return), so the return address falls at the start of the next function, `_fuse_isnoreadahead` (`0xaa8d`). That is why the
  report shows that name with no `+ offset`.
- The branch to `panic` is the built-in translation: `mode & 3 == 0` and `mode != 0` → `jne 0xaa7c` → `panic`.

## Cause

1. What serves the network is the `smbd` of the Mac that **shares**. When browsing folders, it opens files just to
   watch for changes: `O_EVTONLY | O_SYMLINK`. That is why it only failed from the MacBook Air to the Hackintosh: in the other
   direction the server is the MacBook Air, and nothing goes through an NTFS disk.
2. The kernel removes read and write from those opens when the process has turned on the
   `IOPOL_VFS_DISALLOW_RW_FOR_O_EVTONLY` policy, which `smbd` turns on (xnu, `bsd/vfs/vfs_syscalls.c`, `open1`):
   ```c
   if ((flags & O_EVTONLY) && proc_disallow_rw_for_o_evtonly(p)) {
       flags &= ~(FREAD | FWRITE);
   }
   ```
3. The arithmetic: `0x208000 = 0x200000 (O_SYMLINK) + 0x8000 (O_EVTONLY)` and `0x8100 = 0x8000 (O_EVTONLY) + 0x100
   (O_NOFOLLOW)`, both without `FREAD (0x1)` and without `FWRITE (0x2)` (values from `sys/fcntl.h`). Without the policy, an
   `O_RDONLY` would arrive with `FREAD`: the kernel adds 1 (`FFLAGS(oflags) = oflags + 1`, `sys/fcntl.h` from Kernel.framework),
   and would give `0x8101`.
4. osxfuse 3 (`kext/osxfuse/fuse_file.h`, `fuse_filehandle_xlate_from_fflags`) only accepted "no read and no
   write" if the flag was exactly 0; any other value fell into `panic("… What kind of a flag is this (%x)?")`.
   The function is used in open, close and ioctl.

**The same path is reachable with no privilege at all, by any program:** `open(file, O_EXEC)`. The kernel's `FFLAGS`
does not set `FREAD` when there is `O_EXEC` (`sys/fcntl.h`: "O_EXEC turns off FREAD/FWRITE"), and NTFS files
show up as `rwxrwxrwx`. That is, up to 0.2.1 any `O_EXEC` open on an NTFS disk took the Mac down, including on the
main Mac. It is not a Hackintosh thing.

## What Tuxera does (REA, Tuxera NTFS 2027.0.1, arm64e kext)

- The text exists, but as a **warning**, not a panic: `"Tuxera NTFS: What kind of a flag is this (%x)?\n"` at `0x27e1`,
  used only by `FUN_0000bfc8` (close) and `FUN_0000ea2c` (open), calling `_IOLog`.
- Open (`FUN_0000ea2c`, instructions checked in REA):
  ```
  0xeb14  tbz  w23, #0x1, …     ; FWRITE?
  0xeb18  tbz  w23, #0x0, …     ; FREAD?
  0xeb1c  mov  w26, #0x2        ; both: FUFH_RDWR
  0xeb24  ubfx w26, w23, #1, #1 ; only FWRITE: FUFH_WRONLY
  0xeb28  tbnz w23, #0x0, …     ; only FREAD: FUFH_RDONLY
  0xeb30  cbnz w23, 0xeb44      ; flag other than 0: skips the warning
  0xeb34…0xeb40  _IOLog(0x27e1) ; warning only with flag 0
  0xeb44  mov  w26, #0x0        ; FUFH_RDONLY
  ```
  No read and no write becomes **read-only**, with no panic. The warning only comes out with flag 0 (the opposite of osxfuse, which was
  silent on 0).
- Close (`FUN_0000bfc8`, decompiled): the same rule (`if (!isdir && fflag == 0) _IOLog(…)`, index 0 = read-only),
  so close lands on the same fufh as open.

## Fix

`kext/patches/0007-sem-leitura-nem-escrita-e-so-leitura.patch`: in `fuse_filehandle_xlate_from_fflags`, any flag without
`FREAD` and without `FWRITE` returns `FUFH_RDONLY` (before: only 0; the rest, panic). One change covers the three calls
(open, close, ioctl). Open and close use the same function, so the read fufh count still matches. No
warning in the log: `smbd` opens like this all the time and would fill the log.

- `scripts/config.sh`: `VERSAO_KEXT` 0.1.1 → **0.1.2**, `VERSAO` 0.2.1 → **0.2.2**.
- New kext: macOS asks for approval in Settings → Privacy & Security and a restart.
- **On this Mac, install with `bash scripts/instalar.sh --kext-novo`.** Without the option, `instalar.sh` keeps the approved 0.1.1
  kext and the 0.1.2 helpers refuse to mount ("mismatched version", see
  [2026-10-18_versao-do-kext-impedia-montar.md](2026-10-18_versao-do-kext-impedia-montar.md)).

## Verification

Done on 20/10/2026, on the main Mac, without loading the new kext:

- Build: `bash scripts/compilar.sh` applied 0007; kext `CFBundleVersion 0.1.2`, `x86_64 arm64e`.
- The panic text is gone from the binary: `strings -a … | grep -c 'What kind of a flag'` = **0** in the new kext, 1 in the
  installed one (0.1.1).
- Installer `build/out/NTFS-Oficial-0.2.2.pkg` (first with only 0007, SHA-256 `fb1f3c77…`; the current one, with 0008
  too, `5f16ff9b9cfc8e8d733977fdbc7ac346fb437badd391c989b9065571deb02795`) expanded: kext 0.1.2, `x86_64 arm64e`, without the panic text, `kpi.bsd = 23.0.0`; `load_`/`mount_ntfsoficial` 0.1.2;
  app 0.2.2.
- Test program (`scripts/diagnostico/abrir_so_eventos.c`) on an APFS file: 100 opens of `0x40208000` on the file and
  `0x40308000` on the folder, all with `read()` = `EBADF`. This proves the open reaches the file system without
  `FREAD`, like `smbd`'s.
- NTFS image mounted (kext 0.1.1, listing only): the files show up `-rwxrwxrwx`, so the test's `O_EXEC` is accepted
  and reaches the kext.

**With the new kext loaded (main Mac, macOS 27, Apple silicon, 20/10/2026, 22:19):** `instalar.sh --kext-novo`,
approved and restarted; `sysctl vfs.generic.ntfsoficial.version.number` = 0.1.2; installed kext identical to the built one
(`cmp`).

1. ✅ `bash scripts/testar-abrir-so-eventos.sh` passed: 100 opens of `0x40208000` on the file and `0x40308000` on the folder,
   all with `read()` = `EBADF` (they reached the kext with no read and no write, the panic path), with no panic and no kernel
   warning. The `O_EXEC` link is refused ("Permission denied"), which is acceptable. In the first round the script
   reported 1 `fufh invalid`: it was the line from `log show` itself with its own arguments; the filter now only looks at the
   kernel. The script refuses to run if the loaded kext is not `VERSAO_KEXT`: **with 0.1.1 it takes the Mac down.**
2. ✅ **Real use on the Hackintosh with 0.2.2** (kext 0.1.2 loaded since 20/10/2026, 20:48; checked by Daniel up to
   22/10/2026): from the MacBook Air (Finder → Network), the shared folders on the NTFS disks (DADOS 1 1TB, DADOS 2 1TB and
   3TB) opened, were browsed, and files were opened and copied in both directions, with no restart. No panic
   report in `/Library/Logs/DiagnosticReports` after the two from 20/10/2026 (14:12 and 19:14, kext 0.1.1).

## How to revert

Delete `kext/patches/0007-sem-leitura-nem-escrita-e-so-leitura.patch` and put `VERSAO_KEXT` back to 0.1.1 in
`scripts/config.sh`. The panic comes back with it.
