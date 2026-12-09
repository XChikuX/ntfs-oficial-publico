#!/bin/bash
# Tests the "events only" open that file sharing (smbd) does on NTFS disks when another Mac
# opens the disk over the network: O_EVTONLY | O_SYMLINK with the policy that removes read and write (VNOP_OPEN reaches the
# kext with 0x208000). The policy asks for an Apple entitlement, so the test adds O_EXEC, which also arrives without read
# or write (0x40208000) and lands in the same kext branch. Up to kext 0.1.1 this was a panic; patch 0007 (kext 0.1.2)
# treats it as read-only, like Tuxera.
# WARNING: with kext 0.1.1 loaded the test brings the Mac down. That is why it only runs if the loaded kext is VERSAO_KEXT
# from config.sh (install with scripts/instalar.sh --kext-novo, approve in Settings and restart first).
# Uses a disk image in build/teste (no real disk), no sudo. Program: scripts/diagnostico/abrir_so_eventos.c.
set -euo pipefail
source "$(dirname "$0")/config.sh"

CARREGADA="$(sysctl -n "vfs.generic.${NOME}.version.number" 2>/dev/null || true)"
if [ "${CARREGADA}" != "${VERSAO_KEXT}" ]; then
    echo "ERROR: loaded kext '${CARREGADA:-none}', this test requires ${VERSAO_KEXT}. With 0.1.1 it causes a panic; I did not run it."
    exit 1
fi

T="${BUILD}/teste"; M="${T}/montar-evtonly"; PROG="${T}/abrir_so_eventos"
mkdir -p "${T}" "${M}"
clang -std=gnu17 -O2 -Wall -Werror "${RAIZ}/scripts/diagnostico/abrir_so_eventos.c" -o "${PROG}"

echo "==> Creating and mounting the test disk"
hdiutil create -quiet -size 100m -layout GPTSPUD -partitionType "Microsoft Basic Data" -ov "${T}/evtonly.dmg"
P="$(hdiutil attach -nomount "${T}/evtonly.dmg" 2>/dev/null | awk '/Microsoft Basic Data/ {print $1}')"
trap 'umount "${M}" 2>/dev/null || true; hdiutil detach -quiet "${P%s*}" 2>/dev/null || true' EXIT
"${SAIDA}/bin/mkntfs" -Q -L "TESTE EVTONLY" "$P" > /dev/null 2>&1
"${SAIDA}/bin/${NOME}" "$P" "${M}" -o local,uid="$(id -u)",gid="$(id -g)" > /dev/null 2>&1; sleep 1
mount | grep -qF " on ${M} (" || { echo "ERROR: the test disk did not mount at ${M}"; exit 1; }
printf 'ntfs oficial\n' > "${M}/arquivo.txt"; mkdir "${M}/pasta"; ln -s arquivo.txt "${M}/atalho"

echo "==> Opening like smbd"
INICIO="$(date '+%Y-%m-%d %H:%M:%S')"
FALHOU=0
"${PROG}" "${M}/arquivo.txt" "${M}/pasta" || FALHOU=1
echo "    symbolic link (display only; the driver may refuse the open of the link itself):"
"${PROG}" -i "${M}/atalho"
[ "$(cat "${M}/arquivo.txt")" = "ntfs oficial" ] || { echo "FAIL: the file content changed"; FALHOU=1; }

# open and close on the same fufh: if they do not match, the kext complains at close. Kernel only: "log show" itself logs
# its own arguments (with the searched text) and counted as a warning (20/10/2026).
AVISOS="$(/usr/bin/log show --start "${INICIO}" --style compact \
    --predicate "process == \"kernel\" AND eventMessage CONTAINS \"${NOME}: fufh invalid\"" 2>/dev/null \
    | grep -c "fufh invalid" || true)"
if [ "${AVISOS}" != 0 ]; then echo "FAIL: ${AVISOS} 'fufh invalid' warnings from the kext in the log"; FALHOU=1; fi

[ "${FALHOU}" = 0 ] && echo "==> Passou: nenhuma abertura derrubou o kext" || { echo "==> Falhou"; exit 1; }
