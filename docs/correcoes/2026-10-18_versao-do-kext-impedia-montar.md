# Fix: no disk mounted after installing 0.1.1 (18/10/2026)

## Symptom

Every mount failed, from the Finder and running the driver by hand. In the log (`subsystem == "com.danielmanske.ntfsoficial"`):

```
mount /dev/disk4s1 on /Volumes/TESTE MODOS failed (code 21): mount_ntfsoficial: the loaded NTFSOficial
kernel extension has a mismatched version
```

Found on 18/10/2026, when mounting an image to measure speed. 0.1.1 was installed on 17/10/2026 at 20:09
(date of the files in `/Library/Filesystems/ntfsoficial.fs/Contents/Resources/Support/`); since then, nothing mounted.

## Cause

| Piece | Version |
|---|---|
| Loaded kext (the one approved on 17/10) | 0.1.0 (`sysctl vfs.generic.ntfsoficial.version.number`) |
| Installed `Support/mount_ntfsoficial` and `load_ntfsoficial` | 0.1.1 |

- Commit `db06593` raised `VERSAO` in `scripts/config.sh` to 0.1.1, and it went into everything, including the kext
  (`OSXFUSE_VERSION_LITERAL`, through `scripts/preparar-fontes.sh` and `scripts/compilar-kext.sh`).
- The new kext ended up different from the approved one, and `instalar.sh` kept the approved one (correct: a new kext requires approving and
  restarting).
- `mount_ntfsoficial` compares the loaded kext's version with its own and refuses if they differ
  (`check_kext_status`, `mount_osxfuse.c:668-678`; `load_ntfsoficial` does the same).

## What Tuxera does (REA)

Tuxera 2027.0.1's `mount_tuxera_ntfs` has the same check ("the loaded Tuxera NTFS kernel extension has a
mismatched version", `0x1000030fb`), but against the version of the **kext**, `2023.5.23` (`0x100003ee1`; also in
`load_tuxera_ntfs` and in `sysctl tuxera_ntfs.version.number`), and not against the package's (2027.0.1). That is, there the kext's version
is already separate from the product's.

## Fix

- `scripts/config.sh`: a version of its own for the kext, `VERSAO_KEXT="0.1.0"`, separate from the package and app `VERSAO`. It only changes
  when the kext code changes (the same day it went to 0.1.1, with `kext/patches/0005-renomear-volume.patch`).
- `scripts/preparar-fontes.sh` (`OSXFUSE_VERSION_LITERAL`) and `scripts/compilar-kext.sh` (`OSXFUSE_VERSION`) use
  `VERSAO_KEXT`. The kext, libfuse and `load_`/`mount_ntfsoficial` now always have the same version.
- To get mounting back without reinstalling everything: `build/corrigir-versao.command` swaps only the two installed helpers
  for the ones built with 0.1.0 (without touching the kext).

## Verification

- `strings` on the built helpers: 0.1.0 (arm64 and x86_64), the same as the loaded kext's `sysctl`.
- Mounting after swapping the helpers: see `docs/planos/PENDENCIAS.md`.

## How to revert

Put `${VERSAO_KEXT}` back to `${VERSAO}` in `scripts/preparar-fontes.sh` and `scripts/compilar-kext.sh` (the
problem comes back whenever `VERSAO` changes without swapping the approved kext).
