/*
 * Runs a helper program (driver, ntfs-3g.probe, ntfsls...) and returns the exit code.
 *
 * The output goes to a temporary file, not to a pipe: the driver leaves a background process
 * (the FUSE daemon) that inherits the output. With a pipe, the reader would wait for that process to finish, that is,
 * until unmount. tuxera_ntfs_wait does not capture the driver's output either: it does fork + execvp and inherits the
 * descriptors (REA, docs/design/REFERENCIA_TUXERA.md section 12).
 *
 * executar_so_stdout: stderr goes to /dev/null. For callers that use the output as data (ntfslabel's label),
 * not as a message: tuxera_ntfs.util does detection with 2>/dev/null and only merges stderr (2>&1) when
 * it runs again for the log (REA, _ainvoke_external).
 */
#include "comum.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

static int rodar(char *const argv[], char *saida, size_t tamanho, int segundos, bool com_stderr);

int executar(char *const argv[], char *saida, size_t tamanho)
{
    return rodar(argv, saida, tamanho, 0, true);
}

int executar_limite(char *const argv[], char *saida, size_t tamanho, int segundos)
{
    return rodar(argv, saida, tamanho, segundos, true);
}

int executar_so_stdout(char *const argv[], char *saida, size_t tamanho)
{
    return rodar(argv, saida, tamanho, 0, false);
}

static int rodar(char *const argv[], char *saida, size_t tamanho, int segundos, bool com_stderr)
{
    char modelo[] = "/tmp/" NOME ".XXXXXX";
    int fd_saida = -1;
    posix_spawn_file_actions_t acoes;
    posix_spawn_file_actions_init(&acoes);
    posix_spawn_file_actions_addopen(&acoes, STDIN_FILENO, "/dev/null", O_RDONLY, 0);

    if (saida && tamanho > 0) {
        saida[0] = '\0';
        fd_saida = mkstemp(modelo);
        if (fd_saida < 0) return -1;
        unlink(modelo);                      /* disappears on its own once nobody uses it */
        posix_spawn_file_actions_adddup2(&acoes, fd_saida, STDOUT_FILENO);
        if (com_stderr) {
            posix_spawn_file_actions_adddup2(&acoes, fd_saida, STDERR_FILENO);
        } else {
            posix_spawn_file_actions_addopen(&acoes, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
        }
    } else {
        posix_spawn_file_actions_addopen(&acoes, STDOUT_FILENO, "/dev/null", O_WRONLY, 0);
        posix_spawn_file_actions_addopen(&acoes, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
    }

    pid_t pid;
    int r = posix_spawn(&pid, argv[0], &acoes, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&acoes);
    if (r != 0) {
        if (fd_saida >= 0) close(fd_saida);
        registro_erro("could not run %s: %s", argv[0], strerror(r));
        return -1;
    }

    int estado;
    if (segundos > 0) {
        /* with a time limit: check every 50 ms and kill the program if it exceeds the limit */
        int esperado_ms = 0;
        pid_t quem;
        while ((quem = waitpid(pid, &estado, WNOHANG)) == 0) {
            if (esperado_ms >= segundos * 1000) {
                registro_erro("%s exceeded %d s, terminating", argv[0], segundos);
                kill(pid, SIGKILL);
                waitpid(pid, &estado, 0);
                if (fd_saida >= 0) close(fd_saida);
                return -1;
            }
            usleep(50000);
            esperado_ms += 50;
        }
        if (quem < 0) {
            if (fd_saida >= 0) close(fd_saida);
            return -1;
        }
    } else {
        while (waitpid(pid, &estado, 0) < 0) {
            if (errno != EINTR) {
                if (fd_saida >= 0) close(fd_saida);
                return -1;
            }
        }
    }

    if (fd_saida >= 0) {
        ssize_t n = pread(fd_saida, saida, tamanho - 1, 0);
        saida[n > 0 ? n : 0] = '\0';
        close(fd_saida);
    }
    return WIFEXITED(estado) ? WEXITSTATUS(estado) : -1;
}
