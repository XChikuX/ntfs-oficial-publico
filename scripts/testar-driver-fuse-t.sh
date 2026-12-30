#!/bin/bash
# Level 1: the patched NTFS-3G driver, without the kext. It is built against fuse-t (userspace FUSE for macOS: no kext,
# no SIP change; it serves the volume over a local NFSv4 server) and checked on NTFS image files. ~10 minutes (~3 with
# --rapido). No sudo, no real disk: the images are plain files in a temporary folder outside the repository.
#   bash scripts/testar-driver-fuse-t.sh [--rapido]
# Needs: fuse-t (https://www.fuse-t.org), and Homebrew's autoconf automake libtool pkg-config (the driver's build).
# Builds in build/fuse-t/ (again only when the sources, the patches or this script change).
#
# What fuse-t cannot show, because its NFS layer answers or drops the request before the driver sees it, is reported as
# "skip" with the reason, never as ok: case-only and hard-link renames, pathconf, chflags, renaming the volume, and the
# kext's own name-length behavior. Level 2 (the kext) checks those. Background: docs/testes/2026-12-10_driver-no-fuse-t.md.
set -uo pipefail
source "$(dirname "$0")/config.sh"
source "${RAIZ}/scripts/comum-testes.sh"
RAPIDO=0; [ "${1:-}" = "--rapido" ] && RAPIDO=1
OPERACOES=1500; [ "${RAPIDO}" = 1 ] && OPERACOES=300

# ---- requirements
FUSET_INC=""
for d in /usr/local/include/fuse "/Library/Application Support/fuse-t/include/fuse"; do
    [ -f "${d}/fuse_lowlevel.h" ] && { FUSET_INC="${d}"; break; }
done
FUSET_LIB=""
for d in /usr/local/lib "/Library/Application Support/fuse-t/lib"; do
    ls "${d}"/libfuse-t*.dylib > /dev/null 2>&1 && { FUSET_LIB="${d}"; break; }
done
[ -n "${FUSET_INC}" ] && [ -n "${FUSET_LIB}" ] || pular_tudo "fuse-t is not installed (https://www.fuse-t.org)"
FALTA=""
for c in autoconf automake pkg-config make clang; do existe_comando "${c}" || FALTA="${FALTA} ${c}"; done
existe_comando glibtoolize || existe_comando libtoolize || FALTA="${FALTA} libtool"
[ -z "${FALTA}" ] || pular_tudo "missing build tools:${FALTA} (brew install autoconf automake libtool pkg-config)"
[ -f "${TERCEIROS}/ntfs-3g/src/lowntfs-3g.c" ] || pular_tudo "terceiros/ntfs-3g not checked out (git submodule update --init terceiros/ntfs-3g)"

DIR="${BUILD}/fuse-t"; N3G="${DIR}/ntfs-3g"; DRV="${N3G}/src/lowntfs-3g"; P="${N3G}/ntfsprogs"
pasta_temporaria; TMP="${CT_TMP}"; MNT="${TMP}/mnt"; mkdir -p "${MNT}"
DRVPID=""
encerrar() {
    if [ -n "${DRVPID}" ]; then umount "${MNT}" 2> /dev/null || umount -f "${MNT}" 2> /dev/null; sleep 1; kill "${DRVPID}" 2> /dev/null; fi
    limpar_temporaria
}
trap encerrar EXIT

# ---- 1. build
secao "1. Build against fuse-t (${FUSET_INC})"
# Rebuild when the NTFS-3G commit, the patches, the m4 macros or the build recipe below (RECEITA) change
RECEITA=2   # 2: LT_MULTI_MODULE (see scripts/compilar-usuario.sh)
CARIMBO="$( { echo "${RECEITA} ${FUSET_INC} ${FUSET_LIB}"; git -C "${TERCEIROS}/ntfs-3g" rev-parse HEAD; cat "${RAIZ}"/driver/patches/*.patch "${RAIZ}"/driver/m4/*.m4; } | shasum | cut -c1-16)"
if [ -x "${DRV}" ] && [ "$(cat "${DIR}/carimbo" 2> /dev/null)" = "${CARIMBO}" ]; then
    ok "driver already built from these sources (${DIR})"
else
    rm -rf "${DIR}"; mkdir -p "${DIR}"
    LOG="${DIR}/build.log"
    compilar_driver() (   # subshell: set -e and cd stay inside
        set -e
        rsync -a --exclude .git "${TERCEIROS}/ntfs-3g/" "${N3G}/"
        mkdir -p "${N3G}/m4"; cp "${RAIZ}"/driver/m4/*.m4 "${N3G}/m4/"
        for p in "${RAIZ}"/driver/patches/*.patch; do echo "== $(basename "${p}")"; patch -d "${DIR}" -p1 --forward < "${p}"; done
        cd "${N3G}"; ./autogen.sh
        env ac_cv_header_libintl_h=no LT_MULTI_MODULE=1 \
            FUSE_MODULE_CFLAGS="-I${FUSET_INC} -D_FILE_OFFSET_BITS=64 -D_DARWIN_USE_64_BIT_INODE" \
            FUSE_MODULE_LIBS="-L${FUSET_LIB} -Wl,-rpath,${FUSET_LIB} -lfuse-t -liconv" \
            CFLAGS="-std=gnu17 -O2" \
            ./configure --disable-shared --enable-static --disable-ldconfig --disable-mtab \
                        --disable-plugins --enable-extras --with-fuse=external
        make -j"$(sysctl -n hw.ncpu)"
    )
    if compilar_driver > "${LOG}" 2>&1; then
        echo "${CARIMBO}" > "${DIR}/carimbo"; ok "driver and ntfsprogs built (log: ${LOG})"
    else
        falha "build failed; last lines of ${LOG}:"$'\n'"$(tail -15 "${LOG}")"; fim_dos_testes; exit 1
    fi
fi
cd "${RAIZ}"
SIMBOLOS="$(nm -u "${DRV}" 2> /dev/null)"
case "${SIMBOLOS}" in *_fuse_reply_xtimes*) ok "patch 0007 is compiled in (fuse_reply_xtimes)" ;; *) falha "fuse_reply_xtimes not referenced by the driver" ;; esac
if clang -std=gnu17 -O2 -Wall -DHAVE_CONFIG_H -I"${N3G}" -I"${N3G}/include/ntfs-3g" "${RAIZ}/scripts/diagnostico/verificar_disco.c" \
        "${N3G}/libntfs-3g/.libs/libntfs-3g.a" -liconv -framework CoreFoundation -o "${TMP}/verificar_disco" > "${TMP}/vd.log" 2>&1; then
    ok "scripts/diagnostico/verificar_disco.c compiles"
else
    falha "verificar_disco.c: $(tail -3 "${TMP}/vd.log")"
fi
cc -o "${TMP}/xt" -x c - <<'CEOF' || falha "setattrlist helper did not compile"
/* xt crtime <file> <seconds>: creation date via setattrlist */
#include <sys/attr.h>
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
int main(int c, char **v) {
    struct attrlist al; memset(&al, 0, sizeof al); al.bitmapcount = ATTR_BIT_MAP_COUNT;
    if (c != 4 || strcmp(v[1], "crtime")) return 2;
    struct timespec t = { atol(v[3]), 0 }; al.commonattr = ATTR_CMN_CRTIME;
    return setattrlist(v[2], &al, &t, sizeof t, 0) ? (perror("setattrlist"), 1) : 0;
}
CEOF

# ---- helpers: image, mount, unmount
# Options from ferramentas/ntfsoficial_util/montar.c, minus the kext-only ones (local, iosize=, allow_other, nosyncwrites)
BASE="uid=$(id -u),gid=$(id -g),sfmconv,ignore_case,nfconv,streams_interface=openxattr,native_xattr,norecover,volname=teste"
novo_img() {   # novo_img <name> [size]: fresh NTFS image file
    IMG="${TMP}/$1.img"; rm -f "${IMG}"; mkfile -n "${2:-100m}" "${IMG}"
    "${P}/mkntfs" -q -F -f -L teste "${IMG}" > /dev/null 2>&1 || { falha "mkntfs on $1"; return 1; }
}
montar() {     # montar [options replacing BASE]: mount ${IMG} on ${MNT}
    local o="${1:-${BASE}}"
    "${DRV}" "${IMG}" "${MNT}" -o "${o},no_detach" > "${TMP}/drv.log" 2>&1 & DRVPID=$!
    local i
    # Up to 150 s: right after another unmount, fuse-t's first NFS mount attempt can hang until it times out
    # (~2 min, "exit status 60" in ~/Library/Logs/fuse-t/fuse-t.log) and fuse-t then retries by itself.
    for i in $(seq 1 600); do
        montado "${MNT}" && return 0
        kill -0 "${DRVPID}" 2> /dev/null || break
        sleep 0.25
    done
    falha "mount (${o}): $(tail -3 "${TMP}/drv.log")"
    umount -f "${MNT}" 2> /dev/null; kill "${DRVPID}" 2> /dev/null; sleep 1
    pkill -f "go-nfsv4 .*${MNT}" 2> /dev/null; kill -9 "${DRVPID}" 2> /dev/null; DRVPID=""; return 1
}
desmontar() {  # unmount and wait for the driver to exit, so ntfsprogs see a closed image
    [ -n "${DRVPID}" ] || return 0
    limite 30 umount "${MNT}" > /dev/null 2>&1 || { sleep 2; limite 30 umount "${MNT}" > /dev/null 2>&1; }
    local i rc
    for i in $(seq 1 80); do kill -0 "${DRVPID}" 2> /dev/null || break; sleep 0.25; done
    kill -0 "${DRVPID}" 2> /dev/null && { kill "${DRVPID}"; sleep 2; }
    wait "${DRVPID}"; rc=$?; DRVPID=""
    [ "${rc}" = 0 ] || falha "driver exit code ${rc} after unmount"
    # wait for fuse-t's NFS server of this mount to go, so the next mount does not race it for the port
    for i in $(seq 1 40); do pgrep -f "go-nfsv4 .*${MNT}" > /dev/null || break; sleep 0.25; done
    sleep 1
}
nomes_no_disco() { "${P}/ntfsls" -f "${IMG}" 2> /dev/null; }   # names as stored (ntfsls prints them in NFD on macOS)
listar() { python3 -I -c 'import os,sys; print("\n".join(sorted(os.listdir(sys.argv[1]))))' "${MNT}"; }

# ---- 2. basic read/write
secao "2. Mount, write, read, unmount"
novo_img basico && montar && {
    printf 'ntfs oficial\n' > "${MNT}/a.txt"
    igual "read back through the mount" "$(cat "${MNT}/a.txt")" "ntfs oficial"
    dd if=/dev/urandom of="${TMP}/10m.bin" bs=1m count=10 2> /dev/null
    cp "${TMP}/10m.bin" "${MNT}/10m.bin"
    cmp -s "${TMP}/10m.bin" "${MNT}/10m.bin" && ok "10 MB copy identical through the mount" || falha "10 MB copy differs"
    desmontar
    igual "content on disk (ntfscat)" "$("${P}/ntfscat" "${IMG}" /a.txt 2> /dev/null)" "ntfs oficial"
    "${P}/ntfscat" "${IMG}" /10m.bin 2> /dev/null | cmp -s - "${TMP}/10m.bin" && ok "10 MB file identical on disk" || falha "10 MB file differs on disk"
}

# ---- 3. SFM names (patch 0008)
secao "3. Characters Windows forbids, stored as SFM private-use characters (patch 0008)"
novo_img sfm && montar && {
    for n in 'a:b' 'q?' 'trail.' 'trail '; do touch "${MNT}/${n}"; done
    igual "names listed back unchanged" "$(listar | tr '\n' '|')" "a:b|q?|trail |trail.|"
    desmontar
    disco="$(nomes_no_disco)"
    for par in "a\\uf022b" "q\\uf025" "trail\\uf029" "trail\\uf028"; do
        n="$(u "${par}")"
        printf '%s\n' "${disco}" | grep -xF -- "${n}" > /dev/null && ok "on disk as $(codepoints "${n}")" || falha "$(codepoints "${n}") not on disk; found: $(printf '%s' "${disco}" | tr '\n' ' ')"
    done
}

# ---- 4. names that cannot make the round trip (patch 0010)
secao "4. New names with SFM characters are refused, existing ones keep working (patch 0010)"
novo_img sfm2 && {
    echo existing > "${TMP}/x.txt"
    "${P}/ntfscp" -f "${IMG}" "${TMP}/x.txt" "/real:colon" > /dev/null 2>&1   # ':' stored literally, as Linux would
    "${P}/ntfscp" -f "${IMG}" "${TMP}/x.txt" "/del:me" > /dev/null 2>&1
    montar && {
        recusa "touch with U+F022 inside" "Invalid argument" touch "${MNT}/$(u 'lit\uf022x')"
        recusa "touch ending in U+F029" "Invalid argument" touch "${MNT}/$(u 'end\uf029')"
        recusa "touch with U+F001" "Invalid argument" touch "${MNT}/$(u 'ctl\uf001x')"
        recusa "mkdir with U+F022" "Invalid argument" mkdir "${MNT}/$(u 'dir\uf022x')"
        recusa "symlink named with U+F025" "Invalid argument" ln -s alvo "${MNT}/$(u 'lnk\uf025')"
        echo n > "${MNT}/normal.txt"
        recusa "rename to a name with U+F027" "Invalid argument" mv "${MNT}/normal.txt" "${MNT}/$(u 'mv\uf027x')"
        [ -f "${MNT}/normal.txt" ] && ok "the refused rename left normal.txt in place" || falha "normal.txt disappeared"
        roda "U+F029 in the middle is allowed" touch "${MNT}/$(u 'mid\uf029x')"
        roda "U+F02A (outside the swap range) is allowed" touch "${MNT}/$(u 'logo\uf02a')"
        ex="${MNT}/$(u 'real\uf022colon')"
        igual "existing ':' file is listed and readable" "$(cat "${ex}" 2>&1)" "existing"
        roda "existing ':' file accepts an append" sh -c "echo more >> '${ex}'"
        roda "existing ':' file can be renamed" mv "${ex}" "${MNT}/renamed.txt"
        igual "renamed file has both lines" "$(tr '\n' ' ' < "${MNT}/renamed.txt")" "existing more "
        roda "existing ':' file can be deleted" rm "${MNT}/$(u 'del\uf022me')"
        desmontar
        disco="$(nomes_no_disco)"
        nao_contem "no refused name reached the disk" "${disco}" "lit"
        nao_contem "deleted file is gone" "${disco}" "del"
    }
}

# ---- 5. long names (patch 0009)
secao "5. Names longer than 255 UTF-8 bytes (patch 0009)"
novo_img longos && {
    echo curto > "${TMP}/s.txt"
    for spec in "文:100" "ж:130" "\\U0001F600:64"; do
        nome="$(python3 -I -c 'import sys; c,k=sys.argv[1].rsplit(":",1); c=c.encode().decode("unicode_escape"); print(c*int(k)+".txt", end="")' "${spec}")"
        "${P}/ntfscp" -f "${IMG}" "${TMP}/s.txt" "/${nome}" > /dev/null 2>&1 || falha "ntfscp of a long name (${spec})"
    done
    "${P}/ntfscp" -f "${IMG}" "${TMP}/s.txt" "/short.txt" > /dev/null 2>&1
    montar && {
        if saida="$(python3 -I - "${MNT}" <<'EOF'
import os, sys
nomes = os.listdir(os.fsencode(sys.argv[1]))
ruins = [n for n in nomes if len(n) > 255]
for n in nomes:
    try: n.decode("utf-8")
    except UnicodeDecodeError: ruins.append(n)
print("short.txt" if b"short.txt" in nomes else "short.txt missing", len(nomes), ruins)
sys.exit(1 if ruins or b"short.txt" not in nomes else 0)
EOF
)"; then ok "the folder lists, short.txt is there, every name is valid UTF-8 of at most 255 bytes (${saida})"
        else falha "listing: ${saida}"
        fi
        igual "short.txt opens" "$(cat "${MNT}/short.txt" 2>&1)" "curto"
        desmontar
    }
    pulou "the kext's readdir with names over 255 bytes (finding #1): needs the kext (level 2)"
}

# ---- 6. case (patch 0011 + ignore_case)
secao "6. Case-insensitive and case-preserving (patch 0011, ignore_case)"
novo_img caixa && montar && {
    echo upper > "${MNT}/Report.txt"
    echo lower > "${MNT}/report.txt"
    igual "report.txt and Report.txt are one file, listed with its stored case" "$(listar | tr '\n' '|')" "Report.txt|"
    igual "REPORT.TXT opens the same file" "$(cat "${MNT}/REPORT.TXT" 2>&1)" "lower"
    mkdir "${MNT}/Pasta"; echo dentro > "${MNT}/Pasta/f.txt"
    igual "pasta/F.TXT reaches Pasta/f.txt" "$(cat "${MNT}/pasta/F.TXT" 2>&1)" "dentro"
    echo h > "${MNT}/h1"; ln "${MNT}/h1" "${MNT}/h2"
    igual "hard link: two names, one file (link count)" "$(stat -f %l "${MNT}/h1")" "2"
    desmontar
    igual "on disk: one Report.txt" "$(nomes_no_disco | grep -ci '^report.txt$')" "1"
    contem "on disk: stored case kept" "$(nomes_no_disco)" "Report.txt"
    pulou "case-only rename (mv Report.txt report.txt): fuse-t's NFS client handles it without asking the driver (level 2)"
    pulou "rename of one hard link onto another: fuse-t's NFS client handles it without asking the driver (level 2)"
    pulou "pathconf(_PC_CASE_SENSITIVE) = 0: fuse-t's NFS layer answers EINVAL (level 2)"
}

# ---- 7. NFC/NFD (nfconv)
secao "7. Accented names are stored in NFC (nfconv)"
novo_img nfc && montar && {
    NFC="$(python3 -I -c 'import unicodedata; print(unicodedata.normalize("NFC", "ação-1.txt"), end="")')"
    NFD="$(python3 -I -c 'import unicodedata; print(unicodedata.normalize("NFD", "ação-2.txt"), end="")')"
    echo 1 > "${MNT}/${NFC}"; echo 2 > "${MNT}/${NFD}"
    igual "the NFC-created file opens by its NFD name" \
        "$(cat "${MNT}/$(python3 -I -c 'import unicodedata; print(unicodedata.normalize("NFD", "ação-1.txt"), end="")')" 2>&1)" "1"
    desmontar
    contagem="$(python3 -I - "${IMG}" <<'EOF'
import sys, unicodedata
dados = open(sys.argv[1], "rb").read()
r = []
for n in ("ação-1.txt", "ação-2.txt"):
    r.append("%d/%d" % (dados.count(unicodedata.normalize("NFC", n).encode("utf-16-le")),
                        dados.count(unicodedata.normalize("NFD", n).encode("utf-16-le"))))
print(" ".join(r))
EOF
)"
    case "${contagem}" in
        [1-9]*/0\ [1-9]*/0) ok "both names stored only in NFC (NFC/NFD occurrences in the image: ${contagem})" ;;
        *) falha "NFC/NFD occurrences in the image: ${contagem} (expected NFC >= 1, NFD = 0 for each)" ;;
    esac
}

# ---- 8. extended attributes (needs fuse-t's namedattr; by default macOS writes ._ files instead)
secao "8. Extended attributes round trip (fuse-t namedattr)"
novo_img xattr && montar "${BASE},namedattr" && {
    echo x > "${MNT}/f.txt"
    roda "xattr -w user.plain" xattr -w user.plain valor "${MNT}/f.txt"
    igual "user.plain reads back" "$(xattr -p user.plain "${MNT}/f.txt" 2>&1)" "valor"
    FI="0102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F20"
    roda "xattr -w com.apple.FinderInfo (32 bytes)" xattr -wx com.apple.FinderInfo "${FI}" "${MNT}/f.txt"
    igual "FinderInfo reads back" "$(xattr -px com.apple.FinderInfo "${MNT}/f.txt" 2>&1 | tr -d ' \n')" "${FI}"
    desmontar
    info="$("${P}/ntfsinfo" -F /f.txt "${IMG}" 2> /dev/null)"
    contem "user.plain stored as a named stream" "${info}" "user.plain"
    contem "FinderInfo stored as a named stream" "${info}" "com.apple.FinderInfo"
    pulou "stream names for Finder tags / AFP_AfpInfo (finding #2): open finding, behavior recorded in docs/testes/2026-12-10_driver-no-fuse-t.md"
}

# ---- 9. symbolic links
secao "9. Symbolic links"
novo_img link && montar && {
    ln -s alvo.txt "${MNT}/atalho"
    igual "readlink" "$(readlink "${MNT}/atalho")" "alvo.txt"
    desmontar
    igual "on disk: Interix symlink (IntxLNK\\1)" "$("${P}/ntfscat" "${IMG}" /atalho 2> /dev/null | head -c 8 | xxd -p)" "496e74784c4e4b01"
}

# ---- 10. creation date (patch 0007)
secao "10. Creation date (patch 0007)"
novo_img datas && montar && {
    echo x > "${MNT}/arq"
    roda "setattrlist(ATTR_CMN_CRTIME)" "${TMP}/xt" crtime "${MNT}/arq" 1000000000
    igual "creation date reads back" "$(stat -f %B "${MNT}/arq")" "1000000000"
    desmontar; montar && {
        igual "creation date survives a remount" "$(stat -f %B "${MNT}/arq")" "1000000000"
        desmontar
    }
    pulou "chflags hidden/uchg and renaming the volume: fuse-t never forwards them to the driver (level 2: testar-finder-sfm.sh)"
}

# ---- 11. reserved Windows names
secao "11. Reserved Windows names"
novo_img reservados && montar && {
    roda "CON is allowed by default (sfmconv, decision of 10/12/2026)" touch "${MNT}/CON"
    desmontar
    montar "${BASE/sfmconv/nosfmconv},windows_names" && {
        recusa "aux.h is refused with nosfmconv,windows_names" "Invalid argument" touch "${MNT}/aux.h"
        recusa "a:b is refused with nosfmconv,windows_names" "Invalid argument" touch "${MNT}/a:b"
        desmontar
    }
}

# ---- 12. random operations checked against a reference folder
secao "12. Stress: ${OPERACOES} random operations checked against a reference folder (scripts/estresse.py)"
for opcoes in "${BASE}" "${BASE/sfmconv/nosfmconv},windows_names"; do
    novo_img estresse 2g && montar "${opcoes}" && {
        rm -rf "${TMP}/ref"; mkdir -p "${TMP}/ref"
        if saida="$(limite 1200 python3 -I "${RAIZ}/scripts/estresse.py" "${TMP}/ref" "${MNT}" "${OPERACOES}" 2>&1)"; then
            case "${opcoes}" in *windows_names*) qual="nosfmconv,windows_names" ;; *) qual="product defaults" ;; esac
            ok "no divergence (${qual})"
        else
            falha "estresse.py with ${opcoes}: $(printf '%s' "${saida}" | tail -5)"
        fi
        desmontar
        if [ -x "${TMP}/verificar_disco" ]; then
            v="$("${TMP}/verificar_disco" "${IMG}" 2>&1)"
            contem "volume afterwards: journal clean, would mount read-write (verificar_disco)" "${v}" "mounts READ-WRITE"
        fi
    }
    rm -f "${IMG}"
done

# ---- 13. benchmark
secao "13. Benchmark program on the driver (short pass)"
novo_img bench 1g && montar && {
    tentativas=0; feito=0
    while [ "${tentativas}" -lt 3 ] && [ "${feito}" = 0 ]; do
        tentativas=$((tentativas + 1))
        if saida="$(bash "${RAIZ}/scripts/medir-disco.sh" "${MNT}" 128 0.5 1 2>&1)"; then feito=1
        else
            # fuse-t sometimes reports a wrong size for a moment (docs/modulos/desempenho.md): retry, but report it
            printf '%s' "${saida}" | grep "unexpected end of file" > /dev/null || break
            echo "        (try ${tentativas}: fuse-t reported a short file size for a moment; retrying)"
        fi
    done
    if [ "${feito}" = 1 ]; then ok "medir-disco.sh runs all 8 tests$([ "${tentativas}" -gt 1 ] && echo " (needed ${tentativas} tries: known fuse-t size glitch)")"
    else falha "medir-disco.sh: $(printf '%s' "${saida}" | tail -3)"
    fi
    desmontar
}
rm -f "${IMG}"

fim_dos_testes
