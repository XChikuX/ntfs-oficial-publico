# Architecture and standards of NTFS Oficial

**In force since 17/10/2026 — structure accepted by Daniel on 17/10/2026 ("you can continue as far as it does not
need a restart").** Rules for any person or AI (Claude, Kiro) who is going to create or change something in this project. Kiro reads the summary in
`.kiro/steering/arquitetura-projeto.md` (always on). Daniel's general project standard:
`docs/ARQUITETURA.md` of the netogofans project.

## 1. Before starting anything

1. **Explain the plan and wait for approval** before any non-trivial change.
2. **Read what already exists:** the index [`docs/README.md`](README.md), the PRD and the design.
3. **No heavy dependency without asking.**
4. **Never test on one of Daniel's real disks** unless he asks: tests use disk images
   created for that, in a temporary folder.
5. **Loading or unloading the kext, touching Tuxera or the Mac's security: only with Daniel's ok.**

## 2. What it is

- Read and write NTFS on macOS, the Tuxera way: **its own FUSE kext + NTFS-3G driver +
  macOS integration + menu app**. Details in [design/DESIGN_KEXT_PROPRIO.md](design/DESIGN_KEXT_PROPRIO.md).
- Macs with Apple silicon and Intel Macs (universal package), macOS 14+; the main one is Daniel's Mac (Apple silicon, macOS 27).
  Hackintosh in [`operacao/HACKINTOSH.md`](operacao/HACKINTOSH.md). No server, no account, no telemetry.

## 3. Code

### 3.1 Structure: one folder per layer

It is not the React standard (`src/features/<module>/`): the project is a kext in C, command-line
tools in C and a SwiftUI app. Each layer has its own folder and its own way of building.

```
ntfs-oficial/
  terceiros/          third-party code as git submodules, no direct changes
    osxfuse/          osxfuse/osxfuse branch archive/osxfuse-3 (common/ headers) — BSD
      kext/           osxfuse/kext — BSD
      support/        osxfuse/support (load_osxfuse, mount_osxfuse) — BSD
      fuse/           osxfuse/fuse (libfuse 2) — LGPL
    ntfs-3g/          tuxera/ntfs-3g — GPL-2
  build/              copy of the sources with the patches + build output (outside git)
  kext/               our kext: patches over terceiros/osxfuse-kext + the ntfsoficial name
  driver/             ntfsoficial driver (lowntfs-3g) + renamed libfuse, statically linked
  ferramentas/        load_ntfsoficial, mount_ntfsoficial, ntfsoficial.util, unmount daemon
  pacote/             ntfsoficial.fs (Info.plist), LaunchDaemon, installer and uninstaller
  app/                Swift package of the menu app
    Sources/NTFSOficialMotor/   disks (DiskArbitration), calling the tools, preferences
    Sources/NTFSOficial/        SwiftUI app (App/, Features/<Screen>/, Shared/Config.swift)
    Tests/NTFSOficialMotorTests/
  scripts/            build everything, sign, install, assemble the .pkg, publish, tests, measurements
    engenharia-reversa/   extract and export the Tuxera binaries with Ghidra (not in the public repo)
  identidade/         brand (icon, symbols, logo, wallpaper) and target screens — see docs/design/DESIGN_SYSTEM.md
  publico/            README, LICENSE and release notes of the public repository
  docs/
```

- **Changes to third-party code** go as patch files in `kext/patches/` and
  `driver/patches/`, applied by `scripts/preparar-fontes.sh` to a copy in `build/src`. That way the upstream code can be
  updated and you can see exactly what changed. The **rename** (osxfuse → ntfsoficial)
  is not a patch: the same script does it from `scripts/config.sh`, and it stops with an error if the rename
  does not take. Missing autoconf macros live in `driver/m4/`.
- **Before deciding how a piece should work, check it against Tuxera with REA** (decompilation by
  Hopper, running `rea` from Terminal.app) and cite the evidence in the patch or the document.
- **Names:** identifier `ntfsoficial`; packages `com.danielmanske.ntfsoficial.*`.
- **Adjustable values in one place:** `scripts/config.sh` (version, names, install paths),
  read by the scripts and generating the C constants; in the app, `Shared/Config.swift`.
- **The kext KPI comes from `KPI_MINIMO` in `config.sh`, never from the SDK** (patch `0006`; `compilar-kext.sh` checks all 5
  `OSBundleLibraries`). It changes together with `MACOS_PKG_MINIMO` (same macOS). 0.2.0 shipped with the SDK 27 KPI and only
  loaded on macOS 27 (`correcoes/2026-10-19_kext-so-carregava-no-macos-27.md`).
- One file per responsibility. Do not create an empty folder.

### 3.2 Building

- Everything: `bash scripts/compilar.sh` (prepares the sources, builds the kext and the part outside the kernel). Separately:
  `scripts/compilar-kext.sh`, `scripts/compilar-usuario.sh`. Uses Xcode and `autoconf automake libtool
  pkg-config` (Homebrew). Output in `build/out/`; nothing is installed or loaded.
- App: `swift build` / `swift test` inside `app/`; `bash scripts/montar-app.sh` assembles `NTFS Oficial.app`.
- Everything is **universal** (`scripts/config.sh`: `ARQUITETURAS_KEXT`, `ARQUITETURAS_USUARIO`): the kext builds one
  architecture at a time and merges them with `lipo`; NTFS-3G and libfuse, one copy of the sources per architecture.
- Installer for other Macs: `bash scripts/montar-instalador.sh` → `build/out/NTFS-Oficial-<version>.pkg`
  (scripts in `pacote/instalador/`). On this Mac, keep using `scripts/instalar.sh`, which keeps the kext that is already approved.

### 3.3 Repositories

- **Private** `dmanske/ntfs-oficial`: everything, including the Tuxera analysis with REA (`docs/design/`).
- **Public** `dmanske/ntfs-oficial-publico`: generated by `bash scripts/publicar.sh` from the current commit,
  without `docs/design`, `docs/planos`, `docs/produto`, `.kiro` and the REA scripts (`FORA_DO_PUBLICO` list in the
  script). README and LICENSE (GPL-2.0) come from `publico/`. `--release` creates the Release with the `.pkg`.
- Never edit the public one directly: change it here, commit, run `publicar.sh`.

## 4. Documentation

Everything in `docs/`, index in [`docs/README.md`](README.md).

| When | Document | Folder |
|---|---|---|
| Before building something big | Design: problem, decisions, alternatives | `docs/design/` |
| To-do or plan for later | Plan, with what is missing and the evidence | `docs/planos/` |
| After fixing something non-trivial | Symptom, cause, fix, how to revert | `docs/correcoes/` |
| Finished feature | How it works today | `docs/modulos/` |
| New feature | Line/section in the PRD | `docs/produto/PRD.md` |
| Operations guide (install, approve kext) | Step by step | `docs/operacao/` |

- One-off analysis stays in the chat. No "phase" or "final summary" files.
- Old documents go to `docs/_arquivo/`, never deleted.

## 5. Restarting the Mac

Nothing that requires a restart (loading a new kext, approving an extension, changing security) unless Daniel says it is
fine. Agreed on 17/10/2026.

## 6. Git

- Private repository `dmanske/ntfs-oficial`. `main` is the stable version.
- `.kiro/steering/` goes to git; the rest of `.kiro/` does not.
- Test disk images and compiled binaries never go to git.
- Commits in English; push the same day.
