/* core/slc_ind_prep.cpp – Momentum-Scores (SimLev core, seit 1.6.0; Schnittstelle slc_ind_prep.h)
 * Inhalt:     sl_mom_back, sl_mom_score, sl_mom_score_w, sl_mom_score_td.
 * Verfahren:  Momentum-Scores (bis 1.5.2 je Sprache): Rückblickzeile = Zahl der Tage am oder vor dem gleichen
 *               Kalendertag m Monate zuvor (auf das Monatsende begrenzt), ganzzahlig über den proleptisch
 *               gregorianischen Kalender; Renditen x / x[Rückblick] - 1 nach LOCF mit führenden NA;
 *               Mittel über die Rückblicke kompensiert (Neumaier) wie rowMeans (sl_r_rowsums) bzw. gewichtet
 *               (12 r1 + 4 r2 + 2 r3 + r4) / 4.
 * Quellen:    IEEE 754-2008, Abschnitt 6.2 (NaN-Weitergabe);
 *             Keller, W. J., Keuning, J. W. (2016). Breadth Momentum and the Canary Universe: Defensive Asset
 *               Allocation (DAA). SSRN 3212862 (Gewichte 12, 4, 2, 1).
 * Konstanten: keine.
 * Reinraum:   eigener SimLev-Code (Regeln der früheren Datei r/R/tactical.R von SimLev 1.5.2); kein Code aus R
 *             oder Paketen.
 * Prüforakel: R 1.5.2 (Gleichlauf: prep_fuzz.R).
 */
#include "slc_gkx_internal.h"
#include "slc_ind_prep.h"
#include "slc_gka_kal.h"
#include "slc_gnu_rbase.h"
#include "slk_gnu_la.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

static constexpr auto MOM_RUECKBLICK_MAX = 1200000;
static constexpr auto MOM_DATUM_MAX = 1e15;
static constexpr auto MOM_TD_RUECKBLICK_MAX = 36600000;

/* ── Momentum-Scores ── */

/* Monatsregel: sl_kal_monat (slc_gka_kal.cpp; seit 1.7.0 eine Stelle mit .add_months, bis 1.6.6 hier eine eigene Fassung) */

int sl_mom_back(sl_ctx *cx, int64_t n, const double *d, int nlb, const int *lb, int64_t cap_back, int64_t *back)
{
    int64_t i, lo, hi, mid, s;
    int c;
    double target;
    if (n < 0 || nlb < 0) return sl_fail(cx, SL_EARG, "mom_back: negative Länge");
    if (slc_pruef_prod(cx, "sl_mom_back", "back", n, nlb, &s) != SL_OK ||
        slc_pruef_cap(cx, "sl_mom_back", "back", cap_back, s) != SL_OK)
        return cx->status;
    /* seit 1.6.4: Rueckblicke im Bereich +-1200000 Monate (bis 1.6.3 lief mon - lb in int ueber und lieferte
     * still Leerwerte); momentum_score prueft vorher 1 ... 1200 */
    for (c = 0; c < nlb; c++)
        if (lb[c] < -MOM_RUECKBLICK_MAX || lb[c] > MOM_RUECKBLICK_MAX) return sl_fail(cx, SL_EARG, "mom_back: Rückblick außerhalb des Bereichs");
    /* seit 1.7.0 Tage bis +-1e15 (bis 1.6.6 +-1e9; momentum_score rief den Kern nur in den Jahren 1000 bis 9000) */
    for (i = 0; i < n; i++) {
        if (!isfinite(d[i]) || fabs(d[i]) > MOM_DATUM_MAX) return sl_fail(cx, SL_EARG, "mom_back: Datum nicht endlich");
        if (i > 0 && d[i] < d[i - 1]) return sl_fail(cx, SL_EARG, "mom_back: Daten nicht sortiert");
    }
    for (i = 0; i < n; i++) {
        for (c = 0; c < nlb; c++) {
            /* gleicher Tag lb Monate zuvor, auf das Monatsende begrenzt */
            target = (double) sl_kal_monat((int64_t) floor(d[i]), -(int64_t) lb[c]);
            lo = 0; hi = n;                                /* Zahl der d[j] <= target */
            while (lo < hi) {
                mid = lo + (hi - lo) / 2;
                if (d[mid] <= target) lo = mid + 1; else hi = mid;
            }
            back[(int64_t) c * n + i] = lo;
        }
    }
    return SL_OK;
}

/* LOCF mit führenden NA wie .fill_na(v, "locf", keep_leading = TRUE) */
static void locf_lead_(int64_t n, const double *v, double *out)
{
    int64_t i, first = -1, last, cnt = 0;
    for (i = 0; i < n; i++) if (!isnan(v[i])) { if (first < 0) first = i; cnt++; }
    if (cnt == 0 || cnt == n) { memcpy(out, v, sizeof(double) * (size_t) n); return; }
    last = first;
    for (i = 0; i < n; i++) {
        if (!isnan(v[i])) last = i;
        out[i] = v[last];
    }
    for (i = 0; i < first; i++) out[i] = slc_na_real();
}

int sl_mom_score(sl_ctx *cx, int64_t n, int64_t na, int64_t n_X, const double *X, int nlb, int64_t n_back,
                 const int64_t *back, int type, int64_t cap_S, double *S)
{
    const double NA = slc_na_real();
    double *x = NULL, *R = NULL, r1, r2, r3, r4, a, b;
    int64_t i, j, k, sx, sb;
    int c, st = SL_OK;
    if (n < 0 || na < 0 || nlb < 1) return sl_fail(cx, SL_EARG, "mom_score: ungültige Größen");
    if (slc_pruef_prod(cx, "sl_mom_score", "X", n, na, &sx) != SL_OK ||
        slc_pruef_len(cx, "sl_mom_score", "X", n_X, sx) != SL_OK ||
        slc_pruef_prod(cx, "sl_mom_score", "back", n, nlb, &sb) != SL_OK ||
        slc_pruef_len(cx, "sl_mom_score", "back", n_back, sb) != SL_OK ||
        slc_pruef_cap(cx, "sl_mom_score", "S", cap_S, sx) != SL_OK)
        return cx->status;
    if (type == 1 && nlb != 4) return sl_fail(cx, SL_EARG, "mom_score: 13612w verlangt vier Rückblicke");
    x = (double *) malloc(sizeof(double) * (size_t) (n > 0 ? n : 1));
    R = (double *) malloc(sizeof(double) * (size_t) (n > 0 ? n : 1) * (size_t) nlb);
    if (!x || !R) { st = sl_fail(cx, SL_ENOMEM, "mom_score: kein Speicher"); goto done; }
    for (j = 0; j < na; j++) {
        locf_lead_(n, X + j * n, x);
        for (c = 0; c < nlb; c++)
            for (i = 0; i < n; i++) {
                k = back[(int64_t) c * n + i];
                if (k > 0) {
                    a = x[i] / x[k - 1];
                    a = a;
                    b = a - 1.0;
                    R[(int64_t) c * n + i] = b;
                } else R[(int64_t) c * n + i] = NA;
            }
        if (type == 1) {
            for (i = 0; i < n; i++) {
                r1 = 12.0 * R[i]; r1 = r1;
                r2 = 4.0 * R[n + i]; r2 = r2;
                r3 = 2.0 * R[2 * n + i]; r3 = r3;
                r4 = R[3 * n + i];
                a = r1 + r2; a = a;
                b = a + r3; b = b;
                a = b + r4; a = a;
                b = a / 4.0;
                S[j * n + i] = b;
            }
        } else {
            st = slc_r_rowsums(n, nlb, R, 0, 1, S + j * n);
            if (st != SL_OK) { st = sl_fail(cx, SL_ENOMEM, "mom_score: kein Speicher"); goto done; }
        }
        if (sl_interrupted(cx)) { st = SL_EINTR; goto done; }
    }
done:
    free(x); free(R);
    return st;
}

/* seit 1.6.6: Score = w_1 r_1 + w_2 r_2 + ... (Summe von links, Gewichte je Rückblick);
 * Renditen wie sl_mom_score */
int sl_mom_score_w(sl_ctx *cx, int64_t n, int64_t na, int64_t n_X, const double *X, int nlb, int64_t n_back,
                   const int64_t *back, int64_t n_w, const double *w, int64_t cap_S, double *S)
{
    const double NA = slc_na_real();
    double *x = NULL, *R = NULL, a, b, r;
    int64_t i, j, k, sx, sb;
    int c, st = SL_OK;
    if (n < 0 || na < 0 || nlb < 1) return sl_fail(cx, SL_EARG, "mom_score: ungültige Größen");
    if (slc_pruef_prod(cx, "sl_mom_score_w", "X", n, na, &sx) != SL_OK ||
        slc_pruef_len(cx, "sl_mom_score_w", "X", n_X, sx) != SL_OK ||
        slc_pruef_prod(cx, "sl_mom_score_w", "back", n, nlb, &sb) != SL_OK ||
        slc_pruef_len(cx, "sl_mom_score_w", "back", n_back, sb) != SL_OK ||
        slc_pruef_len(cx, "sl_mom_score_w", "w", n_w, nlb) != SL_OK ||
        slc_pruef_cap(cx, "sl_mom_score_w", "S", cap_S, sx) != SL_OK)
        return cx->status;
    x = (double *) malloc(sizeof(double) * (size_t) (n > 0 ? n : 1));
    R = (double *) malloc(sizeof(double) * (size_t) (n > 0 ? n : 1) * (size_t) nlb);
    if (!x || !R) { st = sl_fail(cx, SL_ENOMEM, "mom_score: kein Speicher"); goto done; }
    for (j = 0; j < na; j++) {
        locf_lead_(n, X + j * n, x);
        for (c = 0; c < nlb; c++)
            for (i = 0; i < n; i++) {
                k = back[(int64_t) c * n + i];
                if (k > 0) {
                    a = x[i] / x[k - 1];
                    a = a;
                    b = a - 1.0;
                    R[(int64_t) c * n + i] = b;
                } else R[(int64_t) c * n + i] = NA;
            }
        for (i = 0; i < n; i++) {
            a = w[0] * R[i]; a = a;
            for (c = 1; c < nlb; c++) {
                r = w[c] * R[(int64_t) c * n + i]; r = r;
                b = a + r; a = b;
            }
            S[j * n + i] = a;
        }
        if (sl_interrupted(cx)) { st = SL_EINTR; goto done; }
    }
done:
    free(x); free(R);
    return st;
}

/* seit 1.6.6 (statt der Kalendertage): Rückblicke in Handelstagen je Anlage. M: n × na
 * Handelstage (0/1, spaltenweise; seit 1.7.0 nur aus trading_mask mit der Regel "nur mit Wert": Attribut filled, sonst bei
 * Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag, Zeilen ohne Kurs zählen nicht; bis 1.6.6 schied dieser
 * Kern die Zeilen ohne Kurs selbst aus). Kurs je Zeile = Kurs des letzten Handelstags (davor NA);
 * Rückblick lb: Kurs des Handelstags lb Handelstage vor diesem (zu wenige: NA), also das Ergebnis des letzten
 * Handelstags auf die übrigen Zeilen fortgeschrieben. Renditen und Score wie sl_mom_score (type 0, 1) bzw.
 * sl_mom_score_w (type 2, Gewichte w). */
int sl_mom_score_td(sl_ctx *cx, int64_t n, int64_t na, int64_t n_X, const double *X, int64_t n_M, const int *M,
                    int nlb, const int *lb, int type, int64_t n_w, const double *w, int64_t cap_S, double *S)
{
    const double NA = slc_na_real();
    double *x = NULL, v;
    int64_t *back = NULL, *pos = NULL, i, j, q, sx, nb;
    int c, st = SL_OK;
    if (n < 0 || na < 0 || nlb < 1) return sl_fail(cx, SL_EARG, "mom_score: ungültige Größen");
    if (type == 2 && w == NULL) return sl_fail(cx, SL_EARG, "mom_score: Gewichte fehlen");
    if (slc_pruef_prod(cx, "sl_mom_score_td", "X", n, na, &sx) != SL_OK ||
        slc_pruef_len(cx, "sl_mom_score_td", "X", n_X, sx) != SL_OK ||
        slc_pruef_len(cx, "sl_mom_score_td", "M", n_M, sx) != SL_OK ||
        slc_pruef_len(cx, "sl_mom_score_td", "w", n_w, w != NULL ? nlb : 0) != SL_OK ||
        slc_pruef_cap(cx, "sl_mom_score_td", "S", cap_S, sx) != SL_OK ||
        slc_pruef_prod(cx, "sl_mom_score_td", "back", n, nlb, &nb) != SL_OK)   /* Rückblicke einer Anlage */
        return cx->status;
    for (c = 0; c < nlb; c++)
        if (lb[c] < 1 || lb[c] > MOM_TD_RUECKBLICK_MAX) return sl_fail(cx, SL_EARG, "mom_back: Rückblick außerhalb des Bereichs");
    x = (double *) malloc(sizeof(double) * (size_t) (n > 0 ? n : 1));
    pos = (int64_t *) malloc(sizeof(int64_t) * (size_t) (n > 0 ? n : 1));
    back = (int64_t *) malloc(sizeof(int64_t) * (size_t) (n > 0 ? n : 1) * (size_t) nlb);
    if (!x || !pos || !back) { st = sl_fail(cx, SL_ENOMEM, "mom_score: kein Speicher"); goto done; }
    for (j = 0; j < na; j++) {
        q = 0;
        for (i = 0; i < n; i++) {
            v = X[j * n + i];
            if (M[j * n + i]) { pos[q++] = i; x[i] = v; } else x[i] = NA;
            for (c = 0; c < nlb; c++) back[(int64_t) c * n + i] = q > lb[c] ? pos[q - 1 - lb[c]] + 1 : 0;
        }
        st = type == 2 ? sl_mom_score_w(cx, n, 1, n, x, nlb, nb, back, n_w, w, n, S + j * n)
                       : sl_mom_score(cx, n, 1, n, x, nlb, nb, back, type, n, S + j * n);
        if (st != SL_OK) goto done;
    }
done:
    free(x); free(pos); free(back);
    return st;
}
