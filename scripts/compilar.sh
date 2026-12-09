#!/bin/bash
# Builds everything (kext + the part outside the kernel). Does not install or load anything.
set -euo pipefail
source "$(dirname "$0")/config.sh"
bash "${RAIZ}/scripts/preparar-fontes.sh"
PULAR_PREPARO=1 bash "${RAIZ}/scripts/compilar-kext.sh"
PULAR_PREPARO=1 bash "${RAIZ}/scripts/compilar-usuario.sh"
echo "==> Everything built in ${SAIDA}"
