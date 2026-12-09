#!/bin/bash
# Uninstalls NTFS Oficial for whoever installed it from the .pkg (double-click or run in Terminal; asks for the password).
# Equivalent to scripts/desinstalar.sh, but does not depend on the repository: the values below are fixed and
# must match scripts/config.sh (NOME, IDENTIFICADOR) and scripts/montar-instalador.sh (receipt ID).
NOME="ntfsoficial"
IDENTIFICADOR="com.danielmanske.ntfsoficial"
ID_KEXT="${IDENTIFICADOR}.filesystems.${NOME}"
SERVICO="${IDENTIFICADOR}.desmontar"
PACOTE_FS="/Library/Filesystems/${NOME}.fs"
ID_RECIBO="${IDENTIFICADOR}.pacote"

echo "NTFS Oficial: uninstall (it will ask for the administrator password)."
sudo -v || { echo "No administrator permission."; exit 1; }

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
echo "==> Installation receipt"
sudo pkgutil --forget "${ID_RECIBO}" 2>/dev/null || echo "(no receipt)"
# If Tuxera was installed and was turned off by the installation, turn it back on
if [ -f /Library/Preferences/com.tuxera.NTFS.plist ]; then
    echo "==> Turning Tuxera back on (DisableDriver = 0)"
    sudo defaults write /Library/Preferences/com.tuxera.NTFS.plist DisableDriver -int 0
fi
echo "==> Done. NTFS Oficial was removed."
