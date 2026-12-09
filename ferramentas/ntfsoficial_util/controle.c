/*
 * Control files at the root of the NTFS disk itself, read without mounting (ntfsls -f <disk> --path <file>).
 * Same idea as Tuxera (/.Tuxera-NTFS/...); Tuxera's are also honored, for people who already created them.
 */
#include "comum.h"

#include <stdio.h>
#include <string.h>

static bool existe_no_disco(const char *dispositivo, const char *caminho)
{
    char saida[512];
    char *argv[] = { NTFSLS, "-f", (char *)dispositivo, "--path", (char *)caminho, NULL };
    int r = executar(argv, saida, sizeof(saida));
    return r == 0;
}

static bool qualquer(const char *dispositivo, const char *arquivo)
{
    char nosso[256], tuxera[256];
    snprintf(nosso, sizeof(nosso), "/.NTFS-Oficial/%s", arquivo);
    snprintf(tuxera, sizeof(tuxera), "/.Tuxera-NTFS/%s", arquivo);
    return existe_no_disco(dispositivo, nosso) || existe_no_disco(dispositivo, tuxera);
}

void controle_ler(const char *dispositivo, controle_t *c)
{
    c->desligar_driver  = qualquer(dispositivo, "disable-driver");
    c->sem_normalizacao = qualquer(dispositivo, "disable-normalization");
    c->sem_cache        = qualquer(dispositivo, "disable-caching");
    if (c->desligar_driver)  registro("control: disable-driver found on %s", dispositivo);
    if (c->sem_normalizacao) registro("control: disable-normalization found on %s", dispositivo);
    if (c->sem_cache)        registro("control: disable-caching found on %s", dispositivo);
}
