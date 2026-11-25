/* core/slc_la_internal.h – interne Hilfen der linearen Algebra (SimLev core): kompensierte Summen, NA
 * Verfahren:  Summation nach Neumaier (1974): neben der laufenden Summe s wird der Rundungsfehler
 *             jeder Addition exakt bestimmt (für |s| >= |a|: (s - (s + a)) + a, sonst
 *             (a - (s + a)) + s) und in c aufsummiert; Ergebnis s + c. Skalarprodukte summieren die
 *             (gerundeten) Produkte so in fester, aufsteigender Indexreihenfolge (Higham 2002, §4.3).
 *             Seit 1.6.7 die eine Summenregel des Kerns (slc_acc, slc_sum; nicht endliche Summe: die einfache
 *             Summe), die Mittelregel slc_mean_ix (Korrekturschritt) und die Kreuzsumme slc_cross_ix
 *             (Skalierung mit Zweierpotenzen gegen Über- und Unterlauf). Prüfung: tests/werkzeuge/numerik/summen.py.
 *             Fehlende Werte: ein Zustand (x != x), slc_na_real = sl_na (slc.h).
 * Quellen:    Neumaier, A. (1974). Rundungsfehleranalyse einiger Verfahren zur Summation endlicher
 *             Summen. ZAMM 54(1), 39–51.
 *             Higham, N. J. (2002). Accuracy and Stability of Numerical Algorithms, 2. Aufl., SIAM,
 *             Kap. 4 (Summation), §4.3.
 * Konstanten: keine.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: –
 */
#ifndef SLC_LA_INTERNAL_H
#define SLC_LA_INTERNAL_H

#include <math.h>
#include <stdint.h>
#include <string.h>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
#define SLC_KREUZ_SKAL_MIN 0x1p-500   /* Kreuzsumme: Abweichungen unter 2^-500 skalieren (Unterlauf der Produkte) */
#define SLC_KREUZ_SKAL_MAX 0x1p500    /* Kreuzsumme: Abweichungen über 2^500 skalieren (Überlauf der Produkte) */

typedef struct { double s, c; } slc_acc;

static inline void slc_acc_init(slc_acc *a, double v) { a->s = v; a->c = 0.0; }

static inline void slc_acc_add(slc_acc *a, double v)
{
    double t = a->s + v;
    if (fabs(a->s) >= fabs(v)) a->c += (a->s - t) + v;
    else a->c += (v - t) + a->s;
    a->s = t;
}

/* Summenregel des Kerns (seit 1.6.7 für alle Summen, Mittel, Varianzen, Kovarianzen und Kumulationen): s + c; ist die
 * laufende Summe s nicht endlich (±Inf, NaN), die einfache Summe s selbst (die Korrektur wäre dort NaN). */
static inline double slc_acc_val(const slc_acc *a) { return isfinite(a->s) ? a->s + a->c : a->s; }

/* Mittelregel (seit 1.6.7): m0 = S / n mit der kompensierten Summe S; ist S nicht endlich, m0 = Σ(x / n) (Überlauf
 * bei Werten nahe DBL_MAX); ist m0 endlich, danach ein Korrekturschritt m0 + Σ(x − m0) / n (zwei Summen nach der
 * Summenregel; konstante Reihen ergeben genau ihren Wert). Wird die Korrektursumme nicht endlich, bleibt m0. Elemente
 * x[ix[k]] (ix == NULL: x[k]), k = 0 … n − 1; n = 0 ergibt 0/0. */
static inline double slc_mean_ix(int64_t n, const double *x, const int64_t *ix)
{
    slc_acc a;
    int64_t k;
    const double dn = (double) n;
    double m, s;
    slc_acc_init(&a, 0.0);
    for (k = 0; k < n; k++) slc_acc_add(&a, x[ix ? ix[k] : k]);
    s = slc_acc_val(&a);
    if (isfinite(s)) {
        m = s / dn;
    } else {
        slc_acc_init(&a, 0.0);
        for (k = 0; k < n; k++) slc_acc_add(&a, x[ix ? ix[k] : k] / dn);
        m = slc_acc_val(&a);
    }
    if (isfinite(m)) {
        slc_acc_init(&a, 0.0);
        for (k = 0; k < n; k++) slc_acc_add(&a, x[ix ? ix[k] : k] - m);
        s = slc_acc_val(&a);
        if (isfinite(s)) m += s / dn;
    }
    return m;
}

/* Kreuzsumme Σ (a_k − am)(b_k − bm) über die Elemente ix[k] (ix == NULL: k) nach der Summenregel (seit 1.6.7). Liegt
 * die größte Abweichung einer Seite außerhalb 2^-500 … 2^500, werden ihre Abweichungen mit einer Zweierpotenz auf
 * Beträge um 1 skaliert und das Ergebnis zurückskaliert (Skalieren mit 2^k ist genau): Produkte laufen dann nicht
 * vorzeitig über oder unter (wie bis 1.6.6 mit dem Exponentenbereich von long double); sonst dieselbe Rechnung ohne
 * Skalierung. Nicht endliche Abweichungen: ohne Skalierung. Skaliert wird je Abweichung mit ldexp (auch für
 * subnormale Abweichungen unter 2^-1023, deren Faktor 2^-e als double unendlich wäre). */
static inline double slc_cross_ix(int64_t n, const double *a, double am, const double *b, double bm, const int64_t *ix)
{
    slc_acc s;
    int64_t k;
    double ma = 0.0, mb = 0.0;
    int ea = 0, eb = 0, fin = 1;
    for (k = 0; k < n; k++) {
        const int64_t r = ix ? ix[k] : k;
        const double da = fabs(a[r] - am), db = fabs(b[r] - bm);
        if (!isfinite(da) || !isfinite(db)) { fin = 0; break; }
        if (da > ma) ma = da;
        if (db > mb) mb = db;
    }
    if (fin && ((ma > 0.0 && (ma < SLC_KREUZ_SKAL_MIN || ma > SLC_KREUZ_SKAL_MAX)) ||
                (mb > 0.0 && (mb < SLC_KREUZ_SKAL_MIN || mb > SLC_KREUZ_SKAL_MAX)))) {
        if (ma > 0.0) (void) frexp(ma, &ea);
        if (mb > 0.0) (void) frexp(mb, &eb);
    } else {
        ea = eb = 0;
    }
    slc_acc_init(&s, 0.0);
    if (ea || eb) {
        for (k = 0; k < n; k++) {
            const int64_t r = ix ? ix[k] : k;
            slc_acc_add(&s, ldexp(a[r] - am, -ea) * ldexp(b[r] - bm, -eb));
        }
        return ldexp(slc_acc_val(&s), ea + eb);
    }
    for (k = 0; k < n; k++) {
        const int64_t r = ix ? ix[k] : k;
        slc_acc_add(&s, (a[r] - am) * (b[r] - bm));
    }
    return slc_acc_val(&s);
}

/* Mittelwert (Mittelregel slc_mean_ix) und Stichprobenvarianz um m (Nenner n - 1, kompensiert; n < 2: NaN). Seit
 * 1.6.4 eine Fassung für GARCH, MS-GARCH, GPD und Kerndichte (bis 1.6.3 je Datei); seit 1.6.7 mit Korrekturschritt. */
static inline double slc_mean(int64_t n, const double *x)
{
    return slc_mean_ix(n, x, (const int64_t *) 0);
}

static inline double slc_var_m(int64_t n, const double *x, double m)
{
    slc_acc a;
    int64_t i;
    if (n < 2) return NAN;
    slc_acc_init(&a, 0.0);
    for (i = 0; i < n; i++) { double d = x[i] - m; slc_acc_add(&a, d * d); }
    return slc_acc_val(&a) / (double) (n - 1);
}

/* Euklidische Norm ohne Über- und Unterlauf: Skalierung mit dem Betragsmaximum, kompensierte Summe */
static inline double slc_nrm2(int64_t n, const double *x, int64_t incx)
{
    double mx = 0.0, q;
    slc_acc a;
    int64_t i;
    for (i = 0; i < n; i++) if (fabs(x[i * incx]) > mx) mx = fabs(x[i * incx]);
    if (mx == 0.0 || !(mx <= 1.79769313486231570815e+308)) return mx;
    slc_acc_init(&a, 0.0);
    for (i = 0; i < n; i++) { q = x[i * incx] / mx; slc_acc_add(&a, q * q); }
    return mx * sqrt(slc_acc_val(&a));
}

#ifdef __cplusplus
/* Summe nach der Summenregel als Wert (seit 1.6.7, C++): slc_sum s = a; s += v; s -= v; gelesen wird slc_acc_val.
 * Dieselbe Rechnung wie slc_acc_init/slc_acc_add/slc_acc_val (s -= v ist slc_acc_add mit -v, genau s + (-v)). */
struct slc_sum {
    slc_acc a;
    slc_sum(double v = 0.0) { slc_acc_init(&a, v); }
    slc_sum &operator+=(double v) { slc_acc_add(&a, v); return *this; }
    slc_sum &operator-=(double v) { slc_acc_add(&a, -v); return *this; }
    operator double() const { return slc_acc_val(&a); }
};
#endif

static inline double slc_na_real(void) { return sl_na(); }

static inline int slc_all_finite(int64_t n, const double *x)
{
    int64_t i;
    for (i = 0; i < n; i++) if (!isfinite(x[i])) return 0;
    return 1;
}

/* stabile Sortierung der Indizes 0 ... n-1 nach key (aufsteigend; Mischsortierung von unten,
 * Knuth 1998, §5.2.4); work hat n Plätze. Definiert in slc_spline.cpp. */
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
extern "C" {   /* C-Bindung wie bis 1.5.2 (Symbol unverändert) */
#endif
void slc_sort_index(int64_t n, const double *key, int64_t *idx, int64_t *work) SL_NOTHROW;
#ifdef __cplusplus
}
#endif

#endif /* SLC_LA_INTERNAL_H */
