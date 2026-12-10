#!/bin/bash
# Builds the part that runs outside the kernel, with the names from scripts/config.sh:
#   static libfuse 2 (osxfuse/fuse) -> lowntfs-3g driver and ntfsprogs (NTFS-3G) -> load_ and mount_ntfsoficial
# Universal (ARQUITETURAS_USUARIO in config.sh). Installs only inside build/ (nothing on the system). Needs: autoconf automake libtool pkg-config (Homebrew).
set -euo pipefail
source "$(dirname "$0")/config.sh"
[ "${PULAR_PREPARO:-0}" = 1 ] || bash "${RAIZ}/scripts/preparar-fontes.sh"

# gnu17: the 2018 code uses old-style casts (int(*)()), which become errors in C23 (the new clang default)
CFLAGS_COMUM="-std=gnu17 -mmacosx-version-min=${MACOS_MINIMO} -O2"

rodar() {  # rodar <log> <command...>: shows only the errors if it fails
    local log="$1"; shift
    if ! "$@" >> "${log}" 2>&1; then
        echo "ERROR in: $*  (log: ${log})"
        grep -E '(error|ERROR)[: ]' "${log}" | grep -v -E '^\s*(/\S+/clang|builtin-|cd )' | cut -c1-300 | sort -u | tail -20
        exit 1
    fi
}

# Autotools does not accept several -arch in configure, so libfuse + NTFS-3G are built once per
# architecture, in separate copies of the sources (build/src-<arch>) and with their own prefix (build/prefix-<arch>).
# --host tells configure this is a cross build: it does not try to run the test programs (which, for
# x86_64, would only run through Rosetta).
LOG_FUSE="${BUILD}/libfuse.log"; : > "${LOG_FUSE}"
LOG_NTFS="${BUILD}/ntfs-3g.log"; : > "${LOG_NTFS}"
BUILD_TRIPLA="$(uname -m | sed 's/arm64/aarch64/')-apple-darwin"
for ARQ in ${ARQUITETURAS_USUARIO}; do
    HOST="$(echo "${ARQ}" | sed 's/arm64/aarch64/')-apple-darwin"
    SRC="${BUILD}/src-${ARQ}"
    PREFIXO="${BUILD}/prefix-${ARQ}"
    CFLAGS_BASE="${CFLAGS_COMUM} -arch ${ARQ}"
    echo "==> [${ARQ}] copying sources to ${SRC}"
    mkdir -p "${SRC}"
    rsync -a --delete "${FONTES}/osxfuse/" "${SRC}/osxfuse/"
    rsync -a --delete "${FONTES}/ntfs-3g/" "${SRC}/ntfs-3g/"
    rm -rf "${PREFIXO}"

    echo "==> [${ARQ}] libfuse (static)"
    cd "${SRC}/osxfuse/fuse"
    # osxfuse's makeconf.sh creates an empty config.rpath that the new gettext refuses; its steps, with -fi:
    rodar "${LOG_FUSE}" glibtoolize -c
    rodar "${LOG_FUSE}" autoreconf -fi
    # LT_MULTI_MODULE: libtool's documented switch to skip its -single_module probe, which only prints ld's "-single_module is
    # obsolete" and concludes "no"; the flag is for shared libraries, and these are static (libtool.m4, lt_cv_apple_cc_single_mod).
    rodar "${LOG_FUSE}" env LT_MULTI_MODULE=1 CFLAGS="${CFLAGS_BASE} -D_DARWIN_USE_64_BIT_INODE -I${SRC}/osxfuse/common" LDFLAGS="-arch ${ARQ}" \
        ./configure --build="${BUILD_TRIPLA}" --host="${HOST}" --prefix="${PREFIXO}" \
        --disable-dependency-tracking --enable-static --disable-shared --disable-example
    rodar "${LOG_FUSE}" make -j8
    rodar "${LOG_FUSE}" make install

    echo "==> [${ARQ}] NTFS-3G (driver lowntfs-3g + ntfsprogs)"
    cd "${SRC}/ntfs-3g"
    rodar "${LOG_NTFS}" ./autogen.sh
    # libfuse is linked statically (like Tuxera does with libtuxera_ntfs); that is why the variables
    # FUSE_MODULE_* instead of pkg-config. No cryptography and no plugins.
    # ac_cv_header_libintl_h=no: on an Intel Mac Homebrew lives in /usr/local, and configure found gettext's libintl.h
    # (/usr/local/include), which swaps setlocale for libintl_setlocale without linking libintl (and it only
    # exists for x86_64): arm64 did not link (19/10/2026, Hackintosh). On Apple silicon (/opt/homebrew) the header
    # is not found: this way both Macs produce the same binary (0.2.0 uses the system's setlocale).
    rodar "${LOG_NTFS}" env ac_cv_header_libintl_h=no LT_MULTI_MODULE=1 \
        FUSE_MODULE_CFLAGS="-I${PREFIXO}/include/osxfuse/fuse -D_FILE_OFFSET_BITS=64 -D_DARWIN_USE_64_BIT_INODE" \
        FUSE_MODULE_LIBS="${PREFIXO}/lib/libosxfuse.a -liconv" \
        CFLAGS="${CFLAGS_BASE}" LDFLAGS="-arch ${ARQ}" \
        ./configure --build="${BUILD_TRIPLA}" --host="${HOST}" --prefix="${PREFIXO}" \
        --disable-shared --enable-static --disable-ldconfig --disable-mtab \
        --disable-plugins --enable-extras --with-fuse=external
    rodar "${LOG_NTFS}" make -j8
done
cd "${RAIZ}"

echo "==> load_${NOME} and mount_${NOME}"
for p in load_osxfuse mount_osxfuse; do
    LOG="${BUILD}/${p}.log"; : > "${LOG}"
    rodar "${LOG}" xcodebuild -project "${FONTES}/osxfuse/support/${p}.xcodeproj" -target "${p}" -configuration Release \
        ARCHS="${ARQUITETURAS_USUARIO}" VALID_ARCHS="${ARQUITETURAS_USUARIO}" ONLY_ACTIVE_ARCH=NO MACOSX_DEPLOYMENT_TARGET="${MACOS_MINIMO}" \
        CODE_SIGN_IDENTITY="${ASSINATURA}" PRODUCT_NAME="${p/osxfuse/${NOME}}" OTHER_CFLAGS='$(inherited) -std=gnu17' \
        SYMROOT="${SAIDA}/support" OBJROOT="${BUILD}/obj/support" build
done

echo "==> ${NOME}.util (detection and mounting by macOS)"
mkdir -p "${SAIDA}/bin"
ARCHS_CLANG=(); for ARQ in ${ARQUITETURAS_USUARIO}; do ARCHS_CLANG+=(-arch "${ARQ}"); done
clang -std=gnu17 -O2 -Wall -Wextra -Werror "${ARCHS_CLANG[@]}" -mmacosx-version-min="${MACOS_MINIMO}" \
    -DNOME="\"${NOME}\"" -DIDENTIFICADOR="\"${IDENTIFICADOR}\"" \
    -DPACOTE_FS="\"${PACOTE_FS}\"" -DPREFERENCIAS="\"${PREFERENCIAS}\"" \
    "${RAIZ}"/ferramentas/ntfsoficial_util/*.c -framework CoreFoundation -o "${SAIDA}/bin/${NOME}.util"

echo "==> Merging into ${SAIDA}/bin (lipo -create of the architectures: ${ARQUITETURAS_USUARIO})"
mkdir -p "${SAIDA}/bin"
universal() {  # universal <path relative to src-<arch>> <output name>
    local entradas=()
    for ARQ in ${ARQUITETURAS_USUARIO}; do entradas+=("${BUILD}/src-${ARQ}/$1"); done
    lipo -create "${entradas[@]}" -output "${SAIDA}/bin/$2"
}
universal ntfs-3g/src/lowntfs-3g "${NOME}"
for f in mkntfs ntfsfix ntfslabel ntfsls ntfsinfo ntfsrecover; do universal "ntfs-3g/ntfsprogs/${f}" "${f}"; done
universal ntfs-3g/src/ntfs-3g.probe ntfs-3g.probe
cp "${SAIDA}/support/Release/load_${NOME}" "${SAIDA}/support/Release/mount_${NOME}" "${SAIDA}/bin/"
# lipo invalidates the signature: sign again, always after merging
for f in "${SAIDA}"/bin/*; do codesign -f -s "${ASSINATURA}" "$f" 2>/dev/null; done
ls -1 "${SAIDA}/bin"
