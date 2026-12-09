#!/bin/bash
# Removes NTFS Oficial and turns Tuxera back on (asks for the sudo password). Run in Terminal.
# Volumes mounted by NTFS Oficial are unmounted first.
set -euo pipefail
source "$(dirname "$0")/config.sh"

ID_KEXT="${IDENTIFICADOR}.filesystems.${NOME}"
SERVICO="${IDENTIFICADOR}.desmontar"

echo "==> Unmounting ${NOME} volumes"
# 1st field of the mount line = device (never has a space); the mount point can ("/Volumes/My Disk")
/sbin/mount -t "${NOME}" | while IFS= read -r linha; do diskutil unmount "${linha%% on *}" || true; done
echo "==> App"
pkill -x NTFSOficial 2>/dev/null || true
[ -d "/Applications/NTFS Oficial.app" ] && sudo rm -rf "/Applications/NTFS Oficial.app"
echo "==> Unmount service"
sudo launchctl bootout system "/Library/LaunchDaemons/${SERVICO}.plist" 2>/dev/null || true
[ -f "/Library/LaunchDaemons/${SERVICO}.plist" ] && sudo rm "/Library/LaunchDaemons/${SERVICO}.plist"
echo "==> Kext"
sudo kmutil unload -b "${ID_KEXT}" 2>/dev/null || echo "(it was not loaded)"
echo "==> Package ${PACOTE_FS}"
[ -d "${PACOTE_FS}" ] && sudo rm -rf "${PACOTE_FS}"
if [ -f /Library/Preferences/com.tuxera.NTFS.plist ]; then
    echo "==> Turning Tuxera back on (DisableDriver = 0)"
    sudo defaults write /Library/Preferences/com.tuxera.NTFS.plist DisableDriver -int 0
fi
echo "==> Done"
