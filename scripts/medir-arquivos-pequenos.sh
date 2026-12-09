#!/bin/bash
# Measures many small files on a mounted NTFS volume (no sudo): copy a tree, list, search, read and
# delete. Complements medir-velocidade.sh (large file): Tuxera has its own block cache (cbcio) and our
# raw mode has no cache at all, so full folders may be the weak point (check of 18/10/2026).
#   bash scripts/medir-arquivos-pequenos.sh /Volumes/Filmes [quantidade_de_arquivos]
# Each read step starts with the volume unmounted and mounted again (no memory cache).
set -euo pipefail
source "$(dirname "$0")/config.sh"

PONTO="${1:?give the mount point, e.g.: /Volumes/Movies}"
N="${2:-3000}"
T="${BUILD}/teste"; ORIGEM="${T}/peq-${N}"; DESTINO="${PONTO}/_teste_pequenos_${NOME}"
mkdir -p "${T}"
agora() { python3 -I -c 'import time; print(time.time())'; }
tempo() { python3 -I -c "import sys; print(f'{float(sys.argv[2])-float(sys.argv[1]):6.1f} s')" "$1" "$2"; }

DISCO="$(mount | awk -v p="${PONTO}" '$3==p {print $1}')"
[ -n "${DISCO}" ] || { echo "ERROR: nothing mounted at ${PONTO}"; exit 1; }
remontar() { diskutil unmount "${DISCO}" >/dev/null && diskutil mount "${DISCO}" >/dev/null; }
echo "Volume: ${PONTO} (${DISCO}) — $(mount | grep " on ${PONTO} " | sed 's/.*(//;s/)//')"

# Fixed source tree (same seed): N files of 1 to 64 KB in folders of 100
[ -d "${ORIGEM}" ] || python3 -I - "${ORIGEM}" "${N}" <<'EOF'
import os, random, sys
raiz, n = sys.argv[1], int(sys.argv[2]); random.seed(18102026)
for i in range(n):
    pasta = os.path.join(raiz, f"pasta {i // 100:03d}"); os.makedirs(pasta, exist_ok=True)
    open(os.path.join(pasta, f"arquivo {i:05d} ação.txt"), "wb").write(os.urandom(random.randint(1024, 65536)))
EOF
echo "Origem: ${N} arquivos, $(du -sm "${ORIGEM}" | cut -f1) MB"
rm -rf "${DESTINO}"

t0="$(agora)"; cp -R "${ORIGEM}" "${DESTINO}"; sync; t1="$(agora)"
echo "Copiar:   $(tempo "$t0" "$t1")"
remontar
t0="$(agora)"; CONTA="$(find "${DESTINO}" -type f | wc -l | tr -d ' ')"; t1="$(agora)"
echo "Procurar: $(tempo "$t0" "$t1")  (${CONTA} arquivos)"
remontar
t0="$(agora)"; ls -lR "${DESTINO}" > /dev/null; t1="$(agora)"
echo "Listar:   $(tempo "$t0" "$t1")"
remontar
t0="$(agora)"; tar cf - -C "${DESTINO}" . > /dev/null; t1="$(agora)"
echo "Ler tudo: $(tempo "$t0" "$t1")"
# Compares by normalized name (NFC): the volume returns accented names in NFD, as macOS expects, and
# diff -r compares names byte by byte (it said "different" with identical content, 18/10/2026)
python3 -I - "${ORIGEM}" "${DESTINO}" <<'EOF' && echo "Content: same as the source" || echo "ERROR: content differs from the source"
import os, sys, unicodedata
def arvore(raiz):
    r = {}
    for d, _, fs in os.walk(raiz):
        for f in fs:
            p = os.path.join(d, f)
            r[unicodedata.normalize("NFC", os.path.relpath(p, raiz))] = p
    return r
a, b = arvore(sys.argv[1]), arvore(sys.argv[2])
sys.exit(0 if a.keys() == b.keys() and all(open(a[k], "rb").read() == open(b[k], "rb").read() for k in a) else 1)
EOF
t0="$(agora)"; rm -rf "${DESTINO}"; sync; t1="$(agora)"
echo "Apagar:   $(tempo "$t0" "$t1")"
