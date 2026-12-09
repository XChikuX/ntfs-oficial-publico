#!/bin/bash
# Tests the special cases of automatic mounting with test disks (no real disk), without sudo:
#   hibernado    -> NTFS Oficial mounts READ-ONLY and shows the "mounted read-only" notice (never touches the journal)
#   sujo         -> corrupted journal (restart page with random bytes): ntfsrecover fails, the disk is not
#                   changed and it mounts READ-ONLY (EnableAutomaticRecovery = 1, the default)
#   cache        -> journal version 2.0 (metadata in the Fast Startup cache): ntfsrecover refuses without -k
#                   (which would lose data), so READ-ONLY
#   recuperavel  -> dirty but intact journal (scripts/criar-journal-sujo.py): ntfsrecover replays it, the journal
#                   ends up clean and the disk mounts READ-WRITE, without the driver's `recover` option
#   controle     -> /.NTFS-Oficial/disable-driver: the disk is left to Apple's read-only NTFS
# Also checks the reason stored for the app (/private/var/tmp/ntfsoficial/<disk>.motivo): "hibernado",
# "cache-windows" (since 0.2.3; before it was "sujo") or "sujo"; no file = mounted read-write.
# Each disk is attached like a plugged-in HD (macOS decides who mounts it) and then ejected.
# Note: for those that mount read-only the notice window appears on screen (click OK).
# Needs the package installed (scripts/instalar.sh): the mount goes through DiskArbitration.
# Assumes the 2 MiB $LogFile that mkntfs creates on a 100 MB image (criar-journal-sujo.py checks the bits).
set -euo pipefail
source "$(dirname "$0")/config.sh"

T="${BUILD}/teste"; M="${T}/montar-caso"; DRV="${SAIDA}/bin/${NOME}"
mkdir -p "${T}" "${M}"

criar() {  # criar <name> <label> -> prints the partition (attached without mounting)
    hdiutil create -quiet -size 100m -layout GPTSPUD -partitionType "Microsoft Basic Data" -ov "${T}/$1.dmg"
    local p; p="$(hdiutil attach -nomount "${T}/$1.dmg" 2>/dev/null | awk '/Microsoft Basic Data/ {print $1}')"
    "${SAIDA}/bin/mkntfs" -Q -L "$2" "$p" > /dev/null 2>&1
    echo "$p"
}
com_volume() {  # com_volume <partition> <python command on the mount point in sys.argv[1]>
    "${DRV}" "$1" "${M}" -o local,uid="$(id -u)",gid="$(id -g)",norecover > /dev/null 2>&1; sleep 1
    python3 -I -c "$2" "${M}"; umount "${M}"; sleep 1
}

echo "==> Creating the test disks"
P="$(criar hibernado "TESTE HIBERNADO")"
com_volume "$P" "import sys,os; open(os.path.join(sys.argv[1],'hiberfil.sys'),'wb').write(b'hibr'+bytes(8188))"
hdiutil detach -quiet "${P%s*}"

P="$(criar sujo "TESTE SUJO")"
LCN="$("${SAIDA}/bin/ntfsinfo" -v -F '$LogFile' "$P" 2>/dev/null | awk '/Runlist/ {getline; if (!achou) {print $2; achou = 1}}')"
python3 -I -c "import os,sys; f=os.open(sys.argv[1],os.O_RDWR); os.pwrite(f,b'RSTR'+os.urandom(8188),int(sys.argv[2],16)*4096); os.close(f)" "$P" "$LCN"
hdiutil detach -quiet "${P%s*}"

LOG_TAM=2097152
P="$(criar recuperavel "TESTE RECUPERAVEL")"
LCN="$("${SAIDA}/bin/ntfsinfo" -v -F '$LogFile' "$P" 2>/dev/null | awk '/Runlist/ {getline; if (!achou) {print $2; achou = 1}}')"
python3 -I "${RAIZ}/scripts/criar-journal-sujo.py" "$P" "$((LCN * 4096))" "${LOG_TAM}"
hdiutil detach -quiet "${P%s*}"

P="$(criar cache "TESTE CACHE")"
LCN="$("${SAIDA}/bin/ntfsinfo" -v -F '$LogFile' "$P" 2>/dev/null | awk '/Runlist/ {getline; if (!achou) {print $2; achou = 1}}')"
python3 -I "${RAIZ}/scripts/criar-journal-sujo.py" "$P" "$((LCN * 4096))" "${LOG_TAM}" 2.0
hdiutil detach -quiet "${P%s*}"

P="$(criar controle "TESTE CONTROLE")"
com_volume "$P" "import sys,os; os.makedirs(os.path.join(sys.argv[1],'.NTFS-Oficial')); open(os.path.join(sys.argv[1],'.NTFS-Oficial','disable-driver'),'w').close()"
hdiutil detach -quiet "${P%s*}"

FALHAS=0
for caso in "hibernado:${NOME}:no:hibernado" "sujo:${NOME}:no:sujo" "cache:${NOME}:no:cache-windows" \
            "recuperavel:${NOME}:yes:-" "controle:ntfs:no:-"; do
    IFS=: read -r nome tipo_esperado grava_esperado motivo_esperado <<< "${caso}"
    ROT="$(echo "TESTE ${nome}" | tr '[:lower:]' '[:upper:]')"; PONTO="/Volumes/${ROT}"
    INICIO="$(date '+%Y-%m-%d %H:%M:%S')"
    hdiutil attach "${T}/${nome}.dmg" > /dev/null 2>&1 || true
    for _ in $(seq 1 15); do mount | grep -q "on ${PONTO} " && break; sleep 1; done
    LINHA="$(mount | grep "on ${PONTO} " || true)"
    TIPO="$(echo "${LINHA}" | sed -n 's/.*(\([^,]*\),.*/\1/p')"
    if echo x > "${PONTO}/t.txt" 2>/dev/null; then GRAVA="wrote"; else GRAVA="did not write"; fi
    AVISO="$(/usr/bin/log show --start "${INICIO}" --style compact --predicate "subsystem == \"${IDENTIFICADOR}\"" 2>/dev/null | grep -c 'fell back to read-only\|mounted read-only' || true)"
    REPLAY="$(/usr/bin/log show --start "${INICIO}" --style compact --predicate "subsystem == \"${IDENTIFICADOR}\"" 2>/dev/null | grep -c 'Windows journal replayed' || true)"
    DISCO="$(echo "${LINHA}" | awk '{print $1}')"
    MOTIVO="-"; [ -n "${DISCO}" ] && [ -f "/private/var/tmp/${NOME}/${DISCO##*/}.motivo" ] && MOTIVO="$(cat "/private/var/tmp/${NOME}/${DISCO##*/}.motivo")"
    [ "${tipo_esperado}" = "ntfs" ] && MOTIVO="-"   # mounted by Apple: our util did not even run
    esperado_grava="did not write"; [ "${grava_esperado}" = "yes" ] && esperado_grava="wrote"
    OK="ok"; { [ "${TIPO}" = "${tipo_esperado}" ] && [ "${GRAVA}" = "${esperado_grava}" ] && [ "${MOTIVO}" = "${motivo_esperado}" ]; } || { OK="FAILED"; FALHAS=$((FALHAS + 1)); }
    echo "== ${nome}: mounted by '${TIPO:-nobody}' (expected '${tipo_esperado}'), ${GRAVA} (expected: ${esperado_grava}), reason: ${MOTIVO} (expected: ${motivo_esperado}), notice: ${AVISO}, journal replay: ${REPLAY} -> ${OK}"
    [ -n "${DISCO}" ] && { diskutil eject "${DISCO%s*}" > /dev/null 2>&1 || hdiutil detach -quiet "${PONTO}" || true; }
    sleep 2
done
echo; [ "${FALHAS}" = 0 ] && echo "All cases ok." || { echo "${FALHAS} case(s) failed."; exit 1; }
