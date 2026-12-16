// core/slk_ent_withdrawal.h
// Entnahme-Simulationen (Decumulation) fuer SimLev, reine Rechnung ohne R, Python und Julia
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft den Kern ueber die
// .Call-Huelle in r/src/b_ent.cpp auf (sie wandelt nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_ent.cpp).
// Kanonisch in core/; R und Python bauen aus
// Byte-fuer-Byte-Kopien in r/src/ bzw. python/src/core/ (core/sync.py
// --write/--check); Aenderungen nur in core/ vornehmen und danach kopieren.
// Die Python-Huelle (simlev/_ent_withdrawal_core.py) ruft nur diesen Kern (einen reinen
// Python-Kern als Rueckfall gibt es seit 1.0.0 nicht mehr).
// Julia ruft den Kern ueber die C-ABI-Huelle core/cabi_*.cpp auf (simlev_c_wd_simulate;
// ccall aus julia/src/withdrawal_core.jl) und baut aus der Byte-fuer-Byte-Kopie in julia/deps/core/
// (libslc, julia/deps/build.jl); der fruehere Julia-Port ist entfallen.
//
// Aufbau wie alle C++-Kerne (slk_iho_core.h): statische Funktionen ueber den Sichten
// simlev_host::NumVec/IntVec/NumMat und den Host-Makros SIMLEV_* (Fehler, NA,
// Anlegen der Ergebnisse), die die einbindende Huelle festlegt (R: simlev_capi.h,
// Python: _ext_common.h, Julia: cabi_*.cpp). Die Rechnung ist Zeile fuer Zeile die fruehere aus
// der damaligen R-Huelle withdrawal_core.cpp; fuer R setzen die Makros genau die frueheren Aufrufe ein, der
// Compiler erzeugt daher denselben Maschinencode wie vor der Teilung (geprueft per
// Disassemblierung).
//
// Bewusst getrennt von simulation(): Die Entnahmephase rechnet auf
// Periodenrenditen (historische Kohorten, Bootstrap-Pfade oder gespeicherte
// Ergebnisse von simulation()/bootstrap_study()).
//
// Enthaelt
//   * rule_amount  : Zustandsautomat aller Entnahmeregeln
//   * .wd_simulate : schneller Monte-Carlo-/Kohorten-Kern ueber viele Pfade
//                    mit vereinfachter deutscher Besteuerung
//   * Auswertung je Pfad (seit 1.5.0; bis 1.4.3 in den Sprachen): wd_metrics (Mittel, Minimum,
//                    Drawdown, Sicherheitsaequivalent und Summe der Entnahmen), wd_pwr (Perfect Withdrawal
//                    Rate mit den Pruefungen von withdrawal_perfect_rate()), wd_tariff_compact (Jahreszeilen des
//                    Tarifwegs)
//
// Zeitkonvention (Guyton & Klinger 2006, Suarez et al. 2015): Die Jahresentnahme
// wird zu Beginn eines Planjahres festgelegt; mit Periodenschritten (Monat,
// Quartal) wird sie gleichmaessig zu Periodenbeginn (oder -ende) ausgezahlt.
//
// Regeln (Parameter dezimal; die R-Schicht rechnet die Prozent-Konvention um):
//   1 constant        Bengen (1994) / Trinity: W1 = rate * P1, danach W * Inflation
//   2 percent         W = rate * P
//   3 vanguard        Vanguard Dynamic Spending: rate * P, real begrenzt auf
//                     [-floor, +ceiling] ggue. Vorjahr (Standard -2,5 % / +5 %)
//   4 guyton_klinger  Guyton & Klinger (2006): Entnahme- (Withdrawal), Kapitalerhalt- (Capital-Preservation)
//                     und Wohlstandsregel (Prosperity Rule)
//   5 floor_ceiling   Bengen (2001): rate * P in [W1_real*(1-floor), W1_real*(1+ceiling)]
//   6 clyatt          Clyatt 95 %: max(rate * P, 0.95 * W_vorjahr)
//   7 ratchet         Kitces: konstant real, +raise wenn P_real > thr * P1_real,
//                     hoechstens alle gap Jahre
//   8 endowment       Yale/Tobin: lambda * W_vj * Infl + (1 - lambda) * rate * P
//   9 one_over_n      P / Restjahre
//  10 vpw             Bogleheads VPW: P * PMT(r, max_age - age)
//  11 abw             Amortisation: PMT(r_real, Restjahre, P_real - FV_disk)
//  12 cape            (a + b / CAPE) * P
//  13 sensible        Basis (rate * P1 real) + e * realer Vorjahresgewinn
//  14 hebeler         Autopilot II: lambda * W_vj * Infl + (1 - lambda) * PMT(r, Restjahre) * P
//
// Tarifweg (tax_profile(income = income_tariff())): Veranlagung je Planjahr und Pfad mit
// slk_sim_tariff.h wie der Jahresabschluss von simulation() (.tariff_close): K = mit Abgeltungsteuer
// belastete Bemessungsgrundlage des Planjahres (nach Teilfreistellung, Verlusttopf und Pauschbetrag; die VP
// zaehlt im Jahr ihres Zuflusses), zvE je Planjahr nominal wie angegeben. Der Saldo wird mit der ersten
// Entnahme des Folgejahres gezahlt bzw. mindert sie (wie vp_due); am Pfadende sofort (wie simulation()).

#ifndef SLK_ENT_WITHDRAWAL_H
#define SLK_ENT_WITHDRAWAL_H

// Gleitkomma wie im Pilot (slk_iho_core.h): Abbruch bei -ffast-math; kein
// Zusammenziehen von a * b + c zu fma. Das Pragma steht nur dort, wo der Compiler
// fma ueberhaupt erzeugen kann (__FP_FAST_FMA, etwa aarch64 oder -mfma): auf
// x86-64 ohne FMA ist -ffp-contract=off wirkungslos, das GCC-Pragma optimize
// veraendert dort aber die Codeerzeugung der ganzen Datei (geprueft), und R soll
// denselben Maschinencode wie vor der Teilung ausfuehren. Python baut immer mit
// -ffp-contract=off (setup.py) und setzt SIMLEV_FP_CONTRACT_BY_FLAG; Julia ebenso
// (julia/deps/build.jl, C-ABI-Huelle in libslc).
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
#if !defined(SIMLEV_NA) || !defined(SIMLEV_FAIL) || !defined(SIMLEV_NUM)
#error "Vor diesem Kern den Host einbinden: R simlev_capi.h, Python _ext_common.h (siehe slk_iho_core.h)."
#endif

#include <cmath>
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <limits>
#include <vector>

#include "slc_gel_rbase.h"

#include "slc_gnu_rbase.h"

#include "slk_gnu_la.h"
#include "slk_sim_tariff.h"
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto WD_PMT_REIHE = 1e-4;
static constexpr auto WD_SELL_TOL = 1e-12;
static constexpr auto WD_ZAHLUNG_REL = 1e-8;
static constexpr auto WD_VP_ANTEIL = 0.7;
static constexpr auto WD_PWR_MED_MIN = 0.5;
static constexpr auto WD_REST_REL = 1e-12;


namespace simlev {

// Laengen und Bereiche der Kerne dieser Datei (Meldungen wie die Pruefhilfen, slc_gkx_internal.h): ist == soll
// bzw. ist >= soll; wd_prod_ bildet a b ohne Ueberlauf (negativer Faktor oder Ueberlauf: Fehler); wd_bereich_ meldet
// einen Wert ausserhalb seines Bereichs (Text der Grenzen in bereich)
static inline void wd_len_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist != soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt %lld Werte", fn, feld, (long long) ist, (long long) soll);
}
static inline void wd_cap_(const char* fn, const char* feld, int64_t ist, int64_t soll) {
  if (ist < soll)
    SIMLEV_FAIL("interner Fehler: %s: %s hat %lld statt mindestens %lld Werte", fn, feld, (long long) ist,
                (long long) soll);
}
static inline int64_t wd_prod_(const char* fn, const char* feld, int64_t a, int64_t b) {
  int64_t p = 0;
  if (a < 0 || b < 0 || __builtin_mul_overflow(a, b, &p))
    SIMLEV_FAIL("interner Fehler: %s: Laenge von %s nicht darstellbar (%lld x %lld)", fn, feld, (long long) a,
                (long long) b);
  return p;
}
static inline void wd_bereich_(const char* fn, const char* arg, double wert, bool innen, const char* bereich) {
  if (!innen) SIMLEV_FAIL("interner Fehler: %s: %s = %.17g außerhalb %s", fn, arg, wert, bereich);
}

// Parameter-Slots (siehe R: .wd_param_vector)
// Restjahre kommen aus der Zahl der Planjahre (years_rem), nicht aus der Regel.
enum { P_RATE = 0, P_CEIL, P_FLOOR, P_CUT, P_RAISE, P_CPR_YEARS, P_INFL_CAP, P_SMOOTH,
       P_EXP_RET, P_CAPE_A, P_CAPE_B, P_RATCH_THR, P_RATCH_GAP, P_EXTRA,
       P_MIN_REAL, P_MAX_REAL, P_AGE, P_MAX_AGE, P_FV, P_FLOOR95, P_SKIP_NEG, P_MAX_RATE,
       P_N };
// Zustands-Slots
// (bis 1.6.3 dazu S_CPI1 = cpi_rel im ersten Planjahr; der erste Aufruf kommt stets mit cpi_rel = 1.0, darum entfallen
// die Teilungen dadurch; x / 1.0 und max(1.0, 1e-12) sind exakt)
enum { S_T = 0, S_WPREV, S_W1, S_P1, S_WR0, S_LAST_RATCH, S_PREAL_AFTER, S_N };

static inline double pmt_due(double r, double n) {          // Annuitaet (vorschuessig) je 1 Kapital
  if (n <= 1.0) return 1.0;
  // seit 1.6.4 nur r = +-0 exakt 1/n; bis dahin auch 0 < |r| < 1e-12 (Fehler bis 5e-10 relativ)
  if (r == 0.0) return 1.0 / n;
  // seit 1.6.4 fuer |r| < 1e-4 ohne Ausloeschung: 1 - (1 + r)^-n = -expm1(-n log1p(r))
  // (bis 1.6.3 bis zu 1e-5 relativer Fehler nahe 0); sonst wie bisher (bitgleich fuer uebliche Renditen)
  if (std::fabs(r) < WD_PMT_REIHE) return r / ((-sl_expm1(-n * sl_log1p(r))) * (1.0 + r));
  return r / ((1.0 - sl_pow(1.0 + r, -n)) * (1.0 + r));
}

// Kern der Regelberechnung. P: Depotwert vor der Entnahme (nominal),
// infl_prev: Brutto-Inflation seit der letzten Festlegung, cpi_rel: CPI_t / CPI_0,
// r_prev: Depotrendite des Vorjahres (netto, z. B. -0.12), years_rem: Restjahre
// inkl. aktuellem Jahr. Rueckgabe: nominaler Jahresbetrag; st wird fortgeschrieben.
static double rule_amount(int rule, const double* rp, double* st, double P, double infl_prev,
                          double cpi_rel, double r_prev, double cape, double years_rem) {
  st[S_T] += 1.0;
  const double t = st[S_T];
  const double rate = rp[P_RATE];
  double W = 0.0;
  if (P < 0) P = 0;
  const bool first = (t <= 1.0);
  if (first) { st[S_P1] = P; st[S_LAST_RATCH] = 1.0; }
  const double W1_real = st[S_W1];

  switch (rule) {
  case 1: W = first ? rate * P : st[S_WPREV] * infl_prev; break;
  case 2: W = rate * P; break;
  case 3: {
    if (first) { W = rate * P; break; }
    double base = st[S_WPREV] * infl_prev, target = rate * P;
    W = std::min(std::max(target, base * (1.0 - rp[P_FLOOR])), base * (1.0 + rp[P_CEIL]));
    break; }
  case 4: {
    if (first) { W = rate * P; break; }
    W = st[S_WPREV];
    double inc = std::min(infl_prev, 1.0 + rp[P_INFL_CAP]);
    double cand = W * inc;
    bool skip = rp[P_SKIP_NEG] > 0.5 && r_prev < 0.0 && (P <= 0 || cand / P > st[S_WR0]);
    if (!skip) W = cand;
    double wr = P > 0 ? W / P : std::numeric_limits<double>::infinity();
    if (wr > st[S_WR0] * (1.0 + rp[P_CEIL]) && years_rem > rp[P_CPR_YEARS]) W *= (1.0 - rp[P_CUT]);
    else if (wr < st[S_WR0] * (1.0 - rp[P_FLOOR])) W *= (1.0 + rp[P_RAISE]);
    break; }
  case 5: {
    if (first) { W = rate * P; break; }
    W = std::min(std::max(rate * P, (1.0 - rp[P_FLOOR]) * W1_real * cpi_rel), (1.0 + rp[P_CEIL]) * W1_real * cpi_rel);
    break; }
  case 6: W = first ? rate * P : std::max(rate * P, rp[P_FLOOR95] * st[S_WPREV]); break;
  case 7: {
    if (first) { W = rate * P; break; }
    W = st[S_WPREV] * infl_prev;
    double p_real = P / cpi_rel, p1_real = st[S_P1];
    if (p_real > rp[P_RATCH_THR] * p1_real && t - st[S_LAST_RATCH] >= rp[P_RATCH_GAP]) {
      W *= (1.0 + rp[P_RAISE]); st[S_LAST_RATCH] = t;
    }
    break; }
  case 8: W = first ? rate * P : rp[P_SMOOTH] * st[S_WPREV] * infl_prev + (1.0 - rp[P_SMOOTH]) * rate * P; break;
  case 9: W = P / std::max(1.0, years_rem); break;
  case 10: {
    double n = rp[P_MAX_AGE] - (rp[P_AGE] + t - 1.0);
    double pct = (n <= 1.0) ? 1.0 : std::min(pmt_due(rp[P_EXP_RET], n), rp[P_MAX_RATE]);
    W = pct * P; break; }
  case 11: {
    double r = rp[P_EXP_RET], n = std::max(1.0, years_rem);
    double p_real = P / cpi_rel, fv_disc = rp[P_FV] / sl_pow(1.0 + r, n);
    W = std::max(0.0, (p_real - fv_disc) * pmt_due(r, n)) * cpi_rel; break; }
  case 12: W = (rp[P_CAPE_A] + (cape > 0 ? rp[P_CAPE_B] / cape : 0.0)) * P; break;
  case 13: {
    double base = first ? rate * P : W1_real * cpi_rel;
    double gain = first ? 0.0 : std::max(0.0, P / cpi_rel - st[S_PREAL_AFTER]);
    W = base + rp[P_EXTRA] * gain * cpi_rel; break; }
  case 14: {
    double n = std::max(1.0, years_rem);
    double pm = pmt_due(rp[P_EXP_RET], n) * P;
    W = first ? pm : rp[P_SMOOTH] * st[S_WPREV] * infl_prev + (1.0 - rp[P_SMOOTH]) * pm;
    // seit 1.7.0: im letzten Planjahr hoechstens das Depot (die Annuitaet verzehrt es dort ganz; die geglaettete
    // Vorjahresentnahme laege sonst darueber und zaehlte als Fehlschlag)
    if (years_rem <= 1.0 && W > P) W = P;
    break; }
  default: SIMLEV_FAIL("Unbekannte Entnahmeregel %d", rule);
  }
  // Reale Unter-/Obergrenze (absolute Betraege in Startkaufkraft)
  if (rp[P_MIN_REAL] > 0) W = std::max(W, rp[P_MIN_REAL] * cpi_rel);
  if (std::isfinite(rp[P_MAX_REAL])) W = std::min(W, rp[P_MAX_REAL] * cpi_rel);
  if (!std::isfinite(W) || W < 0) W = 0.0;
  if (first) { st[S_W1] = W; st[S_WR0] = P > 0 ? W / P : 0.0; }
  st[S_WPREV] = W;
  st[S_PREAL_AFTER] = std::max(0.0, P - W) / cpi_rel;
  return W;
}

// ---------------------------------------------------------------------------
// Vereinfachte Steuer (ein Fondsbestand, Durchschnittskosten = FIFO bei einer
// Einmalanlage): Verkaufsbetrag G so, dass netto X uebrig bleibt. Mit den Lots
// einer Ansparphase (FifoLots, unten) wird stattdessen nach FIFO verkauft.
// ---------------------------------------------------------------------------
struct TaxState { double loss, spb; };

// Steuer auf einen Verkaufserloes-Gewinn 'gain' (vor Teilfreistellung); mutiert Toepfe. Tarifweg: kacc
// sammelt die belastete Bemessungsgrundlage K des Jahres (nullptr ohne Tarifweg).
static double tax_on_gain(double gain, double tfs, double rate, TaxState& ts, double* kacc = nullptr) {
  double taxable = gain * (1.0 - tfs);
  if (taxable <= 0) { ts.loss += -taxable; return 0.0; }
  double use = std::min(ts.loss, taxable); ts.loss -= use; taxable -= use;
  use = std::min(ts.spb, taxable); ts.spb -= use; taxable -= use;
  if (kacc) *kacc += taxable;
  return taxable * rate;
}

// Brutto-Verkauf G fuer Netto-Ziel X (geschlossene Form, stueckweise linear)
static double gross_for_net(double X, double V, double basis, double tfs, double rate, double cost,
                            const TaxState& ts, bool tax_on) {
  double keep = 1.0 - cost;
  if (X <= 0) return 0.0;
  if (!tax_on || V <= 0) return X / keep;
  double g = keep - basis / V;                 // Gewinnanteil je Euro Verkauf (nach Kosten)
  if (g <= 0) return X / keep;
  double a = g * (1.0 - tfs), A = ts.loss + ts.spb;
  if ((X / keep) * a <= A) return X / keep;
  return (X - A * rate) / (keep - a * rate);
}

// ---------------------------------------------------------------------------
// FIFO-Bestand aus den offenen Lots der Ansparphase (simulation()$open_lots).
// Einheit = Depotanteil mit Wert 1 EUR zu Beginn (wie n im Kern); Lot j hat
// n0[j] Einheiten, Anschaffungskosten bu[j] und anzurechnende Vorabpauschale
// vpu[j] je Einheit. Gruppen = Assets (je Gruppe FIFO-Reihenfolge) plus ggf.
// eine Cash-Gruppe (Basis = Betrag). Alle Gruppen haben in der Entnahmephase
// dieselbe Rendite; Verkaeufe nehmen jeder Gruppe ihren Wertanteil w[g]
// (konstant), innerhalb der Gruppe nach FIFO. Neue Vorabpauschalen sind je
// Einheit fuer alle Lots gleich (alle ganzjaehrig gehalten) und stehen in
// vp_acc. Zustand je Pfad: FIFO-Zeiger und Rest des vordersten Lots je Gruppe.
// ---------------------------------------------------------------------------
struct FifoLots {
  int ng = 0;
  std::vector<double> n0, bu, vpu, w;
  std::vector<int> gs, ge;              // Gruppenbereiche [gs, ge)
  std::vector<int> ptr; std::vector<double> nf;
  double vp_acc = 0.0;
  void reset() {
    for (int g = 0; g < ng; g++) { ptr[g] = gs[g]; nf[g] = n0[gs[g]]; }
    vp_acc = 0.0;
  }
  // Verkauf fuer Netto-Ziel X bei Anteilswert u: Gewinn je Lot (Erloes x (1 - cost) minus
  // Anschaffungskosten minus VP-Anrechnung) wird ueber alle verkauften Lots summiert und wie im
  // Durchschnittsmodell versteuert (Teilfreistellung, Topf, Pauschbetrag, Satz).
  // Rueckgabe: Brutto-Verkauf G; gain = Summe der Gewinne; all = Bestand aufgebraucht.
  double sell(double X, double u, double keep, double tfs, double rate, const TaxState& ts,
              double& gain, bool& all) {
    const double A = ts.loss + ts.spb, c1 = 1.0 - tfs;
    slc_sum Gd = 0.0, C = 0.0; all = false;
    while (true) {
      double L = std::numeric_limits<double>::infinity(); slc_sum s = 0.0; bool any = false, done = false;
      for (int g = 0; g < ng; g++) {
        if (w[g] == 0.0) continue;
        if (ptr[g] >= ge[g]) { done = true; break; }
        const int j = ptr[g];
        const double val = nf[g] * u, len = val / w[g];
        if (len < L) L = len;
        s += w[g] * (keep - (bu[j] + vpu[j] + vp_acc) * nf[g] / val);
        any = true;
      }
      if (done || !any || !std::isfinite(L)) {                         // Bestand aufgebraucht: Reste mitverkaufen
        all = true;
        for (int g = 0; g < ng; g++) {
          for (int j = ptr[g]; j < ge[g]; j++) {
            const double nn = (j == ptr[g]) ? nf[g] : n0[j];
            C += keep * nn * u - (bu[j] + vpu[j] + vp_acc) * nn; Gd += nn * u;
          }
          ptr[g] = ge[g]; nf[g] = 0.0;
        }
        break;
      }
      // Netto nach t weiteren Euro Brutto: keep (Gd + t) - rate max(0, c1 (C + s t) - A); monoton steigend
      const double T0 = c1 * C - A, k = c1 * s;
      auto net = [&](double t) { double tx = T0 + k * t; return keep * (Gd + t) - (tx > 0 ? rate * tx : 0.0); };
      double t = L;
      if (net(L) >= X) {
        double tk = (k != 0.0) ? -T0 / k : -1.0;
        double cuts[3] = {0.0, (tk > 0.0 && tk < L) ? tk : L, L};
        t = L;
        for (int q = 0; q < 2; q++) {
          double a = cuts[q], b = cuts[q + 1];
          if (b <= a && q > 0) continue;
          bool taxed = T0 + k * 0.5 * (a + b) > 0.0;
          double r = taxed ? (X - keep * Gd + rate * T0) / (keep - rate * k) : (X - keep * Gd) / keep;
          if (r <= b * (1.0 + WD_SELL_TOL) + WD_SELL_TOL) { t = std::min(std::max(r, a), b); break; }
        }
      }
      // t Euro Brutto verkaufen: je Gruppe w[g] t, aus dem vordersten Lot
      for (int g = 0; g < ng; g++) {
        if (w[g] == 0.0) continue;
        const int j = ptr[g];
        const double val = nf[g] * u, part = w[g] * t;
        const double cost_u = bu[j] + vpu[j] + vp_acc;
        if (std::fabs(part) >= std::fabs(val) * (1.0 - WD_SELL_TOL)) {       // Lot ganz verkauft
          C += keep * val - cost_u * nf[g];
          ptr[g]++; nf[g] = ptr[g] < ge[g] ? n0[ptr[g]] : 0.0;
        } else {
          const double du = part / u;
          C += keep * part - cost_u * du;
          nf[g] -= du;
        }
      }
      Gd += t;
      if (t < L) break;
    }
    gain = C;
    return Gd;
  }
};

// Schneller Entnahme-Kern (.wd_simulate)
// Ueber den Host: SIMLEV_FAIL meldet Fehler, SIMLEV_NA liefert NA; SIMLEV_MATRIX(nr, nc)
// und SIMLEV_NUM(n) legen die Ergebnisfelder an (mit 0 gefuellt, in derselben Reihenfolge
// wie frueher), SIMLEV_LIST gibt die benannte Ergebnisliste zurueck (in R die frueheren
// Aufrufe new_mat, new_num, named_list). Perioden np (Zeilen von R) und Planjahre ny als int64_t, Pfade (Spalten)
// als int; die Jahreszeilen des Tarifwegs haben (ny + 1) Pfade Spalten (hoechstens 2^31 - 1, geprueft vor der Arbeit),
// die Zahl der Lots ist eine kleine Anzahl (int, geprueft).
static auto wd_simulate(simlev_host::NumMat R, simlev_host::NumMat INF, simlev_host::NumMat CAPE, simlev_host::NumMat BASE,
                        int ppy, int rule, simlev_host::NumVec rp, bool start_timing,
                        double start_value, simlev_host::NumVec income_real,
                        bool tax_on, double tax_rate, double tfs, double spb_annual, bool vp_on,
                        double cost, double basis_ratio, double loss0, bool keep,
                        simlev_host::NumVec lot_n, simlev_host::NumVec lot_basis,
                        simlev_host::NumVec lot_vp, simlev_host::IntVec lot_group,
                        double spb_first, bool horizon_end,
                        simlev_host::NumVec tariff_par, simlev_host::NumVec zve) {
  const int64_t np = R.nrow();
  const int paths = R.ncol();
  // Regel am Eingang, vor jeder Arbeit (dieselbe Meldung wie in rule_amount)
  if (rule < 1 || rule > 14) SIMLEV_FAIL("Unbekannte Entnahmeregel %d", rule);
  // FIFO-Lots (nur mit Steuern; ohne Lots unveraendert das Durchschnittsmodell mit basis_ratio)
  wd_bereich_("wd_simulate", "nlot", (double) lot_n.size(), lot_n.size() <= INT_MAX, "[0, 2147483647]");
  const int nlot = (int) lot_n.size();
  if (lot_basis.size() != nlot || lot_vp.size() != nlot || lot_group.size() != nlot)
    SIMLEV_FAIL("Lot-Vektoren haben verschiedene L\u00e4ngen");
  const bool use_lots = tax_on && nlot > 0;
  FifoLots FL;
  if (use_lots) {
    slc_sum tot = 0.0;
    for (int j = 0; j < nlot; j++) {
      if (!(lot_n[j] > 0.0 || lot_n[j] < 0.0) || !std::isfinite(lot_basis[j]) || !std::isfinite(lot_vp[j]))
        SIMLEV_FAIL("Lot %d: Einheiten m\u00fcssen ungleich 0 und alle Werte endlich sein", j + 1);
      if (j > 0 && lot_group[j] < lot_group[j - 1]) SIMLEV_FAIL("Lots m\u00fcssen nach Gruppe sortiert sein");
      tot += lot_n[j];
    }
    if (!(tot > 0.0)) SIMLEV_FAIL("Summe der Lot-Einheiten muss positiv sein");
    for (int j = 0; j < nlot; j++) {
      if (j == 0 || lot_group[j] != lot_group[j - 1]) { FL.gs.push_back(j); FL.ge.push_back(j); FL.w.push_back(0.0); }
      FL.ge.back() = j + 1; FL.w.back() += lot_n[j] / tot;
      FL.n0.push_back(lot_n[j]); FL.bu.push_back(lot_basis[j] / lot_n[j]); FL.vpu.push_back(lot_vp[j] / lot_n[j]);
    }
    FL.ng = (int) FL.gs.size(); FL.ptr.assign(FL.ng, 0); FL.nf.assign(FL.ng, 0.0);
  }
  // Bereichspruefung: alle Matrizen werden mit (Periode, Pfad) gelesen
  if (ppy < 1) SIMLEV_FAIL("ppy muss >= 1 sein");
  if (rp.size() < P_N) SIMLEV_FAIL("Parametervektor zu kurz (%d statt %d)", (int) rp.size(), (int) P_N);
  if (INF.nrow() != np || INF.ncol() != paths)
    SIMLEV_FAIL("Inflationsmatrix %lld x %d passt nicht zu den Renditen %lld x %d", (long long) INF.nrow(), INF.ncol(),
                (long long) np, paths);
  const bool has_cape = CAPE.ncol() > 0;
  if (has_cape && (CAPE.nrow() < np || CAPE.ncol() != paths))
    SIMLEV_FAIL("CAPE-Matrix %lld x %d passt nicht zu den Renditen %lld x %d", (long long) CAPE.nrow(), CAPE.ncol(),
                (long long) np, paths);
  if (tax_on && vp_on && (BASE.nrow() < np || BASE.ncol() != paths))
    SIMLEV_FAIL("Basiszins-Matrix %lld x %d passt nicht zu den Renditen %lld x %d", (long long) BASE.nrow(),
                BASE.ncol(), (long long) np, paths);
  if (np > 0 && income_real.size() < 1) SIMLEV_FAIL("income_real darf nicht leer sein");
  const int64_t ny = (np + ppy - 1) / ppy;   // seit 1.6.4 in 64 Bit (Ueberlauf bei ppy = 2^31 - 1)
  // Tarifweg (tariff_par leer = aus): Jahreszeilen je Pfad und Planjahr als Spalten einer Matrix TR_N x (ny + 1) Pfade
  // (Spalte k (ny + 1) + y, Planjahre und Folgejahr; Zeilen wie slk_sim_tariff.h, Jahr NA = keine Veranlagung)
  TariffCore TC;
  if (!TC.init(tariff_par)) SIMLEV_FAIL("Tarifparameter: falsche L\u00e4nge (%lld)", (long long) tariff_par.size());
  const bool tariff_on = tax_on && TC.on;
  if (tariff_on && (int64_t) zve.size() != ny + 1)
    SIMLEV_FAIL("zvE braucht %lld Werte (Planjahre und Folgejahr), hat %lld", (long long) (ny + 1),
                (long long) zve.size());
  // Tarifweg nur mit mindestens einem Planjahr (der Jahresabschluss liest zvE und schreibt die Jahreszeile des letzten
  // Planjahres ny - 1)
  if (tariff_on) wd_bereich_("wd_simulate", "ny (Tarifweg)", (double) ny, ny >= 1, "[1, Inf)");
  // Spalten der Jahreszeilen ((ny + 1) Pfade) als int der Host-Matrix; Pruefungen vor dem Anlegen der Ergebnisse
  // (Reihenfolge der Ergebnisfelder unveraendert)
  const int64_t ntyc = tariff_on ? wd_prod_("wd_simulate", "tariff_years", ny + 1, paths) : 0;
  wd_bereich_("wd_simulate", "(ny + 1) paths (Tarifweg)", (double) ntyc, ntyc <= INT_MAX, "[0, 2147483647]");
  auto wealth = SIMLEV_MATRIX(keep ? ny + 1 : 0, keep ? paths : 0);    // real, Jahresanfang
  auto spend = SIMLEV_MATRIX(ny, paths);                                 // real, Konsum je Planjahr
  auto planned = SIMLEV_MATRIX(ny, paths);                               // real, geplante Entnahme
  auto terminal = SIMLEV_NUM(paths), terminal_nom = SIMLEV_NUM(paths), taxes = SIMLEV_NUM(paths),
       depl = SIMLEV_NUM(paths), fail = SIMLEV_NUM(paths);
  // horizon_end: je Jahresende Endvermoegen und Steuern, als ende der Pfad dort (mit Abrechnung der offenen
  // Vorabpauschale wie am Pfadende); Zeile y + 1 = nach Planjahr y, Zeile 1 = Start
  auto wealth_end = SIMLEV_MATRIX(horizon_end ? ny + 1 : 0, horizon_end ? paths : 0),
       taxes_end = SIMLEV_MATRIX(horizon_end ? ny + 1 : 0, horizon_end ? paths : 0);
  double st[S_N];   // Zustand der Regel je Pfad (seit 1.6.4 lokal, bis 1.6.3 ein Ergebnisfeld des Hosts)
  auto tyears = SIMLEV_MATRIX(tariff_on ? (int64_t) TR_N : 0, (int) ntyc);
  for (int64_t r = 0; r < ntyc; r++) tyears(TR_YEAR, r) = SIMLEV_NA;
  double trow[TR_N];

  for (int k = 0; k < paths; k++) {
    if ((k & 15) == 0) SIMLEV_CHECK_INTERRUPT();   // je 16 Pfade (ein Pfad: np Perioden, etwa 10 us bei 100 Jahren)
    std::fill(st, st + S_N, 0.0);
    double u = 1.0, n = start_value, basis = start_value * basis_ratio, cpi = 1.0, cpi_dec = 1.0;
    double yr_ret = 1.0, W = 0.0, vp_pending = 0.0, u0 = 1.0;
    slc_sum vp_due = 0.0, tax_sum = 0.0;
    TaxState ts{loss0, spb_annual};
    if (use_lots) FL.reset();
    // Tarifweg: K des laufenden Planjahres (k_cur) bzw. des Folgejahres am Pfadende (k_next), KiSt-Saldo aus dem
    // Bescheid des Vorjahres (ks_prev), faelliger Tarif-Saldo (td, > 0 Nachzahlung, < 0 Erstattung)
    double k_cur = 0.0, k_next = 0.0, k_void = 0.0, ks_prev = 0.0;
    slc_sum td = 0.0;
    double* kacc = tariff_on ? &k_cur : nullptr;
    // Veranlagung des Planjahres yi (0-basiert) mit K; rec: Jahreszeile speichern. Ohne zvE keine Veranlagung.
    auto close_year = [&](int64_t yi, double K, bool rec) -> double {
      double ksn = 0.0;
      double D = TC.close(zve[yi], ks_prev, 0.0, K, tax_rate, SIMLEV_NA, rec ? trow : nullptr, ksn);
      if (std::isnan(D)) { ks_prev = 0.0; return 0.0; }
      ks_prev = ksn;
      if (rec) {
        const int64_t r = k * (ny + 1) + yi;
        trow[TR_YEAR] = (double) (yi + 1);
        for (int c = 0; c < TR_N; c++) tyears(c, r) = trow[c];
      }
      return D;
    };
    bool failed = false; double depl_p = SIMLEV_NA;
    // Verkauf fuer Netto-Ziel target (FIFO-Lots oder Durchschnittskosten); setzt G, tax, all, mindert n
    auto sale = [&](double target, double V, double& G, double& tax, bool& all) {
      all = false;
      if (use_lots) {                                             // FIFO ueber die Lots der Ansparphase
        double gain = 0.0;
        G = FL.sell(target, u, 1.0 - cost, tfs, tax_rate, ts, gain, all);
        if (all) G = V;
        tax = tax_on_gain(gain, tfs, tax_rate, ts, kacc);
      } else {                                                    // Durchschnittskosten (eine Basis)
        G = gross_for_net(target, V, basis, tfs, tax_rate, cost, ts, tax_on);
        if (G >= V) { G = V; all = true; }
        double bpart = basis * G / V;
        tax = tax_on ? tax_on_gain(G * (1.0 - cost) - bpart, tfs, tax_rate, ts, kacc) : 0.0;
        basis -= bpart;
      }
      n -= G / u; if (all) { n = 0.0; basis = 0.0; }
    };
    // Abrechnung der offenen Vorabpauschale am Pfadende (wie simulation() bei Datenende am 31.12.):
    // 1. VP-Steuer vorab mit den Toepfen des Folgejahres vor dem Verkauf (neuer Pauschbetrag, Verlusttopf am
    //    Jahresende) bestimmen und per Zwangsverkauf noch im ablaufenden Jahr (dessen Toepfe) zahlen;
    // 2. endgueltige VP-Steuer mit dem Verlusttopf nach diesem Verkauf; Differenz wie .pay_vp(prepaid):
    //    Nachzahlung per Verkauf im Folgejahr (dessen Toepfe nach der VP) bzw. Erstattung ins Depot.
    // Gibt die Steuern (nominal) zurueck; ts steht danach auf den Toepfen des Folgejahres.
    // Tarifweg (wie simulation() am letzten Tag): der Zwangsverkauf zaehlt zu K des Planjahres yc, dann dessen
    // Veranlagung; VP und Nachzahlungsverkauf zaehlen zu K des Folgejahres, das mit Guenstigerpruefung und zvE
    // (Zahl fuer alle Jahre bzw. Wert fuer Planjahr yc + 2) ebenfalls veranlagt wird; beide Salden werden sofort
    // abgerechnet (Nachzahlung per Verkauf, danach Erstattung ins Depot). rec: Jahreszeilen speichern.
    auto settle_end = [&](int64_t yc, bool rec) -> double {
      slc_sum add = 0.0;
      bool vp_booked = false, ts_next = false;
      TaxState tn_vp{ts.loss, spb_annual};
      k_next = 0.0;
      if (vp_pending > 0) {
        TaxState t0{ts.loss, spb_annual};
        double vtax0 = tax_on_gain(vp_pending, tfs, tax_rate, t0);   // Vorauszahlung (Kopie der Toepfe)
        double V = n * u;
        bool paid_all = true;
        if (vtax0 > 0 && V > 0) {
          double G, tax; bool all;
          sale(vtax0, V, G, tax, all);
          double net = G * (1.0 - cost) - tax;
          add = tax + std::min(net, vtax0);                       // nicht beglichene VP nicht zaehlen
          paid_all = net >= vtax0 * (1.0 - 1e-12);
        }
        TaxState tn{ts.loss, spb_annual};                         // Folgejahr: Verlusttopf nach dem Verkauf
        double kv = 0.0;
        double vtax1 = tax_on_gain(vp_pending, tfs, tax_rate, tn, kacc ? &kv : nullptr);
        vp_pending = 0.0;
        if (tariff_on && paid_all) { k_next += kv; vp_booked = true; tn_vp = tn; }
        if (tariff_on) kacc = &k_next;                            // Verkaeufe ab hier im Folgejahr
        double diff = vtax1 - vtax0;
        if (paid_all && vtax0 > 0 && diff != 0.0) {
          ts = tn; ts_next = true;                                // Toepfe des Folgejahres nach der VP
          if (diff > 0) {
            V = n * u;
            if (V > 0) {
              double G, tax; bool all;
              sale(diff, V, G, tax, all);
              double net = G * (1.0 - cost) - tax;
              add += tax + std::min(net, diff);
            }
          } else {                                                // Erstattung als Geld ins Depot (Basis = Betrag)
            if (u > 0) { n += -diff / u; basis += -diff; }
            add += diff;
          }
        }
      }
      if (tariff_on) {
        double D1 = close_year(yc, k_cur, rec), D2 = 0.0;
        if (TC.use_gp && k_next > 0) D2 = close_year(yc + 1, k_next, rec);
        if (!ts_next) ts = vp_booked ? tn_vp : TaxState{ts.loss, spb_annual};   // Toepfe des Folgejahres
        kacc = &k_void;                                           // Abrechnungsverkauf: keine weitere Veranlagung
        const double pos = std::max(0.0, D1) + std::max(0.0, D2), neg = std::min(0.0, D1) + std::min(0.0, D2);
        if (pos > 0) {
          double V = n * u;
          if (V > 0) {
            double G, tax; bool all;
            sale(pos, V, G, tax, all);
            double net = G * (1.0 - cost) - tax;
            add += tax + std::min(net, pos);                      // nicht beglichene Nachzahlung nicht zaehlen
          }
        }
        if (neg < 0) {                                            // Erstattung als Geld ins Depot (Basis = Betrag)
          if (u > 0) { n += -neg / u; basis += -neg; }
          add += neg;
        }
        kacc = &k_cur;
      }
      return add;
    };
    double V_ys = 0.0; bool plan_all = false;
    if (horizon_end) { wealth_end(0, k) = start_value; taxes_end(0, k) = 0.0; }
    // Planjahr y = p / ppy und Stelle ypos = p % ppy als Zaehler (ohne 64-Bit-Division je Periode)
    int64_t y = 0;
    int ypos = 0;
    for (int64_t p = 0; p < np; p++, ypos == ppy - 1 ? (ypos = 0, y++) : ypos++) {
      double V = n * u;
      if (ypos == 0) {
        if (keep) wealth(y, k) = V / cpi;
        // Tarifweg: Veranlagung des Vorjahres (Jahreswechsel wie in simulation()); Saldo mit der ersten Entnahme
        if (tariff_on && y > 0) { td += close_year(y - 1, k_cur, true); k_cur = 0.0; }
        ts.spb = (y == 0 && spb_first >= 0.0) ? spb_first : spb_annual;   // neues Steuerjahr (Jahr 1: ggf. Rest)
        // § 18 Abs. 3 InvStG: Vorabpauschale des Vorjahres gilt am ersten Werktag als zugeflossen,
        // Steuer mit Verlusttopf und Pauschbetrag dieses Jahres (wie simulation())
        if (vp_pending > 0) { vp_due += tax_on_gain(vp_pending, tfs, tax_rate, ts, kacc); vp_pending = 0.0; }
        double infl_prev = (y == 0) ? 1.0 : cpi / cpi_dec;
        double cp = has_cape ? CAPE(p, k) : 0.0;
        W = rule_amount(rule, rp.begin(), st, V, infl_prev, cpi, yr_ret - 1.0, cp, (double)(ny - y));
        planned(y, k) = W / cpi;
        cpi_dec = cpi; yr_ret = 1.0; u0 = u;
        // Verzehrregeln (one_over_n, vpw, abw, hebeler) leeren das Depot planmaessig: im Jahr, fuer das sie das
        // ganze Depot vorsehen, bzw. im letzten Planjahr, sofern der Plan das Depot (vor Steuern) nicht uebersteigt
        V_ys = V;
        plan_all = (rule == 9 || rule == 10 || rule == 11 || rule == 14) && V_ys > 0 && W <= V_ys * (1.0 + 1e-9) &&
                   (W >= V_ys * (1.0 - 1e-12) || y == ny - 1);
      }
      double inc = income_real[std::min(y, (int64_t) income_real.size() - 1)] * cpi / ppy;
      double need = std::max(0.0, W / ppy - inc);
      // Entnahme (Beginn oder Ende der Periode)
      auto withdraw = [&](void) {
        if (td != 0.0) {                                          // Tarifweg: Saldo des Vorjahres faellig
          // faellig: VP-Steuer und Nachzahlung (obl), verfuegbar: Erstattung (rf); der Verkauf deckt den Rest
          const double obl = vp_due + std::max(0.0, (double) td), rf = std::max(0.0, -(double) td);
          double target = need + vp_due + td, net = 0.0, tax = 0.0;
          V = n * u;
          if (target > 0 && V > 0) {
            double G; bool all;
            sale(target, V, G, tax, all);
            net = G * (1.0 - cost) - tax;
          }
          const double cash = net + rf, paid_due = std::min(cash, obl);
          double paid = cash - paid_due;
          tax_sum += (tax + paid_due - rf) / cpi;                 // nicht beglichene Steuern zaehlen nicht
          if (target <= 0 && paid > need) {                       // Erstattung ueber der Entnahme: Rest ins Depot
            const double rest = paid - need;
            if (u > 0) { n += rest / u; basis += rest; paid = need; }
          }
          vp_due = 0.0; td = 0.0;
          spend(y, k) += (paid + inc) / cpi;
          if (paid < need - WD_ZAHLUNG_REL * std::max(1.0, need) && !(plan_all && n <= 0.0)) {
            if (!failed) { failed = true; depl_p = p + 1; }
          }
          return;
        }
        double target = need + vp_due;
        double paid_vp = 0.0, paid = 0.0;
        V = n * u;
        if (target > 0 && V > 0) {
          double G, tax; bool all;
          sale(target, V, G, tax, all);
          double net = G * (1.0 - cost) - tax;
          tax_sum += (tax + vp_due) / cpi;
          paid_vp = std::min(net, (double) vp_due); paid = net - paid_vp;
          tax_sum -= (vp_due - paid_vp) / cpi;                    // nicht beglichene VP nicht zaehlen
        }
        vp_due = 0.0;
        spend(y, k) += (paid + inc) / cpi;
        // Fehlschlag: geplante Entnahme nicht voll bezahlt, ausser eine Verzehrregel leert das Depot planmaessig
        // und es ist vollstaendig verkauft (Steuern und Kosten aus dem Erloes bezahlt)
        if (paid < need - WD_ZAHLUNG_REL * std::max(1.0, need) && !(plan_all && n <= 0.0)) {
          if (!failed) { failed = true; depl_p = p + 1; }
        }
      };
      if (start_timing) withdraw();
      u *= R(p, k);
      if (u < 0) u = 0;
      cpi *= INF(p, k);
      yr_ret *= R(p, k);
      if (!start_timing) withdraw();
      // Jahresende: Vorabpauschale (§ 18 InvStG) festsetzen; Steuer zu Beginn des Folgejahres. Basiszins der ersten
      // Periode des Planjahres (§ 18 Abs. 4 InvStG: Wert vom Jahresanfang, wie simulation(); bis 1.6.6 der letzten)
      if (ypos == ppy - 1 && tax_on && vp_on && n > 0) {
        double br = std::max(0.0, BASE(y * ppy, k)) / 100.0;
        double vp_ps = std::max(0.0, std::min(u0 * WD_VP_ANTEIL * br, u - u0));
        double vp = n * vp_ps;
        if (vp > 0) {
          vp_pending += vp;
          basis += vp;                                          // § 19 InvStG: Anrechnung beim Verkauf
          if (use_lots) FL.vp_acc += vp_ps;                     // je Einheit fuer alle Lots gleich
        }
      }
      // Horizont nach Planjahr y (nicht am Pfadende, das folgt unten): Abrechnung probehalber, Zustand zuruecksetzen
      if (horizon_end && ypos == ppy - 1 && p < np - 1) {
        const double n_s = n, b_s = basis, vpp_s = vp_pending; const TaxState ts_s = ts;
        const double kc_s = k_cur, ksp_s = ks_prev;
        std::vector<int> ptr_s; std::vector<double> nf_s; const double acc_s = use_lots ? FL.vp_acc : 0.0;
        if (use_lots) { ptr_s = FL.ptr; nf_s = FL.nf; }
        double add = settle_end(y, false);
        wealth_end(y + 1, k) = n * u / cpi; taxes_end(y + 1, k) = tax_sum + add / cpi;
        n = n_s; basis = b_s; vp_pending = vpp_s; ts = ts_s;
        if (tariff_on) { k_cur = kc_s; ks_prev = ksp_s; kacc = &k_cur; }
        if (use_lots) { FL.ptr = ptr_s; FL.nf = nf_s; FL.vp_acc = acc_s; }
      }
    }
    // Pfadende: Vorabpauschale des letzten Planjahres (Steuer mit den Toepfen des Folgejahres, Zwangsverkauf im
    // ablaufenden Jahr wie simulation() am letzten Tag); die Steuer dieses Verkaufs zaehlt mit, das Endvermoegen sinkt
    tax_sum += settle_end(ny - 1, true) / cpi;
    double Vend = n * u;
    // seit 1.7.0: Rundungsreste eines verzehrten Depots (hoechstens WD_REST_REL x Startwert) als 0
    if (Vend > 0 && Vend <= WD_REST_REL * start_value) Vend = 0.0;
    if (keep) wealth(ny, k) = Vend / cpi;
    if (horizon_end) { wealth_end(ny, k) = Vend / cpi; taxes_end(ny, k) = tax_sum; }
    terminal[k] = Vend / cpi; terminal_nom[k] = Vend; taxes[k] = tax_sum;
    fail[k] = failed ? 1.0 : 0.0; depl[k] = depl_p;
  }
  return SIMLEV_LIST("wealth", wealth, "spending", spend, "planned", planned,
                    "terminal_real", terminal, "terminal_nominal", terminal_nom,
                    "taxes_real", taxes, "failed", fail, "depletion_period", depl,
                    "wealth_end", wealth_end, "taxes_end", taxes_end, "tariff_years", tyears);
}

// ---------------------------------------------------------------------------
// Auswertung je Pfad (seit 1.5.0): bis 1.4.3 rechneten R, Python und Julia sie je fuer sich
// (withdrawal_simulation: per_path, ce_fun, dd_fun, colMeans/colSums; withdrawal_perfect_rate;
// .annual_real; .wd_tariff_years). Reine Funktionen auf Zeigern ohne Host-Objekte (reentrant); die
// Hüllen legen die Ergebnisfelder an. Rechenfolge und R-Semantik wie dort: Summen, Mittel, Produkte,
// Kumulationen und Potenz ueber core/slc_gnu_rbase.cpp, core/slc_gel_rbase.cpp (long double wie R), min/max wie R's Summary-Gruppe
// (fehlend, sobald ein Wert fehlt), pmax wie R (fehlende Werte bleiben), log/exp aus der libm wie R's math1.
// ---------------------------------------------------------------------------

// fehlender Wert: simlev_na_real (slk_iho_core.h)

// min(x) bzw. max(x) fuer n >= 1 Doubles wie R (rmin/rmax und die Zusammenfassung in do_summary): fehlend, sobald ein
// Wert fehlt
inline double wd_r_minmax(int64_t n, const double* x, bool is_max) {
  double z = is_max ? -std::numeric_limits<double>::infinity() : std::numeric_limits<double>::infinity();
  for (int64_t k = 0; k < n; k++) {
    if (std::isnan(x[k])) return x[k];
    if (is_max ? x[k] > z : x[k] < z) z = x[k];
  }
  return z;
}

// R's log fuer Doubles: sl_r_log1 (slc_gel_rbase.h; seit 1.6.3 statt eigener Kopie)

// Kennzahlen der Entnahmen je Pfad. sp: Entnahmen ny x np (spaltenweise), nfy volle Planjahre,
// H: Horizont je Pfad (0 <= H[i] <= ny) oder nullptr; gamma, sv wie withdrawal_simulation().
//   ohne H: mean = colMeans(sp), wenn nfy == ny, sonst mean der ersten nfy Zeilen; total = colSums(sp);
//   mit H:  mean ueber die ersten min(H[i], nfy) Zeilen, total = sum(sp[seq_len(H[i]), i]);
//   min, dd (max(1 - c / cummax(c))) und ce (Sicherheitsaequivalent mit pmax(c, 1e-9 sv)) ueber die ersten
//   min(H[i], nfy) bzw. nfy Zeilen; ohne Zeilen NA.
// tmp: Arbeitsfeld mit 2 ny Plaetzen. Laengen am Anfang (falsch: interner Fehler): n_sp = ny np, n_H = np (0 bei
// nullptr), cap_tmp >= 2 ny; mean, mn, dd, ce, total np.
inline void wd_metrics(int64_t ny, int64_t np, int64_t n_sp, const double* sp, int64_t nfy, int64_t n_H, const int* H,
                       double gamma, double sv, double* mean, double* mn, double* dd, double* ce, double* total,
                       int64_t cap_tmp, double* tmp) {
  wd_len_("wd_metrics", "sp", n_sp, wd_prod_("wd_metrics", "sp", ny, np));
  wd_len_("wd_metrics", "H", n_H, H ? np : 0);
  wd_cap_("wd_metrics", "tmp", cap_tmp, wd_prod_("wd_metrics", "tmp", 2, ny));
  const double na = simlev_na_real();
  const double lo = 1e-9 * sv;
  const bool log_ce = std::fabs(gamma - 1) < 1e-12;
  const double g1 = 1 - gamma, gi = 1 / (1 - gamma);
  double* a = tmp;
  double* b = tmp + ny;
  if (!H) {
    if (nfy == ny) slc_r_colsums(ny, np, sp, 0, 1, mean);
    slc_r_colsums(ny, np, sp, 0, 0, total);
  }
  for (int64_t i = 0; i < np; i++) {
    const double* c = sp + i * ny;
    const int64_t h = H ? (int64_t) H[i] : ny;
    const int64_t r = std::min(h, nfy);
    if (H) total[i] = sl_r_sum(h, c, 0);
    if (r <= 0) {
      if (H || nfy != ny) mean[i] = na;
      mn[i] = na; dd[i] = na; ce[i] = na;
      continue;
    }
    if (H || nfy != ny) mean[i] = sl_r_mean(r, c);
    mn[i] = wd_r_minmax(r, c, false);
    sl_r_cummax(r, c, a);                               // m <- cummax(c); max(1 - c / m)
    for (int64_t k = 0; k < r; k++) b[k] = 1 - c[k] / a[k];
    dd[i] = wd_r_minmax(r, b, true);
    for (int64_t k = 0; k < r; k++) a[k] = (!std::isnan(c[k]) && lo > c[k]) ? lo : c[k];   // pmax(c, 1e-9 sv)
    if (log_ce) {                                       // exp(mean(log(c)))
      for (int64_t k = 0; k < r; k++) b[k] = sl_r_log1(a[k]);
      const double m = sl_r_mean(r, b);
      ce[i] = std::isnan(m) ? m : sl_exp(m);
    } else {                                            // mean(c^(1 - gamma))^(1 / (1 - gamma))
      sl_r_pow(r, a, g1, b);
      ce[i] = sl_r_pow1(sl_r_mean(r, b), gi);
    }
  }
}

// Pruefung von withdrawal_perfect_rate() fuer n Werte: 0 in Ordnung, 1 nicht endlich (auch NA oder leer),
// 2 Median < 0.5, 3 negativ (Reihenfolge wie dort). w: Arbeitsfeld mit n Plaetzen.
inline int wd_pwr_check(int64_t n, const double* x, double* w) {
  if (n <= 0) return 1;
  for (int64_t k = 0; k < n; k++) if (!std::isfinite(x[k])) return 1;
  std::copy(x, x + n, w);
  const int64_t half = (n + 1) / 2;                     // median.default
  double med;
  std::nth_element(w, w + (half - 1), w + n);
  if (n % 2 == 1) med = w[half - 1];
  else {
    double two[2];
    two[0] = w[half - 1];
    two[1] = *std::min_element(w + half, w + n);
    med = sl_r_mean(2, two);
  }
  if (med < WD_PWR_MED_MIN) return 2;
  for (int64_t k = 0; k < n; k++) if (x[k] < 0) return 3;
  return 0;
}

// Perfect Withdrawal Rate je Pfad: (prod(r) - legacy) / sum(rev(cumprod(rev(r)))) * 100.
// AR: ny x np (spaltenweise). Ohne H ganze Spalten, Pruefung ueber die ganze Matrix; mit H je Pfad die
// ersten H[i] Zeilen, Pruefung je Pfad. Rueckgabe Status wie wd_pwr_check (dann *path = 1-basierter Pfad mit
// H bzw. 0, out unvollstaendig). w: Arbeitsfeld mit max(ny np, 2 ny) Plaetzen. Laengen am Anfang (falsch: interner
// Fehler): n_AR = ny np, n_H = np (0 bei nullptr), cap_w >= max(ny np, 2 ny); out np.
inline int wd_pwr(int64_t ny, int64_t np, int64_t n_AR, const double* AR, double legacy, int64_t n_H, const int* H,
                  double* out, int64_t* path, int64_t cap_w, double* w) {
  {
    const int64_t nn = wd_prod_("wd_pwr", "AR", ny, np), n2 = wd_prod_("wd_pwr", "w", 2, ny);
    wd_len_("wd_pwr", "AR", n_AR, nn);
    wd_len_("wd_pwr", "H", n_H, H ? np : 0);
    wd_cap_("wd_pwr", "w", cap_w, nn > n2 ? nn : n2);
  }
  *path = 0;
  if (!H) {
    const int st = wd_pwr_check(ny * np, AR, w);
    if (st) return st;
  }
  for (int64_t i = 0; i < np; i++) {
    const double* r = AR + i * ny;
    const int64_t n = H ? (int64_t) H[i] : ny;
    if (H) {
      const int st = wd_pwr_check(n, r, w);
      if (st) { *path = i + 1; return st; }
    }
    double* rv = w;
    double* tp = w + n;
    if (n >= 1 && r[n - 1] == 0.0) {
      // seit 1.6.5: Totalverlust im letzten Jahr. Formel durch r_n gekuerzt: PWR = prod_{j<n} r_j /
      // (1 + sum_{i<n} prod_{i<=j<n} r_j) * 100 (Entnahme zu Jahresbeginn, das letzte Jahr kuerzt sich heraus);
      // bis 1.6.4 0/0 = NaN. Mit legacy > 0 ist das Erbe nicht erreichbar: NA (Hinweis in der Huelle).
      if (legacy > 0) { out[i] = simlev_na_real(); continue; }
      const int64_t m = n - 1;
      for (int64_t k = 0; k < m; k++) rv[k] = r[m - 1 - k];
      sl_r_cumprod(m, rv, tp);
      for (int64_t k = 0; k < m; k++) rv[k] = tp[m - 1 - k];
      rv[m] = 1.0;                                      // Summand i = n (leeres Produkt)
      out[i] = sl_r_prod(m, r, 0) / sl_r_sum(n, rv, 0) * 100;
      continue;
    }
    for (int64_t k = 0; k < n; k++) rv[k] = r[n - 1 - k];
    sl_r_cumprod(n, rv, tp);                            // tp = cumprod(rev(r))
    for (int64_t k = 0; k < n; k++) rv[k] = tp[n - 1 - k];   // rev(...)
    out[i] = (sl_r_prod(n, r, 0) - legacy) / sl_r_sum(n, rv, 0) * 100;
  }
  return 0;
}

// Jahreszeilen des Tarifwegs: M (TR_N x N, Spalte (Pfad - 1)(ny + 1) + Planjahr) ohne die Spalten mit Jahr NA
// (is.na) als out (nkeep x (TR_N + 1), spaltenweise): Pfad (1-basiert), dann die TR_N Zeilen von M. Am Anfang (falsch:
// interner Fehler): n_M = TR_N N; compact dazu ny >= 0, nkeep = Zahl der Spalten mit Jahr, cap_out >= nkeep (TR_N + 1).
inline int64_t wd_tariff_count(int64_t N, int64_t n_M, const double* M) {
  wd_len_("wd_tariff_count", "M", n_M, wd_prod_("wd_tariff_count", "M", (int64_t) TR_N, N));
  int64_t m = 0;
  for (int64_t c = 0; c < N; c++) m += !std::isnan(M[c * (int64_t) TR_N]);
  return m;
}
inline void wd_tariff_compact(int64_t N, int64_t n_M, const double* M, int64_t ny, int64_t nkeep, int64_t cap_out,
                              double* out) {
  {
    static const char* fn = "wd_tariff_compact";
    wd_len_(fn, "M", n_M, wd_prod_(fn, "M", (int64_t) TR_N, N));
    wd_bereich_(fn, "ny", (double) ny, ny >= 0, "[0, Inf)");
    const int64_t nz = wd_tariff_count(N, n_M, M);
    wd_bereich_(fn, "nkeep", (double) nkeep, nkeep == nz, "{Zahl der Spalten mit Jahr}");
    wd_cap_(fn, "out", cap_out, wd_prod_(fn, "out", nkeep, (int64_t) TR_N + 1));
  }
  int64_t row = 0;
  if (ny < 0) return;   // seit 1.6.5: die Huellen lehnen ny < 0 ab; hier keine Division durch 0
  for (int64_t c = 0; c < N; c++) {
    const double* col = M + c * (int64_t) TR_N;
    if (std::isnan(col[0])) continue;
    out[row] = (double) (c / (ny + 1) + 1);
    for (int64_t j = 0; j < (int64_t) TR_N; j++) out[row + nkeep * (j + 1)] = col[j];
    row++;
  }
}

// ---------------------------------------------------------------------------
// Lots fuer den Start der Entnahme (seit 1.7.0; bis 1.6.6 .wd_held und .wd_lots in den Sprachen)
// ---------------------------------------------------------------------------
// Je Anlage a nl[a] offene Lots der Ansparphase (alle, auch Stueck <= 0), units/price/vp hintereinander, wv[a] = letzter
// Wert der Anlage (NA, wenn die Wertreihe nicht genau einen letzten Wert hat). held[a] = 1 wie .wd_held: Lots vorhanden,
// sum(units) > 0 (sl_r_sum wie R), wv endlich und > tol sv. Mit n == nullptr nur held. Sonst die Lots wie .wd_lots:
// je gehaltener Anlage (Gruppe g = 0, 1, ...) die Lots mit Stueck > 0, Anteil units / U * wv (U = sum(units)), Basis
// units * price, Vorabpauschale vp; Geldrest cash = sv - Summe der Werte (in der Reihenfolge der Anlagen): > tol sv eine
// eigene Gruppe (Basis = Betrag), < -tol sv vom aeltesten Lot der wertgroessten Anlage abgezogen (order(-wv), stabil;
// reicht der Lot nicht, die naechsten Lots, dann die naechste Anlage), Basis und Vorabpauschale anteilig
// ((n - take) / n vor der Minderung), leere Lots entfallen, Gruppen danach lueckenlos. Ausgaben n, basis, vp_out, group
// (0-basiert) mit Platz fuer sum(nl) + 1 Zeilen, *nout Zeilen. Rueckgabe 0 oder 1 (falsche Abmessungen).
// Laengen am Anfang (falsch: interner Fehler): n_units = n_price = n_vp = sum(nl), n_wv = na, cap_n, cap_basis,
// cap_vp_out, cap_group >= sum(nl) + 1 (0 bei n == nullptr); nl, held na.
inline int wd_lots(int na, const int32_t* nl, int64_t n_units, const double* units, int64_t n_price,
                   const double* price, int64_t n_vp, const double* vp, int64_t n_wv, const double* wv, double sv,
                   double tol, unsigned char* held, int64_t cap_n, double* n, int64_t cap_basis, double* basis,
                   int64_t cap_vp_out, double* vp_out, int64_t cap_group, int32_t* group, int64_t* nout) {
  if (na < 0) return 1;
  {
    static const char* fn = "wd_lots";
    int64_t nt = 0;                                     // sum(nl) (Zahl der Lots), vor der Rechnung
    for (int a = 0; a < na; ++a) {
      if (nl[a] < 0) return 1;
      nt += nl[a];
    }
    wd_len_(fn, "units", n_units, nt);
    wd_len_(fn, "price", n_price, nt);
    wd_len_(fn, "vp", n_vp, nt);
    wd_len_(fn, "wv", n_wv, na);
    const int64_t nz = n ? nt + 1 : 0;
    wd_cap_(fn, "n", cap_n, nz);
    wd_cap_(fn, "basis", cap_basis, nz);
    wd_cap_(fn, "vp_out", cap_vp_out, nz);
    wd_cap_(fn, "group", cap_group, nz);
  }
  int64_t off = 0;
  for (int a = 0; a < na; ++a) {
    if (nl[a] < 0) return 1;
    const int64_t L = nl[a];
    const double U = L > 0 ? sl_r_sum(L, units + off, 0) : 0.0;
    held[a] = (unsigned char) (L > 0 && U > 0 && std::isfinite(wv[a]) && wv[a] > tol * sv);
    off += L;
  }
  if (n == nullptr) return 0;
  int64_t m = 0;
  int32_t g = 0;
  slc_sum assets = 0.0;
  std::vector<double> wvs;
  off = 0;
  for (int a = 0; a < na; ++a) {
    const int64_t L = nl[a];
    if (held[a]) {
      const double* u = units + off;
      const double U = sl_r_sum(L, u, 0), w = wv[a];
      for (int64_t j = 0; j < L; ++j) {
        if (!(u[j] > 0)) continue;
        n[m] = u[j] / U * w; basis[m] = u[j] * price[off + j]; vp_out[m] = vp[off + j]; group[m] = g; ++m;
      }
      ++g; assets += w; wvs.push_back(w);
    }
    off += L;
  }
  const double cash = sv - assets;
  if (cash > tol * sv) {
    n[m] = cash; basis[m] = cash; vp_out[m] = 0.0; group[m] = g; ++m;
  } else if (-cash > tol * sv) {
    std::vector<unsigned char> keep((std::size_t) m, 1);
    std::vector<int> ord(wvs.size());
    for (std::size_t i = 0; i < ord.size(); ++i) ord[i] = (int) i;
    std::stable_sort(ord.begin(), ord.end(), [&](int x, int y) { return -wvs[(std::size_t) x] < -wvs[(std::size_t) y]; });
    double rest = -cash;
    for (int ga : ord) {
      for (int64_t j = 0; j < m; ++j) {
        if (group[j] != ga) continue;
        if (!(rest > 0)) break;
        const double take = rest < n[j] ? rest : n[j];                 // min(n[j], rest)
        const double f = (n[j] - take) / n[j];
        n[j] = n[j] - take; basis[j] = basis[j] * f; vp_out[j] = vp_out[j] * f; rest = rest - take;
        if (!(n[j] > 0)) keep[(std::size_t) j] = 0;
      }
      if (!(rest > 0)) break;
    }
    int64_t k = 0;
    std::vector<int32_t> seen;                                          // match(group, unique(group)) - 1
    for (int64_t j = 0; j < m; ++j) {
      if (!keep[(std::size_t) j]) continue;
      int32_t gi = -1;
      for (std::size_t q = 0; q < seen.size(); ++q) if (seen[q] == group[j]) { gi = (int32_t) q; break; }
      if (gi < 0) { gi = (int32_t) seen.size(); seen.push_back(group[j]); }
      n[k] = n[j]; basis[k] = basis[j]; vp_out[k] = vp_out[j]; group[k] = gi; ++k;
    }
    m = k;
  }
  *nout = m;
  return 0;
}

}  // namespace simlev

#endif
