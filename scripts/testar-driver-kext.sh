#!/bin/bash
# Level 2: the patched driver on the NTFS Oficial kext, for what fuse-t cannot show (scripts/testar-driver-fuse-t.sh
# reports those as "skip"). Needs the build (scripts/compilar.sh) and the installed package with kext VERSAO_KEXT.
# No sudo, no real disk: a disk image in a temporary folder, attached without mounting, mounted by the built driver.
#   bash scripts/testar-driver-kext.sh [--rapido]
# Checks:
#   - pathconf: the volume says it is case-insensitive and case-preserving (patch 0011 sets FUSE_CASE_INSENSITIVE)
#   - case-only rename of a file and of a folder keeps the file (patch 0011; upstream ignore_case deleted it)
#   - renaming one hard link onto another changes nothing, as POSIX and HFS+/APFS do (patch 0011)
#   - a folder with names over 255 UTF-8 bytes still lists (finding #1; patch 0009 cuts at a whole character)
#   - random operations checked against a reference folder (scripts/estresse.py)
set -uo pipefail
source "$(dirname "$0")/config.sh"
source "${RAIZ}/scripts/comum-testes.sh"
requer_produto
RAPIDO=0; [ "${1:-}" = "--rapido" ] && RAPIDO=1
OPERACOES=1500; [ "${RAPIDO}" = 1 ] && OPERACOES=300

DRV="${SAIDA}/bin/${NOME}"; BIN="${SAIDA}/bin"
NP="${BUILD}/src-$(uname -m)/ntfs-3g/ntfsprogs"     # ntfscp/ntfscat are not copied to build/out/bin
pasta_temporaria; TMP="${CT_TMP}"; M="${TMP}/mp"; mkdir -p "${M}"
PART=""
encerrar() { umount "${M}" 2> /dev/null; soltar_imagem; limpar_temporaria; }
trap encerrar EXIT

# Options built by ferramentas/ntfsoficial_util/montar.c (defaults), as a regular user
OPCOES="local,uid=$(id -u),gid=$(id -g),sfmconv,ignore_case,nfconv,streams_interface=openxattr,native_xattr,norecover,volname=teste"
montar()    { "${DRV}" "${PART}" "${M}" -o "${1:-${OPCOES}}" > "${TMP}/drv.log" 2>&1; sleep 1
              montado "${M}" || { falha "mount: $(tail -3 "${TMP}/drv.log")"; return 1; }; }
desmontar() { umount "${M}" 2> /dev/null || { sleep 2; umount "${M}"; }; sleep 1; }
listar()    { python3 -I -c 'import os,sys; print("|".join(sorted(os.listdir(sys.argv[1]))))' "$1"; }

cc -o "${TMP}/pc" -x c - <<'CEOF' || falha "pathconf helper did not compile"
#include <stdio.h>
#include <unistd.h>
int main(int c, char **v) { printf("%ld %ld\n", pathconf(v[1], _PC_CASE_SENSITIVE), pathconf(v[1], _PC_CASE_PRESERVING)); return c != 2; }
CEOF

imagem_anexada "${TMP}/k.dmg" 300m TESTE || pular_tudo "could not create and attach the test image"

secao "1. Case (patch 0011)"
montar && {
    igual "pathconf: case-sensitive = 0, case-preserving = 1" "$("${TMP}/pc" "${M}")" "0 1"
    echo conteudo > "${M}/Report.txt"
    roda "mv Report.txt report.txt" mv "${M}/Report.txt" "${M}/report.txt"
    igual "the file keeps its content under the new case" "$(cat "${M}/report.txt" 2>&1)" "conteudo"
    igual "listed with the new case only" "$(listar "${M}" | tr '|' '\n' | grep -i '^report.txt$' | tr '\n' '|')" "report.txt|"
    mkdir "${M}/Pasta"; echo dentro > "${M}/Pasta/f.txt"
    roda "mv Pasta PASTA" mv "${M}/Pasta" "${M}/PASTA"
    igual "folder content survives the case-only rename" "$(cat "${M}/PASTA/f.txt" 2>&1)" "dentro"
    echo h > "${M}/h1"; ln "${M}/h1" "${M}/h2"
    roda "mv h1 h2 (two hard links of one file)" mv "${M}/h1" "${M}/h2"
    igual "both names stay, as POSIX and HFS+/APFS do" "$(listar "${M}" | tr '|' '\n' | grep '^h[12]$' | tr '\n' ' ')" "h1 h2 "
    igual "link count still 2" "$(stat -f %l "${M}/h2" 2>&1)" "2"
    desmontar
    disco="$("${BIN}/ntfsls" -f "${PART}" 2> /dev/null)"
    igual "on disk: report.txt only" "$(printf '%s\n' "${disco}" | grep -i '^report.txt$' | tr '\n' ' ')" "report.txt "
    contem "on disk: PASTA" "${disco}" "PASTA"
}

secao "2. A folder with names over 255 UTF-8 bytes (finding #1, patch 0009)"
if [ -x "${NP}/ntfscp" ]; then
    echo curto > "${TMP}/s.txt"
    "${NP}/ntfscp" -f "${PART}" "${TMP}/s.txt" "/$(python3 -I -c 'print("文"*100+".txt", end="")')" > /dev/null 2>&1
    "${NP}/ntfscp" -f "${PART}" "${TMP}/s.txt" "/$(python3 -I -c 'print("ж"*130+".txt", end="")')" > /dev/null 2>&1
    "${NP}/ntfscp" -f "${PART}" "${TMP}/s.txt" "/short.txt" > /dev/null 2>&1
    montar && {
        if saida="$(python3 -I -c 'import os,sys; n=os.listdir(os.fsencode(sys.argv[1])); [x.decode() for x in n]; print(len(n), b"short.txt" in n)' "${M}" 2>&1)"; then
            contem "the folder lists (no EIO) and short.txt is there" "${saida}" "True"
        else
            falha "listing the folder: ${saida}"
        fi
        desmontar
    }
else
    pulou "long names: ${NP}/ntfscp not found (built by scripts/compilar-usuario.sh)"
fi

secao "3. Stress: ${OPERACOES} random operations checked against a reference folder"
soltar_imagem
imagem_anexada "${TMP}/e.dmg" 2g ESTRESSE && montar && {
    mkdir -p "${TMP}/ref"
    if saida="$(limite 1800 python3 -I "${RAIZ}/scripts/estresse.py" "${TMP}/ref" "${M}" "${OPERACOES}" 2>&1)"; then
        ok "no divergence"
    else
        falha "estresse.py: $(printf '%s' "${saida}" | tail -5)"
    fi
    desmontar
}

fim_dos_testes
