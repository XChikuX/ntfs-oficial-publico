/*
 * Mounting: mount_ntfsoficial [-o options]... <device> <mount point>
 * (called by macOS with the package's FSMountExecutable, or by hand)
 *
 * Options passed to the driver, like Tuxera's _op_mount (REA):
 *   local, iosize (1 MiB), uid/gid 99 (each person sees the files as their own), nfconv per preference and
 *   control file, xattr mode (XattrMode), sfmconv/nosfmconv (EnableSFMConversions), ignore_case, volname.
 *
 * Dirty disk (probe 14/15): with EnableAutomaticRecovery (default 1, like Tuxera) it runs ntfsrecover, which
 * replays the Windows journal, and mounts read-write. The driver always gets `norecover`: NTFS-3G's `recover`
 * option only zeroes the journal (discards the transactions), so it is never used; after the replay the journal is
 * already clean (recuperar.c). If the replay fails, or it is the Windows cache (journal 2.0) or real hibernation:
 * mounts read-only and warns. Difference from Tuxera: no "force" window (which erases the hibernation) and no
 * automatic remove_hiberfile.
 */
#include "comum.h"

#include <libgen.h>
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/param.h>
#include <sys/stat.h>
#include <unistd.h>

#define MAX_OPCOES 4096

static void juntar(char *destino, const char *item)
{
    if (destino[0]) strlcat(destino, ",", MAX_OPCOES);
    strlcat(destino, item, MAX_OPCOES);
}

/* Splits the options macOS sends (-o a,b -o c) into: read-only? + the rest, passed on to FUSE. */
static void opcoes_do_sistema(const char *lista, char *repassar, bool *so_leitura)
{
    char copia[MAX_OPCOES];
    strlcpy(copia, lista, sizeof(copia));
    for (char *o = strtok(copia, ","); o; o = strtok(NULL, ",")) {
        if (strcmp(o, "rdonly") == 0 || strcmp(o, "ro") == 0) *so_leitura = true;
        else if (strcmp(o, "rw") == 0) *so_leitura = false;
        else juntar(repassar, o);
    }
}

/* Did the option (e.g. "uid=") come in macOS's options? */
static bool tem_opcao(const char *lista, const char *prefixo)
{
    char copia[MAX_OPCOES];
    strlcpy(copia, lista, sizeof(copia));
    for (char *o = strtok(copia, ","); o; o = strtok(NULL, ",")) {
        if (strncmp(o, prefixo, strlen(prefixo)) == 0) return true;
    }
    return false;
}

static void montar_opcoes(char *o, const preferencias_t *p, const controle_t *c, const char *ponto,
                          const char *sistema, bool so_leitura)
{
    char item[512];

    o[0] = '\0';
    juntar(o, "local");
    snprintf(item, sizeof(item), "iosize=%ld", p->iosize); juntar(o, item);
    /* Owner: 99 (DONO_DESCONHECIDO), unless macOS sends its own. Like Tuxera's _op_mount, which only passes
     * adaptiveuid/adaptivegid without uid=/gid= from the system (REA). It used to be the owner of /dev/console, which at boot
     * (before login) is root or _windowserver, and git refused repositories on those disks (19/10/2026). */
    if (!tem_opcao(sistema, "uid=")) {
        snprintf(item, sizeof(item), "uid=%d", DONO_DESCONHECIDO); juntar(o, item);
    }
    if (!tem_opcao(sistema, "gid=")) {
        snprintf(item, sizeof(item), "gid=%d", DONO_DESCONHECIDO); juntar(o, item);
    }
    if (geteuid() == 0) juntar(o, "allow_other");   /* mounted by the system: the person needs access */
    /* Names with : * ? " < > | and the like. Tuxera uses the SFM style (Services for Macintosh: writes U+F021... in
     * their place) and does NOT pass windows_names (REA); without SFM, windows_names refuses to create those names. */
    if (p->sfm) {
        juntar(o, "sfmconv");
    } else {
        juntar(o, "nosfmconv");
        juntar(o, "windows_names");
    }
    /* Case: like Windows, Tuxera and APFS, "Report.txt" and "report.txt" are the same file (case-insensitive, case-
     * preserving). ignore_case makes lookups ignore case; driver patch 0011 keeps the stored case in listings, makes
     * case-only renames safe and tells the kext (FUSE_CASE_INSENSITIVE), so pathconf(_PC_CASE_SENSITIVE) gives 0. */
    juntar(o, "ignore_case");
    juntar(o, (p->normalizacao && !c->sem_normalizacao) ? "nfconv" : "nonfconv");
    switch (p->modo_xattr) {
        case 0:  juntar(o, "streams_interface=none,noapplexattr,noappledouble"); break;
        case 1:  juntar(o, "streams_interface=none,auto_xattr"); break;
        default: juntar(o, "streams_interface=openxattr,native_xattr"); break;
    }
    juntar(o, "norecover");                         /* the replay is done earlier, by ntfsrecover (see above) */
    /* Without this the osxfuse kext mounts synchronously (fuse_vfsops.c: without FUSE_MOPT_NO_SYNCWRITES it sets
     * MNT_SYNCHRONOUS): every write waits for the disk, 21 MB/s on the USB SSD (17/10/2026). Tuxera's kext
     * also mounts SYNCHRONOUSLY: its asynchronous branch requires nosyncwrites, which no Tuxera program passes
     * (REA). Ours mounts asynchronously by choice, for performance (docs/modulos/desempenho.md). */
    if (p->cache && !c->sem_cache) juntar(o, "nosyncwrites");

    char copia[1024];
    strlcpy(copia, ponto, sizeof(copia));
    snprintf(item, sizeof(item), "volname=%s", basename(copia)); juntar(o, item);
    if (so_leitura) juntar(o, "ro");
    if (sistema[0]) juntar(o, sistema);
}

/* Waits for the volume to really appear at the mount point (the driver returns before FUSE finishes
 * mounting). tuxera_ntfs_wait does the same by waiting for the "...unotifications.mounted" notification; here the
 * confirmation is direct through statfs: type ntfsoficial at the mount point itself. */
static bool esperar_montado(const char *ponto, int segundos)
{
    char real[PATH_MAX];
    if (!realpath(ponto, real)) strlcpy(real, ponto, sizeof(real));
    for (int i = 0; i < segundos * 10; i++) {
        struct statfs s;
        if (statfs(real, &s) == 0 && strcmp(s.f_fstypename, NOME) == 0 && strcmp(s.f_mntonname, real) == 0) {
            return true;
        }
        usleep(100000);
    }
    return false;
}

/* Stores the reason for "read-only" for the NTFS Oficial app to show (contract:
 * ESTADO_DIR/<disk>.motivo with "hibernado", "cache-windows" or "sujo"; no file = mounted normally). */
#define ESTADO_DIR "/private/var/tmp/" NOME
static void gravar_motivo(const char *dispositivo, const char *motivo)
{
    char caminho[256];
    const char *bsd = strrchr(dispositivo, '/');
    bsd = bsd ? bsd + 1 : dispositivo;
    if (strncmp(bsd, "rdisk", 5) == 0) bsd++;            /* always by the block device name */
    mkdir(ESTADO_DIR, 01777);
    chmod(ESTADO_DIR, 01777);
    snprintf(caminho, sizeof(caminho), ESTADO_DIR "/%s.motivo", bsd);
    if (!motivo) { unlink(caminho); return; }
    FILE *f = fopen(caminho, "w");
    if (f) { fputs(motivo, f); fclose(f); chmod(caminho, 0644); }
}

/* Why the disk ended up read-only (changes the notice text and what the app reads from the .motivo file). */
typedef enum {
    MOTIVO_HIBERNADO,          /* Windows hibernated (hiberfil.sys; with Fast Startup, it is the Windows disk) */
    MOTIVO_CACHE_WINDOWS,      /* journal 2.0: Fast Startup on other disks (or disk pulled from Windows 8+) */
    MOTIVO_SUJO,               /* pending journal and automatic recovery is turned off */
    MOTIVO_RECUPERACAO_FALHOU  /* we tried to replay the journal and it did not work */
} motivo_t;

static const char *nome_do_motivo(motivo_t motivo)
{
    switch (motivo) {
        case MOTIVO_HIBERNADO: return "hibernado";
        case MOTIVO_CACHE_WINDOWS: return "cache-windows";
        default: return "sujo";
    }
}

/* From the output of the driver that fell back to read-only: "Windows is hibernated"/"Hibernated non-system partition"
 * (hiberfil.sys) or "Metadata kept in Windows cache" (journal 2.0, volume.c). The fallback warning says
 * "hibernation", which does not count. */
static motivo_t motivo_pela_saida(const char *saida, motivo_t sem_mensagem)
{
    if (strcasestr(saida, "hibernated")) return MOTIVO_HIBERNADO;
    if (strcasestr(saida, "Windows cache")) return MOTIVO_CACHE_WINDOWS;
    return sem_mensagem;
}

static void avisar_so_leitura(const char *ponto, motivo_t motivo)
{
    char copia[1024], msg[1024];
    strlcpy(copia, ponto, sizeof(copia));
    const char *formato;
    switch (motivo) {
        case MOTIVO_HIBERNADO:
            formato = "The disk \"%s\" has Windows hibernated (or \"Fast Startup\" turned on).\n\n"
                      "It was mounted read-only, to avoid losing data. To write: in Windows, turn off "
                      "Fast Startup and use Shut down (not Hibernate).";
            break;
        case MOTIVO_CACHE_WINDOWS:
            formato = "Windows was shut down with \"Fast Startup\" and left changes to the disk \"%s\" "
                      "stored in its cache.\n\n"
                      "It was mounted read-only, to avoid losing data. To write: in Windows, use Restart "
                      "(not Shut down) to come to the Mac, or turn off Fast Startup (Command Prompt as "
                      "administrador: powercfg /h off) e use Desligar.";
            break;
        case MOTIVO_RECUPERACAO_FALHOU:
            formato = "The disk \"%s\" was not disconnected properly last time and I could not recover the "
                      "pending Windows changes.\n\n"
                      "It was mounted read-only, to avoid making things worse. To write: connect it to a Windows PC and run "
                      "\"chkdsk /f\", or eject it safely before pulling the cable.";
            break;
        default:
            formato = "The disk \"%s\" was not disconnected properly last time.\n\n"
                      "It was mounted read-only, to avoid making things worse. To write: turn on automatic "
                      "recovery in the NTFS Oficial preferences, or connect it to a Windows PC and run \"chkdsk /f\".";
            break;
    }
    snprintf(msg, sizeof(msg), formato, basename(copia));
    aviso_mostrar("NTFS Oficial: mounted read-only", msg);
}

/* Before mounting read-write: is the disk dirty? If it is and automatic recovery is on,
 * it replays the journal. Returns true if it can mount read-write; false (and the reason) if it has to be read-only.
 * Tuxera does the replay inside the driver itself; here NTFS-3G refuses a dirty disk, so ntfsrecover runs
 * first (recuperar.c explains the codes). `recover` is never passed to the driver unless the replay succeeded. */
static bool preparar_gravacao(const char *dispositivo, const preferencias_t *p, motivo_t *motivo)
{
    char saida[1024];
    int codigo = 0;
    sujeira_t s = recuperar_classificar(dispositivo, &codigo, saida, sizeof(saida));
    if (s == SUJEIRA_NENHUMA) return true;       /* 0, or an error the driver itself will explain */

    registro("mount %s: probe = %d (%s)", dispositivo, codigo,
             s == SUJEIRA_HIBERNADO ? "hibernated" : s == SUJEIRA_JOURNAL ? "dirty journal" : "Windows cache");
    if (s == SUJEIRA_HIBERNADO) {
        *motivo = MOTIVO_HIBERNADO;              /* never touches the journal of a hibernated Windows */
        return false;
    }
    if (s == SUJEIRA_CACHE_WINDOWS) {
        /* ntfsrecover refuses 2.0 without -k ("Fast restart mode detected"), and -k would throw away the Windows
         * cache: it does not even try. Tuxera replays and writes; here it stays read-only (decision of 27/10/2026,
         * docs/planos/CONFERENCIA_TUXERA_INICIALIZACAO_RAPIDA_2026-10-27.md). */
        *motivo = MOTIVO_CACHE_WINDOWS;
        return false;
    }
    if (!p->recuperacao) {
        registro("mount %s: EnableAutomaticRecovery is off, read-only", dispositivo);
        *motivo = MOTIVO_SUJO;
        return false;
    }
    char rec[1024];
    int r = recuperar_journal(dispositivo, false, rec, sizeof(rec));
    if (r != 0) {
        registro_erro("mount %s: the journal replay failed (ntfsrecover = %d): %s", dispositivo, r, rec);
        *motivo = MOTIVO_RECUPERACAO_FALHOU;
        return false;
    }
    /* Check: the journal must have ended up clean, otherwise the driver would fall back to read-only again */
    if (recuperar_classificar(dispositivo, &codigo, saida, sizeof(saida)) != SUJEIRA_NENHUMA || codigo != 0) {
        registro_erro("mount %s: after the replay the probe still says %d: %s", dispositivo, codigo, saida);
        *motivo = MOTIVO_RECUPERACAO_FALHOU;
        return false;
    }
    registro("mount %s: Windows journal replayed, mounting read-write", dispositivo);
    return true;
}

/* NTFS-3G falls back to read-only on its own (and returns 0) when the disk is hibernated or dirty, writing
 * "Falling back to read-only" (seen on 17/10/2026). Detects it from the mounted volume. Now it is a safety
 * net: preparar_gravacao() already separates those cases before calling the driver. */
static bool caiu_para_so_leitura(const char *ponto)
{
    struct statfs s;
    return statfs(ponto, &s) == 0 && (s.f_flags & MNT_RDONLY);
}

static int rodar_driver(const char *dispositivo, const char *ponto, const char *opcoes, char *saida, size_t t)
{
    /* EnableRawDevices: /dev/diskN -> /dev/rdiskN (without macOS's block cache, which chops up writes:
     * 21 MB/s on a USB SSD). Tuxera does the same with aligned_io (REA); ours alignment is patch 0002 of the
     * driver, and patch 0005 keeps /dev/diskN as the volume source for the Finder. */
    char raw[128];
    preferencias_t p;
    preferencias_ler(&p);
    if (p.raw && strncmp(dispositivo, "/dev/disk", 9) == 0) {
        snprintf(raw, sizeof(raw), "/dev/r%s", dispositivo + 5);
        dispositivo = raw;
    }
    char *argv[] = { DRIVER, (char *)dispositivo, (char *)ponto, "-o", (char *)opcoes, NULL };
    registro("mount: %s %s %s -o %s", DRIVER, dispositivo, ponto, opcoes);
    return executar(argv, saida, t);
}

int montar(int argc, char *argv[])
{
    preferencias_t p;
    preferencias_ler(&p);

    char sistema[MAX_OPCOES] = "";
    bool so_leitura = false;
    const char *pos[2] = { NULL, NULL };
    int n = 0;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "-o") == 0 && i + 1 < argc) {
            opcoes_do_sistema(argv[++i], sistema, &so_leitura);
        } else if (strncmp(argv[i], "-o", 2) == 0 && argv[i][2]) {
            opcoes_do_sistema(argv[i] + 2, sistema, &so_leitura);
        } else if (argv[i][0] != '-' && n < 2) {
            pos[n++] = argv[i];
        }
    }
    if (n != 2) {
        fprintf(stderr, "usage: mount_" NOME " [-o options] <device> <mount point>\n");
        return 1;
    }
    const char *dispositivo = pos[0], *ponto = pos[1];

    controle_t c;
    controle_ler(dispositivo, &c);

    /* Dirty/hibernated disk: replays the journal if possible; otherwise the mount comes out read-only */
    motivo_t motivo = MOTIVO_SUJO;
    bool forcado_so_leitura = false;
    if (!so_leitura && !preparar_gravacao(dispositivo, &p, &motivo)) {
        so_leitura = true;
        forcado_so_leitura = true;
    }

    char opcoes[MAX_OPCOES], saida[4096];
    montar_opcoes(opcoes, &p, &c, ponto, sistema, so_leitura);
    int r = rodar_driver(dispositivo, ponto, opcoes, saida, sizeof(saida));

    if ((r == NTFS_HIBERNADO || r == NTFS_DESMONTAGEM_SUJA) && !so_leitura) {
        registro("mount %s: code %d, mounting read-only", dispositivo, r);
        motivo_t m = r == NTFS_HIBERNADO ? motivo_pela_saida(saida, MOTIVO_HIBERNADO) : MOTIVO_SUJO;
        montar_opcoes(opcoes, &p, &c, ponto, sistema, true);
        int r2 = rodar_driver(dispositivo, ponto, opcoes, saida, sizeof(saida));
        if (r2 == 0 && esperar_montado(ponto, ESPERA_MONTAGEM_SEGUNDOS)) {
            gravar_motivo(dispositivo, nome_do_motivo(m));
            avisar_so_leitura(ponto, m);
            return 0;
        }
        r = r2;
    }
    if (r != 0) {
        registro_erro("mount %s on %s failed (code %d): %s", dispositivo, ponto, r, saida);
        fprintf(stderr, "%s", saida);
        return r > 0 ? r : 1;
    }
    if (!esperar_montado(ponto, ESPERA_MONTAGEM_SEGUNDOS)) {
        registro_erro("mount %s on %s: the driver returned 0 but the volume did not appear in %d s. Output: %s",
                      dispositivo, ponto, ESPERA_MONTAGEM_SEGUNDOS, saida);
        fprintf(stderr, "%s", saida);
        return 1;
    }
    if (forcado_so_leitura) {
        registro("mount %s on %s: mounted read-only (%s)", dispositivo, ponto, nome_do_motivo(motivo));
        gravar_motivo(dispositivo, nome_do_motivo(motivo));
        avisar_so_leitura(ponto, motivo);
        return 0;
    }
    if (!so_leitura && caiu_para_so_leitura(ponto)) {
        motivo_t m = motivo_pela_saida(saida, MOTIVO_SUJO);
        registro("mount %s on %s: the driver fell back to read-only (%s)", dispositivo, ponto, nome_do_motivo(m));
        gravar_motivo(dispositivo, nome_do_motivo(m));
        avisar_so_leitura(ponto, m);
        return 0;
    }
    gravar_motivo(dispositivo, NULL);
    registro("mount %s on %s: ok (volume confirmed in statfs)", dispositivo, ponto);
    return 0;
}
