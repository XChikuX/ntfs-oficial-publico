# Replaces libgcrypt's AM_PATH_LIBGCRYPT macro, which NTFS-3G's configure.ac calls.
# NTFS Oficial builds without the cryptography part (--disable-crypto), so the macro
# only runs the third argument ("libgcrypt not found") and does not require libgcrypt to be installed.
AC_DEFUN([AM_PATH_LIBGCRYPT], [
    LIBGCRYPT_CFLAGS=""
    LIBGCRYPT_LIBS=""
    AC_SUBST([LIBGCRYPT_CFLAGS])
    AC_SUBST([LIBGCRYPT_LIBS])
    $3
])
