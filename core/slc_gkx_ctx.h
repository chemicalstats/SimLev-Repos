/* core/slc_gkx_ctx.h – Schnittstelle der C-Bibliothek slc (SimLev core): Kontext (Fehler, Warnungen, Abbruch),
 * Version und Fehlwerte
 *
 * Verfahren:  siehe die Kerndatei slc_gkx_ctx.cpp (Kontext, Meldungspuffer, Auslass der Fehlwerte); sie nennt ihre
 *             Quellen.
 * Quellen:    Literatur der Kerndatei.
 * Konstanten: keine.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: –
 *
 * Eingebunden von slc.h und von jeder Datei, die Kontext, Statuscodes oder Fehlwerte benutzt; die übrigen Köpfe
 * der Bibliothek binden ihn selbst ein. Regeln der Schnittstelle (Status, Warnungen, Fehlwerte): slc.h.
 */
#ifndef SLC_GKX_CTX_H
#define SLC_GKX_CTX_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>

/* C++ (seit 1.6.0): Die Funktionen von slc werfen nie (C-Regeln, kein longjmp). SL_NOTHROW sagt das dem
 * Übersetzer; ohne die Angabe legt g++ an jedem Aufruf über Dateigrenzen Ausnahmepfade an und ordnet heiße
 * Schleifen anders (gemessen: MS-GARCH-Fit in Julia 7 % langsamer). Ändert weder Bindung noch ABI. */
#ifndef SL_NOTHROW
#if defined(__cplusplus) && (defined(__GNUC__) || defined(__clang__))
#define SL_NOTHROW __attribute__((nothrow))
#else
#define SL_NOTHROW
#endif
#endif

#ifdef __cplusplus
extern "C" {
#endif

#define SLC_VERSION "0.1.0"

/* ── Kontext: Fehler, Warnungen, Abbruch (slc_gkx_ctx.cpp) ──────────────────────── */

#define SL_MSG_LEN 512
#define SL_WARN_MAX 8
#define SL_WARN_LEN 256

typedef struct sl_ctx {
    int    status;                      /* 0 = ok, sonst SL_E* */
    char   msg[SL_MSG_LEN];             /* Fehlertext, UTF-8, deutsch */
    int    n_warn;                      /* gesammelte Warnungen (höchstens SL_WARN_MAX) */
    char   warn[SL_WARN_MAX][SL_WARN_LEN];
    int  (*interrupted)(void *host);    /* NULL oder != 0 bei Benutzerabbruch */
    void  *host;
} sl_ctx;

enum { SL_OK = 0, SL_EARG = 1, SL_ENONFINITE = 2, SL_ENOTPD = 3, SL_ESINGULAR = 4,
       SL_ECONV = 5, SL_EINTR = 6, SL_ENOMEM = 7, SL_ESMALL = 8 };

void        sl_ctx_init(sl_ctx *cx) SL_NOTHROW;                 /* alles leer, interrupted = NULL */
sl_ctx     *sl_ctx_alloc(void) SL_NOTHROW;                      /* für Hosts ohne Kenntnis des Layouts */
void        sl_ctx_free(sl_ctx *cx) SL_NOTHROW;
/* Abbruchhaken für Hosts ohne Kenntnis des Layouts (seit 1.6.5, Julia): f(host) != 0 bei Benutzerabbruch; der Kern
 * ruft f nur aus dem aufrufenden Thread */
void        sl_ctx_set_interrupt(sl_ctx *cx, int (*f)(void *host), void *host) SL_NOTHROW;
const char *sl_ctx_msg(const sl_ctx *cx) SL_NOTHROW;
int         sl_ctx_nwarn(const sl_ctx *cx) SL_NOTHROW;
const char *sl_ctx_warn(const sl_ctx *cx, int i) SL_NOTHROW;    /* i = 0 ... nwarn-1 */
int         sl_fail(sl_ctx *cx, int code, const char *fmt, ...) SL_NOTHROW;   /* setzt Status, gibt code */
void        sl_warn(sl_ctx *cx, const char *fmt, ...) SL_NOTHROW;             /* gleiche Texte nur einmal */
int         sl_interrupted(sl_ctx *cx) SL_NOTHROW;              /* 1 (und SL_EINTR) bei Benutzerabbruch */
const char *sl_version(void) SL_NOTHROW;

/* ── Fehlwerte: ein Zustand, ein Bitmuster am Auslass (slc_gkx_ctx.cpp) ───────── */

/* Bitmuster fehlender Werte an der Grenze zur Sprache: stilles NaN mit unterem Wort 1954 (R zeigt es als NA) */
#define SL_NA_BITS UINT64_C(0x7FF80000000007A2)
/* fehlender Wert (im Inneren zählt nur x != x) */
static inline double sl_na(void)
{
    uint64_t u = SL_NA_BITS;
    double d;
    memcpy(&d, &u, sizeof d);
    return d;
}
/* Auslass: jedes fehlende Element von x (n Werte) bekommt in einem Durchgang das Bitmuster SL_NA_BITS; Ergebnis:
 * Zahl der geänderten Elemente. sl_na_auslass_noetig: 1, wenn sl_na_auslass etwas ändern würde (ohne zu schreiben). */
int64_t     sl_na_auslass(double *x, int64_t n) SL_NOTHROW;
int         sl_na_auslass_noetig(const double *x, int64_t n) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GKX_CTX_H */
