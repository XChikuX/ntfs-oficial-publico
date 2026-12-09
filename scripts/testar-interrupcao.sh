#!/bin/bash
# Tests a request interrupted before the driver receives it (kext 0.1.2, patch 0008): a program waits on the NTFS disk,
# is terminated (kill -9) and has to exit at once, and the disk has to keep working afterwards.
# Up to kext 0.1.1 this spun forever inside the kext, holding the request lock, and the whole disk hung until
# restart (Hackintosh, MirrorDisplays, 20/10/2026; docs/correcoes/2026-10-20_disco-travado-ao-encerrar-programa.md).
# WARNING: with kext 0.1.1 loaded this test hangs the test disk and one CPU core until restart. That is why
# it only runs if the loaded kext is the VERSAO_KEXT from config.sh.
#   bash scripts/testar-interrupcao.sh            run the test
#   bash scripts/testar-interrupcao.sh --ensaio   everything but the kill -9 (checks the script; works with any kext)
#   DRV=<driver>                                  another driver (default: build/out/bin/ntfsoficial)
# How: pauses the driver (kill -STOP); stat A may still be delivered to the driver before it stops; stat B is
# guaranteed to stay in the queue, not sent. Kills B, checks that it exited, releases the driver and checks that the disk responds.
# A and B look in different folders: in the same folder B waits for the folder lock, held by A, and never even reaches its own
# request (seen on 20/10/2026: ps "U", lock wait, which cannot be interrupted). Before killing, B has to be in
# "S" (interruptible wait: the msleep with PCATCH of the request itself; macOS's wchan does not show the name, only "-").
# Uses a disk image in build/teste (no real disk), no sudo. Mounts without "local" and with "nobrowse" so that
# Spotlight and the Finder do not ask the disk for anything while the driver is paused.
set -euo pipefail
source "$(dirname "$0")/config.sh"
ENSAIO=0; [ "${1:-}" = "--ensaio" ] && ENSAIO=1

CARREGADA="$(sysctl -n "vfs.generic.${NOME}.version.number" 2>/dev/null || true)"
if [ "${ENSAIO}" = 0 ] && [ "${CARREGADA}" != "${VERSAO_KEXT}" ]; then
    echo "ERROR: loaded kext '${CARREGADA:-none}', this test requires ${VERSAO_KEXT}. With 0.1.1 it hangs the test disk; I did not run it."
    echo "      (--ensaio runs everything except kill -9)"
    exit 1
fi

# Alive = exists and is not a zombie. Stuck in the kext after kill -9 it shows as E ("trying to exit") in ps.
vivo() { local s; s="$(ps -o stat= -p "$1" 2>/dev/null | tr -d ' ')"; [ -n "$s" ] && [[ "$s" != Z* ]]; }
esperar_sair() { for _ in $(seq 1 "$2"); do vivo "$1" || return 0; sleep 0.2; done; ! vivo "$1"; }

T="${BUILD}/teste"; M="${T}/montar-interrupcao"; DRV="${DRV:-${SAIDA}/bin/${NOME}}"
mkdir -p "${T}" "${M}"
DRV_PID=""; A_PID=""; B_PID=""
limpar() {
    [ -n "${DRV_PID}" ] && kill -CONT "${DRV_PID}" 2>/dev/null || true
    for p in ${A_PID} ${B_PID}; do wait "$p" 2>/dev/null || true; done
    umount "${M}" 2>/dev/null || diskutil unmount force "${M}" > /dev/null 2>&1 || true
    [ -n "${P:-}" ] && hdiutil detach -quiet "${P%s*}" 2>/dev/null || true
}
trap limpar EXIT

echo "==> Creating and mounting the test disk (loaded kext: ${CARREGADA:-none})"
hdiutil create -quiet -size 100m -layout GPTSPUD -partitionType "Microsoft Basic Data" -ov "${T}/interrupcao.dmg"
P="$(hdiutil attach -nomount "${T}/interrupcao.dmg" 2>/dev/null | awk '/Microsoft Basic Data/ {print $1}')"
"${SAIDA}/bin/mkntfs" -Q -L "TESTE INTERRUPCAO" "$P" > /dev/null 2>&1
"${DRV}" "$P" "${M}" -o nobrowse,uid="$(id -u)",gid="$(id -g)" > /dev/null 2>&1; sleep 1
mount | grep -qF " on ${M} (" || { echo "ERROR: the test disk did not mount at ${M}"; exit 1; }
printf 'ntfs oficial\n' > "${M}/arquivo.txt"; mkdir "${M}/pasta-a" "${M}/pasta-b"
DRV_PID="$(pgrep -f -- "${P} ${M}" || true)"
[ "$(echo "${DRV_PID}" | wc -w | tr -d ' ')" = 1 ] || { echo "ERROR: could not find exactly one driver for ${M} (${DRV_PID:-none})"; exit 1; }

echo "==> Pausing the driver (${DRV_PID}) and querying the disk"
# Both folders stay in the kernel cache (names and attributes are valid for 1 s in NTFS-3G): only the new name goes to the driver
stat "${M}/pasta-a" "${M}/pasta-b" > /dev/null
kill -STOP "${DRV_PID}"
stat "${M}/pasta-a/nao-existe-$$" > /dev/null 2>&1 & A_PID=$!
sleep 0.3
stat "${M}/pasta-b/nao-existe-$$" > /dev/null 2>&1 & B_PID=$!
sleep 0.5
ESTADO_B="$(ps -o stat= -p "${B_PID}" 2>/dev/null | tr -d ' ')"
echo "    stat A: $(ps -o stat= -p "${A_PID}" | xargs)   stat B: ${ESTADO_B:-exited}"
FALHOU=0
if ! vivo "${B_PID}"; then
    echo "FAIL: stat B was not waiting for the driver (the test did not go through the hang path)"; FALHOU=1
elif [[ "${ESTADO_B}" != S* ]]; then
    echo "FAIL: stat B is not in the interruptible wait of its own request (ps ${ESTADO_B}, expected S): the test is not valid; I did not kill it"; FALHOU=1
elif [ "${ENSAIO}" = 1 ]; then
    echo "ok    stat B waiting for the driver (rehearsal: not killing)"
else
    kill -9 "${B_PID}" 2>/dev/null || true
    if esperar_sair "${B_PID}" 10; then
        echo "ok    stat B was terminated and exited at once, with the request still in the driver's queue"
    else
        echo "FAIL: the terminated stat B is still stuck in the kext after 2 s (ps: $(ps -o stat= -p "${B_PID}"))"; FALHOU=1
    fi
fi

echo "==> Releasing the driver"
kill -CONT "${DRV_PID}"; SOLTO="${DRV_PID}"; DRV_PID=""
for nome in A B; do
    pid="$([ "$nome" = A ] && echo "${A_PID}" || echo "${B_PID}")"
    [ "$nome" = B ] && [ "${ENSAIO}" = 0 ] && continue
    if esperar_sair "${pid}" 25; then echo "ok    stat ${nome} answered"; else echo "FAIL: stat ${nome} did not finish after releasing the driver"; FALHOU=1; fi
done
if [ "$(cat "${M}/arquivo.txt" 2>/dev/null)" = "ntfs oficial" ] && ls "${M}" > /dev/null 2>&1; then
    echo "ok    disk responds afterwards (driver ${SOLTO})"
else
    echo "FAIL: the disk does not respond after releasing the driver"; FALHOU=1
fi

[ "${FALHOU}" = 0 ] && echo "==> Passed" || { echo "==> Failed"; exit 1; }
