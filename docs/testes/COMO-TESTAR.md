# How to test NTFS Oficial

One command runs every test this Mac can run and prints a table:

```bash
bash scripts/testar-tudo.sh
```

Each line says **PASSED**, **FAILED** or **SKIPPED**. SKIPPED means the test could not run on this Mac, and the line
says why and what to install. The exit status is 0 only if nothing failed. The full output of each test is in
`build/testes/<date>/`.

None of the tests uses `sudo`, loads or unloads a kext, or touches a real disk. They use disk image files in a
temporary folder, which is deleted at the end.

## First time: get the sources

Clone with `git clone --recursive`, which also checks out the submodules. In a clone made without it, run:

```bash
git submodule update --init terceiros/ntfs-3g terceiros/osxfuse
```

```bash
git -C terceiros/osxfuse submodule update --init kext fuse support
```

osxfuse keeps its parts in nested submodules. The build uses `kext`, `fuse` and `support`. Level 0 fails with this
exact command if one of them is missing.

## The three levels

| Level | What it shows | Needs | Time |
|---|---|---|---|
| 0 | The sources are consistent and the app works | Command Line Tools (`xcode-select --install`) | ~2 min |
| 1 | The patched driver works, without the kext | + [fuse-t](https://www.fuse-t.org), Homebrew `autoconf automake libtool pkg-config` | ~10 min (`--rapido`: ~4) |
| 2 | The product works: kext, automatic mounting, Finder | + Xcode, and NTFS Oficial installed with the kext this source expects | ~15 min |

`--nivel 0` or `--nivel 1` stops there. `--rapido` shortens the stress runs.

### Level 0: sources and app (`testar-fontes.sh`, `testar-app.sh`)

- The submodules, nested ones included, are at the pinned commits.
- `scripts/preparar-fontes.sh` succeeds in a temporary folder: the osxfuse names are replaced, and every patch in
  `kext/patches/` and `driver/patches/` applies.
- Every shell script parses (`bash -n`) and every Python script compiles.
- The mount helper (`ferramentas/ntfsoficial_util`), the patched `load_ntfsoficial` (from the prepared sources) and the
  C diagnostic tools compile with `-Wall -Wextra -Werror`.
- The benchmark program (`medir_disco`) runs a short pass on a temporary folder.
- Every relative link in the Markdown docs points at a file that exists.
- No disk image or binary is tracked by git.
- The menu app builds, and its unit tests pass (`app/Tests`, Swift Testing). With only the Command Line Tools,
  `scripts/testar-app.sh` adds the library paths SwiftPM leaves out.

### Level 1: the driver on fuse-t (`testar-driver-fuse-t.sh`)

Builds the patched NTFS-3G against fuse-t in `build/fuse-t/` (only again when the sources or patches change), then
checks on image files:

- mount, write and read, unmount, and the data on disk (`ntfscat`)
- SFM names: `:` `?` trailing `.` and trailing space are stored as U+F022, U+F025, U+F029, U+F028 (patch 0008)
- new names with SFM characters are refused, while existing files with `:` on disk keep working (patch 0010)
- a folder with names over 255 UTF-8 bytes lists, and every name is valid UTF-8 (patch 0009)
- case-insensitive and case-preserving: `report.txt` writes into `Report.txt`, and the stored case is kept (patch 0011)
- accented names are stored in NFC (`nfconv`)
- extended attributes round trip and are stored as named streams
- symbolic links (Interix format on disk), creation date (patch 0007), reserved Windows names
- `scripts/estresse.py`: random operations checked against a reference folder, with the product's options and with
  `nosfmconv,windows_names`. Then `verificar_disco` confirms the volume's journal is clean.
- a short `scripts/medir-disco.sh` pass

fuse-t serves the volume over NFS, and its NFS layer answers some requests itself. Those checks are reported as
**skip** with the reason, never as ok: case-only and hard-link renames, `pathconf`, `chflags`, renaming the volume,
and the kext's handling of long names. Level 2 covers them.

### Level 2: the product (`compilar.sh` and the kext tests)

- `compilar.sh`: the whole build (kext, driver, helpers). Needs Xcode.
- The kext tests need the build **and** NTFS Oficial installed (`bash scripts/instalar.sh`, approve the kext in System
  Settings, restart), with the kext version in `scripts/config.sh` (`VERSAO_KEXT`). Otherwise they are SKIPPED with
  the reason.

| Script | Checks |
|---|---|
| `testar-automatico.sh` | An NTFS image attached like a plugged-in disk is mounted by NTFS Oficial; write, eject, then a read-only consistency check (Tuxera's `ntfsck` if one for this processor is in `build/rea/bin`, otherwise our `ntfsfix -n`) |
| `testar-casos-especiais.sh` | Hibernated, dirty journal, Windows cache, recoverable journal, disabled driver |
| `testar-finder-sfm.sh` | `chflags hidden/uchg`, creation date, volume rename (0007); SFM names (0008); the same consistency check |
| `testar-driver-kext.sh` | `pathconf` case-insensitive; case-only rename of a file and a folder; hard-link rename does nothing; long names list; a handle to a deleted folder gets "no such file", never the folder that took over its record (0012); a file unlinked while open keeps its data under a ghost name (0014); the system files refuse writing, truncating and new entries in `$Extend` (0014); `estresse.py` |
| `testar-abrir-so-eventos.sh` | The "events only" open of file sharing (smbd) does not bring the kext down |
| `testar-interrupcao.sh` | An interrupted request does not hang the disk |

The last two only run if the **loaded** kext is `VERSAO_KEXT`: with kext 0.1.1 they panic or hang the Mac. Otherwise
`testar-tudo.sh` skips the first and runs the second in rehearsal mode (`--ensaio`).

## When something fails

1. Open the log named in the table (`build/testes/<date>/<test>.log`). Every check prints `ok`, `FAIL` or `skip`, and
   each `FAIL` says what was expected and what came back.
2. Run that one script again by itself: each one works on its own, for example
   `bash scripts/testar-driver-fuse-t.sh`.
3. Level 1 builds into `build/fuse-t/build.log`. A stale build is redone automatically when the patches change.
   To force it, delete `build/fuse-t/`.

Known: fuse-t sometimes reports a wrong file size for a moment
([desempenho.md](../modulos/desempenho.md)). The level 1 benchmark check retries and says so. The other checks are
not affected.

## CI

[`.github/workflows/testes.yml`](../../.github/workflows/testes.yml) runs level 0
(`bash scripts/testar-tudo.sh --nivel 0`) on a GitHub macOS runner for every push and pull request, and keeps the
logs as an artifact. Level 1 needs fuse-t, and level 2 needs a Mac with the kext approved, so both stay manual.

## Other measurements (not pass/fail)

- `scripts/medir-disco.sh`: CrystalDiskMark-style sequential and random read/write
- `scripts/medir-velocidade.sh`, `scripts/medir-arquivos-pequenos.sh`, `scripts/medir-modos.sh`: big-file speed,
  small files, synchronous vs asynchronous

See [desempenho.md](../modulos/desempenho.md).
