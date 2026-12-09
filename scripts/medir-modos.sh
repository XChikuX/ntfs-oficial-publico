#!/bin/bash
# Compares asynchronous writes (default: EnableCaching = 1 -> nosyncwrites) and synchronous (how Tuxera mounts: the kext
# only turns on MNT_ASYNC with nosyncwrites, and no Tuxera program passes that option; REA, 18/10/2026).
# No sudo: synchronous mode is turned on by the control file /.NTFS-Oficial/disable-caching on the disk itself,
# which is deleted at the end.
#   bash scripts/medir-modos.sh /Volumes/Filmes [MB_do_arquivo_grande] [quantidade_de_arquivos_pequenos]
set -euo pipefail
source "$(dirname "$0")/config.sh"

PONTO="${1:?give the mount point, e.g.: /Volumes/Movies}"
MB="${2:-2048}"; N="${3:-3000}"
DISCO="$(mount | awk -v p="${PONTO}" '$3==p {print $1}')"
[ -n "${DISCO}" ] || { echo "ERROR: nothing mounted at ${PONTO}"; exit 1; }
CONTROLE="${PONTO}/.NTFS-Oficial/disable-caching"
remontar() { diskutil unmount "${DISCO}" >/dev/null && diskutil mount "${DISCO}" >/dev/null; }
modo() { mount | grep " on ${PONTO} " | grep -o -E 'asynchronous|synchronous' | head -1; }
[ -e "${CONTROLE}" ] && { echo "ERROR: ${CONTROLE} already exists; delete it first"; exit 1; }
trap 'rm -f "${CONTROLE}"; rmdir "${PONTO}/.NTFS-Oficial" 2>/dev/null || true' EXIT

medir() {
    echo; echo "######## $(modo) ########"
    bash "${RAIZ}/scripts/medir-velocidade.sh" "${PONTO}" "${MB}"
    bash "${RAIZ}/scripts/medir-arquivos-pequenos.sh" "${PONTO}" "${N}"
}

medir
mkdir -p "${PONTO}/.NTFS-Oficial"; : > "${CONTROLE}"; remontar
[ "$(modo)" = synchronous ] || { echo "ERROR: did not mount synchronously (mode: $(modo))"; exit 1; }
medir
rm -f "${CONTROLE}"; rmdir "${PONTO}/.NTFS-Oficial" 2>/dev/null || true; remontar
echo; echo "Back to default: $(modo)"
