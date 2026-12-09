# Fix: a disk with Windows Fast Startup showed up as "disconnected without ejecting" (27/10/2026)

Version 0.2.3. The kext stays 0.1.2: no approval or restart needed. Full Tuxera comparison:
[../planos/CONFERENCIA_TUXERA_INICIALIZACAO_RAPIDA_2026-10-27.md](../planos/CONFERENCIA_TUXERA_INICIALIZACAO_RAPIDA_2026-10-27.md).

## Symptom

On the Hackintosh (26 and 27/10/2026, app 0.2.2, kext 0.1.2), after using **Shut down** in Windows with Fast Startup
on, the 3 NTFS disks mounted read-only (right), but the app showed "Read-only — disconnected without ejecting"
(wrong). `ntfsoficial.util` log:

```
mount /dev/disk2s2: probe = 14 (Windows cache)
recover /dev/disk2s2: ntfsrecover = 1
  ** Fast restart mode detected, data could be lost … --kill-fast-restart to bypass
mount /dev/disk2s2 on /Volumes/DADOS 1 1TB: mounted read-only (dirty disk)
```

A separate finding: the footer and Settings showed "0.1.1" with the app at 0.2.2.

## Cause

1. The util classified it right (`$LogFile` journal version 2.0 = "Windows cache"), but the reason file
   `/private/var/tmp/ntfsoficial/<disk>.motivo` only accepted "hibernado" or "sujo" (`gravar_motivo` in
   `ferramentas/ntfsoficial_util/montar.c`), and wrote "sujo". The app only knew those two
   (`MotivoSoLeitura` in `app/Sources/NTFSOficialMotor/Discos/Disco.swift`) and showed the "dirty" text.
2. In that case the util ran `ntfsrecover` every time, knowing it refuses 2.0 without `-k`, and logged an
   error ("ntfsrecover = 1").
3. The right text (`verCacheWindows`) only appeared in the result of **Verify**, not in the disk's badge.
4. `Config.versao` (`app/Sources/NTFSOficial/Shared/Config.swift`) was fixed; the installed app's `Info.plist` said 0.2.2.

## What Tuxera does

It replays the 2.0 journal (its own replay, `ntfs_jnl_play`) and mounts with write access, without warning. Summary, addresses and the arithmetic
are in the [comparison](../planos/CONFERENCIA_TUXERA_INICIALIZACAO_RAPIDA_2026-10-27.md).

**Decision (27/10/2026, the comparison's recommendation, followed in the fix Daniel asked for): here it stays read-only.** With dual boot, Windows resumes with the old metadata and
may ignore or overwrite what the Mac wrote. The cost of staying read-only is using Restart in Windows.

## Fix

- `montar.c`: new reason `MOTIVO_CACHE_WINDOWS`. On the 2.0 journal (`SUJEIRA_CACHE_WINDOWS`) it mounts read-only straight away,
  **without running `ntfsrecover`**, and writes `cache-windows`. File contract: `hibernado`, `cache-windows` or `sujo`
  (no file = mounted with write access). When the driver falls back to read-only by itself, or exits with 14, the output "Metadata
  kept in Windows cache" also becomes `cache-windows` (`motivo_pela_saida`, `nome_do_motivo`).
- Util warning: "Windows was shut down with Fast Startup…", with what to do: in Windows, use Restart (not
  Shut down) to come to the Mac, or turn off Fast Startup (`powercfg /h off`, Command Prompt as
  administrator) and use Shut down. The "recovery failed" warning no longer talks about the cache.
- App: `MotivoSoLeitura.cacheWindows` (`cache-windows`); badge "Read-only — Windows Fast Startup"; an explanation line under the badge in the disk detail (`DetalheDoDiscoView.swift`,
  `.callout`, secondary color) with the Verify text for hibernated, Fast Startup
  and dirty (`Formatacao.explicacao`); `verCacheWindows` revised to say to use Restart or `powercfg /h off`.
- `Config.versao` reads `CFBundleShortVersionString` from the Info.plist (written by `scripts/montar-app.sh` with the `VERSAO`
  from `scripts/config.sh`); "dev" under `swift run`.
- `scripts/testar-casos-especiais.sh` also checks the reason file: hibernated → `hibernado`, dirty → `sujo`,
  cache → `cache-windows`.

## How it was checked

On 27/10/2026, on the main Mac (Apple silicon, macOS 27, kext 0.1.2 loaded), without installing (no `sudo` in the session):

- App `swift test`: 19 tests, 0 failures (1 skipped, as before); `testLerMotivo` reads `cache-windows` → `.cacheWindows`.
  `swift build -c release` with no warnings.
- New util (`build/out/bin/ntfsoficial.util` called as `mount_ntfsoficial`, with the driver, the probe and `ntfsrecover`
  installed, which did not change) on 100 MB images attached without mounting, created as in `testar-casos-especiais.sh`:

  | Image | Util log | Writes? | Reason file |
  |---|---|---|---|
  | 2.0 journal (`criar-journal-sujo.py … 2.0`) | `probe = 14 (Windows cache)`, **no** `ntfsrecover` line, `mounted read-only (cache-windows)` | no (Read-only file system) | `cache-windows` |
  | `hiberfil.sys` with "hibr" | `probe = 14 (hibernated)`, `mounted read-only (hibernated)` | no | `hibernado` |
  | recoverable dirty 1.1 journal | `probe = 15`, `ntfsrecover = 0`, `Windows journal replayed` | yes | no file |

- Package `NTFS-Oficial-0.2.3.pkg` opened with `pkgutil --expand-full`: the same 37 files as 0.2.2; the util has
  "cache-windows", the app says 0.2.3 in `Info.plist` and no longer has "0.1.1" in the binary; kext 0.1.2.

Not checked here: the full `testar-casos-especiais.sh` (needs the package installed), the app screen with the new badge and
explanation, and the real Hackintosh case (Shut down in Windows with Fast Startup → right badge; Restart →
disks with write access).

## How to revert

Return `montar.c`, `Disco.swift`, `DetalheDoDiscoView.swift`, `Formatacao.swift`, `Texto.swift`, `Config.swift` and
`testar-casos-especiais.sh` to the commit before 0.2.3 (`git revert`). The wrong "disconnected without ejecting" text comes back
and `ntfsrecover` runs for nothing. To write to those disks without changing the code, there is no safe shortcut: use Restart in
Windows.
