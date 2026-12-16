/* core/slc_gkx_ctx.cpp – Kontext: Fehler, Warnungen, Benutzerabbruch (SimLev core)
 * Verfahren:  Statuscode und Text im Kontext statt longjmp; Warnungen werden gesammelt (gleiche
 *             Texte nur einmal, höchstens SL_WARN_MAX) und vom Host nach dem Aufruf ausgegeben;
 *             der Abbruch wird über einen Rückruf des Hosts erfragt.
 * Quellen:    ISO/IEC 9899:1999 (C99), 7.15 (stdarg.h), 7.19.6.12 (vsnprintf), 7.20.3 (malloc).
 * Konstanten: keine.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: –
 */
#include "slc_gkx_internal.h"

#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

void sl_ctx_init(sl_ctx *cx)
{
    memset(cx, 0, sizeof *cx);
    cx->interrupted = NULL;
    cx->host = NULL;
}

sl_ctx *sl_ctx_alloc(void)
{
    sl_ctx *cx = (sl_ctx *) malloc(sizeof *cx);
    if (cx) sl_ctx_init(cx);
    return cx;
}

void sl_ctx_free(sl_ctx *cx) { free(cx); }

void sl_ctx_set_interrupt(sl_ctx *cx, int (*f)(void *host), void *host)
{
    if (cx == NULL) return;
    cx->interrupted = f;
    cx->host = host;
}

const char *sl_ctx_msg(const sl_ctx *cx) { return cx->msg; }
int sl_ctx_nwarn(const sl_ctx *cx) { return cx->n_warn; }

const char *sl_ctx_warn(const sl_ctx *cx, int i)
{
    return (i >= 0 && i < cx->n_warn) ? cx->warn[i] : "";
}

const char *sl_version(void) { return SLC_VERSION; }

int sl_fail(sl_ctx *cx, int code, const char *fmt, ...)
{
    SlcCNum cnum_;   /* Zahlen im Meldungstext mit Dezimalpunkt (seit 1.7.0) */
    va_list ap;
    va_start(ap, fmt);
    if (vsnprintf(cx->msg, SL_MSG_LEN, fmt, ap) < 0) cx->msg[0] = '\0';
    va_end(ap);
    cx->status = code;
    return code;
}

void sl_warn(sl_ctx *cx, const char *fmt, ...)
{
    SlcCNum cnum_;   /* Zahlen im Meldungstext mit Dezimalpunkt (seit 1.7.0) */
    char buf[SL_WARN_LEN];
    int i;
    va_list ap;
    va_start(ap, fmt);
    if (vsnprintf(buf, SL_WARN_LEN, fmt, ap) < 0) buf[0] = '\0';
    va_end(ap);
    for (i = 0; i < cx->n_warn; i++)
        if (strcmp(cx->warn[i], buf) == 0) return;
    if (cx->n_warn < SL_WARN_MAX) {
        const size_t len = strlen(buf) + 1;
        memcpy(cx->warn[cx->n_warn], buf, len);
        cx->n_warn++;
    }
}

int sl_interrupted(sl_ctx *cx)
{
    if (cx == NULL || cx->interrupted == NULL) return 0;
    if (cx->interrupted(cx->host)) {
        sl_fail(cx, SL_EINTR, "Benutzerabbruch");
        return 1;
    }
    return 0;
}

/* Auslass (Kernvertrag Regel 6): ein Durchgang, Vergleich der Bitmuster über memcpy (kein Lesen als double nötig) */
int64_t sl_na_auslass(double *x, int64_t n)
{
    int64_t i, k = 0;
    const uint64_t na = SL_NA_BITS;
    for (i = 0; i < n; i++) {
        if (x[i] != x[i]) {
            uint64_t u;
            memcpy(&u, x + i, sizeof u);
            if (u != na) {
                memcpy(x + i, &na, sizeof na);
                k++;
            }
        }
    }
    return k;
}

int sl_na_auslass_noetig(const double *x, int64_t n)
{
    int64_t i;
    for (i = 0; i < n; i++) {
        if (x[i] != x[i]) {
            uint64_t u;
            memcpy(&u, x + i, sizeof u);
            if (u != SL_NA_BITS) return 1;
        }
    }
    return 0;
}
