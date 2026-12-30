#!/bin/bash
# Level 0 checks: the sources are consistent. Any Mac with the Command Line Tools; no kext, no sudo, no disk, ~1 minute.
#   bash scripts/testar-fontes.sh
# 1. the submodules are checked out at the pinned commits
# 2. scripts/preparar-fontes.sh succeeds (name replacement + every kext and driver patch applies), in a temporary folder
# 3. every shell script parses (bash -n) and every Python script compiles
# 4. the mount helper (ntfsoficial.util) and the C diagnostic tools compile with -Wall -Wextra -Werror
# 5. the benchmark program runs a short pass on a temporary folder
# 6. relative links in the Markdown docs point at files that exist
# 7. no disk image or compiled binary is tracked by git
set -uo pipefail
source "$(dirname "$0")/config.sh"
source "${RAIZ}/scripts/comum-testes.sh"
cd "${RAIZ}"
existe_comando clang || pular_tudo "clang not found: install the Command Line Tools (xcode-select --install)"
pasta_temporaria; TMP="${CT_TMP}"; trap limpar_temporaria EXIT

secao "1. Submodules"
SUBMODULOS="$(git submodule status 2>&1)"
for s in terceiros/osxfuse terceiros/ntfs-3g; do
    linha="$(printf '%s\n' "${SUBMODULOS}" | grep " ${s}" || true)"
    case "${linha}" in
        "") falha "${s}: not a submodule of this repository" ;;
        -*) falha "${s}: not checked out (run: git submodule update --init)" ;;
        +*) falha "${s}: checked out at a different commit than the pinned one (${linha})" ;;
        *)  ok "${s} at the pinned commit" ;;
    esac
done
# osxfuse keeps its parts in nested submodules; the build uses kext, fuse and support
if [ -d terceiros/osxfuse/.git ] || [ -f terceiros/osxfuse/.git ]; then
    ANINHADOS="$(git -C terceiros/osxfuse submodule status 2>&1)"
    for s in kext fuse support; do
        linha="$(printf '%s\n' "${ANINHADOS}" | grep " ${s}\( \|$\)" || true)"
        case "${linha}" in
            -*|"") falha "terceiros/osxfuse/${s}: not checked out (run: git -C terceiros/osxfuse submodule update --init kext fuse support)" ;;
            +*)    falha "terceiros/osxfuse/${s}: at a different commit than the pinned one (${linha})" ;;
            *)     ok "terceiros/osxfuse/${s} at the pinned commit" ;;
        esac
    done
fi

secao "2. Sources and patches (scripts/preparar-fontes.sh in a temporary folder)"
if [ -f terceiros/osxfuse/kext/osxfuse/fuse_vnops.c ] && [ -f terceiros/ntfs-3g/src/lowntfs-3g.c ]; then
    if saida="$(NTFSOFICIAL_FONTES="${TMP}/src" bash scripts/preparar-fontes.sh 2>&1)"; then
        ok "name replacement and all $(ls kext/patches/*.patch | wc -l | tr -d ' ') kext + $(ls driver/patches/*.patch | wc -l | tr -d ' ') driver patches apply"
    else
        falha "preparar-fontes.sh: $(printf '%s' "${saida}" | tail -8)"
    fi
    # Each driver patch must also leave no reject file behind
    rejeitos="$(find "${TMP}/src" -name '*.rej' | head -5)"
    [ -z "${rejeitos}" ] && ok "no .rej files" || falha "reject files: ${rejeitos}"
else
    pulou "patches: submodules not checked out"
fi

secao "3. Scripts parse"
ruins=""
for f in $(git ls-files '*.sh' '*.command' 'pacote/instalador/*'); do
    head -1 "${f}" | grep -q bash || continue
    bash -n "${f}" 2> "${TMP}/bashn" || ruins="${ruins} ${f}: $(head -1 "${TMP}/bashn")"
done
[ -z "${ruins}" ] && ok "bash -n on every shell script" || falha "bash -n:${ruins}"
ruins=""
for f in $(git ls-files '*.py'); do
    # -X pycache_prefix, not PYTHONPYCACHEPREFIX: -I makes Python ignore PYTHON* variables, and the .pyc would land in
    # scripts/__pycache__, inside the repository. This folder goes away with the temporary folder.
    python3 -I -X pycache_prefix="${TMP}/pyc" -m py_compile "${f}" 2> "${TMP}/pyc.err" || ruins="${ruins} ${f}: $(tail -1 "${TMP}/pyc.err")"
done
[ -z "${ruins}" ] && ok "every Python script compiles" || falha "py_compile:${ruins}"

secao "4. C programs compile (-Wall -Wextra -Werror)"
roda "ntfsoficial.util (mount helper, ferramentas/ntfsoficial_util)" \
    clang -std=gnu17 -O2 -Wall -Wextra -Werror -mmacosx-version-min="${MACOS_MINIMO}" \
    -DNOME="\"${NOME}\"" -DIDENTIFICADOR="\"${IDENTIFICADOR}\"" \
    -DPACOTE_FS="\"${PACOTE_FS}\"" -DPREFERENCIAS="\"${PREFERENCIAS}\"" \
    ferramentas/ntfsoficial_util/*.c -framework CoreFoundation -o "${TMP}/util"
roda "scripts/diagnostico/abrir_so_eventos.c" \
    clang -std=gnu17 -O2 -Wall -Wextra -Werror scripts/diagnostico/abrir_so_eventos.c -o "${TMP}/abrir_so_eventos"
roda "scripts/diagnostico/medir_disco.c" \
    clang -std=gnu17 -O2 -Wall -Wextra -Werror -pthread scripts/diagnostico/medir_disco.c -o "${TMP}/medir_disco"
# load_ntfsoficial (osxfuse's load_osxfuse with kext patches 0003, 0004 and 0011), from the sources prepared in step 2.
# Xcode builds it in the product; clang alone checks the code. The two KextManager functions resolve at run time.
if [ -f "${TMP}/src/osxfuse/support/load_osxfuse/main.c" ]; then
    roda "load_${NOME} (support/load_osxfuse, patched)" \
        clang -std=gnu17 -O2 -Wall -Wextra -Werror -I "${TMP}/src/osxfuse/common" \
        "${TMP}/src/osxfuse/support/load_osxfuse/main.c" "${TMP}/src/osxfuse/support/load_osxfuse/fuse_kext.c" \
        -framework CoreFoundation -framework IOKit -o "${TMP}/load_helper"
else
    pulou "load_${NOME}: the sources were not prepared (step 2)"
fi
pulou "scripts/diagnostico/verificar_disco.c: needs the built NTFS-3G (level 1 compiles it)"

secao "5. Benchmark program, short pass on a temporary folder"
if [ -x "${TMP}/medir_disco" ]; then
    if saida="$("${TMP}/medir_disco" -s 16 -t 0.2 -n 1 "${TMP}/bench.bin" 2>&1)"; then
        contem "medir_disco runs all 8 tests" "${saida}" "RND4K Q1  write"
        [ ! -e "${TMP}/bench.bin" ] && ok "medir_disco deletes its test file" || falha "medir_disco left its test file"
    else
        falha "medir_disco: $(printf '%s' "${saida}" | tail -3)"
    fi
fi

secao "6. Links in the docs"
if saida="$(python3 -I - "${RAIZ}" <<'EOF'
import os, re, subprocess, sys
raiz = sys.argv[1]
arquivos = subprocess.run(["git", "-C", raiz, "ls-files", "*.md"], capture_output=True, text=True).stdout.split()
ruins = []
for a in arquivos:
    if a.startswith("terceiros/"):
        continue
    texto = open(os.path.join(raiz, a), encoding="utf-8").read()
    texto = re.sub(r"```.*?```", "", texto, flags=re.S)          # code blocks are not links
    for alvo in re.findall(r"\]\(([^)\s]+)\)", texto):
        if re.match(r"[a-z]+:", alvo) or alvo.startswith("#"):
            continue                                               # web link or anchor
        caminho = alvo.split("#")[0].split(":")[0]                 # drop #anchor and :line
        if caminho and not os.path.exists(os.path.normpath(os.path.join(raiz, os.path.dirname(a), caminho))):
            ruins.append(f"{a} -> {alvo}")
print("\n".join(ruins))
sys.exit(1 if ruins else 0)
EOF
)"; then ok "every relative link in the Markdown files resolves"
else falha "broken links:"$'\n'"${saida}"
fi

secao "7. Nothing generated is tracked"
gerados="$(git ls-files | grep -E '\.(img|dmg|iso|sparseimage|vhdx?|o|a|dylib|pkg|zip|pyc)$|\.kext/|^build/' | head -10)"
[ -z "${gerados}" ] && ok "no disk images or binaries in git" || falha "tracked generated files: ${gerados}"

fim_dos_testes
