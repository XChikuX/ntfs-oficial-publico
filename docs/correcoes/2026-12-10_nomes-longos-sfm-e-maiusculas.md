# Fix: long names cut mid-character, SFM names written with forbidden characters, case-sensitive volume (10/12/2026)

Three driver patches, from the findings of [the fuse-t test](../testes/2026-12-10_driver-no-fuse-t.md). How each one
works today: [`modulos/metadados-e-nomes.md`](../modulos/metadados-e-nomes.md).

## Symptom

| # | Symptom |
|---|---|
| 1 | A name longer than 255 UTF-8 bytes (85+ CJK characters, emoji) was listed cut at exactly 255 bytes, sometimes in the middle of a character: invalid UTF-8 for the kernel and the Finder. |
| 9 | With `sfmconv` (the default), a Mac name containing a private-area character such as U+F022 was written to disk as `:` (or `"`, `*`, `<`, `>`, `?`, `\`, `\|`, a control character): a name Windows cannot open. |
| 3 | `Report.txt` and `report.txt` could exist side by side (POSIX namespace); Windows shows both and opens only one. |

## Cause

- **#1:** upstream `ntfs_fuse_filler` (`src/lowntfs-3g.c`, the `__APPLE__` block) truncates with
  `memset(filename + MAXNAMLEN, ...)`, without looking at UTF-8 character boundaries.
- **#9:** patch 0008's swap is symmetric (`sfm_troca`): Mac `:` → U+F022, and also Mac U+F022 → `:`.
- **#3:** the product did not pass `ignore_case`. NTFS-3G's `ignore_case` alone was not enough: it lists every name in
  lower case, and its rename deletes the file on a case-only rename (`Report.txt` → `report.txt`): both names find the
  same inode, so the "target exists" path removes the old name, which then resolves to the new one.

## What Tuxera does

Not re-checked with REA for this fix (the REA scripts are not in the public repository). Tuxera NTFS for Mac mounts
case-insensitive and case-preserving.

## Fix

- `driver/patches/0009-nomes-longos-no-macos.patch`: the cut backs off over UTF-8 continuation bytes, so the name ends
  on a whole character.
- `driver/patches/0010-sfm-recusa-nome-sem-volta.patch`: `ntfs_mbstoucs_newname()` (`libntfs-3g/unistr.c`), used by
  `ntfs_fuse_create` (file, folder, symlink, device) and `ntfs_fuse_newlink` (link, rename target), refuses with
  `EINVAL` a name with U+F001–U+F027 anywhere or U+F028/U+F029 at the end. Lookup, open, delete and rename-away keep
  the symmetric swap, so existing files with those characters on disk keep working.
- `driver/patches/0011-maiusculas-sem-diferenca.patch`: listings keep the stored case on macOS (`libntfs-3g/dir.c`);
  `ntfs_init` sets `FUSE_CASE_INSENSITIVE` when `ignore_case` is on; `ntfs_fuse_rename_case_only()` handles a
  case-only rename in the same folder through a temporary name; any other rename whose source and target are the same
  file (the same name, or two hard links) does nothing, as POSIX `rename()` says and HFS+ does.
- `ferramentas/ntfsoficial_util/montar.c`: always passes `ignore_case`.

## How it was checked

Driver built against fuse-t 1.2.9, disk images only (`docs/testes/2026-12-10_driver-no-fuse-t.md` describes the
setup).

- **0009:** names `文`×100, `ж`×130 and 😀×64 (+`.txt`) written with `ntfscp`. Before: the driver answered lookups of
  the cut names with *EILSEQ* (2×) and fuse-t's log showed names ending in `\xd0` and `\xf0\x9f\x98`. After: no
  *EILSEQ*, fuse-t looks up `ж`×127, `文`×85 and 😀×63 (valid UTF-8), and the folder lists.
- **0010:** `touch` of `lit`U+F022`x`, `end`U+F029, `ctl`U+F001`x`, `mkdir dir`U+F022`x`, `ln -s … lnk`U+F025 and
  `mv normal.txt mv`U+F027`x` all give *Invalid argument* (the driver log shows `-22` on CREATE, MKDIR, SYMLINK and
  RENAME), and `normal.txt` stays. `a:b`, `trail.`, `mid`U+F029`x` and `logo`U+F02A are created (on disk U+F022,
  U+F029, U+F029 in the middle, U+F8FF). Files written with a real `:` by `ntfscp` (`real:colon`, `del:me`) can be
  read, appended to, renamed and deleted from the Mac.
- **0011** (with `ignore_case`): `echo > report.txt` writes into the existing `Report.txt`; `ls` and `ntfsls` show
  `Report.txt` and `Pasta` with their case; `REPORT.TXT` and `pasta/f.txt` open. The case-only rename and the
  `FUSE_CASE_INSENSITIVE` flag could not be checked over fuse-t (see the module doc); the flag's effect was read in
  the kext sources (`fuse_vfsops.c:821`, `fuse_vnops.c:2686`). **Still to check with the kext: `mv Report.txt
  report.txt`, the same for a folder, `ln h1 h2; mv h1 h2` (both names stay), and `pathconf(_PC_CASE_SENSITIVE)` = 0.**
- Regression: `python3 -I scripts/estresse.py <ref> <volume> 1500` on a 2 GB image, with `ignore_case` (+ `sfmconv`)
  and with `ignore_case,nosfmconv,windows_names`: no divergence in 1500 operations, both.
- All 11 patches apply to a clean `terceiros/ntfs-3g` (`7f0f841f`) with `patch -p1 --forward`. The build has the same
  19 compiler warnings as before, none new.

## How to revert

Delete the patch(es) from `driver/patches/` and, for the case change, the `juntar(o, "ignore_case")` line in
`montar.c`, then rebuild (`bash scripts/compilar.sh`). 0010 and 0011 are independent of each other; both apply on top
of 0008/0007.
