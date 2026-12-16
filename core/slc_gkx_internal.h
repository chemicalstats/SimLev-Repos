/* core/slc_gkx_internal.h – gemeinsame interne Hilfen der Kerndateien (SimLev core)
 * Verfahren:  keine Rechnung; Gleitkomma-Schutz, Schleifen-Abbruchprüfung, Längen- und Bereichsprüfung der
 *             Feldargumente (slc_pruef_*).
 * Quellen:    ISO/IEC 9899:1999 (C99), Abschnitte 7.12 (math.h) und 6.10.6 (STDC FP_CONTRACT);
 *             ISO/IEC 14882:2017 (C++17), [c.math] (<math.h> in C++). Seit 1.6.0 übersetzt als C++
 *             (gnu++17); <math.h> statt <cmath>, nur double-Aufrufe (keine float/long-double-Überladung).
 * Konstanten: keine.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: –
 */
#ifndef SLC_GKX_INTERNAL_H
#define SLC_GKX_INTERNAL_H

/* Gleitkomma: kein fast-math; kein Zusammenziehen zu fma. GCC beachtet das Pragma nicht
 * und bekommt -ffp-contract=off als Flag (alle drei Builds); Clang zusätzlich das Pragma. */
#ifdef __FAST_MATH__
#error "slc: nicht mit -ffast-math uebersetzen"
#endif
#if defined(__clang__)
#pragma STDC FP_CONTRACT OFF
#endif

#include <math.h>
#include <stdint.h>
#include <string.h>

#include "slc_gkx_ctx.h"

/* ── Längen- und Bereichsprüfung der Feldargumente ──────────────────────────────────────────────────────────────────
 * Jede Kernfunktion prüft ihre Feldargumente am Anfang, vor jeder Arbeit und vor jeder Allokation: Eingabefelder auf
 * genau die erwartete Länge (n_<feld>), Ausgabefelder auf ausreichenden Platz (cap_<feld>). Ein Feld, das NULL sein
 * darf, hat dann die Länge 0. Die Hilfen geben SL_OK oder SL_EARG zurück und setzen den Text in cx. Erwartete Längen
 * aus Produkten bildet slc_pruef_prod (ohne Überlauf; ein negativer Faktor oder ein Überlauf ist ein Fehler). */
static inline int slc_pruef_len(sl_ctx *cx, const char *fn, const char *feld, int64_t ist, int64_t soll)
{
    if (ist == soll) return SL_OK;
    return sl_fail(cx, SL_EARG, "interner Fehler: %s: %s hat %lld statt %lld Werte", fn, feld,
                   (long long) ist, (long long) soll);
}
static inline int slc_pruef_cap(sl_ctx *cx, const char *fn, const char *feld, int64_t ist, int64_t soll)
{
    if (ist >= soll) return SL_OK;
    return sl_fail(cx, SL_EARG, "interner Fehler: %s: %s hat %lld statt mindestens %lld Werte", fn, feld,
                   (long long) ist, (long long) soll);
}
static inline int slc_pruef_prod(sl_ctx *cx, const char *fn, const char *feld, int64_t a, int64_t b, int64_t *p)
{
    if (a >= 0 && b >= 0 && !__builtin_mul_overflow(a, b, p)) return SL_OK;
    *p = 0;
    return sl_fail(cx, SL_EARG, "interner Fehler: %s: Länge von %s nicht darstellbar (%lld x %lld)", fn, feld,
                   (long long) a, (long long) b);
}
/* Bereich eines Skalars; bereich ist der Text der Grenzen, z. B. "(0, 1]". Nicht endliche Werte liegen außerhalb. */
static inline int slc_pruef_bereich(sl_ctx *cx, const char *fn, const char *arg, double wert, int innen,
                                    const char *bereich)
{
    if (innen) return SL_OK;
    return sl_fail(cx, SL_EARG, "interner Fehler: %s: %s = %.17g außerhalb %s", fn, arg, wert, bereich);
}

/* Benutzerabbruch höchstens alle 2^16 Elemente prüfen */
#define SL_POLL(cx, i) \
    do { if ((((i) + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) return SL_EINTR; } while (0)

/* interne Hilfen über Dateigrenzen (nicht öffentlich; C-Bindung wie bis 1.5.2, Symbole unverändert) */
#ifdef __cplusplus
extern "C" {
#endif
double slc_qnorm_std(double p, int lower) SL_NOTHROW;     /* slc_gsp_normal.cpp: Quantil ohne Prüfung, p in (0, 1) */
double slc_lgamma_pos(double x) SL_NOTHROW;               /* slc_gsp_special.cpp: x > 0 */
/* slc_abh_vine.cpp: Kendalls tau-b (ganzzahlige Zählung, Quotient double-double); NaN bei n < 2, NaN in x oder y bzw.
 * ohne Streuung; Arbeitsfelder ib (2 n) und db (2 n) vom Aufrufer (seit 1.6.6) */
double slc_kendall_tau_b(int64_t n, const double *x, const double *y, int64_t *ib, double *db) SL_NOTHROW;
#ifdef __cplusplus
}
#endif

#ifdef __cplusplus
#include <algorithm>
/* Quantil Typ 7 (Hyndman/Fan 1996, Definition 7) der n >= 1 Werte x, die dabei umgeordnet werden (nth_element).
 * Seit 1.6.5 wie stats::quantile in R 4.3.3: Index 1 + (n - 1) p, lo = floor(Index),
 * h = Index - lo, Ordnungsstatistiken xl = x(lo), xh = x(lo + 1) (1-basiert); bei h > 0 und xh != xl (1 - h) xl + h xh,
 * sonst xl ohne Rechnung (bis 1.6.4 xl + frac (xh - xl) mit frac aus (n - 1) p, in den letzten Stellen anders).
 * Eine Fassung fuer die Bandbreite (slc_gmo_kde.cpp), CDaR (slk_por_research.h, quantile7) und Serenity
 * (slk_sim_evaluate.h). */
static inline double slc_quantile7(double *x, int64_t n, double p)
{
    const double index = 1.0 + (double) (n - 1) * p;
    const double lof = floor(index);
    const int64_t lo = (int64_t) lof - 1;                       /* 0-basiert */
    std::nth_element(x, x + lo, x + n);
    const double xl = x[lo];
    if (!(index > lof) || lo + 1 >= n) return xl;
    const double xh = *std::min_element(x + lo + 1, x + n);
    if (xh == xl) return xl;
    const double h = index - lof;
    return (1.0 - h) * xl + h * xh;
}

/* Verwerfung ohne Aussicht (seit 1.7.0, scenario_copula mit mehreren Stress-Bändern): nach gezogen Zeilen mit treffer
 * Treffern von noetig wird die Obergrenze grenze sicher überschritten, wenn selbst mit der optimistischen Trefferzahl
 * treffer + 5 sqrt(treffer) + 7 (rund fünf Standardabweichungen über dem Poisson-Wert; bei 0 Treffern sieben)
 * gezogen + (noetig - treffer) gezogen / Trefferzahl > grenze. Eine Fassung für slc_abh_scen.cpp und slc_abh_vine.cpp. */
static inline bool slc_verwerfung_aussichtslos(double treffer, double noetig, double gezogen, double grenze)
{
    if (treffer >= noetig || !(gezogen > 0)) return false;
    const double hoch = treffer + 5.0 * sqrt(treffer) + 7.0;
    return gezogen + (noetig - treffer) * (gezogen / hoch) > grenze;
}

/* Zahltexte unabhängig von der Spracheinstellung (seit 1.7.0): SlcCNum setzt für seine Lebensdauer im laufenden
 * Thread die C-Spracheinstellung (Dezimalpunkt „.“, keine Tausendergruppen), danach die vorige wieder. Um jede
 * Umwandlung von Zahlen in Text im Kern (snprintf, vsnprintf, strtod): formatReal/encodeReal, as.character,
 * formatC, sprintf, Meldungstexte. Ohne Klammer schrieb ein Wirt mit setlocale(LC_NUMERIC, "de_DE.UTF-8") „7,5“.
 * POSIX (ISO/IEC 9945, newlocale/uselocale; macOS über xlocale.h): Thread-Spracheinstellung, die C-Fassung einmal
 * je einbindender Übersetzungseinheit angelegt (slc_c_locale ist static inline: je Einheit ein eigenes Handle, das
 * bis zum Prozessende bleibt; ihre Zahl ist durch die Einheiten begrenzt und wächst nicht). Windows (CRT): nur
 * wenn der Dezimalpunkt nicht „.“ ist, LC_NUMERIC je Thread auf "C" und zurück. */
#if defined(_WIN32)
#include <locale.h>
#include <stdlib.h>
class SlcCNum {
    int modus_;
    char *alt_;
public:
    SlcCNum() : modus_(-1), alt_(NULL) {
        const struct lconv *lc = localeconv();
        if (lc == NULL || lc->decimal_point == NULL || (lc->decimal_point[0] == '.' && lc->decimal_point[1] == '\0'))
            return;
        modus_ = _configthreadlocale(_ENABLE_PER_THREAD_LOCALE);
        const char *s = setlocale(LC_NUMERIC, NULL);
        alt_ = s != NULL ? _strdup(s) : NULL;
        setlocale(LC_NUMERIC, "C");
    }
    ~SlcCNum() {
        if (modus_ == -1) return;
        if (alt_ != NULL) { setlocale(LC_NUMERIC, alt_); free(alt_); }
        _configthreadlocale(modus_);
    }
    SlcCNum(const SlcCNum &) = delete;
    SlcCNum &operator=(const SlcCNum &) = delete;
};
#else
#include <locale.h>
#if defined(__APPLE__)
#include <xlocale.h>
#endif
static inline locale_t slc_c_locale()
{
    static const locale_t c = newlocale(LC_ALL_MASK, "C", (locale_t) 0);
    return c;
}
class SlcCNum {
    locale_t alt_;
public:
    SlcCNum() : alt_((locale_t) 0) {
        const locale_t c = slc_c_locale();
        if (c != (locale_t) 0) alt_ = uselocale(c);
    }
    ~SlcCNum() { if (alt_ != (locale_t) 0) uselocale(alt_); }
    SlcCNum(const SlcCNum &) = delete;
    SlcCNum &operator=(const SlcCNum &) = delete;
};
#endif
#endif

#endif /* SLC_GKX_INTERNAL_H */
