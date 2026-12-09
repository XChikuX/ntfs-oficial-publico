#!/bin/bash
# Service (LaunchDaemon) that unmounts the ntfsoficial volumes when the Mac shuts down or restarts.
# launchd sends SIGTERM to services before shutting down; by unmounting here, the driver (which runs outside the
# kernel) writes everything and closes NTFS properly before being terminated. Same role as tuxera_ntfs_daemon +
# TuxeraNTFSUnmountHelper (REA, docs/design/REFERENCIA_TUXERA.md section 7).
#
# Like tuxera_ntfs_daemon (_sigterm_execute / _unmount_ntfs3g_filesystems, REA): tries a normal unmount and,
# if that fails, a forced one, and repeats every 1 s until no volume is left. Theirs repeats forever; this one stops at
# LIMITE_SEGUNDOS, because launchd kills the service at ExitTimeOut (30 s in the plist com.danielmanske.ntfsoficial.
# desmontar.plist) and an unmount interrupted halfway is worse than the one macOS would do on its own.
#
# Usage: desmontar-ao-desligar.sh            service: waits for SIGTERM and unmounts
#        desmontar-ao-desligar.sh --agora    unmounts once (with the attempts above) and exits; 0 = nothing left
TIPO="ntfsoficial"
LIMITE_SEGUNDOS=25

# Prints the device of each mounted volume, one per line. The mount line is
#   /dev/disk4s1 on /Volumes/My Disk (ntfsoficial, local, ...)
# The mount point can contain a space, so it cannot be split into fields (it was the bug: "/Volumes/My").
# The device (1st field) never has a space, and diskutil/umount accept a device in place of the mount point.
listar_dispositivos() {
    /sbin/mount -t "${TIPO}" | while IFS= read -r linha; do
        printf '%s\n' "${linha%% on *}"
    done
}

# Mount point of a device, only for the log (strips "<dev> on " from the start and " (options)" from the end)
ponto_de() {
    local linha
    linha="$(/sbin/mount -t "${TIPO}" | grep -F -- "$1 on " | head -n 1)"
    linha="${linha#* on }"
    printf '%s' "${linha% (*}"
}

# One round: sync, and for each volume tries normal and then forced. Returns 0 if none is left.
desmontar_rodada() {
    local dispositivo ponto
    /bin/sync
    while IFS= read -r dispositivo; do
        [ -n "${dispositivo}" ] || continue
        ponto="$(ponto_de "${dispositivo}")"
        logger -t "${TIPO}" "shutting down: unmounting ${ponto} (${dispositivo})"
        /usr/sbin/diskutil unmount "${dispositivo}" >/dev/null 2>&1 && continue
        logger -t "${TIPO}" "did not unmount ${ponto} normally, forcing"
        /usr/sbin/diskutil unmount force "${dispositivo}" >/dev/null 2>&1 \
            || /sbin/umount -f "${dispositivo}" >/dev/null 2>&1 \
            || logger -t "${TIPO}" "could not unmount ${ponto} (${dispositivo})"
    done < <(listar_dispositivos)
    [ -z "$(listar_dispositivos)" ]
}

# Repeats every 1 s until no volume is left or time runs out. 0 = everything unmounted.
desmontar_tudo() {
    local inicio=${SECONDS}
    while true; do
        desmontar_rodada && return 0
        if [ $((SECONDS - inicio)) -ge "${LIMITE_SEGUNDOS}" ]; then
            logger -t "${TIPO}" "shutting down: volumes left after ${LIMITE_SEGUNDOS} s"
            return 1
        fi
        sleep 1
    done
}

if [ "${1:-}" = "--agora" ]; then
    desmontar_tudo
    exit $?
fi

ao_desligar() {
    trap '' TERM INT          # a second SIGTERM does not restart the unmount
    desmontar_tudo
    exit 0
}
trap ao_desligar TERM INT

while true; do
    sleep 86400 &
    wait $!
done
