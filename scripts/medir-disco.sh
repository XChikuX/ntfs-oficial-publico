#!/bin/bash
# Sequential and random read/write benchmark on a mounted volume (no sudo), in the style of CrystalDiskMark:
# SEQ1M Q8, SEQ1M Q1, RND4K Q32, RND4K Q1, each read and write. Writes a test file of random data, measures, deletes it.
#   bash scripts/medir-disco.sh /Volumes/Filmes [MiB_do_arquivo] [segundos_por_rodada] [rodadas]
# Defaults: 1024 MiB, 5 s, 3 runs (best one reported): about 2 minutes plus writing the file.
# The page cache is bypassed (F_NOCACHE), so nothing needs remounting; it also works on an image mounted directly.
# How it measures: scripts/diagnostico/medir_disco.c.
set -euo pipefail
source "$(dirname "$0")/config.sh"

PONTO="${1:?give the mount point, e.g.: /Volumes/Movies}"
MB="${2:-1024}"; SEG="${3:-5}"; RODADAS="${4:-3}"
T="${BUILD}/teste"; PROG="${T}/medir_disco"; DESTINO="${PONTO}/_teste_disco_${NOME}.bin"
mkdir -p "${T}"
clang -std=gnu17 -O2 -Wall -Wextra -Werror -pthread "${RAIZ}/scripts/diagnostico/medir_disco.c" -o "${PROG}"

LINHA="$(mount | grep -F " on ${PONTO} (" || true)"
[ -n "${LINHA}" ] || { echo "ERROR: nothing mounted at ${PONTO}"; exit 1; }
echo "Volume: ${LINHA}"
LIVRE_MB="$(df -m "${PONTO}" | awk 'NR==2 {print $4}')"
[ "${LIVRE_MB}" -gt "$((MB + 64))" ] || { echo "ERROR: ${LIVRE_MB} MB free at ${PONTO}, the test needs ${MB} MB plus margin"; exit 1; }

trap 'rm -f "${DESTINO}"' EXIT
"${PROG}" -s "${MB}" -t "${SEG}" -n "${RODADAS}" "${DESTINO}"
