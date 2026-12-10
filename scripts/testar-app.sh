#!/bin/bash
# Level 0: the menu app builds and its unit tests pass (app/Tests, Swift Testing). No kext, no sudo, ~1 minute.
#   bash scripts/testar-app.sh
# With Xcode, `swift test` finds Swift Testing by itself. With only the Command Line Tools, Swift Testing ships in
# /Library/Developer/CommandLineTools/Library/Developer but SwiftPM does not add it to the search paths, so this script
# passes them (Frameworks for Testing.framework, usr/lib for lib_TestingInterop.dylib).
# The test that attaches a disk image only runs with NTFS_OFICIAL_TESTE_IMAGEM=<image> (level 2).
set -uo pipefail
source "$(dirname "$0")/config.sh"
source "${RAIZ}/scripts/comum-testes.sh"
existe_comando swift || pular_tudo "swift not found: install the Command Line Tools (xcode-select --install)"

EXTRA=()
DEV="$(xcode-select -p 2>/dev/null || true)"
CLT="${DEV}/Library/Developer"
if [ -d "${CLT}/Frameworks/Testing.framework" ]; then
    EXTRA=(-Xswiftc -F -Xswiftc "${CLT}/Frameworks" -Xlinker -F -Xlinker "${CLT}/Frameworks"
           -Xlinker -rpath -Xlinker "${CLT}/Frameworks" -Xlinker -rpath -Xlinker "${CLT}/usr/lib")
fi

cd "${RAIZ}/app"
secao "App build (swift build)"
roda "the app and the Motor build" swift build
secao "App unit tests (swift test)"
if saida="$(swift test ${EXTRA[@]+"${EXTRA[@]}"} 2>&1)"; then
    resumo="$(printf '%s\n' "${saida}" | grep -E 'Test run with [0-9]+ tests' | tail -1)"
    ok "${resumo:-swift test passed}"
    printf '%s\n' "${saida}" | grep -E 'skipped' | sed 's/^/        /'
else
    falha "swift test: $(printf '%s\n' "${saida}" | grep -E 'error|✘|failed' | head -15)"
fi
fim_dos_testes
