/*
 * Disk Utility (First Aid and Erase): verify, repair and format.
 * Same options and exit codes as tuxera_ntfs.util / newfs_tuxera_ntfs (REA, tux_util.c):
 *   ntfsoficial.util -v <disk>         verify   (FSVerificationArguments)   0 = ok, 8 = failed
 *   ntfsoficial.util -q                quick verify: Tuxera answers 0 without checking anything (_op_quick_verify)
 *   ntfsoficial.util -r|-y <disk>      repair   (FSRepairArguments)         0 = ok, 8 = failed
 *   newfs_ntfsoficial [-v label] <disk>   format (FSFormatExecutable)       mkntfs code
 *   no device = wrong usage = 250 (0xfa, same as Tuxera)
 * The device comes as "disk4s1" or "/dev/rdisk4s1"; it always becomes /dev/diskNsM (Tuxera's _get_device).
 */
#include "comum.h"

#include <stdio.h>
#include <string.h>

/* "disk4s1", "/dev/disk4s1" or "/dev/rdisk4s1" -> "/dev/disk4s1" */
static void dispositivo_de(const char *arg, char *destino, size_t tamanho)
{
    if (strncmp(arg, "/dev/", 5) == 0) strlcpy(destino, arg, tamanho);
    else snprintf(destino, tamanho, "/dev/%s", arg);
    char *barra = strrchr(destino, '/');
    if (barra && strncmp(barra, "/rdisk", 6) == 0) {
        char resto[128];
        strlcpy(resto, barra + 2, sizeof(resto));      /* "disk4s1" */
        snprintf(barra + 1, tamanho - (size_t)(barra + 1 - destino), "%s", resto);
    }
}

/* Last argument that does not start with "-" (Tuxera uses the 1st after the option; this way it accepts -r -y disk). */
static const char *achar_disco(int argc, char *argv[])
{
    for (int i = argc - 1; i >= 0; i--) {
        if (argv[i][0] != '-') return argv[i];
    }
    return NULL;
}

static void mostrar(const char *titulo, const char *saida)
{
    /* Disk Utility shows what the program prints; only the lines that help */
    if (saida[0]) printf("%s:\n%s%s", titulo, saida, saida[strlen(saida) - 1] == '\n' ? "" : "\n");
}

static int verificar(const char *dispositivo)
{
    char saida[4096];
    int codigo = 0, falhas = 0;

    /* 1) would NTFS-3G agree to mount read-write? (clean journal, no hibernation) */
    sujeira_t s = recuperar_classificar(dispositivo, &codigo, saida, sizeof(saida));
    registro("verificar %s: probe = %d", dispositivo, codigo);
    if (codigo != 0) {
        falhas++;
        printf("The volume cannot be mounted read-write (ntfs-3g.probe = %d).\n", codigo);
        mostrar("ntfs-3g.probe", saida);
    }
    /* 2) if the reason is the journal, could the repair replay it? (-n writes nothing). Only makes sense
     * when the probe said 14/15: with a wiped-out journal ("wiped out", normal after formatting)
     * ntfsrecover -n exits with 1 even though everything is fine. */
    if (s == SUJEIRA_JOURNAL || s == SUJEIRA_CACHE_WINDOWS) {
        int r = recuperar_journal(dispositivo, true, saida, sizeof(saida));
        printf("Windows journal: %s\n", r == 0 ? "can be replayed (Repair)"
                                                  : "cannot be replayed without losing data");
        mostrar("ntfsrecover -n", saida);
    } else if (s == SUJEIRA_HIBERNADO) {
        printf("Windows is hibernated on this disk (hiberfil.sys).\n");
    }
    /* 3) structure: boot, $MFT, $MFTMirr, $UpCase (-n: writes nothing) */
    char *fix[] = { NTFSFIX, "-n", (char *)dispositivo, NULL };
    int r = executar(fix, saida, sizeof(saida));
    registro("verificar %s: ntfsfix -n = %d", dispositivo, r);
    if (r != 0) {
        falhas++;
        printf("ntfsfix -n found problems (code %d).\n", r);
        mostrar("ntfsfix -n", saida);
    }
    if (falhas == 0) printf("The NTFS volume looks healthy.\n");
    return falhas == 0 ? 0 : SAIDA_VERIFICACAO_FALHOU;
}

static int reparar(const char *dispositivo)
{
    char saida[4096];
    int codigo = 0;

    sujeira_t s = recuperar_classificar(dispositivo, &codigo, saida, sizeof(saida));
    registro("reparar %s: probe = %d", dispositivo, codigo);
    if (s == SUJEIRA_HIBERNADO) {
        /* ntfsfix would zero the journal of a hibernated Windows and the volume would be corrupted on wake */
        printf("Windows is hibernated on this disk. Nothing was changed: turn Windows on and shut it down completely.\n");
        return SAIDA_VERIFICACAO_FALHOU;
    }
    if (s == SUJEIRA_JOURNAL || s == SUJEIRA_CACHE_WINDOWS) {
        /* 1) replays what Windows committed and did not write. If it fails, stop: ntfsfix zeroes the journal
         * ($LogFile) and would throw those transactions away. */
        int r = recuperar_journal(dispositivo, false, saida, sizeof(saida));
        mostrar("ntfsrecover", saida);
        if (r != 0) {
            printf("Could not replay the Windows journal. Nothing was changed. Connect the disk to a Windows PC "
                   "and run \"chkdsk /f\".\n");
            return SAIDA_VERIFICACAO_FALHOU;
        }
        printf("Windows journal replayed.\n");
    }
    /* 2) structure, only if needed: ntfsfix -n exits with 1 when it finds an error ("error present and not fixed",
     * ntfsfix.c). Like the -a ("Repair volume only if needed") of Tuxera's ntfsck (REA, tux_ntfsck): on a healthy
     * volume, ntfsfix would only leave the "dirty" mark and Windows would run chkdsk for nothing (seen on 18/10/2026,
     * Volume Flags 0x0001 DIRTY after repairing a clean disk). */
    char *teste[] = { NTFSFIX, "-n", (char *)dispositivo, NULL };
    int r = executar(teste, saida, sizeof(saida));
    registro("reparar %s: ntfsfix -n = %d", dispositivo, r);
    if (r == 0) {
        printf("No structure problems found; nothing to repair.\n");
        return 0;
    }
    /* Without -d: ntfsfix leaves the volume marked for Windows chkdsk to check on next use; clearing that
     * indicator would hide the problem. */
    char *fix[] = { NTFSFIX, (char *)dispositivo, NULL };
    r = executar(fix, saida, sizeof(saida));
    registro("reparar %s: ntfsfix = %d", dispositivo, r);
    mostrar("ntfsfix", saida);
    return r == 0 ? 0 : SAIDA_VERIFICACAO_FALHOU;
}

int utilitario_verificar_reparar(char operacao, int argc, char *argv[])
{
    if (operacao == 'q') {
        /* Tuxera returns 0 without checking anything (_op_quick_verify). Here, at most, it checks for hibernation. */
        registro("quick verify: ok (no check, like Tuxera)");
        return 0;
    }
    const char *arg = achar_disco(argc, argv);
    if (!arg) {
        fprintf(stderr, "usage: %s%s <disk>\n", NOME ".util ", operacao == 'v' ? "-v" : "-r");
        return RESPOSTA_INVALIDO;
    }
    char dispositivo[128];
    dispositivo_de(arg, dispositivo, sizeof(dispositivo));
    return operacao == 'v' ? verificar(dispositivo) : reparar(dispositivo);
}

/* newfs_ntfsoficial [-v label] <disk>  ->  mkntfs -f [-L label] <disk>  (without -F, like Tuxera) */
int utilitario_formatar(int argc, char *argv[])
{
    const char *rotulo = NULL, *arg = NULL;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "-v") == 0 && i + 1 < argc) rotulo = argv[++i];
        else if (i == argc - 1) arg = argv[i];                  /* the last argument is the disk */
        else registro("format: option ignored \"%s\"", argv[i]);
    }
    if (!arg || arg[0] == '-') {
        fprintf(stderr, "usage: newfs_" NOME " [-v <label>] <disk>\n");
        return RESPOSTA_INVALIDO;
    }
    char dispositivo[128];
    dispositivo_de(arg, dispositivo, sizeof(dispositivo));

    printf("Creating NTFS file system on %s...\n", dispositivo);
    char saida[4096];
    char *com_rotulo[] = { MKNTFS, "-f", "-L", (char *)rotulo, dispositivo, NULL };
    char *sem_rotulo[] = { MKNTFS, "-f", dispositivo, NULL };
    int r = executar(rotulo ? com_rotulo : sem_rotulo, saida, sizeof(saida));
    registro("format %s%s%s: mkntfs = %d", dispositivo, rotulo ? " label " : "", rotulo ? rotulo : "", r);
    if (r == 0) {
        printf("File system created.\n");
    } else {
        printf("Could not create NTFS file system!\n");
        fprintf(stderr, "%s", saida);
    }
    return r < 0 ? 1 : r;
}
