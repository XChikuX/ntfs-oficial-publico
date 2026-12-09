# Fix: the 0.2.0 kext only loaded on macOS 27 (19/10/2026)

Version 0.2.1. Plan, evidence and review: `docs/planos/KEXT_SO_CARREGA_NO_MACOS_27_2026-10-19.md` (private
repository).

## Symptom

`NTFS-Oficial-0.2.0.pkg` installed on a Hackintosh PC (Intel `x86_64`, macOS 26.6.2, kernel 25.6.0, OpenCore):

- the NTFS disks **vanished from the Finder** (before, they showed up read-only through Apple's NTFS);
- **nothing appeared** in Settings → Privacy & Security to approve;
- the 4 internal Windows disks showed up with the name `WARNING: Dirty volume mount was forced by the 'force' mount
  option.` (`diskutil info`).

`/private/var/log/ntfsoficial-instalacao.log`:

```
Unable to resolve dependencies: 'Kext com.danielmanske.ntfsoficial.filesystems.ntfsoficial v0.1.1 ...'
names a dependency on 'com.apple.kpi.mach', but could not find version compatible with '27.0.0'.
WARNING: kext did not load (needs approval in Settings and a restart)
```

## Causes

1. **SDK KPI.** The osxfuse kext's `Info.plist` sets the KPI versions (`OSBundleLibraries`) to
   `VERSION_MAJOR.0.0`, and `VERSION_MAJOR` comes from `libkern/version.h` in the **SDK of whoever builds it**. Built with
   Xcode 27, the kext asked for `com.apple.kpi.* 27.0.0`; macOS 26 offers `25.6.0`, and `kmutil` refuses the kext before the
   approval step. The original osxfuse did not have the problem because it produced one kext per macOS version; ours uses
   a single kext, in a fixed folder (`kext/patches/0003`). It applied to every macOS before 27, Mac or Hackintosh.
2. **Without the kext, the package kept the disk.** Detection (`ntfsoficial.util -p`) recognized the volume, macOS
   picked our package instead of Apple's NTFS, and the mount failed without the kext: the disk stayed unmounted.
3. **Label with the warning.** Detection read the label with `ntfslabel -f`, merging stdout and stderr; with a dirty disk,
   `ntfslabel` writes the warning `Dirty volume mount was forced…` to stderr before the label.
4. **Wrong message in the installer.** Any load failure became "needs approval".

## Fix

- `scripts/config.sh`: `KPI_MINIMO="23.0.0"` and `MACOS_PKG_MINIMO="14.0"` side by side (both are macOS 14 =
  Darwin 23). `montar-instalador.sh` now uses the value from `config.sh`.
- `kext/patches/0006-kpi-minima-fixa.patch`: the kext's `Info.plist` uses `NTFSOFICIAL_KPI_MINIMO` (and stops with `#error`
  if it is not set); `scripts/compilar-kext.sh` passes `INFOPLIST_PREPROCESSOR_DEFINITIONS="KERNEL NTFSOFICIAL_KPI_MINIMO=…"`
  and, at the end, checks with `PlistBuddy` that the 5 `OSBundleLibraries` came out as `KPI_MINIMO`.
- `ferramentas/ntfsoficial_util/executar.c`: `executar_so_stdout` (stderr to `/dev/null`); `ler_rotulo` uses this
  form, with a 512-byte buffer. The other uses still merge stderr (the mount looks for "hibernated" in it).
- `ferramentas/ntfsoficial_util/detectar.c`: after `ntfs-3g.probe` accepts, it runs `load_ntfsoficial`; if that
  fails (1 = needs approval, 2 = kext not found, 255 = other failure), it answers "not recognized" and the disk stays
  with Apple's NTFS (read-only).
- `pacote/instalador/postinstall`: compares the kext's KPI with the kernel (`uname -r`) and, from the
  `load_ntfsoficial` exit code, tells "incompatible macOS", "needs approval" and "did not load (code N)" apart, with
  `kmutil print-diagnostics` in the log.
- `VERSAO_KEXT` stays `0.1.1`: the kext code did not change, only the `Info.plist`.
- `ferramentas/ntfsoficial_util/montar.c` (found in the Hackintosh test, fixed before publishing): the file owner was
  the owner of `/dev/console`, which at boot (before login) is `root` or `_windowserver`; `git` refused
  repositories on those disks ("dubious ownership"). The mount now passes `uid=99,gid=99` (`DONO_DESCONHECIDO` in
  `comum.h`) when macOS does not send `uid=`/`gid=`. 99 is macOS's "unknown": the kernel shows it as whoever is
  looking (`bsd/vfs/kpi_vfs.c`, `vnode_attr_handle_uid_and_gid`, in the open source xnu), so each person sees the
  files as their own. A `chown` to another owner does not error (NTFS-3G comes with `silent`). To undo: restore the previous
  `dono()` function in `montar.c`.

The 232 kernel symbols the kext uses exist in the KPI export lists of macOS 12 through 26, on `x86_64` and
`arm64e` (checked against the `config/*.exports` lists in Apple's open source xnu).

## Verification

Built on the Hackintosh PC (Intel, macOS 26.6.2, Xcode 26.5, SDK `macosx26.5`) on 19/10/2026:

- `bash scripts/compilar.sh` with no error; `compilar-kext.sh` confirmed the 5 `OSBundleLibraries` = `23.0.0`.
- Kext `x86_64 arm64e`, `CFBundleVersion 0.1.1`; the same `23.0.0` in the kext inside `NTFS-Oficial-0.2.1.pkg`
  (`pkgutil --expand-full`), with `os-version min="14.0"`.
- `kmutil print-diagnostics -p` on the built kext: `Dependencies: OK` (with 0.2.0: "could not find version
  compatible with '27.0.0'"). The other warnings are about owner (build folder; the installer sets `root:wheel`) and the
  ad-hoc signature, the same as in 0.2.0.
- The 232 kernel symbols exist from macOS 12 to 26, on both architectures (exit 0).
- No binary with `libintl` (see below).

Installed on the Hackintosh (details in the plan):

- Installer log: `load_ntfsoficial = 1`, `kmutil load = 27` ("not approved to load"), `WARNING: needs approval…`; the
  request appeared in Privacy & Security.
- Before approving: the 4 disks came back to the Finder read-only through Apple's NTFS, with the right names; log
  `kext did not load (load_ntfsoficial = 1), left to Apple's NTFS`.
- After approving and restarting: kext `0.1.1` loaded (x86_64), `allow_other: 1`; a test image mounted by itself
  through NTFS Oficial and wrote 30 MB identically as an ordinary user.
- Finding in the test: the 4 real disks of that PC had the `VOLUME_IS_DIRTY` flag (Windows asks for a chkdsk) with a clean
  journal and no hibernation. In that case NTFS-3G mounts with write access, because it ignores the flag on purpose, and the
  commercial driver the project is compared with does the same. **Decision (19/10/2026): do the same** — mount with write
  access and do not clear the flag from the Mac (not even in Repair). No code change.
- Real disks cleared: first, `ntfsfix -n` (read-only) with no error on all 4. After the restart, all 4 mounted by themselves through
  NTFS Oficial, with write access and the right names; writing, reading and deleting a small file worked; the flag stayed the same
  after unmounting (checked on 3 of the 4: one did not unmount because macOS was using the disk).
- Final 0.2.1 package (with the owner fix, SHA-256 `a08bc259…`) on the Hackintosh: macOS asked for approval again and,
  until approved, the disks stayed with Apple's NTFS; afterwards, the 4 internal disks mounted at boot through NTFS Oficial with
  `uid=99`, show up as the user's (`ls -ln` = 501) and `git` works in a repository inside them.

### Finding when building on the Intel Mac

The arm64 NTFS-3G link failed with `Undefined symbols: _libintl_setlocale`. Homebrew on Intel lives in `/usr/local`,
configure found the gettext `libintl.h` (`HAVE_LIBINTL_H 1`), which swaps `setlocale` for `libintl_setlocale`, but
NTFS-3G does not link `libintl` (and Homebrew's only exists in `x86_64`). On the Apple silicon Mac the header is not found:
the 0.2.0 binaries use the system `setlocale`. `compilar-usuario.sh` passes `ac_cv_header_libintl_h=no` to the
NTFS-3G configure, and both Macs produce the same binary. To undo: remove that variable from the configure line.

## How to revert

Restore `kext/patches/0006-kpi-minima-fixa.patch` and the `INFOPLIST_PREPROCESSOR_DEFINITIONS` line of
`compilar-kext.sh` (the kext goes back to asking for the SDK's KPI: it only loads on the macOS of the Xcode's version). The load in detection goes away
by removing the call to `carregar_kext` in `detectar.c`.
