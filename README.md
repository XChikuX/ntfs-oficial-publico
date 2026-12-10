<p align="center"><img src="identidade/logo-horizontal.png" alt="NTFS Oficial" width="420"></p>

# NTFS Oficial

Read and **write** NTFS (Windows) disks on macOS, without macFUSE and without Tuxera/Paragon.

- Mounts by itself when you plug the disk in, already with write access.
- Fast: 202 MB/s writing and 267 MB/s reading on a USB SSD (the same SSD reads at most 326 MB/s).
- Menu bar app with a disk manager: open, eject, verify, repair and format.
- Warns when the disk can only be read (Windows hibernated or not shut down with "Shut down").
- Universal installer for **Macs with Apple silicon (M1, M2, M3, M4)** and **Intel Macs**. macOS 14 or newer (really
  tested on macOS 27 with Apple silicon and on macOS 26.6 on an Intel Hackintosh).

> **Warning:** NTFS Oficial uses its own kernel extension, without the Apple certificate that paid products have.
> Because of that, the Mac must have **System Integrity Protection (SIP) turned off**. Read the step by step
> before installing.

## Install

Full guide, with the commands: [`docs/operacao/INSTALL.md`](docs/operacao/INSTALL.md).
Hackintosh (OpenCore): [`docs/operacao/HACKINTOSH.md`](docs/operacao/HACKINTOSH.md).

Summary:

1. **Turn off SIP** (once), in recovery mode:
   - **Apple silicon:** hold the power button → Options → Utilities → Startup Security Utility →
     *Reduced Security* + *allow user management of kernel extensions from identified developers*. Then Utilities →
     Terminal: `csrutil disable` → restart.
   - **Intel:** restart holding **Cmd + R** → Utilities → Terminal: `csrutil disable` → restart.
2. **Allow apps not signed by Apple**, in Terminal:
   ```bash
   sudo spctl --master-disable
   ```
   This turns off Gatekeeper, which only lets you open apps signed by Apple. On macOS 15 or newer, after the
   command, go to **Settings → Privacy & Security → Allow applications from: Anywhere**. To go back:
   `sudo spctl --master-enable`. (Alternative: right-click the `.pkg` → Open.)
3. Download `NTFS-Oficial-<version>.pkg` from **[Releases](https://github.com/dmanske/ntfs-oficial-publico/releases)**
   and install it.
4. **Settings → Privacy & Security → Allow** (the NTFS Oficial extension) and **restart**.

Uninstall: double-click
`/Library/Filesystems/ntfsoficial.fs/Contents/Resources/Support/desinstalar-ntfs-oficial.command`.

## How it works

- **Kernel extension:** the open-source code of osxfuse 3 (FUSE for macOS), under another name (`ntfsoficial`), so it
  neither depends on nor conflicts with macFUSE.
- **NTFS driver:** NTFS-3G (`lowntfs-3g`) with fixes for macOS: direct disk access with aligned reads and
  writes (fast), stable file numbers (avoids wrong data when NTFS reuses a record) and mounting from the Finder
  as a regular user.
- **Automatic detection and mounting:** a package in `/Library/Filesystems/ntfsoficial.fs`, which macOS consults
  before its own NTFS (which only reads).
- **App:** SwiftUI, in the menu bar.
- **Disk that Windows left dirty** (pulled without "safely remove"): the Windows journal is replayed with
  NTFS-3G's `ntfsrecover` and the disk mounts read-write; if that fails, it mounts read-only and warns.
- **Finder:** hidden Windows files stay hidden, "read-only" becomes the lock, creation date, renaming the volume.
  Names with `" * : < > ? \ |` are stored in the SFM format (the same as macOS SMB sharing).
- **Disk Utility:** First Aid (verify/repair) and Erase as "NTFS Oficial".

Details in [`docs/ARQUITETURA.md`](docs/ARQUITETURA.md) and [`docs/modulos/`](docs/modulos/).

## Versions

| Version | Date | What changed |
|---|---|---|
| 0.2.3 | 27/10/2026 | Fix: after Shut down in Windows with Fast Startup on, NTFS disks were read-only (correct) with the notice "disconnected without ejecting" (wrong). Now the notice says "Windows Fast Startup" and explains: in Windows, use Restart (not Shut down), or turn off Fast Startup (`powercfg /h off`). The reason is explained under the badge in the disk manager; correct version in the footer. Kernel extension did not change (0.1.2): no need to allow it or restart |
| 0.2.2 | 20/10/2026 | Fix: a Mac sharing an NTFS disk over the network (File Sharing) restarted by itself (kernel panic) when another Mac opened the disk. It now works. An NTFS disk that hung until restart when a program was closed while waiting for it. Kernel extension 0.1.2: it needs approving again and a restart. Tested on the Apple-silicon Mac and on the Hackintosh, with sharing between two Macs |
| 0.2.1 | 19/10/2026 | Fix: the 0.2.0 kernel extension only loaded on macOS 27 (on the others, NTFS disks vanished from the Finder). Now it loads from macOS 14; if it does not load, the disk stays with Apple's NTFS (read-only); correct volume name on a disk that Windows left dirty; the installer says why when the extension does not load; a disk mounted before login is no longer owned by the system |
| 0.2.0 | 18/10/2026 | Dirty Windows disk mounted read-write; Finder (hidden, lock, creation date, renaming the volume); SFM names; Disk Utility; fixes (nothing mounted after 0.1.1; a disk with a space in its name was not unmounted at shutdown). Kext 0.1.1: needs approving again and a restart |
| 0.1.1 | 17/10/2026 | The app no longer vanishes in the background |
| 0.1.0 | 17/10/2026 | First version |

## Build

```bash
git clone --recursive https://github.com/dmanske/ntfs-oficial-publico.git
cd ntfs-oficial-publico
brew install autoconf automake libtool pkg-config
bash scripts/compilar.sh              # kext + driver (Intel and Apple silicon), in build/out/
bash scripts/montar-pacote.sh
bash scripts/montar-app.sh
bash scripts/montar-instalador.sh     # build/out/NTFS-Oficial-<version>.pkg
```

Needs Xcode. These commands install nothing on the system.

## Test

```bash
bash scripts/testar-tudo.sh
```

Runs every test this Mac can run and prints a PASSED / FAILED / SKIPPED table. Level 0 (sources, patches, app) needs
only the Command Line Tools and also runs in CI. Level 1 checks the driver on fuse-t, and level 2 checks the installed
product. Guide: [docs/testes/COMO-TESTAR.md](docs/testes/COMO-TESTAR.md).

## Tested

Tested with 0.2.1 and 0.2.2 on an Apple-silicon Mac (macOS 27) and an Intel Hackintosh (macOS 26.6.2); not yet on AMD,
macOS 14/15 or a real Intel Mac. Bug reports and test results:
[issues](https://github.com/dmanske/ntfs-oficial-publico/issues).

## License

GPL-2.0 (file [`LICENSE`](LICENSE)), because of NTFS-3G. Third-party parts, in `terceiros/`, with their own
licenses: osxfuse 3 (BSD style), libfuse (LGPL-2), NTFS-3G (GPL-2). No warranty: back up your data.

Created by Daniel Manske.
