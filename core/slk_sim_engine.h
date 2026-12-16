// core/slk_sim_engine.h
// Tagesengine von simulation() als gemeinsamer C++-Kern: eigener Zustand, Ereignisprotokoll und
// Tagesschleife mit Abschluss des letzten Jahres: Batch- und Marktupdate, Aktivierung, Sparplan,
// Handel, Rebalancing und Liquidation; Steuerphasen (Jahreswechsel mit § 23, § 20-Erstattung und
// Tarif-Veranlagung samt Guenstigerpruefung ueber slk_sim_tariff.h, Vorabpauschale mit Festsetzung am 31.12.
// und Zufluss im Folgejahr, § 23-Zahlung, Zahlungen mit Zwangsverkauf; seit 1.7.0 Verkaeufe eines Tages als
// Tages-Batch, Rebalancing mit Steuer als Fixpunkt, gemeinsame Zwangsverkaeufe), Splits, Freibetrag (Harvest) und der
// Abschluss des letzten Jahres mit Probelauf; details-Ausgaben als Ereignisse mit Werten (DT_*). Der Kern
// rechnet alle Laeufe (R: r/R/sim_engine.R, Python: simlev/_sim_engine.py, Julia:
// src/sim_engine.jl; die bis 1.3.0 eigenen Engines der Sprachen und ihre Engine-Kerne sind entfallen). Die
// Vorbereitung (Termine, Tagesflags, Startgewichte) rechnet slk_sim_prepare.h vor dem Lauf (setup_prepared).
//
// Herkunft:           uebersetzt aus SimLev 1.3.0, r/R/sim_loop.R (.sim_run_days, .sim_day_activate,
//                     .sim_day_split, .sim_day_dca, .sim_day_trade, .sim_day_rebalance, .sim_day_harvest,
//                     .sim_day_assess_vp, .sim_day_liquidate, .sim_close_years), r/R/sim_actions.R
//                     (.buy_with_fee, .sell_count_net, .pay_one, .pay_tax, .pay_vp, .settle_p23, .settle_gp,
//                     .vp_taxes, .settle_vp), r/R/sim_base.R (.calculate_buy_signal, .calculate_sell_signal,
//                     .perform_trade_buy, .perform_trade_sell, .calculate_sell_count, .calculate_flat_rate,
//                     .handle_year_change, .tariff_close, .tariff_book, .book_tax_due, .perform_asset_split,
//                     .forward_asset_split, .reverse_asset_split, .perform_gain_harvest, .apply_spread,
//                     .fee_amount, .fee_volume) und core/simulation_core_impl.h, core/fifo_core_impl.h,
//                     core/tax_core_impl.h (Kerne mit Host-Objekten, hier auf eigenen Strukturen);
//                     Vorlage der Uebersetzung war der typisierte Julia-Port (julia/src/sim_loop.jl,
//                     sim_simulation.jl)
// Rechte:             SimLev (eigener Code)
// Lizenz der Vorlage: GPL-3 (SimLev)
// Aenderungen:        Zustand als C++-Strukturen statt benannter Listen (Assets als Index); Warnungen,
//                     Fehler und details-Ausgaben (cat) als Ereigniscodes mit Werten (Texte setzt der Host,
//                     in derselben Reihenfolge); Rechenfolge wie R.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: reine Rechnung ohne Host-Objekte (wie
// slk_sim_tariff.h). R bindet sie ueber r/src/b_sim.cpp ein, Python ueber
// python/src/_ext_sim.cpp, Julia ueber core/cabi_*.cpp (simlev_c_engine_*). Alle drei fuellen
// dieselbe flache Eingabe (struct Input, Felder unten) und lesen die Ergebnisse ueber die Methoden *_out.
// Kanonisch in core/; R, Python und Julia bauen aus Byte-fuer-Byte-Kopien (core/sync.py --write/--check).
//
// Regeln (wie die uebrigen Engine-Kerne, slk_iho_core.h):
//   - Gleitkomma: kein fast-math, kein fma (-ffp-contract=off bzw. Pragma unten); Rechenreihenfolge wie
//     in R. Fehlende Werte nach IEEE (ein Zustand; bis 1.6.6 "NA vor NaN" ueber simlev_add/_sub/_mul/_div).
//   - sum(): hier ueber sl_r_sum (core/slc_gnu_rbase.cpp), kompensiert (Neumaier) in double (gleich in allen
//     drei Sprachen).
//   - Bedingungen mit NA: R bricht in if () mit "missing value where TRUE/FALSE needed" ab. Der Kern
//     rechnet jede solche Bedingung dreiwertig wie R (&&, ||, !) und bricht an derselben Stelle mit dem
//     Ereigniscode EV_NA_COND und der Stelle (site) ab; der Host loest den Fehler mit dem Text von R aus.
//   - Probelauf (Abschluss des letzten Jahres): Jahreswechsel und VP-Steuer auf Kopien von Toepfen und
//     Status; Warnungen und details-Ausgaben daraus werden verworfen (R: suppressWarnings, details = FALSE),
//     Abbrueche nicht. Bedingungen, die R nur mit details auswertet, prueft der Kern nur dann (det()).
//   - Reentrant: kein globaler Zustand; der ganze Lauf haengt an einem Engine-Objekt des Aufrufers.
//   - Die Signale nicht aktiver Assets setzt R am Aktivierungstag auf FALSE; das wirkt sich nicht aus
//     (gelesen werden nur Signale aktiver Assets am selben Tag) und entfaellt hier.

#ifndef SLK_SIM_ENGINE_H
#define SLK_SIM_ENGINE_H

#if defined(__FAST_MATH__)
#error "Gemeinsame Kerne duerfen nicht mit -ffast-math uebersetzt werden (Bitgleichheit)."
#endif
#if defined(__clang__)
#pragma STDC FP_CONTRACT OFF
#elif defined(_MSC_VER)
#pragma fp_contract (off)
#elif defined(__GNUC__) && (defined(__FP_FAST_FMA) || defined(__FP_FAST_FMAF)) && !defined(SIMLEV_FP_CONTRACT_BY_FLAG)
#pragma GCC optimize ("fp-contract=off")
#endif

#include "slk_iho_core.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"
#include "slk_gnu_la.h"
#include "slk_sim_tariff.h"
#include "slk_sim_prepare.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <initializer_list>
#include <utility>
#include <vector>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto ENG_JAHR_MAX = 1000000;
static constexpr auto ENG_SIGNAL_WAHR = 1.0;
static constexpr auto ENG_STUECK_MIN = 1;
static constexpr auto ENG_STUECK_TOL = 1e-9;
static constexpr auto ZAHL_MIN = 0.005;
static constexpr auto ENG_ZAHLUNG_RUNDEN_MAX = 10;
static constexpr auto ENG_BRUCH_MIN = 1e-6;
static constexpr auto ENG_STUECK_MIN_GANZ = 1.0;
static constexpr auto ENG_STEUER_REST_TOL = 1e-6;
static constexpr auto ENG_VP_TOL = 1e-9;
static constexpr auto ENG_STEUER_NULL = 1e-9;
static constexpr auto ENG_SPLIT_TOL = 1e-9;
static constexpr auto ENG_HV_RAUM_MIN = 0.01;
static constexpr auto ENG_HV_LOT_MIN = 1e-9;
static constexpr auto ENG_HV_LOT_REL = 1e-6;
static constexpr auto ENG_HV_IT_MAX = 60;
static constexpr auto ENG_HV_TOL_REL = 1e-10;
static constexpr auto ENG_DEPOT_REST_TOL = 1e-6;
static constexpr auto ENG_REB_IT_MAX = 100;
static constexpr auto ENG_ZAHL_IT_MAX = 100;
static constexpr auto ENG_LOT_VORLAUF_REL = 1e-9;


namespace simlev_engine {

// ── Tagesflags (Bitmaske je Tag; aus der Vorbereitung slk_sim_prepare.h) ─────────────
enum DayFlag : uint32_t {
  F_SLOW = 1u << 0,        // flag_slow_path (TRUE)
  F_YEAR = 1u << 1,        // flag_year_change
  F_ACTIVE = 1u << 2,      // flag_active
  F_SPLIT = 1u << 3,       // flag_split
  F_DCA = 1u << 4,         // flag_dca
  F_TRADE = 1u << 5,       // flag_trade
  F_REBAL = 1u << 6,       // flag_rebalance
  F_HARVEST = 1u << 7,     // flag_harvest
  F_TAXES = 1u << 8,       // flag_taxes (31.12.)
  F_LIQ = 1u << 9,         // flag_liquidate
  F_EVENT = 1u << 10,      // flag_event
  F_VPSETTLE = 1u << 11,   // flag_vp_settle
  F_SLOWNA = 1u << 12,     // flag_slow_path ist NA (NA-Signal); nur am Jahreswechsel ein Einzeltag: Abbruch wie R
  F_FILLED = 1u << 13,     // flag_filled (aufgefuellter Tag)
  F_PEND = 1u << 14,       // seit 1.7.0: eine Anlage handelt nach Tagen ohne eigenen Handel wieder (Nachholtag)
  F_HVPRE = 1u << 15       // seit 1.7.0: letzter eigener Handelstag einer Anlage vor dem Erntetermin, nach dem sie bis
                           // zum 30.12. nicht mehr handelt (Ernte vorgezogen)
};

// ── Eingabe (flach, gleich fuer alle Hosts) ─────────────────────────────────────────────────────────
// Konfiguration als Ganzzahlen (ci) und Zahlen (cd), je Asset ai und ad, Toepfe zu Beginn (tot0)
enum CfgInt {
  CI_FRACTIONS = 0, CI_FEES_ON, CI_BALANCE_MODE, CI_BALANCE_DCA, CI_THRESH_SET, CI_THRESH_REL,
  CI_PERSON,          // tax_mode == "person"
  CI_USE_SPB,         // use_sparer_pauschbetrag
  CI_LOSS_POT,        // harvest_loss_pot
  CI_LIQUIDATE,       // liquidate
  CI_HAS_MARGINAL,    // marginal_tax_rate nicht NULL
  CI_STOPP_YEAR,      // Jahr von stopp_date
  CI_HAS_ZVE_ALL,     // Tarifweg: eine Zahl fuer alle Jahre (cd[CD_ZVE_ALL])
  CI_DETAILS,         // details = TRUE: details-Ausgaben als Ereignisse
  CI_HV_CHECK,        // seit 1.7.0: harvest_rule(cost_check): Ernte nur, wenn die Ersparnis Spread und Gebuehren uebersteigt
  CI_N
};
enum CfgDbl {
  CD_BALANCE_THRESH = 0, CD_DCA_VALUE, CD_FEE_PAID0, CD_EFF_RATE, CD_MARGINAL, CD_PS_THRESHOLD, CD_SPB,
  CD_SOLI_FACTOR, CD_CHURCH_K, CD_SPLIT_LO, CD_SPLIT_HI, CD_ZVE_ALL,
  CD_CASH_RATE,       // seit 1.7.0: Zins auf Geld in Prozent p. a. (cash_rate; 0 = kein Zins)
  CD_DCA_EXTRA,       // seit 1.7.0: Betrag zusaetzlich zur letzten Sparrate des Laufs (planning_lumpsum_vs_dca, cash_rate)
  CD_N
};
// AI_BUY_LGL/AI_SELL_LGL (Spalte logisch): seit 1.6.4 ohne Wirkung, Platz bleibt (Layout der Hosts)
enum AssetInt { AI_STYLE = 0, AI_START_IDX, AI_START_DAY, AI_INITIAL, AI_REGIME, AI_NO_SPLIT, AI_BUY_LGL, AI_SELL_LGL, AI_N };
enum AssetDbl { AD_SPREAD = 0, AD_SHARE, AD_BONUS, AD_N };
// Toepfe (sim_mem$totals; Reihenfolge der Ausgabe totals_out)
enum TotIdx {
  TT_TOTAL_TAXES = 0, TT_LOSS_CG, TT_LOSS_PS, TT_PS_GAINS, TT_PS_LOSSES, TT_SPB_ANNUAL, TT_SPB_REM, TT_SPB_USED,
  TT_CURRENT_YEAR, TT_CGT_BASE, TT_CGT_ADDED, TT_CGT_USED, TT_CGT_POOL_START, TT_N
};
// Steuerregime (fl$tax_regimes); 0 nur im Modus "none" (Verkaeufe ohne Steuerangaben)
enum Regime { RG_NONE = 0, RG_FUND = 1, RG_CG = 2, RG_PS = 3 };

struct Input {
  int64_t n = 0, na = 0;
  const int32_t* flags = nullptr;          // Tagesflags (n)
  const double* dca_n = nullptr;           // flag_dca_n (n)
  const double* day = nullptr;             // flag_date als Tageszahl (n)
  const double* const* price = nullptr;    // je Asset market$asset_price (n); der Kern liest sie (erst ein Split legt eine Kopie an)
  const double* const* sig_buy = nullptr;  // je Asset Signal als double (logisch 0/1, NA)
  const double* const* sig_sell = nullptr;
  const double* const* event_w = nullptr;  // nullptr oder je Asset nullptr bzw. Spalte (n)
  const double* const* base_rates = nullptr;  // nullptr oder je Asset nullptr bzw. market$base_rates (n)
  const int32_t* ai = nullptr;             // AI_N je Asset
  const double* ad = nullptr;              // AD_N je Asset
  const double* st0 = nullptr;             // 8 je Asset (Status nach .sim_init_weights)
  const int32_t* ci = nullptr;             // CI_N
  const double* cd = nullptr;              // CD_N
  const double* fees = nullptr;            // 15: order (on, fixed, percent, min, max), dca (dito), seit 1.6.5 Depotgebuehr
                                           // (dito; percent als Anteil p. a. des Depotwerts)
  const double* tot0 = nullptr;            // TT_N
  const double* tariff_par = nullptr;      // Tarifparameter (slk_sim_tariff.h); Laenge 0 = kein Tarifweg
  int64_t n_tariff_par = 0;
  const double* zve = nullptr;             // Tarifweg: Paare (Jahr, zvE) ohne zve_all
  int64_t n_zve = 0;
  double* const* reports = nullptr;        // 5 je Asset: worth, money, flows, total, share (n); Tag 1 vorbelegt
};

// ── Ereigniscodes (Texte in den Hosts, wortgleich zu R) ────────────────────────────────────────────
enum EventCode : int {
  EV_BUY_PRICE = 1,     // Warnung perform_trade_buy: ungueltiger Kurs; d0 Kurs
  EV_SELL_EXCESS = 2,   // Warnung perform_trade_sell: Menge > Bestand; d0 Menge, d1 Bestand
  EV_LIQ_FEE = 3,       // Warnung liquidate: Position nicht verkauft; d0 Wert (worth)
  EV_MAX_EMPTY = 4,     // Warnung von max(deviations, na.rm = TRUE) ohne Werte
  EV_TAX_UNPAID = 5,    // Warnung .pay_tax: Depot reicht nicht; d0 Betrag, d1 offen; aux Bezeichnung (LBL_*), Jahre
  EV_MARGINAL = 6,      // Warnung .handle_year_change: marginal_tax_rate fehlt; d0 Jahressaldo, d1 Freigrenze
  EV_EVW_BAD = 7,       // Hinweis (seit 1.6.5): event_weight an d0 Ereignistagen nicht verwendbar, erstmals am
                        // Tag day (alle aktiven Assets mit Spalte; Wert nicht endlich oder Summe <= 0)
  EV_SIG_BOTH = 8,      // Hinweis (seit 1.7.0): an d0 Tagen Kauf- und Verkaufssignal eines Signal-Assets zugleich
                        // wahr (dort gilt kein Signal), erstmals am Tag day
  EV_KAL_WAIT = 9,      // Hinweis (seit 1.7.0): an d0 Tagen fielen Termine oder Signale einer Anlage auf einen Tag, an
                        // dem sie nicht handelt (sie handelt am naechsten eigenen Handelstag), erstmals am Tag day
  EV_HV_PRE = 10,       // Hinweis (seit 1.7.0): an d0 Tagen zog eine Anlage ihre Ernte vor (zwischen Termin und 30.12.
                        // kein eigener Handelstag), erstmals am Tag day
  EV_NA_COND = 100,     // Fehler: NA in einer Bedingung (site = Stelle)
  EV_SPLIT_RATIO = 101, // Fehler .perform_asset_split: ratio <= 0; d0 ratio
  EV_NONFINITE = 102,   // Fehler (seit 1.6.4): Stueckzahl oder Depotwert unendlich; d0 Wert
  EV_UNDERFLOW = 103,   // Fehler (seit 1.6.4): Kaufbetrag > 0, Quotient Betrag/Kurs vor floor 0; d0 Betrag
  // details-Ausgaben: Werte in ev_vals[v_off ..], Ganzzahlen (Asset-Indizes bzw. Jahre) in
  // ev_ints[y_off ..]; Texte in den Hosts wortgleich zu den bisherigen cat()-Aufrufen von R
  DT_BUY = 201,         // .perform_trade_buy: aux Anlass (RS_*); v: Menge, Preis
  DT_SELL_VP = 202,     // .perform_trade_sell: Vorabpauschale-Anrechnung; v: Betrag
  DT_SELL_SPB = 203,    // .perform_trade_sell: Sparerpauschbetrag; v: genutzt, verbleibend
  DT_SELL_EXG = 204,    // .perform_trade_sell: steuerfreier Gewinn; v: Betrag
  DT_SELL_EXL = 205,    // .perform_trade_sell: nicht verrechenbarer Verlust; v: Betrag
  DT_SELL_TXG = 206,    // .perform_trade_sell: steuerpflichtiger Gewinn; v: Betrag, seit Jahresbeginn
  DT_SELL_TXL = 207,    // .perform_trade_sell: verrechenbarer Verlust; v: Betrag, seit Jahresbeginn
  DT_SELL = 208,        // .perform_trade_sell: aux Anlass; v: Menge, Preis
  DT_SELL_GAIN = 209,   // .perform_trade_sell: Gewinn/Verlust und Steuer; v: Gewinn, Steuer
  DT_HARVEST = 210,     // .perform_gain_harvest; v: steuerpflichtiger Gewinn, Menge, Spielraum
  DT_SPLIT = 211,       // .perform_asset_split: aux 1 Split, 0 Reverse-Split; v: Verhaeltnis
  DT_SPLIT_FREE = 212,  // .sim_day_split ohne Bestand: aux 1 "1 :", 0 ": 1"; v: Verhaeltnis
  DT_ACTIVATE = 213,    // .sim_day_activate: ints neue Assets
  DT_DCA = 214,         // .sim_day_dca: v: Sparrate, Zufluesse je aktivem Asset; ints aktive Assets
  DT_REB_FORCE = 215,   // .sim_day_rebalance: erzwungen; ints neue Assets
  DT_REB_YES = 216,     // .sim_day_rebalance: v: max. Abweichung * 100, Schwelle * 100
  DT_REB_ASSET = 217,   // .sim_day_rebalance: v: Ziel * 100, Ist * 100, Abweichung * 100
  DT_REB_NO = 218,      // .sim_day_rebalance: v: max. Abweichung * 100, Schwelle * 100
  DT_REB_POOL_IN = 219, // .sim_day_rebalance: v: Betrag in den Topf
  DT_REB_ALLOC = 220,   // .sim_day_rebalance: v: Betrag aus dem Topf
  DT_REB_CASH = 221,    // .sim_day_rebalance: v: Cash-Reserve
  // 222, 223 (Restverteilung aus dem Topf) seit 1.6.6 entfallen (Aufraeumen 215)
  DT_VP_ASSESS = 224,   // .sim_day_assess_vp: v: Vorabpauschale
  DT_PAY_CASH = 225,    // .pay_one: aux Bezeichnung (LBL_*), ints Jahre; v: Betrag
  DT_PAY_PART = 226,    // .pay_one: Teilzahlung; v: Betrag
  DT_PAY_SOLD = 227,    // .pay_one: Anteile verkauft; v: Betrag
  DT_P23_VERANL = 228,  // .settle_p23: aux Bit 0 Guenstigerpruefung-Rest, Bit 1 nach § 23-Saldo; v: Jahr, D, § 23, KiSt-SA, Rest
  DT_P23_SHARE = 229,   // .settle_p23: Anteil (Tarifweg); v: Betrag
  DT_P23_TAX = 230,     // .settle_p23: § 23-Steuer; v: Betrag
  DT_GP_REFUND = 231,   // .settle_gp: v: Erstattung
  DT_VP_SETTLE = 232,   // .settle_vp: v: Festsetzungstag, VP, nach TFS, SPB, Steuer
  DT_PAY_OTHER = 233,   // seit 1.6.5: Zahlung aus dem Geldbestand eines anderen Assets; aux Bezeichnung, ints
                        // Jahre; v: Betrag, Index des belasteten Assets (asset = das zahlende)
  DT_CUSTODY = 234,     // seit 1.6.5: Depotgebuehr; v: Gebuehr, Depotwert, Anteil des Jahres
  DT_YC_HEAD = 240,     // .handle_year_change: v: altes, neues Jahr
  DT_YC_CARRY = 241,    // v: Verlustvortrag verwendet, verbleibend
  DT_YC_SUMMARY = 242,  // v: Jahr, Gewinne, Verluste, interne Verrechnung, Vortrag-Verrechnung, Netto
  DT_YC_LIMIT = 243,    // aux 1 Tarifweg; v: Saldo, Freigrenze, Gewinn, Satz, Soli-Faktor, KiSt-Faktor, Steuer
  DT_YC_LOSS = 244,     // v: Nettoverlust, Vortrag
  DT_YC_FREE = 245,     // v: Saldo, Freigrenze
  DT_YC_NONE = 246,     // v: Jahr
  DT_YC_SPB = 247,      // v: Jahr, Jahresbetrag, verwendet, verfallen
  DT_YC_REFUND = 248,   // v: Erstattung
  DT_YC_RELEASE = 249,  // v: Freigabe, Jahr, genutzt, Verlusttopf
  DT_TARIFF = 250,      // .tariff_close: aux use_gp; v: Jahreszeile (TR_N Werte, slk_sim_tariff.h)
  DT_YC_END = 251       // v: neues Jahr
};
// Anlass (reason) der Kaeufe und Verkaeufe in der details-Ausgabe
enum Reason : int {
  RS_TRADE = 0,         // "Handelssignal:"
  RS_REBAL = 1,         // "Rebalancing:"
  RS_SIG_ENTRY = 2,     // "Rebalancing/Signal-Einstieg:"
  RS_SIG_EXIT = 3,      // "Rebalancing/Signal-Ausstieg:"
  RS_LIQ = 4,           // "Liquidation:"
  RS_TAX = 5,           // "Steuerereignis:"
  RS_SPLIT = 6,         // "Split:"
  RS_HARVEST = 7,       // "Freibetrag:"
  RS_CUSTODY = 8        // "Depotgebuehr:" (seit 1.6.5)
};
// Bezeichnungen der Steuerzahlungen (.pay_tax label)
enum Label : int { LBL_VP = 0, LBL_P23 = 1, LBL_VERANLAGUNG = 2, LBL_CUSTODY = 3,   // LBL_CUSTODY seit 1.6.5
                   LBL_ZINS = 4 };   // seit 1.7.0: Steuer auf Zinsen aus cash_rate

// Stellen (site) der Aufrufe bzw. Bedingungen (Anlass der Verkaeufe, sell_reason; bis R 1.3.0 ordnete R jeder
// Stelle den Aufruf der Phase zu, seit 1.4.1 tragen die Bedingungen den Aufruf von simulation())
enum Site : int {
  // Kaeufe (.perform_trade_buy)
  S_BUY_FEE_START = 1,  // .buy_with_fee: Startkapital am ersten Tag (sim_actions.R)
  S_BUY_FEE = 2,        // .buy_with_fee: Kauf (sim_actions.R)
  S_BUY_SIG_ENTRY = 3,  // .sim_day_rebalance: Signal-Einstieg
  S_BUY_REBAL = 4,      // .sim_day_rebalance: Kauf aus dem Rebalancing-Topf
  S_BUY_HARVEST = 5,    // .perform_gain_harvest: Wiederanlage
  // Verkaeufe (.perform_trade_sell)
  S_SELL_TRADE = 11,    // .sim_day_trade
  S_SELL_SIG_EXIT = 12, // .sim_day_rebalance: Signal-Ausstieg
  S_SELL_REBAL = 13,    // .sim_day_rebalance: Verkauf uebergewichteter Assets
  S_SELL_LIQ = 14,      // .sim_day_liquidate
  S_SELL_TAX = 15,      // .pay_one (sim_actions.R): Zwangsverkauf fuer eine Zahlung
  S_SELL_SPLIT = 16,    // .sim_day_split: Spitzenausgleich
  S_SELL_HARVEST = 17,  // .perform_gain_harvest
  S_SELL_CUSTODY = 20,  // .pay_one fuer die Depotgebuehr (seit 1.6.5; bis dahin S_SELL_TAX)
  // Aufrufe von .perform_asset_split in .sim_day_split (Abbruch EV_SPLIT_RATIO)
  S_SPLIT_FWD = 18,     // Split (ratio = Kurs / 100; 0, wenn der Kurs auf 0 unterlaeuft)
  S_SPLIT_REV = 19,     // Reverse-Split
  // Bedingungen mit moeglichem NA (if)
  C_BUYSIG_1 = 21,      // .calculate_buy_signal, erste Regel (Signal-Einstieg)
  C_BUYSIG_2 = 22,      // .calculate_buy_signal, zweite Regel (offene Position)
  C_BUYSIG_3 = 23,      // .calculate_buy_signal, Buy-and-Hold
  C_SELLSIG = 24,       // .calculate_sell_signal
  C_BWF_START = 25,     // .buy_with_fee: time == 1L && money - dca_part > rest_floor (seit 1.6.6; bis 1.6.5 > 0.005)
  C_FEE_VOLUME = 26,    // .fee_volume: fee < f$min
  C_BUY_TC_FEE = 27,    // .perform_trade_buy: trade_count <= 0 (mit Gebuehr)
  C_BUY_TC = 28,        // .perform_trade_buy: trade_count <= 0
  C_SELL_EXCESS = 29,   // .perform_trade_sell: count > available
  C_SELL_TC = 30,       // .perform_trade_sell: trade_count <= 0
  C_SELL_FEE = 31,      // .perform_trade_sell: trade_count * trade_price - fee_paid <= 0
  C_SC_SHARES = 32,     // .calculate_sell_count: total_shares <= 0
  C_SC_TARGET = 33,     // .calculate_sell_count: target <= 0
  C_DCA_DEFICIT = 34,   // .sim_day_dca: sum(deficit) > dca_amount
  C_GATE_EXIT = 35,     // .sim_day_rebalance: .has_pos && .sig_sell
  C_GATE_ENTRY = 36,    // .sim_day_rebalance: !.has_pos && .sig_buy
  C_GATE_CASH = 37,     // .sim_day_rebalance: !.has_pos && !.sig_buy
  C_REB_SELL = 38,      // .sim_day_rebalance: count > 0 && sell_target > rest_floor (seit 1.6.6; bis 1.6.5 > 0)
  C_REB_ALLOC = 39,     // .sim_day_rebalance: allocation > 0
  // 40 (C_REB_POOL, Restverteilung bei transfer_pool > 0.01) seit 1.6.6 gestrichen
  C_REB_REST = 41,      // .sim_day_rebalance: Restcash reinvestieren (money > rest_floor, seit 1.6.6; bis 1.6.5 > 0.005)
  C_LIQ_COUNT = 42,     // .sim_day_liquidate: count > 0
  C_LIQ_LEFT = 43,      // .sim_day_liquidate: count > 0 nach dem Verkauf
  C_SLOW_NA = 44,       // .sim_run_days: if (!flag_slow_path[time]) mit NA
  // Steuerphasen
  C_PS_NET = 45,        // .perform_trade_sell: net_by != 0
  C_PS_GAIN = 46,       // .perform_trade_sell: lot_result$taxable_gain > 0
  C_PS_LOSS = 47,       // .perform_trade_sell: lot_result$taxable_loss > 0
  C_YC_SALDO = 48,      // .handle_year_change: net_saldo >= private_sale_threshold && net_saldo > 0
  C_YC_GAIN = 49,       // .handle_year_change: net_gain > 0
  C_YC_LOSS = 50,       // .handle_year_change: net_ytd_losses > 0
  C_YC_FREE = 51,       // .handle_year_change: net_saldo > 0 && net_saldo < private_sale_threshold
  C_YC_CARRY = 52,      // .handle_year_change: carry_start > 0
  C_YC_REFUND = 53,     // .handle_year_change: refund_done
  C_YC_REL = 54,        // .handle_year_change: release > 0
  C_YC_TOT = 55,        // .handle_year_change: any_refund && abs(total_taxes) < 1e-9
  C_YC_W = 56,          // .handle_year_change: sum(w) > 0
  C_GP_W = 57,          // .settle_gp: sum(w) > 0
  C_TB_TOT = 58,        // .tariff_book: abs(total_taxes) < 1e-9
  C_PO_CASH = 59,       // .pay_one: money >= amount
  C_PO_PART = 60,       // .pay_one: money > 0
  C_PO_LOOP = 61,       // .pay_one: short <= 0.005 || count <= 0
  C_PO_MIN = 62,        // .pay_one: k > 1 || !(n_sell > 0)
  C_PO_RAISED = 63,     // .pay_one: raised(sim_mem) <= before
  C_PO_SHORT = 64,      // .pay_one: short <= 0.005
  C_SCN_ROUND = 65,     // .sell_count_net: round_up && !fractions && sell_count > 0
  C_PT_UNPAID1 = 66,    // .pay_tax: unpaid > 1e-6 (erste)
  C_PT_UNPAID2 = 67,    // .pay_tax: unpaid > 1e-6 (zweite)
  C_PT_DONE = 68,       // .pay_tax: unpaid <= 1e-6
  C_PT_VAL = 69,        // .pay_tax: !(val[[nm]] > 0)
  C_PV_ZERO = 70,       // .pay_vp: prepaid == 0
  C_PV_MORE = 71,       // .pay_vp: tax_debt - prepaid > 1e-9
  C_PV_LESS = 72,       // .pay_vp: tax_debt - prepaid < -1e-9
  C_P23_DUE = 73,       // .settle_p23: !(due[[nm]] > 0)
  C_SV_PAY = 74,        // .settle_vp: result$tax > 0 || pre > 0
  C_AV_FUND = 75,       // .sim_day_assess_vp: tax_regime == "investment_fund" && count > 0
  C_AV_RATE = 76,       // .sim_day_assess_vp: flat_rate > 0
  C_FR_BASE = 77,       // .calculate_flat_rate: base_rate <= 0
  C_SP_FREE = 78,       // .sim_day_split: px0 > hi || px0 < lo
  C_SP_HELD = 79,       // .sim_day_split: count > 0
  C_SP_FWD = 80,        // .sim_day_split: split_price > hi
  C_SP_REV = 81,        // .sim_day_split: split_price < lo
  C_SP_FRAC = 82,       // .sim_day_split: !fractions && split_frac > 1e-9
  C_SPLIT_RATIO = 83,   // .perform_asset_split: ratio <= 0
  C_HV_TOTAL = 84,      // .perform_gain_harvest: total <= 0
  C_HV_ROOM = 85,       // .perform_gain_harvest: room <= 0.01
  C_HV_FIRST = 86,      // .perform_gain_harvest: taxable(first_lot, FALSE) <= 0
  C_HV_ALL = 87,        // .perform_gain_harvest: taxable(total) <= room
  C_HV_MID = 88,        // .perform_gain_harvest: taxable(mid) > room
  C_HV_TOL = 89,        // .perform_gain_harvest: hi - lo < total * 1e-10
  C_HV_N = 90,          // .perform_gain_harvest: n <= 0 || taxable(n) <= 0
  C_HV_TAXN = 91,       // .perform_gain_harvest (taxable): n <= 0
  C_CY_PREPAID = 92,    // .sim_close_years: prepaid[j] > 0
  C_CY_GP = 93,         // .sim_close_years: isTRUE(use_gp) && y_last > Jahr && cgt_base_taxed_ytd > 0
  C_VT_SHARE = 94,      // .vp_taxes: sum(taxable) > 0
  // Bedingungen, die R nur mit details = TRUE auswertet
  C_D_VP = 95,          // .perform_trade_sell: vorabpauschale_paid > 0
  C_D_SPB = 96,         // .perform_trade_sell: result$spb_used > 0
  C_D_EXG = 97,         // .perform_trade_sell: lot_result$exempt_gain > 0
  C_D_EXL = 98,         // .perform_trade_sell: lot_result$exempt_loss > 0
  C_D_PAID = 99,        // .pay_one: details && remaining - unpaid > 0
  C_D_DUE = 100,        // .settle_p23: details && length(info) && any(due > 0)
  C_D_REST = 101,       // .settle_p23: abs(rest) >= 0.005
  C_D_DEV = 102,        // .sim_day_rebalance: dev > balance_thresh
  C_D_CARRY = 103,      // .handle_year_change: details && carryforward_offset > 0
  C_D_G23 = 104         // .tariff_close: g23 > 0
};

struct Event {
  int code, site, day, asset;   // day 1-basiert, asset 0-basiert (-1: keins)
  int aux, y_off, ny;           // EV_TAX_UNPAID: Bezeichnung und Jahre (ev_ints[y_off .. y_off + ny - 1])
  int v_off, nv;                // details (DT_*): Werte ev_vals[v_off .. v_off + nv - 1]
  double d0, d1;
};

struct Fee {
  int on;
  double fixed, percent, min, max;
};

struct Status {
  double count, price, worth, money, total, target, actual, differ;
};

struct Lot {
  double date, count, price, remaining, original, vp;
  int has_vp;                   // Feld vp vorhanden (R: erst ab der ersten Festsetzung am 31.12.)
};

// Verkauf (Eintrag in trades$sells); regime RG_NONE: tax_mode "none" (Steuerangaben NA)
struct Sell {
  double date, count, price, gain, taxes, exempt;
  int regime, has_exempt;
};

// Steuerbuchung (trades$taxes): kind 1 Vorabpauschale, 2 § 23-Steuer bzw. Veranlagung
struct TaxEntry {
  int kind;
  double event_date, assessment_date, gross, bonus, taxable, spb_used, paid;
};

struct VPPend {
  int asset;
  double flat_rate, bonus, assessment_date;
};

// sim_mem$totals; p23_due und ps_net_by als (Asset, Betrag) in der Reihenfolge der Namen in R
struct Totals {
  double v[TT_N];
  std::vector<VPPend> vp_pending;
  std::vector<std::pair<int, double>> p23_due, ps_net_by;
};

struct DueInfo {
  int year;
  double D, p23, ded;
  int by_p23;
};

// Eingaben je Asset (Zeiger des Hosts, waehrend des Laufs gueltig)
struct AssetIn {
  const double* sig_buy = nullptr;    // Signalwerte als double (logisch: 0/1, NA = R's NA)
  const double* sig_sell = nullptr;
  const double* event_w = nullptr;    // Spalte aus event_weight (n Tage) oder nullptr
  const double* base_rates = nullptr; // market$base_rates (n Tage) oder nullptr
  int style = 0;                      // 0 bnh, 1 signal
  int64_t start_idx = 1;              // asset_start_indices (1-basiert)
  int64_t start_day = 0;              // Tag (1-basiert) mit asset_starts == flag_date, sonst 0
  int initial = 0;                    // in initial_assets
  int regime = 0;                     // fl$tax_regimes (Regime)
  int no_split = 0;                   // cfg$no_split (Fonds-Wrapper)
  double spread = 0.0;                // spread_rate (Anteil)
  double share = 0.0;                 // strategy[[name]]$share (Sparplan-Gewicht)
  double bonus = 0.0;                 // assets$bonus (Teilfreistellung)
  Status st0{};                       // Status nach .sim_init_weights
};

// Ergebnis-Vektoren je Asset (Speicher des Hosts, Laenge n, von den Hosts mit 0 vorbelegt; worth, money, total und
// share beschreibt der Kern je Tag, flows nur an Tagen mit Zahlung, sonst bleibt die 0)
struct ReportOut {
  double *worth, *money, *flows, *total, *share;
};

struct NAError {
  int site, day, asset, code;
  double d0;
  // day als 32-Bit-Feld wie Event::day: n <= 2^31 - 1 (Eingangspruefung sl_sim_pruef_engine)
  NAError(int s = 0, int64_t d = 0, int a = -1, int c = EV_NA_COND, double v = 0.0)
      : site(s), day((int) d), asset(a), code(c), d0(v) {}
};

// R-Wahrheitswerte: 0 FALSE, 1 TRUE, 2 NA
typedef int lgl;
static inline lgl rl_cmp_nan(double a, double b) { return (a != a || b != b) ? 1 : 0; }
static inline lgl r_gt(double a, double b) { return rl_cmp_nan(a, b) ? 2 : (a > b ? 1 : 0); }
static inline lgl r_ge(double a, double b) { return rl_cmp_nan(a, b) ? 2 : (a >= b ? 1 : 0); }
static inline lgl r_le(double a, double b) { return rl_cmp_nan(a, b) ? 2 : (a <= b ? 1 : 0); }
static inline lgl r_lt(double a, double b) { return rl_cmp_nan(a, b) ? 2 : (a < b ? 1 : 0); }
static inline lgl r_eq(double a, double b) { return rl_cmp_nan(a, b) ? 2 : (a == b ? 1 : 0); }
static inline lgl r_ne(double a, double b) { return rl_cmp_nan(a, b) ? 2 : (a != b ? 1 : 0); }
// r_and: simlev_r_and; R's min/max zweier Zahlen: simlev_min2, simlev_max2 (slk_iho_core.h, seit 1.6.3)
static inline lgl r_or(lgl a, lgl b) { return (a == 1 || b == 1) ? 1 : ((a == 2 || b == 2) ? 2 : 0); }
static inline lgl r_not(lgl a) { return a == 2 ? 2 : 1 - a; }
static inline lgl r_lgl(double x) { return x != x ? 2 : (x != 0 ? 1 : 0); }   // as.logical eines Signals
static inline lgl r_bool(bool b) { return b ? 1 : 0; }

// civil_from_days/days_from_civil (eng_civil, eng_days): slk_sim_prepare.h
using simlev_prepare::eng_civil;
using simlev_prepare::eng_days;
// Jahr eines Datums (Tageszahl, auch gebrochen: abgerundet wie format(, "%Y"))
static inline int eng_year(double day) {
  int y, m, d;
  eng_civil((long) std::floor(day), y, m, d);
  return y;
}

class Engine {
 public:
  // ── Eingaben ──
  // Tage (Zaehler und Tagesparameter int64_t; die Tagesnummer in Event::day, NAError::day und den Startindizes ist
  // 32 Bit, die Eingaenge in slc_sim_eingang.cpp begrenzen n und na daher auf 2^31 - 1) und Assets
  int64_t n = 0;
  int na = 0;
  const uint32_t* flags = nullptr;         // Tagesflags (n)
  const double* dca_n = nullptr;           // flag_dca_n (n)
  const double* day = nullptr;             // flag_date als Tageszahl (n)
  std::vector<AssetIn> in;
  // Kurse je Asset: pxp[a] zeigt auf die Eingabe des Hosts; erst ein Split legt die Kopie px[a] an und rechnet sie
  // um (seit 1.6.3; bis 1.6.2 je Lauf eine Kopie jeder Reihe). Die Hosts lesen px[a] nur bei px_changed[a].
  std::vector<const double*> pxp;
  std::vector<std::vector<double>> px;
  std::vector<double> no_sig;              // seit 1.6.1: FALSE an jedem Tag fuer Assets ohne Signalspalte (leerer Zeiger)
  std::vector<char> px_changed;            // Kursreihe durch einen Split geaendert
  int fractions = 0, fees_on = 0, balance_mode = 0, balance_dca = 0;
  int thresh_set = 0, thresh_relative = 0, has_event_weight = 0;
  int person = 0, use_spb = 0, loss_pot = 0, liquidate = 0, has_marginal = 0, stopp_year = 0;
  int details = 0;                         // details-Ausgaben als Ereignisse DT_*
  double balance_thresh = 0.0, dca_value = 0.0;
  double eff_rate = 0.0, marginal = 0.0, ps_threshold = 0.0, spb = 0.0, soli_factor = 1.0, church_k = 0.0;
  double split_lo = 0.0, split_hi = 0.0;
  Fee fee_order{}, fee_dca{}, fee_cust{};   // fee_cust: Depotgebuehr (seit 1.6.5)
  double fee_paid0 = 0.0;                  // .fee_env$paid vor dem Lauf
  double tot0[TT_N] = {0};
  // Tarifweg (tariff_env)
  int tariff_on = 0, has_zve_all = 0;
  double zve_all = 0.0;
  simlev::TariffCore tariff;
  std::vector<std::pair<int, double>> zve;
  // ── Zustand und Ergebnis ──
  std::vector<Status> st;
  std::vector<ReportOut> rep;
  std::vector<std::vector<Lot>> buys;
  std::vector<int64_t> front;              // fifo_front je Asset (1-basiert)
  std::vector<std::vector<Sell>> sells;
  std::vector<std::vector<TaxEntry>> taxes;
  Totals T;
  double fee_paid = 0.0, tax_unpaid = 0.0;
  int64_t ewb_n = 0, ewb_first = 0;        // seit 1.6.5: Ereignistage mit unbrauchbarem event_weight
  int64_t sb_n = 0, sb_first = 0, sb_last = 0;   // seit 1.7.0: Tage mit Kauf- und Verkaufssignal zugleich
  // seit 1.7.0: Handelstage je Asset (nh[a][t - 1] != 0: Asset a handelt am Tag t nicht; leer: alle handeln an jedem
  // nicht aufgefuellten Tag) und was bis zum naechsten eigenen Handelstag wartet: Geld aus dem Sparplan (dca_wait, Kauf
  // mit Sparplangebuehr), die Ernte des Jahres hv_year (hv_wait) und der Rest eines Rebalancings (rp_on): Verkaufsziel
  // rp_sell (Erloes nach Gebuehr, vor Steuer) und offene Ansprueche der Kaeufer rp_claim (rp_cash: nur als Geld)
  std::vector<const int32_t*> nh;
  std::vector<char> dca_wait, hv_wait, rp_cash;
  std::vector<int> hv_year;
  std::vector<double> rp_sell, rp_claim;
  bool rp_on = false;
  // Tage mit Terminen oder Signalen an Tagen ohne eigenen Handel (Hinweis)
  int64_t kw_n = 0, kw_first = 0, kw_last = 0;
  // seit 1.7.0: Ernte: Pruefung der Kosten (harvest_rule(cost_check)), Termin Monat * 100 + Tag, Jahr einer vorgezogenen
  // Ernte je Asset und Tage mit vorgezogener Ernte (Hinweis)
  int hv_check = 1, hv_md = 0;
  int64_t hp_n = 0, hp_first = 0;
  std::vector<int> hv_done;
  // seit 1.7.0: Zinsen des Jahres je Asset (cash_rate > 0, Steuer "person"): Kapitalertrag zum 31.12. und am Laufende
  int int_on = 0;
  std::vector<slc_sum> cash_int;
  // seit 1.7.0: Betrag zusaetzlich zur letzten Sparrate des Laufs (Tag dca_last, 1-basiert; 0 = keiner)
  double dca_extra = 0.0;
  int64_t dca_last = 0;
  int cash_on = 0;                         // seit 1.7.0: Zins auf Geld (cash_rate != 0)
  double cash_g = 1.0;                     // Faktor je Kalendertag (1 + cash_rate / 100)^(1 / 365,25)
  std::vector<std::array<double, simlev::TR_N>> rows;      // tariff_env$rows (Jahreszeilen)
  std::vector<std::pair<int, double>> ks;                  // tariff_env$ks (Jahr -> KiSt-Saldo), Reihenfolge wie R
  double refund_due = 0.0;
  std::vector<DueInfo> due_info;
  std::vector<Event> events;
  std::vector<int> ev_ints;                // Ganzzahlen der Ereignisse (Jahre, Asset-Indizes)
  std::vector<double> ev_vals;             // Werte der details-Ereignisse
  NAError err;

  void init(int64_t n_days, int n_assets) {
    n = n_days;
    na = n_assets;
    in.assign((std::size_t) na, AssetIn());
    rep.assign((std::size_t) na, ReportOut{nullptr, nullptr, nullptr, nullptr, nullptr});
    px.assign((std::size_t) na, std::vector<double>());
    pxp.assign((std::size_t) na, nullptr);
    no_sig.clear();
    px_changed.assign((std::size_t) na, 0);
    nh.clear();
  }

  // Vorbereitung (slk_sim_prepare.h) aus den flachen Angaben F, dann setup(). Aus I gelten
  // day, price, sig_buy, sig_sell, ai (Stil, no_split; Startindizes setzt die Vorbereitung), ad (share) und
  // reports (Tag 1 setzt die Vorbereitung); I.flags, I.dca_n und I.st0 werden hier gesetzt.
  // Rueckgabe wie setup(), 10 + Code von simlev_prepare::prepare bei fehlerhaften Angaben.
  std::vector<int32_t> prep_flags, prep_ai;
  std::vector<double> prep_dca_n, prep_st0;
  int setup_prepared(Input I, const simlev_prepare::PrepFlat& F) {
    if (I.n < 1 || I.na < 1 || !I.ai || !I.ad || !I.reports || !F.pi || !F.pd || !F.start) return 1;
    const std::size_t nn = (std::size_t) I.n, nk = (std::size_t) I.na;
    simlev_prepare::PrepIn P;
    simlev_prepare::prep_from_flat(F, P);
    const bool handel = F.pi[simlev_prepare::PI_HANDEL] != 0;
    if (handel && !F.filled) return 1;
    if (handel) P.nohandel = F.filled + I.n;   // seit 1.7.0: je Asset n Werte hinter den Tagen
    std::vector<int32_t> style(nk), no_split(nk), aux(3 * nk);
    std::vector<double> share(nk), rep0(3 * nk);
    for (std::size_t a = 0; a < nk; a++) {
      style[a] = I.ai[AI_N * a + AI_STYLE];
      no_split[a] = I.ai[AI_N * a + AI_NO_SPLIT];
      share[a] = I.ad[AD_N * a + AD_SHARE];
    }
    P.n = I.n; P.na = I.na; P.day = I.day; P.price = I.price; P.sig_buy = I.sig_buy; P.sig_sell = I.sig_sell;
    P.style = style.data(); P.no_split = no_split.data(); P.share = share.data();
    prep_flags.assign(nn, 0);
    prep_dca_n.assign(nn, 0.0);
    prep_st0.assign(8 * nk, 0.0);
    simlev_prepare::PrepOut O;
    O.flags = prep_flags.data(); O.dca_n = prep_dca_n.data(); O.st0 = prep_st0.data(); O.rep0 = rep0.data();
    O.aux = aux.data();
    const int pr = simlev_prepare::prepare(P, O);
    if (pr) return 10 + pr;
    prep_ai.assign(I.ai, I.ai + AI_N * nk);
    for (std::size_t a = 0; a < nk; a++) {
      prep_ai[AI_N * a + AI_START_IDX] = aux[3 * a];
      prep_ai[AI_N * a + AI_START_DAY] = aux[3 * a + 1];
      prep_ai[AI_N * a + AI_INITIAL] = aux[3 * a + 2];
      double* const* r = I.reports + 5 * a;
      if (!r[0] || !r[1] || !r[3]) return 3;
      r[0][0] = rep0[3 * a];
      r[1][0] = rep0[3 * a + 1];
      r[3][0] = rep0[3 * a + 2];
    }
    I.flags = prep_flags.data();
    I.dca_n = prep_dca_n.data();
    I.st0 = prep_st0.data();
    I.ai = prep_ai.data();
    const int rs = setup(I);
    if (rs) return rs;
    hv_md = P.harvest_on ? P.harvest_md : 0;   // seit 1.7.0: Termin der Ernte (vorgezogene Ernte)
    if (!handel) return rs;
    for (std::size_t a = 0; a < nk; a++) nh.push_back(P.nohandel + a * nn);
    return 0;
  }

  // Flache Eingabe uebernehmen; Rueckgabe 0 in Ordnung, sonst Nummer der fehlerhaften Angabe
  int setup(const Input& I) {
    if (I.n < 1 || I.na < 1 || !I.flags || !I.dca_n || !I.day || !I.price || !I.sig_buy || !I.sig_sell || !I.ai ||
        !I.ad || !I.st0 || !I.ci || !I.cd || !I.fees || !I.tot0 || !I.reports)
      return 1;
    init(I.n, (int) I.na);   // na <= 2^31 - 1 (Eingangspruefung sl_sim_pruef_engine)
    flags = reinterpret_cast<const uint32_t*>(I.flags);
    dca_n = I.dca_n;
    day = I.day;
    has_event_weight = I.event_w != nullptr;
    for (int a = 0; a < na; a++) {
      AssetIn& A = in[a];
      if (!I.price[a]) return 2;
      // Seit 1.6.1 darf ein Asset ohne Signalstil (bnh) leere Zeiger fuer die Signale haben (Python, Julia: keine
      // Spalte); sie lesen sich wie FALSE an jedem Tag, also wie die bis 1.6.0 von den Hosts angelegten Nullspalten.
      if (!I.sig_buy[a] || !I.sig_sell[a]) {
        if (I.ai[(std::size_t) AI_N * a + AI_STYLE] == 1) return 2;
        if (no_sig.empty()) no_sig.assign((std::size_t) n, 0.0);
      }
      pxp[a] = I.price[a];
      A.sig_buy = I.sig_buy[a] ? I.sig_buy[a] : no_sig.data();
      A.sig_sell = I.sig_sell[a] ? I.sig_sell[a] : no_sig.data();
      A.event_w = I.event_w ? I.event_w[a] : nullptr;
      A.base_rates = I.base_rates ? I.base_rates[a] : nullptr;
      const int32_t* ai = I.ai + (std::size_t) AI_N * a;
      A.style = ai[AI_STYLE];
      A.start_idx = ai[AI_START_IDX];
      A.start_day = ai[AI_START_DAY];
      A.initial = ai[AI_INITIAL];
      A.regime = ai[AI_REGIME];
      A.no_split = ai[AI_NO_SPLIT];
      const double* ad = I.ad + (std::size_t) AD_N * a;
      A.spread = ad[AD_SPREAD];
      A.share = ad[AD_SHARE];
      A.bonus = ad[AD_BONUS];
      const double* s0 = I.st0 + 8 * (std::size_t) a;
      A.st0 = Status{s0[0], s0[1], s0[2], s0[3], s0[4], s0[5], s0[6], s0[7]};
      double* const* r = I.reports + 5 * (std::size_t) a;
      if (!r[0] || !r[1] || !r[2] || !r[3] || !r[4]) return 3;
      rep[a] = ReportOut{r[0], r[1], r[2], r[3], r[4]};
    }
    fractions = I.ci[CI_FRACTIONS];
    fees_on = I.ci[CI_FEES_ON];
    balance_mode = I.ci[CI_BALANCE_MODE];
    balance_dca = I.ci[CI_BALANCE_DCA];
    thresh_set = I.ci[CI_THRESH_SET];
    thresh_relative = I.ci[CI_THRESH_REL];
    person = I.ci[CI_PERSON];
    use_spb = I.ci[CI_USE_SPB];
    loss_pot = I.ci[CI_LOSS_POT];
    liquidate = I.ci[CI_LIQUIDATE];
    has_marginal = I.ci[CI_HAS_MARGINAL];
    stopp_year = I.ci[CI_STOPP_YEAR];
    if (stopp_year < -ENG_JAHR_MAX || stopp_year > ENG_JAHR_MAX) return 1;   // seit 1.6.4 (stopp_year + 1 lief ueber)
    has_zve_all = I.ci[CI_HAS_ZVE_ALL];
    details = I.ci[CI_DETAILS];
    hv_check = I.ci[CI_HV_CHECK];
    balance_thresh = I.cd[CD_BALANCE_THRESH];
    dca_value = I.cd[CD_DCA_VALUE];
    fee_paid0 = I.cd[CD_FEE_PAID0];
    eff_rate = I.cd[CD_EFF_RATE];
    marginal = I.cd[CD_MARGINAL];
    ps_threshold = I.cd[CD_PS_THRESHOLD];
    spb = I.cd[CD_SPB];
    soli_factor = I.cd[CD_SOLI_FACTOR];
    church_k = I.cd[CD_CHURCH_K];
    split_lo = I.cd[CD_SPLIT_LO];
    split_hi = I.cd[CD_SPLIT_HI];
    zve_all = I.cd[CD_ZVE_ALL];
    dca_extra = I.cd[CD_DCA_EXTRA];
    if (!std::isfinite(dca_extra)) return 1;
    {   // seit 1.7.0: Geldzins je Kalendertag; 0 wie bisher (kein Zins)
      const double cr = I.cd[CD_CASH_RATE];
      if (!std::isfinite(cr) || cr <= -100) return 1;
      cash_on = cr != 0;
      cash_g = 1.0;
      if (cash_on) {
        const double b = 1 + cr / 100;
        sl_r_pow(1, &b, 1 / 365.25, &cash_g);
      }
      int_on = person && cr > 0;   // seit 1.7.0: Zinsen als Kapitalertrag (nur positive Zinsen auf Guthaben)
    }
    fee_order = Fee{(int) I.fees[0], I.fees[1], I.fees[2], I.fees[3], I.fees[4]};
    fee_dca = Fee{(int) I.fees[5], I.fees[6], I.fees[7], I.fees[8], I.fees[9]};
    fee_cust = Fee{(int) I.fees[10], I.fees[11], I.fees[12], I.fees[13], I.fees[14]};
    for (int k = 0; k < TT_N; k++) tot0[k] = I.tot0[k];
    std::vector<double> par(I.tariff_par ? I.tariff_par : (const double*) nullptr,
                            I.tariff_par ? I.tariff_par + I.n_tariff_par : (const double*) nullptr);
    if (!tariff.init(par)) return 4;
    tariff_on = tariff.on ? 1 : 0;
    zve.clear();
    for (int64_t k = 0; k < I.n_zve; k++) zve.emplace_back((int) I.zve[2 * k], I.zve[2 * k + 1]);
    return 0;
  }

  // Lauf mit Abschluss des letzten Jahres; Rueckgabe 0 in Ordnung, 1 Abbruch (err)
  int run() {
    st.resize((std::size_t) na);
    buys.assign((std::size_t) na, std::vector<Lot>());
    front.assign((std::size_t) na, 1);
    sells.assign((std::size_t) na, std::vector<Sell>());
    taxes.assign((std::size_t) na, std::vector<TaxEntry>());
    for (int a = 0; a < na; a++) st[a] = in[a].st0;
    for (int k = 0; k < TT_N; k++) T.v[k] = tot0[k];
    T.vp_pending.clear();
    T.p23_due.clear();
    T.ps_net_by.clear();
    fee_paid = fee_paid0;
    tax_unpaid = 0.0;
    ewb_n = ewb_first = 0;
    sb_n = sb_first = sb_last = 0;
    kw_n = kw_first = kw_last = 0;
    hp_n = hp_first = 0;
    hv_done.assign((std::size_t) na, INT32_MIN);
    cash_int.assign((std::size_t) na, slc_sum(0.0));
    dca_last = 0;
    if (dca_extra != 0)
      for (int64_t i = n; i >= 1; i--)
        if (dca_n[i - 1] > 0) { dca_last = i; break; }
    dca_wait.assign((std::size_t) na, 0);
    hv_wait.assign((std::size_t) na, 0);
    rp_cash.assign((std::size_t) na, 0);
    hv_year.assign((std::size_t) na, 0);
    rp_sell.assign((std::size_t) na, 0.0);
    rp_claim.assign((std::size_t) na, 0.0);
    rp_on = false;
    bt_open = false;
    rows.clear();
    ks.clear();
    refund_due = 0.0;
    due_info.clear();
    events.clear();
    ev_ints.clear();
    ev_vals.clear();
    fee_cur = nullptr;
    quiet = false;
    try {
      run_days();
      close_years();
      if (ewb_n > 0) warn(EV_EVW_BAD, 0, ewb_first, -1, (double) ewb_n);   // seit 1.6.5
      if (sb_n > 0) warn(EV_SIG_BOTH, 0, sb_first, -1, (double) sb_n);     // seit 1.7.0
      if (kw_n > 0) warn(EV_KAL_WAIT, 0, kw_first, -1, (double) kw_n);     // seit 1.7.0
      if (hp_n > 0) warn(EV_HV_PRE, 0, hp_first, -1, (double) hp_n);       // seit 1.7.0
      // seit 1.6.4: Ueberlauf nach der letzten Marktbewertung (Kaeufe, Steuern am Ende)
      for (int a = 0; a < na; a++)
        if (std::isinf(st[a].count) || std::isinf(st[a].money)) throw NAError(0, n, a, EV_NONFINITE, st[a].money);
    } catch (const NAError& e) {
      err = e;
      return 1;
    }
    return 0;
  }

  // ── Ausgaben (flach) ──
  void status_out(double* o) const {
    for (int a = 0; a < na; a++) {
      const Status& s = st[a];
      double* p = o + 8 * (std::size_t) a;
      p[0] = s.count; p[1] = s.price; p[2] = s.worth; p[3] = s.money;
      p[4] = s.total; p[5] = s.target; p[6] = s.actual; p[7] = s.differ;
    }
  }
  void totals_out(double* o) const { for (int k = 0; k < TT_N; k++) o[k] = T.v[k]; }
  // Lots: date, count, price, remaining, original, vp, has_vp (7 je Lot)
  void lots_out(int a, double* o) const {
    for (const Lot& l : buys[a]) {
      o[0] = l.date; o[1] = l.count; o[2] = l.price; o[3] = l.remaining; o[4] = l.original; o[5] = l.vp;
      o[6] = l.has_vp;
      o += 7;
    }
  }
  // Kompakte Lot-Ausgabe (seit 1.6.3): nur die offenen Lots (remaining > 0; NaN zaehlt nicht) eines Assets, die
  // open_lots im Modus tax_mode = "person" liest (R .sim_lots_frame, Python/Julia gleich), spaltenweise in vier
  // Spalten zu k = open_lots_n(a) Werten: date, units (= remaining), price, vp (0, solange keine Vorabpauschale
  // festgesetzt ist, wie R b[["vp"]] %||% 0). Werte unveraendert kopiert. o: 4 k Werte, Speicher des Aufrufers.
  // Mit buys[a].size(), sells[a].size() und taxes[a].size() (die Zaehler) ersetzt das die Einzelobjekte je Lot,
  // Verkauf und Steuerbuchung, die die Sprachen sonst nur zaehlen (A9).
  int64_t open_lots_n(int a) const {
    int64_t k = 0;
    for (const Lot& l : buys[a]) if (l.remaining > 0) k++;
    return k;
  }
  void open_lots_out(int a, double* o) const {
    const int64_t k = open_lots_n(a);
    int64_t j = 0;
    for (const Lot& l : buys[a]) {
      if (!(l.remaining > 0)) continue;
      o[j] = l.date; o[k + j] = l.remaining; o[2 * k + j] = l.price; o[3 * k + j] = l.has_vp ? l.vp : 0.0;
      j++;
    }
  }
  // Verkaeufe: date, count, price, gain, taxes, regime, exempt, has_exempt (8 je Verkauf)
  void sells_out(int a, double* o) const {
    for (const Sell& s : sells[a]) {
      o[0] = s.date; o[1] = s.count; o[2] = s.price; o[3] = s.gain; o[4] = s.taxes; o[5] = s.regime;
      o[6] = s.exempt; o[7] = s.has_exempt;
      o += 8;
    }
  }
  // Steuerbuchungen: kind, event_date, assessment_date, gross, bonus, taxable, spb_used, paid (8 je Eintrag)
  void taxes_out(int a, double* o) const {
    for (const TaxEntry& e : taxes[a]) {
      o[0] = e.kind; o[1] = e.event_date; o[2] = e.assessment_date; o[3] = e.gross; o[4] = e.bonus;
      o[5] = e.taxable; o[6] = e.spb_used; o[7] = e.paid;
      o += 8;
    }
  }
  // Ereignisse: 9 Ganzzahlen (code, site, day, asset, aux, y_off, ny, v_off, nv) und 2 Zahlen (d0, d1) je Ereignis
  void events_out(int32_t* oi, double* od) const {
    for (const Event& e : events) {
      oi[0] = e.code; oi[1] = e.site; oi[2] = e.day; oi[3] = e.asset; oi[4] = e.aux; oi[5] = e.y_off; oi[6] = e.ny;
      oi[7] = e.v_off; oi[8] = e.nv;
      od[0] = e.d0; od[1] = e.d1;
      oi += 9;
      od += 2;
    }
  }
  // Jahreszeilen des Tarifwegs (TR_N je Zeile) und KiSt-Salden (Jahr, Betrag)
  void rows_out(double* o) const {
    for (const auto& r : rows) {
      for (int k = 0; k < simlev::TR_N; k++) o[k] = r[k];
      o += simlev::TR_N;
    }
  }
  void ks_out(double* o) const {
    for (const auto& p : ks) {
      o[0] = p.first;
      o[1] = p.second;
      o += 2;
    }
  }

 private:
  const Fee* fee_cur = nullptr;            // .fee_env$current
  bool quiet = false;                      // Probelauf: Warnungen verwerfen
  std::vector<int> active;                 // aktive Assets (Reihenfolge der Strategie)
  std::vector<double> buf;                 // Puffer
  std::vector<double> buf2, buf3, buf4, buf5;
  // seit 1.6.3 Puffer je Funktion statt neuer Vektoren an jedem Ereignistag (jede Funktion nur fuer sich, keine
  // ruft sich selbst): calculate_sell_count (sc_*), day_dca (dca_*), day_rebalance (rb_*), day_split (sp_held)
  std::vector<double> sc_cu, sc_cc, sc_cv;   // Vorsummen der Lot-Tabelle von sell_count (je Aufruf nur so weit wie noetig)
  std::vector<double> dca_tot, dca_def, dca_alloc;
  std::vector<double> rb_targets, rb_actual, rb_ow, rb_devs, rb_differ, rb_tot;
  std::vector<double> rb_tgt, rb_cnt, rb_fp, rb_dx, rb_h0, rb_e;   // seit 1.7.0: Plan der Verkaeufe (reb_plan)
  std::vector<char> rb_cash, sp_held;

  bool cond(lgl v, int site, int64_t t, int a) {
    if (v == 2) throw NAError(site, t, a);
    return v == 1;
  }
  void warn(int code, int site, int64_t t, int a, double d0 = 0.0, double d1 = 0.0, int aux = 0,
            const std::vector<int>* years = nullptr) {
    if (quiet) return;
    Event e{code, site, (int) t, a, aux, (int) ev_ints.size(), 0, (int) ev_vals.size(), 0, d0, d1};
    if (years) {
      ev_ints.insert(ev_ints.end(), years->begin(), years->end());
      e.ny = (int) years->size();
    }
    events.push_back(e);
  }
  // details-Ausgaben: nur mit details = TRUE und nicht im Probelauf (R: details = FALSE dort)
  bool det() const { return details && !quiet; }
  void detail(int code, int64_t t, int a, std::initializer_list<double> v, int aux = 0,
              const std::vector<int>* ints = nullptr) {
    detail_v(code, t, a, v.begin(), (int) v.size(), aux, ints);
  }
  void detail_v(int code, int64_t t, int a, const double* v, int nv, int aux = 0,
                const std::vector<int>* ints = nullptr) {
    if (!det()) return;
    Event e{code, 0, (int) t, a, aux, (int) ev_ints.size(), 0, (int) ev_vals.size(), nv, 0.0, 0.0};
    if (ints) {
      ev_ints.insert(ev_ints.end(), ints->begin(), ints->end());
      e.ny = (int) ints->size();
    }
    ev_vals.insert(ev_vals.end(), v, v + nv);
    events.push_back(e);
  }
  static int sell_reason(int site) {
    switch (site) {
      case S_SELL_TRADE: return RS_TRADE;
      case S_SELL_SIG_EXIT: return RS_SIG_EXIT;
      case S_SELL_REBAL: return RS_REBAL;
      case S_SELL_LIQ: return RS_LIQ;
      case S_SELL_TAX: return RS_TAX;
      case S_SELL_SPLIT: return RS_SPLIT;
      case S_SELL_CUSTODY: return RS_CUSTODY;
      default: return RS_HARVEST;
    }
  }
  bool has(int64_t t, uint32_t f) const { return (flags[t - 1] & f) != 0; }
  // seit 1.6.5: Rundungsrest-Grenze relativ zum Depotwert statt fester Betraege (bis 1.6.4
  // money > 0 bei Handelskaeufen, also Kaeufe von rund 3e-16 Anteilen aus Rundungsresten). Seit 1.6.6
  // auch fuer den Startkauf mit Gebuehr (C_BWF_START), den Restkauf im Rebalancing (C_REB_REST) und als Untergrenze der
  // Rebalancing-Verkaeufe (C_REB_SELL); bis 1.6.5 dort fest 0,005 EUR bzw. > 0, die Restverteilung ab 0,01 EUR entfaellt.
  // Depotwert: Geld > 0 und Wert der Bestaende zum Kurs des Tages (nicht endliche Kurse zaehlen nicht).
  static constexpr double REST_REL = 1e-12;
  double rest_floor(int64_t t) const {
    slc_sum v = 0.0;
    for (int a = 0; a < na; a++) {
      const double m = st[a].money;
      if (m > 0) v += m;
      const double w = st[a].count * pxp[a][t - 1];
      if (std::isfinite(w) && w > 0) v += w;
    }
    return REST_REL * v;
  }
  static const Fee* fee_ptr(const Fee& f) { return f.on ? &f : nullptr; }   // NULL = keine Gebuehr
  static double spread_buy(double price, double spread) { return price * (1 + spread / 2); }
  static double spread_sell(double price, double spread) { return price * (1 - spread / 2); }
  static double fee_amount(const Fee& f, double volume) {
    return simlev_min2(simlev_max2(f.fixed + f.percent * volume, f.min), f.max);
  }
  double fee_volume(const Fee& f, double money, int64_t t, int a) {
    double v = (money - f.fixed) / (1 + f.percent);
    double fee = f.fixed + f.percent * v;
    if (cond(r_lt(fee, f.min), C_FEE_VOLUME, t, a)) v = money - f.min;
    else if (cond(r_gt(fee, f.max), C_FEE_VOLUME, t, a)) v = money - f.max;
    return simlev_max2(0.0, v);
  }

  // ── Kerne wie core/simulation_core_impl.h (dieselbe Rechnung, Zustand als Strukturen) ──
  void total_report(int64_t t) {
    const int64_t i0 = t - 1;
    for (int a = 0; a < na; a++) {
      Status& s = st[a];
      const double price = pxp[a][i0];
      s.price = price;
      const double worth = price * s.count;
      s.worth = worth;
      rep[a].worth[i0] = worth;
      const double money = s.money;
      rep[a].money[i0] = money;
      const double total = money + worth;
      s.total = total;
      rep[a].total[i0] = total;
    }
    slc_sum tw = 0.0;
    for (int a = 0; a < na; a++) tw += st[a].total;
    const double total_worth = tw;
    for (int a = 0; a < na; a++) {
      const double w = (total_worth > 0) ? (st[a].total / total_worth) : 0.0;
      st[a].differ = w;
      rep[a].share[i0] = w;
    }
  }

  void market_update(int64_t t) {
    const int64_t i0 = t - 1;
    slc_sum tp = 0.0;
    buf.resize((std::size_t) na);
    for (int a = 0; a < na; a++) {
      Status& s = st[a];
      const double price = pxp[a][i0];
      const double worth = s.count * price;
      const double total = worth + s.money;
      // seit 1.6.4: Ueberlauf (Kurse oder Betraege ausserhalb des Zahlbereichs) bricht ab; NA bleibt NA
      if (std::isinf(total) || std::isinf(s.count)) throw NAError(0, t, a, EV_NONFINITE, total);
      buf[a] = total;
      tp += total;
      rep[a].worth[i0] = worth;
      rep[a].money[i0] = s.money;
      rep[a].flows[i0] = 0.0;
      rep[a].total[i0] = total;
      s.price = price;
      s.worth = worth;
      s.total = total;
    }
    const double total_portfolio = tp;
    for (int a = 0; a < na; a++) {
      const double w = (total_portfolio > 0) ? (buf[a] / total_portfolio) : 0.0;
      rep[a].share[i0] = w;
      st[a].differ = w;
    }
    if (std::isinf(total_portfolio)) throw NAError(0, t, -1, EV_NONFINITE, total_portfolio);   // seit 1.6.4
  }

  void batch_market_update(int64_t start_idx, int64_t end_idx) {
    const int64_t nd = end_idx - start_idx + 1;
    if (nd <= 0) return;
    buf.assign((std::size_t) nd, 0.0);
    std::vector<slc_sum> tot((std::size_t) nd);   // Gesamtwert je Tag über die Anlagen (Summenregel)
    for (int a = 0; a < na; a++) {
      Status& s = st[a];
      const double count = s.count;
      double money = s.money;
      const double* prices = pxp[a];
      double last_worth = 0.0, last_total = 0.0, last_price = 0.0;
      slc_sum zi = int_on ? cash_int[a] : slc_sum(0.0);   // seit 1.7.0: Zinsen des Jahres (Summenregel)
      for (int64_t d = 0; d < nd; d++) {
        const int64_t idx = start_idx - 1 + d;
        if (cash_on && idx > 0) {   // seit 1.7.0: Geldzins je Kalendertag (mit Steuer: Zinsen fuer den Kapitalertrag)
          const double m2 = money * cash_g;
          if (int_on && money > 0 && m2 > money) zi += m2 - money;
          money = m2;
        }
        const double price = prices[idx];
        const double worth = count * price;
        const double total = worth + money;
        if (std::isinf(total)) throw NAError(0, idx + 1, a, EV_NONFINITE, total);   // seit 1.6.4
        rep[a].worth[idx] = worth;
        rep[a].money[idx] = money;
        rep[a].flows[idx] = 0.0;
        rep[a].total[idx] = total;
        tot[(std::size_t) d] += total;
        last_price = price;
        last_worth = worth;
        last_total = total;
      }
      s.money = money;
      s.price = last_price;
      s.worth = last_worth;
      s.total = last_total;
      if (int_on) cash_int[a] = zi;
    }
    for (int64_t d = 0; d < nd; d++) buf[(std::size_t) d] = tot[(std::size_t) d];
    for (int a = 0; a < na; a++) {
      double last_weight = 0.0;
      for (int64_t d = 0; d < nd; d++) {
        const int64_t idx = start_idx - 1 + d;
        if (a == 0 && std::isinf(buf[d])) throw NAError(0, idx + 1, -1, EV_NONFINITE, buf[d]);   // seit 1.6.4
        const double w = (buf[d] > 0.0) ? (rep[a].total[idx] / buf[d]) : 0.0;
        rep[a].share[idx] = w;
        last_weight = w;
      }
      st[a].differ = last_weight;
    }
  }

  // seit 1.7.0: Zins auf das Geld jedes Assets fuer den Kalendertag t (t > 1; vor allen Buchungen des Tages)
  // seit 1.7.0 mit Steuer "person" und cash_rate > 0: positive Zinsen auf Guthaben je Asset fuer den Kapitalertrag des
  // Jahres (cash_int; Guthaben unveraendert gerechnet)
  void accrue(int64_t t) {
    if (!cash_on || t < 2) return;
    for (int a = 0; a < na; a++) {
      const double m = st[a].money, m2 = m * cash_g;
      if (int_on && m > 0 && m2 > m) cash_int[a] += m2 - m;
      st[a].money = m2;
    }
  }
  // seit 1.7.0: handelt Asset a am Tag t (ohne Handelstage je Asset: an jedem Tag, den die Engine ausfuehrt)
  bool trades(int a, int64_t t) const { return nh.empty() || nh[(std::size_t) a][t - 1] == 0; }
  // Tag mit einem Termin oder Signal eines Assets, das an diesem Tag nicht handelt (Hinweis EV_KAL_WAIT)
  void kal_wait(int64_t t) {
    if (kw_last == t) return;
    if (kw_n == 0) kw_first = t;
    kw_n++;
    kw_last = t;
  }

  void dca_flows(int a, double flows, int64_t t) {
    const int64_t i0 = t - 1;
    Status& s = st[a];
    rep[a].flows[i0] = flows;
    const double money = s.money + flows;
    s.money = money;
    rep[a].money[i0] = money;
    const double total = money + s.worth;
    s.total = total;
    rep[a].total[i0] = total;
  }

  void buy_report(int a, int64_t t, double tc, double tp, double mp) {
    const int64_t i0 = t - 1;
    Status& s = st[a];
    const double count = s.count + tc;
    s.count = count;
    s.price = mp;
    const double worth = count * mp;
    s.worth = worth;
    const double money = s.money - (tc * tp);
    s.money = money;
    const double total = worth + money;
    s.total = total;
    rep[a].worth[i0] = worth;
    rep[a].money[i0] = money;
    rep[a].total[i0] = total;
  }

  void sell_report(int a, int64_t t, double tc, double tp, double mp, double tax) {
    const int64_t i0 = t - 1;
    Status& s = st[a];
    const double count = s.count - tc;
    s.count = count;
    s.price = mp;
    const double worth = count * mp;
    s.worth = worth;
    const double money = s.money + ((tc * tp) - tax);
    s.money = money;
    const double total = worth + money;
    s.total = total;
    rep[a].worth[i0] = worth;
    rep[a].money[i0] = money;
    rep[a].total[i0] = total;
  }

  // ── FIFO (core/fifo_core_impl.h auf den Lots ab fifo_front) ──
  double fifo_price(int a, double units) const {
    double ut = units;
    slc_sum tp = 0.0;
    const std::vector<Lot>& L = buys[a];
    for (int64_t i = front[a]; ut > 0 && i <= (int64_t) L.size(); ++i) {
      const Lot& b = L[i - 1];
      const double rem = b.remaining;
      if (rem > 0) {
        const double s = std::min(rem, ut);
        tp += s * b.price;
        ut = ut - s;
      }
    }
    return (units > 0) ? ((double) tp / units) : 0.0;
  }
  double fifo_vp(int a, double units) const {
    double ut = units;
    slc_sum tv = 0.0;
    const std::vector<Lot>& L = buys[a];
    for (int64_t i = front[a]; ut > 0 && i <= (int64_t) L.size(); ++i) {
      const Lot& b = L[i - 1];
      const double rem = b.remaining;
      if (rem > 0) {
        const double s = std::min(rem, ut);
        const double lot_vp = b.has_vp ? b.vp : 0.0;
        if (lot_vp > 0) tv += s * (lot_vp / rem);   // Basis = remaining
        ut = ut - s;
      }
    }
    return tv;
  }
  // fifo_price und fifo_vp in einem Durchlauf (seit 1.6.4): gleiche Schleifensteuerung (rem, s, ut), jede
  // Summe in ihrer eigenen Additionsfolge wie in den beiden Einzelfunktionen; gleiche Werte
  void fifo_price_vp(int a, double units, double& price_out, double& vp_out) const {
    double ut = units;
    slc_sum tp = 0.0, tv = 0.0;
    const std::vector<Lot>& L = buys[a];
    for (int64_t i = front[a]; ut > 0 && i <= (int64_t) L.size(); ++i) {
      const Lot& b = L[i - 1];
      const double rem = b.remaining;
      if (rem > 0) {
        const double s = std::min(rem, ut);
        tp += s * b.price;
        const double lot_vp = b.has_vp ? b.vp : 0.0;
        if (lot_vp > 0) tv += s * (lot_vp / rem);   // Basis = remaining
        ut = ut - s;
      }
    }
    price_out = (units > 0) ? ((double) tp / units) : 0.0;
    vp_out = tv;
  }
  struct PSTax { double exempt_gain, exempt_loss, taxable_gain, taxable_loss; };
  // private_sale_tax(a, trade_count, sell_price, current_date); seit 1.6.4 mit fp != nullptr zugleich
  // fifo_price(a, trade_count) in *fp (gleiche Schleifensteuerung, eigene Summe; gleiche Werte)
  PSTax private_sale_tax(int a, double trade_count, double sell_price, int current_date, double* fp = nullptr) const {
    slc_sum tp = 0.0;
    double ur = trade_count;
    PSTax r{0, 0, 0, 0};
    const std::vector<Lot>& L = buys[a];
    for (int64_t i = front[a]; ur > 0 && i <= (int64_t) L.size(); ++i) {
      const Lot& b = L[i - 1];
      const double avail = b.remaining;
      if (avail > 0) {
        const double s = std::min(avail, ur);
        if (fp) tp += s * b.price;
        const int buy_days = static_cast<int>(b.date);
        int y, m, d;
        eng_civil(buy_days, y, m, d);
        const bool leap = ((y + 1) % 4 == 0 && (y + 1) % 100 != 0) || ((y + 1) % 400 == 0);
        const long one_year_later = (m == 2 && d == 29 && !leap) ? eng_days(y + 1, 2, 28) : eng_days(y + 1, m, d);
        const bool is_exempt = current_date > one_year_later;
        const double lot_gain = s * (sell_price - b.price);
        if (is_exempt) {
          if (lot_gain >= 0) r.exempt_gain = r.exempt_gain + lot_gain;
          else r.exempt_loss = r.exempt_loss + (-lot_gain);
        } else {
          if (lot_gain >= 0) r.taxable_gain = r.taxable_gain + lot_gain;
          else r.taxable_loss = r.taxable_loss + (-lot_gain);
        }
        ur = ur - s;
      }
    }
    if (fp) *fp = (trade_count > 0) ? ((double) tp / trade_count) : 0.0;
    return r;
  }
  void fifo_consume(int a, double trade_count) {
    std::vector<Lot>& L = buys[a];
    const int64_t bc = (int64_t) L.size();
    double ur = trade_count;
    for (int64_t i = front[a]; ur > 0 && i <= bc; ++i) {
      Lot& b = L[i - 1];
      const double rem = b.remaining;
      if (rem > 0) {
        const double red = std::min(rem, ur);
        if (b.has_vp && b.vp > 0) b.vp = b.vp * (1.0 - (red / rem));
        b.remaining = rem - red;
        ur = ur - red;
      }
    }
    int64_t f = front[a];
    while (f <= bc && !(L[f - 1].remaining > 0)) ++f;
    front[a] = f;
  }
  static int64_t update_front(const std::vector<Lot>& L) {   // .update_fifo_front ab 1
    int64_t f = 1;
    while (f <= (int64_t) L.size()) {
      if (L[f - 1].remaining > 0) return f;
      ++f;
    }
    return f;
  }

  // ── Steuerkerne (core/tax_core_impl.h auf Totals) ──
  struct TaxRes { double tax, spb_used; };
  TaxRes vp_tax(Totals& X, double flat_rate, double bonus) const {
    const double taxable = flat_rate * (1.0 - bonus);
    double* v = X.v;
    const double pool = v[TT_LOSS_CG];
    const double loss_offset = std::min(taxable, pool);
    v[TT_LOSS_CG] = pool - loss_offset;
    v[TT_CGT_USED] = v[TT_CGT_USED] + loss_offset;
    const double after = taxable - loss_offset;
    double spb_offset = 0.0;
    const double spb_rem = v[TT_SPB_REM];
    if (use_spb && spb_rem > 0) {
      spb_offset = std::min(after, spb_rem);
      v[TT_SPB_REM] = spb_rem - spb_offset;
      v[TT_SPB_USED] = v[TT_SPB_USED] + spb_offset;
    }
    const double taxable_gain = after - spb_offset;
    v[TT_CGT_BASE] = v[TT_CGT_BASE] + (std::max(0.0, taxable_gain));
    const double tax = std::max(0.0, taxable_gain * eff_rate);
    return TaxRes{tax, spb_offset};
  }

  // ── Tages-Batch der Verkaeufe (seit 1.7.0) ──
  // Verkaeufe im Fonds- und Kapitalertrags-Regime (Paragraph 20 EStG) am selben Tag werden zusammen besteuert: zuerst
  // je Verkauf der steuerliche Gewinn oder Verlust adj (nach Teilfreistellung, ohne angerechnete Vorabpauschale), dann
  // fuer die Summe N des Tages wie bis 1.6.6 ein einzelner Verkauf: N < 0 in den Verlusttopf, sonst Verrechnung mit dem
  // Verlusttopf, dann Sparer-Pauschbetrag, Steuer X einmal fuer den Tag. X verteilt sich auf die Verkaeufe mit Gewinn
  // nach ihrem Anteil an der Summe der Gewinne (wie vp_taxes); jedes Asset traegt die Steuer seiner Verkaeufe aus
  // seinem Geldbestand. Kommt am selben Tag ein Verkauf hinzu, rechnet der Batch von den Toepfen zu Beginn des Tages
  // neu und bucht die Aenderung der Steuer je Asset. Steuer und Endwert haengen so nicht von der Reihenfolge der
  // Assets ab (bis 1.6.6 je Verkauf nacheinander: Pauschbetrag und Verlusttopf gingen an das zuerst verkaufte Asset).
  // Mit einem Verkauf am Tag dieselbe Rechnung wie bis 1.6.6. Der Batch endet mit dem Tag und vor jedem Jahreswechsel.
  struct BtSale { int a; int64_t idx; double adj; };   // idx: Eintrag in sells[a] (-1: geplant)
  struct BtEval { double X, spb_used, G; };
  bool bt_open = false;
  double bt_v0[TT_N] = {0};                    // Toepfe zu Beginn des Batches
  double bt_X = 0.0;                           // gebuchte Steuer des Tages
  std::vector<BtSale> bt_sales, bt_extra;
  std::vector<double> bt_x, bt_xa;             // gebuchte bzw. neue Steuer je Asset
  double bt_held(int a) const { return bt_open ? bt_x[a] : 0.0; }
  double bt_X_held() const { return bt_open ? bt_X : 0.0; }
  // Steuer des Batches mit den zusaetzlich geplanten Verkaeufen extra (ohne Wirkung, ausser write: Toepfe nach T);
  // xa: Steuer je Asset
  BtEval bt_eval(const std::vector<BtSale>* extra, std::vector<double>* xa, bool write) {
    slc_sum Ns = 0.0, Gs = 0.0;
    const std::size_t nb = bt_open ? bt_sales.size() : 0;   // ohne offenen Batch zaehlen nur die geplanten
    for (std::size_t i = 0; i < nb; i++) {
      Ns += bt_sales[i].adj;
      if (bt_sales[i].adj > 0) Gs += bt_sales[i].adj;
    }
    if (extra)
      for (const BtSale& q : *extra) {
        Ns += q.adj;
        if (q.adj > 0) Gs += q.adj;
      }
    const double N = Ns, G = Gs;
    const double* v0 = bt_open ? bt_v0 : T.v;
    double lc = v0[TT_LOSS_CG], sr = v0[TT_SPB_REM], su = v0[TT_SPB_USED], cb = v0[TT_CGT_BASE];
    double ca = v0[TT_CGT_ADDED], cu = v0[TT_CGT_USED];
    double X = 0.0, spb_off = 0.0;
    if (N < 0) {
      lc = lc - N;
      ca = ca - N;
    } else {
      const double pool = lc;
      const double loss_offset = std::min(N, pool);
      lc = pool - loss_offset;
      cu = cu + loss_offset;
      const double after = N - loss_offset;
      if (use_spb && sr > 0) {
        spb_off = std::min(after, sr);
        sr = sr - spb_off;
        su = su + spb_off;
      }
      const double taxable = after - spb_off;
      cb = cb + taxable;
      X = taxable * eff_rate;
    }
    if (write) {
      T.v[TT_LOSS_CG] = lc; T.v[TT_SPB_REM] = sr; T.v[TT_SPB_USED] = su; T.v[TT_CGT_BASE] = cb;
      T.v[TT_CGT_ADDED] = ca; T.v[TT_CGT_USED] = cu;
    }
    if (xa) {
      xa->assign((std::size_t) na, 0.0);
      if (X > 0 && G > 0) {
        for (std::size_t i = 0; i < nb; i++)
          if (bt_sales[i].adj > 0) (*xa)[bt_sales[i].a] += X * (bt_sales[i].adj / G);
        if (extra)
          for (const BtSale& q : *extra)
            if (q.adj > 0) (*xa)[q.a] += X * (q.adj / G);
      }
    }
    return BtEval{X, spb_off, G};
  }
  // Verkauf in den Batch: bucht Toepfe, Gesamtsteuer und die Aenderung der Steuer der uebrigen Assets; own: Aenderung
  // der Steuer von Asset a (zieht sell_report vom Erloes ab), sale_tax: Steuer dieses Verkaufs; Rueckgabe Steuer und
  // genutzter Pauschbetrag dieses Verkaufs
  TaxRes bt_add(int a, double adj, double& own, double& sale_tax, bool income = false) {
    if (!bt_open) {
      bt_open = true;
      for (int k = 0; k < TT_N; k++) bt_v0[k] = T.v[k];
      bt_X = 0.0;
      bt_sales.clear();
      bt_x.assign((std::size_t) na, 0.0);
    }
    bt_sales.push_back(BtSale{a, income ? -2 : (int64_t) sells[a].size(), adj});   // -2: Zinsen (kein Verkauf)
    const BtEval e = bt_eval(nullptr, &bt_xa, true);
    T.v[TT_TOTAL_TAXES] = T.v[TT_TOTAL_TAXES] + (e.X - bt_X);
    bt_X = e.X;
    for (int b = 0; b < na; b++) {
      if (b == a) continue;
      const double d = bt_xa[b] - bt_x[b];
      if (d != 0) st[b].money = st[b].money - d;
      bt_x[b] = bt_xa[b];
    }
    own = bt_xa[a] - bt_x[a];
    bt_x[a] = bt_xa[a];
    auto share = [&](double v) { return (e.X > 0 && e.G > 0 && v > 0) ? e.X * (v / e.G) : 0.0; };
    for (std::size_t i = 0; i + 1 < bt_sales.size(); i++) {
      const BtSale& q = bt_sales[i];
      if (q.idx >= 0) sells[q.a][(std::size_t) q.idx].taxes = share(q.adj);
    }
    sale_tax = share(adj);
    const double spb_s = (e.G > 0 && adj > 0) ? e.spb_used * (adj / e.G) : 0.0;
    return TaxRes{sale_tax, spb_s};
  }
  // steuerlicher Gewinn adj eines Verkaufs von count Stueck (wie perform_sell, ohne Wirkung; Gebuehr fee_cur)
  double sale_adj(int a, int64_t t, double count, bool has_price, double price) const {
    const AssetIn& A = in[a];
    const int regime = person ? A.regime : RG_NONE;
    if (regime != RG_FUND && regime != RG_CG) return 0.0;
    double tp = spread_sell(pxp[a][t - 1], A.spread);
    const double tc = simlev_min2(count, st[a].count);
    if (!(tc > 0)) return 0.0;
    if (fee_cur != nullptr) {
      const double fp = fee_amount(*fee_cur, tc * tp);
      if (!(tc * tp - fp > 0)) return 0.0;
      tp = tp - fp / tc;
    }
    double fifo_p = has_price ? price : 0.0, vp_paid = 0.0;
    if (regime == RG_FUND) {
      if (!has_price) fifo_price_vp(a, tc, fifo_p, vp_paid);
      else vp_paid = fifo_vp(a, tc);
      return (((tp - fifo_p) * tc) - vp_paid) * (1.0 - A.bonus);
    }
    if (!has_price) fifo_p = fifo_price(a, tc);
    return ((tp - fifo_p) * tc) * (1.0 - 0.0);
  }

  // ── Signale (.calculate_buy_signal, .calculate_sell_signal) ──
  // isTRUE(signal[t]); seit 1.6.4 auch fuer geprueft numerische 0/1-Spalten
  // (1 wirkt wie TRUE, wie an den uebrigen Stellen ueber r_lgl); bis dahin nur fuer logische Spalten
  lgl sig_true(const double* v, int64_t t) const {
    return r_bool(v[t - 1] == ENG_SIGNAL_WAHR);
  }
  // seit 1.7.0: sind Kauf- und Verkaufssignal eines Signal-Assets am Tag t beide wahr, gilt wie in signal_state()
  // keines (der Zustand bleibt; bis 1.6.6 Kauf ohne Bestand und Verkauf mit Bestand, taegliches Hin und Her). Der
  // Tag zaehlt fuer den Hinweis EV_SIG_BOTH (einmal je Tag).
  bool sig_both(int a, int64_t t) {
    const AssetIn& A = in[a];
    if (A.style != 1 || sig_true(A.sig_buy, t) != 1 || sig_true(A.sig_sell, t) != 1) return false;
    if (sb_last != t) {
      if (sb_n == 0) sb_first = t;
      sb_n++;
      sb_last = t;
    }
    return true;
  }
  bool buy_signal(int a, int64_t t) {
    const AssetIn& A = in[a];
    const Status& s = st[a];
    bool sig = false;
    const lgl is_sig = r_bool(A.style == 1), is_bnh = r_bool(A.style == 0);
    const lgl both = r_bool(sig_both(a, t));
    const double fl = rest_floor(t);   // seit 1.6.5 statt money > 0
    if (cond(simlev_r_and(simlev_r_and(simlev_r_and(simlev_r_and(is_sig, r_lgl(A.sig_buy[t - 1])), r_not(both)),
                                       r_gt(s.money, fl)), r_eq(s.count, 0)),
             C_BUYSIG_1, t, a))
      sig = true;
    if (cond(simlev_r_and(simlev_r_and(simlev_r_and(is_sig, r_gt(s.count, 0)), r_gt(s.money, fl)),
                          r_or(r_not(sig_true(A.sig_sell, t)), both)),
             C_BUYSIG_2, t, a))
      sig = true;
    if (cond(simlev_r_and(is_bnh, r_gt(s.money, fl)), C_BUYSIG_3, t, a)) sig = true;
    return sig;
  }
  bool sell_signal(int a, int64_t t) {
    const AssetIn& A = in[a];
    bool sig = false;
    const lgl both = r_bool(sig_both(a, t));
    if (cond(simlev_r_and(simlev_r_and(simlev_r_and(r_bool(A.style == 1), r_lgl(A.sig_sell[t - 1])), r_not(both)),
                          r_gt(st[a].count, 0)), C_SELLSIG, t, a))
      sig = true;
    if (A.style == 0) sig = false;
    return sig;
  }

  // ── .perform_trade_buy (count = NULL) ──
  void perform_buy(int a, int64_t t, int site, int reason) {
    const AssetIn& A = in[a];
    const double mp = pxp[a][t - 1];
    if (std::isnan(mp) || mp <= 0) {
      warn(EV_BUY_PRICE, site, t, a, mp);
      return;
    }
    double tp = spread_buy(mp, A.spread);
    // seit 1.6.4: unterlaeuft der Quotient Betrag/Kurs (mit Gebuehren
    // Volumen/Kurs) vor floor zu 0, obwohl Betrag und Kurs positiv sind, Abbruch statt still kein Kauf;
    // fractions = FALSE mit Betrag < Kurs ist rechtmaessig 0 Stueck, subnormale Stueckzahlen rechnen richtig
    const double q0 = st[a].money / tp;
    if (fee_cur == nullptr && q0 == 0 && st[a].money > 0 && tp > 0 && std::isfinite(tp))
      throw NAError(site, t, a, EV_UNDERFLOW, st[a].money);
    double tc = fractions ? q0 : std::floor(q0);
    if (fee_cur != nullptr) {
      const Fee& f = *fee_cur;
      const double money = st[a].money;
      const double vol = fee_volume(f, money, t, a);
      const double q1 = vol / tp;
      if (q1 == 0 && vol > 0 && tp > 0 && std::isfinite(tp)) throw NAError(site, t, a, EV_UNDERFLOW, vol);
      tc = fractions ? q1 : std::floor(q1);
      if (cond(r_le(tc, 0), C_BUY_TC_FEE, t, a)) return;
      const double fp = fee_amount(f, tc * tp);
      tp = tp + fp / tc;
      fee_paid = fee_paid + fp;
    }
    if (cond(r_le(tc, 0), C_BUY_TC, t, a)) return;
    if (std::isinf(tc)) throw NAError(site, t, a, EV_NONFINITE, tc);   // seit 1.6.4: Stueckzahl ueberlaeuft
    buy_report(a, t, tc, tp, mp);
    buys[a].push_back(Lot{day[t - 1], tc, tp, tc, tc, 0.0, 0});
    detail(DT_BUY, t, a, {tc, tp}, reason);
  }

  // ── .perform_trade_sell; ohne Menge (has_count) der ganze Bestand, ohne Preis (has_price) FIFO ──
  void perform_sell(int a, int64_t t, int site, double spread, bool has_count = false, double count = 0.0,
                    bool has_price = false, double price = 0.0) {
    const AssetIn& A = in[a];
    const double mp = pxp[a][t - 1];
    double tp = spread_sell(mp, spread);
    const double available = st[a].count;
    double tc;
    if (!has_count) {
      tc = available;
    } else {
      if (cond(r_gt(count, available), C_SELL_EXCESS, t, a)) warn(EV_SELL_EXCESS, site, t, a, count, available);
      tc = simlev_min2(count, available);
    }
    if (cond(r_le(tc, 0), C_SELL_TC, t, a)) return;
    if (fee_cur != nullptr) {
      const double fp = fee_amount(*fee_cur, tc * tp);
      if (cond(r_le(tc * tp - fp, 0), C_SELL_FEE, t, a)) return;
      tp = tp - fp / tc;
      fee_paid = fee_paid + fp;
    }
    const int regime = person ? A.regime : RG_NONE;
    // FIFO-Preis, VP- und §-23-Teilsummen: seit 1.6.4 je Verkauf in einem Durchlauf ueber die Lots (bis 1.6.3
    // fifo_price, dann fifo_vp bzw. private_sale_tax nacheinander); gleiche Werte
    double fifo_p = has_price ? price : 0.0, vp_paid = 0.0;
    PSTax lr{0, 0, 0, 0};
    const bool want_fp = !has_price && person;
    if (regime == RG_FUND) {
      if (want_fp) fifo_price_vp(a, tc, fifo_p, vp_paid);
      else vp_paid = fifo_vp(a, tc);
    } else if (regime == RG_PS) {
      lr = private_sale_tax(a, tc, tp, (int) day[t - 1], want_fp ? &fifo_p : nullptr);
    } else if (want_fp) {
      fifo_p = fifo_price(a, tc);
    }
    const double gain = (tp - fifo_p) * tc;
    double tax = 0.0, sale_tax = 0.0;   // tax: Aenderung der Steuer dieses Assets im Tages-Batch (seit 1.7.0)
    double exempt = 0.0;
    int has_exempt = 0;
    if (regime == RG_FUND) {
      const TaxRes r = bt_add(a, (gain - vp_paid) * (1.0 - A.bonus), tax, sale_tax);
      if (det()) {
        if (cond(r_gt(vp_paid, 0), C_D_VP, t, a)) detail(DT_SELL_VP, t, a, {vp_paid});
        if (cond(r_gt(r.spb_used, 0), C_D_SPB, t, a)) detail(DT_SELL_SPB, t, a, {r.spb_used, T.v[TT_SPB_REM]});
      }
    } else if (regime == RG_CG) {
      bt_add(a, gain * (1.0 - 0.0), tax, sale_tax);
    } else if (regime == RG_PS) {
      if (det()) {
        if (cond(r_gt(lr.exempt_gain, 0), C_D_EXG, t, a)) detail(DT_SELL_EXG, t, a, {lr.exempt_gain});
        if (cond(r_gt(lr.exempt_loss, 0), C_D_EXL, t, a)) detail(DT_SELL_EXL, t, a, {lr.exempt_loss});
      }
      const double net_by = lr.taxable_gain - lr.taxable_loss;
      if (cond(r_ne(net_by, 0), C_PS_NET, t, a)) {
        bool found = false;
        for (auto& p : T.ps_net_by)
          if (p.first == a) {
            p.second = p.second + net_by;
            found = true;
          }
        if (!found) T.ps_net_by.emplace_back(a, 0.0 + net_by);
      }
      if (cond(r_gt(lr.taxable_gain, 0), C_PS_GAIN, t, a)) {
        T.v[TT_PS_GAINS] = T.v[TT_PS_GAINS] + lr.taxable_gain;
        detail(DT_SELL_TXG, t, a, {lr.taxable_gain, T.v[TT_PS_GAINS]});
      }
      if (cond(r_gt(lr.taxable_loss, 0), C_PS_LOSS, t, a)) {
        T.v[TT_PS_LOSSES] = T.v[TT_PS_LOSSES] + lr.taxable_loss;
        detail(DT_SELL_TXL, t, a, {lr.taxable_loss, T.v[TT_PS_LOSSES]});
      }
      exempt = lr.exempt_gain;
      has_exempt = 1;
    }
    sell_report(a, t, tc, tp, mp, tax);
    if (person) {
      fifo_consume(a, tc);
      // seit 1.6.5: Verkauf des ganzen Bestands schliesst alle Lots (bis 1.6.4 blieb wegen der Rundung zwischen
      // count und der Summe der Lot-Reste ein Lot von 1e-15 bis 1e-14 Stueck offen)
      if (tc == available) {
        for (Lot& b : buys[a]) {
          if (b.remaining > 0 && b.has_vp) b.vp = 0.0;
          b.remaining = 0.0;
        }
        front[a] = (int64_t) buys[a].size() + 1;
      }
    }
    detail(DT_SELL, t, a, {tc, tp}, sell_reason(site));
    if (regime == RG_FUND || regime == RG_CG) detail(DT_SELL_GAIN, t, a, {gain, sale_tax});
    sells[a].push_back(Sell{day[t - 1], tc, tp, gain, sale_tax, exempt, regime, has_exempt});
  }

  // ── .buy_with_fee (sim_actions.R) ──
  void buy_with_fee(int a, int64_t t, int reason) {
    // seit 1.7.0 auch mit Geld aus einem Sparplantermin, an dem das Asset nicht handelte (dca_wait)
    const bool dca_day = has(t, F_DCA) || (!dca_wait.empty() && dca_wait[a]);
    if (!dca_wait.empty()) dca_wait[a] = 0;
    if (fees_on && dca_day && in[a].style == 0) {
      const double money = st[a].money;
      const double dca_part = simlev_min2(simlev_max2(0.0, rep[a].flows[t - 1]), money);
      // seit 1.6.6 relativ 1e-12 * Depotwert (bis 1.6.5 fest 0,005 EUR)
      if (t == 1 && cond(r_gt(money - dca_part, rest_floor(t)), C_BWF_START, t, a)) {
        fee_cur = fee_ptr(fee_order);
        st[a].money = money - dca_part;
        perform_buy(a, t, S_BUY_FEE_START, reason);
        st[a].money = st[a].money + dca_part;
      }
      fee_cur = fee_ptr(fee_dca);
    }
    perform_buy(a, t, S_BUY_FEE, reason);
    if (fees_on) fee_cur = fee_ptr(fee_order);
  }

  // ── sell_count (core/tax_core_impl.h): Menge und FIFO-Preis fuer einen Ziel-Nettoerloes ──
  // Lot-Suche linear wie bisher (eine Binaersuche war im Messfall langsamer: die gesuchten
  // Lots liegen meist vorn; callgrind der Tagesengine gegenueber linear +5 % mit Steuer, +17 % mit Gebuehr)
  // nl: gelesene Lots; alle: alle offenen Lots gelesen (sonst liegt die letzte Vorsumme ueber units)
  static double fifo_fast(double units, int64_t nl, bool alle, const std::vector<double>& cu,
                          const std::vector<double>& cc, const std::vector<double>& prices) {
    if (units <= 0) return 0.0;
    if (alle && units >= cu[nl - 1]) return cc[nl - 1] / cu[nl - 1];
    int64_t lot = 0;
    while (lot < nl && cu[lot] < units) ++lot;
    const int64_t lot_idx = std::min(lot + 1, nl);
    if (lot_idx == 1) return prices[0];
    const double prev_cost = cc[lot_idx - 2];
    const double prev_units = cu[lot_idx - 2];
    const double rem = units - prev_units;
    return (prev_cost + (rem * prices[lot_idx - 1])) / units;
  }
  struct Neumaier {   // Summenregel des Kerns (slc_acc)
    slc_acc a{0.0, 0.0};
    void add(double v) { slc_acc_add(&a, v); }
    double value() const { return slc_acc_val(&a); }
  };
  // seit 1.6.6 (Weg A): Stueckzahl geschlossen je Abschnitt statt Bisektion. Der Nettoerloes
  //   net(n) = n p - Gebuehr(n p) - Steuer(n),  Steuer = tax_rate * max(0, (1 - bonus) (n p - Gebuehr - K(n) - VP(n)) - L)
  // (wie perform_sell: Gebuehr mindert den Gewinn; K, VP die FIFO-Kosten und -Vorabpauschale der n ersten Stuecke,
  // L = loss_pool) ist stueckweise linear und steigt streng; Knicke an den Lot-Grenzen, an den Grenzen der Mindest- und
  // Hoechstgebuehr und dort, wo der Gewinn L erreicht. Gesucht ist der Abschnitt, an dessen Ende net >= target, darin
  // die Loesung des linearen Zweigs ohne bzw. mit Steuer. Bis 1.6.5 Bisektion mit Abbruch bei 1e-6 Stueck bzw. 1e-6 EUR
  // oder nach 30 Runden (Rest bis 5e-7 Stueck mal Kurs), mindestens 1e-6 Stueck, die Gebuehr nur ueber sell_count_net
  // (drei Naeherungen) und ohne ihre Wirkung auf die Steuer. fee: Ordergebuehr des Verkaufs (nullptr: keine).
  void sell_count(int a, double target, double trade_price, double total_shares, bool fr, int regime,
                  double bonus, double loss_pool, double tax_rate, const Fee* fee, double& out_count, double& out_fp) {
    out_count = 0.0;
    out_fp = 0.0;
    std::vector<double>& prices = buf3;
    std::vector<double>& vpu = buf5;
    std::vector<double>& cu = sc_cu;
    std::vector<double>& cc = sc_cc;
    std::vector<double>& cv = sc_cv;
    // Lot-Tabelle (offene Lots ab front) nur so weit gelesen, wie der Verkauf reicht: lz_extend haengt das naechste
    // offene Lot an (Neumaier-Vorsummen der Stuecke, Kosten und, im Fonds-Regime, VP in derselben Folge ab front wie beim
    // Lesen aller Lots, also dieselben Werte); lz_need(u) liest, bis die letzte Vorsumme ueber u (1 + 1e-9) liegt oder
    // alle Lots gelesen sind. Gleich dem Lesen aller Lots: die Suche nach dem ersten Lot mit Vorsumme >= u findet dasselbe
    // Lot; der Zweig "u >= letzte Vorsumme" (fifo_fast, fvp) braucht, dass spaetere Vorsummen nicht unter u fallen. Bei
    // positiven Summanden weicht der Neumaier-Wert s + c hoechstens um etwa 3 eps (1 + n eps) relativ von der exakten
    // Summe ab (eps = 2^-53), eine spaetere Vorsumme liegt also hoechstens etwa 6 eps (6,7e-16) relativ unter einer
    // frueheren; der Abstand 1e-9 liegt weit darueber (Pruefung tests/wahrheit, SIM-VERKAUF-2). Puffer wachsen nur.
    const std::vector<Lot>& LB = buys[a];
    const bool fund = regime == RG_FUND;
    const int64_t lb_n = (int64_t) LB.size();
    int64_t lz_i = front[a];
    int64_t nl = 0;
    bool lz_done = false;
    Neumaier su, sc, sv;
    {
      const std::size_t cap = (std::size_t) std::max<int64_t>(lb_n - front[a] + 1, 0);
      if (prices.size() < cap) {
        const std::size_t c2 = std::max(cap, 2 * prices.size());
        prices.resize(c2);
      }
      if (cu.size() < cap) cu.resize(prices.size());
      if (cc.size() < cap) cc.resize(prices.size());
      if (fund && vpu.size() < cap) vpu.resize(prices.size());
      if (fund && cv.size() < cap) cv.resize(prices.size());
    }
    auto lz_skip = [&]() {
      while (lz_i <= lb_n && !(LB[lz_i - 1].remaining > 0)) ++lz_i;
      if (lz_i > lb_n) lz_done = true;
    };
    auto lz_extend = [&]() {
      const Lot& l = LB[lz_i - 1];
      const double rem = l.remaining;
      prices[nl] = l.price;
      su.add(rem);
      cu[nl] = su.value();
      sc.add(rem * l.price);
      cc[nl] = sc.value();
      if (fund) {
        const double lot_vp = l.has_vp ? l.vp : 0.0;
        const double v = lot_vp > 0 ? (lot_vp / rem) : 0.0;
        vpu[nl] = v;
        sv.add(rem * v);
        cv[nl] = sv.value();
      }
      ++nl;
      ++lz_i;
      lz_skip();
    };
    // bis die Vorsumme sicher ueber u liegt (Abstand 1e-9 relativ, weit ueber dem Fehler der Summe) oder alle Lots gelesen;
    // u = NaN oder Inf liest alle Lots
    auto lz_need = [&](double u) {
      while (!lz_done && !(nl > 0 && cu[nl - 1] > u + ENG_LOT_VORLAUF_REL * std::fabs(u))) lz_extend();
    };
    lz_skip();
    if (lz_done) return;
    lz_extend();
    auto ff = [&](double units_) -> double {
      if (units_ <= 0) return 0.0;
      lz_need(units_);
      return fifo_fast(units_, nl, lz_done, cu, cc, prices);
    };
    auto fvp = [&](double sell) -> double {
      if (!fund || sell <= 0) return 0.0;
      lz_need(sell);
      if (lz_done && sell >= cu[nl - 1]) return cv[nl - 1];
      int64_t lot = 0;
      while (lot < nl && cu[lot] < sell) ++lot;
      if (lot >= nl) lot = nl - 1;
      const double prev_u = lot > 0 ? cu[lot - 1] : 0.0, prev_v = lot > 0 ? cv[lot - 1] : 0.0;
      return prev_v + ((sell - prev_u) * vpu[lot]);
    };
    // Steuer auf den Gewinn nur in RG_FUND und RG_CG (RG_NONE, RG_PS: Erloes haengt nicht von den Lots ab)
    const bool taxed = regime == RG_FUND || regime == RG_CG;
    // Zielfunktion wie perform_sell (Gebuehr senkt den Preis je Stueck und damit den Gewinn); nur fuer die Wahl der
    // ganzen Stueckzahl (fr = false)
    auto objective = [&](double sell) -> double {
      if (sell <= 0) return -target;
      if (sell > total_shares) sell = total_shares;
      double p = trade_price;
      if (fee != nullptr) p = p - fee_amount(*fee, sell * trade_price) / sell;
      double tax = 0.0;
      if (taxed) {
        const double fp = ff(sell);
        const double gain = (p - fp) * sell;
        if (regime == RG_FUND) {
          const double adj = (gain - fvp(sell)) * (1.0 - bonus);
          tax = (std::max(adj - loss_pool, 0.0)) * tax_rate;
        } else {
          tax = (std::max(gain - loss_pool, 0.0)) * tax_rate;
        }
      }
      return ((sell * p) - tax) - target;
    };
    double sell;
    if (!(trade_price > 0)) {
      // Kurs NaN oder <= 0: wie bis 1.6.5 (die Bisektion ergab bei 0 den ganzen Bestand, sonst 0 Stueck); simulation()
      // laesst nur Kurse von 1e-100 bis 1e100 zu, erreichbar nur ueber spread >= 200 %
      sell = trade_price == 0 ? total_shares : 0.0;
    } else {
      // Gebuehrenstuecke als (phi0, phi1): Gebuehr = phi0 + phi1 * Volumen; Knicke im Volumen bei fixed + percent v =
      // min bzw. = max (fee_amount: min2(max2(fixed + percent v, min), max))
      double fk[2];
      int nfk = 0;
      if (fee != nullptr && fee->percent > 0) {
        const double k1 = (fee->min - fee->fixed) / fee->percent / trade_price;
        const double k2 = (fee->max - fee->fixed) / fee->percent / trade_price;
        if (k1 > 0 && std::isfinite(k1)) fk[nfk++] = k1;
        if (k2 > 0 && std::isfinite(k2)) fk[nfk++] = k2;
        if (nfk == 2 && fk[1] < fk[0]) std::swap(fk[0], fk[1]);
      }
      auto fee_piece = [&](double x, double& phi0, double& phi1) {
        phi0 = 0.0;
        phi1 = 0.0;
        if (fee == nullptr) return;
        const double raw = fee->fixed + fee->percent * (x * trade_price);
        const double m1 = raw < fee->min ? fee->min : raw;
        if (fee->max < m1) phi0 = fee->max;
        else if (raw < fee->min) phi0 = fee->min;
        else {
          phi0 = fee->fixed;
          phi1 = fee->percent;
        }
      };
      // ein Abschnitt [x0, x1] mit Lot j (Vorsummen U0, C0, V0, Kaufpreis k, VP je Stueck v) und Gebuehrenstueck phi:
      //   q(n) = n s - phi0 mit s = p (1 - phi1),  g(n) = (1 - bonus) (q(n) - C0 - (n - U0) k - V0 - (n - U0) v) - L,
      //   net(n) = q(n) - tax_rate * max(0, g(n))
      double U0 = 0.0, C0 = 0.0, V0 = 0.0, lk = 0.0, lv = 0.0;
      const double b1 = taxed ? 1.0 - bonus : 0.0;
      auto net_at = [&](double x, double phi0, double phi1) -> double {
        const double vol = x * trade_price;
        const double q = vol - (phi0 + phi1 * vol);
        if (!taxed) return q;
        const double d = x - U0;
        const double g = (b1 * (((q - C0) - (d * (lk + lv))) - V0)) - loss_pool;
        return q - (tax_rate * (std::max(g, 0.0)));
      };
      auto solve = [&](double x0, double x1, double phi0, double phi1) -> double {
        const double sl = trade_price * (1.0 - phi1);
        double n1 = (target + phi0) / sl;   // Zweig ohne Steuer (ohne Gebuehr: target / Kurs)
        if (taxed) {
          const double g1 = (b1 * (((((n1 * sl) - phi0) - C0) - ((n1 - U0) * (lk + lv))) - V0)) - loss_pool;
          if (g1 > 0) {   // Zweig mit Steuer, in Koordinaten ab dem Abschnittsanfang U0
            const double g0 = (b1 * ((((U0 * sl) - phi0) - C0) - V0)) - loss_pool;
            const double beta = b1 * ((sl - lk) - lv);
            const double num = ((target + phi0) + (tax_rate * g0)) - (U0 * sl);
            n1 = U0 + (num / (sl - (tax_rate * beta)));
          }
        }
        return std::min(std::max(n1, x0), x1);
      };
      // Abschnitte: ohne Steuer einer (0 bis Bestand), mit Steuer je offenem Lot (der letzte bis zum Bestand); darin
      // Unterabschnitte an den Gebuehrenknicken
      sell = total_shares;   // reicht der ganze Bestand nicht, wird er ganz verkauft
      bool found = false;
      for (int64_t j = 0; !found; ++j) {
        if (taxed) {
          while (!lz_done && nl < j + 2) lz_extend();
          if (j >= nl) break;
        } else if (j >= 1) break;
        double x0 = 0.0, x1 = total_shares;
        if (taxed) {
          U0 = j > 0 ? cu[j - 1] : 0.0;
          C0 = j > 0 ? cc[j - 1] : 0.0;
          V0 = (fund && j > 0) ? cv[j - 1] : 0.0;
          lk = prices[j];
          lv = fund ? vpu[j] : 0.0;
          x0 = U0;
          x1 = (lz_done && j == nl - 1) ? total_shares : std::min(cu[j], total_shares);
          if (x0 >= total_shares) break;
        }
        double y0 = x0;
        for (int h = 0; h <= nfk && !found; ++h) {
          double y1 = x1;
          if (h < nfk) {
            if (!(fk[h] > y0 && fk[h] < x1)) continue;
            y1 = fk[h];
          }
          double phi0, phi1;
          fee_piece(0.5 * (y0 + y1), phi0, phi1);
          if (net_at(y1, phi0, phi1) >= target) {
            sell = solve(y0, y1, phi0, phi1);
            found = true;
          }
          y0 = y1;
        }
        if (taxed && x1 >= total_shares) break;
      }
      // bliebe nur ein Rest in Rundungsgroesse (hoechstens 1e-12 des Bestands, z. B. Zielgewicht 0: n = Wert / Kurs
      // rundet knapp unter den Bestand), wird der ganze Bestand verkauft (wie die Bisektion bis 1.6.5 in diesem Fall)
      if ((total_shares - sell) <= REST_REL * total_shares) sell = total_shares;
    }
    if (!fr && trade_price > 0) {   // ganze Stuecke: die naehere ganze Zahl (wie bis 1.6.5, jetzt um die genaue Loesung)
      double tl = std::floor(sell), tu = std::ceil(sell);
      if (tl < ENG_STUECK_MIN) tl = ENG_STUECK_MIN;
      if (tu > total_shares) tu = total_shares;
      sell = (std::fabs(objective(tl)) <= std::fabs(objective(tu))) ? tl : tu;
    }
    out_fp = ff(sell);
    out_count = std::max(0.0, std::min(sell, total_shares));
  }
  // .calculate_sell_count (tax_rate = effective_tax_rate wie alle Aufrufer); fee: Ordergebuehr des Verkaufs (seit 1.6.6)
  void calculate_sell_count(int a, double target, int64_t t, bool fr, const Fee* fee, double& cnt, double& fp) {
    const double mp = pxp[a][t - 1];
    const double tp = spread_sell(mp, in[a].spread);
    const double total_shares = st[a].count;
    cnt = 0.0;
    fp = 0.0;
    if (cond(r_le(total_shares, 0), C_SC_SHARES, t, a)) return;
    if (cond(r_le(target, 0), C_SC_TARGET, t, a)) return;
    const int regime = person ? in[a].regime : RG_NONE;
    const double bonus = regime == RG_FUND ? in[a].bonus : 0.0;
    const double loss_pool = T.v[TT_LOSS_CG] + simlev_max2(0.0, T.v[TT_SPB_REM]);
    sell_count(a, target, tp, total_shares, fr, regime, bonus, loss_pool, eff_rate, fee, cnt, fp);
  }

  // ── Zahlungen (sim_actions.R) ──
  // .sell_count_net: has_fp = false, wenn R fifo_price = NULL liefert (Aufrunden fuer eine Zahlung)
  // seit 1.6.6: die Gebuehr rechnet sell_count genau ein (bis 1.6.5 Ziel + Gebuehr in drei Naeherungen,
  // ohne die Minderung der Steuer durch die Gebuehr)
  void sell_count_net(int a, double need, int64_t t, bool round_up, double& cnt, double& fp, bool& has_fp) {
    const bool fr = fractions || round_up;
    calculate_sell_count(a, need, t, fr, fee_cur, cnt, fp);
    has_fp = true;
    if (cond(simlev_r_and(r_bool(round_up && !fractions), r_gt(cnt, 0)), C_SCN_ROUND, t, a)) {
      cnt = simlev_min2(st[a].count, std::ceil(cnt - ENG_STUECK_TOL));
      has_fp = false;
    }
  }

  // .pay_one: Rueckgabe nicht gedeckter Rest; label (LBL_*) und Jahre nur fuer die details-Ausgabe
  double pay_one(int a, double amount, int64_t t, int label, const std::vector<int>* years) {
    const double money = st[a].money;
    if (cond(r_ge(money, amount), C_PO_CASH, t, a)) {
      st[a].money = money - amount;
      detail(DT_PAY_CASH, t, a, {amount}, label, years);
      return 0.0;
    }
    double remaining = amount;
    if (cond(r_gt(money, 0), C_PO_PART, t, a)) {
      remaining = amount - money;
      st[a].money = 0.0;
      if (money >= ZAHL_MIN) detail(DT_PAY_PART, t, a, {money}, label, years);   // seit 1.6.5: kein "0.00 EUR"
    }
    const double c0 = st[a].money;
    auto raised = [&]() { return st[a].money - c0; };
    for (int k = 1; k <= ENG_ZAHLUNG_RUNDEN_MAX; k++) {
      const double shrt = remaining - raised();
      const lgl l1 = r_le(shrt, ZAHL_MIN);
      if (cond(l1 == 1 ? 1 : r_or(l1, r_le(st[a].count, 0)), C_PO_LOOP, t, a)) break;
      double n_sell, fp;
      bool has_fp;
      sell_count_net(a, shrt, t, true, n_sell, fp, has_fp);
      if (cond(k > 1 ? 1 : r_not(r_gt(n_sell, 0)), C_PO_MIN, t, a)) {
        const double c = st[a].count;
        n_sell = simlev_max2(n_sell, fractions ? simlev_min2(c, ENG_BRUCH_MIN) : simlev_min2(ENG_STUECK_MIN_GANZ, c));
      }
      const double before = raised();
      // seit 1.6.5: Verkauf fuer die Depotgebuehr mit eigenem Anlass "Depotgebuehr:" statt "Steuerereignis:"
      perform_sell(a, t, label == LBL_CUSTODY ? S_SELL_CUSTODY : S_SELL_TAX, in[a].spread, true, n_sell, has_fp, fp);
      if (cond(r_le(raised(), before), C_PO_RAISED, t, a)) break;
    }
    const double shrt = remaining - raised();
    double unpaid = 0.0;
    if (cond(r_le(shrt, ZAHL_MIN), C_PO_SHORT, t, a)) {
      st[a].money = st[a].money - remaining;
    } else {
      st[a].money = c0;
      unpaid = shrt;
    }
    if (det() && cond(r_gt(remaining - unpaid, 0), C_D_PAID, t, a))
      detail(DT_PAY_SOLD, t, a, {(remaining - unpaid)}, label, years);
    return unpaid;
  }

  // Reihenfolge der uebrigen Assets fuer Zahlungen: absteigend nach Wert (Bestand zum Kurs plus Geld > 0), NA zuletzt
  // (order(-val) wie R); others: Assets ausser skip (-1: alle)
  void pay_order(int skip, int64_t t, std::vector<int>& others, std::vector<double>& val) const {
    others.clear();
    val.clear();
    for (int b = 0; b < na; b++) {
      if (b == skip) continue;
      others.push_back(b);
      val.push_back((st[b].count * pxp[b][t - 1]) + simlev_max2(0.0, st[b].money));
    }
  }
  static std::vector<int> pay_rank(const std::vector<double>& val) {
    std::vector<int> ord(val.size());
    for (std::size_t i = 0; i < ord.size(); i++) ord[i] = (int) i;
    std::stable_sort(ord.begin(), ord.end(), [&](int i, int j) {   // order(-val): absteigend, NA zuletzt
      const double x = -val[i], y = -val[j];
      if (std::isnan(x)) return false;
      if (std::isnan(y)) return true;
      return x < y;
    });
    return ord;
  }
  // seit 1.6.5: reicht das Geld des Assets nicht, zahlen zuerst die freien Geldbestaende
  // der uebrigen Assets (Reihenfolge wie pay_order), erst danach wird verkauft; Rueckgabe: noch offener Betrag
  double pay_cash_others(int a, double amount, int64_t t, int label, const std::vector<int>* years) {
    std::vector<int> others;
    std::vector<double> val;
    pay_order(a, t, others, val);
    double rest = amount;
    for (int i : pay_rank(val)) {
      if (!(rest > 0)) break;
      const int b = others[i];
      const double m = st[b].money;
      if (!(m > 0)) continue;
      const double u = simlev_min2(m, rest);
      st[b].money = m - u;
      rest = rest - u;
      if (u >= ZAHL_MIN) detail(DT_PAY_OTHER, t, b, {u, (double) a}, label, years);
    }
    return rest;
  }

  // .pay_tax: label (LBL_*) und Jahre der Veranlagung nur fuer die Warnung
  // seit 1.7.0 in Schritten (pay_tax_cash, pay_one, pay_tax_tail), damit pay_group mehrere Zahlungen gemeinsam planen
  // kann; pay_tax rechnet wie bisher
  double pay_tax_cash(int a, double amount, int64_t t, int label, const std::vector<int>* years) {
    double amt = amount;
    // seit 1.6.5 (M2): fehlt dem Asset Geld, zuerst eigenes und dann freies Guthaben der uebrigen Assets (ohne Verkauf)
    if (na > 1 && cond(r_lt(st[a].money, amt), C_PO_CASH, t, a)) {
      const double own = st[a].money;
      double rest = amt;
      if (own > 0) {
        rest = amt - own;
        st[a].money = 0.0;
        if (own >= ZAHL_MIN) detail(DT_PAY_PART, t, a, {own}, label, years);
      }
      rest = pay_cash_others(a, rest, t, label, years);
      amt = rest;
    }
    return amt;
  }
  void pay_tax_tail(int a, double unpaid, double amount, int64_t t, int label, const std::vector<int>* years) {
    if (cond(r_gt(unpaid, ENG_STEUER_REST_TOL), C_PT_UNPAID1, t, a)) {
      std::vector<int> others;
      std::vector<double> val;
      pay_order(a, t, others, val);
      for (int i : pay_rank(val)) {
        if (cond(r_le(unpaid, ENG_STEUER_REST_TOL), C_PT_DONE, t, a)) break;
        if (cond(r_not(r_gt(val[i], 0)), C_PT_VAL, t, a)) continue;
        unpaid = pay_one(others[i], unpaid, t, label, years);
      }
    }
    if (cond(r_gt(unpaid, ENG_STEUER_REST_TOL), C_PT_UNPAID2, t, a)) {
      st[a].money = st[a].money - unpaid;
      tax_unpaid = tax_unpaid + unpaid;
      warn(EV_TAX_UNPAID, 0, t, a, amount, unpaid, label, years);
    }
  }
  void pay_tax(int a, double amount, int64_t t, int label, const std::vector<int>* years = nullptr) {
    const double amt = pay_tax_cash(a, amount, t, label, years);
    const double unpaid = amt > 0 ? pay_one(a, amt, t, label, years) : 0.0;
    pay_tax_tail(a, unpaid, amount, t, label, years);
  }

  // ── seit 1.7.0: Zahlungen mehrerer Assets am selben Tag (Vorabpauschale, Paragraph 23, Vorauszahlung) ──
  // Muessten mindestens zwei Assets eigene Anteile verkaufen, haengt die Steuer jedes Zwangsverkaufs ueber den
  // Tages-Batch von den uebrigen ab. Dann zahlen zuerst alle aus Geldbestaenden (eigenes, dann freies Geld der
  // uebrigen wie pay_tax), danach werden die Zwangsverkaeufe gemeinsam geplant (Stueckzahl je Asset so, dass der Erloes
  // nach Gebuehr und nach seinem Anteil an der Steuer des Tages den Rest deckt; Iteration bis zum Fixpunkt) und
  // ausgefuehrt; ein ungedeckter Rest geht wie in pay_tax an die uebrigen Assets. Sonst je Zahlung pay_tax.
  struct PayReq { int a; double amount; int label; const std::vector<int>* years; };
  std::vector<double> zp_m, zp_val, zp_n, zp_fp, zp_x, zp_c0, zp_rest, zp_unpaid;
  std::vector<char> zp_hfp, zp_on;
  // Probe ohne Wirkung: Rest je Zahlung nach den Geldbestaenden (wie pay_tax_cash in dieser Reihenfolge); true, wenn
  // mindestens zwei verschiedene Assets verkaufen muessten
  bool pay_group_needed(const std::vector<PayReq>& R, int64_t t) {
    if (na < 2 || R.size() < 2) return false;
    zp_m.resize((std::size_t) na);
    for (int b = 0; b < na; b++) zp_m[b] = st[b].money;
    std::vector<char> seen((std::size_t) na, 0);
    int ns = 0;
    for (const PayReq& q : R) {
      const int a = q.a;
      double amt = q.amount;
      if (!std::isfinite(amt) || !std::isfinite(zp_m[a])) return false;
      if (!(amt > 0)) continue;
      if (zp_m[a] < amt) {
        if (zp_m[a] > 0) {
          amt = amt - zp_m[a];
          zp_m[a] = 0.0;
        }
        std::vector<int> others;
        zp_val.clear();
        for (int b = 0; b < na; b++) {
          if (b == a) continue;
          others.push_back(b);
          zp_val.push_back((st[b].count * pxp[b][t - 1]) + simlev_max2(0.0, zp_m[b]));
        }
        for (int i : pay_rank(zp_val)) {
          if (!(amt > 0)) break;
          const int b = others[i];
          if (!(zp_m[b] > 0)) continue;
          const double u = simlev_min2(zp_m[b], amt);
          zp_m[b] = zp_m[b] - u;
          amt = amt - u;
        }
        if (amt > ZAHL_MIN && st[a].count > 0) {
          if (seen[a]) return false;
          seen[a] = 1;
          ns++;
        }
      } else {
        zp_m[a] = zp_m[a] - amt;
      }
    }
    return ns >= 2;
  }
  void pay_group(const std::vector<PayReq>& R, int64_t t) {
    if (!pay_group_needed(R, t)) {
      for (const PayReq& q : R) pay_tax(q.a, q.amount, t, q.label, q.years);
      return;
    }
    const std::size_t m = R.size();
    zp_rest.assign(m, 0.0);
    // reicht das eigene Geld, zahlt die Anlage daraus wie in pay_tax (Rest 0, kein Verkauf); nur ein Fehlbetrag geht an
    // das freie Geld der uebrigen und an den gemeinsamen Verkauf (gleiche Folge wie pay_group_needed)
    for (std::size_t j = 0; j < m; j++) {
      const int a = R[j].a;
      const double amt = R[j].amount;
      if (amt > 0 && st[a].money >= amt) {
        st[a].money = st[a].money - amt;
        detail(DT_PAY_CASH, t, a, {amt}, R[j].label, R[j].years);
        zp_rest[j] = 0.0;
      } else {
        zp_rest[j] = pay_tax_cash(a, amt, t, R[j].label, R[j].years);
      }
    }
    zp_n.assign(m, 0.0);
    zp_fp.assign(m, 0.0);
    zp_x.assign(m, 0.0);
    zp_c0.assign(m, 0.0);
    zp_unpaid.assign(m, 0.0);
    zp_hfp.assign(m, 0);
    zp_on.assign(m, 0);
    for (std::size_t j = 0; j < m; j++) {
      const int a = R[j].a;
      if (zp_rest[j] > ZAHL_MIN && st[a].count > 0) zp_on[j] = 1;
      zp_x[j] = bt_held(a);
    }
    for (int it = 0; it < ENG_ZAHL_IT_MAX; it++) {
      bool changed = false;
      bt_extra.clear();
      for (std::size_t j = 0; j < m; j++) {
        if (!zp_on[j]) continue;
        const int a = R[j].a;
        const double need = zp_rest[j] + (zp_x[j] - bt_held(a));
        double cnt = 0.0, fp = 0.0;
        bool hfp = true;
        if (need > 0) {
          sell_count(a, need, spread_sell(pxp[a][t - 1], in[a].spread), st[a].count, true, RG_NONE, 0.0, 0.0, 0.0,
                     fee_cur, cnt, fp);
          if (!fractions && cnt > 0) {   // wie sell_count_net mit Aufrunden
            cnt = simlev_min2(st[a].count, std::ceil(cnt - ENG_STUECK_TOL));
            hfp = false;
          }
        }
        if (it == 0 || cnt != zp_n[j] || fp != zp_fp[j]) changed = true;
        zp_n[j] = cnt;
        zp_fp[j] = fp;
        zp_hfp[j] = hfp ? 1 : 0;
        const int regime = person ? in[a].regime : RG_NONE;
        if ((regime == RG_FUND || regime == RG_CG) && cnt > 0) bt_extra.push_back(BtSale{a, -1, sale_adj(a, t, cnt, hfp, fp)});
      }
      if (!changed) break;
      bt_eval(&bt_extra, &bt_xa, false);
      for (std::size_t j = 0; j < m; j++) zp_x[j] = bt_xa[R[j].a];
    }
    for (std::size_t j = 0; j < m; j++) {
      const int a = R[j].a;
      if (!(zp_rest[j] > 0)) continue;
      if (!zp_on[j]) {
        zp_unpaid[j] = pay_one(a, zp_rest[j], t, R[j].label, R[j].years);
        continue;
      }
      zp_c0[j] = st[a].money;
      if (zp_n[j] > 0)
        perform_sell(a, t, R[j].label == LBL_CUSTODY ? S_SELL_CUSTODY : S_SELL_TAX, in[a].spread, true, zp_n[j],
                     zp_hfp[j] != 0, zp_fp[j]);
    }
    // Rest je Zwangsverkauf erst nach allen Verkaeufen (die Steuer jedes Verkaufs steht erst dann fest)
    for (std::size_t j = 0; j < m; j++) {
      if (!zp_on[j]) continue;
      const int a = R[j].a;
      const double shrt = zp_rest[j] - (st[a].money - zp_c0[j]);
      if (shrt <= ZAHL_MIN) {
        st[a].money = st[a].money - zp_rest[j];
      } else {
        st[a].money = zp_c0[j];
        zp_unpaid[j] = shrt;
      }
      if (det() && zp_rest[j] - zp_unpaid[j] > 0)
        detail(DT_PAY_SOLD, t, a, {(zp_rest[j] - zp_unpaid[j])}, R[j].label, R[j].years);
    }
    for (std::size_t j = 0; j < m; j++) pay_tax_tail(R[j].a, zp_unpaid[j], R[j].amount, t, R[j].label, R[j].years);
  }

  // pay = false (seit 1.7.0): die Zahlung lief schon gemeinsam ueber pay_group, nur Erstattung und Buchung
  void pay_vp(int a, double tax_debt, int64_t t, const VPPend& p, double spb_used, double prepaid, bool pay = true) {
    if (cond(r_eq(prepaid, 0), C_PV_ZERO, t, a)) {
      if (pay) pay_tax(a, tax_debt, t, LBL_VP);
    } else if (cond(r_gt(tax_debt - prepaid, ENG_VP_TOL), C_PV_MORE, t, a)) {
      if (pay) pay_tax(a, tax_debt - prepaid, t, LBL_VP);
    } else if (cond(r_lt(tax_debt - prepaid, -ENG_VP_TOL), C_PV_LESS, t, a)) {
      st[a].money = st[a].money + (prepaid - tax_debt);
    }
    T.v[TT_TOTAL_TAXES] = T.v[TT_TOTAL_TAXES] + tax_debt;
    taxes[a].push_back(TaxEntry{1, day[t - 1], p.assessment_date, p.flat_rate, p.bonus,
                                p.flat_rate * (1 - p.bonus), spb_used, tax_debt});
  }

  void settle_p23(int64_t t) {
    std::vector<std::pair<int, double>> due;
    due.swap(T.p23_due);
    std::vector<int> years;
    std::vector<DueInfo> info;
    if (tariff_on) info.swap(due_info);
    due_info.clear();
    for (const DueInfo& d : info) years.push_back(d.year);
    const int label = years.empty() ? LBL_P23 : LBL_VERANLAGUNG;
    if (det() && !info.empty()) {
      lgl any = 0;                     // any(due > 0) wie R: TRUE vor NA
      for (const auto& p : due) {
        const lgl g = r_gt(p.second, 0);
        if (g == 1) { any = 1; break; }
        if (g == 2) any = 2;
      }
      if (cond(any, C_D_DUE, t, -1)) {
        for (const DueInfo& d : info) {
          const double rest = (d.D - d.p23) - d.ded;
          const int has_rest = cond(r_ge(std::fabs(rest), ZAHL_MIN), C_D_REST, t, -1) ? 1 : 0;
          detail(DT_P23_VERANL, t, -1, {(double) d.year, d.D, d.p23, d.ded, rest}, has_rest | (d.by_p23 ? 2 : 0));
        }
      }
    }
    // seit 1.7.0: muessen mindestens zwei Assets fuer die Steuer Anteile verkaufen, zahlen alle gemeinsam (pay_group)
    std::vector<PayReq> R;
    bool grp = due.size() >= 2;
    for (const auto& p : due) {
      if (p.second != p.second) grp = false;
      else if (p.second > 0) R.push_back(PayReq{p.first, p.second, label, &years});
    }
    grp = grp && pay_group_needed(R, t);
    for (const auto& p : due) {
      if (grp) break;
      if (cond(r_not(r_gt(p.second, 0)), C_P23_DUE, t, p.first)) continue;
      detail(info.empty() ? DT_P23_TAX : DT_P23_SHARE, t, p.first, {p.second});
      pay_tax(p.first, p.second, t, label, &years);
      taxes[p.first].push_back(TaxEntry{2, day[t - 1], SIMLEV_NA_REAL, SIMLEV_NA_REAL, SIMLEV_NA_REAL, SIMLEV_NA_REAL,
                                        SIMLEV_NA_REAL, p.second});
    }
    if (!grp) return;
    // seit 1.7.0: mehrere Zwangsverkaeufe gemeinsam (pay_group)
    for (const auto& p : due) {
      if (cond(r_not(r_gt(p.second, 0)), C_P23_DUE, t, p.first)) continue;
      detail(info.empty() ? DT_P23_TAX : DT_P23_SHARE, t, p.first, {p.second});
    }
    pay_group(R, t);
    for (const auto& p : due) {
      if (cond(r_not(r_gt(p.second, 0)), C_P23_DUE, t, p.first)) continue;
      taxes[p.first].push_back(TaxEntry{2, day[t - 1], SIMLEV_NA_REAL, SIMLEV_NA_REAL, SIMLEV_NA_REAL, SIMLEV_NA_REAL,
                                        SIMLEV_NA_REAL, p.second});
    }
  }

  bool gp_pending() const { return tariff_on && refund_due > 0; }
  // Gewichte 'actual' von S (normiert; ohne positive Summe gleich verteilt) fuer Erstattungen (settle_gp auf st,
  // year_change auf S; seit 1.6.4 eine Fassung). Seit 1.7.0 nur ueber die am Tag t gestarteten Assets (Startindex
  // <= t); noch nicht gestartete erhalten nichts (bis 1.6.6 ihren Anteil, der bis zum Start ungenutzt blieb).
  // Ohne gestartetes Asset wie bisher ueber alle.
  void refund_weights(const std::vector<Status>& S, std::vector<double>& w, int site, int64_t t) {
    w.assign((std::size_t) na, 0.0);
    int ns = 0;
    for (int a = 0; a < na; a++)
      if (in[a].start_idx <= t) {
        w[a] = S[a].actual;
        ns++;
      }
    const bool all = ns == 0;
    if (all) {
      for (int a = 0; a < na; a++) w[a] = S[a].actual;
      ns = na;
    }
    const double sw = sl_r_sum(na, w.data(), 0);
    if (cond(r_gt(sw, 0), site, t, -1)) {
      for (int a = 0; a < na; a++) w[a] = w[a] / sw;
    } else {
      for (int a = 0; a < na; a++) w[a] = (all || in[a].start_idx <= t) ? 1.0 / ns : 0.0;
    }
  }
  void settle_gp(int64_t t) {
    const double refund = refund_due;
    refund_due = 0.0;
    std::vector<double>& w = buf4;
    refund_weights(st, w, C_GP_W, t);
    for (int a = 0; a < na; a++) st[a].money = st[a].money + (refund * w[a]);
    detail(DT_GP_REFUND, t, -1, {refund});
  }

  std::vector<TaxRes> vp_taxes(Totals& X, const std::vector<VPPend>& pend, int64_t t) {
    std::vector<TaxRes> res(pend.size(), TaxRes{0.0, 0.0});
    const int np = (int) pend.size();
    if (np > 1) {
      std::vector<double> taxable((std::size_t) np);
      for (int j = 0; j < np; j++) taxable[j] = pend[j].flat_rate * (1 - pend[j].bonus);
      const double s = sl_r_sum(np, taxable.data(), 0);
      const TaxRes pooled = vp_tax(X, s, 0.0);
      const bool pos = cond(r_gt(s, 0), C_VT_SHARE, t, -1);
      for (int j = 0; j < np; j++) {
        const double share = pos ? (taxable[j] / s) : 1.0 / np;
        res[j] = TaxRes{(pooled.tax * share), (pooled.spb_used * share)};
      }
    } else if (np == 1) {
      res[0] = vp_tax(X, pend[0].flat_rate, pend[0].bonus);
    }
    return res;
  }

  void settle_vp(int64_t t, const std::vector<double>* prepaid) {
    std::vector<VPPend> pend;
    pend.swap(T.vp_pending);
    const std::vector<TaxRes> res = vp_taxes(T, pend, t);
    // seit 1.7.0: muessen mindestens zwei Assets fuer ihre Vorabpauschale Anteile verkaufen, zahlen alle gemeinsam
    // (pay_group); ohne Erstattung einer Vorauszahlung
    std::vector<PayReq> R;
    bool grp = pend.size() >= 2;
    for (std::size_t j = 0; j < pend.size() && grp; j++) {
      const double pre = prepaid ? (*prepaid)[j] : 0.0, tx = res[j].tax;
      if (tx != tx || pre != pre) grp = false;
      else if (!(tx > 0 || pre > 0)) continue;
      else if (pre == 0) R.push_back(PayReq{pend[j].asset, tx, LBL_VP, nullptr});
      else if (tx - pre > ENG_VP_TOL) R.push_back(PayReq{pend[j].asset, tx - pre, LBL_VP, nullptr});
      else if (tx - pre < -ENG_VP_TOL) grp = false;
    }
    grp = grp && pay_group_needed(R, t);
    for (std::size_t j = 0; j < pend.size(); j++) {
      const double pre = prepaid ? (*prepaid)[j] : 0.0;
      detail(DT_VP_SETTLE, t, pend[j].asset, {pend[j].assessment_date, pend[j].flat_rate,
                                              pend[j].flat_rate * (1 - pend[j].bonus), res[j].spb_used, res[j].tax});
      if (grp) continue;
      const lgl c1 = r_gt(res[j].tax, 0);
      if (cond(c1 == 1 ? 1 : r_or(c1, r_gt(pre, 0)), C_SV_PAY, t, pend[j].asset))
        pay_vp(pend[j].asset, res[j].tax, t, pend[j], res[j].spb_used, pre);
    }
    if (!grp) return;
    pay_group(R, t);
    for (std::size_t j = 0; j < pend.size(); j++) {
      const double pre = prepaid ? (*prepaid)[j] : 0.0;
      const lgl c1 = r_gt(res[j].tax, 0);
      if (cond(c1 == 1 ? 1 : r_or(c1, r_gt(pre, 0)), C_SV_PAY, t, pend[j].asset))
        pay_vp(pend[j].asset, res[j].tax, t, pend[j], res[j].spb_used, pre, false);
    }
  }

  // ── Tarifweg (.tariff_close, .tariff_book, .book_tax_due) ──
  double ks_get(int year) const {
    for (const auto& p : ks)
      if (p.first == year) return std::isnan(p.second) ? 0.0 : p.second;
    return 0.0;
  }
  void ks_set(int year, double v) {
    for (auto& p : ks)
      if (p.first == year) {
        p.second = v;
        return;
      }
    ks.emplace_back(year, v);
  }
  double zve_of(int year) const {
    if (has_zve_all) return zve_all;
    for (const auto& p : zve)
      if (p.first == year) return p.second;
    return SIMLEV_NA_REAL;
  }
  double tariff_close(int year, double g23, double k_base, double abg_rate, int64_t t) {
    const double z = zve_of(year);
    if (std::isnan(z)) return SIMLEV_NA_REAL;
    std::array<double, simlev::TR_N> row{};
    double ks_next = 0.0;
    const double D = tariff.close(z, ks_get(year), g23, k_base, abg_rate, SIMLEV_NA_REAL, row.data(), ks_next);
    row[simlev::TR_YEAR] = year;
    ks_set(year + 1, ks_next);
    rows.push_back(row);
    if (det()) {   // aux: Bit 0 use_gp, Bit 1 Zeile zum § 23-Gewinn (g23 > 0)
      const int with23 = cond(r_gt(g23, 0), C_D_G23, t, -1) ? 2 : 0;
      detail_v(DT_TARIFF, t, -1, row.data(), simlev::TR_N, (tariff.use_gp ? 1 : 0) | with23);
    }
    return D;
  }
  void positive_by(const Totals& X, std::vector<std::pair<int, double>>& by) const {
    by.clear();
    for (const auto& p : X.ps_net_by)
      if (std::isfinite(p.second)) by.emplace_back(p.first, p.second < 0 ? 0.0 : p.second);
  }
  static double sum_by(const std::vector<std::pair<int, double>>& by) {
    std::vector<double> v;
    for (const auto& p : by) v.push_back(p.second);
    return sl_r_sum((int64_t) v.size(), v.data(), 0);
  }
  void book_tax_due(Totals& X, double tax_due) const {
    std::vector<std::pair<int, double>> by;
    positive_by(X, by);
    if (by.empty() || sum_by(by) <= 0) {
      by.clear();
      for (int a = 0; a < na; a++) by.emplace_back(a, 1.0);
    }
    const double s = sum_by(by);
    std::vector<std::pair<int, double>> due;
    for (const auto& p : by) due.emplace_back(p.first, (tax_due * p.second) / s);
    if (!X.p23_due.empty()) {
      std::vector<std::pair<int, double>> m = X.p23_due;
      for (const auto& d : due) {
        bool found = false;
        for (auto& q : m)
          if (q.first == d.first) {
            q.second = q.second + d.second;
            found = true;
          }
        if (!found) m.emplace_back(d.first, 0.0 + d.second);
      }
      due.swap(m);
    }
    X.p23_due.swap(due);
  }
  void tariff_book(Totals& X, double D, int64_t t) {
    if (std::isnan(D) || D == 0) return;
    X.v[TT_TOTAL_TAXES] = X.v[TT_TOTAL_TAXES] + D;
    if (D > 0) {
      const auto& rw = rows.back();
      std::vector<std::pair<int, double>> by;
      positive_by(X, by);
      due_info.push_back(DueInfo{(int) rw[simlev::TR_YEAR], D, rw[simlev::TR_TAX23], rw[simlev::TR_DED],
                                 (!by.empty() && sum_by(by) > 0) ? 1 : 0});
      book_tax_due(X, D);
    } else {
      refund_due = refund_due - D;
      if (cond(r_lt(std::fabs(X.v[TT_TOTAL_TAXES]), ENG_STEUER_NULL), C_TB_TOT, t, -1)) X.v[TT_TOTAL_TAXES] = 0.0;
    }
  }

  // ── .handle_year_change (auf X und S; with_tariff = Tarifweg, quiet = Probelauf) ──
  void year_change(Totals& X, std::vector<Status>& S, int current_year, bool with_tariff, int64_t t) {
    double* v = X.v;
    const int stored_year = (int) v[TT_CURRENT_YEAR];
    if (current_year == stored_year) return;
    if (&X == &T) bt_open = false;   // seit 1.7.0: der Tages-Batch endet vor dem Jahreswechsel
    detail(DT_YC_HEAD, t, -1, {(double) stored_year, (double) current_year});
    const double ytd_gains = v[TT_PS_GAINS], ytd_losses = v[TT_PS_LOSSES];
    const double net_saldo = ytd_gains - ytd_losses;
    const double net_ytd_losses = simlev_max2(0.0, -net_saldo);
    double net_gain = 0.0, cf = 0.0;
    if (cond(simlev_r_and(r_ge(net_saldo, ps_threshold), r_gt(net_saldo, 0)), C_YC_SALDO, t, -1)) {
      cf = simlev_min2(net_saldo, v[TT_LOSS_PS]);
      v[TT_LOSS_PS] = v[TT_LOSS_PS] - cf;
      net_gain = net_saldo - cf;
      if (det() && cond(r_gt(cf, 0), C_D_CARRY, t, -1)) detail(DT_YC_CARRY, t, -1, {cf, v[TT_LOSS_PS]});
    }
    if (det())
      detail(DT_YC_SUMMARY, t, -1, {(double) stored_year, ytd_gains, ytd_losses, simlev_min2(ytd_gains, ytd_losses), cf,
                                    (net_saldo - cf)});
    if (cond(r_gt(net_gain, 0), C_YC_GAIN, t, -1)) {
      double mtr = marginal, tax_due = 0.0;
      if (!with_tariff) {
        if (!has_marginal) {
          warn(EV_MARGINAL, 0, t, -1, net_saldo, ps_threshold);
          mtr = 0.42;
        }
        tax_due = net_gain * mtr * (soli_factor + church_k);
        v[TT_TOTAL_TAXES] = v[TT_TOTAL_TAXES] + tax_due;
        book_tax_due(X, tax_due);
      }
      detail(DT_YC_LIMIT, t, -1, {net_saldo, ps_threshold, net_gain, mtr, soli_factor, church_k, tax_due},
             with_tariff ? 1 : 0);
    } else if (cond(r_gt(net_ytd_losses, 0), C_YC_LOSS, t, -1)) {
      v[TT_LOSS_PS] = v[TT_LOSS_PS] + net_ytd_losses;
      detail(DT_YC_LOSS, t, -1, {net_ytd_losses, v[TT_LOSS_PS]});
    } else if (cond(simlev_r_and(r_gt(net_saldo, 0), r_lt(net_saldo, ps_threshold)), C_YC_FREE, t, -1)) {
      detail(DT_YC_FREE, t, -1, {net_saldo, ps_threshold});
    } else {
      detail(DT_YC_NONE, t, -1, {(double) stored_year});
    }
    if (use_spb && det())
      detail(DT_YC_SPB, t, -1, {(double) stored_year, v[TT_SPB_ANNUAL], v[TT_SPB_ANNUAL] - v[TT_SPB_REM],
                                v[TT_SPB_REM]});
    const double cgt_added = v[TT_CGT_ADDED], cgt_used = v[TT_CGT_USED], cgt_base = v[TT_CGT_BASE];
    const double carry_start = v[TT_CGT_POOL_START];
    double carry_used = 0.0;
    if (cond(r_gt(carry_start, 0), C_YC_CARRY, t, -1)) {
      const double spb_used_ytd = use_spb ? simlev_max2(0.0, v[TT_SPB_ANNUAL] - v[TT_SPB_REM]) : 0.0;
      carry_used = simlev_min2(carry_start,
                          simlev_max2(0.0, ((cgt_used + spb_used_ytd) + cgt_base) - cgt_added));
    }
    double unused_loss = simlev_max2(0.0, cgt_added - (cgt_used - carry_used));
    unused_loss = simlev_min2(unused_loss, v[TT_LOSS_CG]);
    const double refund_base = simlev_min2(unused_loss, cgt_base);
    const bool refund_done = cond(simlev_r_and(r_gt(refund_base, 0), r_gt(eff_rate, 0)), C_YC_REFUND, t, -1);
    if (refund_done) {
      const double refund = refund_base * eff_rate;
      std::vector<double> w;
      refund_weights(S, w, C_YC_W, t);
      for (int a = 0; a < na; a++) S[a].money = S[a].money + (refund * w[a]);
      v[TT_TOTAL_TAXES] = v[TT_TOTAL_TAXES] - refund;
      v[TT_LOSS_CG] = v[TT_LOSS_CG] - refund_base;
      detail(DT_YC_REFUND, t, -1, {refund});
    }
    if (use_spb) {
      const double spb_used_year = simlev_max2(0.0, v[TT_SPB_ANNUAL] - v[TT_SPB_REM]);
      const double taxed_left = cgt_base - (refund_done ? refund_base : 0.0);
      const double release = simlev_max2(0.0, simlev_min2(spb_used_year, v[TT_LOSS_CG] - taxed_left));
      if (cond(r_gt(release, 0), C_YC_REL, t, -1)) {
        v[TT_LOSS_CG] = v[TT_LOSS_CG] - release;
        v[TT_SPB_REM] = v[TT_SPB_REM] + release;
        v[TT_SPB_USED] = v[TT_SPB_USED] - release;
        detail(DT_YC_RELEASE, t, -1, {release, (double) stored_year, spb_used_year - release, v[TT_LOSS_CG]});
      }
    }
    bool any_refund = refund_done;
    if (with_tariff) {
      const double k_base = simlev_max2(0.0, cgt_base - (refund_done ? refund_base : 0.0));
      const double D = tariff_close(stored_year, net_gain, k_base, eff_rate, t);
      tariff_book(X, D, t);
      if (!std::isnan(D) && D < 0) any_refund = true;
    }
    if (cond(simlev_r_and(r_bool(any_refund), r_lt(std::fabs(v[TT_TOTAL_TAXES]), ENG_STEUER_NULL)), C_YC_TOT, t, -1))
      v[TT_TOTAL_TAXES] = 0.0;
    v[TT_PS_GAINS] = 0.0;
    v[TT_PS_LOSSES] = 0.0;
    for (auto& p : X.ps_net_by) p.second = 0.0;
    v[TT_CGT_BASE] = 0.0;
    v[TT_CGT_ADDED] = 0.0;
    v[TT_CGT_USED] = 0.0;
    v[TT_CGT_POOL_START] = v[TT_LOSS_CG];
    if (use_spb) v[TT_SPB_REM] = spb;
    v[TT_CURRENT_YEAR] = current_year;
    detail(DT_YC_END, t, -1, {(double) current_year});
  }

  // ── Tagesschritte (sim_loop.R) ──
  bool day_activate(int64_t t) {
    bool late_now = false;
    for (int a = 0; a < na; a++)
      if (in[a].start_day == t && !in[a].initial) late_now = true;
    bool rebalance_now = false;
    if (balance_mode || late_now) {
      buf.clear();
      for (int a : active) buf.push_back(st[a].actual);
      const double cws = sl_r_sum((int64_t) buf.size(), buf.data(), 0);
      for (int a : active) st[a].differ = st[a].actual / cws;
      if (det()) {
        std::vector<int> nw;
        for (int a = 0; a < na; a++)
          if (in[a].start_day == t) nw.push_back(a);
        if (!nw.empty()) detail(DT_ACTIVATE, t, -1, {}, 0, &nw);
      }
      rebalance_now = true;
    }
    total_report(t);
    return rebalance_now;
  }

  // Kursreihe von Asset a zum Umrechnen: beim ersten Split Kopie der Eingabe anlegen (seit 1.6.3)
  std::vector<double>& own_px(int a) {
    if (px[a].empty()) {
      px[a].assign(pxp[a], pxp[a] + n);
      pxp[a] = px[a].data();
    }
    return px[a];
  }
  // .sim_day_split mit .perform_asset_split (Lots, Status und Kursreihe exakt umrechnen)
  void asset_split(int a, double ratio, bool forward, int64_t t) {
    if (cond(r_le(ratio, 0), C_SPLIT_RATIO, t, a))
      throw NAError(forward ? S_SPLIT_FWD : S_SPLIT_REV, t, a, EV_SPLIT_RATIO, ratio);
    Status& s = st[a];
    const double cc = s.count, cp = s.price, cw = s.worth;
    for (Lot& b : buys[a]) {
      if (b.remaining <= 0) continue;
      const double orig = b.original;
      if (forward) {
        b.count = b.count * ratio;
        b.price = b.price / ratio;
        b.remaining = b.remaining * ratio;
        b.original = orig * ratio;
      } else {
        b.count = b.count / ratio;
        b.price = b.price * ratio;
        b.remaining = b.remaining / ratio;
        b.original = orig / ratio;
      }
    }
    front[a] = update_front(buys[a]);
    s.count = forward ? cc * ratio : cc / ratio;
    s.price = forward ? cp / ratio : cp * ratio;
    s.worth = cw;
    std::vector<double>& p = own_px(a);
    if (forward) for (double& x : p) x = x / ratio;
    else for (double& x : p) x = x * ratio;
    px_changed[a] = 1;
    detail(DT_SPLIT, t, a, {ratio}, forward ? 1 : 0);
  }
  void day_split(int64_t t) {
    std::vector<char>& held = sp_held;
    held.assign((std::size_t) na, 0);
    for (int a : active) held[a] = st[a].count > 0;
    for (int a = 0; a < na; a++) {
      if (held[a] || in[a].no_split) continue;
      const double px0 = pxp[a][t - 1];
      const lgl l1 = r_gt(px0, split_hi);
      if (cond(l1 == 1 ? 1 : r_or(l1, r_lt(px0, split_lo)), C_SP_FREE, t, a)) {
        const double r = px0 / 100;
        for (double& x : own_px(a)) x = x / r;
        px_changed[a] = 1;
        detail(DT_SPLIT_FREE, t, a, {l1 == 1 ? px0 / 100 : 100 / px0}, l1 == 1 ? 1 : 0);
      }
    }
    for (int a : active) {
      if (in[a].no_split) continue;
      if (cond(r_gt(st[a].count, 0), C_SP_HELD, t, a)) {
        const double sp = pxp[a][t - 1];
        if (cond(r_gt(sp, split_hi), C_SP_FWD, t, a)) asset_split(a, sp / 100, true, t);
        if (cond(r_lt(sp, split_lo), C_SP_REV, t, a)) asset_split(a, 100 / sp, false, t);
        const double cnt = st[a].count;
        const double frac = cnt - std::floor(cnt + ENG_SPLIT_TOL);
        if (cond(simlev_r_and(r_bool(!fractions), r_gt(frac, ENG_SPLIT_TOL)), C_SP_FRAC, t, a)) {
          const Fee* keep = fee_cur;
          fee_cur = nullptr;
          perform_sell(a, t, S_SELL_SPLIT, 0.0, true, frac);
          fee_cur = keep;
        }
      }
    }
    total_report(t);
  }

  void day_dca(int64_t t) {
    // seit 1.7.0: zur letzten Rate des Laufs kommt dca_extra (Zinsen der noch nicht gezahlten Raten im Vergleich
    // Einmalanlage/Sparplan); ohne Angabe wie bisher
    const double dca_amount = (t == dca_last) ? (dca_value * dca_n[t - 1]) + dca_extra : dca_value * dca_n[t - 1];
    const int k = (int) active.size();
    std::vector<double>& w = buf4;
    w.resize((std::size_t) k);
    for (int i = 0; i < k; i++) w[i] = in[active[i]].share;
    const double sw = sl_r_sum(k, w.data(), 1);
    for (int i = 0; i < k; i++) w[i] = w[i] / sw;
    if (balance_dca && k > 1) {
      total_report(t);
      std::vector<double>& totals_now = dca_tot;
      std::vector<double>& deficit = dca_def;
      std::vector<double>& alloc = dca_alloc;
      totals_now.assign((std::size_t) k, 0.0);
      deficit.assign((std::size_t) k, 0.0);
      alloc.assign((std::size_t) k, 0.0);
      for (int i = 0; i < k; i++) totals_now[i] = st[active[i]].total;
      const double base = (sl_r_sum(k, totals_now.data(), 1)) + dca_amount;
      for (int i = 0; i < k; i++) deficit[i] = simlev_max2(0.0, (w[i] * base) - totals_now[i]);
      const double sd = sl_r_sum(k, deficit.data(), 0);
      if (cond(r_gt(sd, dca_amount), C_DCA_DEFICIT, t, -1)) {
        for (int i = 0; i < k; i++) alloc[i] = (dca_amount * deficit[i]) / sd;
      } else {
        for (int i = 0; i < k; i++) alloc[i] = deficit[i] + ((dca_amount - sd) * w[i]);
      }
      for (int i = 0; i < k; i++) dca_flows(active[i], alloc[i], t);
    } else {
      for (int i = 0; i < k; i++) dca_flows(active[i], w[i] * dca_amount, t);
    }
    // seit 1.7.0: ein Buy-and-Hold-Asset, das heute nicht handelt, kauft am naechsten eigenen Handelstag (Sparplangebuehr)
    if (!nh.empty())
      for (int i = 0; i < k; i++) {
        const int a = active[i];
        if (!trades(a, t) && in[a].style == 0 && rep[a].flows[t - 1] > 0) dca_wait[a] = 1;
      }
    if (det()) {
      std::vector<double> v(1, dca_amount);
      for (int i = 0; i < k; i++) v.push_back(rep[active[i]].flows[t - 1]);
      detail_v(DT_DCA, t, -1, v.data(), (int) v.size(), 0, &active);
    }
    total_report(t);
  }

  bool day_trade(int64_t t) {
    bool ev = false;
    for (int a : active) {
      const bool fb = buy_signal(a, t);
      const bool fs = sell_signal(a, t);
      // seit 1.7.0: ein Asset handelt nur an eigenen Handelstagen (bis 1.6.6 auch zum fortgeschriebenen Kurs)
      if (!trades(a, t)) {
        if (fb || fs) kal_wait(t);
        continue;
      }
      if (fb) {
        buy_with_fee(a, t, RS_TRADE);
        ev = true;
      }
      if (fs) {
        perform_sell(a, t, S_SELL_TRADE, in[a].spread);
        ev = true;
      }
    }
    if (ev) total_report(t);
    return ev;
  }

  // seit 1.7.0: offenen Rest eines Rebalancings verwerfen (neues Rebalancing)
  void rp_clear() {
    if (!rp_on) return;
    std::fill(rp_sell.begin(), rp_sell.end(), 0.0);
    std::fill(rp_claim.begin(), rp_claim.end(), 0.0);
    std::fill(rp_cash.begin(), rp_cash.end(), 0);
    rp_on = false;
  }

  void day_rebalance(int64_t t) {
    rp_clear();
    const int k = (int) active.size();
    std::vector<double>& targets = rb_targets;
    std::vector<double>& actual_w = rb_actual;
    targets.assign((std::size_t) k, 0.0);
    actual_w.assign((std::size_t) k, 0.0);
    for (int i = 0; i < k; i++) targets[i] = st[active[i]].actual;
    const double s_at = sl_r_sum(k, targets.data(), 1);
    for (int i = 0; i < k; i++) targets[i] = targets[i] / s_at;
    if (has_event_weight && has(t, F_EVENT)) {
      std::vector<double>& ow = rb_ow;
      ow.assign((std::size_t) k, 0.0);
      bool all_finite = true, all_cols = true;
      for (int i = 0; i < k; i++) {
        const double* col = in[active[i]].event_w;
        ow[i] = col ? col[t - 1] : SIMLEV_NA_REAL;
        if (!col) all_cols = false;
        if (!std::isfinite(ow[i])) all_finite = false;
      }
      bool used = false;
      if (all_finite) {
        const double so = sl_r_sum(k, ow.data(), 0);
        if (so > 0) {
          for (int i = 0; i < k; i++) targets[i] = ow[i] / so;
          used = true;
        }
      }
      // seit 1.6.5: Ereignistage zaehlen, an denen die Gewichte nicht verwendbar waren (ohne Spalte fuer
      // ein Asset warnen die Hosts schon vorab)
      if (!used && all_cols) {
        if (ewb_n == 0) ewb_first = t;
        ewb_n++;
      }
    }
    std::vector<char>& cash_only = rb_cash;
    cash_only.assign((std::size_t) na, 0);
    for (int a : active) {
      if (in[a].style != 1) continue;
      // seit 1.7.0: ein Signal-Asset, das heute nicht handelt, bleibt im Zustand (ohne Bestand nur Geld)
      if (!trades(a, t)) {
        sig_both(a, t);
        cash_only[a] = !(st[a].count > 0);
        continue;
      }
      const lgl has_pos = r_gt(st[a].count, 0);
      // seit 1.7.0: beide Signale wahr wirken wie keins (Zustand bleibt, sig_both)
      const bool both = sig_both(a, t);
      const lgl sb = both ? 0 : sig_true(in[a].sig_buy, t);
      const lgl ss = both ? 0 : sig_true(in[a].sig_sell, t);
      if (cond(simlev_r_and(has_pos, ss), C_GATE_EXIT, t, a)) {
        perform_sell(a, t, S_SELL_SIG_EXIT, in[a].spread);
        cash_only[a] = 1;
      } else if (cond(simlev_r_and(r_not(has_pos), sb), C_GATE_ENTRY, t, a)) {
        perform_buy(a, t, S_BUY_SIG_ENTRY, RS_SIG_ENTRY);
      } else if (cond(simlev_r_and(r_not(has_pos), r_not(sb)), C_GATE_CASH, t, a)) {
        cash_only[a] = 1;
      }
    }
    total_report(t);
    // seit 1.6.6: Untergrenze der Verkaeufe und des Restkaufs relativ zum Depotwert
    const double fl = rest_floor(t);
    for (int i = 0; i < k; i++) actual_w[i] = st[active[i]].differ;
    bool force = false;
    for (int a = 0; a < na; a++)
      if (in[a].start_day == t) force = true;
    if (force && det()) {
      std::vector<int> nw;
      for (int a = 0; a < na; a++)
        if (in[a].start_day == t) nw.push_back(a);
      detail(DT_REB_FORCE, t, -1, {}, 0, &nw);
    }
    bool ev_reb;
    if (force || !thresh_set) {
      ev_reb = true;
    } else {
      double max_dev = -INFINITY;
      bool any = false;
      std::vector<double>& devs = rb_devs;   // gelesen nur unter det() (details); k Zuweisungen auch ohne
      devs.assign((std::size_t) k, 0.0);
      for (int i = 0; i < k; i++) {
        const double dev = thresh_relative ? std::fabs((actual_w[i] / targets[i]) - 1.0)
                                           : std::fabs(targets[i] - actual_w[i]);
        devs[i] = dev;
        if (std::isnan(dev)) continue;
        if (!any || dev > max_dev) max_dev = dev;
        any = true;
      }
      if (!any) warn(EV_MAX_EMPTY, 0, t, -1);
      ev_reb = max_dev > balance_thresh;
      if (det()) {
        if (ev_reb) {
          detail(DT_REB_YES, t, -1, {max_dev * 100, balance_thresh * 100});
          for (int i = 0; i < k; i++)
            if (cond(r_gt(devs[i], balance_thresh), C_D_DEV, t, active[i]))
              detail(DT_REB_ASSET, t, active[i], {targets[i] * 100, actual_w[i] * 100, devs[i] * 100});
        } else {
          detail(DT_REB_NO, t, -1, {max_dev * 100, balance_thresh * 100});
        }
      }
    }
    if (ev_reb) {
      std::vector<double>& differ = rb_differ;
      std::vector<double>& tot = rb_tot;
      differ.assign((std::size_t) k, 0.0);
      tot.assign((std::size_t) k, 0.0);
      for (int i = 0; i < k; i++) {
        differ[i] = targets[i] - actual_w[i];
        tot[i] = st[active[i]].total;
      }
      const double total_strategy = sl_r_sum(k, tot.data(), 1);
      double pool = 0.0;
      // seit 1.6.6: der letzte Kaeufer erhaelt den ganzen Rest des Topfs (bis 1.6.5 min(Ziel, Topf);
      // ein Rest ueber 0,01 EUR wurde danach nach Zielgewichten verteilt, ein kleinerer verfiel)
      // seit 1.7.0: Verkaufsziel als Fixpunkt (reb_fixpoint): nach dem Rebalancing hat jedes Asset w V, V = Depotwert
      // nach der Steuer des Tages (V = TS - dX(V)); Verkaeufer und Kaeufer nach dem Ueberschuss rb_e (ohne Steuer V = TS
      // und wie bis 1.6.6 nach dem Vorzeichen von differ)
      reb_fixpoint(t, k, total_strategy, fl);
      int last_buyer = -1, last_seller = -1;
      for (int i = 0; i < k; i++) {
        if (rb_e[i] < 0) last_buyer = i;
        if (rb_e[i] > 0) last_seller = i;
      }
      for (int i = 0; i < k; i++) {
        if (!(rb_e[i] > 0)) continue;
        const int a = active[i];
        const double sell_target = rb_tgt[i];
        const bool tr = trades(a, t);
        // seit 1.6.6: Verkauf erst ueber 1e-12 * Depotwert (bis 1.6.5 > 0, mindestens 1e-6 Stueck)
        // und mit der Ordergebuehr im Ziel (der Erloes nach Gebuehr ist sell_target; seit 1.7.0 vor Steuer, die
        // Steuer traegt der Fixpunkt V)
        // deckt der Zielbetrag die Ordergebuehr nicht (Gebuehr auf das Volumen sell_target >= sell_target,
        // auch Mindest- oder feste Gebuehr), entfaellt der Verkauf wie bis 1.6.5 (dort: Erloes nach Gebuehr <= 0)
        if (cond(simlev_r_and(r_gt(st[a].count, 0), r_gt(sell_target, fl)), C_REB_SELL, t, a) &&
            !(fee_cur != nullptr && fee_amount(*fee_cur, sell_target) >= sell_target)) {
          if (tr) {
            perform_sell(a, t, S_SELL_REBAL, in[a].spread, true, rb_cnt[i], true, rb_fp[i]);
          } else {   // seit 1.7.0: Verkauf am naechsten eigenen Handelstag (Ziel wie heute geplant)
            rp_sell[a] = sell_target;
            rp_on = true;
            kal_wait(t);
          }
        }
        // Beitrag zum Topf: Wert ueber w V; das Geld behaelt die geplante Aenderung seiner Steuer (rb_dx), auch soweit
        // sie erst mit spaeteren Verkaeufen dieses Rebalancings gebucht wird
        const double tvs = simlev_max2(0.0, rb_e[i] - rb_dx[i]);
        const double m_pred = st[a].money - (rb_dx[i] - (bt_held(a) - rb_h0[i]));
        const double available_cash = simlev_min2(m_pred, tvs);
        pool = pool + available_cash;
        st[a].money = st[a].money - available_cash;
        // seit 1.6.6: Zeile erst ab einem halben Cent wie die uebrigen Cent-Grenzen; ein
        // Rundungsrest knapp unter 0 ergab "-0.00 EUR von ... in den Rebalancing-Topf"
        if (available_cash >= ZAHL_MIN) detail(DT_REB_POOL_IN, t, a, {available_cash});
      }
      // seit 1.7.0: verkauft ein Asset erst an seinem naechsten Handelstag, reicht der Topf heute nicht fuer alle Kaeufer;
      // dann erhalten sie ihn anteilig nach ihrem Bedarf, der Rest bleibt als Anspruch (rp_claim) bis zu diesem Verkauf
      double need = 0.0;
      if (rp_on) {
        slc_sum sn = 0.0;
        for (int i = 0; i < k; i++)
          if (rb_e[i] < 0) sn += simlev_max2(0.0, (-rb_e[i]) + rb_dx[i]);
        need = sn;
      }
      const bool pro_rata = rp_on && pool < need;
      const double pool0 = pool;
      for (int i = 0; i < k; i++) {
        if (!(rb_e[i] < 0)) continue;
        const int a = active[i];
        const double tvb = simlev_max2(0.0, (-rb_e[i]) + rb_dx[i]);   // bis w V (seit 1.7.0)
        const double allocation = i == last_buyer ? pool
                                  : (pro_rata ? simlev_min2(pool0 * (tvb / need), pool) : simlev_min2(tvb, pool));
        if (rp_on) {
          rp_claim[a] = simlev_max2(0.0, tvb - simlev_max2(0.0, allocation));
          rp_cash[a] = cash_only[a];
        }
        if (cond(r_gt(allocation, 0), C_REB_ALLOC, t, a)) {
          st[a].money = st[a].money + allocation;
          pool = pool - allocation;
          // seit 1.6.6: Zeile erst ab einem halben Cent wie die Zeile "in den Rebalancing-Topf"
          if (allocation >= ZAHL_MIN) detail(DT_REB_ALLOC, t, a, {allocation});
          if (cash_only[a]) detail(DT_REB_CASH, t, a, {st[a].money});
          else if (trades(a, t)) perform_buy(a, t, S_BUY_REBAL, RS_REBAL);
          else kal_wait(t);   // seit 1.7.0: kauft am naechsten eigenen Handelstag, bis dahin Geld
        }
      }
      // ohne Kaeufer (alle Abweichungen <= 0, nur Rundung) geht der Topf an den letzten Verkaeufer zurueck (nichts verfaellt)
      if (last_buyer < 0 && last_seller >= 0 && pool != 0) {
        const int a = active[last_seller];
        st[a].money = st[a].money + pool;
        pool = 0.0;
      }
    }
    // seit 1.6.6 relativ 1e-12 * Depotwert (bis 1.6.5 fest 0,005 EUR; die Reste aus der Bisektion von
    // sell_count lagen bei rund 1e-9 des Depotwerts)
    for (int a : active) {
      if (!trades(a, t)) continue;   // seit 1.7.0: kauft am naechsten eigenen Handelstag
      const lgl c = simlev_r_and(simlev_r_and(r_bool(!cash_only[a]), r_gt(st[a].money, fl)),
                          r_or(r_bool(in[a].style != 1), r_gt(st[a].count, 0)));
      if (cond(c, C_REB_REST, t, a)) buy_with_fee(a, t, RS_REBAL);
    }
    total_report(t);
  }

  // seit 1.7.0: Rest eines Rebalancings an einem Nachholtag. Ein Asset, das am Rebalancing-Tag nicht handelte, verkauft
  // heute sein damals geplantes Verkaufsziel (Erloes nach Gebuehr, vor Steuer; Stueckzahl zum heutigen Kurs, die Steuer
  // im heutigen Tages-Batch); der Erloes nach Steuer geht an die offenen Ansprueche der Kaeufer (alle erfuellbar: jeder
  // seinen, der letzte den Rest; sonst anteilig), Kaeufer, die heute handeln, kaufen sofort. Ohne offene Ansprueche
  // entfaellt der Verkauf.
  bool day_pending(int64_t t) {
    if (!rp_on) return false;
    bool did = false;
    if (fees_on) fee_cur = fee_ptr(fee_order);
    const double fl = rest_floor(t);
    for (int a : active) {
      if (!(rp_sell[a] > 0) || !trades(a, t)) continue;
      const double tgt = rp_sell[a];
      rp_sell[a] = 0.0;
      slc_sum sc0 = 0.0;
      int last = -1;
      for (int b : active)
        if (rp_claim[b] > 0) {
          sc0 += rp_claim[b];
          last = b;
        }
      const double sc = sc0;
      if (last < 0 || !(st[a].count > 0) || !(tgt > fl) || (fee_cur != nullptr && fee_amount(*fee_cur, tgt) >= tgt))
        continue;
      double cnt = 0.0, fp = 0.0;
      sell_count(a, tgt, spread_sell(pxp[a][t - 1], in[a].spread), st[a].count, fractions != 0, RG_NONE, 0.0, 0.0, 0.0,
                 fee_cur, cnt, fp);
      if (!(cnt > 0)) continue;
      const double m0 = st[a].money;
      perform_sell(a, t, S_SELL_REBAL, in[a].spread, true, cnt, true, fp);
      double pool = simlev_max2(0.0, simlev_min2(st[a].money, st[a].money - m0));
      st[a].money = st[a].money - pool;
      if (pool >= ZAHL_MIN) detail(DT_REB_POOL_IN, t, a, {pool});
      const bool all = pool >= sc;
      const double pool0 = pool;
      for (int b : active) {
        if (!(rp_claim[b] > 0)) continue;
        const double c = rp_claim[b];
        const double alloc = b == last ? pool : simlev_min2(all ? c : pool0 * (c / sc), pool);
        rp_claim[b] = simlev_max2(0.0, c - alloc);
        if (!(alloc > 0)) continue;
        st[b].money = st[b].money + alloc;
        pool = pool - alloc;
        if (alloc >= ZAHL_MIN) detail(DT_REB_ALLOC, t, b, {alloc});
        if (rp_cash[b]) detail(DT_REB_CASH, t, b, {st[b].money});
        else if (trades(b, t)) perform_buy(b, t, S_BUY_REBAL, RS_REBAL);
      }
      did = true;
    }
    bool open = false;
    for (int a = 0; a < na; a++) open |= rp_sell[a] > 0;
    if (!open) {
      rp_on = true;
      rp_clear();
    }
    if (did) total_report(t);
    return did;
  }

  // seit 1.7.0: Plan der Verkaeufe eines Rebalancings fuer den Depotwert V nach Steuer. Je Asset der Ueberschuss
  // rb_e = Wert - w V = -differ TS + w (TS - V) (> 0 Verkaeufer, < 0 Kaeufer; ohne Steuer das Vorzeichen von -differ),
  // je Verkaeufer das Ziel rb_tgt (Erloes nach Gebuehr, vor Steuer) = rb_e - Geld, Stueckzahl rb_cnt und FIFO-Preis
  // rb_fp wie calculate_sell_count ohne Steuer; Rueckgabe dX = Steuer des Tages-Batches mit diesen Verkaeufen minus
  // die gebuchte, rb_dx je aktivem Asset die Aenderung seiner Steuer (auch fruehere Verkaeufe des Tages)
  double reb_plan(int64_t t, int k, double TS, double V, double fl) {
    const double dV = TS - V;
    bt_extra.clear();
    for (int i = 0; i < k; i++) {
      rb_cnt[i] = 0.0;
      rb_fp[i] = 0.0;
      rb_tgt[i] = 0.0;
      rb_e[i] = (-(rb_differ[i] * TS)) + (rb_targets[i] * dV);
      if (!(rb_e[i] > 0)) continue;
      const int a = active[i];
      const double tgt = rb_e[i] - simlev_max2(0.0, st[a].money);
      rb_tgt[i] = tgt;
      if (!trades(a, t)) continue;   // seit 1.7.0: verkauft erst am naechsten eigenen Handelstag (nicht im Tages-Batch)
      if (!(st[a].count > 0 && tgt > fl) || (fee_cur != nullptr && fee_amount(*fee_cur, tgt) >= tgt)) continue;
      const double tp = spread_sell(pxp[a][t - 1], in[a].spread);
      sell_count(a, tgt, tp, st[a].count, fractions != 0, RG_NONE, 0.0, 0.0, 0.0, fee_cur, rb_cnt[i], rb_fp[i]);
      const int regime = person ? in[a].regime : RG_NONE;
      if ((regime == RG_FUND || regime == RG_CG) && rb_cnt[i] > 0)
        bt_extra.push_back(BtSale{a, -1, sale_adj(a, t, rb_cnt[i], true, rb_fp[i])});
    }
    const BtEval e = bt_eval(&bt_extra, &bt_xa, false);
    for (int i = 0; i < k; i++) rb_dx[i] = bt_xa[active[i]] - bt_held(active[i]);
    return e.X - bt_X_held();
  }
  // seit 1.7.0: Depotwert V nach der Steuer des Rebalancings als Fixpunkt V = TS - dX(V); ohne Steuer V = TS. dX faellt
  // mit V (Steigung Steuersatz mal Gewinnanteil und Anteil der Verkaeufer, daher konvergiert die Iteration
  // V = TS - dX(V)). Bei ganzen Stuecken kann sie zwischen zwei Werten wechseln, dann gilt der zuletzt geplante.
  // Endet sie nicht in ENG_REB_IT_MAX Runden (hoher Steuersatz, Steigung nahe 1), wird V mit Bruchteilen direkt
  // geloest (bis zur Fehlerbehebung in 1.7.0 galt der letzte Plan, V blieb ueber dem Fixpunkt): dX ist dann
  // stueckweise linear (FIFO-Lots, Verlusttopf, Pauschbetrag, Gebuehr), also die Nullstelle von g(V) = V - (TS - dX(V))
  // auf der Geraden durch die letzten zwei Plaene (auf einem Stueck die Loesung), dann Probe TS - dX(V) == V. Liegt
  // die Loesung auf einem anderen Stueck, geht es von dort weiter, innerhalb der Schranken aus den bisherigen
  // Vorzeichen von g (sonst die Mitte). Die Puffer rb_* halten danach den Plan zu V.
  double reb_fixpoint(int64_t t, int k, double TS, double fl) {
    rb_tgt.assign((std::size_t) k, 0.0);
    rb_cnt.assign((std::size_t) k, 0.0);
    rb_fp.assign((std::size_t) k, 0.0);
    rb_dx.assign((std::size_t) k, 0.0);
    rb_h0.assign((std::size_t) k, 0.0);
    rb_e.assign((std::size_t) k, 0.0);
    for (int i = 0; i < k; i++) rb_h0[i] = bt_held(active[i]);
    double V = TS;
    double dX = reb_plan(t, k, TS, V, fl);
    if (!person) return V;
    double Vprev = SIMLEV_NA_REAL;
    for (int it = 0; it < ENG_REB_IT_MAX; it++) {
      const double Vn = TS - dX;
      if (Vn == V || Vn != Vn || Vn == Vprev) return V;
      Vprev = V;
      V = Vn;
      dX = reb_plan(t, k, TS, V, fl);
    }
    if (!fractions) return V;
    double Va = 0.0, ga = 0.0, lo = 0.0, hi = 0.0;
    bool has_lo = false, has_hi = false;
    for (int it = 0; it < ENG_REB_IT_MAX; it++) {
      const double Vn = TS - dX;
      if (Vn == V || Vn != Vn) break;
      const double g = V - Vn;
      if (g > 0) {
        if (!has_hi || V < hi) hi = V;
        has_hi = true;
      } else {
        if (!has_lo || V > lo) lo = V;
        has_lo = true;
      }
      double Vs = Vn;
      if (it > 0) {
        const double s = (g - ga) / (V - Va);
        if (s > 0) Vs = V - (g / s);
      }
      if ((has_lo && !(Vs > lo)) || (has_hi && !(Vs < hi))) Vs = has_lo && has_hi ? lo + ((hi - lo) / 2) : Vn;
      if (Vs == V || (has_lo && has_hi && !(Vs > lo && Vs < hi))) break;
      Va = V;
      ga = g;
      V = Vs;
      dX = reb_plan(t, k, TS, V, fl);
    }
    return V;
  }

  // .perform_gain_harvest
  double harvest_taxable(int a, double n_, double sell_price, int regime, double bonus, bool with_fee, int64_t t) {
    if (cond(r_le(n_, 0), C_HV_TAXN, t, a)) return 0.0;
    double p = sell_price;
    if (with_fee && fee_cur != nullptr) p = p - fee_amount(*fee_cur, n_ * sell_price) / n_;
    // seit 1.6.4 im Fonds-Regime FIFO-Preis und VP in einem Durchlauf (gleiche Werte)
    if (regime == RG_FUND) {
      double fp, vp;
      fifo_price_vp(a, n_, fp, vp);
      return (1 - bonus) * (((p - fp) * n_) - vp);
    }
    double g = (p - fifo_price(a, n_)) * n_;
    return (1 - bonus) * g;
  }
  // Ernteplan eines Assets mit Raum room (wie bis 1.6.6 je Asset): Stueckzahl n_, so dass der steuerpflichtige Gewinn nach
  // Gebuehr den Raum nicht uebersteigt; false: keine Ernte
  bool harvest_count(int a, int64_t t, double room, double& n_) {
    const int regime = in[a].regime;
    const double total = st[a].count;
    const double sp = spread_sell(pxp[a][t - 1], in[a].spread);
    const double bonus = regime == RG_FUND ? in[a].bonus : 0.0;
    if (cond(r_le(harvest_taxable(a, total, sp, regime, bonus, true, t), room), C_HV_ALL, t, a)) {
      n_ = total;
    } else {
      double lo = 0.0, hi = total;
      for (int i = 0; i < ENG_HV_IT_MAX; i++) {
        const double mid = (lo + hi) / 2;
        if (cond(r_gt(harvest_taxable(a, mid, sp, regime, bonus, true, t), room), C_HV_MID, t, a)) hi = mid;
        else lo = mid;
        if (cond(r_lt(hi - lo, total * ENG_HV_TOL_REL), C_HV_TOL, t, a)) break;
      }
      n_ = lo;
    }
    if (!fractions) n_ = std::floor(n_);
    const lgl l1 = r_le(n_, 0);
    return !cond(l1 == 1 ? 1 : r_or(l1, r_le(harvest_taxable(a, n_, sp, regime, bonus, true, t), 0)), C_HV_N, t, a);
  }
  // seit 1.7.0: Kosten einer Ernte von n Stueck (Wertverlust zum Kurs des Tages durch Verkauf und Rueckkauf: Spread und
  // Ordergebuehren beider Seiten; der Rueckkauf legt den Erloes nach Gebuehr an)
  double harvest_cost(int a, int64_t t, double n_) {
    const double mp = pxp[a][t - 1];
    const double sp = spread_sell(mp, in[a].spread), pb = spread_buy(mp, in[a].spread);
    double net = n_ * sp;
    if (fee_cur != nullptr) net = net - fee_amount(*fee_cur, n_ * sp);
    if (!(net > 0)) return n_ * mp;
    const double vol = fee_cur != nullptr ? fee_volume(*fee_cur, net, t, a) : net;
    return (n_ * mp) - ((vol / pb) * mp);
  }
  // .perform_gain_harvest, seit 1.7.0 fuer alle Assets eines Tages zusammen (Entscheidung ueber den Tages-Batch):
  // Raum = freier Sparer-Pauschbetrag (und mit loss_pot Verlusttopf) nach den Verkaeufen des Tages. Reicht er nicht
  // fuer alle, erhaelt jedes Asset den Anteil seines erntbaren Gewinns (bis 1.6.6 bekam das zuerst genannte den ganzen
  // Raum). Geerntet wird nur, wenn der Plan Pauschbetrag nutzt (gegen den uebrigen Batch; nur Verlusttopf spart keine
  // Steuer), und mit cost_check nur Assets, deren Ersparnis (Steuersatz mal ihr Anteil am genutzten Pauschbetrag)
  // Spread und Gebuehren uebersteigt; faellt ein Asset weg, plant der Rest neu. Am Tag der Liquidation spart die Ernte
  // nichts (alle Gewinne werden am selben Tag realisiert).
  void harvest_group(const std::vector<int>& cand, int64_t t) {
    std::vector<int> C;
    for (int a : cand)
      if (hv_kind(a) && !cond(r_le(st[a].count, 0), C_HV_TOTAL, t, a)) C.push_back(a);
    if (C.empty()) return;
    // seit 1.6.5: mit loss_pot = FALSE und Verlusttopf nicht ernten; der realisierte Gewinn ginge zuerst in den Topf
    // (Paragraph 20 Abs. 6 EStG), der Pauschbetrag bliebe ungenutzt
    if (!loss_pot && T.v[TT_LOSS_CG] > 0) return;
    const double room = (use_spb ? T.v[TT_SPB_REM] : 0.0) + (loss_pot ? T.v[TT_LOSS_CG] : 0.0);
    if (cond(r_le(room, ENG_HV_RAUM_MIN), C_HV_ROOM, t, C[0])) return;
    std::vector<int> E;
    std::vector<double> g;
    for (int a : C) {
      const int regime = in[a].regime;
      const double total = st[a].count;
      const double mp = pxp[a][t - 1];
      if (std::isnan(mp) || mp <= 0) continue;
      const double sp = spread_sell(mp, in[a].spread);
      const double bonus = regime == RG_FUND ? in[a].bonus : 0.0;
      const double first_lot = simlev_min2(total, simlev_max2(ENG_HV_LOT_MIN, total * ENG_HV_LOT_REL));
      if (cond(r_le(harvest_taxable(a, first_lot, sp, regime, bonus, false, t), 0), C_HV_FIRST, t, a)) continue;
      E.push_back(a);
      g.push_back(simlev_max2(0.0, harvest_taxable(a, total, sp, regime, bonus, true, t)));
    }
    std::vector<double> nn, rm;
    std::vector<int> P;
    const bool liq_day = (flags[t - 1] & F_LIQ) != 0;
    while (!E.empty()) {
      const double W = sl_r_sum((int64_t) g.size(), g.data(), 0);
      P.clear();
      nn.clear();
      rm.clear();
      bt_extra.clear();
      for (std::size_t i = 0; i < E.size(); i++) {
        const int a = E[i];
        const double ra = (E.size() == 1 || !(W > room)) ? room : room * (g[i] / W);
        double n_ = 0.0;
        if (!harvest_count(a, t, ra, n_)) continue;
        P.push_back(a);
        nn.push_back(n_);
        rm.push_back(ra);
        bt_extra.push_back(BtSale{a, -1, sale_adj(a, t, n_, false, 0.0)});
      }
      if (P.empty()) return;
      // Wirkung gegen den uebrigen Tages-Batch: genutzter Pauschbetrag mit und ohne die Ernte
      const BtEval e1 = bt_eval(&bt_extra, nullptr, false);
      const BtEval e0 = bt_eval(nullptr, nullptr, false);
      const double dspb = e1.spb_used - e0.spb_used;
      if (!(dspb > 0)) return;
      if (!hv_check) break;
      slc_sum Gs = 0.0;
      for (const BtSale& q : bt_extra) if (q.adj > 0) Gs += q.adj;
      const double G = Gs;
      std::vector<int> keep;
      std::vector<double> gk;
      for (std::size_t j = 0; j < P.size(); j++) {
        const double adj = bt_extra[j].adj;
        const double save = (liq_day || !(G > 0) || !(adj > 0)) ? 0.0 : (eff_rate * dspb) * (adj / G);
        if (save > harvest_cost(P[j], t, nn[j])) {
          keep.push_back(P[j]);
          for (std::size_t i = 0; i < E.size(); i++) if (E[i] == P[j]) gk.push_back(g[i]);
        }
      }
      if (keep.size() == P.size()) break;
      E.swap(keep);
      g.swap(gk);
      P.clear();
    }
    for (std::size_t j = 0; j < P.size(); j++) {
      const int a = P[j];
      const int regime = in[a].regime;
      const double sp = spread_sell(pxp[a][t - 1], in[a].spread);
      const double bonus = regime == RG_FUND ? in[a].bonus : 0.0;
      detail(DT_HARVEST, t, a, {det() ? harvest_taxable(a, nn[j], sp, regime, bonus, true, t) : 0.0, nn[j], rm[j]});
      perform_sell(a, t, S_SELL_HARVEST, in[a].spread, true, nn[j]);
      perform_buy(a, t, S_BUY_HARVEST, RS_HARVEST);
    }
  }
  bool hv_kind(int a) const { return in[a].regime == RG_FUND || in[a].regime == RG_CG; }
  void day_harvest(int64_t t) {
    if (fees_on) fee_cur = fee_ptr(fee_order);
    const int y = eng_year(day[t - 1]);
    std::vector<int> cand;
    for (int a : active) {
      if (hv_done[a] == y) continue;   // seit 1.7.0: Ernte dieses Jahres schon vorgezogen
      if (trades(a, t)) {
        cand.push_back(a);
      } else if (hv_kind(a) && st[a].count > 0) {
        // seit 1.7.0: Ernte am naechsten eigenen Handelstag, wenn er im selben Jahr vor dem 31.12. liegt
        hv_wait[a] = 1;
        hv_year[a] = y;
        kal_wait(t);
      }
    }
    harvest_group(cand, t);
    total_report(t);
  }
  bool day_pending_harvest(int64_t t) {
    std::vector<int> cand;
    for (int a : active) {
      if (!hv_wait[a] || !trades(a, t)) continue;
      hv_wait[a] = 0;
      int y, m, d;
      simlev_prepare::eng_civil(simlev_prepare::fl_day(day[t - 1]), y, m, d);
      if (y != hv_year[a] || m * 100 + d >= 1231) continue;
      cand.push_back(a);
    }
    if (cand.empty()) return false;
    if (fees_on) fee_cur = fee_ptr(fee_order);
    harvest_group(cand, t);
    total_report(t);
    return true;
  }
  // seit 1.7.0: Ernte vorziehen (Regel simlev_prepare::hv_pre_day, Tag F_HVPRE): Assets, die am Tag t ihren letzten
  // eigenen Handelstag vor dem Erntetermin haben und bis zum 30.12. nicht mehr handeln, ernten heute
  std::vector<int> hv_y, hv_m;
  bool hv_is_pre(int a, int64_t t) {
    if (hv_y.empty()) {
      hv_y.assign((std::size_t) n, 0);
      hv_m.assign((std::size_t) n, 0);
      for (int64_t i = 0; i < n; i++) {
        int y, m, d;
        simlev_prepare::eng_civil(simlev_prepare::fl_day(day[i]), y, m, d);
        hv_y[i] = y;
        hv_m[i] = m * 100 + d;
      }
    }
    auto own = [&](int64_t i) { return !(flags[i] & F_FILLED) && trades(a, i + 1); };
    // erster Tag des Jahres vor dem Termin (die Regel sucht ab dort)
    int64_t i0 = t - 1;
    while (i0 > 0 && hv_y[i0 - 1] == hv_y[t - 1]) i0--;
    return simlev_prepare::hv_pre_day(n, hv_y.data(), hv_m.data(), hv_md, i0, own) == t - 1;
  }
  bool day_pre_harvest(int64_t t) {
    std::vector<int> cand;
    const int y = eng_year(day[t - 1]);
    for (int a : active) {
      if (!hv_kind(a) || hv_done[a] == y || !hv_is_pre(a, t)) continue;
      hv_done[a] = y;
      if (st[a].count > 0) cand.push_back(a);
    }
    if (cand.empty()) return false;
    if (hp_n == 0) hp_first = t;
    hp_n++;
    if (fees_on) fee_cur = fee_ptr(fee_order);
    harvest_group(cand, t);
    total_report(t);
    return true;
  }

  // .sim_day_assess_vp mit .calculate_flat_rate
  void day_assess_vp(int64_t t) {
    if (person && !(liquidate && has(t, F_LIQ))) {
      for (int a = 0; a < na; a++) {
        if (!cond(simlev_r_and(r_bool(in[a].regime == RG_FUND), r_gt(st[a].count, 0)), C_AV_FUND, t, a)) continue;
        const double date_index = day[t - 1];
        const int yr = eng_year(date_index);
        const long soy = eng_days(yr, 1, 1), eoy = eng_days(yr, 12, 31);
        int64_t ysi = (int64_t) ((double) soy - day[0]) + 1;
        if (ysi < 1) ysi = 1;
        int64_t ri = ysi;
        while (ri < t && has(ri, F_FILLED)) ri++;
        if (has(ri, F_FILLED)) ri = ysi;
        const double ysp = pxp[a][ri - 1];
        const double raw = (in[a].base_rates ? in[a].base_rates[ri - 1] : 0.0) / 100;
        const double base_rate = simlev_max2(0.0, raw);
        double flat_rate = 0.0;
        if (!cond(r_le(base_rate, 0), C_FR_BASE, t, a)) {
          const double mp = pxp[a][t - 1];
          std::vector<Lot>& L = buys[a];
          Neumaier acc;
          for (int64_t i = front[a]; i <= (int64_t) L.size(); ++i) {
            Lot& b = L[i - 1];
            const double rem = b.remaining;
            if (rem <= 0) continue;
            const int buy_days = static_cast<int>(b.date);
            double vp = 0.0;
            if (buy_days <= eoy) {
              double mf = 1.0;
              if (buy_days >= soy) {
                int y, m, d;
                eng_civil(buy_days, y, m, d);
                mf = (12.0 - (m - 1)) / 12.0;
              }
              const double ref = rem * ysp;
              const double bw = (ref * base_rate) * 0.7;
              const double mw = rem * mp;
              const double growth = std::max(0.0, mw - ref);
              vp = std::max(0.0, std::min(bw, growth)) * mf;
            }
            acc.add(vp);
            b.vp = (b.has_vp ? b.vp : 0.0) + vp;
            b.has_vp = 1;
          }
          flat_rate = acc.value();
        }
        if (cond(r_gt(flat_rate, 0), C_AV_RATE, t, a)) {
          T.vp_pending.push_back(VPPend{a, flat_rate, in[a].bonus, day[t - 1]});
          detail(DT_VP_ASSESS, t, a, {flat_rate});
        }
      }
    }
    total_report(t);
  }

  // seit 1.6.5: jaehrliche Depotgebuehr am 31.12.: fixed + percent * Depotwert des Tages (Geld und
  // Bestaende zum Kurs), begrenzt auf min und max, im ersten (angebrochenen) Jahr anteilig nach Kalendertagen; ein
  // angebrochenes letztes Jahr wird am letzten Tag anteilig abgerechnet (last). Gezahlt wird zuerst aus den
  // Geldbestaenden (Reihenfolge wie pay_order), dann durch Verkauf wie eine Steuerzahlung (mit Ordergebuehr und Steuer
  // auf den Veraeusserungsgewinn; die Gebuehr selbst mindert keine Steuer, § 20 Abs. 9 EStG). Gezaehlt in fee_paid.
  void day_custody(int64_t t, bool last = false) {
    const int yr = eng_year(day[t - 1]);
    const double soy = (double) eng_days(yr, 1, 1), eoy = (double) eng_days(yr, 12, 31);
    const double from = std::max(soy, std::floor(day[0]));
    const double to = last ? std::floor(day[t - 1]) : eoy;   // letztes angebrochenes Jahr bis zum letzten Tag
    const double share = (to - from + 1.0) / (eoy - soy + 1.0);
    slc_sum vs = 0.0;
    for (int a = 0; a < na; a++) {
      const double w = st[a].count * pxp[a][t - 1];
      if (std::isfinite(w)) vs += w;
      if (std::isfinite(st[a].money)) vs += st[a].money;
    }
    const double V = vs;
    if (!(V > 0)) return;
    const double fee = fee_amount(fee_cust, V) * share;
    if (!(fee > 0)) return;
    fee_paid = fee_paid + fee;
    detail(DT_CUSTODY, t, -1, {fee, V, share});
    std::vector<int> others;
    std::vector<double> val;
    pay_order(-1, t, others, val);
    const std::vector<int> ord = pay_rank(val);
    double rest = fee;
    for (int i : ord) {
      if (!(rest > 0)) break;
      const int b = others[i];
      const double m = st[b].money;
      if (!(m > 0)) continue;
      const double u = simlev_min2(m, rest);
      st[b].money = m - u;
      rest = rest - u;
      if (u >= ZAHL_MIN) detail(DT_PAY_CASH, t, b, {u}, LBL_CUSTODY);
    }
    for (int i : ord) {
      if (!(rest > ENG_DEPOT_REST_TOL)) break;
      const int b = others[i];
      if (st[b].count > 0) rest = pay_one(b, rest, t, LBL_CUSTODY, nullptr);
    }
    if (rest > ENG_DEPOT_REST_TOL) {
      const int b0 = others[ord[0]];
      st[b0].money = st[b0].money - rest;
      warn(EV_TAX_UNPAID, 0, t, b0, fee, rest, LBL_CUSTODY);
    }
    total_report(t);
  }

  // seit 1.7.0: Zinsen aus cash_rate als Kapitalertrag (Paragraph 20 Abs. 1 Nr. 7 EStG) im Tages-Batch des Tages t
  // (31.12. bzw. letzter Tag): Verlusttopf und Sparer-Pauschbetrag wie bei Verkaeufen, Steuer anteilig; jedes Asset
  // zahlt die Steuer auf die Zinsen seines Geldes (wie eine Steuerzahlung: Geld, sonst Verkauf). Nur positive Zinsen auf
  // Guthaben (negative Zinsen und Zinsen auf ein negatives Geld mindern den Kapitalertrag nicht)
  bool book_interest(int64_t t) {
    bool did = false;
    for (int a = 0; a < na; a++) {
      const double z = cash_int[a];
      cash_int[a] = slc_sum(0.0);
      if (!(z > 0)) continue;
      double own = 0.0, sale_tax = 0.0;
      bt_add(a, z, own, sale_tax, true);
      did = true;
      if (own > 0) pay_tax(a, own, t, LBL_ZINS);
      else if (own < 0) st[a].money = st[a].money - own;
    }
    if (did) total_report(t);
    return did;
  }

  void day_liquidate(int64_t t) {
    for (int a = 0; a < na; a++) {
      if (cond(r_gt(st[a].count, 0), C_LIQ_COUNT, t, a)) {
        perform_sell(a, t, S_SELL_LIQ, in[a].spread);
        if (cond(r_gt(st[a].count, 0), C_LIQ_LEFT, t, a)) warn(EV_LIQ_FEE, 0, t, a, st[a].worth);
      }
    }
    total_report(t);
  }

  // ── Tagesschleife (.sim_run_days) ──
  void run_days() {
    int64_t prev_end = 0, last_slow = 0;
    active.clear();
    for (int64_t t = 1; t <= n; t++) {
      const uint32_t f = flags[t - 1];
      if (!(f & (F_SLOW | F_YEAR))) continue;   // kein Einzeltag
      bt_open = false;                          // seit 1.7.0: Tages-Batch der Verkaeufe je Tag
      last_slow = t;
      if (t > prev_end + 1) batch_market_update(prev_end + 1, t - 1);
      accrue(t);   // seit 1.7.0: Geldzins des Tages (ohne cash_rate nichts)
      if (f & F_YEAR) year_change(T, st, eng_year(day[t - 1]), tariff_on != 0, t);
      if (f & F_SLOWNA) throw NAError(C_SLOW_NA, t, -1);
      if (!(f & F_SLOW)) {
        market_update(t);
        prev_end = t;
        continue;
      }
      if ((f & F_ACTIVE) || active.empty()) {
        active.clear();
        for (int a = 0; a < na; a++)
          if (in[a].start_idx <= t) active.push_back(a);
      }
      if (fees_on) fee_cur = fee_ptr(fee_order);
      bool fast = true, dca_done = false;
      if (person && (f & F_VPSETTLE) && (!T.vp_pending.empty() || !T.p23_due.empty() || gp_pending())) {
        // seit 1.6.5: an einem Abrechnungstag mit Sparplantermin geht die Sparrate vor den
        // Steuerzahlungen ein (bis 1.6.4 danach; die Steuer verkaufte dann Anteile, obwohl am selben Tag Geld kam)
        if (f & F_DCA) {
          day_dca(t);
          dca_done = true;
        }
        if (!T.vp_pending.empty()) settle_vp(t, nullptr);
        if (!T.p23_due.empty()) settle_p23(t);
        if (gp_pending()) settle_gp(t);
        total_report(t);
        fast = false;
      }
      bool rebal = (f & F_REBAL) != 0, trade = (f & F_TRADE) != 0;
      if (f & F_ACTIVE) {
        if (day_activate(t)) {
          rebal = true;
          trade = false;
        }
        fast = false;
      }
      if (f & F_SPLIT) {
        day_split(t);
        fast = false;
      }
      if ((f & F_DCA) && !dca_done) {
        day_dca(t);
        fast = false;
      }
      // seit 1.7.0: Rest eines Rebalancings, dessen Assets erst heute handeln (ein neues Rebalancing ersetzt ihn)
      if ((f & F_PEND) && !rebal) {
        if (day_pending(t)) fast = false;
      }
      if (trade) {
        if (day_trade(t)) fast = false;
      }
      if (rebal) {
        day_rebalance(t);
        fast = false;
      }
      if (f & F_HARVEST) {
        day_harvest(t);
        fast = false;
      }
      if (f & F_PEND) {   // seit 1.7.0: Ernte eines Assets, das am Erntetag nicht handelte
        if (day_pending_harvest(t)) fast = false;
      }
      if (f & F_HVPRE) {   // seit 1.7.0: vorgezogene Ernte (bis zum 30.12. kein eigener Handelstag)
        if (day_pre_harvest(t)) fast = false;
      }
      if ((f & F_TAXES) && int_on) {   // seit 1.7.0: Zinsen des Jahres als Kapitalertrag (31.12.)
        if (book_interest(t)) fast = false;
      }
      if (f & F_TAXES) {
        day_assess_vp(t);
        if (fee_cust.on) day_custody(t);   // seit 1.6.5
        fast = false;
      }
      if (f & F_LIQ) {
        day_liquidate(t);
        fast = false;
      }
      if (fast) market_update(t);
      prev_end = t;
    }
    if (prev_end < n) batch_market_update(prev_end + 1, n);
    // seit 1.7.0: Zinsen des letzten (angebrochenen) Jahres am letzten Tag; war er kein Einzeltag, beginnt dort ein neuer
    // Tages-Batch
    // (der neue Tages-Batch gilt auch ohne Geldzins: sonst liefe ein Verkauf fuer die Depotgebuehr unten in den Batch des
    // letzten Einzeltags)
    if (n >= 1 && last_slow != n) bt_open = false;
    if (int_on && n >= 1) book_interest(n);
    // seit 1.6.5: Depotgebuehr des angebrochenen letzten Jahres am letzten Tag (endet der Zeitraum am
    // 31.12., ist sie dort schon abgerechnet)
    if (fee_cust.on && n >= 1 && std::floor(day[n - 1]) != (double) eng_days(eng_year(day[n - 1]), 12, 31)) day_custody(n, true);
  }

  // ── Abschluss des letzten Jahres (.sim_close_years) ──
  void close_years() {
    if (!person) return;
    bt_open = false;   // seit 1.7.0: neuer Tages-Batch fuer die Zahlungen des Abschlusses
    const int next_year = stopp_year + 1;
    if (!T.vp_pending.empty()) {
      const int vp_year = eng_year(T.vp_pending[0].assessment_date);
      std::vector<double> prepaid;
      bool has_prepaid = false;
      if ((int) T.v[TT_CURRENT_YEAR] <= vp_year) {
        // Probelauf: Jahreswechsel ohne Tarif auf Kopien, Warnungen verworfen; nur die Toepfe zaehlen
        Totals dry = T;
        std::vector<Status> dry_st = st;
        quiet = true;
        year_change(dry, dry_st, next_year, false, n);
        quiet = false;
        const std::vector<VPPend> pend = T.vp_pending;
        const std::vector<TaxRes> res = vp_taxes(dry, pend, n);
        for (std::size_t j = 0; j < pend.size(); j++) prepaid.push_back(res[j].tax);
        // seit 1.7.0: Vorauszahlungen gemeinsam (pay_group: mehrere Zwangsverkaeufe im Tages-Batch)
        std::vector<PayReq> R;
        for (std::size_t j = 0; j < pend.size(); j++)
          if (cond(r_gt(prepaid[j], 0), C_CY_PREPAID, n, pend[j].asset)) R.push_back(PayReq{pend[j].asset, prepaid[j], LBL_VP, nullptr});
        pay_group(R, n);
        year_change(T, st, next_year, tariff_on != 0, n);
        has_prepaid = true;
      }
      settle_vp(n, has_prepaid ? &prepaid : nullptr);
    }
    year_change(T, st, next_year, tariff_on != 0, n);
    if (tariff_on) {
      const int y_last = (int) T.v[TT_CURRENT_YEAR];
      if (tariff.use_gp && y_last > stopp_year && cond(r_gt(T.v[TT_CGT_BASE], 0), C_CY_GP, n, -1)) {
        const double D = tariff_close(y_last, 0.0, T.v[TT_CGT_BASE], eff_rate, n);
        tariff_book(T, D, n);
      }
    }
    if (!T.p23_due.empty()) settle_p23(n);
    if (tariff_on && gp_pending()) settle_gp(n);
    total_report(n);
  }
};

}  // namespace simlev_engine

#endif
