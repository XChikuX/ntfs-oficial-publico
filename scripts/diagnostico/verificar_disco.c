/*
 * READ-ONLY checker for the volume flags and the journal of an NTFS disk. A support tool; the product does not use it.
 *
 * Opens the volume with NTFS_MNT_RDONLY (nothing is written) and runs the same checks that ntfs_mount does on a mount
 * with write access (libntfs-3g/volume.c, "Check for dirty logfile and hibernated Windows"): hiberfil.sys
 * (ntfs_volume_check_hiberfile), dirty journal and journal 2.0 (ntfs_check_logfile + ntfs_is_logfile_clean). With that it
 * predicts what ntfs-3g.probe --readwrite would give and whether NTFS Oficial would mount read-write. It also shows the flags of
 * $Volume (VOLUME_IS_DIRTY = 0x0001, the "check with chkdsk" mark), which libntfs-3g ignores on purpose.
 *
 * Created on 19/10/2026 for the Hackintosh's real disks (docs/planos/KEXT_SO_CARREGA_NO_MACOS_27_2026-10-19.md).
 * Checked on an image: the device's SHA-256 stays the same before and after.
 *
 * Build (after bash scripts/compilar.sh; swap x86_64 for arm64 on Apple silicon):
 *   R=build/src-x86_64/ntfs-3g
 *   clang -std=gnu17 -O2 -Wall -arch x86_64 -DHAVE_CONFIG_H -I$R -I$R/include/ntfs-3g \
 *       scripts/diagnostico/verificar_disco.c $R/libntfs-3g/.libs/libntfs-3g.a -framework CoreFoundation \
 *       -o build/diagnostico/verificar_disco
 *
 * Use (as root): sudo build/diagnostico/verificar_disco /dev/rdisk0s2 [...]
 *   Through /dev/rdiskN: with the volume mounted (by Apple or by us) the block device /dev/diskN gives
 *   "Resource busy"; the character one opens (libntfs-3g with our patches reads sector-aligned).
 */
#include "config.h"
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "volume.h"
#include "inode.h"
#include "attrib.h"
#include "logfile.h"
#include "logging.h"

static void verificar(const char *dispositivo)
{
    printf("== %s\n", dispositivo);
    ntfs_volume *vol = ntfs_mount(dispositivo, NTFS_MNT_RDONLY);
    if (!vol) {
        printf("   could not open (read-only): %s\n", strerror(errno));
        return;
    }
    printf("   label: \"%s\"  NTFS %d.%d  volume flags: 0x%04x%s\n", vol->vol_name ? vol->vol_name : "",
           vol->major_ver, vol->minor_ver, le16_to_cpu(vol->flags),
           (vol->flags & VOLUME_IS_DIRTY) ? " (DIRTY)" : "");

    int hiber = ntfs_volume_check_hiberfile(vol, 0);
    int erro_hiber = errno;
    printf("   hibernation: %s\n", hiber < 0 ? (erro_hiber == EPERM ? "YES (hiberfil.sys active)" : "read error") : "no");

    const char *journal = "read error";
    ntfs_inode *ni = ntfs_inode_open(vol, FILE_LogFile);
    if (ni) {
        ntfs_attr *na = ntfs_attr_open(ni, AT_DATA, AT_UNNAMED, 0);
        if (na) {
            RESTART_PAGE_HEADER *rp = NULL;
            BOOL ok = ntfs_check_logfile(na, &rp) && ntfs_is_logfile_clean(na, rp);
            if (rp && le16_to_cpu(rp->major_ver) == 2 && le16_to_cpu(rp->minor_ver) == 0)
                journal = "version 2.0 (Windows cache / Fast Startup)";
            else
                journal = ok ? "clean" : "dirty (Windows did not unmount properly)";
            free(rp);
            ntfs_attr_close(na);
        }
        ntfs_inode_close(ni);
    }
    printf("   journal: %s\n", journal);

    const char *previsao;
    if (hiber < 0 && erro_hiber == EPERM) previsao = "probe --readwrite = 14 (hibernated) -> NTFS Oficial mounts READ-ONLY";
    else if (strncmp(journal, "version 2.0", 11) == 0) previsao = "probe --readwrite = 14 (Windows cache) -> READ-ONLY";
    else if (strncmp(journal, "dirty", 5) == 0) previsao = "probe --readwrite = 15 -> journal replay (or READ-ONLY with EnableAutomaticRecovery = 0)";
    else if (strcmp(journal, "clean") == 0) previsao = "probe --readwrite = 0 -> NTFS Oficial mounts READ-WRITE";
    else previsao = "undefined (read error)";
    printf("   prediction: %s\n", previsao);
    ntfs_umount(vol, FALSE);
}

int main(int argc, char *argv[])
{
    ntfs_log_set_handler(ntfs_log_handler_null);
    for (int i = 1; i < argc; i++) verificar(argv[i]);
    return 0;
}
