#!/bin/bash
# Automatic mounting test (phase 1), imitating plugging in an NTFS HD. Does not use a real disk.
# 1. creates a GPT image with a Windows data partition, formatted with our mkntfs
# 2. attaches normally: macOS chooses who mounts (expected: ntfsoficial, at /Volumes/TESTE OFICIAL)
# 3. writes, ejects and checks the volume
set -euo pipefail
source "$(dirname "$0")/config.sh"

T="${BUILD}/teste"; IMG="${T}/auto.dmg"; ROTULO="TESTE OFICIAL"; PONTO="/Volumes/${ROTULO}"
mkdir -p "${T}"
passo() { echo; echo "==> $*"; }

passo "Creating test image (GPT + Microsoft Basic Data, NTFS \"${ROTULO}\")"
hdiutil create -quiet -size 200m -layout GPTSPUD -partitionType "Microsoft Basic Data" -ov "${IMG}"
PART="$(hdiutil attach -nomount "${IMG}" 2>/dev/null | awk '/Microsoft Basic Data/ {print $1}')"
"${SAIDA}/bin/mkntfs" -Q -L "${ROTULO}" "${PART}" > /dev/null 2>&1
hdiutil detach -quiet "${PART%s*}"

passo "Attaching like a plugged-in HD"
INICIO="$(date '+%Y-%m-%d %H:%M:%S')"
hdiutil attach "${IMG}" > /dev/null
for _ in $(seq 1 20); do mount | grep -q "on ${PONTO} " && break; sleep 1; done
LINHA="$(mount | grep "on ${PONTO} " || true)"
echo "${LINHA:-did not mount at ${PONTO}}"
/usr/bin/log show --start "${INICIO}" --style compact --predicate "subsystem == \"${IDENTIFICADOR}\"" 2>/dev/null | tail -n +2 | cut -c1-220

case "${LINHA}" in
    *"(${NOME},"*) echo "OK: mounted by NTFS Oficial" ;;
    *) echo "FAILED: it was not NTFS Oficial that mounted"; hdiutil detach -quiet "${PART%s*}" || true; exit 1 ;;
esac

passo "Writing as a regular user (without sudo)"
echo "ola" > "${PONTO}/teste.txt"
mkdir "${PONTO}/pasta acentuação"
dd if=/dev/urandom of="${T}/auto.bin" bs=1m count=30 2>/dev/null
cp "${T}/auto.bin" "${PONTO}/pasta acentuação/"
cmp "${T}/auto.bin" "${PONTO}/pasta acentuação/auto.bin" && echo "30 MB copy identical"
ls -la "${PONTO}"

passo "Ejecting like in the Finder"
diskutil eject "${PART%s*}"

passo "Checking the volume"
PART="$(hdiutil attach -nomount "${IMG}" 2>/dev/null | awk '/Microsoft Basic Data/ {print $1}')"
"${SAIDA}/bin/ntfsls" -R "${PART}" | head -20
CK=0; "${BUILD}/rea/bin/ntfsck_2027.0.1_arm64" -s -P "${PART}" > "${T}/ntfsck-auto.txt" 2>&1 || CK=$?
grep -E 'journal|rror|orrupt|Done' "${T}/ntfsck-auto.txt" || true
echo "ntfsck from Tuxera: code ${CK} (101 = no error, it would only change the journal)"
hdiutil detach -quiet "${PART%s*}"
echo; echo "Test finished."
