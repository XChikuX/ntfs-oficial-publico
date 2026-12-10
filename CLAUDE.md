# CLAUDE.md

Guidance for Claude Code sessions in this repo. The project's own rules are in
[`docs/ARQUITETURA.md`](docs/ARQUITETURA.md); read §1, §5 and §6 before changing anything.
Doc index: [`docs/README.md`](docs/README.md).

## What this repo is

NTFS Oficial: read/write NTFS on macOS without macFUSE, Tuxera or Paragon. It ships three pieces: its own FUSE
kext (a renamed osxfuse 3), the NTFS-3G driver with macOS patches, and a SwiftUI menu-bar app.

| Path | What |
|---|---|
| `kext/patches/` | Patches applied to `terceiros/osxfuse` (the kext and its libfuse) |
| `driver/patches/0001..0013` | Patches applied to `terceiros/ntfs-3g` (paths start with `ntfs-3g/`, apply with `-p1`) |
| `driver/m4/` | Autoconf macros NTFS-3G needs (copied into `ntfs-3g/m4/`) |
| `ferramentas/ntfsoficial_util/` | Mount helper in C. `montar.c` builds the driver's mount options |
| `scripts/` | Build, install and test scripts. Settings in `scripts/config.sh` |
| `scripts/preparar-fontes.sh` | Copies the submodules to `build/` and applies all patches |
| `scripts/compilar-usuario.sh` | Builds libfuse (static) + NTFS-3G (`lowntfs-3g`, ntfsprogs) per architecture |
| `scripts/testar-tudo.sh` | Runs every test this Mac can run (levels 0-2) and prints a PASSED/FAILED/SKIPPED table. Guide: `docs/testes/COMO-TESTAR.md` |
| `scripts/medir-disco.sh` | CrystalDiskMark-style benchmark (SEQ1M Q8/Q1, RND4K Q32/Q1, read and write) on a mounted volume |
| `scripts/testar-finder-sfm.sh` | Existing test for patches 0007/0008 (needs the product kext, so NOT for fuse-t) |
| `app/` | SwiftUI menu-bar app (Swift package) |
| `pacote/` | Installer package pieces |
| `docs/modulos/metadados-e-nomes.md` | Design of patches 0007 (Finder metadata), 0008/0010 (SFM names), 0009 (long names) and 0011 (case) |
| `terceiros/` | Submodules: `osxfuse` (archive/osxfuse-3), `ntfs-3g` (tuxera, pinned `7f0f841f`) |

Conventions: docs, comments and commit messages in English (file and folder names, identifiers and the "NTFS Oficial" brand stay in Portuguese). Disk images and compiled binaries never go into git.

## Hard rules (always)

- **Never touch a real disk.** Test only on image files created for the test, in a folder outside the repo.
  Don't attach images with `hdiutil` either: `lowntfs-3g` mounts a plain image file directly.
- **Never install, load or unload the NTFS Oficial kext**, never change SIP or Gatekeeper, never reboot.
- Never type passwords. If something needs admin rights, ask the user to do it.
- Ask before installing anything (Homebrew packages included).
- Don't modify tracked files for test work. Build in a scratch copy.

## Current task: test the patched driver on fuse-t (image files only)

**Goal:** on the user's Mac, build the patched NTFS-3G against **fuse-t** (userspace FUSE for macOS: no kext, no
SIP change, serves the volume over a local NFSv4 server) and check the open review findings on NTFS images.

### Findings to check

All of these except #1 were confirmed on Linux with the same NTFS-3G commit and patches. The question is what a
Mac sees, and which layer (fuse-t vs the driver) causes it.

| # | Finding (confirmed on Linux) |
|---|---|
| 2 | xattr names become NTFS stream names unchanged. `com.apple.metadata:_kMDItemUserTags` (Finder tags) becomes a stream name containing ":", which MS-FSCC 2.1.5.3 forbids. FinderInfo / resource fork are stored as streams `com.apple.FinderInfo` / `com.apple.ResourceFork`, not `AFP_AfpInfo` / `AFP_Resource`. |
| 3 | The volume is case-sensitive: `Report.txt` and `report.txt` can coexist (POSIX namespace). |
| 4 | With the default `sfmconv`, reserved Windows names (`CON`, `aux.h`, `nul.txt`, `COM1`) can be created. Adding `windows_names` blocks them, but then the Finder-tags xattr fails with EINVAL. |
| 9 | SFM mapping works (":" stored as U+F022 and so on), but a Mac name containing a literal U+F022 is written to disk as ":". |
| 10 | Symlinks made on the Mac are Interix-style (SYSTEM attribute, content `IntxLNK\1`). |
| 1 | Kext only: names capped at 255 UTF-8 bytes, and `readdir` fails with EIO for the whole folder when one name is longer (NTFS allows 255 UTF-16 units). **Not testable with fuse-t.** The long-name test below exercises fuse-t/NFS, not the product kext. |

### Already done (cloud session, 09/12/2026, no Mac)

- All 8 `driver/patches` apply cleanly to `terceiros/ntfs-3g` at `7f0f841f` with `patch -p1 --forward`.
- fuse-t 1.2.9 is installed on the user's Mac. From its installer:
  - Files under `/Library/Application Support/fuse-t/`:
    - `include/fuse/` (libfuse **2.9** API, the one this driver uses), plus `include/fuse3/`
    - `lib/libfuse-t-1.2.9.{dylib,a}`, universal (x86_64 + arm64)
    - `pkgconfig/fuse-t.pc`
    - `bin/go-nfsv4` (the NFS server)
    - `cfg/fuse-t.ini`
  - The installer's postinstall script links or copies these to `/usr/local/include/fuse`,
    `/usr/local/lib/libfuse-t.dylib` and `/usr/local/lib/pkgconfig/fuse-t.pc`. It also adds `127.0.0.1 fuse-t`
    to `/etc/hosts`.
  - It also installs `fuse-t.app` with an FSKit module, an alternative backend to NFS.
  - `cfg/fuse-t.ini` defaults (all commented out): `nfc=false`, `namedattr=true`, `attrcache=true`,
    `backend=nfs`, log at `~/Library/Logs/fuse-t/fuse-t.log`.
- Patch 0007 vs fuse-t headers (checked by reading, **not compiled yet**). `include/fuse/fuse_lowlevel.h`
  declares these under `__APPLE__`, with the same signatures the patch uses:
  - `setattr_x(req, ino, struct setattr_x *, int to_set, fi)`
  - `getxtimes(req, ino, fi)`
  - `setvolname(req, name)`
  - `fuse_reply_xtimes(req, bkuptime, crtime)`
  - `FUSE_SET_ATTR_CRTIME|CHGTIME|BKUPTIME|FLAGS`

  `struct setattr_x` has `crtime`, `chgtime`, `bkuptime` and `flags`. So it should compile. Whether fuse-t's
  NFS layer ever *calls* these ops is a separate question (step 5).

### Steps

Use a scratch folder outside the repo, e.g. `W=~/ntfs-fuset/work` (create it). Record every command and its
output for the report.

**1. Confirm fuse-t paths on this Mac** (report what you actually find; don't assume the list above):
`pkg-config --list-all | grep -i fuse`, `pkg-config --cflags --libs fuse-t`,
`ls -l /usr/local/include/fuse /usr/local/lib/libfuse-t*`, `cat "/Library/Application Support/fuse-t/cfg/fuse-t.ini"`.

**2. Prerequisites.**
- Command Line Tools: run `xcode-select -p`, `clang --version` and `make --version`. The full Xcode app is not
  needed, and xtool does not replace the Command Line Tools.
- Homebrew: `autoconf automake libtool pkg-config`. `pkg-config` also provides `pkg.m4`, which `autogen.sh` needs.
- If anything is missing, ask the user before installing.

**3. Sources** (the repo stays untouched):
```bash
git submodule update --init terceiros/ntfs-3g
mkdir -p "$W" && rsync -a --delete --exclude .git terceiros/ntfs-3g/ "$W/ntfs-3g/"
mkdir -p "$W/ntfs-3g/m4" && cp driver/m4/*.m4 "$W/ntfs-3g/m4/"
for p in driver/patches/*.patch; do patch -d "$W" -p1 --forward < "$p"; done
```

**4. Build.** This is the NTFS-3G part of `scripts/compilar-usuario.sh`, native (no `--host`), with fuse-t in
place of the static osxfuse libfuse. It is untested, so adjust it and say what you changed:
```bash
cd "$W/ntfs-3g" && ./autogen.sh
env ac_cv_header_libintl_h=no \
  FUSE_MODULE_CFLAGS="-I/usr/local/include/fuse -D_FILE_OFFSET_BITS=64 -D_DARWIN_USE_64_BIT_INODE" \
  FUSE_MODULE_LIBS="-L/usr/local/lib -Wl,-rpath,/usr/local/lib -lfuse-t -liconv" \
  CFLAGS="-std=gnu17 -O2" \
  ./configure --disable-shared --enable-static --disable-ldconfig --disable-mtab \
              --disable-plugins --enable-extras --with-fuse=external
make -j8
```
`-std=gnu17` is required: new clang defaults to C23, and old-style casts in NTFS-3G become errors.
If patch 0007 does not compile against fuse-t, **stop and report the exact errors**. That result matters on its own.
Outputs: `src/lowntfs-3g`, `ntfsprogs/{mkntfs,ntfsls,ntfsinfo,ntfscp,ntfscat,ntfslabel}`.

**5. Test on images.** Create `truncate -s 100m x.img; ntfsprogs/mkntfs -q -F -f -L teste x.img` (a fresh image
per test group keeps the raw searches clean). Mount:
```bash
src/lowntfs-3g x.img "$MNT" -o uid=99,gid=99,sfmconv,nfconv,streams_interface=openxattr,native_xattr,norecover,volname=teste
```
- **Options:** these are the defaults `ferramentas/ntfsoficial_util/montar.c` builds, minus the kext-only ones
  (`local`, `iosize=`, `allow_other`, `nosyncwrites`). Drop any option fuse-t rejects, and say which.
- **Ownership:** if `uid=99` causes access problems over NFS, retry with your own `id -u`/`id -g` and record it.
- **Unmount:** `umount "$MNT"`.
- **Layer separation (important):** run one mount in the foreground with `-o debug,...` to log every request
  that reaches the driver. If an operation (`setattr_x`, `getxtimes`, `setvolname`, `setxattr` and so on)
  never appears, fuse-t/NFS dropped it, not the driver. The Linux results (no fuse-t) are the driver-only
  baseline. Also check `~/Library/Logs/fuse-t/fuse-t.log`.

Checks:
- **SFM (#9):** create `a:b`, `q?`, `trail.`, `trail ` (trailing space) and a name containing a literal U+F022.
  List them with `ls` (and in the Finder if the user can look). Unmount, then run `ntfsprogs/ntfsls -f x.img`
  and print code points, e.g. pipe it through
  `python3 -c 'import sys; [print(l.rstrip("\n"), [hex(ord(c)) for c in l.rstrip("\n")]) for l in sys.stdin]'`.
- **NFD/NFC:** create `ação.txt` from the Terminal, both as NFC and as NFD (`python3` can write either form).
  Also create one from the Finder: ask the user, or use
  `osascript -e 'tell application "Finder" to make new file at (POSIX file "<dir>" as alias) with properties {name:"ação.txt"}'`.
  Expected on disk: NFC.
  - **Caveat:** on macOS, ntfsprogs themselves convert names to NFD on output (`nfconvert_utf8 = 1` in
    `libntfs-3g/unistr.c`, because `ENABLE_NFCONV` is on for Darwin). So `ntfsls` cannot show the stored form.
  - Check the raw image instead: count `unicodedata.normalize('NFC'|'NFD', 'ação.txt').encode('utf-16-le')`
    in `x.img` with Python. Rare false negatives are possible where an MFT sector fixup splits a name.
  - Also note fuse-t's own `nfc` setting in `fuse-t.ini`, which works separately from the driver's `nfconv`.
- **xattrs (#2):**
  - Write `xattr -w com.apple.metadata:_kMDItemUserTags <value>`. Apply a Finder tag (user, or
    `osascript ... set label index of ... to 2`). Write `xattr -w com.apple.FinderInfo` (32 bytes, hex with `-x`).
  - Unmount, then run `ntfsprogs/ntfsinfo -F /file x.img` to list the stream ($DATA) names.
  - Also record whether xattrs work over fuse-t at all (NFSv4 named attributes, `namedattr=true`).
- **Flags and times (patch 0007):**
  - Run `chflags hidden`, `chflags uchg`, then set the creation date with `SetFile -d` if it exists. Otherwise
    use the `setattrlist` helper `xt.c` embedded in `scripts/testar-finder-sfm.sh`, which also renames the
    volume.
  - Read back with `ls -lO` and `stat -f '%B %SB'`.
  - After unmounting, check the NTFS attributes (HIDDEN, READONLY) with `ntfsinfo -F`, then remount and read
    them again.
  - Rename the volume (helper `xt volname`), unmount, then run `ntfsprogs/ntfslabel x.img`.
- **Symlinks (#10):** `ln -s target link`. Unmount, then run `ntfsinfo -F /link x.img` (look for the SYSTEM
  attribute) and `ntfsprogs/ntfscat x.img /link | xxd | head` (look for `IntxLNK\1`).
- **Case (#3):** create `Report.txt` and `report.txt`, then run `diskutil info "$MNT"` (if it says nothing
  about fuse-t's NFS mount, record that). Also print `pathconf(mnt, _PC_CASE_SENSITIVE)` and
  `_PC_CASE_PRESERVING` with a three-line C program (macOS `<unistd.h>`).
- **Reserved names (#4):** create `CON`, `aux.h`, `nul.txt` and `COM1` with the default options. Remount with
  `windows_names` added and repeat, then retry the tags xattr. Optionally also try the product's non-SFM
  combination, `nosfmconv,windows_names`.
- **Long names (fuse-t/NFS only, NOT the kext, so not #1):**
  - With the image unmounted, run `ntfsprogs/ntfscp -f x.img <src> "/$(python3 -c 'print("文"*100+".txt")')"`.
    That name is 104 UTF-16 units and 304 UTF-8 bytes.
  - Also copy a short-named file into the same folder. Then mount and list it, to see whether the listing
    fails as a whole or only skips the long name.

**6. Report.**
- For each finding (#1, #2, #3, #4, #9, #10, plus patch 0007 flags/times/volume name), give **confirmed / not
  confirmed / not testable with fuse-t**, with the commands and output.
- Keep what fuse-t's layer does separate from what the NTFS-3G driver does.
- Write it to a file outside the repo (e.g. `~/ntfs-fuset/report.md`) and summarize in chat.
- Clean up mounts (`mount | grep ntfs`) and scratch images at the end.
- **Commit nothing** from this task unless the user asks.
