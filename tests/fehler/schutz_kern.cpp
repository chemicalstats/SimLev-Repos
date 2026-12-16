// Schutzcode der Engine-Kerne, den keine Hülle erreicht (die Hüllen liefern immer alle Zeiger und Längen):
// direkte Aufrufe von simlev_prepare::prepare und simlev_engine::Engine::setup mit fehlenden Angaben.
// Übersetzt und geladen von tests/fehler/test_schutz.py (ctypes); die übrigen Kernfunktionen (sl_*) kommen aus der
// geladenen Python-Erweiterung. Rückgabe jeweils der Rückgabewert des Kerns.
// Dazu die gewichteten Quantile des Bootstraps (rv_wquantile) mit einem Wächterwert hinter dem Ergebnisfeld: der Kern
// darf genau np Werte schreiben. Die Wirtsmakros (SIMLEV_NA, SIMLEV_FAIL) kommen aus dem Rahmen der C-Schnittstelle.
#include "slk_sim_engine.h"
#include "cabi_iho.h"
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "slk_boo_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

#include <cstdint>
#include <vector>

namespace {

// Eine Anlage, drei aufeinanderfolgende Tage, Kurs 100; Signalstil je nach style
struct Prep {
  double day[3] = {18262.0, 18263.0, 18264.0};
  double px[3] = {100.0, 100.0, 100.0};
  double sb[3] = {0.0, 1.0, 0.0}, ss[3] = {0.0, 0.0, 1.0};
  const double* price[1] = {px};
  const double* sig_buy[1] = {sb};
  const double* sig_sell[1] = {ss};
  int32_t style[1] = {1}, no_split[1] = {0};
  double start[1] = {18262.0}, share[1] = {1.0};
  int32_t flags[3] = {0, 0, 0}, aux[3] = {0, 0, 0};
  double dca_n[3] = {0, 0, 0}, st0[8] = {0, 0, 0, 0, 0, 0, 0, 0}, rep0[3] = {0, 0, 0};
  simlev_prepare::PrepIn I;
  simlev_prepare::PrepOut O;
  Prep() {
    I.n = 3; I.na = 1; I.day = day; I.price = price; I.sig_buy = sig_buy; I.sig_sell = sig_sell; I.style = style;
    I.no_split = no_split; I.start = start; I.share = share; I.start_value = 1000.0; I.stopp = day[2];
    O.flags = flags; O.dca_n = dca_n; O.st0 = st0; O.rep0 = rep0; O.aux = aux;
  }
};

}  // namespace

extern "C" {

// prepare mit einer fehlenden Angabe: was 0 vollständig, 1 keine Tage (n = 0), 2 keine Anlage (na = 0), 3 day,
// 4 price, 5 sig_buy, 6 sig_sell, 7 style, 8 no_split, 9 start, 10 share, 11 flags, 12 dca_n, 13 st0, 14 rep0, 15 aux
// fehlt (Nullzeiger)
int schutz_prepare_angabe(int was) {
  Prep P;
  switch (was) {
    case 1: P.I.n = 0; break;
    case 2: P.I.na = 0; break;
    case 3: P.I.day = nullptr; break;
    case 4: P.I.price = nullptr; break;
    case 5: P.I.sig_buy = nullptr; break;
    case 6: P.I.sig_sell = nullptr; break;
    case 7: P.I.style = nullptr; break;
    case 8: P.I.no_split = nullptr; break;
    case 9: P.I.start = nullptr; break;
    case 10: P.I.share = nullptr; break;
    case 11: P.O.flags = nullptr; break;
    case 12: P.O.dca_n = nullptr; break;
    case 13: P.O.st0 = nullptr; break;
    case 14: P.O.rep0 = nullptr; break;
    case 15: P.O.aux = nullptr; break;
    default: break;
  }
  return simlev_prepare::prepare(P.I, P.O);
}

// prepare mit Signalstil (style 1) und fehlender Signalreihe der Anlage: was 0 keine, 1 Kauf-, 2 Verkaufsreihe
// fehlt; style 0 (bnh) darf beide Reihen auslassen
int schutz_prepare_signal(int style, int was) {
  Prep P;
  P.style[0] = style;
  if (was == 1) P.sig_buy[0] = nullptr;
  if (was == 2) P.sig_sell[0] = nullptr;
  return simlev_prepare::prepare(P.I, P.O);
}

// Engine::setup mit einer fehlenden Ausgabereihe der Anlage (fehlt 0 bis 4: worth, money, flows, total, share;
// sonst keine fehlt); alle übrigen Angaben 0 bzw. vorhanden
int schutz_setup_bericht(int fehlt) {
  using namespace simlev_engine;
  const int n = 3;
  std::vector<int32_t> flags(n, 0), ai(AI_N, 0), ci(CI_N, 0);
  std::vector<double> day = {18262.0, 18263.0, 18264.0}, px(n, 100.0), sig(n, 0.0), dca_n(n, 0.0), ad(AD_N, 0.0),
                      st0(8, 0.0), cd(CD_N, 0.0), fees(15, 0.0), tot0(TT_N, 0.0);
  std::vector<std::vector<double>> rep(5, std::vector<double>(n, 0.0));
  const double* price[1] = {px.data()};
  const double* sb[1] = {sig.data()};
  const double* ss[1] = {sig.data()};
  double* reports[5];
  for (int j = 0; j < 5; j++) reports[j] = j == fehlt ? nullptr : rep[(std::size_t) j].data();
  ad[AD_SHARE] = 1.0;
  Input I;
  I.n = n; I.na = 1; I.flags = flags.data(); I.dca_n = dca_n.data(); I.day = day.data(); I.price = price;
  I.sig_buy = sb; I.sig_sell = ss; I.ai = ai.data(); I.ad = ad.data(); I.st0 = st0.data(); I.ci = ci.data();
  I.cd = cd.data(); I.fees = fees.data(); I.tot0 = tot0.data(); I.reports = reports;
  Engine E;
  return E.setup(I);
}

// rv_wquantile(x, w, p) in ein Feld out, das der Aufrufer mit np + 1 Plätzen anlegt (out[np] = Wächterwert); code
// erhält den Code des Kerns. Rückgabe 1 bzw. 0 (Rückgabewert des Kerns), -1 bei einem Fehler des Kerns.
int schutz_wquantile(int64_t nx, const double* x, int64_t nw, const double* w, int64_t np, const double* p,
                     double* out, int* code) {
  int lw = 0;
  try {
    return simlev::rv_wquantile(nx, x, nw, w, np, p, out, code, &lw) ? 1 : 0;
  } catch (...) {
    return -1;
  }
}

}  // extern "C"
