#!/bin/bash
# Compila o kext ntfsoficial (osxfuse 3 renomeado) universal (arm64e + x86_64) e assina ad-hoc.
# Does not load anything into the kernel. The sources come from scripts/preparar-fontes.sh.
set -euo pipefail
source "$(dirname "$0")/config.sh"
[ "${PULAR_PREPARO:-0}" = 1 ] || bash "${RAIZ}/scripts/preparar-fontes.sh"

ORIGEM="${FONTES}/osxfuse"

# New warnings from Xcode 27's clang that the 2018 code triggers without being real errors.
# The project treats warnings as errors (-Werror), so each one is turned off here with the reason:
#   uninitialized-const-pointer: fuse_device.c passes &ohead to uiomove(), which is what fills it in
AVISOS_DESLIGADOS="-Wno-uninitialized-const-pointer"

# One xcodebuild per architecture: with several at once Xcode rejects the kext's Info.plist, because the
# preprocessor (which pulls in the kernel headers) generates different text on arm64e and x86_64.
# The final kext is the one for the first architecture in the list, with the executable replaced by a "lipo -create"
# of the executables of all of them, and signed again.
mkdir -p "${SAIDA}/kext"
LOG="${BUILD}/kext-build.log"; : > "${LOG}"
PRIMEIRA=""; EXECUTAVEIS=()
for ARQ in ${ARQUITETURAS_KEXT}; do
    echo "==> Compilando kext (${ARQ}, macOS ${MACOS_MINIMO}+)"
    if [ -z "${PRIMEIRA}" ]; then PRIMEIRA="${ARQ}"; DESTINO="${SAIDA}/kext"; else DESTINO="${BUILD}/obj/kext-saida-${ARQ}"; fi
    # Always from scratch: the kext's Info.plist takes the version from a header (#include <fuse_version.h>) and Xcode does not
    # redo Preprocessed-Info.plist when only the header changes (18/10/2026: kext 0.1.1 came out with CFBundleVersion 0.1.0)
    rm -rf "${BUILD}/obj/kext-${ARQ}"
    mkdir -p "${BUILD}/obj/kext-${ARQ}"
    if ! xcodebuild -project "${ORIGEM}/kext/osxfuse.xcodeproj" -target osxfuse -configuration Release \
            ARCHS="${ARQ}" VALID_ARCHS="${ARQ}" ONLY_ACTIVE_ARCH=NO \
            MACOSX_DEPLOYMENT_TARGET="${MACOS_MINIMO}" OSXFUSE_VERSION="${VERSAO_KEXT}" \
            PRODUCT_NAME="${NOME}" CODE_SIGN_IDENTITY="${ASSINATURA}" \
            WARNING_CFLAGS="\$(inherited) ${AVISOS_DESLIGADOS}" \
            INFOPLIST_PREPROCESSOR_DEFINITIONS="KERNEL NTFSOFICIAL_KPI_MINIMO=${KPI_MINIMO}" \
            SYMROOT="${DESTINO}" OBJROOT="${BUILD}/obj/kext-${ARQ}" build >> "${LOG}" 2>&1; then
        echo "ERROR while building. Errors (full log in ${LOG}):"
        grep -E 'error:' "${LOG}" | sed -E "s#${ORIGEM}/##" | sort -u | head -40
        exit 1
    fi
    EXECUTAVEIS+=("${DESTINO}/Release/${NOME}.kext/Contents/MacOS/${NOME}")
done
KEXT="${SAIDA}/kext/Release/${NOME}.kext"
if [ "${#EXECUTAVEIS[@]}" -gt 1 ]; then
    echo "==> Merging the architectures (lipo) and signing"
    lipo -create "${EXECUTAVEIS[@]}" -output "${BUILD}/obj/${NOME}-universal"
    cp "${BUILD}/obj/${NOME}-universal" "${KEXT}/Contents/MacOS/${NOME}"
    codesign -f -s "${ASSINATURA}" "${KEXT}"
fi
# The declared KPI decides which macOS the kext loads on (patch 0006). PlistBuddy, not plutil -extract: the keys contain dots.
echo "==> Checking the OSBundleLibraries (all = ${KPI_MINIMO})"
BIBLIOTECAS="$(/usr/libexec/PlistBuddy -c 'Print :OSBundleLibraries' "${KEXT}/Contents/Info.plist")"
ERRADAS="$(echo "${BIBLIOTECAS}" | grep ' = ' | grep -v " = ${KPI_MINIMO}$" || true)"
if [ -n "${ERRADAS}" ] || ! echo "${BIBLIOTECAS}" | grep -q ' = '; then
    echo "ERROR: the kext did not come out with KPI ${KPI_MINIMO} (KPI_MINIMO in scripts/config.sh) in all the OSBundleLibraries:"
    echo "${BIBLIOTECAS}"
    exit 1
fi
echo "==> Pronto: ${KEXT} ($(lipo -archs "${KEXT}/Contents/MacOS/${NOME}"))"
