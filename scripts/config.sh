# Adjustable NTFS Oficial values, in one place.
# Read by the build scripts (source scripts/config.sh). Do not put secrets here.

# Technical name: becomes /dev/${NOME}N, the file system type, the sysctl vfs.generic.${NOME}.*
NOME="ntfsoficial"
# Name shown to people (no spaces: osxfuse uses it as a preprocessor token)
NOME_EXIBICAO="NTFSOficial"
# Identifier prefix (kext: ${IDENTIFICADOR}.filesystems.${NOME})
IDENTIFICADOR="com.danielmanske.ntfsoficial"
VERSAO="0.2.3"
# Kext version: goes into the kext (sysctl version.number) and into load_/mount_ntfsoficial, which refuse to mount if
# it differs from the loaded kext's ("mismatched version"). Only change it when the kext code changes: a new kext
# needs approval in Settings and a restart, and instalar.sh keeps the kext that is already approved. Separated from VERSAO since
# 18/10/2026: 0.1.1 bumped the version of everything, the approved kext stayed at 0.1.0 and no disk would mount.
#   0.1.0  phase 0 kext (patches 0001-0004)
#   0.1.1  + 0005: advertises "rename volume" (18/10/2026)
#          0.1.1 also in 0.2.1: same code, Info.plist with KPI_MINIMO (it was 27.0.0)
#   0.1.2  + 0007: opening with neither read nor write (smbd's O_EVTONLY) becomes read-only, not a panic (20/10/2026)
#          + 0008: a request interrupted before the driver receives it gives up at once (it used to hang the disk, 20/10/2026)
VERSAO_KEXT="0.1.2"

# Minimum macOS: the KPI the kext declares (OSBundleLibraries) and the version the installer requires.
# Both are macOS 14 = Darwin 23; change them together; there is no formula (macOS 26 = Darwin 25, macOS 27 = Darwin 27);
# never use the SDK's KPI: 0.2.0 shipped with 27.0.0 and only loaded on macOS 27.
KPI_MINIMO="23.0.0"
MACOS_PKG_MINIMO="14.0"    # the SwiftUI app also requires macOS 14

# Where the package is installed
PACOTE_FS="/Library/Filesystems/${NOME}.fs"
# Preferences (read by ntfsoficial.util; defaults in ferramentas/ntfsoficial_util/preferencias.c)
PREFERENCIAS="/Library/Preferences/${IDENTIFICADOR}.plist"

# Detection order in macOS (lower = asked first). It has to beat Tuxera and Apple's NTFS:
#   Apple ntfs.fs: Windows_NTFS 1000, GPT Windows data 2000, whole disk 4000
#   Tuxera:        440, 440, 3440
ORDEM_NTFS=400
ORDEM_DISCO_INTEIRO=3400
# Partition marked as FAT that is really NTFS (Windows mounts it that way). Apple FAT: 1000; Tuxera: 1940.
# With 1900 Apple (real FAT) still beats genuine FAT partitions in our detector, which checks the
# "NTFS    " signature first of all and rejects FAT quickly; we only take what Apple turned down.
ORDEM_FAT=1900

# Build
# Universal binary (Intel Mac + Apple Silicon). Space-separated lists.
ARQUITETURAS_KEXT="arm64e x86_64"      # kext: on Apple Silicon the kernel is arm64e
ARQUITETURAS_USUARIO="arm64 x86_64"    # programs outside the kernel (driver, tools, app)
MACOS_MINIMO="12.0"        # Xcode 27 does not accept less than 12.0
ASSINATURA="-"             # "-" = ad-hoc signature (only works on this Mac, with reduced security)

# Folders (relative to the project root)
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
TERCEIROS="${RAIZ}/terceiros"
BUILD="${RAIZ}/build"
FONTES="${NTFSOFICIAL_FONTES:-${BUILD}/src}"   # NTFSOFICIAL_FONTES: another folder (scripts/testar-fontes.sh uses a temporary one)
SAIDA="${BUILD}/out"
