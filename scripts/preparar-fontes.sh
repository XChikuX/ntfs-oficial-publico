#!/bin/bash
# Prepares the third-party sources in build/src, without touching terceiros/:
# 1. copies osxfuse (common, kext, fuse, support) and ntfs-3g
# 2. replaces the osxfuse names with those from scripts/config.sh (the same name in the kext, in libfuse and in the tools)
# 3. applies the fixes in kext/patches/*.patch and driver/patches/*.patch
set -euo pipefail
source "$(dirname "$0")/config.sh"

OSX="${FONTES}/osxfuse"
NTFS="${FONTES}/ntfs-3g"
MAIUSC="$(echo "${NOME}" | tr '[:lower:]' '[:upper:]')"

echo "==> Copying sources to ${FONTES}"
mkdir -p "${FONTES}"
rsync -a --delete --exclude .git "${TERCEIROS}/osxfuse/" "${OSX}/"
rsync -a --delete --exclude .git "${TERCEIROS}/ntfs-3g/" "${NTFS}/"

echo "==> Replacing names: osxfuse -> ${NOME}"
# Core names (device, file system type, sysctl, volume, identifier, version)
V="${OSX}/common/fuse_version.h"
sed -i '' \
    -e "s/^#define OSXFUSE_NAME_LITERAL .*/#define OSXFUSE_NAME_LITERAL                ${NOME}/" \
    -e "s/^#define OSXFUSE_DISPLAY_NAME_LITERAL .*/#define OSXFUSE_DISPLAY_NAME_LITERAL        ${NOME_EXIBICAO}/" \
    -e "s/^#define OSXFUSE_IDENTIFIER_LITERAL .*/#define OSXFUSE_IDENTIFIER_LITERAL          ${IDENTIFICADOR}/" \
    -e "s/^#define OSXFUSE_VERSION_LITERAL .*/#define OSXFUSE_VERSION_LITERAL             ${VERSAO_KEXT}/" \
    -e "s/^#define OSXFUSE_TIMESTAMP .*/#define OSXFUSE_TIMESTAMP                   \"no date\"/" \
    "${V}"
# No __DATE__/__TIME__ in the kext: the same code produces the same kext (same CDHash), and macOS does not ask for
# new approval + restart just because it was rebuilt.
# Paths of the package, the kext and the load and mount programs.
# The FUSE helpers live in Contents/Resources/Support/ (like Tuxera: Support/10.9/mount_tuxera_ntfs),
# because Contents/Resources/mount_ntfsoficial is our dispatcher, which macOS calls to mount.
P="${OSX}/common/fuse_param.h"
sed -i '' \
    -e "s#/Library/Filesystems/osxfuse.fs#${PACOTE_FS}#" \
    -e "s#\"osxfuse.kext\"#\"${NOME}.kext\"#" \
    -e "s#/load_osxfuse\"#/Support/load_${NOME}\"#" \
    -e "s#/mount_osxfuse\"#/Support/mount_${NOME}\"#" \
    "${P}"
# Kext identifier
PBX="${OSX}/kext/osxfuse.xcodeproj/project.pbxproj"
sed -i '' -e "s/MODULE_NAME = com.github.osxfuse.filesystems.osxfuse;/MODULE_NAME = ${IDENTIFICADOR}.filesystems.${NOME};/" "${PBX}"
# Log messages and lock groups of the kext (so it is not confused with an installed macFUSE)
sed -i '' -e "s/\"osxfuse/\"${NOME}/g" "${OSX}"/kext/osxfuse/*.c "${OSX}"/kext/osxfuse/*.h
# Environment variables between libfuse and mount (Tuxera uses MOUNT_TUXERA_NTFS_*) and fixed sysctl
for f in "${OSX}"/fuse/lib/*.c "${OSX}"/support/mount_osxfuse/*.c "${OSX}"/support/load_osxfuse/*.c; do
    sed -i '' \
        -e "s/MOUNT_OSXFUSE_/MOUNT_${MAIUSC}_/g" \
        -e "s/vfs\.generic\.osxfuse\./vfs.generic.${NOME}./g" \
        "$f"
done

# Check that the replacement took (if osxfuse changes the format, the script stops here)
grep -q "OSXFUSE_NAME_LITERAL *${NOME}$" "${V}" || { echo "ERROR: name not replaced in ${V}"; exit 1; }
grep -q "${PACOTE_FS}" "${P}" || { echo "ERROR: path not replaced in ${P}"; exit 1; }
grep -q "MODULE_NAME = ${IDENTIFICADOR}" "${PBX}" || { echo "ERROR: MODULE_NAME not replaced"; exit 1; }
if grep -rq -E 'MOUNT_OSXFUSE_|vfs\.generic\.osxfuse\.' "${OSX}/fuse/lib" "${OSX}/support"; then
    echo "ERROR: osxfuse name left over in libfuse or in the tools"; exit 1
fi

# Autoconf macros that NTFS-3G asks for and that we do not need to install (see driver/m4/)
cp "${RAIZ}"/driver/m4/*.m4 "${NTFS}/m4/"

shopt -s nullglob
for p in "${RAIZ}"/kext/patches/*.patch; do
    echo "==> Applying $(basename "$p")"
    patch -d "${OSX}" -p1 --forward --silent < "$p"
done
for p in "${RAIZ}"/driver/patches/*.patch; do
    echo "==> Applying $(basename "$p")"
    patch -d "${FONTES}" -p1 --forward --silent < "$p"
done
echo "==> Sources ready in ${FONTES}"
