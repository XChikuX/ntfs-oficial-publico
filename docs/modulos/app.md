# NTFS Oficial app (phase 2)

SwiftUI menu bar app (macOS 14+), with no Dock icon. Design approved in
[`design/DESIGN_FASE2_APP.md`](../design/DESIGN_FASE2_APP.md). The app **does not touch the driver**: it lists disks, calls actions
and shows state. Version read from the Info.plist `CFBundleShortVersionString` (since 0.2.3; `Config.versao` in `app/Sources/NTFSOficial/Shared/Config.swift`).

## Structure (`app/`, Swift package with no external dependencies)

| Target | What it has |
|---|---|
| `NTFSOficialMotor` (no SwiftUI, testable) | `Discos/` (DiskArbitration: `MonitorDeDiscos`, `Disco`, mount/unmount/eject with "force"), `Ferramentas/` (`Administrador`, `CaminhosDriver`, `OperacoesDeDisco` = verify/repair/format, `ValidacaoNome`, `InterpretacaoProbe`), `Preferencias/` (driver plist), `Conflitos/` (other NTFS drivers) |
| `NTFSOficial` (app) | `App/` (entry, `EstadoApp`, `--listar`), `Features/Menu`, `Discos`, `Formatar`, `Preferencias`, `Avisos` (NSAlert alerts), `Shared/Config.swift`, `Shared/Texto.swift` (English strings in code) |
| `NTFSOficialMotorTests` | 18 tests (valid disk identifier included): volume name (3 formats), escaping of the administrator command, preferences (test plist), conflicts (temporary folder), probe codes, reason file, NTFS classification; one test with a disk image (optional) |

## How it works

- **Disk list:** `MonitorDeDiscos` registers the DiskArbitration callbacks on the main run loop and publishes `[Disco]`.
  A disk is included if its type is `ntfsoficial`/`ntfs`; unmounted only if the content is `Windows_NTFS` (the GUID `EBD0A0A2…` is also
  used by exFAT/FAT, so it is not enough on its own). Space and read-only come from `statfs`. The reason for read-only comes from
  `/private/var/tmp/ntfsoficial/<disk>.motivo` (written by the mount dispatcher); read-only with type `ntfs`
  (Apple) = "other driver". Reasons (`MotivoSoLeitura` in `Disco.swift`): `hibernado`, `cache-windows` (Windows Fast Startup, new in 0.2.3) and `sujo`. The list is re-read every 15 s (`Config.intervaloAtualizacao`) to refresh the free space.
- **Badge and explanation in the disk detail:** the read-only badge shows the reason ("Read-only — Windows Fast
  Startup" in the new case). Under the badge there is an explanation line (`.callout`, secondary
  color, `Formatacao.explicacao`) with the same text as Verify: `verHibernado`, `verCacheWindows` (tells you to use
  Restart in Windows or `powercfg /h off`) and `verSujo`.
- **Version:** `Config.versao` reads the app's Info.plist, which `scripts/montar-app.sh` writes with the `VERSAO` from
  `scripts/config.sh`; under `swift run` (no Info.plist) it shows "dev". Up to 0.2.2 it was fixed and the footer showed 0.1.1.
- **Mount/unmount/eject:** DiskArbitration, no password. If it fails, the alert shows the dissenter's text and offers
  "Force" (red button).
- **Verify:** unmounts, runs as administrator `ntfs-3g.probe --readwrite` + `ntfsrecover -n` (only if the probe says
  dirty) + `ntfsfix -n`, interprets (0 clean, 14 hibernated or Windows cache, 15 dirty, other = error), remounts. It does not
  change the disk.
- **Repair:** asks for confirmation, unmounts, `ntfsrecover` (replays the Windows journal) and, if that works or the
  journal was not dirty, `ntfsfix`; remounts. Hibernated: refuses without changing anything. Since 18/10/2026 **without**
  `ntfsfix -d`: `ntfsfix` marks the volume for Windows `chkdsk`, and clearing that mark hid the problem (the
  driver does not need it to mount). `ntfsrecover` has a 60 s limit (`alarm 60`), because it can loop
  on an odd journal. It is not a `chkdsk`; for serious damage, the alert says to use `chkdsk /f` in Windows.
- **Format:** NTFS with our `mkntfs -Q -F -L` (administrator); exFAT and FAT32 with `diskutil eraseVolume` (no
  administrator, and `diskutil` itself unmounts/remounts). The sheet requires ticking the box and a valid name.
- **Administrator:** `NSAppleScript` with `do shell script … with administrator privileges` (standard macOS password prompt, no
  permanent service). It runs on the main thread, so the app window stays frozen while the password prompt is open.
- **Driver preferences:** reads `/Library/Preferences/com.danielmanske.ntfsoficial.plist` (no file: defaults);
  "Apply" writes all the keys in a single `defaults write … && …` (one password). They apply to the next disk mounted.
  Since 18/10/2026: automatic recovery defaults to on (replays the Windows journal) and there is the SFM-style names
  setting (`EnableSFMConversions`, see `docs/modulos/metadados-e-nomes.md`).
- **Warnings:** on opening and when the list changes, `Conflitos.detectar()` looks for Tuxera, Paragon and macFUSE+ntfs-3g; the alert
  appears once per session.
- **Screens (redesign of 17/10/2026, target screens in `identidade/telas/`):** Manager with a sidebar (symbol + name,
  "Devices", shortcut to Settings) and a detail view in cards (`Features/Discos/components/`: storage, collapsible technical
  details, maintenance with "Other actions" = unmount/format). Settings with a sidebar that scrolls to the card
  (`Features/Preferencias/components/`) and a Cancel/Apply changes footer. The Settings window stays alive between
  openings (`onAppear` does not run again); on closing, it goes back to the top and discards what was not applied.
- **Icons:** `montar-app.sh` copies from `identidade/` into `Contents/Resources` the `AppIcon.icns` (`CFBundleIconFile`),
  `BarraTemplate.png`/`@2x` (menu bar, template image; with a read-only disk, `IconeBarra` draws a "!" in the
  corner) and `simbolo-colorido.png`. Without the files (`swift run`), it falls back to SF Symbols.
- **Language:** the app is English only. `Texto.t(.key)` returns the string from an exhaustive `switch` (a missing string is a
  compile error).

## Commands

```bash
cd app && swift build            # build
cd app && swift test             # tests (18; 1 skips without an image)
NTFS_OFICIAL_TESTE_IMAGEM=<image in build/teste/> swift test   # includes the test with an attached disk
bash scripts/montar-app.sh       # release + build/out/NTFS Oficial.app (Info.plist, ad-hoc signature)
build/out/NTFS\ Oficial.app/Contents/MacOS/NTFSOficial --listar  # diagnostics: prints the NTFS disks and exits
```

## Limits

- Flows that ask for a password (verify, repair, format NTFS, apply preferences) and the graphical interface were not
  exercised in an automated test: only the code and the assembled commands (pure tests).
- An **unmounted** NTFS disk on a GPT partition only appears if macOS reports `Windows_NTFS`; a GPT partition with the generic
  GUID is left out (it may be exFAT).
- "Open at login" uses `SMAppService.mainApp`, which requires the app installed in `/Applications` (the installer copies it).
- The menu bar icon with a warning ("!") and dark mode were not checked on screen.
- There is no updater, license screen or "Report a problem" (out of scope).
