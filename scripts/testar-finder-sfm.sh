#!/bin/bash
# Tests, without sudo, patches 0007 (Finder metadata: chflags, creation date, volume name) and 0008 (SFM names).
# Uses the driver built in build/src-arm64 (or DRV=path) mounted directly as the user, on a test disk image.
# Usage: scripts/testar-finder-sfm.sh
set -uo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"
DRV="${DRV:-${R}/build/src-arm64/ntfs-3g/src/lowntfs-3g}"; BIN="${R}/build/out/bin"
T="${R}/build/teste/finder"; M="${T}/mp"; mkdir -p "${M}"
UID_=$(id -u); GID_=$(id -g)

cat > "${T}/xt.c" <<'CEOF'
/* xt crtime <file> <seconds> | xt volname <mount point> <name> : creation date and volume name via setattrlist */
#include <sys/attr.h>
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
int main(int c, char **v) {
    struct attrlist al; memset(&al, 0, sizeof al); al.bitmapcount = ATTR_BIT_MAP_COUNT;
    if (c == 4 && !strcmp(v[1], "crtime")) {
        struct timespec t = { atol(v[3]), 0 }; al.commonattr = ATTR_CMN_CRTIME;
        return setattrlist(v[2], &al, &t, sizeof t, 0) ? (perror("setattrlist"), 1) : 0;
    }
    if (c == 4 && !strcmp(v[1], "volname")) {
        struct { u_int32_t len; attrreference_t ref; char b[256]; } a; al.volattr = ATTR_VOL_INFO | ATTR_VOL_NAME;
        a.ref.attr_dataoffset = sizeof(attrreference_t); a.ref.attr_length = strlen(v[3]) + 1;
        strcpy(a.b, v[3]); a.len = sizeof a;
        return setattrlist(v[2], &al, &a.ref, sizeof(attrreference_t) + a.ref.attr_length, 0) ? (perror("setattrlist"), 1) : 0;
    }
    return 2;
}
CEOF
cc -o "${T}/xt" "${T}/xt.c" || exit 1

hdiutil create -quiet -size 200m -layout GPTSPUD -partitionType "Microsoft Basic Data" -ov "${T}/f.dmg"
P="$(hdiutil attach -nomount "${T}/f.dmg" 2>/dev/null | awk '/Microsoft Basic Data/ {print $1}')"
"${BIN}/mkntfs" -Q -L ROTULO "${P}" > /dev/null 2>&1
montar() {
    "${DRV}" "${P}" "${M}" -o "local,uid=${UID_},gid=${GID_},norecover${1:+,$1}" 2>&1 | tail -3; sleep 1
    mount | grep -q " on ${M} " || { echo "mount failed: aborting (nothing was written outside the volume)"; hdiutil detach -quiet "${P%s*}"; exit 1; }
}
desmontar() { umount "${M}"; sleep 1; }

echo "==> A: Finder flags"
montar
echo x > "${M}/arq"; chflags hidden "${M}/arq"; ls -lO "${M}/arq"
mkdir "${M}/pasta"; chflags uchg "${M}/pasta"; ls -ldO "${M}/pasta"      # a directory never ends up immutable
echo y > "${M}/ro"; chflags uchg "${M}/ro"; ls -lO "${M}/ro"; rm -f "${M}/ro" 2>&1 | head -1   # deleting should give a permission error
stat -f 'creation: %B %SB' "${M}/arq"; "${T}/xt" crtime "${M}/arq" 1000000000; stat -f 'creation after: %B %SB' "${M}/arq"
desmontar
"${BIN}/ntfsinfo" -F /arq "${P}" | grep -i "flags\|HIDDEN"
montar; ls -lO "${M}/arq"; stat -f 'creation after remount: %B' "${M}/arq"
"${T}/xt" volname "${M}" "NOVO NOME"; desmontar; "${BIN}/ntfslabel" "${P}"

echo "==> B: SFM names"
montar sfmconv
touch "${M}/a:b?c*.txt" "${M}/fim." "${M}/fim "; ls "${M}"; desmontar
"${BIN}/ntfsls" "${P}"
montar sfmconv; ls "${M}"; desmontar
montar nosfmconv; ls "${M}"; desmontar
montar windows_names; touch "${M}/a:b" 2>&1 | head -1; desmontar

echo "==> Tuxera's ntfsck (101 = no error)"
"${R}/build/rea/bin/ntfsck_2027.0.1_arm64" -s -P "${P}"; echo "ntfsck: $?"
hdiutil detach -quiet "${P%s*}"
