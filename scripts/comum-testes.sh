# Shared helpers for the test scripts (source it after config.sh). Each check prints one line:
#   ok    <what>            passed
#   FAIL  <what>: <why>     failed (the script ends with exit 1)
#   skip  <what>: <why>     could not run here (missing tool, needs the kext, ...): not a failure
# A script that cannot run at all (requirement missing) prints "SKIP: <reason>" and exits with 77;
# scripts/testar-tudo.sh shows it as SKIPPED with that reason.

CT_OK=0; CT_FALHAS=0; CT_PULOS=0
PULAR=77

ok()    { echo "  ok    $*"; CT_OK=$((CT_OK + 1)); }
falha() { echo "  FAIL  $*"; CT_FALHAS=$((CT_FALHAS + 1)); }
pulou() { echo "  skip  $*"; CT_PULOS=$((CT_PULOS + 1)); }
secao() { echo; echo "== $*"; }
# pular_tudo <reason>: the whole script cannot run here
pular_tudo() { echo "SKIP: $*"; exit "${PULAR}"; }

# igual <what> <got> <expected>
igual() {
    if [ "$2" = "$3" ]; then ok "$1"; else falha "$1: expected '$3', got '$2'"; fi
}
# contem <what> <text> <piece>
contem() {
    case "$2" in *"$3"*) ok "$1" ;; *) falha "$1: '$3' not found in: $(printf '%s' "$2" | head -c 400)" ;; esac
}
# nao_contem <what> <text> <piece>
nao_contem() {
    case "$2" in *"$3"*) falha "$1: '$3' should not appear in: $(printf '%s' "$2" | head -c 400)" ;; *) ok "$1" ;; esac
}
# roda <what> <command...>: the command must succeed
roda() {
    local d="$1" saida rc; shift
    saida="$("$@" 2>&1)"; rc=$?
    if [ "${rc}" = 0 ]; then ok "${d}"; else falha "${d}: exit ${rc}: $(printf '%s' "${saida}" | tail -5 | head -c 600)"; fi
    return "${rc}"
}
# recusa <what> <expected message piece> <command...>: the command must fail, with that piece in its output
recusa() {
    local d="$1" esperado="$2" saida rc; shift 2
    saida="$("$@" 2>&1)"; rc=$?
    if [ "${rc}" = 0 ]; then falha "${d}: it should have failed, but succeeded"
    else case "${saida}" in *"${esperado}"*) ok "${d}" ;; *) falha "${d}: failed, but with: $(printf '%s' "${saida}" | head -c 300)" ;; esac
    fi
}
# existe_comando <name>: true if it is on the PATH
existe_comando() { command -v "$1" > /dev/null 2>&1; }

# montado <dir>: true if something is mounted on <dir> (no grep -q: under pipefail it can fail the pipe early)
montado() { mount | grep -F -- " on $1 (" > /dev/null; }
# limite <seconds> <command...>: kills the command after the limit (macOS has no timeout(1) by default)
limite() { local s="$1"; shift; perl -e 'alarm shift; exec @ARGV or die "exec: $!\n"' "${s}" "$@"; }

# pasta_temporaria: a new folder outside the repository for images and mount points, left in CT_TMP
# (read it into TMP: `pasta_temporaria; TMP="${CT_TMP}""). Call it directly, never in $(...): that runs in a
# subshell, which cannot set CT_TMP, and limpar_temporaria then leaves the folder and its images behind.
pasta_temporaria() {
    local d
    # pwd -P: /var/folders is a symlink to /private/var/folders, and mount(8) shows the resolved path
    d="$(mktemp -d "${TMPDIR:-/tmp}/ntfsoficial-testes.XXXXXX")" || pular_tudo "could not create a temporary folder"
    CT_TMP="$(cd "${d}" && pwd -P)" || pular_tudo "could not enter the temporary folder ${d}"
}
# limpar_temporaria: removes that folder, unless something is still mounted below it (rm -rf would go through the
# mount and delete the contents of the test volume instead of the image file)
limpar_temporaria() {
    if [ -n "${CT_TMP:-}" ] && [ -d "${CT_TMP}" ]; then
        if mount | grep -F -- " on ${CT_TMP}/" > /dev/null; then
            echo "  WARNING: something is still mounted below ${CT_TMP}; the folder was left in place" >&2
        else
            rm -rf "${CT_TMP}"
        fi
    fi
    return 0
}

# codepoints <text>: the text as U+XXXX code points (to compare names without relying on the terminal)
codepoints() { python3 -I -c 'import sys; print(" ".join("U+%04X" % ord(c) for c in sys.argv[1]))' "$1"; }
# u <text with \uXXXX escapes>: the real characters
# (real characters pass through unchanged; output is written as UTF-8 whatever the locale)
u() { python3 -I -c 'import sys; s = sys.argv[1]; s = s.encode("latin-1", "backslashreplace").decode("unicode_escape"); sys.stdout.buffer.write(s.encode())' "$1"; }

# Level 2 (the kext): the built driver, the installed package, and the kext version this source expects.
# kext_instalada: CFBundleVersion of the installed kext ("" if none); kext_carregada: version of the loaded one ("" if none)
kext_instalada() {
    /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' \
        "${PACOTE_FS}/Contents/Extensions/${NOME}.kext/Contents/Info.plist" 2> /dev/null || true
}
kext_carregada() { sysctl -n "vfs.generic.${NOME}.version.number" 2> /dev/null || true; }
# requer_produto: skips the whole script unless the driver is built and the package with the right kext is installed
requer_produto() {
    [ -x "${SAIDA}/bin/${NOME}" ] || pular_tudo "driver not built: bash scripts/compilar.sh (needs Xcode)"
    [ -d "${PACOTE_FS}" ] || pular_tudo "NTFS Oficial is not installed: bash scripts/instalar.sh (then approve the kext and restart)"
    local v; v="$(kext_instalada)"
    [ "${v}" = "${VERSAO_KEXT}" ] || pular_tudo "installed kext is '${v:-none}', this source expects ${VERSAO_KEXT}: bash scripts/instalar.sh --kext-novo, approve in Settings, restart"
}
# imagem_anexada <file> <size> <label>: GPT image with an NTFS partition, attached without mounting (no sudo);
# sets PART (/dev/diskNs1). soltar_imagem detaches it.
imagem_anexada() {
    hdiutil create -quiet -size "$2" -layout GPTSPUD -partitionType "Microsoft Basic Data" -ov "$1" || return 1
    PART="$(hdiutil attach -nomount "$1" 2> /dev/null | awk '/Microsoft Basic Data/ {print $1}')"
    [ -n "${PART}" ] || return 1
    "${SAIDA}/bin/mkntfs" -Q -L "$3" "${PART}" > /dev/null 2>&1
}
soltar_imagem() { [ -n "${PART:-}" ] && hdiutil detach -quiet "${PART%s*}" 2> /dev/null; PART=""; return 0; }

# ntfsck_tuxera: path of a Tuxera ntfsck in build/rea/bin that runs on this processor, "" if none. Those are private
# analysis tools (not in the public repository) and may be built for another architecture (ntfsck_*_arm64 on Intel).
ntfsck_tuxera() {
    local f
    for f in "${BUILD}"/rea/bin/ntfsck_*; do
        [ -x "${f}" ] || continue
        case " $(lipo -archs "${f}" 2> /dev/null) " in
            *" $(uname -m) "*) echo "${f}"; return 0 ;;
        esac
    done
    return 0
}
# verificar_volume <device or image> <log file>: read-only consistency check of an NTFS volume (unmounted).
# Tuxera's ntfsck -s -P if one runs here (101 = no error, it would only change the journal), otherwise our
# ntfsfix -n ("do not write anything"; 0 = no error). Sets VERIFICADOR to the tool used and its success code.
# Returns 0 = no error, 1 = the tool found a problem (output in the log), 2 = no tool available.
verificar_volume() {
    local alvo="$1" log="$2" ck rc=0
    ck="$(ntfsck_tuxera)"
    if [ -n "${ck}" ]; then
        VERIFICADOR="Tuxera's $(basename "${ck}") -s -P (101 = no error)"
        "${ck}" -s -P "${alvo}" > "${log}" 2>&1 || rc=$?
        if [ "${rc}" = 101 ]; then return 0; else VERIFICADOR="${VERIFICADOR}, got ${rc}"; return 1; fi
    fi
    if [ -x "${SAIDA}/bin/ntfsfix" ]; then
        VERIFICADOR="ntfsfix -n, read-only (0 = no error)"
        "${SAIDA}/bin/ntfsfix" -n "${alvo}" > "${log}" 2>&1 || rc=$?
        if [ "${rc}" = 0 ]; then return 0; else VERIFICADOR="${VERIFICADOR}, got ${rc}"; return 1; fi
    fi
    VERIFICADOR="none: no Tuxera ntfsck for $(uname -m) in build/rea/bin and no build/out/bin/ntfsfix"
    return 2
}

# fim_dos_testes: summary line and exit status (1 if anything failed)
fim_dos_testes() {
    echo
    echo "Result: ${CT_OK} ok, ${CT_FALHAS} failed, ${CT_PULOS} skipped"
    [ "${CT_FALHAS}" = 0 ]
}
