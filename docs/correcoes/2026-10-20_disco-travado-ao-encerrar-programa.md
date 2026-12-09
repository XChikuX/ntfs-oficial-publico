# Fix: an NTFS disk hung for good when a program was killed while waiting for it (20/10/2026)

Version 0.2.2, kext 0.1.2 (`kext/patches/0008-interrompido-antes-de-enviar-desiste.patch`). It ships in the same kext as the
[sharing fix](2026-10-20_panic-ao-compartilhar-por-smb.md): 0.1.2 had not been installed anywhere yet, so it is
still one approval and one restart.

## Symptom

Hackintosh (macOS 26.6.2 `25G83`, kext 0.1.1), 20:09: FinderX stopped responding. The report (`spindump`, `hang` event,
78 s) shows that **everything that used one of the NTFS disks stopped**, not just FinderX:

| Process | Where it stopped |
|---|---|
| FinderX (`faccessat`) | `fuse_biglock_vnop_getattr` → `fusefs_lock`: `blocked by krwlock for writing owned by MirrorDisplays [2056] thread 0x15616` |
| CleanMyMac Health Monitor | the same lock; and a `close` and a `statfs` waiting for the driver |
| `mds` (Spotlight) | `fuse_biglock_vnop_close` → `fusefs_lock`, the same lock |
| NTFS Oficial (the app) | `statfs` (`fuse_vfsop_biglock_getattr` → `fdisp_wait_answ`) waiting for the driver |
| `ntfsoficial [2029]` (the disk's driver) | `fuse_device_read`: `blocked by turnstile waiting for MirrorDisplays [2056] thread 0x15616` |
| `MirrorDisplays [2056]` | `(suspended) (zombie)`, 1 thread: `fuse_biglock_vnop_getattr` → `fuse_vnop_getattr` → `fdisp_wait_answ` → `fuse_internal_msleep`, **4.9 s of CPU in a 5 s** sample |

Names taken from this project's kext 0.1.1 x86_64: the UUID `71E49789-B87F-3D56-9859-D91654BEAFC2` is the same as in the report;
the offsets are file addresses (checked against the panic from the same day: `_fuse_biglock_vnop_open` = `0x67c8`,
`+ 0x5c` = `0x6824`); `atos -arch x86_64 -o <slice> -l 0 <address>`. Example: `+11449` = `0x2cb9` =
`fdisp_wait_answ` (`fuse_ipc.c:1080`), `+52656` = `0xcdb0` = `fuse_internal_msleep`, `+21168` = `0x52b0` =
`fuse_device_read`.

## Cause

1. `MirrorDisplays` (the "mirror displays" helper in Display Settings) asked for the attributes of a file on the disk
   (`getattr`). To do that it took the file's lock (`nodelocked_vnop` → exclusive `fusefs_lock`) and entered
   `fticket_wait_answer` (`fuse_ipc.c`), waiting for the driver's answer.
2. The process was killed. When a process is killed, the kernel sets `TH_SFLAG_ABORT` (0x10) on each thread
   (xnu, `osfmk/kern/thread_act.c`, `act_abort`), and every `msleep` with `PCATCH` returns at once with `EINTR`.
3. With the request still **not sent** to the driver, osxfuse 3 only gave up if
   `fuse_kludge_thread_should_abort(current_thread())` saw that flag. That function reads `sched_flags` **at a fixed
   offset** inside the thread structure: its table (`fuse_kludges.c`) stops at macOS 10.14 (168 bytes) and that value
   is used for every newer kernel. On macOS 26 the structure is different, so the function reads another field and says "does not
   abort". Proof: the thread of an already-killed process went 74 s without giving up.
4. Without giving up, the code went back to `msleep` still with `PCATCH` (it only drops `PCATCH` after sending), which returned
   at once: a **spinning loop**, with the request's `tk_mtx` held almost all the time (`msleep` only releases it for an instant).
5. The driver had already taken the request off the queue and was stuck in `fuse_lck_mtx_lock(ftick->tk_mtx)`
   (`fuse_device.c:352`). It never got the lock, so it never reached `fticket_set_sent` (line 398). The loop never
   ended, and that disk's driver stopped serving everyone.

It does not clear by itself: only a restart. It happens when any program is killed while waiting for the disk and the driver has not
yet received the request, a rare race. The code is the same on the Apple silicon Mac.

The same broken test was used in `fusefs_lock` (`fuse_locking.c:85`), in the wait for another thread's getattr. With
"does not abort", the loop repeated `msleep` with the `getattr_lock` already released by `PDROP`.

## What Tuxera does (REA, Tuxera NTFS 2027.0.1, arm64e kext; osxfuse 2.x base)

- The wait for the answer, `FUN_000089e0` (text `"fu_ans"` at `0x15cd`): `msleep(tick, tk_mtx, 0x100 (PCATCH), "fu_ans",
  timeout)` in a loop that only repeats on `0x23` (`EWOULDBLOCK`, timeout: "force ejecting" warning). On `4`
  (`EINTR`) it calls `FUN_00007334` and leaves; on any other error it also leaves, marks the request as answered and returns the
  error.
- `FUN_00007334` builds a `0x24` = 36 = `FUSE_INTERRUPT` request with the original's `unique` and puts it on the queue
  (`FUN_0000851c`, the same one used for normal requests).
- It does not read the thread structure anywhere and does not have `fusefs_lock`'s getattr wait (there is no `"fuse_getattr"`
  text, which in ours belongs to `_fusefs_lock`).

That is: Tuxera gives up on any interruption, sent or not.

## Fix

`kext/patches/0008-interrompido-antes-de-enviar-desiste.patch`:

- `fuse_ipc.c`, `fticket_wait_answer`: interrupted by a signal (`EINTR`/`ERESTART` from `msleep`) with the request **still
  not sent** → mark it as answered, remove the callback and leave with the error. It no longer uses the broken function. The driver already
  skips a request marked as answered (`fuse_device.c:358`), and the queue holds its own reference to the request
  (`fuse_insert_message` → `fuse_ticket_retain`), so there is no freed request still in the queue. This goes **before** the
  timeout handling, because there osxfuse creates an artificial `EINTR` to send the warning, and the timeout has
  to keep marking the disk as dead.
- Request **already sent**: stays as in osxfuse 3 (sends `FUSE_INTERRUPT` and waits for the answer sleeping, without `PCATCH`; it does not
  spin and it releases `tk_mtx`). This is different from Tuxera on purpose: giving up on a request the driver is already
  working on could, for example, let a write finish on disk after the program had heard "interrupted".
- `fuse_locking.c`, `fusefs_lock`: any interruption leaves the wait. The node is already unlocked, and the
  `fuse_nodelock_lock` macro returns the error before reaching `fuse_nodelock_unlock`.
- No call to `fuse_kludge_thread_should_abort` is left in the kext (see below).

Left out on purpose: `fuse_kludge_exchange` **writes** the vnode's `v_name`/`v_parent` at macOS 10.12 offsets
(`fuse_kludges.c`). It only runs in `exchangedata` when the driver implements it, and `lowntfs-3g` does not (no
`exchange` in the code; the kext turns the function off on the first `ENOSYS`, `fuse_vnops.c:690`). Noted in the pending items.

## Verification

Done on 20/10/2026, on the main Mac, without loading the new kext:

- `bash scripts/compilar.sh` applied 0007 and 0008; installer `build/out/NTFS-Oficial-0.2.2.pkg` (SHA-256
  `5f16ff9b9cfc8e8d733977fdbc7ac346fb437badd391c989b9065571deb02795`), whose kext is identical to the built one (`cmp`), 0.1.2,
  `x86_64 arm64e`.
- Calls to `_fuse_kludge_thread_should_abort` (`otool -V`; on arm64e, section `__TEXT_EXEC,__text`):

  | | x86_64 | arm64e |
  |---|---|---|
  | installed kext 0.1.1 | 2 | 2 |
  | kext 0.1.2 from the `.pkg` | 0 | 0 |

- `bash scripts/testar-interrupcao.sh --ensaio` with kext 0.1.1 and the installed driver (`DRV=…/Support/ntfsoficial`):
  driver paused, `stat` B stayed waiting (the request was in the queue), both finished when the driver was released, the disk
  answered and was unmounted. This checks the script; the dry run does not kill the process.
- Both tests refuse to run with kext 0.1.1 (checked).

**With the new kext loaded (main Mac, macOS 27, Apple silicon, 20/10/2026, 22:20):** `bash scripts/testar-interrupcao.sh`
passed **4 times out of 4**: with the driver paused, `stat` B waiting for its own request (state `S`) was killed with `kill -9`
and left at once (before the driver was released); on release, `stat` A was answered and the disk answered; nothing stayed mounted and
the kernel log has no kext error. With kext 0.1.1, the same step would leave B spinning and the test disk hung.

The first round did not count and changed the test: A and B looked in the **same folder**, and B stayed in `U` waiting for the
folder lock held by A (the same role as FinderX in the report; a lock wait cannot be interrupted, in Tuxera either) and
only left when the driver was released. Now A and B use different folders, and the script only kills B if it is in `S` (macOS's
`wchan` does not show the name of the wait). **With kext 0.1.1 this test hangs the test disk and a core until
a restart**; the script checks the version.

**Real use on the Hackintosh (kext 0.1.2 loaded since 20/10/2026, 20:48; checked on 22/10/2026):** Screen
Sharing and file sharing through the MacBook Air worked, with no hung disk. No hang report (`.hang`)
after the installation; the only one (`ExplorerMacApp`, 20/10/2026, 20:10) is from before, with kext 0.1.1.
The race itself (program killed with the request still in the queue) is rare and cannot be provoked in normal use: what
checks it is `testar-interrupcao.sh` above.

## How to revert

Delete `kext/patches/0008-interrompido-antes-de-enviar-desiste.patch` and remove the `+ 0008` from the `VERSAO_KEXT` comment in
`scripts/config.sh`. The hang comes back with it.
