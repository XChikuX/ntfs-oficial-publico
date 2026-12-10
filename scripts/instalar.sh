#!/bin/bash
# Installs NTFS Oficial on this Mac (asks for the sudo password). Run in Terminal:
#   bash scripts/instalar.sh            installs/updates the package and the unmount service
#   bash scripts/instalar.sh --tuxera   also turns off Tuxera (DisableDriver = 1)
# Uninstall: bash scripts/desinstalar.sh
#
# Kext: macOS approved the installed kext. If the new kext has a different CDHash, it will need approval in
# Settings and another restart; that is why the script warns and only swaps with --kext-novo.
set -euo pipefail
source "$(dirname "$0")/config.sh"

ID_KEXT="${IDENTIFICADOR}.filesystems.${NOME}"
SERVICO="${IDENTIFICADOR}.desmontar"
PLIST_SERVICO="/Library/LaunchDaemons/${SERVICO}.plist"
KEXT_INSTALADO="${PACOTE_FS}/Contents/Extensions/${NOME}.kext"
TROCAR_KEXT=0; DESLIGAR_TUXERA=0
for a in "$@"; do
    case "$a" in
        --kext-novo) TROCAR_KEXT=1 ;;
        --tuxera) DESLIGAR_TUXERA=1 ;;
    esac
done

cdhash() { codesign -dvvv "$1" 2>&1 | sed -n 's/^CDHash=//p'; }

bash "${RAIZ}/scripts/montar-pacote.sh" > /dev/null
NOVO="${SAIDA}/${NOME}.fs"

if [ -d "${KEXT_INSTALADO}" ] && [ "$(cdhash "${KEXT_INSTALADO}")" != "$(cdhash "${NOVO}/Contents/Extensions/${NOME}.kext")" ]; then
    if [ "${TROCAR_KEXT}" = 1 ]; then
        echo "==> New kext (different CDHash): it will need approval in Settings and a restart."
        KEXT_MUDOU=1
    else
        echo "==> The built kext differs from the approved one; keeping the installed one (use --kext-novo to swap)."
        rsync -a --delete "${KEXT_INSTALADO}/" "${NOVO}/Contents/Extensions/${NOME}.kext/"
    fi
fi

echo "==> Installing ${PACOTE_FS}"
sudo rsync -a --delete "${NOVO}/" "${PACOTE_FS}/"
sudo chown -R root:wheel "${PACOTE_FS}"
# Same in the installed copy: a+rX leaves directories traversable and files readable for everyone,
# whatever mode the built kext arrived with (chmod does not remove the setuid, set right after).
sudo chmod -R a+rX "${PACOTE_FS}"
# Loading the kext needs root; whoever mounts through the Finder may not be root (Tuxera does the same:
# load_tuxera_ntfs is setuid root)
sudo chmod 4755 "${PACOTE_FS}/Contents/Resources/Support/load_${NOME}"

echo "==> Unmount-at-shutdown service (${SERVICO})"
# Stopping the service sends SIGTERM, the same signal as shutdown: it would unmount the disks (happened on
# 17/10/2026 when reinstalling). So it only restarts the service if the plist changed or it is not loaded.
if ! cmp -s "${RAIZ}/pacote/${SERVICO}.plist" "${PLIST_SERVICO}" || ! launchctl print "system/${SERVICO}" >/dev/null 2>&1; then
    sudo cp "${RAIZ}/pacote/${SERVICO}.plist" "${PLIST_SERVICO}"
    sudo chown root:wheel "${PLIST_SERVICO}"; sudo chmod 644 "${PLIST_SERVICO}"
    sudo launchctl bootout system "${PLIST_SERVICO}" 2>/dev/null || true
    sudo launchctl bootstrap system "${PLIST_SERVICO}"
else
    echo "(service already loaded and identical: not restarted, so the disks are not unmounted)"
fi
launchctl print "system/${SERVICO}" 2>/dev/null | grep -E '^\s*state' || true

if [ "${DESLIGAR_TUXERA}" = 1 ] && [ -f /Library/Preferences/com.tuxera.NTFS.plist ]; then
    echo "==> Turning Tuxera off (DisableDriver = 1)"
    sudo defaults write /Library/Preferences/com.tuxera.NTFS.plist DisableDriver -int 1
fi

echo "==> Kext"
# Kext swapped (--kext-novo) with the old one still loaded: macOS only asks for approval when someone tries to load
# the new one, and the code below only loads if there is none. So: unmount the disks (a kext in use cannot unload),
# unload the old one and request the load of the new one, as in phase 0 (18/10/2026: without this nothing showed up in Settings).
if [ "${KEXT_MUDOU:-0}" = 1 ] && kmutil showloaded --list-only 2>/dev/null | grep -q "${ID_KEXT}"; then
    /sbin/mount -t "${NOME}" | while IFS= read -r linha; do
        diskutil unmount "${linha%% on *}" || diskutil unmount force "${linha%% on *}" || true
    done
    sudo kmutil unload -b "${ID_KEXT}" || true
    sudo kmutil load -p "${KEXT_INSTALADO}" \
        || echo "Now: System Settings → Privacy & Security → allow → restart."
fi
# Load through load_ntfsoficial (like load_tuxera_ntfs, seen with REA): besides loading, it writes
# the admin group into tunables.admin_group. Without that (value 0 = wheel), a non-root user cannot mount
# with allow_other and the Finder mount fails right after the disk is opened.
if ! kmutil showloaded --list-only 2>/dev/null | grep -q "${ID_KEXT}"; then
    sudo "${PACOTE_FS}/Contents/Resources/Support/load_${NOME}" \
        || sudo kmutil load -p "${KEXT_INSTALADO}" \
        || echo "If it asked for approval: Settings → Privacy & Security → allow → restart."
fi
GRUPO_ADMIN="$(dscl . -read /Groups/admin PrimaryGroupID | awk '{print $2}')"
sudo sysctl -w "vfs.generic.${NOME}.tunables.admin_group=${GRUPO_ADMIN}" >/dev/null || true
# The mount that macOS launches runs as the user, but only with the primary group (log: "groups 20"), without
# admin; so the kext denies allow_other (fuse_vfsops.c:284, EPERM). With allow_other=1 the kext accepts it.
# load_ntfsoficial does the same on every load (patch 0004); here it applies to the kext that is already loaded.
sudo sysctl -w "vfs.generic.${NOME}.tunables.allow_other=1" >/dev/null || true
kmutil showloaded --list-only 2>/dev/null | grep "${ID_KEXT}" || true
sysctl "vfs.generic.${NOME}.tunables.admin_group" 2>/dev/null || true
APP="${SAIDA}/NTFS Oficial.app"
if [ -d "${APP}" ]; then
    echo "==> NTFS Oficial app in /Applications"
    pkill -x NTFSOficial 2>/dev/null || true
    sudo rsync -a --delete "${APP}/" "/Applications/NTFS Oficial.app/"
    sudo chown -R root:wheel "/Applications/NTFS Oficial.app"
    open "/Applications/NTFS Oficial.app" || true
else
    echo "(app not built: bash scripts/montar-app.sh)"
fi
echo "==> Done. Test: bash scripts/testar-automatico.sh"
