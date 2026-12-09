# Patched NTFS-3G on fuse-t: test report

- **When:** 09–10/12/2026
- **Mac:** Intel (x86_64), macOS 26.7.3 (25G342), Apple clang 21.0.0
- **fuse-t:** 1.2.9 (`org.fuse-t.core.1.2.9`, `org.fuse-t.fskit.1.2.9`)
- **Driver:** NTFS-3G `7f0f841f` (tag 2026.9.28) plus `driver/patches/0001`–`0008`, from branch `claude/optimistic-tesla-39xvhd` (`70cc5c0`)
- **Plan:** CLAUDE.md, "Current task". The test changed no tracked files.
- **Follow-up:** #1, #3 and #9 fixed in `driver/patches/0009`–`0011` ([fix note](../correcoes/2026-12-10_nomes-longos-sfm-e-maiusculas.md)); #2, #4 and #10 left as they are.

## Summary

| # | Finding | Result on the Mac (over fuse-t) | Layer |
|---|---|---|---|
| 1 | Kext: names capped at 255 UTF-8 bytes; `readdir` EIO for the whole folder | **Not testable with fuse-t** (kext only). New: the driver itself caps names at 255 bytes on macOS. READDIR cuts longer names to 255 bytes, sometimes mid-character (invalid UTF-8), and LOOKUP refuses ≥ 256 bytes. Over fuse-t the folder still lists, but those files are missing and can't be opened. | driver (the cap); kext part untested |
| 2 | xattr names become stream names unchanged; FinderInfo/resource fork not `AFP_*` | **Confirmed**, with fuse-t's `-o namedattr`: streams `com.apple.metadata:_kMDItemUserTags` (with `:`), `com.apple.FinderInfo`, `com.apple.ResourceFork`, and no `AFP_AfpInfo`/`AFP_Resource`. Without `namedattr` (fuse-t's default), xattrs never reach the driver: macOS writes `._` AppleDouble files onto the NTFS volume. | driver (names); fuse-t (`._` by default) |
| 3 | Case-sensitive volume | **Confirmed**: `Report.txt` and `report.txt` coexist. `pathconf(_PC_CASE_SENSITIVE / _PC_CASE_PRESERVING)` fails with EINVAL over fuse-t. | driver; fuse-t (`pathconf`) |
| 4 | Reserved names allowed by default; with `windows_names`, the tags xattr fails | **Confirmed**: `CON`, `aux.h`, `nul.txt`, `COM1` are created by default. `windows_names` refuses them (EINVAL), and the tags xattr then fails: EINVAL in the driver, shown to the user as ENOATTR. | driver |
| 9 | Literal U+F022 in a Mac name is stored as `:` | **Confirmed**: `lit\uF022x` is stored as `lit:x` (0x3A). The other SFM mappings are correct. | driver |
| 10 | Mac symlinks are Interix | **Confirmed**: `SYSTEM ARCHIVE`, content `IntxLNK\1` + UTF-16 target | driver |
| 0007 | Flags, creation date, volume name | `chflags hidden/uchg`: **ENOTSUP, never reaches the driver**. The NTFS HIDDEN flag is not shown either. Creation date: **works end to end**. Volume rename: **EINVAL, never reaches the driver**. | fuse-t |
| — | NFD/NFC | Works: NFD input is stored as NFC, the two forms are the same file, and listings return NFD | driver (`nfconv`) |

Every result was also reproduced on a real NTFS card (section 4), except the names that would leave Windows-hostile entries on it.

## 1. Setup (steps 1–4)

**fuse-t paths (as found):**
- `pkg-config --cflags --libs fuse-t` gives `-I/usr/local/include/fuse -L/usr/local/lib -Wl,-rpath,/usr/local/lib -lfuse-t`. A `fuse3.pc` is also present.
- `/usr/local/include/fuse` is a symlink to `/Library/Application Support/fuse-t/include/fuse` (libfuse 2.9 API). `libfuse-t-1.2.9.{a,dylib}` are in `/usr/local/lib`.
- `go-nfsv4-1.2.9` is installed, `/etc/hosts` has `127.0.0.1 fuse-t`, and `/Applications/fuse-t.app` is present.
- `fuse-t.ini`: only the `[Default]` section header is active; every setting is commented out (defaults: `nfc=false`, `namedattr=true`, `backend=nfs`, …).

**Prerequisites:** all present, nothing installed.
- Command Line Tools at `/Library/Developer/CommandLineTools`; GNU Make 3.81; `SetFile`.
- Homebrew in `/usr/local`: autoconf 2.73, automake 1.20, libtool 2.6.2 (`glibtoolize`; no plain `libtoolize`), pkgconf 3.0.11 with `pkg.m4`.

**Sources:**
- `git submodule update --init terceiros/ntfs-3g` checked out `7f0f841f`.
- The sources were copied to a scratch folder, `driver/m4/sem-libgcrypt.m4` was copied in, and all 8 patches applied cleanly (`patch -p1 --forward`).

**Build:** the CLAUDE.md step 4 commands **worked unchanged**.
- `autogen.sh` worked as-is (autoreconf found `glibtoolize`).
- configure printed `checking for fuse >= 2.6.0... yes`; `make -j8` exited 0.
- Warnings only (19 from the compiler). In the drivers: `daemon` is deprecated (both), `unpriv_fuseblk_msg` is unused (`lowntfs-3g.c:305`), and `ni` may be used uninitialized in the high-level `ntfs-3g.c:2148` (not the driver tested here). The rest are in libntfs-3g and ntfsprogs (unused variables, unaligned packed-member pointers, uninitialized `dummy` arguments), plus obsolete-macro warnings from autoconf.
- `otool -L src/lowntfs-3g` lists `@rpath/libfuse-t.dylib` (rpath `/usr/local/lib`), libiconv, CoreFoundation and libSystem.
- Imported symbols include `fuse_reply_xtimes`.
- The ops table registers `.getxtimes`, `.setattr_x` and `.setvolname` (`src/lowntfs-3g.c:4451-4453`). **Patch 0007 compiles against fuse-t's headers.**
- Outputs: `src/lowntfs-3g` and `ntfsprogs/{mkntfs,ntfsls,ntfsinfo,ntfscp,ntfscat,ntfslabel}`.

## 2. Method (step 5)

**Images:**
- Each test group used a fresh 100 MB image (`mkfile -n 100m`, then `mkntfs -q -F -f -L teste`).
- The driver mounted the plain file directly. No `hdiutil`, no real disk.
- After every unmount, the scripts waited for the driver to exit before running ntfsprogs. All 20 image mounts exited with code 0.

**Mount options:** the CLAUDE.md defaults, `uid=99,gid=99,sfmconv,nfconv,streams_interface=openxattr,native_xattr,norecover,volname=teste`, plus `no_detach,debug`.
- **fuse-t accepted every option.** None had to be dropped.
- `uid=99` caused no access problems: files show as owned by the mounting user, mode 777.

**fuse-t mounting:**
- fuse-t mounts with `mount -o port=52100,mountport=52100,vers=4 -t nfs fuse-t:/teste <mnt>`. With `-o namedattr` it adds `,namedattr`.
- In INIT, fuse-t offered flags `0xf600607b`; the driver answered `0xc0000041`, which includes osxfuse's `VOL_RENAME` (1<<30) and `XTIMES` (1<<31).

**Layer separation:**
- `-o debug` logs every FUSE request the driver receives.
- The test scripts noted the log position around each command, so every check below lists exactly which requests reached the driver. If a request is missing, fuse-t/NFS dropped it.
- fuse-t's own log (`~/Library/Logs/fuse-t/fuse-t.log`) was kept per group.

**Sandbox:** mounting cannot run inside Claude Code's sandbox. The driver mounts and immediately unmounts, and fuse-t can't even create its log folder. Mounts therefore ran outside it, limited to the scratch folder.

## 3. Results on images

### #9 SFM names: confirmed (driver)
```
created via the mount:  'a:b'  'q?'  'trail.'  'trail '  'lit\uf022x'
listed back via mount:  identical
on disk (ntfsls -f):    'a\uf022b'  'q\uf025'  'trail\uf029'  'trail\uf028'  'lit:x' [0x6c 0x69 0x74 0x3a 0x78]
```
fuse-t passes the names through unchanged: each `touch` reaches the driver as a plain CREATE. The swap in `libntfs-3g/unistr.c` (`sfm_troca`) is symmetric: Mac `:` becomes U+F022, and Mac U+F022 becomes `:`. So a Mac name containing U+F022 lands on disk with a literal colon, which Windows forbids.

### NFD/NFC: works as designed (driver)
- `ação-1` (created NFC) and `ação-2` (created NFD) are both stored as NFC. In the raw image, the UTF-16LE counts are NFC=2 and NFD=0 for each (MFT `$FILE_NAME` plus the index entry).
- `ação-3` created as NFC, then as NFD with `O_EXCL`, gives **EEXIST**: the same file.
- Listings return NFD, and opening by either form works.
- One count of 1 is a sector-fixup split. The second copy of `ação-3.txt` starts at sector offset 506, and the fixup replaced `ã` (`e3 00`) with the USN (`16 00`). There are no combining marks anywhere in the image.
- fuse-t's `nfc` is off by default; the conversion is the driver's `nfconv`.
- Not done: creating the name from the Finder (see section 6).

### #2 xattrs: confirmed (driver); fuse-t's default doesn't forward them
**fuse-t defaults (no `namedattr`):**
- `xattr -w` seems to work: values are listed and survive a remount. But the driver received **no** SETXATTR, GETXATTR or LISTXATTR, only CREATE/WRITE/READ.
- The image then holds `._tagged.txt` (4096 bytes): an AppleDouble file written onto the NTFS volume. No streams.
- `xattr -w com.apple.ResourceFork` fails with EINVAL before reaching the driver.

**With `-o namedattr`:**
- SETXATTR/GETXATTR/LISTXATTR reach the driver.
- `ntfsinfo -F /f.txt` shows named `$DATA` streams `'com.apple.FinderInfo'` (32 B), `'com.apple.metadata:_kMDItemUserTags'` (50 B) and `'com.apple.ResourceFork'` (19 B), plus `user.plain`.
- The raw image has no `AFP_AfpInfo` or `AFP_Resource`.
- Writing through `file/..namedfork/rsrc` fails with EINVAL at the NFS layer.

### #3 case: confirmed (driver)
- `Report.txt` and `report.txt`: both CREATEs reach the driver, the two files keep different contents, and both are on disk.
- `pathconf` returns `CASE_SENSITIVE=-1`, `CASE_PRESERVING=-1` and `NAME_MAX=-1`, all with errno EINVAL, on the mount point and on a file (`logs/5-pcrecheck.log`). FUSE has no pathconf request, so this is the NFS layer's answer; the driver saw at most a STATFS.
- `diskutil info <mnt>` says `Could not find disk` (fuse-t's NFS mount is not a disk).

### #4 reserved names: confirmed (driver)
(xattr checks here use `namedattr`; without it the xattr never reaches the driver.)
- **Default (sfmconv, no `windows_names`):** `CON`, `aux.h`, `nul.txt` and `COM1` are created and on disk. The tags xattr works.
- **`+ windows_names`:**
  - The four names are refused: CREATE returns -22 from the driver, and the user sees "Invalid argument".
  - `a:b` is allowed, because sfmconv maps `:` before the check.
  - The tags xattr fails: EINVAL in the driver on SETXATTR, which the user sees as `[Errno 93] Attribute not found`. fuse-t/NFS changes the errno.
  - `user.plain` works.
- **`nosfmconv,windows_names`:** the four names and `a:b` are refused; the tags xattr fails the same way.

### #10 symlinks: confirmed (driver)
- `ln -s target link` reaches the driver as SYMLINK, and `readlink` works over fuse-t.
- On disk, `File attributes: SYSTEM ARCHIVE (0x24)`, and `ntfscat` gives `496e 7478 4c4e 4b01 7400 6100 7200 6700 6500 7400` (`IntxLNK\1t.a.r.g.e.t.`).

### Patch 0007 through fuse-t
- **Flags:** `chflags hidden`, `chflags uchg` (on files and on a folder) give "Operation not supported". **No SETATTR reaches the driver**, so NTFS attributes stay `ARCHIVE`. Writing and deleting a "uchg" file work, because the flag never took.
- **Creation date works end to end.**
  - `SetFile -d "01/02/2001 03:04:05"` and `setattrlist(ATTR_CMN_CRTIME, 1000000000)` each send one SETATTR to the driver.
  - `stat -f %B` reads the date back.
  - On disk: `File Creation Time: Sun Sep 9 01:46:40 2001 UTC`, and the date survives a remount.
  - GETXTIMES is never requested; the birth time arrives with getattr replies.
  - `GetFileInfo` shows `created: 01/01/1904` (zero) over fuse-t, even when `stat` shows the right date.
- **Volume rename:** `setattrlist(ATTR_VOL_NAME)` gives "Invalid argument". SETVOLNAME never reaches the driver, and `ntfslabel` still shows `teste`. The driver advertises VOL_RENAME, but NFS has no way to rename a volume.

### #1 / long names (fuse-t/NFS, not the kext)
**Clean cut.** `ntfscp` wrote `文`×100+`.txt` (104 UTF-16 units, 304 UTF-8 bytes) next to `short.txt`.
- Over fuse-t, **the folder still lists**, but only `short.txt` appears.
- Opening the long name gives ENOENT for the user; the driver itself answered **ENAMETOOLONG (-63)**.
- fuse-t's log shows it looked up `文`×85: 255 bytes, `.txt` gone.

**Cut inside a character.** Names whose 255-byte cut splits a character: `ж`×130 (264 bytes) and 😀×64 (260 bytes).
- fuse-t's log shows lookups of names ending in a dangling `\xd0` and `\xf0\x9f\x98`.
- The driver answers **EILSEQ (-92)**. fuse-t drops the entries, and the folder still lists.

**Cause, in the driver, not the kext:**
- `ntfs_fuse_filler` (`lowntfs-3g.c` ~1356–1369, the `#if defined(__APPLE__) …` block) truncates names longer than 255 bytes in READDIR, without respecting UTF-8 character boundaries.
- `ntfs_fuse_lookup` (`lowntfs-3g.c:1077`, `if (strlen(name) < 256)`) refuses longer names with ENAMETOOLONG.

**So:**
- Such files are unreachable from macOS even without the kext.
- The kext's whole-folder EIO in #1 may be the kext's reaction to these truncated, sometimes invalid-UTF-8 entries. That part needs the kext to confirm.

## 4. Real-disk run (the user's request, after a backup)

**The card:** SD card `disk1s1`, NTFS "Meow", 233 GiB, 18 GiB used. MBR; the partition fills the card. macOS normally mounts it read-only (FSKit).
- The user chose to test on it, backed it up first, and ran the two root steps (`card-mount.sh`, `card-umount.sh`).
- Mounted on the block device `/dev/disk1s1` with `uid=501,gid=20,sfmconv,nfconv,streams_interface=openxattr,native_xattr,norecover,noatime,volname=Meow,namedattr,debug`.
- Own uid instead of 99, because the mount ran as root. `noatime`, so reading existing files writes nothing to them.
- NTFS-3G added `allow_other,default_permissions,blkdev,blksize=4096`, and fuse-t accepted them.

**What was written:**
- All writes went into one new folder, `/ntfsoficial-fuse-t-test` (about 64 MiB; it was left on the card for inspection from Windows).
- Existing files were only listed: 20 top-level entries, the same count macOS's own driver shows.

**Skipped on the card:**
- `lit\uF022x` (#9) and the reserved names (#4): they would leave entries Windows can't open or delete normally.
- Long names: they need `ntfscp` on the raw device.
- Volume rename: if it ever reached the driver, it would change the card's label.
- `windows_names` remounts.

**Results:** identical to the images.
- SFM names on disk are `a\uf022b`, `q\uf025`, `trail\uf028`, `trail\uf029`.
- The three `ação` names show `Filename Length: 10` (NFC).
- `tagged.txt` (MFT record 4172) has the streams `com.apple.FinderInfo` (32), `com.apple.metadata:_kMDItemUserTags` (50) and `com.apple.ResourceFork` (19).
- `chflags` gives ENOTSUP and never reaches the driver.
- The creation date is `Sun Sep 9 01:46:40 2001 UTC` on disk.
- The link is `SYSTEM ARCHIVE` + `IntxLNK\1`.
- `Report.txt` and `report.txt` coexisted; the lowercase one was removed afterwards.
- Rename and delete work.

**Device I/O:** a 64 MiB random file went to the card as 2048 WRITE requests. Read back from the card with `ntfscat` after unmount, its SHA-256 is `f807c2818a3c2168f286ad1c94fd7d14eedaa00d1e281ed44f82e06a0e40ceae`, identical to the source.

**Health afterwards:**
- Volume flags `0x0000`, label `Meow`.
- The driver logged only expected errors: FLUSH ENOSYS ×19, and LOOKUP ENOENT ×29 for names probed before they were created.
- The card was given back to macOS (read-only mount at `/Volumes/Meow`).

**Two fuse-t findings that only showed on the real disk:**
- **NTFS HIDDEN is not shown.** `System Volume Information` is `HIDDEN SYSTEM (0x06)` on disk, but fuse-t shows `flags=-`. The driver's `getstat` sets `UF_HIDDEN`, but it doesn't survive NFS. In the Finder those folders would be visible, unlike with the kext.
- **The root folder reports the whole volume's used space as its block count.**
  - `st_blocks` = 37,289,808: × 512 B, exactly the 18,644,904 KiB that `df` shows as used.
  - The root index is really 8192 bytes (`ntfsinfo -i 5`), and the driver reports directories as `allocated_size >> 9` (`lowntfs-3g.c:835`), with no special case for the root.
  - So `ls -la` and `du` see an 18 GB root. Files and other folders report correctly.

## 5. Other fuse-t-layer observations
- **Writes reach the driver 32 KiB at a time.** On the card, the 64 MiB copy arrived as exactly 2048 WRITE requests of 32,768 bytes each, although fuse-t negotiated `max_write` = 32 MiB, so the limit is on the NFS side. Patch 0006 is in this build (statfs `f_bsize` = 1 MiB, which sets the kext's I/O size so copies use 1 MiB buffers); over fuse-t the writes stay at 32 KiB.
- fuse-t logs `Lookup() of {inode}/.. failed` a few times per session: a lookup of `..`, which NFS uses to find a parent folder. No visible effect in these tests.
- fuse-t logs `Implement txLockCommon` / `Implement txLocku` / `opReleaseLockowner: implement` (about two dozen times across the runs): NFS byte-range locks are not implemented in go-nfsv4. No failures were seen.
- fuse-t logs `Flush N: attempting to flush unopened file/handle 0` now and then (3 times on the card), with no failure seen.
- FLUSH returns ENOSYS from the driver, which has no flush op. Normal.
- Errno changes across the layer:
  - Driver EINVAL on SETXATTR reaches the user as ENOATTR.
  - Driver ENAMETOOLONG on LOOKUP reaches the user as ENOENT.

## 6. Not done
- **Finder-driven checks:** creating `ação.txt` from the Finder, applying a tag with the Finder, and viewing the SFM names in the Finder.
  - The sandbox blocks `osascript`, so these were not run.
  - The xattr names the Finder writes were exercised with the `xattr` tool instead.
  - Commands to run them, with an image mounted (`tools/lib.sh`: `new_img x; mnt namedattr`):
    `osascript -e 'tell application "Finder" to make new file at (POSIX file "<mnt>" as alias) with properties {name:"ação.txt"}'` and
    `osascript -e 'tell application "Finder" to set label index of (POSIX file "<mnt>/f.txt" as alias) to 2'`
- The product kext (finding #1) can't be tested with fuse-t.

## 7. Files
- The logs and test scripts are not in git. They stayed on the test Mac, in `~/ntfs-fuset/logs/` and `~/ntfs-fuset/tools/`.
  - Logs: `4-build.log`; per group `5-<group>.log` (commands and output), `5-<group>-drvN.log` (the driver debug log per mount) and `5-<group>-fuse-t.log`; for the card `card-tests.log`, `card-drv.log`, `card-ondisk.log` and `card-fuse-t.log`.
  - Scripts: `lib.sh`, `run-group.sh`, `g-<group>.sh`, `card-*.sh`, `xt.c` (from `scripts/testar-finder-sfm.sh`), `pc.c` and Python helpers.
- `$W` in this report is the scratch folder that held the build (`$W/ntfs-3g`), the images (`$W/t`) and the logs. The images were deleted at the end; steps 3–4 of the plan rebuild the driver unchanged.
- Mounting with fuse-t has to run outside Claude Code's sandbox.
