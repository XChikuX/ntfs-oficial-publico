#!/bin/bash
# Runs every test this Mac can run and prints one table: PASSED / FAILED / SKIPPED (with the reason).
# Exit status 0 only if nothing FAILED. Guide: docs/testes/COMO-TESTAR.md.
#   bash scripts/testar-tudo.sh              all levels whose requirements are met
#   bash scripts/testar-tudo.sh --nivel 0    only level 0 (~2 min, Command Line Tools only; all a CI runner can run)
#   bash scripts/testar-tudo.sh --nivel 1    levels 0 and 1 (adds the driver on fuse-t, ~10 min)
#   bash scripts/testar-tudo.sh --rapido     shorter stress runs in levels 1 and 2
# Level 0: sources, patches, scripts, C programs, docs links, app build and unit tests
# Level 1: the patched driver built against fuse-t, checked on image files (no kext)
# Level 2: the product: full build (Xcode), then the kext tests (the installed package with kext VERSAO_KEXT)
# Nothing here uses sudo, loads or unloads a kext, or touches a real disk. Logs: build/testes/<date>/.
set -uo pipefail
source "$(dirname "$0")/config.sh"

NIVEL=2; RAPIDO=""
while [ $# -gt 0 ]; do
    case "$1" in
        --nivel) case "${2:?--nivel 0, 1 or 2}" in
                      0|1|2) ;;
                      *) echo "--nivel: expected 0, 1 or 2, got '$2'"; exit 2 ;;
                  esac
                  NIVEL="$2"; shift 2 ;;
        --rapido) RAPIDO="--rapido"; shift ;;
        -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
        *) echo "unknown option: $1 (see --help)"; exit 2 ;;
    esac
done

LOGS="${BUILD}/testes/$(date '+%Y-%m-%d_%H%M%S')"; mkdir -p "${LOGS}"
RESULTADOS=(); FALHOU=0
registrar() { RESULTADOS+=("$1|$2|$3|$4|$5"); }   # level|name|result|time|detail

# rodar <level> <name> <command...>: runs a test script, logs it, records PASSED (0), SKIPPED (77) or FAILED
rodar() {
    local nivel="$1" nome="$2" log="${LOGS}/$2.log" t0 rc dur detalhe; shift 2
    printf '%-6s %-28s ' "[${nivel}]" "${nome}"
    t0=$(date +%s)
    "$@" > "${log}" 2>&1; rc=$?
    dur="$(( $(date +%s) - t0 ))s"
    case "${rc}" in
        0)  detalhe="$(grep -E '^Result:' "${log}" | tail -1 | sed 's/^Result: //')"
            registrar "${nivel}" "${nome}" PASSED "${dur}" "${detalhe}"; echo "PASSED  (${dur}) ${detalhe}" ;;
        77) detalhe="$(grep -E '^SKIP:' "${log}" | tail -1 | sed 's/^SKIP: //')"
            registrar "${nivel}" "${nome}" SKIPPED "${dur}" "${detalhe}"; echo "SKIPPED ${detalhe}" ;;
        *)  detalhe="$(grep -E '^  FAIL' "${log}" | head -3 | sed 's/^  FAIL  //' | tr '\n' ';' | cut -c1-300)"
            [ -n "${detalhe}" ] || detalhe="exit ${rc}: $(tail -2 "${log}" | tr '\n' ' ' | cut -c1-200)"
            registrar "${nivel}" "${nome}" FAILED "${dur}" "${detalhe}"; echo "FAILED  (${dur}) see ${log}"; FALHOU=1 ;;
    esac
}
pular() { printf '%-6s %-28s SKIPPED %s\n' "[$1]" "$2" "$3"; registrar "$1" "$2" SKIPPED "-" "$3"; }

echo "NTFS Oficial tests, $(git -C "${RAIZ}" rev-parse --short HEAD 2> /dev/null) on macOS $(sw_vers -productVersion) $(uname -m); logs in ${LOGS}"
echo

# ---- level 0
rodar 0 fontes bash "${RAIZ}/scripts/testar-fontes.sh"
rodar 0 app bash "${RAIZ}/scripts/testar-app.sh"

# ---- level 1
if [ "${NIVEL}" -ge 1 ]; then
    rodar 1 driver-fuse-t bash "${RAIZ}/scripts/testar-driver-fuse-t.sh" ${RAPIDO}
else
    pular 1 driver-fuse-t "not requested (--nivel ${NIVEL})"
fi

# ---- level 2
if [ "${NIVEL}" -ge 2 ]; then
    if xcodebuild -version > /dev/null 2>&1; then
        rodar 2 compilar bash "${RAIZ}/scripts/compilar.sh"
    else
        pular 2 compilar "needs Xcode (xcodebuild); the Command Line Tools alone cannot build the kext"
    fi
    # The kext tests need the build above and the installed package with the kext this source expects
    MOTIVO=""
    if [ ! -x "${SAIDA}/bin/${NOME}" ]; then MOTIVO="driver not built (bash scripts/compilar.sh, needs Xcode)"
    elif [ ! -d "${PACOTE_FS}" ]; then MOTIVO="NTFS Oficial is not installed (bash scripts/instalar.sh, approve the kext, restart)"
    else
        V="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "${PACOTE_FS}/Contents/Extensions/${NOME}.kext/Contents/Info.plist" 2> /dev/null)"
        [ "${V}" = "${VERSAO_KEXT}" ] || MOTIVO="installed kext is '${V:-none}', this source expects ${VERSAO_KEXT} (bash scripts/instalar.sh --kext-novo)"
    fi
    if [ -n "${MOTIVO}" ]; then
        for t in automatico casos-especiais finder-sfm driver-kext abrir-so-eventos interrupcao; do pular 2 "${t}" "${MOTIVO}"; done
    else
        INSTALADO="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${PACOTE_FS}/Contents/Info.plist" 2> /dev/null)"
        [ "${INSTALADO}" = "${VERSAO}" ] || echo "       note: the installed package is ${INSTALADO:-?}, this source is ${VERSAO}; automatic-mount tests use the installed one"
        rodar 2 automatico bash "${RAIZ}/scripts/testar-automatico.sh"          # first: its mount loads the kext
        rodar 2 casos-especiais bash "${RAIZ}/scripts/testar-casos-especiais.sh"
        rodar 2 finder-sfm bash "${RAIZ}/scripts/testar-finder-sfm.sh"
        rodar 2 driver-kext bash "${RAIZ}/scripts/testar-driver-kext.sh" ${RAPIDO}
        CARREGADA="$(sysctl -n "vfs.generic.${NOME}.version.number" 2> /dev/null || true)"
        if [ "${CARREGADA}" = "${VERSAO_KEXT}" ]; then
            rodar 2 abrir-so-eventos bash "${RAIZ}/scripts/testar-abrir-so-eventos.sh"
            rodar 2 interrupcao bash "${RAIZ}/scripts/testar-interrupcao.sh"
        else
            pular 2 abrir-so-eventos "loaded kext is '${CARREGADA:-none}', needs ${VERSAO_KEXT} (with 0.1.1 this test panics the Mac)"
            rodar 2 interrupcao-ensaio bash "${RAIZ}/scripts/testar-interrupcao.sh" --ensaio
        fi
    fi
else
    pular 2 "kext tests" "not requested (--nivel ${NIVEL})"
fi

# ---- summary
echo
printf '%-6s %-28s %-8s %-6s %s\n' Level Test Result Time Detail
printf '%s\n' "------ ---------------------------- -------- ------ ------"
for r in "${RESULTADOS[@]}"; do
    IFS='|' read -r n nome res dur det <<< "${r}"
    printf '%-6s %-28s %-8s %-6s %s\n' "${n}" "${nome}" "${res}" "${dur}" "${det}"
done
echo
if [ "${FALHOU}" = 0 ]; then
    echo "No failures. SKIPPED tests could not run on this Mac; the table says why. Logs: ${LOGS}"
else
    echo "FAILED: see the logs in ${LOGS}"
fi
exit "${FALHOU}"
