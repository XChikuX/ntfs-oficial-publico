/*
 * Detection: ntfsoficial.util -p <disk> <removable|fixed> <readonly|writable>
 *
 * Flow of Tuxera's _op_probe (REA, docs/design/REFERENCIA_TUXERA.md), with two differences (2 and 5):
 *   1. DisableDriver preference -> does not recognize;
 *   2. (ours) "NTFS    " signature in the boot sector: quickly answers "not mine" for FAT/exFAT,
 *      which use the same GPT partition type (EBD0A0A2-...);
 *   3. ntfs-3g.probe -> 0, 14 (hibernated or journal 2.0) and 15 (unclean unmount) go on, like Tuxera (REA:
 *      _op_probe accepts `code - 14 < 2`, that is, 14 and 15). 13 (corrupted) is refused, same as Tuxera, and
 *      is left to Apple's read-only NTFS. On 14/15 the mount decides what to do (montar.c: journal replay
 *      with ntfsrecover or read-only);
 *   4. disable-driver control file on the disk -> does not recognize;
 *   5. load_ntfsoficial (loads the kext; with the right kext already loaded it returns 0 at once): any failure ->
 *      does not recognize, and the disk is left to Apple's NTFS (read-only). Without this, a kext that does not load
 *      (not yet approved, incompatible macOS) left the disk unmounted by anyone (0.2.0 on the Hackintosh, 19/10/2026).
 *      Tuxera does something similar in the driver at -oprobe, but only answers "not recognized" when approval is missing
 *      (code 27); on any other load failure it recognizes;
 *   6. writes the volume label (only ntfslabel's stdout; stderr carries warnings such as "Dirty volume mount
 *      was forced", which used to become the volume name) and answers RECOGNIZED.
 */
#include "comum.h"

#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static bool tem_assinatura_ntfs(const char *dispositivo)
{
    unsigned char setor[512];
    int fd = open(dispositivo, O_RDONLY);
    if (fd < 0) {
        registro_erro("detect: could not open %s", dispositivo);
        return false;
    }
    ssize_t n = pread(fd, setor, sizeof(setor), 0);
    close(fd);
    return n == (ssize_t)sizeof(setor) && memcmp(setor + 3, "NTFS    ", 8) == 0;
}

static void ler_rotulo(const char *dispositivo, char *rotulo, size_t tamanho)
{
    char *argv[] = { NTFSLABEL, "-f", (char *)dispositivo, NULL };
    if (executar_so_stdout(argv, rotulo, tamanho) != 0) rotulo[0] = '\0';
    rotulo[strcspn(rotulo, "\r\n")] = '\0';
}

/* Codes of load_ntfsoficial (support/load_osxfuse): 1 = approval missing (kOSKextReturnSystemPolicy -> EPERM,
 * fuse_kext.c:322); 2 = kext not found (ENOENT); 255 = other failure, for example a dependency; -1 = did not run
 * or timed out. With the wrong kext version loaded, it tries to unload it and load the right one. */
static bool carregar_kext(const char *dispositivo)
{
    char *argv[] = { LOAD_KEXT, NULL };
    int r = executar_limite(argv, NULL, 0, LIMITE_LOAD_SEGUNDOS);
    if (r != 0) {
        registro("detect %s: kext did not load (load_%s = %d), left to Apple's NTFS", dispositivo, NOME, r);
        return false;
    }
    return true;
}

int detectar(int argc, char *argv[])
{
    preferencias_t p;
    preferencias_ler(&p);

    char dispositivo[128];
    snprintf(dispositivo, sizeof(dispositivo), "/dev/%s", argv[2]);
    bool so_leitura = argc >= 5 && strcmp(argv[4], "readonly") == 0;

    if (p.desligado) {
        registro("detect %s: turned off in the preferences (DisableDriver)", dispositivo);
        return RESPOSTA_NAO_RECONHECIDO;
    }
    if (!tem_assinatura_ntfs(dispositivo)) {
        return RESPOSTA_NAO_RECONHECIDO;
    }

    char saida[1024];
    char *probe[] = { PROBE_NTFS3G, so_leitura ? "--readonly" : "--readwrite", dispositivo, NULL };
    int r = executar(probe, saida, sizeof(saida));
    registro("detectar %s: ntfs-3g.probe = %d", dispositivo, r);
    if (r != NTFS_OK && r != NTFS_HIBERNADO && r != NTFS_DESMONTAGEM_SUJA) {
        registro("detect %s: not recognized (code %d): %s", dispositivo, r, saida);
        return RESPOSTA_NAO_RECONHECIDO;
    }

    controle_t c;
    controle_ler(dispositivo, &c);
    if (c.desligar_driver) {
        return RESPOSTA_NAO_RECONHECIDO;
    }
    if (!carregar_kext(dispositivo)) {
        return RESPOSTA_NAO_RECONHECIDO;
    }

    /* NTFS label: up to 128 UTF-16 units = up to 384 bytes in UTF-8 */
    char rotulo[512];
    ler_rotulo(dispositivo, rotulo, sizeof(rotulo));
    registro("detect %s: recognized, label \"%s\"", dispositivo, rotulo);
    printf("%s", rotulo);
    fflush(stdout);
    return RESPOSTA_RECONHECIDO;
}
