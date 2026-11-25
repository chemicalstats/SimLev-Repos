/* core/slc_chk.cpp – Auslöser und Prüfung von Kursreihen (SimLev core, seit 1.6.7; Schnittstelle slc_chk.h)
 * Verfahren:  Rechenfolge der R-Rümpfe von SimLev 1.6.6: rebalance_trigger (compute_rebal_trigger.R; einfacher Auslöser
 *             und combine = "and" in einer Schleife, weil die UND-Schleife mit einem Teil genau den einfachen Auslöser
 *             rechnet) und series_check (data_prep.R; duplicated, is.unsorted, diff, stats::median über sl_r_median,
 *             log und log1p der C-Bibliothek, which.min als erstes Minimum, sign und rle wie R). Der Rücklauf eines
 *             Folgesprungs wird über einen Merker je Sprung übersprungen (linear statt Suche in einer Liste).
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz).
 * Prüfung:    tests/werkzeuge/gleichlauf/chk_fuzz.R gegen R 1.6.6, Katalog (wrapper, daten).
 */
#include "slc_chk.h"
#include "slc_internal.h"
#include "slc_rbase2.h"
#include "slc_ret.h"

#include <algorithm>
#include <math.h>
#include <new>
#include <stdlib.h>
#include <vector>
#include "slc_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto CHK_SPRUNG_NAEHE = 0.02;


namespace {

/* ein Schritt eines Teils (v ohne NA): Referenz setzen (-1), sonst Treffer (1) oder nicht (0). Die eine Stelle der
 * Referenzregel für eigene Auslöser und UND-Gruppen. */
inline int schritt(double v, double *ref, int absolut, double thr, int regel)
{
    if (regel == 1 && !isnan(*ref) && !absolut && *ref == 0)   /* seit 1.6.7: relativ löst der erste Wert != 0 aus */
        return v != 0;
    if (isnan(*ref) || (!absolut && *ref == 0)) {           /* erster Wert; relativ: Referenz 0 durch den ersten Wert != 0 */
        if (isnan(*ref) || v != 0) *ref = v;
        return -1;
    }
    if (absolut) {
        const double a = fabs(*ref), m = a > 1 ? a : 1;
        return fabs(v - *ref) > thr + 1e-12 * m;
    }
    return fabs(v / *ref - 1) > thr + 1e-12;
}


/* sign() wie R */
inline double rsign(double x) { return x != x ? x : (x > 0 ? 1.0 : (x < 0 ? -1.0 : 0.0)); }

/* Fundliste: zählt immer, schreibt nur mit Feldern */
struct Funde {
    int64_t n;
    int32_t *row; int *type; double *value, *info, *info2;
    void add(int64_t r, int t, double v, double i, double i2 = SLR_NA)
    {
        if (row) {
            row[n] = (int32_t) r; type[n] = t; value[n] = v; info[n] = i;
            if (info2) info2[n] = i2;
        }
        ++n;
    }
};

}  // namespace

extern "C" {

int sl_trig_run(sl_ctx *cx, int64_t n, int64_t nleaf, const double *V, const unsigned char *abs, const double *thr,
                const int32_t *grp, int modus, int regel, const int *handel, unsigned char *trig)
{
    if (n < 0 || nleaf < 0 || (nleaf > 0 && (!V || !abs || !thr || !grp)) || (n > 0 && !trig))
        return sl_fail(cx, SL_EARG, "interner Fehler: trig_run: Argumente");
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
        /* seit 1.6.7: eine Zeitschleife über alle Teile; nach jedem Auslöser (eines eigenen Teils oder einer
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

int sl_series_dates(sl_ctx *cx, int64_t n, const double *day, int regel, int64_t *nf, int32_t *row, int *type,
                    double *value, double *info, double *gap)
{
    if (n < 0 || (n > 0 && !day) || !nf || !gap || (row && (!type || !value || !info)))
        return sl_fail(cx, SL_EARG, "interner Fehler: series_dates: Argumente");
    if ((regel & ~(SL_CHK_LUECKE_INFO | SL_CHK_LEER)) != 0)
        return sl_fail(cx, SL_EARG, "interner Fehler: series_dates: Regel %d", regel);
    Funde F = {0, row, type, value, info, NULL};
    if (n == 0 && (regel & SL_CHK_LEER)) {   /* seit 1.6.7: keine Daten als Fund */
        F.add(0, SL_CHK_KEINE_ZEILEN, SLR_NA, SLR_NA);
        *gap = 5;
        *nf = F.n;
        return SL_OK;
    }
    std::vector<int64_t> okd, o;
    std::vector<double> dpos;
    std::vector<unsigned char> dup;
    try { okd.reserve((size_t) n); } catch (...) { return sl_fail(cx, SL_ENOMEM, "series_dates: kein Speicher"); }
    int64_t nna = 0;
    for (int64_t i = 0; i < n; ++i) {
        if (isnan(day[i])) { if (nna++ < SL_CHK_HOECHSTENS) F.add(i + 1, SL_CHK_DATUM_FEHLT, SLR_NA, SLR_NA); }
        else okd.push_back(i);
    }
    const int64_t m = (int64_t) okd.size();
    /* duplicated(dd): zweite und weitere Vorkommen (Gleichheit ==, -0 = 0), in Zeilenfolge */
    try {
        o.resize((size_t) m); dup.assign((size_t) (m > 0 ? m : 1), 0);
        for (int64_t k = 0; k < m; ++k) o[(size_t) k] = k;
        std::stable_sort(o.begin(), o.end(), [&](int64_t a, int64_t b) { return day[okd[(size_t) a]] < day[okd[(size_t) b]]; });
        dpos.reserve((size_t) (m > 0 ? m : 1));
    } catch (...) { return sl_fail(cx, SL_ENOMEM, "series_dates: kein Speicher"); }
    for (int64_t k = 1; k < m; ++k)
        if (day[okd[(size_t) o[(size_t) k]]] == day[okd[(size_t) o[(size_t) k - 1]]]) dup[(size_t) o[(size_t) k]] = 1;
    for (int64_t k = 0; k < m; ++k)
        if (dup[(size_t) k]) F.add(okd[(size_t) k] + 1, SL_CHK_DATUM_DOPPELT, SLR_NA, SLR_NA);
    /* is.unsorted(dd): erste Stelle mit negativem Abstand */
    for (int64_t k = 0; k + 1 < m; ++k)
        if (day[okd[(size_t) k + 1]] - day[okd[(size_t) k]] < 0) {
            F.add(okd[(size_t) k + 1] + 1, SL_CHK_DATUM_UNSORTIERT, SLR_NA, SLR_NA);
            break;
        }
    /* Kalenderlücke: Abstand > max(5, 1.5 * median(positive Abstände)) */
    for (int64_t k = 0; k + 1 < m; ++k) {
        const double g = day[okd[(size_t) k + 1]] - day[okd[(size_t) k]];
        if (!isnan(g) && g > 0) dpos.push_back(g);
    }
    double gp = 5;
    if (!dpos.empty()) {
        double med = 0;
        const int st = sl_r_median((int64_t) dpos.size(), dpos.data(), 0, 0, &med);
        if (st == SL_ENOMEM) return sl_fail(cx, SL_ENOMEM, "series_dates: kein Speicher");
        const double q = 1.5 * med;
        gp = q > 5 ? q : 5;
    }
    for (int64_t k = 0; k + 1 < m; ++k) {
        const double g = day[okd[(size_t) k + 1]] - day[okd[(size_t) k]];
        if (g > gp) {   /* seit 1.6.7 (SL_CHK_LUECKE_INFO) die Tage in info, value NA (bis 1.6.6 in value) */
            if (regel & SL_CHK_LUECKE_INFO) F.add(okd[(size_t) k + 1] + 1, SL_CHK_LUECKE, SLR_NA, g);
            else F.add(okd[(size_t) k + 1] + 1, SL_CHK_LUECKE, g, SLR_NA);
        }
    }
    *gap = gp;
    *nf = F.n;
    return SL_OK;
}

int sl_series_scan(sl_ctx *cx, int64_t n, const double *v, const int *handel, double jump, double revert,
                   int64_t stale, int regel, int64_t *nf, int32_t *row, int *type, double *value, double *info,
                   double *info2, int64_t *summ, int32_t *first, int32_t *last, int *code, int32_t *wo)
{
    if (n < 0 || (n > 0 && !v) || !nf || !summ || !first || !last || !code || !wo ||
        (row && (!type || !value || !info || !info2)))
        return sl_fail(cx, SL_EARG, "interner Fehler: series_scan: Argumente");
    if (regel != 0 && regel != SL_CHK_NICHT_ENDLICH)
        return sl_fail(cx, SL_EARG, "interner Fehler: series_scan: Regel %d", regel);
    const bool endlich = (regel & SL_CHK_NICHT_ENDLICH) != 0;
    Funde F = {0, row, type, value, info, info2};
    *code = 0; *wo = 0; *first = 0; *last = 0;
    for (int k = 0; k < 7; ++k) summ[k] = 0;
    std::vector<int64_t> ok, os, fin;
    std::vector<double> r;
    std::vector<unsigned char> skip;
    try { ok.reserve((size_t) n); } catch (...) { return sl_fail(cx, SL_ENOMEM, "series_scan: kein Speicher"); }
    for (int64_t i = 0; i < n; ++i) if (!isnan(v[i])) ok.push_back(i);
    const int64_t m = (int64_t) ok.size();
    if (m == 0) { summ[1] = n; *nf = 0; return SL_OK; }        /* ohne Werte: missing = Länge, sonst 0 */
    int64_t miss = 0;
    for (int64_t i = ok[0]; i <= ok[(size_t) m - 1]; ++i) miss += isnan(v[i]) ? 1 : 0;
    /* Werte <= 0; seit 1.6.7 (SL_CHK_NICHT_ENDLICH) ±Inf als eigene Fundart (höchstens 20), nicht als Wert <= 0 */
    int64_t npos = 0, ninf = 0;
    for (int64_t i = 0; i < n; ++i) {
        if (endlich && isinf(v[i])) {
            if (ninf++ < SL_CHK_HOECHSTENS) F.add(i + 1, SL_CHK_WERT_NICHT_ENDLICH, v[i], SLR_NA);
        } else if (v[i] <= 0) {
            if (npos++ < SL_CHK_HOECHSTENS) F.add(i + 1, SL_CHK_NICHT_POSITIV, v[i], SLR_NA);
        }
    }
    /* Sprünge zwischen aufeinanderfolgenden vorhandenen Werten (seit 1.6.7 mit SL_CHK_NICHT_ENDLICH zwischen
     * aufeinanderfolgenden endlichen Werten: ein unendlicher Wert ergibt keinen Scheinsprung am Folgetag) */
    if (endlich) {
        try { fin.reserve((size_t) m); } catch (...) { return sl_fail(cx, SL_ENOMEM, "series_scan: kein Speicher"); }
        for (int64_t j = 0; j < m; ++j) if (isfinite(v[ok[(size_t) j]])) fin.push_back(ok[(size_t) j]);
    }
    const std::vector<int64_t> &jv = endlich ? fin : ok;
    const int64_t mj = (int64_t) jv.size();
    try { r.resize((size_t) (mj > 1 ? mj - 1 : 1)); skip.assign((size_t) (mj > 0 ? mj : 1), 0); }
    catch (...) { return sl_fail(cx, SL_ENOMEM, "series_scan: kein Speicher"); }
    const int64_t nr = mj - 1;
    if (nr > 0) {   /* Sprungrendite nur zwischen positiven Werten, sonst NA (gemeinsame Renditefunktion) */
        std::vector<double> vo;
        try { vo.resize((size_t) mj); } catch (...) { return sl_fail(cx, SL_ENOMEM, "series_scan: kein Speicher"); }
        for (int64_t j = 0; j < mj; ++j) vo[(size_t) j] = v[jv[(size_t) j]];
        const int st = sl_ret_quot(cx, nr, vo.data() + 1, 1, vo.data(), 1, SL_RET_POSITIV, NULL, 0, r.data(), NULL);
        if (st != SL_OK) return st;
    }
    static const double cand[18] = {2, 3, 4, 5, 6, 7, 8, 9, 10, 1.0 / 2, 1.0 / 3, 1.0 / 4, 1.0 / 5, 1.0 / 6, 1.0 / 7,
                                    1.0 / 8, 1.0 / 9, 1.0 / 10};
    int64_t n_jump = 0, n_spike = 0, n_split = 0;
    for (int64_t j = 0; j < nr; ++j) {
        SL_POLL(cx, j);
        const double rj = r[(size_t) j];
        if (!(isfinite(rj) && fabs(rj) > jump / 100)) continue;
        if (skip[(size_t) j]) continue;
        ++n_jump;
        const int64_t ri = jv[(size_t) j + 1];
        const double nxt = j + 1 < nr ? r[(size_t) j + 1] : SLR_NA;
        const double x0 = v[jv[(size_t) j]], x1 = v[jv[(size_t) j + 1]];
        const double ratio = x0 / x1;
        int best = -1; double bv = 0;
        for (int c = 0; c < 18; ++c) {
            const double e = fabs(sl_log(ratio / cand[c]));
            if (isnan(e)) continue;
            if (best < 0 || e < bv) { best = c; bv = e; }
        }
        if (best < 0) return sl_fail(cx, SL_EARG, "interner Fehler: series_scan: Verhältnis");
        const double near = cand[best];
        /* !is.na(nxt) && sign(nxt) != sign(r) && |log1p(nxt)| >= revert |log1p(r)| mit R's NA in && */
        bool spike = false;
        if (!isnan(nxt) && rsign(nxt) != rsign(rj)) {
            const double a = fabs(sl_log1p(nxt)), b = revert * fabs(sl_log1p(rj));
            if (isnan(a) || isnan(b)) { *code = 1; *wo = (int32_t) (ri + 1); *nf = F.n; return SL_OK; }
            spike = a >= b;
        }
        if (spike) {
            ++n_spike; skip[(size_t) j + 1] = 1;
            F.add(ri + 1, SL_CHK_SPIKE, v[ri], 100 * rj);
        } else if (fabs(sl_log(ratio / near)) < CHK_SPRUNG_NAEHE) {
            ++n_split;
            F.add(ri + 1, SL_CHK_SPLIT, v[ri], 100 * rj, near);
        } else {
            F.add(ri + 1, SL_CHK_SPRUNG, v[ri], 100 * rj);
        }
    }
    /* stehende Kurse: Folgen mit diff(xs) == 0 über die Zeilen der Maske */
    try { os.reserve((size_t) m); } catch (...) { return sl_fail(cx, SL_ENOMEM, "series_scan: kein Speicher"); }
    if (handel) { for (int64_t i = 0; i < n; ++i) if (handel[i]) os.push_back(i); }
    else os = ok;
    const int64_t ms = (int64_t) os.size();
    int64_t smax = 1, nlang = 0, s = -1;
    for (int64_t i = 0; i + 1 <= ms; ++i) {
        const bool gleich = i + 1 < ms && v[os[(size_t) i + 1]] - v[os[(size_t) i]] == 0;
        if (gleich) { if (s < 0) s = i; continue; }
        if (s >= 0) {                                         /* Folge s .. i - 1 der Differenzen */
            const int64_t e = i - 1, L = e - s + 1;
            if (L + 1 > smax) smax = L + 1;
            if (L + 1 >= stale && nlang++ < SL_CHK_HOECHSTENS)
                F.add(os[(size_t) s] + 1, SL_CHK_STEHEND, v[os[(size_t) e]], (double) (L + 1));
            s = -1;
        }
    }
    summ[0] = m; summ[1] = miss; summ[2] = n_jump; summ[3] = n_spike; summ[4] = n_split; summ[5] = smax; summ[6] = npos;
    *first = (int32_t) (ok[0] + 1); *last = (int32_t) (ok[(size_t) m - 1] + 1);
    *nf = F.n;
    return SL_OK;
}

}  /* extern "C" */
