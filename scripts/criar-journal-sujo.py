#!/usr/bin/env python3
"""Leaves the $LogFile of a freshly formatted NTFS volume "dirty but recoverable", the way Windows leaves it when the
disk is pulled out: the two restart pages (RSTR) open (client_in_use_list = 0 and without the
RESTART_VOLUME_IS_CLEAN bit) and a checkpoint record (LOG_CHECKPOINT) that ntfsrecover can walk through.
Without real pending transactions (there is no way to generate Windows's here), the "replay" applies 1 action
(the checkpoint) and leaves the journal clean: it serves to prove the dirty -> ntfsrecover -> mounts read-write path.

Usage: criar-journal-sujo.py <device> <offset of the $LogFile in bytes> <size of the $LogFile in bytes> [2.0]
  2.0 = journal version 2.0 (metadata in the Fast Startup cache): ntfsrecover refuses without -k.
Layout (include/ntfs-3g/logfile.h): 4096-byte pages; blocks 0 and 1 = RSTR; 2 and 3 = temporary copies of the most
recent page; 4 onwards = records (RCRD); the last block is the "previous page" from the wrap-around of the circle.
It only touches fields in the 1st sector of each page, far from the sector fixup, and writes the sector protection (USA).
"""
import os
import struct
import sys

PAG = 4096
dispositivo, inicio, tamanho = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
major, minor = (2, 0) if "2.0" in sys.argv[4:] else (1, 1)

# Checkpoint LSN: sequence number 1 above the position bits; position = (offset in the log) / 8
bits_seq = 67 - tamanho.bit_length()                    # seq_number_bits that NTFS-3G checks
LSN = (1 << (64 - bits_seq)) | ((4 * PAG + 0x40) >> 3)  # record at 0x40 of block 4
TAM_REGISTRO = 0x30 + 0x68                              # header + data of a checkpoint
LSN_FIM = LSN + (TAM_REGISTRO >> 3)


def proteger(p, usa_ofs):
    """Sector protection (MST): usn at the end of each sector; the original bytes go to the USA."""
    struct.pack_into("<H", p, usa_ofs, 1)
    for i in range(PAG // 512):
        fim = (i + 1) * 512 - 2
        struct.pack_into("<2s", p, usa_ofs + 2 + 2 * i, bytes(p[fim:fim + 2]))
        struct.pack_into("<H", p, fim, 1)


def pagina_reinicio():
    p = bytearray(PAG)
    usa_ofs, ra_ofs = 0x30, 0x48
    p[0:4] = b"RSTR"
    struct.pack_into("<HHQIIHhh", p, 4, usa_ofs, 1 + PAG // 512, 0, PAG, PAG, ra_ofs, minor, major)
    # RESTART_AREA: current_lsn, clients, free_list, in_use_list = 0 (open), flags = 0 (no CLEAN), bits, ...
    struct.pack_into("<QHHHHIHHQIHHII", p, ra_ofs, LSN, 1, 0xffff, 0, 0, bits_seq, 0xd0, 0x30, tamanho,
                     0x68, 0x30, 0x40, 1, 0)
    c = ra_ofs + 0x30                                   # LOG_CLIENT_RECORD
    struct.pack_into("<QQHHH6xI", p, c, LSN, LSN, 0xffff, 0xffff, 0, 8)
    p[c + 0x28:c + 0x30] = "NTFS".encode("utf-16-le")
    proteger(p, usa_ofs)
    return bytes(p)


def pagina_registros(copia, cheia=False):
    """RCRD with a checkpoint at 0x40. copy = file_offset (blocks 2/3) or last_lsn (real block)."""
    p = bytearray(PAG)
    p[0:4] = b"RCRD"
    proximo = 0xff8 if cheia else 0x40 + TAM_REGISTRO
    struct.pack_into("<HHQIHHH6xQ", p, 4, 0x28, 1 + PAG // 512, copia, 1, 1, 1, proximo, LSN_FIM)
    if not cheia:
        # LOG_RECORD: this_lsn, previous, undo_next, data_len, client_id, type 2 (LOG_CHECKPOINT), transaction 0
        struct.pack_into("<QQQIHHIIH", p, 0x40, LSN, 0, 0, 0x68, 2, 2, 2, 0, 0)
    proteger(p, 0x28)
    return bytes(p)


fd = os.open(dispositivo, os.O_RDWR)
for n in (2, 3):
    os.pwrite(fd, pagina_registros(4 * PAG), inicio + n * PAG)
os.pwrite(fd, pagina_registros(LSN), inicio + 4 * PAG)
os.pwrite(fd, pagina_registros(0, cheia=True), inicio + (tamanho // PAG - 1) * PAG)   # previous page (wrap-around of the log)
for n in (0, 1):
    os.pwrite(fd, pagina_reinicio(), inicio + n * PAG)
os.close(fd)
