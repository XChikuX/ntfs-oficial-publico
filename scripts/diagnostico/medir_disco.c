/*
 * Sequential and random read/write benchmark, in the style of CrystalDiskMark: 1 MiB sequential with 8 and 1
 * requests in flight, and 4 KiB random with 32 and 1 requests in flight, each as read and as write.
 *
 *   medir_disco [-s MiB] [-t seconds] [-n runs] [-k] <test file>
 *     -s  test file size (default 1024 MiB)
 *     -t  length of each run (default 5 s)
 *     -n  runs per test; the best one is reported (default 3)
 *     -k  keep the test file at the end (default: delete it)
 *
 * How it works:
 * - The test file is written first with random data (incompressible), then fsync.
 * - "Qn" here means n threads, each with one synchronous pread/pwrite in flight, all on the same descriptor.
 *   CrystalDiskMark uses asynchronous I/O instead; for a FUSE file system what matters is how many requests reach the
 *   driver at the same time, which is the same with either method.
 * - The page cache is bypassed with F_NOCACHE (macOS), so reads come from the file system, not from memory, and the
 *   volume does not need to be remounted between steps. Buffers are page-aligned.
 * - Sequential with n threads: one shared block counter, so the threads together walk the file in order (wrapping at
 *   the end). Random: each thread draws block-aligned offsets over the whole file (xorshift64).
 * - Each run lasts -t seconds; write runs end with fsync, inside the measured time.
 * - MB/s are decimal (1 MB = 1,000,000 bytes). Latency is the average time per request (time x threads / requests).
 *
 * Created on 10/12/2026 (docs/modulos/desempenho.md). Called by scripts/medir-disco.sh.
 */
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define KIB 1024LL
#define MIB (1024LL * 1024LL)
#define MAX_FILAS 32

typedef struct {
    const char *nome;
    long long bloco;
    int filas;
    int aleatorio;
} teste_t;

static const teste_t TESTES[] = {
    { "SEQ1M Q8", MIB, 8, 0 },
    { "SEQ1M Q1", MIB, 1, 0 },
    { "RND4K Q32", 4 * KIB, 32, 1 },
    { "RND4K Q1", 4 * KIB, 1, 1 },
};
#define N_TESTES ((int)(sizeof(TESTES) / sizeof(TESTES[0])))

static int fd = -1;
static long long tamanho;              /* bytes */
static const teste_t *atual;
static int escrever;
static atomic_int largar, parar;
static atomic_llong proximo_bloco;     /* sequential: next block for any thread */
static atomic_int erro;                /* first errno seen by a thread */

typedef struct {
    pthread_t fio;
    uint64_t semente;
    unsigned char *buf;
    long long pedidos;
} trabalhador_t;

static double agora(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

static uint64_t xorshift(uint64_t *s)
{
    uint64_t x = *s;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    return *s = x;
}

static void encher(unsigned char *buf, long long n, uint64_t *s)
{
    for (long long i = 0; i + 8 <= n; i += 8) {
        uint64_t v = xorshift(s);
        memcpy(buf + i, &v, 8);
    }
}

static void *trabalhar(void *arg)
{
    trabalhador_t *t = arg;
    long long bloco = atual->bloco, blocos = tamanho / bloco;

    while (!atomic_load(&largar))
        ;
    while (!atomic_load(&parar)) {
        long long n = atual->aleatorio ? (long long)(xorshift(&t->semente) % (uint64_t)blocos)
                                       : atomic_fetch_add(&proximo_bloco, 1) % blocos;
        off_t pos = (off_t)n * bloco;
        long long feito = 0;
        ssize_t r = 0;
        /* a file system may transfer less than asked (e.g. NFS): continue from where it stopped */
        while (feito < bloco) {
            r = escrever ? pwrite(fd, t->buf + feito, (size_t)(bloco - feito), pos + feito)
                         : pread(fd, t->buf + feito, (size_t)(bloco - feito), pos + feito);
            if (r <= 0)
                break;
            feito += r;
        }
        if (feito < bloco) {
            int esperado = 0, e = (r < 0) ? errno : EIO;
            if (atomic_compare_exchange_strong(&erro, &esperado, e)) {
                struct stat st;
                fprintf(stderr, "%s at offset %lld: %s (%lld of %lld bytes done)", escrever ? "pwrite" : "pread",
                        (long long)pos, r < 0 ? strerror(e) : "unexpected end of file", feito, bloco);
                if (fstat(fd, &st) == 0)
                    fprintf(stderr, "; the file now reports %lld bytes, %lld were written",
                            (long long)st.st_size, tamanho);
                fprintf(stderr, "\n");
            }
            atomic_store(&parar, 1);
            break;
        }
        t->pedidos++;
    }
    return NULL;
}

/* One run: returns bytes per second, and the requests and the elapsed time through the pointers. */
static double rodar(trabalhador_t *ts, double segundos, long long *pedidos, double *duracao)
{
    struct timespec espera = { (time_t)segundos, (long)((segundos - (time_t)segundos) * 1e9) };
    double t0, t1;

    atomic_store(&largar, 0);
    atomic_store(&parar, 0);
    atomic_store(&proximo_bloco, 0);
    for (int i = 0; i < atual->filas; i++) {
        ts[i].pedidos = 0;
        if (pthread_create(&ts[i].fio, NULL, trabalhar, &ts[i]) != 0) {
            perror("pthread_create");
            exit(1);
        }
    }
    t0 = agora();
    atomic_store(&largar, 1);
    nanosleep(&espera, NULL);
    atomic_store(&parar, 1);
    *pedidos = 0;
    for (int i = 0; i < atual->filas; i++) {
        pthread_join(ts[i].fio, NULL);
        *pedidos += ts[i].pedidos;
    }
    if (escrever && fsync(fd) != 0) {
        int esperado = 0;
        atomic_compare_exchange_strong(&erro, &esperado, errno);
    }
    t1 = agora();
    *duracao = t1 - t0;
    return (double)(*pedidos) * atual->bloco / *duracao;
}

static int preparar(const char *caminho)
{
    unsigned char *buf;
    uint64_t s = 0x9e3779b97f4a7c15ULL ^ (uint64_t)time(NULL);
    double t0 = agora();

    fd = open(caminho, O_RDWR | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        fprintf(stderr, "%s: %s\n", caminho, strerror(errno));
        return -1;
    }
    if (fcntl(fd, F_NOCACHE, 1) != 0) {
        fprintf(stderr, "F_NOCACHE: %s\n", strerror(errno));
        return -1;
    }
    if (posix_memalign((void **)&buf, 4096, MIB) != 0)
        return -1;
    for (long long pos = 0; pos < tamanho; pos += MIB) {
        encher(buf, MIB, &s);
        for (long long feito = 0; feito < MIB;) {
            ssize_t r = pwrite(fd, buf + feito, (size_t)(MIB - feito), pos + feito);
            if (r <= 0) {
                fprintf(stderr, "writing the test file at offset %lld: %s\n", pos + feito,
                        r < 0 ? strerror(errno) : "nothing written");
                free(buf);
                return -1;
            }
            feito += r;
        }
    }
    if (fsync(fd) != 0) {
        fprintf(stderr, "fsync: %s\n", strerror(errno));
        free(buf);
        return -1;
    }
    free(buf);
    printf("Test file: %lld MiB of random data written in %.1f s\n", tamanho / MIB, agora() - t0);
    return 0;
}

int main(int argc, char **argv)
{
    long long mib = 1024;
    double segundos = 5;
    int rodadas = 3, manter = 0, c, falhou = 0;
    trabalhador_t ts[MAX_FILAS];
    double melhor[N_TESTES][2], lat[N_TESTES][2], iops[N_TESTES][2];

    while ((c = getopt(argc, argv, "s:t:n:k")) != -1) {
        switch (c) {
        case 's': mib = atoll(optarg); break;
        case 't': segundos = atof(optarg); break;
        case 'n': rodadas = atoi(optarg); break;
        case 'k': manter = 1; break;
        default: goto uso;
        }
    }
    if (optind != argc - 1 || mib < 8 || segundos <= 0 || rodadas < 1)
        goto uso;
    tamanho = mib * MIB;
    if (preparar(argv[optind]) != 0) {
        if (fd >= 0 && !manter)
            unlink(argv[optind]);
        return 1;
    }

    for (int i = 0; i < MAX_FILAS; i++) {
        ts[i].semente = 0x2545f4914f6cdd1dULL * (uint64_t)(i + 1) ^ (uint64_t)time(NULL);
        if (posix_memalign((void **)&ts[i].buf, 4096, MIB) != 0)
            return 1;
        encher(ts[i].buf, MIB, &ts[i].semente);
    }

    printf("Each test: best of %d run(s) of %.0f s. Qn = n threads with one request each. MB/s = 1,000,000 bytes/s.\n",
           rodadas, segundos);
    /* reads first, on the file as written; then writes */
    for (escrever = 0; escrever <= 1 && !falhou; escrever++) {
        for (int k = 0; k < N_TESTES && !falhou; k++) {
            atual = &TESTES[k];
            melhor[k][escrever] = -1;
            for (int r = 0; r < rodadas; r++) {
                long long pedidos;
                double duracao, bps = rodar(ts, segundos, &pedidos, &duracao);
                if (atomic_load(&erro)) {
                    fprintf(stderr, "%s %s: %s\n", atual->nome, escrever ? "write" : "read",
                            strerror(atomic_load(&erro)));
                    falhou = 1;
                    break;
                }
                if (bps > melhor[k][escrever]) {
                    melhor[k][escrever] = bps;
                    iops[k][escrever] = pedidos / duracao;
                    lat[k][escrever] = pedidos ? duracao * atual->filas / pedidos * 1e6 : 0;
                }
            }
            if (!falhou)
                printf("  %-9s %-5s %9.2f MB/s %10.0f IOPS %10.0f us\n", atual->nome, escrever ? "write" : "read",
                       melhor[k][escrever] / 1e6, iops[k][escrever], lat[k][escrever]);
            fflush(stdout);
        }
    }

    if (!falhou) {
        printf("\n  %-9s %12s %12s\n", "", "Read MB/s", "Write MB/s");
        for (int k = 0; k < N_TESTES; k++)
            printf("  %-9s %12.2f %12.2f\n", TESTES[k].nome, melhor[k][0] / 1e6, melhor[k][1] / 1e6);
    }
    close(fd);
    if (!manter)
        unlink(argv[optind]);
    return falhou;

uso:
    fprintf(stderr, "usage: %s [-s MiB (>= 8)] [-t seconds] [-n runs] [-k] <test file>\n", argv[0]);
    return 2;
}
