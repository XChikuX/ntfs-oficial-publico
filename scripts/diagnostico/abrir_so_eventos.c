/*
 * Opens files with neither read nor write, like smbd (macOS file sharing) opens NTFS disks
 * when another Mac accesses them over the network. smbd opens with O_EVTONLY | O_SYMLINK and has the entitlement for the policy
 * IOPOL_VFS_DISALLOW_RW_FOR_O_EVTONLY, which makes the kernel drop FREAD and FWRITE (open1, vfs_syscalls.c): VNOP_OPEN
 * reaches the kext with 0x208000. A program of ours cannot turn that policy on (setiopolicy_np gives EPERM without the
 * entitlement, kern_resource.c), so we add O_EXEC: the kernel's FFLAGS does not set FREAD when there is O_EXEC, and
 * VNOP_OPEN arrives with 0x40208000, which lands in the same kext branch (fuse_filehandle_xlate_from_fflags).
 *
 * With kext 0.1.1 this is a panic ("What kind of a flag is this"): only run it with kext 0.1.2 or newer loaded.
 * It is called by scripts/testar-abrir-so-eventos.sh, which checks the version first.
 *
 * For each path, REPETICOES times: opens, checks that read() gives EBADF (proof that it arrived without FREAD, that is, that the
 * test went through the panic path), fstat and close. Then, if it is a file, opens normally and reads, to see that the read
 * fufh is still good (open and close land on the same fufh). A folder uses O_SEARCH (the O_EXEC of folders).
 * With -i in front, it only shows the result and exits with 0 (used on the symbolic link, where the driver may refuse the open).
 *
 * Created on 20/10/2026 (docs/correcoes/2026-10-20_panic-ao-compartilhar-por-smb.md).
 */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define REPETICOES 100

static int conferir(const char *caminho)
{
    struct stat st;

    if (lstat(caminho, &st) != 0) {
        printf("FALHA %s: lstat: %s\n", caminho, strerror(errno));
        return 1;
    }
    int modo = O_EVTONLY | O_SYMLINK | (S_ISDIR(st.st_mode) ? O_SEARCH : O_EXEC);

    for (int i = 0; i < REPETICOES; i++) {
        int fd = open(caminho, modo);
        if (fd < 0) {
            printf("FAIL %s: open(0x%x) on attempt %d: %s\n", caminho, modo, i + 1, strerror(errno));
            return 1;
        }
        char b[16];
        ssize_t n = read(fd, b, sizeof b);
        int erro_leitura = errno;
        int st_ok = fstat(fd, &st) == 0;
        close(fd);
        if (n >= 0 || erro_leitura != EBADF) {
            printf("FAIL %s: read() should give EBADF (opened without FREAD) and gave %zd/%s: the test did not go through the path "
                   "of smbd\n", caminho, n, n >= 0 ? "ok" : strerror(erro_leitura));
            return 1;
        }
        if (!st_ok) {
            printf("FALHA %s: fstat: %s\n", caminho, strerror(errno));
            return 1;
        }
    }

    if (S_ISREG(st.st_mode)) {
        char b[64] = {0};
        int fd = open(caminho, O_RDONLY);
        ssize_t n = fd < 0 ? -1 : read(fd, b, sizeof b - 1);
        if (fd >= 0) {
            close(fd);
        }
        if (n <= 0) {
            printf("FAIL %s: normal read afterwards: %s\n", caminho, n < 0 ? strerror(errno) : "empty");
            return 1;
        }
    }
    printf("ok    %s: %d opens 0x%x with neither read nor write\n", caminho, REPETICOES, modo);
    return 0;
}

int main(int argc, char **argv)
{
    int informativo = argc > 1 && strcmp(argv[1], "-i") == 0;
    int primeiro = informativo ? 2 : 1;

    if (argc <= primeiro) {
        fprintf(stderr, "uso: %s [-i] <caminho>...\n", argv[0]);
        return 2;
    }
    int falhas = 0;
    for (int i = primeiro; i < argc; i++) {
        falhas += conferir(argv[i]);
    }
    return informativo ? 0 : (falhas != 0);
}
