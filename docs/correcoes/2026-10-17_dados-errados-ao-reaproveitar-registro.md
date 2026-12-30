# Fix: wrong data when deleting and creating files (17/10/2026)

## Symptom

Stress test (random operations on an NTFS image, checked against a reference copy): 17 of 245
files had wrong content. Minimal case found by the step-by-step test: creating a 1-byte file right
after deleting another made the new one appear with 65,537 bytes — the size and data of the deleted file.

It also happened with the driver that was installed (block mode, synchronous), that is, since phase 0.

## Cause

- NTFS reuses the MFT record of the deleted file for the next one created.
- NTFS-3G (`lowntfs-3g`) handed the kext the record number and **generation always 1**.
- The kext (osxfuse) does not discard the vnode on delete (`fuse_vnop_remove`, the `vnode_recycle` is commented out) and finds
  vnodes by number; with the same number and the same generation, it handed back the old vnode, with its old size and cache.
- Tuxera's kext behaves the same way (REA: on a generation change it discards and returns `ESTALE` = 0x46 in
  `sub_9988`; `vnode_recycle` only in the "disappear" routine, `sub_5430`). Tuxera's driver leaves no function names
  in that part; we deduced that it hands out distinct numbers/generations. *Checked with Ghidra on 18/10/2026
  (lookup FUN_10000b240): the number handed out is only the MFT record's, without the sequence; only the generation changes (= sequence
  number). Its solution depends on the kext's ESTALE; ours (0003 + 0004) also changes the number, and the stress
  test shows that it works. Visible difference: our `st_ino` ends up above 2^48.* 0004 also made five comparisons
  in the driver compare this number with the plain record number, so they never matched; fixed by
  `driver/patches/0014` ([2026-12-30_fantasma-e-arquivos-do-sistema.md](2026-12-30_fantasma-e-arquivos-do-sistema.md)).

## Fix (driver patches)

| Patch | What it does |
|---|---|
| `driver/patches/0003-geracao-pelo-numero-de-sequencia.patch` | generation = record sequence number + 1 |
| `driver/patches/0004-numero-com-sequencia.patch` | number handed to the kext = record + sequence (`MK_MREF`), **always computed from the opened record** |

0003 alone only traded wrong data for an `ESTALE` error (70, "Stale NFS file handle") on the first creation. 0004 makes the
new file arrive with a different number, and the kext creates a new vnode. The first version of 0004 computed the number from the
reference that came from the lookup by name — which sometimes comes without the sequence — and the same file got two
numbers: appending and then renaming lost the appended part. Fixed by always computing from the opened record.
`ntfs_inode_open()` checks the sequence ("wrong SeqNo"), so an old vnode never reaches the new file. *Corrected on
10/12/2026: only on a cache miss. Its inode cache matches the record number alone, so a cache hit served the new file
for the old number, and a miss answered `EIO`, which the kext keeps. Fixed by `driver/patches/0012`
([2026-12-10_numero-velho-abria-arquivo-novo.md](2026-12-10_numero-velho-abria-arquivo-novo.md)).*

No kext change (no need to approve or restart).

## Verification

- Minimal reproduction (create → append → rename): ok.
- 1,500 random operations checked byte by byte after each one, block mode and raw mode: no divergence.
- Tuxera's `ntfsck` (copy in `build/rea/bin/`): no errors.

## How to revert

Delete the two patches and run `bash scripts/compilar.sh && bash scripts/instalar.sh` (the problem comes back).
