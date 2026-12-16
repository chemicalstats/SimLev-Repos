/* core/slc_kon_idx.cpp – gehebelte Reihe (series_leverage) (SimLev core, seit 1.7.0; Schnittstelle slc_kon_idx.h)
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz).
 * Prüfung:    tests/werkzeuge/gleichlauf/idx_fuzz.R gegen R 1.6.6, Katalog.
 *
 * Inhalt:     sl_idx_leverage.
 */
#include "slc_kon_idx.h"
#include "slc_idx_idx.h"
#include "slc_gka_kal.h"
#include "slc_gre_ret.h"
#include "slc_gkx_internal.h"

#include <stdlib.h>

#define IDX_POLL(cx, i, st) \
    do { if ((((i) + 1) & 0xFFFF) == 0 && sl_interrupted(cx)) { (st) = SL_EINTR; goto ende; } } while (0)

/* max(a, b) wie R max() über zwei Zahlen ohne NA: bei Gleichheit (auch +0/-0) bleibt a */
static inline double rmax2_(double a, double b) { return b > a ? b : a; }

int sl_idx_leverage(sl_ctx *cx, int64_t n, const double *idx, int64_t n_day, const double *day, int64_t n_rt,
                    const double *rt, int64_t n_handel, const int *handel, double leverage, double expense,
                    double spread, double start, double *out)
{
    int64_t k, lt = 0;
    int st, ko = 0;
    double L = leverage, mh = rmax2_(L - 1, 0) + rmax2_(-L, 0), *v = NULL;
    if (n < 0 || (n && (!idx || !day || !rt || !out))) return sl_fail(cx, SL_EARG, "interner Fehler: idx_leverage");
    if (slc_pruef_len(cx, "sl_idx_leverage", "day", n_day, day != NULL ? n : 0) != SL_OK ||
        slc_pruef_len(cx, "sl_idx_leverage", "rt", n_rt, rt != NULL ? n : 0) != SL_OK ||
        slc_pruef_len(cx, "sl_idx_leverage", "handel", n_handel, handel != NULL ? n : 0) != SL_OK)
        return cx->status;
    if (!n) return SL_OK;
    v = (double *) malloc(sizeof(double) * (size_t) n);
    if (!v) return sl_fail(cx, SL_ENOMEM, "idx_leverage: kein Speicher");
    st = sl_kal_spalte(cx, n, idx, SL_ROLLE_KURS, SL_FUELL_LOCF, v, NULL);
    if (st != SL_OK) goto ende;
    /* Kursrenditen v[k] / v[k - 1] - 1 (gemeinsame Renditefunktion) in out[1 ... n - 1]; mit handel je Handelstag
     * gegen den letzten Handelstag davor (Zeile 1 zählt als Anfang) */
    if (!handel) {
        if (n > 1 && (st = sl_ret_quot(cx, n - 1, n - 1, v + 1, 1, n - 1, v, 1, SL_RET_EINFACH, 0, NULL, 0, out + 1,
                                       NULL)) != SL_OK)
            goto ende;
    } else {
        for (k = 1; k < n; k++) {
            if (!handel[k]) { out[k] = 0.0; continue; }
            if ((st = sl_ret_quot(cx, 1, 1, v + k, 1, 1, v + lt, 1, SL_RET_EINFACH, 0, NULL, 0, out + k, NULL))
                != SL_OK)
                goto ende;
            lt = k;
        }
        lt = 0;
    }
    for (k = 0; k < n; k++) {
        double r = 0.0;
        IDX_POLL(cx, k, st);
        if (k && (!handel || handel[k])) {
            double dd = day[k] - day[handel ? lt : k - 1], x = out[k];
            r = ((L * x) + ((1 - L) * rt[k] / 100 * dd / 360)) - expense / 100 * dd / 365 - spread / 100 * mh * dd / 360;
            lt = k;
        }
        if (!ko && r <= -1) ko = 1;
        out[k] = 1 + (ko ? -1.0 : r);
    }
    index_(n, out, start, out);
    for (k = 0; k < n; k++) if (out[k] < 0) out[k] = 0;
ende:
    free(v);
    return st;
}
