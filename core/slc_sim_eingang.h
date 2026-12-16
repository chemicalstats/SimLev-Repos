/* core/slc_sim_eingang.h – Eingangsprüfungen der Tagesengine, ihrer Vorbereitung und Auswertung (SimLev core, Bereich
 * SIM; Schnittstelle der Bindungen, Umsetzung in slc_sim_eingang.cpp)
 * Verfahren:  Vor jedem Aufruf der Rechenfunktionen der Engine (Engine::setup_prepared und Engine::run,
 *             simlev_run::run_prepared, simlev_eval::evaluate, simlev_eval::xirr, simlev_prepare::sched_of mit
 *             dates_flags, simlev::wrapper_nav_core) prüft die Bindung hier Länge und Vorhandensein jedes Felds, das
 *             diese lesen oder schreiben; erst bei SL_OK ruft sie die Rechenfunktion. Die Rechenfunktionen und ihre
 *             Köpfe (slk_sim_*.h) prüfen keine Feldlängen und bleiben unverändert; diese Prüfungen stehen in einer
 *             eigenen Übersetzungseinheit, damit der Maschinencode der Rechenfunktionen in R, Python und Julia gleich
 *             bleibt. Nur die Bindungen binden diesen Kopf ein (r/src/b_sim_eingang.cpp,
 *             python/src/_ext_sim_eingang.cpp, core/cabi_sim_eingang.cpp). Meldungen wie slc_pruef_len,
 *             slc_pruef_cap, slc_pruef_prod und slc_pruef_bereich (slc_gkx_internal.h), Fehler SL_EARG.
 *             Felder beschreibt die Bindung ohne ihre Daten: da = 1, wenn das Feld vorhanden ist (Zeiger nicht NULL,
 *             Wert nicht NULL bzw. None), n die Zahl seiner Werte. Ein fehlendes Feld hat n = 0. Zeigerfelder (je
 *             Anlage ein Zeiger): np Zahl der Zeiger, k davon nicht NULL, n_je gemeinsame Länge der Felder hinter
 *             diesen (ohne solche 0; verschiedene Längen -1). Werte liest der Kern nur aus pi und si.
 * Quellen:    Indizes, die die Rechenfunktionen lesen und schreiben (slk_sim_engine.h struct Input, slk_sim_prepare.h
 *             PrepFlat, sched_of, dates_flags; slk_sim_evaluate.h In, EvalStatic, xirr; slk_sim_wrapper.h
 *             wrapper_nav_core).
 * Konstanten: AI_N, AD_N, CI_N, CD_N, TT_N (slk_sim_engine.h), PI_N, PD_N, SI_N und die Stellen PI_HANDEL, PI_D,
 *             PI_B, SI_ON, SI_END, SI_HAS_DAYS (slk_sim_prepare.h), 15 Gebühren (Input::fees); slc_sim_eingang.cpp
 *             liest sie aus den Engine-Köpfen.
 * Reinraum:   eigener SimLev-Code ohne Vorlage.
 * Prüforakel: Prüfprogramm mit je einer falschen Länge, einem fehlenden Feld bzw. Zeiger und gültigen Läufen
 *             (Ergebnisse bitgleich mit den Rechenfunktionen ohne Prüfung).
 *
 * Inhalt:     sl_sim_pruef_engine, sl_sim_pruef_static, sl_sim_pruef_eval, sl_sim_pruef_xirr, sl_sim_pruef_sched,
 *             sl_sim_pruef_wrapper_nav.
 */
#ifndef SLC_SIM_EINGANG_H
#define SLC_SIM_EINGANG_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Feld: da vorhanden (0/1), n Werte */
typedef struct sl_sim_feld {
    int     da;
    int64_t n;
} sl_sim_feld;

/* Zeigerfeld: da vorhanden, np Zeiger, k davon nicht NULL, n_je gemeinsame Länge der Felder hinter ihnen */
typedef struct sl_sim_zeiger {
    int     da;
    int64_t np, k, n_je;
} sl_sim_zeiger;

/* Eingabe der Tagesengine (Input und PrepFlat). n Tage, na Anlagen, je höchstens 2^31 - 1 (die Engine legt Tagesnummern
 * in 32-Bit-Feldern ab: Ereignisse, Abbruch, Startindizes; na ist int).
 * price je na Zeiger, jeder nicht NULL, zu n Werten; sig_buy, sig_sell je na Zeiger (NULL: ohne Spalte); event_w,
 * base_rates fehlend oder na Zeiger (je NULL oder n Werte); reports 5 na Zeiger, jeder nicht NULL, zu mindestens n
 * Werten (Ausgabe; n_je ist der Platz); ai AI_N na, ad AD_N na, ci CI_N, cd CD_N, fees 15, tot0 TT_N Werte;
 * tariff_par n Werte (Input::n_tariff_par, mindestens 0), zve n Paare (Input::n_zve, 2 n Werte); pi PI_N Werte
 * (int32_t; Zeiger, der Kern liest PI_HANDEL und die Termine ab PI_D und PI_B); pd PD_N, start na Werte; filled
 * fehlend oder n Werte, mit pi[PI_HANDEL] n (1 + na); event fehlend oder n Werte; d_days, b_days d_nd bzw. b_nd
 * Werte (n = d_nd bzw. b_nd, fehlend nur mit 0); d_dcode, b_dcode fehlend oder so viele Werte wie die Tage,
 * Pflicht, wenn der Plan sie liest (on, has_days, Anker am Anfang). */
typedef struct sl_sim_engine_ein {
    int64_t       n, na;
    sl_sim_zeiger price, sig_buy, sig_sell, event_w, base_rates, reports;
    sl_sim_feld   ai, ad, ci, cd, fees, tot0, tariff_par, zve;
    const int32_t *pi;
    int64_t       n_pi;
    sl_sim_feld   pd, start, filled, event, d_days, d_dcode, b_days, b_dcode;
} sl_sim_engine_ein;

/* Auswertung von simulation() (In): n höchstens 2^31 - 1 (längste Drawdown-Phase als int); total, flows, worth,
 * money, price je na Zeiger, jeder nicht NULL, zu n Werten; day n, filled fehlend oder n, status_money, n_buys,
 * n_sells je na Werte; rf n Werte (beliebig, mindestens 0) */
typedef struct sl_sim_eval_ein {
    int64_t       n, na;
    sl_sim_zeiger total, flows, worth, money, price;
    sl_sim_feld   day, filled, status_money, n_buys, n_sells, rf;
} sl_sim_eval_ein;

/* Teile der Auswertung ohne den Lauf (EvalStatic; run_prepared): day n, filled fehlend oder n, rf wie oben */
typedef struct sl_sim_static_ein {
    sl_sim_feld day, filled, rf;
} sl_sim_static_ein;

/* Tagesengine mit Vorbereitung; fn Name in der Meldung (setup_prepared bzw. run_prepared) */
int sl_sim_pruef_engine(sl_ctx *cx, const char *fn, const sl_sim_engine_ein *e) SL_NOTHROW;
/* EvalStatic zu n Tagen (run_prepared) */
int sl_sim_pruef_static(sl_ctx *cx, const char *fn, int64_t n, const sl_sim_static_ein *s) SL_NOTHROW;
/* Auswertung (evaluate) */
int sl_sim_pruef_eval(sl_ctx *cx, const sl_sim_eval_ein *e) SL_NOTHROW;
/* xirr: t n Werte (mindestens 0; fehlend nur mit n = 0), amount n_amount = n Werte */
int sl_sim_pruef_xirr(sl_ctx *cx, int64_t n, int da_t, int64_t n_amount, int da_amount) SL_NOTHROW;
/* Termine eines Plans (sched_of, dates_flags): si n_si = SI_N Werte (int32_t); days nd Werte (fehlend nur mit 0);
 * dcode fehlend oder nd Werte, Pflicht, wenn der Plan sie liest */
int sl_sim_pruef_sched(sl_ctx *cx, int64_t n_si, const int32_t *si, int64_t nd, int da_days, int64_t n_dcode,
                       int da_dcode) SL_NOTHROW;
/* NAV eines Wrappers (wrapper_nav_core): n Tage (Länge von G), day n_day = n, yr n_yr = n Werte */
int sl_sim_pruef_wrapper_nav(sl_ctx *cx, int64_t n, int64_t n_day, int64_t n_yr) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
