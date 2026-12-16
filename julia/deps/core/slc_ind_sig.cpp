/* core/slc_ind_sig.cpp – Signal-Bausteine (SimLev core, seit 1.7.0; Schnittstelle slc_ind_sig.h)
 * Verfahren:  Vergleiche als einzelne IEEE-Operationen in der Reihenfolge von R (Faktoren 1 ± band/100, Schwellen
 *             threshold ± band einmal je Aufruf), fehlend bei NA/NaN in einem Operanden; seit 1.7.0 Gleichstand von
 *             Kurs und Mittel bzw. zweiter Reihe (relativ höchstens SIG_GLEICH_REL) ohne Bedingung (der Zustand
 *             bleibt); Verzögerung und Fortschreiben
 *             über die laufende Zahl der Handelstage (cumsum der Maske); laufendes Hoch wie R cummax; dreiwertige
 *             Logik wie R &, |, all, any. Ergebnisse sind Wahrheitswerte, bitgleich zu den Sprachfassungen bis 1.6.6.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz).
 * Prüfung:    tests/werkzeuge/gleichlauf/sig_fuzz.R gegen R 1.6.6, Katalog.
 */
#include "slc_ind_sig.h"
#include "slc_gka_kal.h"
#include "slc_gkx_internal.h"

#include <math.h>
#include <stdlib.h>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto SIG_GLEICH_REL = 1e-12;   /* Gleichstand: |a - b| <= SIG_GLEICH_REL max(|a|, |b|) */

enum { VGL_GE = 0, VGL_LT = 1, VGL_LE = 2, VGL_GT = 3 };

/* einzige Vergleichsstelle der Signale: fehlend bei NA/NaN, sonst der Vergleich. gleich 1 (seit 1.7.0): liegen a und b
 * relativ höchstens SIG_GLEICH_REL auseinander (Gleichstand, z. B. Kurs und Mittel auf einem konstanten Kurs), gilt
 * die Bedingung nicht (weder Kauf noch Verkauf: der Zustand bleibt); rein relativ, damit Kurse mal 2^k dieselben
 * Signale geben; nur für endliche Operanden (±Inf vergleicht wie bisher). gleich 0: der Vergleich allein (bis 1.6.6). */
static inline int vgl_(double a, double b, int op, int gleich)
{
    if (isnan(a) || isnan(b)) return SL_SIG_NA;
    if (gleich && isfinite(a) && isfinite(b) && fabs(a - b) <= SIG_GLEICH_REL * fmax(fabs(a), fabs(b))) return 0;
    switch (op) {
    case VGL_GE: return a >= b;
    case VGL_LT: return a < b;
    case VGL_LE: return a <= b;
    default: return a > b;
    }
}

int sl_sig_run(sl_ctx *cx, int64_t n, const int *handel, int64_t m, int64_t n_bc, const int *bc, int64_t n_sc,
               const int *sc, int64_t lag, double tol, int *buy, int *sell)
{
    int64_t i, k = 0, j, L;
    if (n < 0 || m < 0 || lag < 0 || m > n) return sl_fail(cx, SL_EARG, "interner Fehler: sig_run");
    if (tol != 0.0) return sl_fail(cx, SL_EARG, "interner Fehler: sig_run: tol");
    if (slc_pruef_len(cx, "sl_sig_run", "bc", n_bc, m) != SL_OK ||
        slc_pruef_len(cx, "sl_sig_run", "sc", n_sc, m) != SL_OK)
        return cx->status;
    if (handel) {
        for (i = 0; i < n; i++) k += handel[i] != 0;
        if (k != m) return sl_fail(cx, SL_EARG, "interner Fehler: sig_run: Zahl der Handelstage");
    } else if (m != n) return sl_fail(cx, SL_EARG, "interner Fehler: sig_run: Länge");
    L = lag < m ? lag : m;
    /* rückwärts: Zeile i liest nur Bedingungen j <= i, daher dürfen bc/sc in buy/sell liegen (sl_sig_signal) */
    k = m;
    for (i = n - 1; i >= 0; i--) {
        int b, s;
        SL_POLL(cx, n - 1 - i);
        if (handel) { j = k - 1 - L; k -= handel[i] != 0; }
        else j = i - L;
        b = j >= 0 && bc[j] == 1;
        s = j >= 0 && sc[j] == 1;
        buy[i] = b; sell[i] = s;
    }
    return SL_OK;
}

int sl_sig_band(sl_ctx *cx, int64_t m, const double *a, int64_t n_s, const double *s, double band, int gleich,
                int *bc, int *sc)
{
    int64_t i;
    const double p = 1 + band / 100, q = 1 - band / 100;
    if (m < 0) return sl_fail(cx, SL_EARG, "interner Fehler: sig_band");
    if (slc_pruef_len(cx, "sl_sig_band", "s", n_s, m) != SL_OK) return cx->status;
    for (i = 0; i < m; i++) {
        SL_POLL(cx, i);
        bc[i] = vgl_(a[i], s[i] * p, VGL_GE, gleich);
        sc[i] = vgl_(a[i], s[i] * q, VGL_LT, gleich);
    }
    return SL_OK;
}

int sl_sig_momentum(sl_ctx *cx, int64_t m, const double *x, int64_t nlag, double threshold, double band, int gleich,
                    int *bc, int *sc)
{
    int64_t i;
    const double up = threshold + band, lo = threshold - band;
    if (m < 0 || nlag < 1) return sl_fail(cx, SL_EARG, "interner Fehler: sig_momentum");
    for (i = 0; i < m; i++) {
        double r;
        SL_POLL(cx, i);
        if (i < nlag) { bc[i] = sc[i] = SL_SIG_NA; continue; }
        r = 100 * (x[i] / x[i - nlag] - 1);
        bc[i] = vgl_(r, up, VGL_GE, gleich);
        sc[i] = vgl_(r, lo, VGL_LT, gleich);
    }
    return SL_OK;
}

int sl_sig_threshold(sl_ctx *cx, int64_t m, const double *x, double buy, double sell, double band, int unten,
                     int gleich, int *bc, int *sc)
{
    int64_t i;
    const double b = unten ? buy - band : buy + band, s = unten ? sell + band : sell - band;
    if (m < 0) return sl_fail(cx, SL_EARG, "interner Fehler: sig_threshold");
    for (i = 0; i < m; i++) {
        SL_POLL(cx, i);
        bc[i] = vgl_(x[i], b, unten ? VGL_LE : VGL_GE, gleich);
        sc[i] = vgl_(x[i], s, unten ? VGL_GT : VGL_LT, gleich);
    }
    return SL_OK;
}

int sl_sig_cross(sl_ctx *cx, int64_t m, const double *x, int64_t n_y, const double *y, double band, int gleich,
                 int *bc, int *sc)
{
    int64_t i;
    const double p = 1 + band / 100, q = 1 - band / 100;
    if (m < 0) return sl_fail(cx, SL_EARG, "interner Fehler: sig_cross");
    if (slc_pruef_len(cx, "sl_sig_cross", "y", n_y, m) != SL_OK) return cx->status;
    for (i = 0; i < m; i++) {
        const double c = y[i];
        SL_POLL(cx, i);
        if (isnan(c)) { bc[i] = sc[i] = SL_SIG_NA; continue; }
        bc[i] = vgl_(x[i], c >= 0 ? c * p : c * q, VGL_GE, gleich);
        sc[i] = vgl_(x[i], c >= 0 ? c * q : c * p, VGL_LT, gleich);
    }
    return SL_OK;
}

int sl_sig_drawdown(sl_ctx *cx, int64_t m, const double *x, int64_t n_peak, const double *peak, double sell_dd,
                    double buy_dd, int gleich, int *bc, int *sc)
{
    int64_t i;
    double hoch = -INFINITY;
    if (m < 0) return sl_fail(cx, SL_EARG, "interner Fehler: sig_drawdown");
    if (slc_pruef_len(cx, "sl_sig_drawdown", "peak", n_peak, peak != NULL ? m : 0) != SL_OK) return cx->status;
    for (i = 0; i < m; i++) {
        double p, dd;
        SL_POLL(cx, i);
        if (peak) p = peak[i];
        else {
            const double xp = isnan(x[i]) ? -INFINITY : x[i];
            hoch = hoch > xp ? hoch : xp;     /* wie R cummax: bei Gleichstand der spätere Wert (±0) */
            p = hoch;
        }
        dd = 100 * (1 - x[i] / p);
        bc[i] = vgl_(dd, buy_dd, VGL_LT, gleich);
        sc[i] = vgl_(dd, sell_dd, VGL_GE, gleich);
    }
    return SL_OK;
}

int sl_sig_signal(sl_ctx *cx, int art, int64_t n, const int *handel, int64_t m, int64_t n_x, const double *x,
                  int64_t n_y, const double *y, int npar, const double *par, int64_t lag, double gleich, int *buy,
                  int *sell)
{
    static const int npar_art[] = { 0, 1, 3, 4, 1, 2 };
    int st, g;
    if (art < SL_SIG_BAND || art > SL_SIG_DRAWDOWN || npar != npar_art[art] || m < 0)
        return sl_fail(cx, SL_EARG, "interner Fehler: sig_signal");
    if (gleich != 0.0 && gleich != 1.0) return sl_fail(cx, SL_EARG, "interner Fehler: sig_signal: gleich");
    if (slc_pruef_len(cx, "sl_sig_signal", "x", n_x, m) != SL_OK ||
        slc_pruef_len(cx, "sl_sig_signal", "y", n_y, y != NULL ? m : 0) != SL_OK)
        return cx->status;
    /* Gleichstandsregel nur für Kurs gegen Mittel bzw. zweite Reihe (beide gerechnet, Gleichstand hängt an der
     * Rundung); Gleichheit mit einer festen Schwelle (momentum, schwelle, drawdown) bleibt wie in der Hilfe */
    g = gleich != 0.0 && (art == SL_SIG_BAND || art == SL_SIG_KREUZ);
    if ((art == SL_SIG_BAND || art == SL_SIG_KREUZ) && !y) return sl_fail(cx, SL_EARG, "interner Fehler: sig_signal: y");
    if (art == SL_SIG_MOMENTUM && !(par[0] >= 1 && par[0] <= 9.0e15 && par[0] == floor(par[0])))
        return sl_fail(cx, SL_EARG, "interner Fehler: sig_signal: n");
    if (m > n) return sl_fail(cx, SL_EARG, "interner Fehler: sig_signal: m");
    /* Bedingungen in den ersten m Plätzen von buy/sell, dann der Abschluss an Ort und Stelle (ohne Arbeitsspeicher) */
    switch (art) {
    case SL_SIG_BAND: st = sl_sig_band(cx, m, x, n_y, y, par[0], g, buy, sell); break;
    case SL_SIG_MOMENTUM: st = sl_sig_momentum(cx, m, x, (int64_t) par[0], par[1], par[2], g, buy, sell); break;
    case SL_SIG_SCHWELLE: st = sl_sig_threshold(cx, m, x, par[0], par[1], par[2], par[3] != 0, g, buy, sell); break;
    case SL_SIG_KREUZ: st = sl_sig_cross(cx, m, x, n_y, y, par[0], g, buy, sell); break;
    default: st = sl_sig_drawdown(cx, m, x, n_y, y, par[0], par[1], g, buy, sell); break;
    }
    if (st == SL_OK) st = sl_sig_run(cx, n, handel, m, m, buy, m, sell, lag, 0.0, buy, sell);
    return st;
}

/* Ereignisspalte lesen (einzige Stelle: sl_kal_spalte mit der Rolle Ereignis, ohne Füllung): fehlt[i] = 1 bei NA/NaN;
 * wahr ist ein Wert ≠ 0 ohne fehlt */
static int ereignis_(sl_ctx *cx, int64_t n, const double *x, double *wert, int *fehlt)
{
    return sl_kal_spalte(cx, n, x, SL_ROLLE_EREIGNIS, SL_FUELL_KEINE, wert, fehlt);
}

/* Abbruch prüfen wie SL_POLL, aber mit Freigabe des Arbeitsspeichers durch den Aufrufer */
#define SIG_POLL(cx, i, st) \
    if ((((i) + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) { (st) = SL_EINTR; break; }

int sl_sig_state(sl_ctx *cx, int64_t n, const double *buy, int64_t n_sell, const double *sell, int initial, int *out)
{
    int64_t i;
    int letzt = 0, st;
    double *wb, *ws;
    int *fb, *fs;
    if (n < 0) return sl_fail(cx, SL_EARG, "interner Fehler: sig_state");
    if (slc_pruef_len(cx, "sl_sig_state", "sell", n_sell, n) != SL_OK) return cx->status;
    wb = (double *) malloc(sizeof(double) * (size_t) (2 * n + 1));
    fb = (int *) malloc(sizeof(int) * (size_t) (2 * n + 1));
    if (!wb || !fb) { free(wb); free(fb); return sl_fail(cx, SL_ENOMEM, "sig_state: kein Speicher"); }
    ws = wb + n; fs = fb + n;
    st = ereignis_(cx, n, buy, wb, fb);
    if (st == SL_OK) st = ereignis_(cx, n, sell, ws, fs);
    if (st == SL_OK) {
        for (i = 0; i < n; i++) {
            SIG_POLL(cx, i, st);
            if (!fb[i] && !fs[i]) {
                const int b = wb[i] != 0, s = ws[i] != 0;
                if (b && !s) letzt = 1;
                else if (s && !b) letzt = -1;
            }
            out[i] = letzt == 0 ? (initial != 0) : letzt == 1;
        }
    }
    free(wb); free(fb);
    return st;
}

int sl_sig_combine(sl_ctx *cx, int64_t n, int k, int64_t n_V, const double *V, int alle, int64_t n_namen,
                   const int *namen, int allgemein, int *out, int *mit_na, int *quelle)
{
    int64_t i, s;
    int j, st = SL_OK;
    double *w;
    int *f;
    if (n < 0 || k < 1) return sl_fail(cx, SL_EARG, "interner Fehler: sig_combine");
    if (slc_pruef_prod(cx, "sl_sig_combine", "V", n, k, &s) != SL_OK ||
        slc_pruef_len(cx, "sl_sig_combine", "V", n_V, s) != SL_OK ||
        slc_pruef_len(cx, "sl_sig_combine", "namen", n_namen, namen != NULL ? k : 0) != SL_OK)
        return cx->status;
    w = (double *) malloc(sizeof(double) * (size_t) (n + 1));
    f = (int *) malloc(sizeof(int) * (size_t) (n + 1));
    if (!w || !f) { free(w); free(f); return sl_fail(cx, SL_ENOMEM, "sig_combine: kein Speicher"); }
    *mit_na = 0;
    /* out zuerst: 1 = noch offen (alle wahr bzw. alle falsch), SL_SIG_NA = offen mit fehlendem Wert, 0 = entschieden */
    for (i = 0; i < n; i++) out[i] = 1;
    for (j = 0; j < k && st == SL_OK; j++) {
        st = ereignis_(cx, n, V + (size_t) j * (size_t) n, w, f);
        if (st != SL_OK) break;
        for (i = 0; i < n; i++) {
            SIG_POLL(cx, i, st);
            if (f[i]) { *mit_na = 1; if (out[i] == 1) out[i] = SL_SIG_NA; }
            else if ((w[i] != 0) != (alle != 0)) out[i] = 0;    /* ein sicheres FALSE (alle) bzw. TRUE (eines) entscheidet */
        }
    }
    if (st == SL_OK)   /* entschieden: !alle; offen: alle; offen mit fehlendem Wert: NA */
        for (i = 0; i < n; i++) out[i] = out[i] == 0 ? (alle == 0) : out[i] == 1 ? (alle != 0) : SL_SIG_NA;
    *quelle = 0;
    if (st == SL_OK && allgemein && n > 0 && namen)
        for (j = 0; j < k; j++) if (namen[j]) { *quelle = j + 1; break; }
    free(w); free(f);
    return st;
}
