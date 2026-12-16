/* core/slc_sim_chk.cpp – Auslöser für das Ereignis-Rebalancing (SimLev core, seit 1.7.0; Schnittstelle slc_sim_chk.h)
 * Inhalt:     sl_trig_run (mit dem Schritt schritt).
 * Verfahren:  Rechenfolge des R-Rumpfs von SimLev 1.6.6: rebalance_trigger (frühere Datei compute_rebal_trigger.R;
 *             einfacher Auslöser und combine = "and" in einer Schleife, weil die UND-Schleife mit einem Teil genau den
 *             einfachen Auslöser rechnet).
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz).
 * Prüfung:    tests/werkzeuge/gleichlauf/chk_fuzz.R gegen R 1.6.6, Katalog (wrapper, daten).
 */
#include "slc_sim_chk.h"
#include "slc_kon_chk.h"
#include "slc_gkx_internal.h"

#include <algorithm>
#include <math.h>
#include <new>
#include <stdlib.h>
#include <vector>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto TRIG_TOL = 1e-12;   /* Toleranz des Auslösers (absolut: mal max(1, |Referenz|)) */

namespace {



/* ein Schritt eines Teils (v ohne NA): Referenz setzen (-1), sonst Treffer (1) oder nicht (0). Die eine Stelle der
 * Referenzregel für eigene Auslöser und UND-Gruppen. */
inline int schritt(double v, double *ref, int absolut, double thr, int regel)
{
    if (regel == 1 && !isnan(*ref) && !absolut && *ref == 0)   /* seit 1.7.0: relativ löst der erste Wert != 0 aus */
        return v != 0;
    if (isnan(*ref) || (!absolut && *ref == 0)) {           /* erster Wert; relativ: Referenz 0 durch den ersten Wert != 0 */
        if (isnan(*ref) || v != 0) *ref = v;
        return -1;
    }
    if (absolut) {
        const double a = fabs(*ref), m = a > 1 ? a : 1;
        return fabs(v - *ref) > thr + TRIG_TOL * m;
    }
    return fabs(v / *ref - 1) > thr + TRIG_TOL;
}
}  // namespace
extern "C" {



int sl_trig_run(sl_ctx *cx, int64_t n, int64_t nleaf, int64_t n_V, const double *V, int64_t n_abs,
                const unsigned char *abs, int64_t n_thr, const double *thr, int64_t n_grp, const int32_t *grp,
                int modus, int regel, int64_t n_handel, const int *handel, int64_t cap_trig, unsigned char *trig)
{
    if (n < 0 || nleaf < 0 || (nleaf > 0 && (!V || !abs || !thr || !grp)) || (n > 0 && !trig))
        return sl_fail(cx, SL_EARG, "interner Fehler: trig_run: Argumente");
    int64_t s;
    if (slc_pruef_prod(cx, "sl_trig_run", "V", n, nleaf, &s) != SL_OK ||
        slc_pruef_len(cx, "sl_trig_run", "V", n_V, V ? s : 0) != SL_OK ||
        slc_pruef_len(cx, "sl_trig_run", "abs", n_abs, abs ? nleaf : 0) != SL_OK ||
        slc_pruef_len(cx, "sl_trig_run", "thr", n_thr, thr ? nleaf : 0) != SL_OK ||
        slc_pruef_len(cx, "sl_trig_run", "grp", n_grp, grp ? nleaf : 0) != SL_OK ||
        slc_pruef_len(cx, "sl_trig_run", "handel", n_handel, handel ? n : 0) != SL_OK ||
        slc_pruef_cap(cx, "sl_trig_run", "trig", cap_trig, trig ? n : 0) != SL_OK)
        return cx->status;
    if (modus != SL_TRIG_EIGEN) return sl_fail(cx, SL_EARG, "interner Fehler: trig_run: Modus %d", modus);
    if (regel != 0 && regel != 1) return sl_fail(cx, SL_EARG, "interner Fehler: trig_run: Regel %d", regel);
    for (int64_t j = 0; j < nleaf; ++j)
        if (grp[j] < 0) return sl_fail(cx, SL_EARG, "interner Fehler: trig_run: Gruppe");
    for (int64_t t = 0; t < n; ++t) trig[t] = 0;
    std::vector<double> ref;
    std::vector<int64_t> glied;
    try { ref.assign((size_t) (nleaf > 0 ? nleaf : 1), NAN); glied.reserve((size_t) (nleaf > 0 ? nleaf : 1)); }
    catch (...) { return sl_fail(cx, SL_ENOMEM, "trig_run: kein Speicher"); }
    if (regel == 1) {
        /* seit 1.7.0: eine Zeitschleife über alle Teile; nach jedem Auslöser (eines eigenen Teils oder einer
         * UND-Gruppe) schreiben alle Teile mit Wert ihre Referenz fort (gemeinsamer gehaltener Stand) */
        std::vector<unsigned char> gok;
        int32_t gmax = 0;
        for (int64_t j = 0; j < nleaf; ++j) if (grp[j] > gmax) gmax = grp[j];
        try { gok.assign((size_t) gmax + 1, 0); } catch (...) { return sl_fail(cx, SL_ENOMEM, "trig_run: kein Speicher"); }
        for (int64_t t = 0; t < n; ++t) {
            SL_POLL(cx, t);
            bool hit = false;
            for (int32_t g = 1; g <= gmax; ++g) gok[(size_t) g] = 1;
            for (int64_t j = 0; j < nleaf; ++j) {
                const double v = V[j * n + t];
                const bool gilt = !isnan(v) && !(handel && !handel[t]);
                const int r = gilt ? schritt(v, &ref[(size_t) j], abs[j], thr[j] / 100, 1) : 0;
                if (grp[j] == 0) { if (r == 1) hit = true; }
                else if (r != 1) gok[(size_t) grp[j]] = 0;
            }
            for (int64_t j = 0; j < nleaf && !hit; ++j) if (grp[j] > 0 && gok[(size_t) grp[j]]) hit = true;
            if (!hit) continue;
            trig[t] = 1;
            for (int64_t j = 0; j < nleaf; ++j) {
                const double v = V[j * n + t];
                if (!isnan(v) && !(handel && !handel[t])) ref[(size_t) j] = v;
            }
        }
        return SL_OK;
    }
    /* eigene Auslöser */
    for (int64_t j = 0; j < nleaf; ++j) {
        if (grp[j] != 0) continue;
        const double *v = V + j * n, th = thr[j] / 100;
        double r = NAN;
        for (int64_t t = 0; t < n; ++t) {
            SL_POLL(cx, t);
            if (isnan(v[t]) || (handel && !handel[t])) continue;
            if (schritt(v[t], &r, abs[j], th, 0) == 1) { trig[t] = 1; r = v[t]; }
        }
    }
    /* UND-Gruppen in der Reihenfolge ihres ersten Teils */
    for (int64_t j0 = 0; j0 < nleaf; ++j0) {
        const int32_t g = grp[j0];
        if (g == 0) continue;
        bool neu = true;
        for (int64_t j = 0; j < j0; ++j) if (grp[j] == g) { neu = false; break; }
        if (!neu) continue;
        glied.clear();
        for (int64_t j = j0; j < nleaf; ++j) if (grp[j] == g) glied.push_back(j);
        for (int64_t t = 0; t < n; ++t) {
            SL_POLL(cx, t);
            bool ok = true;
            for (size_t q = 0; q < glied.size(); ++q) {
                const int64_t j = glied[q];
                const double v = V[j * n + t];
                if (isnan(v) || (handel && !handel[t])) { ok = false; continue; }
                if (schritt(v, &ref[(size_t) j], abs[j], thr[j] / 100, 0) != 1) ok = false;
            }
            if (ok) {
                trig[t] = 1;
                for (size_t q = 0; q < glied.size(); ++q) ref[(size_t) glied[q]] = V[glied[q] * n + t];
            }
        }
    }
    return SL_OK;
}
}  // extern "C"
