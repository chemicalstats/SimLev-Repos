/* core/slc_sze_scen.cpp – Kennzahlen der Szenarioanalyse und Copula-Szenarien (SimLev core, seit 1.7.0; Schnittstelle
 * slc_sze_scen.h). Rechenweg von SimLev 1.6.6 (R scenario_crisis, scenario_copula, scenario_entropy_pooling), Ausdruck
 * für Ausdruck.
 */
#include "slc_sze_scen.h"
#include "slc_abh_scen.h"
#include "slc_gnu_scen.h"
#include "slc_por_scen.h"
#include "slc_abh_dep.h"
#include "slc_gkx_internal.h"
#include "slc_gla_linalg.h"
#include "slc_gop_opt.h"
#include "slc_gka_prep.h"
#include "slc_gpa_prep.h"
#include "slc_ind_prep.h"
#include "slc_gel_rbase.h"
#include "slc_gka_rbase.h"
#include "slc_gla_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gop_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gre_ret.h"

#include <float.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"

#ifndef SL_SCEN_MAXDRAW
#endif
namespace {



/* Kursquotienten out[i] = b[i sb] / a[i sa] (sweep(..., "/")) nur über die gemeinsame Renditefunktion (slc_gre_ret.cpp,
 * Bruttoquotient, fehlende Werte nach IEEE); Argumente fest, kein Fehler möglich */
inline void scen_quot(sl_ctx *cx, int64_t m, const double *b, int64_t sb, const double *a, int64_t sa, double *out)
{
    if (m > 0) (void) sl_ret_quot(cx, m, b, sb, a, sa, SL_RET_BRUTTO, NULL, 0, out, NULL);
}

/* min() wie R: fehlend, sobald ein Wert fehlt, sonst das kleinste; leer: Inf */
double rmin(int64_t n, const double *x)
{
    double s = INFINITY;
    for (int64_t i = 0; i < n; i++) {
        if (x[i] != x[i]) return x[i];
        if (x[i] < s) s = x[i];
    }
    return s;
}
}  // namespace
extern "C" {

int sl_scen_crisis(sl_ctx *cx, int64_t n, int64_t k, const double *P, const double *day, const double *w, int64_t nc,
                   const double *cs, const double *ce, int rebalance, const unsigned char *handel, unsigned char *ok,
                   int32_t *se, double *res)
{
    double *wn, *buf, *A, *port, *cm, *g, sw;
    int64_t *jz, i, j, c, nz = 0;
    if (n < 1 || k < 1 || nc < 0 || handel != NULL || n > INT32_MAX || k > INT32_MAX)
        return sl_fail(cx, SL_EARG, "interner Fehler: scen_crisis");
    wn = (double *) malloc((size_t) (2 * k + 1) * sizeof(double));
    jz = (int64_t *) malloc((size_t) (k + 1) * sizeof(int64_t));
    buf = (double *) malloc((size_t) (n * k + 4 * n + 4) * sizeof(double));
    if (!wn || !jz || !buf) { free(wn); free(jz); free(buf); return sl_fail(cx, SL_ENOMEM, "scen_crisis: kein Speicher"); }
    A = buf; port = A + n * k; cm = port + n + 1; g = cm + n + 1;
    sw = sl_r_sum(k, w, 0);                              /* w <- weights / sum(weights) */
    for (j = 0; j < k; j++) {
        const double wj = w[j] / sw;
        if (wj != 0) { jz[nz] = j; wn[nz] = wj; nz++; }
    }
    for (c = 0; c < nc; c++) {
        int64_t s = -1, e = -1, m, mz;
        double *r = res + c;
        ok[c] = 0; se[c] = se[c + nc] = 0;
        for (j = 0; j < 4 + k; j++) r[nc * j] = SLR_NA;
        for (i = 0; i < n; i++) if (day[i] >= cs[c]) { s = i; break; }
        for (i = n - 1; i >= 0; i--) if (day[i] <= ce[c]) { e = i; break; }
        if (s < 0 || e < 0 || e <= s) continue;
        {
            int na = 0;
            for (j = 0; j < nz && !na; j++) na = P[s + n * jz[j]] != P[s + n * jz[j]];
            if (na) continue;
        }
        ok[c] = 1; se[c] = (int32_t) (s + 1); se[c + nc] = (int32_t) (e + 1);
        m = e - s + 1;
        /* Portfolio im Fenster: rel = P[s..e, ] / P[s, ]; mit Umschichtung cumprod(c(1, (rel[t] / rel[t-1]) %*% w)) */
        if (rebalance) {
            mz = m - 1;
            for (j = 0; j < nz; j++) {
                const double *Pj = P + n * jz[j];
                scen_quot(cx, m, Pj + s, 1, Pj + s, 0, port);           /* rel = P[s..e] / P[s] (port als Puffer) */
                scen_quot(cx, mz, port + 1, 1, port, 1, A + mz * j);   /* rel[t] / rel[t - 1] */
            }
            sl_matmul((int) mz, (int) nz, 1, A, wn, g + 1);
            g[0] = 1.0;
            sl_r_cumprod(m, g, port);
        } else {
            for (j = 0; j < nz; j++) {
                const double *Pj = P + n * jz[j];
                scen_quot(cx, m, Pj + s, 1, Pj + s, 0, A + m * j);
            }
            sl_matmul((int) m, (int) nz, 1, A, wn, port);
        }
        sl_r_cummax(m, port, cm);
        for (i = 0; i < m; i++) g[i] = (port[i] / cm[i]) - 1;
        const double dd = rmin(m, g), pend = port[m - 1];
        r[0] = 100 * (pend - 1);
        r[nc] = 100 * dd;
        /* Erholung (Kaufen und Halten ab Fensterbeginn): erstes t >= e mit (P[t, ] / P[s, ]) %*% w >= 1 */
        mz = n - e;
        for (j = 0; j < nz; j++) {
            const double *Pj = P + n * jz[j];
            scen_quot(cx, mz, Pj + e, 1, Pj + s, 0, A + mz * j);
        }
        sl_matmul((int) mz, (int) nz, 1, A, wn, g);
        for (i = 0; i < mz; i++) if (g[i] >= 1) { r[2 * nc] = day[e + i] - day[e]; break; }
        if (rebalance) {
            /* port_end * cumprod(c(1, (P[t, ] / P[t - 1, ]) %*% w)) ab e */
            const int64_t q = n - 1 - e;
            if (q > 0) {
                for (j = 0; j < nz; j++) {
                    const double *Pj = P + n * jz[j];
                    scen_quot(cx, q, Pj + e + 1, 1, Pj + e, 1, A + q * j);
                }
                sl_matmul((int) q, (int) nz, 1, A, wn, cm + 1);
            }
            cm[0] = 1.0;
            sl_r_cumprod(q + 1, cm, g);
            for (i = 0; i <= q; i++) if ((pend * g[i]) >= 1) { r[3 * nc] = day[e + i] - day[e]; break; }
        }
        for (j = 0; j < k; j++) {
            double qj;
            scen_quot(cx, 1, P + e + n * j, 0, P + s + n * j, 0, &qj);
            r[nc * (4 + j)] = 100 * (qj - 1);
        }
        if (sl_interrupted(cx)) { free(wn); free(jz); free(buf); return SL_EINTR; }
    }
    free(wn); free(jz); free(buf);
    return SL_OK;
}
}  // extern "C"
