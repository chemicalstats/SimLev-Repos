/* core/slc_sim_eingang.cpp – Eingangsprüfungen der Tagesengine, ihrer Vorbereitung und Auswertung (SimLev core,
 * Bereich SIM; Schnittstelle, Verfahren und Konstanten in slc_sim_eingang.h)
 * Inhalt:     sl_sim_pruef_engine, sl_sim_pruef_static, sl_sim_pruef_eval, sl_sim_pruef_xirr, sl_sim_pruef_sched,
 *             sl_sim_pruef_wrapper_nav (mit den Hilfen feld, zeiger, nneg, termine).
 * Regeln:     Die Engine-Köpfe liefern nur die Konstanten (Aufzählungen); diese Einheit ruft keine Funktion der Engine
 *             und legt keine Vorlage an, damit keine zweite Fassung einer Funktion der Engine entsteht.
 */
#include "slc_sim_eingang.h"
#include "slc_gkx_internal.h"
#include "slk_sim_engine.h"   /* AI_N, AD_N, CI_N, CD_N, TT_N; über slk_sim_prepare.h PI_*, PD_N, SI_* */

namespace {

/* Zahl mindestens 0 */
int nneg(sl_ctx *cx, const char *fn, const char *arg, int64_t wert)
{
    return slc_pruef_bereich(cx, fn, arg, (double) wert, wert >= 0, "[0, Inf)");
}

/* Zahl in [0, 2^31 - 1]: Tage, deren Nummern die Engine in 32-Bit-Feldern ablegt (Ereignisse, Abbruch, Startindizes
 * der Anlagen, längste Drawdown-Phase), und die Zahl der Anlagen (int in der Engine) */
int n32(sl_ctx *cx, const char *fn, const char *arg, int64_t wert)
{
    return slc_pruef_bereich(cx, fn, arg, (double) wert, wert >= 0 && wert <= INT32_MAX, "[0, 2147483647]");
}

/* Feld: fehlend nur mit n = 0; vorhanden genau soll Werte; Pflichtfeld: soll auch ohne Feld (bei soll > 0 Fehler) */
int feld(sl_ctx *cx, const char *fn, const char *name, sl_sim_feld f, int64_t soll, int pflicht)
{
    if (slc_pruef_len(cx, fn, name, f.n, f.da || pflicht ? soll : 0) != SL_OK) return cx->status;
    if (!f.da && pflicht && soll > 0) return slc_pruef_len(cx, fn, name, 0, soll);
    return SL_OK;
}

/* Feld, dessen Zahl der Werte der Aufrufer selbst angibt (mindestens 0): fehlend nur mit 0 */
int frei(sl_ctx *cx, const char *fn, const char *arg, const char *name, sl_sim_feld f)
{
    if (nneg(cx, fn, arg, f.n) != SL_OK) return cx->status;
    return f.da ? SL_OK : slc_pruef_len(cx, fn, name, f.n, 0);
}

/* Zeigerfeld mit zahl Zeigern zu n Werten (cap: mindestens n); je: jeder Zeiger nicht NULL */
int zeiger(sl_ctx *cx, const char *fn, const char *name, const char *name_k, const char *name_je, sl_sim_zeiger z,
           int64_t zahl, int64_t n, int pflicht, int je, int cap)
{
    const sl_sim_feld f = {z.da, z.np};
    if (feld(cx, fn, name, f, zahl, pflicht) != SL_OK) return cx->status;
    if (slc_pruef_bereich(cx, fn, name_k, (double) z.k, z.k >= 0 && z.k <= z.np, "[0, np]") != SL_OK)
        return cx->status;
    if (je && slc_pruef_len(cx, fn, name_k, z.k, z.np) != SL_OK) return cx->status;
    if (cap) return slc_pruef_cap(cx, fn, name_je, z.n_je, z.k > 0 ? n : 0);
    return slc_pruef_len(cx, fn, name_je, z.n_je, z.k > 0 ? n : 0);
}

/* Termine eines Plans (wie sched_of): si SI_N Werte; days nd Werte (fehlend nur mit 0); dcode fehlend oder nd Werte,
 * Pflicht, wenn dates_flags sie liest (on, has_days, Anker am Anfang) */
int termine(sl_ctx *cx, const char *fn, const char *f_nd, const char *f_days, const char *f_dcode, const int32_t *si,
            sl_sim_feld days, sl_sim_feld dcode)
{
    using namespace simlev_prepare;
    if (nneg(cx, fn, f_nd, days.n) != SL_OK) return cx->status;
    if (!days.da && days.n > 0) return slc_pruef_len(cx, fn, f_days, 0, days.n);
    const int gelesen = si[SI_ON] && si[SI_HAS_DAYS] && !si[SI_END];
    return feld(cx, fn, f_dcode, dcode, days.n, gelesen);
}

/* rf mit n Werten (beliebig) */
int rf(sl_ctx *cx, const char *fn, sl_sim_feld f)
{
    return frei(cx, fn, "n_rf", "rf", f);
}

}  // namespace

extern "C" {

int sl_sim_pruef_engine(sl_ctx *cx, const char *fn, const sl_sim_engine_ein *e)
{
    using namespace simlev_engine;
    using namespace simlev_prepare;
    const int64_t n = e->n, na = e->na;
    int64_t z_rep, z_ai, z_ad, z_zve, nf = n;
    if (n32(cx, fn, "n", n) != SL_OK || n32(cx, fn, "na", na) != SL_OK ||
        zeiger(cx, fn, "price", "price[a] != NULL", "price[a]", e->price, na, n, 1, 1, 0) != SL_OK ||
        zeiger(cx, fn, "sig_buy", "sig_buy[a] != NULL", "sig_buy[a]", e->sig_buy, na, n, 1, 0, 0) != SL_OK ||
        zeiger(cx, fn, "sig_sell", "sig_sell[a] != NULL", "sig_sell[a]", e->sig_sell, na, n, 1, 0, 0) != SL_OK ||
        zeiger(cx, fn, "event_w", "event_w[a] != NULL", "event_w[a]", e->event_w, na, n, 0, 0, 0) != SL_OK ||
        zeiger(cx, fn, "base_rates", "base_rates[a] != NULL", "base_rates[a]", e->base_rates, na, n, 0, 0, 0)
            != SL_OK ||
        slc_pruef_prod(cx, fn, "reports", 5, na, &z_rep) != SL_OK ||
        zeiger(cx, fn, "reports", "reports[a] != NULL", "reports[a]", e->reports, z_rep, n, 1, 1, 1) != SL_OK ||
        slc_pruef_prod(cx, fn, "ai", AI_N, na, &z_ai) != SL_OK || feld(cx, fn, "ai", e->ai, z_ai, 1) != SL_OK ||
        slc_pruef_prod(cx, fn, "ad", AD_N, na, &z_ad) != SL_OK || feld(cx, fn, "ad", e->ad, z_ad, 1) != SL_OK ||
        feld(cx, fn, "ci", e->ci, CI_N, 1) != SL_OK || feld(cx, fn, "cd", e->cd, CD_N, 1) != SL_OK ||
        feld(cx, fn, "fees", e->fees, 15, 1) != SL_OK || feld(cx, fn, "tot0", e->tot0, TT_N, 1) != SL_OK ||
        frei(cx, fn, "n_tariff_par", "tariff_par", e->tariff_par) != SL_OK ||
        frei(cx, fn, "n_zve", "zve", e->zve) != SL_OK || slc_pruef_prod(cx, fn, "zve", 2, e->zve.n, &z_zve) != SL_OK)
        return cx->status;
    const sl_sim_feld pi = {e->pi != NULL, e->n_pi};
    if (feld(cx, fn, "pi", pi, PI_N, 1) != SL_OK || feld(cx, fn, "pd", e->pd, PD_N, 1) != SL_OK ||
        feld(cx, fn, "start", e->start, na, 1) != SL_OK)
        return cx->status;
    if (e->pi[PI_HANDEL] && (slc_pruef_bereich(cx, fn, "na", (double) na, na < INT64_MAX, "[0, INT64_MAX)") != SL_OK ||
                             slc_pruef_prod(cx, fn, "filled", n, na + 1, &nf) != SL_OK))
        return cx->status;
    if (feld(cx, fn, "filled", e->filled, nf, 0) != SL_OK || feld(cx, fn, "event", e->event, n, 0) != SL_OK ||
        termine(cx, fn, "d_nd", "d_days", "d_dcode", e->pi + PI_D, e->d_days, e->d_dcode) != SL_OK ||
        termine(cx, fn, "b_nd", "b_days", "b_dcode", e->pi + PI_B, e->b_days, e->b_dcode) != SL_OK)
        return cx->status;
    return SL_OK;
}

int sl_sim_pruef_static(sl_ctx *cx, const char *fn, int64_t n, const sl_sim_static_ein *s)
{
    if (nneg(cx, fn, "n", n) != SL_OK || feld(cx, fn, "day", s->day, n, 1) != SL_OK ||
        feld(cx, fn, "filled", s->filled, n, 0) != SL_OK || rf(cx, fn, s->rf) != SL_OK)
        return cx->status;
    return SL_OK;
}

int sl_sim_pruef_eval(sl_ctx *cx, const sl_sim_eval_ein *e)
{
    const char *fn = "evaluate";
    const int64_t n = e->n, na = e->na;
    if (n32(cx, fn, "n", n) != SL_OK || nneg(cx, fn, "na", na) != SL_OK ||
        zeiger(cx, fn, "total", "total[a] != NULL", "total[a]", e->total, na, n, 1, 1, 0) != SL_OK ||
        zeiger(cx, fn, "flows", "flows[a] != NULL", "flows[a]", e->flows, na, n, 1, 1, 0) != SL_OK ||
        zeiger(cx, fn, "worth", "worth[a] != NULL", "worth[a]", e->worth, na, n, 1, 1, 0) != SL_OK ||
        zeiger(cx, fn, "money", "money[a] != NULL", "money[a]", e->money, na, n, 1, 1, 0) != SL_OK ||
        zeiger(cx, fn, "price", "price[a] != NULL", "price[a]", e->price, na, n, 1, 1, 0) != SL_OK ||
        feld(cx, fn, "day", e->day, n, 1) != SL_OK || feld(cx, fn, "filled", e->filled, n, 0) != SL_OK ||
        feld(cx, fn, "status_money", e->status_money, na, 1) != SL_OK ||
        feld(cx, fn, "n_buys", e->n_buys, na, 1) != SL_OK || feld(cx, fn, "n_sells", e->n_sells, na, 1) != SL_OK ||
        rf(cx, fn, e->rf) != SL_OK)
        return cx->status;
    return SL_OK;
}

int sl_sim_pruef_xirr(sl_ctx *cx, int64_t n, int da_t, int64_t n_amount, int da_amount)
{
    const char *fn = "xirr";
    const sl_sim_feld t = {da_t, da_t ? n : 0}, amount = {da_amount, n_amount};
    if (nneg(cx, fn, "n", n) != SL_OK || feld(cx, fn, "t_in", t, n, 1) != SL_OK ||
        feld(cx, fn, "amount_in", amount, n, 1) != SL_OK)
        return cx->status;
    return SL_OK;
}

int sl_sim_pruef_sched(sl_ctx *cx, int64_t n_si, const int32_t *si, int64_t nd, int da_days, int64_t n_dcode,
                       int da_dcode)
{
    const char *fn = "sched_of";
    const sl_sim_feld f_si = {si != NULL, n_si}, days = {da_days, nd}, dcode = {da_dcode, n_dcode};
    if (feld(cx, fn, "si", f_si, simlev_prepare::SI_N, 1) != SL_OK ||
        termine(cx, fn, "nd", "days", "dcode", si, days, dcode) != SL_OK)
        return cx->status;
    return SL_OK;
}

int sl_sim_pruef_wrapper_nav(sl_ctx *cx, int64_t n, int64_t n_day, int64_t n_yr)
{
    const char *fn = "wrapper_nav_core";
    if (nneg(cx, fn, "n", n) != SL_OK || slc_pruef_len(cx, fn, "day", n_day, n) != SL_OK ||
        slc_pruef_len(cx, fn, "yr", n_yr, n) != SL_OK)
        return cx->status;
    return SL_OK;
}

}  /* extern "C" */
