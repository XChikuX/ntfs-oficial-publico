# NTFS Oficial documentation

| Document | What it is for |
|---|---|
| [operacao/INSTALL.md](operacao/INSTALL.md) | Installing (Apple silicon and Intel): SIP, Gatekeeper, `.pkg`, uninstalling |
| [operacao/HACKINTOSH.md](operacao/HACKINTOSH.md) | Hackintosh with OpenCore |
| [testes/COMO-TESTAR.md](testes/COMO-TESTAR.md) | How to test: `scripts/testar-tudo.sh`, the three levels, what each needs, reading the results |
| [ARQUITETURA.md](ARQUITETURA.md) | How the code is organized and how to build it |
| [modulos/montagem-automatica.md](modulos/montagem-automatica.md) | How the disk mounts by itself when plugged in |
| [modulos/desempenho.md](modulos/desempenho.md) | Speed: from 21 to 202 MB/s writing, and why; sequential and random I/O benchmark (`scripts/medir-disco.sh`) |
| [modulos/app.md](modulos/app.md) | The menu app and the disk manager |
| [modulos/metadados-e-nomes.md](modulos/metadados-e-nomes.md) | Finder (hidden, lock, creation date, renaming the volume), names with characters Windows forbids, long names, upper/lower case |
| [testes/2026-12-10_driver-no-fuse-t.md](testes/2026-12-10_driver-no-fuse-t.md) | The patched driver on fuse-t (no kext): which review findings the driver causes, which fuse-t causes |
| [correcoes/](correcoes/) | Important fixes, with cause and evidence |
