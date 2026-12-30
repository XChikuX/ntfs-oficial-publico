# Fix: a kext started by something else stayed without its settings, and an injected kext never started (10/12/2026)

Two changes that need no new kext (no new approval or restart): `kext/patches/0011-ajustes-com-kext-ja-carregado.patch`
(the `load_ntfsoficial` helper) and `pacote/desmontar-ao-desligar.sh` (the startup service).

## Symptom

Intel Hackintosh, macOS 26.7.3, OpenCore REL-109, `ntfsoficial.kext` 0.1.2 added to `EFI/OC/Kexts` and `Kernel → Add`
(option B of [`operacao/HACKINTOSH.md`](../operacao/HACKINTOSH.md)), package not installed:

- after a restart, `kmutil showloaded --list-only | grep ntfsoficial` showed nothing and
  `sysctl vfs.generic.ntfsoficial.version.number` gave `unknown oid`;
- `kmutil showloaded --show unloaded --list-only` did list it: in the boot kernel collection
  (`0xffffff80069f4000`), load index 0, never started;
- after `sudo kmutil load -b com.danielmanske.ntfsoficial.filesystems.ntfsoficial` it ran (index 206, version
  0.1.2), but `tunables.allow_other` and `tunables.admin_group` were both 0.

## Causes

1. **Nothing starts the kext by itself.** It is plain C (`MODULE_START = fuse_start`), with no IOKit class and no
   `IOKitPersonalities`. The kernel starts a kext on its own when one of its personalities matches; every other kext
   on that EFI has personalities, and that, not `OSBundleRequired`, decided who ran. Four kexts without
   `OSBundleRequired` (IntelBTPatcher, IntelBluetoothFirmware, SMCAMDProcessor, SMCRadeonGPU) were running, while two
   with `Root` (AppleMCEReporterDisabler, UTBMap, codeless) were not. In the product, `load_ntfsoficial` starts it when
   the first NTFS disk mounts; with the package missing, nothing did.
2. **The settings were tied to the load.** In osxfuse's `load_osxfuse` (`support/load_osxfuse/main.c`), a kext that
   is already loaded with the right version goes straight to `kext_configure`. The admin group (osxfuse) and
   `allow_other=1` (kext patch 0004) are set only in `fuse_kext_load()`, right after this program loads the kext
   itself. Whenever something else started it (OpenCore plus a later load, `kmutil load` by hand), both stayed at 0, and
   a mount the Finder starts as the user fails with EPERM on `allow_other`.

## What Tuxera does

Not checked with REA for this fix.

## Fix

- `kext/patches/0011-ajustes-com-kext-ja-carregado.patch`: `ntfsoficial_ajustes()` in `load_osxfuse/main.c` sets the
  admin group and `allow_other=1`, called from `kext_configure`, so on every run (the program is setuid root). The
  original settings in `fuse_kext_load()` stay; after a load they are simply set twice.
- `pacote/desmontar-ao-desligar.sh` (LaunchDaemon `com.danielmanske.ntfsoficial.desmontar`, runs as root at startup):
  at startup it runs `load_ntfsoficial` once, in the background so shutdown handling is not delayed. Code 0: loaded
  and set up. 1 (needs approval) or 2 (not found): logged, no retry. Anything else is retried up to 6 times, 10 s
  apart, because early in boot the system's kext service may not answer yet. Skipped when `DisableDriver = 1`.
  `desmontar-ao-desligar.sh --carregar` does the same once by hand. Results go to the system log through `logger`
  (tag `ntfsoficial`, which `log show --style compact` does not print): read them with
  `/usr/bin/log show --last boot --style compact --predicate 'process == "logger" AND eventMessage BEGINSWITH "startup:"'`.
- `scripts/testar-fontes.sh` (level 0) now compiles the patched `load_ntfsoficial` from the prepared sources.

Not done: a personality in the kext's `Info.plist` (`IOClass` `IOService`, `IOProviderClass` `IOResources`), which
would let the kernel start the kext with no helper at all. It changes the kext (new approval for option A), and its
effect on unloading (uninstall, version swap in `load_ntfsoficial`) is not known. It can be tried without
rebuilding, by editing the `Info.plist` of the copy in `EFI/OC/Kexts`.

## How it was checked

- The patch applies on top of the 8 tracked kext patches after `preparar-fontes.sh`'s name replacement, with no reject
  file. The helper compiles with `clang -std=gnu17 -Wall -Wextra -Werror` (with and without macFUSE mode), and the
  binary writes `vfs.generic.ntfsoficial.tunables.admin_group` and `.allow_other`.
- The startup function was run against a fake `load_ntfsoficial` returning scripted codes: 0 (logged, done), 1 and 2
  (logged, no retry), 255 twice then 0 (loaded on the 3rd try), 255 six times (gives up and logs the code), helper
  missing (logged). In service mode, SIGTERM during the retries still unmounts and exits within 1 s.
- **Real boot (10/12/2026, 15:34, the Hackintosh above, package installed, kext also injected by OpenCore):** the
  service logged `startup: kext loaded and set up (try 1)` at 15:34:47.5. `kernelmanagerd` resolved the request for
  `/Library/Filesystems/ntfsoficial.fs/Contents/Extensions/ntfsoficial.kext` to the copy already in the boot kernel
  collection ("in loaded boot kernel collection") and started it. The service's run and the first two mounts called
  `load_ntfsoficial` within the same second; all succeeded. Afterwards `allow_other = 1`, `admin_group = 80`, and both
  NTFS volumes mounted read/write through NTFS Oficial.

## How to revert

Delete `kext/patches/0011-ajustes-com-kext-ja-carregado.patch`, and in `pacote/desmontar-ao-desligar.sh` remove
`carregar_kext`, the `--carregar` option and the `carregar_kext &` line. Rebuild (`bash scripts/compilar.sh`) and
reinstall.
