#!/bin/bash
# Updates the public repository (dmanske/ntfs-oficial-publico) from this one, the private one.
#   bash scripts/publicar.sh            copies, commits and pushes to the public one
#   bash scripts/publicar.sh --release  also creates the v${VERSAO} Release with the .pkg from build/out/
#
# The public one only gets what is in git here (current commit), minus what is only ours (FORA_DO_PUBLICO): the Tuxera
# analysis done with REA, the designs based on it, internal plans and the REA scripts. The public README and license
# stay in publico/. The third-party code (NTFS-3G, osxfuse) stays as submodules pointing at the originals.
set -euo pipefail
source "$(dirname "$0")/config.sh"

REPO_PUBLICO="dmanske/ntfs-oficial-publico"
PASTA_PUBLICO="${RAIZ}/../ntfs-oficial-publico"
FORA_DO_PUBLICO=(
    docs/design            # Tuxera analysis (REA) and designs based on it
    docs/planos            # internal to-dos
    docs/produto           # PRD (internal decisions)
    .kiro
    publico                # becomes the public root (README, LICENSE)
    scripts/rea-trabalhador.command
    scripts/engenharia-reversa            # Tuxera export with Ghidra
    docs/operacao/ENGENHARIA_REVERSA.md   # how to analyze Tuxera
    scripts/prova-fase0.sh # touches this Mac's Tuxera preferences
)
CRIAR_RELEASE=0
[ "${1:-}" = "--release" ] && CRIAR_RELEASE=1

[ -z "$(git -C "${RAIZ}" status --porcelain)" ] || { echo "ERROR: there are uncommitted changes here; commit first."; exit 1; }
COMMIT="$(git -C "${RAIZ}" rev-parse --short HEAD)"

if [ ! -d "${PASTA_PUBLICO}/.git" ]; then
    echo "==> Cloning ${REPO_PUBLICO} into ${PASTA_PUBLICO}"
    gh repo clone "${REPO_PUBLICO}" "${PASTA_PUBLICO}"
fi

echo "==> Copying the files from commit ${COMMIT}"
TEMP="$(mktemp -d)"
git -C "${RAIZ}" archive HEAD | tar -x -C "${TEMP}"
for f in "${FORA_DO_PUBLICO[@]}"; do rm -rf "${TEMP:?}/${f}"; done
cp "${RAIZ}/publico/README.md" "${TEMP}/README.md"
cp "${RAIZ}/publico/LICENSE" "${TEMP}/LICENSE"
cp "${RAIZ}/publico/DOCS_README.md" "${TEMP}/docs/README.md"   # the index here points to folders that do not go
# --delete removes from the public one what left here; .git and the submodules (which git archive does not bring) stay
rsync -a --delete --exclude .git --exclude terceiros/ "${TEMP}/" "${PASTA_PUBLICO}/"
rm -rf "${TEMP:?}"

cd "${PASTA_PUBLICO}"
git add -A
echo "==> Submodules (same commits as the private one)"
# After add -A: the folders do not exist here, and add -A would delete the submodules from the index
git -C "${RAIZ}" ls-tree HEAD terceiros/ | while read -r modo tipo sha caminho; do
    if [ "${tipo}" = "commit" ]; then git update-index --add --cacheinfo "160000,${sha},${caminho}"; fi
done

if git diff --cached --quiet; then
    echo "(nothing changed in the public one)"
else
    git commit -q -m "NTFS Oficial ${VERSAO} (privado ${COMMIT})"
    git push -q -u origin HEAD:main
    echo "==> Published: https://github.com/${REPO_PUBLICO}"
fi

if [ "${CRIAR_RELEASE}" = 1 ]; then
    PKG="${SAIDA}/NTFS-Oficial-${VERSAO}.pkg"
    [ -f "${PKG}" ] || { echo "ERROR: ${PKG} does not exist (bash scripts/montar-instalador.sh)"; exit 1; }
    gh release create "v${VERSAO}" "${PKG}" --repo "${REPO_PUBLICO}" --title "NTFS Oficial ${VERSAO}" \
        --notes-file "${RAIZ}/publico/NOTAS_DA_VERSAO.md"
fi
