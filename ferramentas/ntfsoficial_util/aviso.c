/*
 * Notice for the user (CFUserNotification, the same facility as tuxera_ntfs_confirm_mount).
 * Does not wait for an answer: mounting goes on (for example, read-only) and the notice explains why.
 */
#include "comum.h"

#include <CoreFoundation/CoreFoundation.h>

void aviso_mostrar(const char *titulo, const char *mensagem)
{
    CFStringRef t = CFStringCreateWithCString(NULL, titulo, kCFStringEncodingUTF8);
    CFStringRef m = CFStringCreateWithCString(NULL, mensagem, kCFStringEncodingUTF8);
    if (t && m) {
        CFUserNotificationDisplayNotice(0, kCFUserNotificationCautionAlertLevel, NULL, NULL, NULL,
                                        t, m, CFSTR("OK"));
    }
    if (t) CFRelease(t);
    if (m) CFRelease(m);
}
