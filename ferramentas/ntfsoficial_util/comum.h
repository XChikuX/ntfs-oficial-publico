/*
 * NTFS Oficial — ntfsoficial.util / mount_ntfsoficial
 *
 * macOS (DiskArbitration) calls this program under two names:
 *   ntfsoficial.util -p <disk> <removable|fixed> <readonly|writable>   detection (probe)
 *   mount_ntfsoficial [-o options]... <device> <mount point>           mounting
 *   ntfsoficial.util -v|-q|-r|-y <device>                              Disk Utility (verify/repair)
 *   newfs_ntfsoficial [-v label] <device>                              format
 * Same design as tuxera_ntfs.util (analyzed with REA, docs/design/REFERENCIA_TUXERA.md).
 *
 * The names and paths arrive via -D at compile time (scripts/config.sh):
 *   NOME, IDENTIFICADOR, PACOTE_FS, PREFERENCIAS
 */
#ifndef NTFSOFICIAL_COMUM_H
#define NTFSOFICIAL_COMUM_H

#include <stdbool.h>
#include <stddef.h>

#ifndef NOME
#error "compile with -DNOME=... (see scripts/compilar-usuario.sh)"
#endif

#define SUPORTE              PACOTE_FS "/Contents/Resources/Support"
#define DRIVER               SUPORTE "/" NOME
#define PROBE_NTFS3G         SUPORTE "/ntfs-3g.probe"
#define NTFSLS               SUPORTE "/ntfsls"
#define NTFSLABEL            SUPORTE "/ntfslabel"
#define NTFSRECOVER          SUPORTE "/ntfsrecover"
#define NTFSFIX              SUPORTE "/ntfsfix"
#define MKNTFS               SUPORTE "/mkntfs"
#define LOAD_KEXT            SUPORTE "/load_" NOME

/* How long to wait for the volume to appear after the driver returns. tuxera_ntfs_wait waits 15 s (REA). */
#define ESPERA_MONTAGEM_SEGUNDOS  15
/* Limit for ntfsrecover: with an odd journal it can loop forever (seen with a test image),
 * and macOS would wait for the mount. Past that, the disk mounts read-only. */
#define LIMITE_RECUPERACAO_SEGUNDOS  60
/* Limit for load_ntfsoficial during detection: with the right kext already loaded it returns at once; with no kext,
 * KextManager can take a while (approval prompt). Past that, the disk is left to Apple's NTFS. */
#define LIMITE_LOAD_SEGUNDOS  30
/* Owner of the files when macOS does not send uid=/gid=: 99, the "unknown" one. The kernel shows 99 as whoever is
 * looking (xnu, kpi_vfs.c, vnode_attr_handle_uid_and_gid), so each person sees the files as their own, even with the
 * disk mounted before login. It is what Tuxera does with adaptiveuid/adaptivegid (REA). */
#define DONO_DESCONHECIDO  99

/* Replies to macOS (sys/loadable_fs.h); as an exit code they become 255, 254... */
#define RESPOSTA_RECONHECIDO      (-1)  /* FSUR_RECOGNIZED */
#define RESPOSTA_NAO_RECONHECIDO  (-2)  /* FSUR_UNRECOGNIZED */
#define RESPOSTA_IO_FALHOU        (-4)  /* FSUR_IO_FAIL */
#define RESPOSTA_INVALIDO         (-6)  /* FSUR_INVAL */

/* NTFS-3G codes (include/ntfs-3g/volume.h), the same ones Tuxera's driver returns */
#define NTFS_OK                 0
#define NTFS_CORROMPIDO         13
#define NTFS_HIBERNADO          14
#define NTFS_DESMONTAGEM_SUJA   15

/* Exit code for "failed" in verify/repair, the same as tuxera_ntfs.util returns (_op_verify: 8) */
#define SAIDA_VERIFICACAO_FALHOU  8

/* --- preferencias.c --- */
typedef struct {
    bool desligado;            /* DisableDriver: does not recognize any disk */
    bool normalizacao;         /* EnableNormalization: nomes Unicode NFD <-> NFC (nfconv) */
    bool recuperacao;          /* EnableAutomaticRecovery: reaplica o journal do Windows (ntfsrecover) antes de montar */
    bool sfm;                  /* EnableSFMConversions: names with : * ? " < > | stored as SFM characters (sfmconv) */
    bool cache;                /* EnableCaching: asynchronous writes with the macOS cache (nosyncwrites) */
    bool raw;                  /* EnableRawDevices: mount through /dev/rdiskN (faster; Tuxera's default) */
    int  modo_xattr;           /* XattrMode: 0 none, 1 auto_xattr, 2 native attributes (default) */
    long iosize;               /* IOSize: bytes per operation (Tuxera uses 1 MiB) */
    bool depurar;              /* LoggingLevel >= 2 */
} preferencias_t;

void preferencias_ler(preferencias_t *p);

/* --- controle.c: control files at the root of the disk itself --- */
typedef struct {
    bool desligar_driver;      /* /.NTFS-Oficial/disable-driver (ou o /.Tuxera-NTFS/ equivalente) */
    bool sem_normalizacao;     /* /.NTFS-Oficial/disable-normalization */
    bool sem_cache;            /* /.NTFS-Oficial/disable-caching */
} controle_t;

void controle_ler(const char *dispositivo, controle_t *c);

/* --- executar.c --- */
/* Runs a program (argv[0] = path), waits and returns the exit code (or -1).
 * If saida != NULL, stores up to tamanho-1 bytes of stdout+stderr. */
int executar(char *const argv[], char *saida, size_t tamanho);
/* Same, but kills the program if it exceeds "segundos" (0 = no limit) and returns -1. */
int executar_limite(char *const argv[], char *saida, size_t tamanho, int segundos);
/* Same as executar, but stores only stdout (stderr to /dev/null): for when the output is data, such as the label. */
int executar_so_stdout(char *const argv[], char *saida, size_t tamanho);

/* --- registro.c: unified macOS log (subsystem IDENTIFICADOR) --- */
void registro_iniciar(bool depurar);
void registro(const char *formato, ...) __attribute__((format(printf, 1, 2)));
void registro_erro(const char *formato, ...) __attribute__((format(printf, 1, 2)));

/* --- aviso.c: notice window for the user (does not block the mount) --- */
void aviso_mostrar(const char *titulo, const char *mensagem);

/* --- recuperar.c: dirty journal (Windows did not unmount properly) --- */
typedef enum {
    SUJEIRA_NENHUMA,           /* probe 0 (or another error that is not the journal's): nothing to recover */
    SUJEIRA_HIBERNADO,         /* hiberfil.sys de verdade: NUNCA mexer no journal */
    SUJEIRA_JOURNAL,           /* 15: committed transactions that Windows did not complete */
    SUJEIRA_CACHE_WINDOWS      /* 14 without hiberfil: journal 2.0, metadata in the Windows cache (Fast Startup) */
} sujeira_t;

/* Runs ntfs-3g.probe --readwrite and classifies. codigo and saida (optional) return the probe result. */
sujeira_t recuperar_classificar(const char *dispositivo, int *codigo, char *saida, size_t tamanho);
/* Runs ntfsrecover (journal replay; simular = true: -n, does not write). Returns the exit code
 * (0 = ok; -1 = did not run or timed out). */
int recuperar_journal(const char *dispositivo, bool simular, char *saida, size_t tamanho);

/* --- detectar.c / montar.c / utilitario.c --- */
int detectar(int argc, char *argv[]);
int montar(int argc, char *argv[]);
/* Disk Utility: operacao = 'v' verify, 'q' quick, 'r' repair. args = what came after the option. */
int utilitario_verificar_reparar(char operacao, int argc, char *argv[]);
int utilitario_formatar(int argc, char *argv[]);

#endif
