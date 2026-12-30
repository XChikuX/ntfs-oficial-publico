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
#   - a handle to a deleted folder never reaches the folder that took over its MFT record; it gets "no such file"
#     (patch 0012; before it, the driver's inode cache served the new folder for the old number)
#   - a file unlinked while open keeps its data and gets a ghost name until it is closed (patch 0014; before it no
#     ghost name was created and the MFT record was freed under the open handles)
#   - the system files ($UpCase, $Bitmap, $Boot, $Extend) refuse writing, truncating and new entries (patch 0014;
#     before it those checks compared the kernel number, which carries the sequence number, with the record number)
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

secao "3. A handle to a deleted folder (patch 0012)"
montar && {
    if saida="$(python3 -I - "${M}" <<'EOF'
import os, sys, errno
m = sys.argv[1]; maus = []; reusos = 0
for t in range(1, 6):
    a = f"{m}/A{t}"; os.mkdir(a); open(a + "/x", "w").write("from A")
    rec = os.stat(a).st_ino                       # st_ino is the MFT record number
    fd = os.open(a, os.O_RDONLY); os.unlink(a + "/x"); os.rmdir(a)
    reusado = False
    for i in range(20):                           # new folders until one takes over the record of A
        b = f"{m}/B{t}_{i}"; os.mkdir(b); open(b + "/x", "w").write("from B")
        reusado |= os.stat(b).st_ino == rec
    reusos += reusado
    try:
        os.stat("x", dir_fd=fd); r = "found x (reached another folder)"
    except OSError as e:
        r = errno.errorcode.get(e.errno, str(e.errno))
    os.close(fd)
    if r != "ENOENT":
        maus.append(f"trial {t} (record reused: {reusado}): {r}")
print("; ".join(maus) if maus else f"5 trials, record reused in {reusos}")
sys.exit(1 if maus else 0)
EOF
)"; then ok "a lookup through the stale handle answers 'no such file' (${saida})"
    else falha "lookup through a handle to a deleted folder: ${saida}; expected ENOENT"
    fi
    desmontar
}

secao "4. Stress: ${OPERACOES} random operations checked against a reference folder"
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

secao "5. A file unlinked while open (patch 0014)"
soltar_imagem
imagem_anexada "${TMP}/s.dmg" 300m SISTEMA && montar && {
    if saida="$(python3 -I - "${M}" <<'EOF'
import os, sys, time
m = sys.argv[1]
p = os.path.join(m, "aberto.txt")
fd = os.open(p, os.O_RDWR | os.O_CREAT, 0o644)
os.write(fd, b"AAAA" * 1024)
os.unlink(p)
fantasma = [n for n in os.listdir(m) if n.startswith(".ghost")]
if not fantasma:
    print("no ghost name in the folder after unlinking an open file"); sys.exit(1)
try:
    os.lseek(fd, 4096, os.SEEK_SET)
    os.write(fd, b"BBBB" * 1024)
except OSError as e:
    print("write through the open handle failed: %s (errno %d)" % (e.strerror, e.errno)); sys.exit(1)
os.lseek(fd, 0, os.SEEK_SET)
dados = os.read(fd, 8192)
if dados[:4] != b"AAAA" or dados[4096:4100] != b"BBBB":
    print("the open file lost its data: starts with %r, at 4096 has %r" % (dados[:4], dados[4096:4100])); sys.exit(1)
maus = []
for i in range(40):                             # new files while the handle is still open
    q = os.path.join(m, "novo%02d.txt" % i)
    with open(q, "wb") as g:
        g.write(b"novo-%02d" % i)
    with open(q, "rb") as g:
        if g.read() != b"novo-%02d" % i:
            maus.append(i)
os.close(fd)
if maus:
    print("new files damaged: %s" % maus); sys.exit(1)
for _ in range(30):                             # the ghost goes away when the last handle is closed
    if not [n for n in os.listdir(m) if n in fantasma]:
        break
    time.sleep(0.1)
else:
    print("the ghost name %s is still there after closing the file" % fantasma); sys.exit(1)
print("ghost name while open, 8192 bytes kept, 40 new files intact, ghost gone on close")
EOF
)"; then ok "a file unlinked while open keeps its data (${saida})"
    else falha "unlinking an open file: ${saida}"
    fi
    desmontar
}

secao "6. The system files refuse writing (patch 0014)"
montar && {
    if saida="$(python3 -I - "${M}" <<'EOF'
import os, sys, errno
m = sys.argv[1]; maus = []
def esperado(e, o_que):
    if e.errno != errno.EPERM:
        maus.append("%s: %s (errno %d), expected EPERM" % (o_que, e.strerror, e.errno))
for nome in ("$UpCase", "$Bitmap", "$Boot"):
    p = os.path.join(m, nome)
    try:
        with open(p, "rb") as g:
            g.read(16)
    except OSError as e:
        maus.append("reading %s: %s (errno %d)" % (nome, e.strerror, e.errno)); continue
    try:
        fd = os.open(p, os.O_WRONLY)
    except OSError as e:
        esperado(e, "opening %s for writing" % nome); continue
    os.close(fd)
    maus.append("%s was opened for writing" % nome)
try:
    os.truncate(os.path.join(m, "$UpCase"), 0)
    maus.append("$UpCase was truncated")
except OSError as e:
    esperado(e, "truncating $UpCase")
try:
    os.mkdir(os.path.join(m, "$Extend", "prova"))
    os.rmdir(os.path.join(m, "$Extend", "prova"))
    maus.append("a folder was created inside $Extend")
except OSError as e:
    esperado(e, "creating a folder inside $Extend")
try:
    os.unlink(os.path.join(m, "$UpCase"))
    maus.append("$UpCase was unlinked")
except OSError as e:
    esperado(e, "unlinking $UpCase")
print("; ".join(maus) if maus else "read yes; writing, truncating, creating inside $Extend and unlinking refused with EPERM")
sys.exit(1 if maus else 0)
EOF
)"; then ok "the system files refuse writing (${saida})"
    else falha "system files: ${saida}"
    fi
    desmontar
}

fim_dos_testes
