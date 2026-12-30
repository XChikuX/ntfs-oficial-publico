# NTFS Oficial — Handoff
**Date:** 2026-12-10 · **Machine:** gwako's AMD Hackintosh (x86_64) · **OS:** macOS 26.7.3 (Darwin 25.6.0)
**Scope:** getting the NTFS Oficial kext loaded via OpenCore, installing the full userspace, and validating read/write NTFS on the live machine. Everything below happened on this Mac unless noted.

---

## 1. State at handoff (read this first)

| Item | State |
|---|---|
| Kext running (loaded manually, survives until reboot) | 0.1.2, index 206, **old CDHash `7a96f0ede44c4350ff9447b1fb20df642904f3b0`** |
| Kext in EFI (`/Volumes/SYSTEM/EFI/OC/Kexts/ntfsoficial.kext`) | **new CDHash `fc3bae5ff72957b747007fdf4ca44b39ff4d94a4`**, `OSBundleRequired=Root` — injected at next reboot |
| Installed package (`/Library/Filesystems/ntfsoficial.fs`) | functional, tunables set — **still contains the OLD kext** until `instalar.sh --kext-novo` runs |
| Real volumes | `/Volumes/Meow` (disk1s1) **mounted read/write through our driver right now**; `/Volumes/OS` (disk0s3) still Apple fskit read-only; `My Love` was mounted via the driver earlier, then ejected |
| Tunables | `vfs.generic.ntfsoficial.tunables.allow_other=1`, `admin_group=80` |
| Unmount-at-shutdown LaunchDaemon | `com.danielmanske.ntfsoficial.desmontar` — installed and running |
| SwiftUI app | NOT built/installed (needs Xcode) |
| Test status | Level 0: 16 ok · Level 1 (fuse-t): 57 ok · Level 2 (kext, full): 13 ok · Automatic mount: OK · see §10 |
| Repo | Nothing committed by the agent. Untracked: `kext/patches/0009…`, `0010…`, `0011…`. Modified by the agent: 2 one-line fixes (§9). Many OTHER modified/untracked files pre-exist (user's own work) — see §9. |

### The one command that is pending (needs YOUR sudo — agents must never type passwords)

```bash
bash scripts/instalar.sh --kext-novo
```

What it does: re-assembles the package, sees the installed kext (old CDHash) differs from the built one, **unmounts everything on the driver (that includes `/Volumes/Meow` — close your files first)**, `kmutil unload -b com.danielmanske.ntfsoficial.filesystems.ntfsoficial`, `kmutil load -p` the new kext from the package, re-sets both tunables, and finishes. On this SIP setup (kext signing disabled + AMFIPass) an ad-hoc kext has loaded via `kmutil` before without the Settings approval dance; if the load ever refuses, the script prints the fallback ("Settings → Privacy & Security → allow → restart"). Then reboot at your leisure — OpenCore injects the EFI copy (new CDHash), it sits "present, not started", and the first NTFS mount brings it up via `load_ntfsoficial`.

---

## 2. Machine and boot environment

- AMD x86_64 Hackintosh, macOS 26.7.3, Darwin 25.6.0
- OpenCore REL-109-2026-12-06; EFI partition `disk0s1` → `/Volumes/SYSTEM` (msdos via fskit; it drops from `/Volumes` sometimes — remount with `sudo diskutil mount disk0s1`)
- SIP: custom — **kext signing disabled**, other protections partly on; `SecureBootModel=Disabled`
- Kexts loading at boot: AMFIPass 1.4.1, Lilu 1.7.2, VirtualSMC 1.3.8 (+ the usual Hackintosh set — see `ls /Volumes/SYSTEM/EFI/OC/Kexts`)
- OpenCore config: `Kernel → Add` **index 35** = ntfsoficial entry — `Arch=x86_64`, `BundlePath=ntfsoficial.kext`, `ExecutablePath=Contents/MacOS/ntfsoficial`, `PlistPath=Contents/Info.plist`, `MinKernel=23.0.0`, `MaxKernel` empty, `Enabled=true`. Verified correct; leave as is.
- Toolchains: Command Line Tools at `/Library/Developer/CommandLineTools` (default `xcode-select`); **full Xcode 26.5 lives on `/Volumes/Xcode/Applications/Xcode.app` — a volume that is flaky** (see §8.5). Kext builds need Xcode (`libkmod.a` is not in CLT); the driver/helpers/app builds do not.
- The repo lives at a path **containing a space** (`…/Claude Access/ntfs-oficial-publico`) — this breaks one build script; see §8.1.
- fuse-t 1.2.9 is also installed (used by the level-1 tests; not part of the product).

## 3. What the product is

Three pieces (conventions: docs/comments/commits in English; brand names in Portuguese; nothing compiled is committed):

1. **Kext** — renamed osxfuse 3 (FUSE VFS layer). Sources: `terceiros/osxfuse` (submodule) copied to `build/src` by `scripts/preparar-fontes.sh` (renames osxfuse→ntfsoficial, then applies `kext/patches/0001–0011`). Built by `scripts/compilar-kext.sh` via xcodebuild, ad-hoc signed.
2. **Driver** — NTFS-3G 2026.9.28 (tuxera tree, pinned `7f0f841f`) + `driver/patches/0001–0011`, linked **statically** against osxfuse's libfuse 2 (talks to the kext device `/dev/ntfsoficialN`; **not** fuse-t). Output binary is confusingly named `ntfsoficial` (it is `lowntfs-3g`).
3. **Userspace bundle** — `.fs` package assembled by `scripts/montar-pacote.sh`:
   - `Contents/Resources/ntfsoficial.util` — dispatcher macOS calls for probe/mount/verify/format (also copied as `mount_ntfsoficial` and `newfs_ntfsoficial` in Resources)
   - `Contents/Resources/Support/` — driver `ntfsoficial`, `load_ntfsoficial` (setuid root in the install), `mount_ntfsoficial` (exec'd by libfuse over an absolute path), ntfsprogs (`mkntfs`, `ntfsfix`, `ntfslabel`, `ntfsls`, `ntfsinfo`, `ntfsrecover`, `ntfs-3g.probe`)
   - `Contents/Extensions/ntfsoficial.kext` — the copy `load_ntfsoficial` loads when nothing else started it
   - `Contents/Info.plist` — `FSMediaTypes` (detection order: NTFS 400, whole-disk 3400, FAT-marked-NTFS 1900 — beats Apple 1000/2000/4000 and Tuxera 440) + `FSPersonalities`

Config values live in `scripts/config.sh`: `NOME=ntfsoficial`, `IDENTIFICADOR=com.danielmanske.ntfsoficial`, `VERSAO=0.2.3`, `VERSAO_KEXT=0.1.2`, `KPI_MINIMO=23.0.0` (= macOS 14/Darwin 23; **never** the SDK's), `ORDEM_NTFS=400`, etc.

## 4. How the kext starts — the lesson this session proved

- **`OSBundleRequired` does not start a kext.** Evidence from this machine: IntelBTPatcher/IntelBluetoothFirmware/SMCAMDProcessor/SMCRadeonGPU run **without** it; AppleMCEReporterDisabler/UTBMap sit unstarted **with** `Root`. It is a boot-cache *availability* filter (`kextcache`/`kmutil` filter on it). Patch 0010 adds `Root` for convention/availability only — its commit message says so.
- **What starts a kext is matching.** Every boot kext here has `IOKitPersonalities`; Lilu/VirtualSMC/AppleALC match `IOResources` → always start. **ntfsoficial deliberately has no personalities** — it is a BSD/VFS kext with no IOKit class. OpenCore injects it at boot and it stays "present, not started".
- **The intended start path (works, proven live):** first NTFS mount → diskarbitrationd → our `.util` → driver → libfuse execs `Support/mount_ntfsoficial` (absolute path, no env override) → its `load_kext()` execs setuid `load_ntfsoficial` → kext loads from `Contents/Extensions` and sets the tunables. This is the Tuxera-style design and it passed the automatic-mount test end to end.
- **The two tunables matter:** macOS launches the mount as the user with only the primary group (log evidence: "uid 501, grupos 20"). Without `allow_other=1` the kext refuses that mount with EPERM (`fuse_vfsops.c`). `load_ntfsoficial` sets `allow_other=1` and `admin_group=<admin gid>` on every load (kext patch 0004 + the `ntfsoficial_ajustes()` in `load_osxfuse/main.c`); `instalar.sh` also sets them directly. When the kext starts some other way (OC injection + manual `kmutil load`), they stay 0 until something sets them — that bit us on 10/12.
- **Optional design change (NOT needed, explicitly not requested yet):** to have the kext started at boot with no mount trigger, it would need a real `IOService` subclass + a personality matching `IOResources`. That is a code change (C++, new CDHash, new tests) — and the tunables would still need a boot-time setter. The loader path already covers everything the product needs.
- `load_ntfsoficial` takes **no arguments** and, on a version mismatch, **unloads the kext**. Don't run it casually.

## 5. What was built this session (all x86_64-only, on this machine)

### 5.1 The new kext
- `build/out/kext/Release/ntfsoficial.kext` — **CDHash `fc3bae5ff72957b747007fdf4ca44b39ff4d94a4`**, ad-hoc, x86_64, `CFBundleVersion=0.1.2`, `LSMinimumSystemVersion=26.5`, `OSBundleRequired=Root`, `OSBundleLibraries` all `23.0.0`, **0 warnings** (`build/kext-build.log`).
- Plist diff vs the previous kext is **exactly one key**: `OSBundleRequired`. (So a future rebuild from the same tree with the same one-off settings is reproducible apart from that key.)
- Already copied to `/Volumes/SYSTEM/EFI/OC/Kexts/ntfsoficial.kext` (old `7a96f0ed…` overwritten — no backup kept, per your explicit instruction; it is reproducible from source minus 0010).
- Build recipe (one-off deviations, do NOT change `config.sh`): x86_64-only (machine is Intel-only) and `MACOS_MINIMO=26.5` (matches the previous kext in the EFI; the repo default stays 12.0). See §14 for the exact scratch-script recipe.

### 5.2 The userspace — built WITHOUT Xcode
- Driver + ntfsprogs + `.util` via `scripts/compilar-usuario.sh` (autotools, CLT is enough): driver answers `lowntfs-3g 2026.9.28 external FUSE 29`; `otool -L` shows **no fuse-t dependency** (statically linked osxfuse libfuse → the kext).
- `load_ntfsoficial` and `mount_ntfsoficial` — normally xcodebuild targets, **built with plain clang** by replicating the xcodeproj settings (see §14.4). Verified: `mount_ntfsoficial -h` prints "NTFSOficial mount version 0.1.2" (= loaded kext); binaries contain the right paths (`/Library/Filesystems/…`, `/dev/ntfsoficial%d`, `vfs.generic.ntfsoficial.tunables.*`).
- Package assembled at `build/out/ntfsoficial.fs` and installed by the user.

### 5.3 Chain that is proven working on real hardware
diskarbitrationd asks our `.util -p` first → probe ok → `-q` quick-verify ok → mount as uid 501/groups 20 → `mounted by gwako`, no sudo → 30 MB write verified → eject → **Tuxera's own `ntfsck` reads the result clean (code 101)**.

## 6. Current live state details

- `/Volumes/Meow` is on the driver **read/write** (`(ntfsoficial, asynchronous, local, nodev, nosuid)` — no `read-only`, no `fskit`). `/Volumes/OS` still Apple (`(ntfs, …, read-only, noatime, fskit)`). Real data on experimental code — the user accepted this ("that's the product's goal"); **agents must never use real volumes for tests**.
- The kext currently RUNNING is still the old CDHash one until `--kext-novo` (or a reboot, which swaps in the EFI copy).
- kext load index/address (`206`, `0xffffff80069f4000`) change across loads — only the CDHash/version are stable identifiers. `kmutil showloaded` also prints a UUID column — treat it as incidental.
- The LaunchDaemon only restarts when its plist changes; it unmounts driver volumes at shutdown so NTFS disks never get yanked mid-write.

## 7. Session worklog (condensed)

1. Investigated why the OC-injected kext didn't "start": ruled out config (entry verified), tested the `OSBundleRequired` hypothesis, user's kernel data **disproved** it as a start mechanism → kept as availability key (patch 0010, message corrected to match evidence).
2. User manually loaded the injected kext: `sudo kmutil load -b com.danielmanske.ntfsoficial.filesystems.ntfsoficial` → running 0.1.2.
3. Fixed patch 0010's application failure (my hunk was written against the pristine submodule; patch 0006 shifts the plist header) → level 0 back to 16 ok.
4. Built the full userspace; hit the space-in-path bug (§8.1); built `load_`/`mount_` with clang.
5. Assembled + user installed the package; found the installed bundle unreadable (700 modes, §8.2) and fixed at three layers.
6. User ran level-2 full (13 ok) and the automatic-mount test (OK, third-party-verified).
7. Real volume `Meow` moved onto the driver read/write — the goal state.
8. Rebuilt the kext with Xcode 26.5 (first attempt SIGBUS'd because the Xcode volume died mid-build, §8.5; retry clean), verified, swapped EFI + package.

## 8. Bugs found — root causes and fixes

### 8.1 Space in the repo path breaks `compilar-usuario.sh` (**product bug, unfixed in scripts**)
`/Users/gwako/Documents/Claude Access/…` — autoconf word-splits `CFLAGS`, so `-I…/Claude Access/…` becomes two arguments → `configure: C compiler cannot create executables`. The in-repo script has never been run from this path before; the fuse-t tests build in a space-free scratch folder, which is why level 1 never saw it.
**Workaround used:** space-free symlink `$TMPDIR/ntfsrepo → repo` + a scratch copy of the script sourcing config.sh through the symlink. **Proper fix (pending):** quote CFLAGS components or build via a symlink in the script itself.

### 8.2 Kext mode `700` made the installed package unreadable (**fixed at 3 layers**)
The EFI kext was copied there manually with `700`; I used it as the build source, so the package inherited it; after `chown root:wheel` the installed bundle was unreadable by non-root. Symptom is misleading: **PlistBuddy prints "File Doesn't Exist, Will Create" on permission failures** — that's the level-2 SKIP message, not a missing file.
**Fixes:** `chmod -R a+rX` in `montar-pacote.sh` (packaged kext), `sudo chmod -R a+rX` in `instalar.sh` (installed copy), and the build tree normalized. One-time repair for a pre-fix install: `sudo chmod -R a+rX /Library/Filesystems/ntfsoficial.fs`.

### 8.3 `instalar.sh` "keep the approved kext" branch fails as non-root (§8.2 consequence, now mostly moot)
`cdhash` on an unreadable installed kext returns empty → "built kext differs" → the read-back `rsync` of the installed kext runs as the user → Permission denied → script aborts (before any system change — safe to re-run). With readable modes (post-fix) the comparison works. If it ever recurs, the one-time `sudo chmod` unblocks it.

### 8.4 `getmntopts.c` K&R definitions vs `-Werror` (**risk for the official Xcode build of `mount_`**)
`getmntopts`, `rmslashes`, `checkpath` use K&R-style definitions → `-Wdeprecated-non-prototype` warnings under `-std=gnu17`. My clang build didn't use `-Werror`, so it passed. The official `mount_osxfuse` Xcode target sets `GCC_TREAT_WARNINGS_AS_ERRORS=YES` — **the official build may fail there**. Fix when doing the official build: add prototypes (upstream-style `static void getmntopts(...)` declarations) or disable that warning in the target.

### 8.5 `/Volumes/Xcode` is unstable (**environment, not the repo**)
It disappeared twice this session; once it died **mid-kext-build** → `xcodebuild` SIGBUS in `dyld` `trieWalk` (crash report: `~/Library/Logs/DiagnosticReports/xcodebuild-2026-12-10-151650.ips` — dyld paging a library off a dying mount). Retry after remount produced a clean, verified build. If Xcode builds act up, check that volume first. Consider moving Xcode to internal APFS if it keeps happening.

### 8.6 Minor notes
- FAT (the EFI volume) cannot store POSIX modes; `ls` showing `700` there is cosmetic; OpenCore's own FAT driver reads the file at boot. The previous kext also lived at `700` and injected fine.
- `disk7` got reused within the hour (TESTE OFICIAL → then `My Love`). Don't cache disk numbers; re-read them.
- `kmutil showloaded` prints "No variant specified, falling back to release" — informational, ignore.
- `xcodebuild` for `load_/mount_` needs `DEVELOPER_DIR=/Volumes/Xcode/…/Developer` because `xcode-select` points at CLT.

## 9. Repo changes made by the agent (nothing committed)

Untracked (new):
- `kext/patches/0009-min-max-e-identificador-do-bundle.patch` (earlier session; warning fixes + bundle id)
- `kext/patches/0010-osbundlerequired-root.patch` (this session; message corrected per evidence; applies cleanly via `preparar-fontes.sh`)
- `kext/patches/0011-ajustes-com-kext-ja-carregado.patch` (earlier; tunables set when the kext was started by someone else)

Modified by the agent (one line each + comment):
- `scripts/montar-pacote.sh` — `chmod -R a+rX` on the packaged kext (§8.2)
- `scripts/instalar.sh` — `sudo chmod -R a+rX` after the chown (§8.2)

Pre-existing (NOT the agent's — the user's/other sessions' uncommitted work; do not assume): ` M CLAUDE.md`, ` M README.md`, ` M docs/README.md`, ` M docs/modulos/montagem-automatica.md`, ` M docs/operacao/HACKINTOSH.md`, ` M docs/testes/COMO-TESTAR.md`, ` M pacote/desmontar-ao-desligar.sh`, ` M scripts/comum-testes.sh`, ` M scripts/testar-driver-fuse-t.sh`, ` M scripts/testar-finder-sfm.sh`, ` M scripts/testar-fontes.sh`, ` M scripts/testar-tudo.sh`, `?? .github/`, `?? docs/correcoes/2026-12-10_kext-iniciado-por-outro-sem-ajustes.md`.

Scratch artifacts (per-thread, die with the session): `$TMPDIR/ntfsrepo` (symlink), `$TMPDIR/compilar-usuario-x86_64.sh`, `$TMPDIR/compilar-kext-x86_64.sh`. Their recipes are in §14 so they can be recreated.

## 10. Test status (this Mac, 2026-12-10)

| Suite | Result |
|---|---|
| Level 0 `testar-fontes.sh` | **16 ok, 0 failed** (after 0010 fix) |
| Level 1 `testar-driver-fuse-t.sh` | **57 ok, 0 failed, 6 skipped** (driver-only baseline; fuse-t layer, not the kext) |
| Level 2 `testar-driver-kext.sh` (full) | **13 ok, 0 failed** — case semantics (patch 0011), case-only renames, hard-link rename, long names >255 UTF-8 bytes (finding #1 / patch 0009, **the kext-only finding fuse-t could never test**), 1500-op stress vs reference |
| `testar-automatico.sh` | **OK: mounted by NTFS Oficial** — detection → non-root mount → 30 MB verified → eject → Tuxera `ntfsck` clean |
| Real volume | `/Volumes/Meow` mounted r/w via the driver (no agent-initiated I/O on it, ever) |

**Not yet tested / known gaps:** the reboot flow with the NEW CDHash (EFI injection + first-mount load); Finder-tags/xattr and SFM-name behaviour **through the kext** (level 1 covered the driver side via fuse-t); the level-2 `pathconf` checks were done pre-swap (same kernel code in both kext builds — only the plist differs, so results carry over).

## 11. Pending, in order

1. **`bash scripts/instalar.sh --kext-novo`** (sudo; unmounts `Meow`; loads the new kext from the package; sets tunables). Verify after: `kmutil showloaded --list-only | grep ntfsoficial`, `sysctl vfs.generic.ntfsoficial.version.number`, both tunables.
2. **Reboot** when convenient → OC injects the new CDHash from the EFI; first NTFS mount (Meow) starts it via the loader. Re-run `bash scripts/testar-driver-kext.sh --rapido` and `bash scripts/testar-automatico.sh` after, to confirm nothing regressed.
3. Optional polish (all need Xcode, none block function): official `load_`/`mount_` build via xcodebuild (watch §8.4), the SwiftUI app (`scripts/montar-app.sh`), universal builds for other Macs.
4. Optional decisions: fix §8.1 properly; commit the kext patches + script fixes (user's call — nothing committed so far); the IOKit-personality design change (§4) only if boot-time start without a mount trigger is ever actually wanted.

## 12. Version policy (from `config.sh` — do not deviate casually)

`VERSAO_KEXT=0.1.2` stays 0.1.2 across this plist-only change: bump it **only when the kext code changes**, because `load_`/`mount` refuse to mount on version mismatch, and a bump forces approval + restart for everyone. The new CDHash is invisible to that check. `KPI_MINIMO=23.0.0` pairs with `MACOS_PKG_MINIMO=14.0` — change together; never ship the SDK's KPI (0.2.0 loaded only on macOS 27 because of that).

## 13. Rules that still apply (project + user's standing instructions)

- **Never touch a real disk for tests.** Images only, created outside the repo. `/Volumes/OS`, `/Volumes/Meow`, `My Love` are off-limits for agent-initiated I/O.
- Never install/load/unload the NTFS Oficial kext, change SIP/Gatekeeper, or reboot **without the user's explicit go-ahead**. Never type passwords — hand sudo commands to the user.
- Ask before installing anything (Homebrew included). No backups (user's explicit choice). Fix warnings at the source, not by suppressing them.
- Build/test in scratch or `build/` (gitignored); never modify tracked files for test work. Commit nothing unless asked.
- Verify online instead of assuming (Brave web search, one query at a time).

## 14. Command cookbook (exact working recipes)

### 14.1 Sources (always fresh; applies all patches including 0010/0011)
```bash
bash scripts/preparar-fontes.sh           # → build/src (kext + driver, renamed + patched)
```

### 14.2 Kext, x86_64, one-off 26.5 (matches what is in the EFI now)
```bash
# scratch copy of scripts/compilar-kext.sh with 3 edits:
#   source "<symlink>/scripts/config.sh"        (space-free path, see below)
#   MACOS_MINIMO=26.5   # one-off, matches the kext in the EFI; repo default stays 12.0
#   for ARQ in x86_64   # instead of ${ARQUITETURAS_KEXT}
ln -sfn "<repo>" "$TMPDIR/ntfsrepo"        # repo path contains a space → breaks autoconf (see §8.1)
DEVELOPER_DIR=/Volumes/Xcode/Applications/Xcode.app/Contents/Developer \
  bash "$TMPDIR/compilar-kext-x86_64.sh"   # → build/out/kext/Release/ntfsoficial.kext
```

### 14.3 Driver + ntfsprogs + .util, x86_64, no Xcode needed
```bash
# scratch copy of scripts/compilar-usuario.sh with 3 edits:
#   source "$TMPDIR/ntfsrepo/scripts/config.sh"
#   for ARQ in x86_64   (both the compile loop and the lipo-merge loops!)
#   drop the load_/mount_ xcodebuild block and the cp of those binaries
PULAR_PREPARO=1 bash "$TMPDIR/compilar-usuario-x86_64.sh"   # → build/out/bin/*
```

### 14.4 load_/mount_ helpers with plain clang (replicates the xcodeproj settings)
```bash
SRC=build/src/osxfuse; OUT=build/out/support/Release; mkdir -p "$OUT"
COMMON="-std=gnu17 -O2 -mmacosx-version-min=12.0 -arch x86_64 -DOSXFUSE_ENABLE_MACFUSE_MODE=1 -I${SRC}/common"
clang $COMMON ${SRC}/support/load_osxfuse/fuse_kext.c ${SRC}/support/load_osxfuse/main.c \
  -framework CoreFoundation -framework CoreServices -framework IOKit \
  -Wl,-flat_namespace,-U,_KextManagerLoadKextWithURL,-U,_KextManagerUnloadKextWithIdentifier \
  -o "$OUT/load_ntfsoficial"
clang $COMMON -D__ASSERT_MACROS_DEFINE_VERSIONS_WITHOUT_UNDERSCORES=1 \
  ${SRC}/support/mount_osxfuse/mount_osxfuse.c ${SRC}/support/mount_osxfuse/getmntopts.c \
  -framework CoreFoundation -framework CoreServices -framework DiskArbitration \
  -o "$OUT/mount_ntfsoficial"
cp "$OUT/load_ntfsoficial" "$OUT/mount_ntfsoficial" build/out/bin/
codesign -f -s - build/out/bin/load_ntfsoficial build/out/bin/mount_ntfsoficial
```

### 14.5 Package, install, verify
```bash
bash scripts/montar-pacote.sh                                   # → build/out/ntfsoficial.fs (modes normalized)
bash scripts/instalar.sh              # normal install/upgrade (sudo; skips kext load if already loaded)
bash scripts/instalar.sh --kext-novo   # ALSO swaps the installed kext (unmounts driver volumes first!)
bash scripts/desinstalar.sh           # undo everything
```

### 14.6 Tests (no sudo; images only)
```bash
bash scripts/testar-tudo.sh --nivel 1 --rapido   # levels 0–1
bash scripts/testar-driver-kext.sh               # level 2, full (needs installed package)
bash scripts/testar-automatico.sh                # DiskArbitration end-to-end on a disposable GPT image
```

### 14.7 Quick verification one-liners
```bash
kmutil showloaded --list-only | grep ntfsoficial
sysctl vfs.generic.ntfsoficial.version.number vfs.generic.ntfsoficial.tunables.allow_other vfs.generic.ntfsoficial.tunables.admin_group
mount | grep -E "ntfsoficial|on /Volumes/(OS|Meow) "        # driver mounts vs Apple fskit (read-only)
codesign -dvvv <kext> 2>&1 | sed -n 's/^CDHash=//p'          # identity of a kext build
plutil -extract OSBundleRequired raw <kext>/Contents/Info.plist
```

## 15. Path map

| Path | What |
|---|---|
| `/Volumes/SYSTEM/EFI/OC/config.plist` | OpenCore config (kext entry at `Kernel → Add` index 35) |
| `/Volumes/SYSTEM/EFI/OC/Kexts/ntfsoficial.kext` | **new** CDHash `fc3bae5f…` kext OC injects at boot |
| `/Library/Filesystems/ntfsoficial.fs` | installed package (old kext until `--kext-novo`) |
| `~/Library/Logs/DiagnosticReports/xcodebuild-2026-12-10-151650.ips` | crash from the Xcode-volume dropout |
| `build/kext-build.log` | xcodebuild log (0 warnings) |
| `build/out/{kext,bin,ntfsoficial.fs}` | built kext, userspace binaries, assembled package |
| `build/src`, `build/src-x86_64`, `build/prefix-x86_64` | prepared sources, per-arch build, libfuse prefix |
| `scripts/config.sh` | every product constant (§3) |
| `docs/modulos/metadados-e-nomes.md`, `docs/operacao/HACKINTOSH.md`, `docs/testes/COMO-TESTAR.md` | design + operating + test docs |

---

*Written by the Zed agent session of 2026-12-10. Nothing in the repo was committed by it; all kext/driver/package state changes on this Mac were user-approved, and every filesystem test ran on disposable images.*
