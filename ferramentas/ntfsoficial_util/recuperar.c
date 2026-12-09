/*
 * Dirty journal: the disk was pulled from Windows without ejecting, or Windows left committed transactions
 * (committed) that it never got to write. Tuxera (EnableAutomaticRecovery = 1, the default) replays those
 * transactions before mounting read-write. Here ntfsrecover from NTFS-3G does the replay.
 *
 * What the NTFS-3G code does (read on 18/10/2026, build/src/ntfs-3g):
 *   - ntfs-3g.probe --readwrite returns 14 for hiberfil.sys (volume.c: "Windows is hibernated"/"Hibernated
 *     non-system partition") AND for $LogFile version 2.0 ("Metadata kept in Windows cache", EPERM), and 15 for
 *     an ordinary dirty journal (EOPNOTSUPP, no message). Only the message tells the two 14s apart;
 *   - ntfsrecover with no options = --sync: mounts the volume in forensic mode, replays the committed transactions and
 *     ends with reset_logfile(): writes the two restart pages with RESTART_VOLUME_IS_CLEAN, with no
 *     client in use and version 1.1. After that the driver mounts without the `recover` option (the journal is already
 *     clean), so `recover` (which only ZEROES the journal, discarding transactions) is never passed;
 *   - with a version 2.0 journal (Windows cache) it refuses ("Fast restart mode detected") and exits with 1, without
 *     writing anything, unless given -k, which throws away the Windows cache data. We never use -k;
 *   - exit code: 0 = synced (or nothing to do), 1 = any failure; a wiped-out journal ("wiped out")
 *     also exits 1, which is why -n only makes sense when the probe has already said 14/15.
 */
#include "comum.h"

#include <string.h>
#include <strings.h>

sujeira_t recuperar_classificar(const char *dispositivo, int *codigo, char *saida, size_t tamanho)
{
    char local[1024];
    if (!saida) { saida = local; tamanho = sizeof(local); }
    char *probe[] = { PROBE_NTFS3G, "--readwrite", (char *)dispositivo, NULL };
    int r = executar(probe, saida, tamanho);
    if (codigo) *codigo = r;
    if (r == NTFS_DESMONTAGEM_SUJA) return SUJEIRA_JOURNAL;
    if (r == NTFS_HIBERNADO) {
        /* "hibernated" covers the two hiberfil.sys messages; without them the 14 came from the 2.0 journal */
        return strcasestr(saida, "hibernated") ? SUJEIRA_HIBERNADO : SUJEIRA_CACHE_WINDOWS;
    }
    return SUJEIRA_NENHUMA;
}

int recuperar_journal(const char *dispositivo, bool simular, char *saida, size_t tamanho)
{
    char *normal[] = { NTFSRECOVER, (char *)dispositivo, NULL };
    char *so_ver[] = { NTFSRECOVER, "-n", (char *)dispositivo, NULL };
    int r = executar_limite(simular ? so_ver : normal, saida, tamanho, LIMITE_RECUPERACAO_SEGUNDOS);
    registro("recover %s%s: ntfsrecover = %d", dispositivo, simular ? " (simulation)" : "", r);
    return r;
}
