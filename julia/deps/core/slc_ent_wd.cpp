/* core/slc_ent_wd.cpp – Rechnungen der Entnahmephase (SimLev core, seit 1.7.0; Schnittstelle slc_ent_wd.h)
 * Verfahren:  Rechenfolge der R-Rümpfe von SimLev 1.6.6 (damalige Datei withdrawal.R). .draw_horizon: x[sample(length(x), n, TRUE,
 *             prob)], round(rnorm(n, mean, sd)) zwischen min und max, Dreiecksverteilung a + sqrt(u (b - a) (c - a))
 *             für u < (c - a) / (b - a), sonst b - sqrt((1 - u) (b - a) (b - c)), beide Produkte von links; round wie R
 *             (sl_r_fround, halb gerade); as.integer(pmax(1, ·)). withdrawal_cohorts: Monatsenden, LOCF, Lücken- und
 *             Niveauprüfung als Codes, cumprod(c(1, (1 + v[-1] / 100)^(diff(Tag) / 365.25))), Quotienten der
 *             Monatsenden, take() modulo nm, Produkt je Periode. withdrawal_paths: v[ends[-1]] / v[ends[-n]] je Pfad.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz).
 * Prüfung:    tests/werkzeuge/gleichlauf/entp_fuzz.R und wdp_fuzz.R gegen R 1.6.6, Katalog (entnahme).
 */
#include "slc_ent_wd.h"
#include "slc_gkx_internal.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gka_kal.h"
#include "slc_kon_kal.h"
#include "slc_gre_ret.h"

#include <math.h>
#include <stdio.h>
#include <new>
#include <vector>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto WD_HORIZONT_SPANNE_MAX = 1e6;


namespace {

/* as.integer(pmax(1, v)) für die Werte der Laufzeiten (endlich, höchstens 100 Jahre nach den Prüfungen) */
inline int32_t jahre(double v)
{
    const double m = (isnan(v) || v > 1) ? v : 1.0;   /* pmax(1, v): NaN bleibt */
    return isnan(m) ? INT32_MIN : (int32_t) m;
}

/* Rate in Prozent p. a. als Niveau über die Tage: cumprod(c(1, (1 + v[-1] / 100)^(diff(day) / 365.25))) */
void zins_niveau(int64_t n, const double *day, const double *v, double *out)
{
    if (n < 1) return;
    std::vector<double> b((size_t) n), e((size_t) n), f((size_t) n);
    for (int64_t i = 1; i < n; i++) {
        b[(size_t) i] = 1 + v[i] / 100;
        e[(size_t) i] = (day[i] - day[i - 1]) / 365.25;
    }
    f[0] = 1.0;
    if (n > 1) slc_r_pow_rec(n - 1, b.data() + 1, n - 1, e.data() + 1, f.data() + 1);
    sl_r_cumprod(n, f.data(), out);
}

/* (1 + infl / 100)^ex je Wert (m Werte) */
void zahl_potenz(int64_t m, double infl, const double *ex, double *out)
{
    const double b = 1 + infl / 100;
    if (m > 0) slc_r_pow_rec(1, &b, m, ex, out);
}

/* Quotienten aufeinanderfolgender Werte g (m Werte) nach out (m - 1) */
int kette(sl_ctx *cx, int64_t m, const double *g, double *out)
{
    return m > 1 ? sl_ret_quot(cx, m - 1, m - 1, g + 1, 1, m - 1, g, 1, SL_RET_BRUTTO, 0, NULL, 0, out, NULL) : SL_OK;
}

/* vorhanden, aber nicht endlich oder <= 0 (.wd_check_level); Rückgabe 1-basiert, 0 = keine */
int64_t niveau_schlecht(int64_t m, const double *v)
{
    for (int64_t k = 0; k < m; k++)
        if (!isnan(v[k]) && (!isfinite(v[k]) || v[k] <= 0)) return k + 1;
    return 0;
}

/* Länge eines Felds, das NULL sein darf (dann Länge 0) */
inline int pruef_opt(sl_ctx *cx, const char *fn, const char *feld, const void *p, int64_t ist, int64_t soll)
{
    return slc_pruef_len(cx, fn, feld, ist, p ? soll : 0);
}

}  /* namespace */

int sl_wd_draw_horizon(sl_ctx *cx, sl_rng *rs, int type, int64_t n_par, const double *par, int64_t nv,
                       const double *vals, int64_t n_prob, const double *prob, int64_t n, int32_t *out)
{
    static const char *fn = "sl_wd_draw_horizon";
    int64_t i;
    int st;
    if (pruef_opt(cx, fn, "par", par, n_par, 4) != SL_OK || pruef_opt(cx, fn, "prob", prob, n_prob, nv) != SL_OK)
        return cx->status;
    if (n < 0 || nv < 0 || type < SL_WD_HZ_FIXED || type > SL_WD_HZ_SAMPLE || (type != SL_WD_HZ_FIXED && rs == NULL) ||
        (type == SL_WD_HZ_FIXED && nv < 1) || ((type == SL_WD_HZ_DISCRETE || type == SL_WD_HZ_SAMPLE) && nv < 1) ||
        (type != SL_WD_HZ_FIXED && type != SL_WD_HZ_SAMPLE && type != SL_WD_HZ_DISCRETE && par == NULL))
        return sl_fail(cx, SL_EARG, "interner Fehler: wd_draw_horizon");
    /* Bereiche der Umwandlung nach int32 (jahre): gezogene bzw. gerundete Werte liegen höchstens bei max bzw. dem
     * größten Wert von vals */
    if (type == SL_WD_HZ_FIXED || type == SL_WD_HZ_DISCRETE || type == SL_WD_HZ_SAMPLE) {
        const int64_t nb = type == SL_WD_HZ_FIXED ? 1 : nv;
        for (i = 0; i < nb; i++)
            if (!isnan(vals[i]) && !(vals[i] <= (double) INT32_MAX)) {
                char nm[48];
                snprintf(nm, sizeof nm, "vals[%lld]", (long long) i);
                return slc_pruef_bereich(cx, fn, nm, vals[i], 0, "(-Inf, 2147483647]");
            }
    } else if (slc_pruef_bereich(cx, fn, "par[1] (max)", par[1], par[1] <= (double) INT32_MAX, "(-Inf, 2147483647]") !=
                   SL_OK ||
               (type == SL_WD_HZ_TRIANGULAR &&
                slc_pruef_bereich(cx, fn, "par[2] (mode)", par[2], par[0] <= par[2] && par[2] <= par[1],
                                  "[par[0], par[1]] (min, max)") != SL_OK))
        return cx->status;
    try {
        if (type == SL_WD_HZ_FIXED) {
            for (i = 0; i < n; i++) out[i] = jahre(vals[0]);
            return SL_OK;
        }
        if (type == SL_WD_HZ_UNIFORM || type == SL_WD_HZ_DISCRETE || type == SL_WD_HZ_SAMPLE) {
            std::vector<double> x;
            const double *xs = vals;
            int64_t len = nv;
            if (type == SL_WD_HZ_UNIFORM) {                    /* seq(min, max) ganzer Jahre */
                const double lo = par[0], hi = par[1];
                if (!isfinite(lo) || !isfinite(hi) || !(hi >= lo) || hi - lo > WD_HORIZONT_SPANNE_MAX)
                    return sl_fail(cx, SL_EARG, "interner Fehler: wd_draw_horizon");
                len = (int64_t) (hi - lo) + 1;
                x.resize((size_t) len);
                for (i = 0; i < len; i++) x[(size_t) i] = lo + (double) i;
                xs = x.data();
            }
            std::vector<int32_t> ix((size_t) (n > 0 ? n : 1));
            st = sl_sample(cx, rs, len, n, 1, (type == SL_WD_HZ_DISCRETE && prob != NULL) ? nv : 0,
                           type == SL_WD_HZ_DISCRETE ? prob : NULL, ix.data());
            if (st != SL_OK) return st;
            for (i = 0; i < n; i++) out[i] = jahre(xs[ix[(size_t) i] - 1]);
            return SL_OK;
        }
        std::vector<double> z((size_t) (n > 0 ? n : 1));
        if (type == SL_WD_HZ_NORMAL) {
            const double lo = par[0], hi = par[1];
            st = sl_rnorm(cx, rs, n, par[2], par[3], z.data());
            if (st != SL_OK) return st;
            for (i = 0; i < n; i++) {
                double v = sl_r_fround(z[(size_t) i], 0.0);
                v = lo > v ? lo : v;          /* pmax(min, v) */
                v = hi < v ? hi : v;          /* pmin(max, v) */
                out[i] = jahre(v);
            }
            return SL_OK;
        }
        /* triangular */
        st = sl_runif(cx, rs, n, 0.0, 1.0, z.data());
        if (st != SL_OK) return st;
        {
            const double a = par[0], b = par[1], c = par[2];
            if (!isfinite(a) || !isfinite(b) || !isfinite(c)) return sl_fail(cx, SL_EARG, "interner Fehler: wd_draw_horizon");
            if (b == a) {
                for (i = 0; i < n; i++) out[i] = jahre(a);
                return SL_OK;
            }
            const double f = (c - a) / (b - a);
            for (i = 0; i < n; i++) {
                const double u = z[(size_t) i];
                const double v = u < f ? a + sqrt(u * (b - a) * (c - a)) : b - sqrt((1 - u) * (b - a) * (b - c));
                out[i] = jahre(sl_r_fround(v, 0.0));
            }
        }
        return SL_OK;
    } catch (const std::bad_alloc &) {
        return sl_fail(cx, SL_ENOMEM, "kein Speicher (wd_draw_horizon)");
    }
}

int sl_wd_monthly(sl_ctx *cx, int64_t n, const double *day, int64_t n_price, const double *price, int infl_mode,
                  int64_t n_infl, const double *infl, double infl_zahl, int64_t n_cape, const double *cape,
                  int64_t n_brate, const double *brate, int regel, int64_t *ne, int64_t *ends, int64_t cap_mret,
                  double *mret, int64_t cap_minf, double *minf, double *mcape, double *mbrate, int *code, int64_t *bad,
                  int *jahresdaten, int64_t cap_luecke, int64_t *luecke)
{
    static const char *fn = "sl_wd_monthly";
    int64_t i, k, m = 0;
    int st;
    *ne = 0; *code = SL_WD_GUT; *bad = 0; *jahresdaten = 0;
    if (slc_pruef_len(cx, fn, "price", n_price, n) != SL_OK || pruef_opt(cx, fn, "infl", infl, n_infl, n) != SL_OK ||
        pruef_opt(cx, fn, "cape", cape, n_cape, n) != SL_OK || pruef_opt(cx, fn, "brate", brate, n_brate, n) != SL_OK ||
        slc_pruef_cap(cx, fn, "mret", cap_mret, n > 0 ? n - 1 : 0) != SL_OK ||
        slc_pruef_cap(cx, fn, "minf", cap_minf, n > 0 ? n - 1 : 0) != SL_OK ||
        slc_pruef_cap(cx, fn, "luecke", cap_luecke, luecke ? 2 : 0) != SL_OK)
        return cx->status;
    if (luecke) luecke[0] = luecke[1] = 0;
    if (n < 0 || regel != 0 || infl_mode < SL_WD_INFL_KEINE || infl_mode > SL_WD_INFL_ZAHL ||
        (n && (!day || !price || !ends)) ||
        (n && (infl_mode == SL_WD_INFL_NIVEAU || infl_mode == SL_WD_INFL_RATE) && !infl))
        return sl_fail(cx, SL_EARG, "interner Fehler: wd_monthly");
    if (n == 0) return SL_OK;
    try {
        std::vector<double> px((size_t) n), iv, g((size_t) n), cpi((size_t) n);
        std::vector<int> fehlt((size_t) n), ifehlt;
        std::vector<int64_t> key((size_t) n);
        if ((st = sl_kal_spalte(cx, n, price, SL_ROLLE_KURS, SL_FUELL_LOCF, px.data(), fehlt.data())) != SL_OK) return st;
        if ((st = sl_kal_period_last(cx, n, day, SL_KAL_MONAT, ends, &m)) != SL_OK) return st;
        *ne = m;
        for (k = 0; k < m; k++) g[(size_t) k] = day[ends[k] - 1];
        if ((st = sl_kal_key(cx, m, g.data(), SL_KAL_MONAT, key.data())) != SL_OK) return st;
        for (k = 0; k + 1 < m; k++)
            if (key[(size_t) k + 1] - key[(size_t) k] != 1) break;
        if (k + 1 < m) {                                         /* Monatslücke */
            std::vector<double> d((size_t) m - 1);
            double med;
            for (i = 0; i + 1 < m; i++) d[(size_t) i] = (double) (key[(size_t) i + 1] - key[(size_t) i]);
            if (sl_r_median(m - 1, d.data(), 0, 1, &med) == SL_ENOMEM) return sl_fail(cx, SL_ENOMEM, "kein Speicher (wd_monthly)");
            *code = SL_WD_MONATSLUECKE; *bad = k + 1; *jahresdaten = med >= 12;
            return SL_OK;
        }
        for (k = 0; k < m; k++) {
            g[(size_t) k] = px[(size_t) ends[k] - 1];
            if (luecke) luecke[0] += fehlt[(size_t) ends[k] - 1] != 0;
        }
        if ((*bad = niveau_schlecht(m, g.data())) != 0) { *code = SL_WD_NIVEAU_KURS; return SL_OK; }
        if (infl_mode == SL_WD_INFL_NIVEAU || infl_mode == SL_WD_INFL_RATE) {
            iv.resize((size_t) n); ifehlt.resize((size_t) n);
            if ((st = sl_kal_spalte(cx, n, infl, SL_ROLLE_STUFE, SL_FUELL_LOCF, iv.data(), ifehlt.data())) != SL_OK) return st;
            if (luecke) for (k = 0; k < m; k++) luecke[1] += ifehlt[(size_t) ends[k] - 1] != 0;
        }
        if (infl_mode == SL_WD_INFL_NIVEAU) {
            for (k = 0; k < m; k++) cpi[(size_t) k] = iv[(size_t) ends[k] - 1];
            if ((*bad = niveau_schlecht(m, cpi.data())) != 0) { *code = SL_WD_NIVEAU_INDEX; return SL_OK; }
        } else if (infl_mode == SL_WD_INFL_RATE) {
            std::vector<double> lv((size_t) n);
            zins_niveau(n, day, iv.data(), lv.data());
            for (k = 0; k < m; k++) cpi[(size_t) k] = lv[(size_t) ends[k] - 1];
        } else if (infl_mode == SL_WD_INFL_ZAHL) {
            std::vector<double> ex((size_t) m);
            for (k = 0; k < m; k++) ex[(size_t) k] = (day[ends[k] - 1] - day[ends[0] - 1]) / 365.25;
            zahl_potenz(m, infl_zahl, ex.data(), cpi.data());
        } else {
            for (k = 0; k < m; k++) cpi[(size_t) k] = 1;
        }
        if ((st = kette(cx, m, g.data(), mret)) != SL_OK) return st;
        if ((st = kette(cx, m, cpi.data(), minf)) != SL_OK) return st;
        if (infl_mode == SL_WD_INFL_RATE)
            for (k = 0; k + 1 < m; k++)
                if (!isfinite(minf[k]) || minf[k] <= 0) { *code = SL_WD_RATE_FAKTOR; return SL_OK; }
        const double *zus[2] = {cape, brate};
        double *ziel[2] = {mcape, mbrate};
        for (i = 0; i < 2; i++) {
            if (!zus[i] || !ziel[i]) continue;
            std::vector<double> w((size_t) n);
            if ((st = sl_kal_spalte(cx, n, zus[i], SL_ROLLE_STUFE, SL_FUELL_LOCF, w.data(), NULL)) != SL_OK) return st;
            for (k = 0; k < m; k++) ziel[i][k] = w[(size_t) ends[k] - 1];
        }
        return SL_OK;
    } catch (const std::bad_alloc &) {
        return sl_fail(cx, SL_ENOMEM, "kein Speicher (wd_monthly)");
    }
}

int sl_wd_cohorts(sl_ctx *cx, int64_t nm, const double *mret, int64_t n_minf, const double *minf, int64_t n_mcape,
                  const double *mcape, int64_t n_mbrate, const double *mbrate, int64_t len_m, int mpp, int step12,
                  int wrap, int64_t *ns, int64_t *starts, int64_t cap_R, double *R, int64_t cap_I, double *I,
                  int64_t cap_C, double *C, int64_t cap_B, double *B)
{
    static const char *fn = "sl_wd_cohorts";
    int64_t s, j, p, q, c = 0, np;
    *ns = 0;
    if (nm < 0 || len_m < 1 || mpp < 1 || len_m % mpp != 0 || (nm && (!mret || !minf || !starts)))
        return sl_fail(cx, SL_EARG, "interner Fehler: wd_cohorts");
    {
        /* Zähllauf der Kohorten (wie unten), dann die Längen */
        int64_t nk = 0, need = 0;
        for (s = 1; s <= nm; s += step12 ? 12 : 1)
            if (wrap || s + len_m - 1 <= nm) nk++;
        if (slc_pruef_len(cx, fn, "minf", n_minf, nm) != SL_OK ||
            pruef_opt(cx, fn, "mcape", mcape, n_mcape, nm + 1) != SL_OK ||
            pruef_opt(cx, fn, "mbrate", mbrate, n_mbrate, nm + 1) != SL_OK ||
            slc_pruef_prod(cx, fn, "R", len_m / mpp, nk, &need) != SL_OK ||
            slc_pruef_cap(cx, fn, "R", cap_R, R ? need : 0) != SL_OK ||
            slc_pruef_cap(cx, fn, "I", cap_I, R && I ? need : 0) != SL_OK ||
            slc_pruef_cap(cx, fn, "C", cap_C, R && C ? need : 0) != SL_OK ||
            slc_pruef_cap(cx, fn, "B", cap_B, R && B ? need : 0) != SL_OK)
            return cx->status;
    }
    for (s = 1; s <= nm; s += step12 ? 12 : 1)
        if (wrap || s + len_m - 1 <= nm) starts[c++] = s;
    *ns = c;
    if (!R) return SL_OK;
    if (!I) return sl_fail(cx, SL_EARG, "interner Fehler: wd_cohorts");
    np = len_m / mpp;
    try {
        std::vector<double> br((size_t) mpp), bi((size_t) mpp);
        for (j = 0; j < c; j++) {
            SL_POLL(cx, j);
            for (p = 0; p < np; p++) {
                const int64_t t0 = starts[j] - 1 + p * mpp, o = p + np * j;
                if (mpp == 1) {
                    R[o] = mret[t0 % nm]; I[o] = minf[t0 % nm];
                } else {
                    for (q = 0; q < mpp; q++) {
                        br[(size_t) q] = mret[(t0 + q) % nm]; bi[(size_t) q] = minf[(t0 + q) % nm];
                    }
                    R[o] = sl_r_prod(mpp, br.data(), 0); I[o] = sl_r_prod(mpp, bi.data(), 0);
                }
                if (C && mcape) C[o] = mcape[t0 % nm];
                if (B && mbrate) B[o] = mbrate[t0 % nm];
            }
        }
        return SL_OK;
    } catch (const std::bad_alloc &) {
        return sl_fail(cx, SL_ENOMEM, "kein Speicher (wd_cohorts)");
    }
}

int sl_wd_path_periods(sl_ctx *cx, int64_t n, const double *day, int64_t ne, const int64_t *ends, int mode,
                       int64_t n_v, const double *v, int64_t cap_out, double *out, int *bad)
{
    static const char *fn = "sl_wd_path_periods";
    int64_t k;
    int st;
    *bad = 0;
    if (pruef_opt(cx, fn, "v", v, n_v, n) != SL_OK ||
        slc_pruef_cap(cx, fn, "out", cap_out, ne > 1 ? ne - 1 : 0) != SL_OK)
        return cx->status;
    if (n < 0 || ne < 0 || mode < SL_WD_PFAD_NIVEAU || mode > SL_WD_PFAD_BEGINN || (ne && (!ends || !v || !out)) ||
        (mode == SL_WD_PFAD_RATE && n && !day))
        return sl_fail(cx, SL_EARG, "interner Fehler: wd_path_periods");
    for (k = 0; k < ne; k++)
        if (ends[k] < 1 || ends[k] > n) return sl_fail(cx, SL_EARG, "interner Fehler: wd_path_periods: ends");
    if (ne < 2) return SL_OK;
    try {
        std::vector<double> g((size_t) ne);
        if (mode == SL_WD_PFAD_BEGINN) {
            for (k = 0; k + 1 < ne; k++) out[k] = v[ends[k] - 1];
            return SL_OK;
        }
        if (mode == SL_WD_PFAD_RATE) {
            std::vector<double> lv((size_t) n);
            zins_niveau(n, day, v, lv.data());
            for (k = 0; k < ne; k++) g[(size_t) k] = lv[(size_t) ends[k] - 1];
        } else {
            for (k = 0; k < ne; k++) g[(size_t) k] = v[ends[k] - 1];
        }
        if ((st = kette(cx, ne, g.data(), out)) != SL_OK) return st;
        for (k = 0; k + 1 < ne; k++)
            if (!isfinite(out[k]) || out[k] <= 0) { *bad = 1; break; }
        return SL_OK;
    } catch (const std::bad_alloc &) {
        return sl_fail(cx, SL_ENOMEM, "kein Speicher (wd_path_periods)");
    }
}

int sl_wd_infl_const(sl_ctx *cx, int64_t ne, const double *day_ends, double infl, int64_t cap_f, double *f)
{
    int64_t k;
    if (slc_pruef_cap(cx, "sl_wd_infl_const", "f", cap_f, ne > 1 ? ne - 1 : 0) != SL_OK) return cx->status;
    if (ne < 0 || (ne > 1 && (!day_ends || !f))) return sl_fail(cx, SL_EARG, "interner Fehler: wd_infl_const");
    if (ne < 2) return SL_OK;
    try {
        std::vector<double> ex((size_t) ne - 1);
        for (k = 0; k + 1 < ne; k++) ex[(size_t) k] = (day_ends[k + 1] - day_ends[k]) / 365.25;
        zahl_potenz(ne - 1, infl, ex.data(), f);
        return SL_OK;
    } catch (const std::bad_alloc &) {
        return sl_fail(cx, SL_ENOMEM, "kein Speicher (wd_infl_const)");
    }
}
