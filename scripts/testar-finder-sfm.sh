#!/bin/bash
# Level 2: patches 0007 (Finder metadata: chflags, creation date, volume name) and 0008 (SFM names) on the NTFS Oficial
# kext. Needs the build (scripts/compilar.sh) and the installed package with kext VERSAO_KEXT. No sudo, no real disk:
# a disk image in a temporary folder, attached without mounting, mounted by the built driver as the user.
#   bash scripts/testar-finder-sfm.sh
# DRV=<driver> tests another driver (default: build/out/bin/ntfsoficial).
set -uo pipefail
source "$(dirname "$0")/config.sh"
source "${RAIZ}/scripts/comum-testes.sh"
requer_produto

DRV="${DRV:-${SAIDA}/bin/${NOME}}"; BIN="${SAIDA}/bin"
pasta_temporaria; TMP="${CT_TMP}"; M="${TMP}/mp"; mkdir -p "${M}"
PART=""
encerrar() { umount "${M}" 2> /dev/null; soltar_imagem; limpar_temporaria; }
trap encerrar EXIT

cc -o "${TMP}/xt" -x c - <<'CEOF' || pular_tudo "setattrlist helper did not compile"
/* xt crtime <file> <seconds> | xt volname <mount point> <name> : creation date and volume name via setattrlist */
#include <sys/attr.h>
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
int main(int c, char **v) {
    struct attrlist al; memset(&al, 0, sizeof al); al.bitmapcount = ATTR_BIT_MAP_COUNT;
    if (c == 4 && !strcmp(v[1], "crtime")) {
        struct timespec t = { atol(v[3]), 0 }; al.commonattr = ATTR_CMN_CRTIME;
        return setattrlist(v[2], &al, &t, sizeof t, 0) ? (perror("setattrlist"), 1) : 0;
    }
    if (c == 4 && !strcmp(v[1], "volname")) {
        struct { u_int32_t len; attrreference_t ref; char b[256]; } a; al.volattr = ATTR_VOL_INFO | ATTR_VOL_NAME;
        a.ref.attr_dataoffset = sizeof(attrreference_t); a.ref.attr_length = strlen(v[3]) + 1;
        strcpy(a.b, v[3]); a.len = sizeof a;
        return setattrlist(v[2], &al, &a.ref, sizeof(attrreference_t) + a.ref.attr_length, 0) ? (perror("setattrlist"), 1) : 0;
    }
    return 2;
}
CEOF

imagem_anexada "${TMP}/f.dmg" 200m ROTULO || pular_tudo "could not create and attach the test image"
montar() {
    "${DRV}" "${PART}" "${M}" -o "local,uid=$(id -u),gid=$(id -g),norecover${1:+,$1}" > "${TMP}/drv.log" 2>&1; sleep 1
    montado "${M}" || { falha "mount ($1): $(tail -3 "${TMP}/drv.log")"; return 1; }
}
desmontar() { umount "${M}" 2> /dev/null || { sleep 2; umount "${M}"; }; sleep 1; }
flags() { ls -ldO "$1" | awk '{print $5}'; }

secao "A. Finder flags, creation date, volume name (patch 0007)"
montar && {
    echo x > "${M}/arq"
    roda "chflags hidden" chflags hidden "${M}/arq"
    contem "the file shows the hidden flag" "$(flags "${M}/arq")" "hidden"
    mkdir "${M}/pasta"; chflags uchg "${M}/pasta" 2> /dev/null
    nao_contem "a folder never ends up immutable" "$(flags "${M}/pasta")" "uchg"
    echo y > "${M}/ro"
    roda "chflags uchg on a file" chflags uchg "${M}/ro"
    contem "the file shows uchg" "$(flags "${M}/ro")" "uchg"
    rm -f "${M}/ro" 2> /dev/null
    [ -e "${M}/ro" ] && ok "a uchg (read-only) file cannot be deleted" || falha "a uchg file was deleted"
    chflags nouchg "${M}/ro" 2> /dev/null
    roda "setattrlist(ATTR_CMN_CRTIME)" "${TMP}/xt" crtime "${M}/arq" 1000000000
    igual "creation date reads back" "$(stat -f %B "${M}/arq")" "1000000000"
    desmontar
    contem "on disk: HIDDEN attribute" "$("${BIN}/ntfsinfo" -F /arq "${PART}" 2> /dev/null)" "HIDDEN"
    montar && {
        contem "hidden survives a remount" "$(flags "${M}/arq")" "hidden"
        igual "creation date survives a remount" "$(stat -f %B "${M}/arq")" "1000000000"
        roda "rename the volume (setattrlist ATTR_VOL_NAME)" "${TMP}/xt" volname "${M}" "NOVO NOME"
        desmontar
        contem "on disk: new volume label" "$("${BIN}/ntfslabel" "${PART}" 2>&1)" "NOVO NOME"
    }
}

secao "B. SFM names (patch 0008)"
montar sfmconv && {
    touch "${M}/a:b?c*.txt" "${M}/fim." "${M}/fim "
    igual "names listed back unchanged" "$(cd "${M}" && ls -1 | grep -E '^(a:b|fim)' | tr '\n' '|')" "a:b?c*.txt|fim |fim.|"
    desmontar
    disco="$("${BIN}/ntfsls" "${PART}" 2> /dev/null)"
    contem "on disk: ':' '?' '*' as U+F022 U+F025 U+F021" "${disco}" "$(u 'a\uf022b\uf025c\uf021.txt')"
    contem "on disk: trailing '.' as U+F029" "${disco}" "$(u 'fim\uf029')"
    contem "on disk: trailing space as U+F028" "${disco}" "$(u 'fim\uf028')"
    montar nosfmconv && {
        contem "without sfmconv the stored characters show as they are" "$(ls -1 "${M}")" "$(u 'a\uf022b')"
        desmontar
    }
    montar windows_names && {
        recusa "windows_names (no sfmconv) refuses a:b" "Invalid argument" touch "${M}/a:b"
        desmontar
    }
}

secao "C. Consistency check of the result (Tuxera's ntfsck if it runs here, else ntfsfix -n)"
VERIFICACAO=0; verificar_volume "${PART}" "${TMP}/verificacao.log" || VERIFICACAO=$?
case "${VERIFICACAO}" in
    0) ok "no error (${VERIFICADOR})" ;;
    1) falha "${VERIFICADOR}: $(tail -5 "${TMP}/verificacao.log" | tr '\n' ' ')" ;;
    *) pulou "volume not checked: ${VERIFICADOR}" ;;
esac

fim_dos_testes
