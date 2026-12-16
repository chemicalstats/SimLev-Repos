// core/slk_iba_verteiler.h
// Verteiler research_vec der Hilfskerne, reine Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_iba.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_iba.cpp).
// Kanonisch in core/; R und Python bauen aus
// Byte-fuer-Byte-Kopien in r/src/ bzw. python/src/core/ (core/sync.py
// --write/--check); Aenderungen nur in core/ vornehmen und danach kopieren.
// Reine Python-Kerne als Rueckfall gibt es seit 1.0.0 nicht mehr.
// Julia ruft die Kerne ueber die C-ABI-Huelle core/cabi_*.cpp auf (simlev_c_*) und baut aus der
// Byte-fuer-Byte-Kopie in julia/deps/core/ (libslc, julia/deps/build.jl); die frueheren Julia-Ports sind entfallen.
//
// Aufbau wie alle C++-Kerne (slk_iho_core.h): statische Funktionen ueber den Sichten
// simlev_host::NumVec/IntVec/NumMat und den Host-Makros SIMLEV_* (Fehler, NA,
// Anlegen der Ergebnisse), die die einbindende Huelle festlegt (R: simlev_capi.h,
// Python: _ext_common.h, Julia: cabi_*.cpp). Die Rechnung ist Zeile fuer Zeile die fruehere aus
// der damaligen R-Huelle research_core.cpp; fuer R setzen die Makros genau die frueheren Aufrufe ein, der
// Compiler erzeugt daher denselben Maschinencode wie vor der Teilung (geprueft per
// Disassemblierung).
//
//   research_vec       Hilfskerne seit 1.6.5 (erwartetes Maximum, harmonische Summe, Risikozustand, Median,
//                      Drawdown-Polster, Log-Ende t/Normal; HAC nach Ledoit & Wolf mit QS-Kern
//                      und Prewhitening, Stichprobe des studentisierten zirkulaeren Block-Bootstraps; seit 1.6.6
//                      Kernvarianz der SPA-Studentisierung; seit 1.7.0 die Statistik-Helfer der Sprachen: Newey-West,
//                      PSR, Mindestlaenge, Kennzahlen je Spalte, p-Anpassung, Rang mit Toleranz, Deflated Sharpe Ratio,
//                      Haircut, die Renditeformeln aus core/slc_gnu_num.h und die Skalierung der Quantilsregression; Blocksummen von
//                      overfit_pbo)
#ifndef SLK_IBA_VERTEILER_H
#define SLK_IBA_VERTEILER_H

// Gleitkomma wie im Pilot (slk_iho_core.h): Abbruch bei -ffast-math; kein
// Zusammenziehen von a * b + c zu fma. Das Pragma steht nur dort, wo der Compiler
// fma ueberhaupt erzeugen kann (__FP_FAST_FMA, etwa aarch64 oder -mfma): auf
// x86-64 ohne FMA ist -ffp-contract=off wirkungslos, das GCC-Pragma optimize
// veraendert dort aber die Codeerzeugung der ganzen Datei (geprueft), und R soll
// denselben Maschinencode wie vor der Teilung ausfuehren. Python baut immer mit
// -ffp-contract=off (setup.py) und setzt SIMLEV_FP_CONTRACT_BY_FLAG; Julia ebenso
// (julia/deps/build.jl, C-ABI-Huelle in libslc).

// Eingebunden von den Bindungen des Bereichs IBA (r/src/b_iba.cpp, python/src/_ext_iba.cpp, core/cabi_iba.cpp);
// die Rechnungen der Zweige bringt slk_por_research.h mit den Research-Koepfen der Bereiche mit.
#include "slk_por_research.h"
#include "slc_gkx_internal.h"
#include "slk_gnu_la.h"
#include "slc_gel_rbase.h"
#include "slc_gka_rbase.h"
#include "slc_gla_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gop_rbase.h"
#include "slc_gnu_rbase2.h"
#include "slc_gla_linalg.h"
#include "slc_models.h"
#include "slc_gnu_num.h"
#include "slc_gka_kal.h"
#include "slc_kon_kal.h"
#include "slc_por_pf.h"

#include <vector>
#include <cmath>
#include <algorithm>
#include <numeric>
#include <limits>
#include <climits>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include "slc_gel_elem.h"

namespace simlev {

// op 55: Rechnungen des Dashboards, par[0] = Art (Beschreibung bei research_vec).
static bool rv_dash(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  const int art = rv_int_(fn, par, 0, 0, 14);
  switch (art) {
    case 0: {                                                     // Zahlungen je Tag: Summe über die Anlagen
      rv_lmin_(fn, "par", np, 3);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), a = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      rv_len_(fn, "par", np, 3 + a);
      rv_len_(fn, "out", nout, n + 2);
      rv_l tot = rv_n(0);
      for (int64_t j = 0; j < a; ++j) tot = tot + rv_i64_(fn, par, 3 + j, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, tot);
      std::vector<double> acc, nw;
      int64_t La = 0, nwarn = 0;
      const double* f = x;
      for (int64_t j = 0; j < a; ++j) {
        const int64_t Lb = (int64_t) par[3 + j];
        if (j == 0) acc.assign(f, f + Lb), La = Lb;
        else if (La == 0 || Lb == 0) acc.clear(), La = 0;
        else {                                                    // R: Wiederverwendung der kürzeren Länge
          const int64_t L = std::max(La, Lb);
          if (L % std::min(La, Lb) != 0) ++nwarn;
          nw.assign((size_t) L, 0.0);
          for (int64_t i = 0; i < L; ++i) {
            const double p = acc[(size_t) (i % La)], q = f[i % Lb];
            nw[(size_t) i] = p + q;
          }
          acc.swap(nw); La = L;
        }
        f += Lb;
      }
      const bool ok = a > 0 && La == n;
      bool ext = false;
      for (int64_t i = 0; i < n; ++i) {
        out[i] = ok ? acc[(size_t) i] : 0.0;
        if (i > 0 && !std::isnan(out[i]) && out[i] != 0) ext = true;
      }
      out[n] = ext ? 1 : 0; out[n + 1] = (double) nwarn;
      return true;
    }
    case 1:                                                       // Gesamtrendite: Index bzw. Endwert / Startwert
      rv_len_(fn, "par", np, 5); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
      if (par[1] != 0) out[0] = par[2] - 1;
      else { const double q = par[4] / par[3]; out[0] = q - 1; }
      return true;
    case 2: {                                                     // Volatilität p. a.: sd * sqrt(ppy)
      rv_len_(fn, "par", np, 3); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
      const double r = std::sqrt(par[2]);
      out[0] = par[1] * r;
      return true;
    }
    case 3: {                                                     // max(x) wie R
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 2);
      int leer = 0;
      out[0] = rv_dash_ext(nx, x, true, &leer); out[1] = leer;
      return true;
    }
    case 4: {                                                     // Startkapital: invested[1] - sum(Zahlungen am Starttag)
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
      const double s = sl_r_sum(nx, x, 0);
      out[0] = par[1] - s;
      return true;
    }
    case 5: {                                                     // rollierende Renditen, kalendergenau annualisiert
      // seit 1.7.0: Fenster in Jahren (par[2] > 0), D = max(1, round(365.25 Jahre)) Kalendertage; je Endzeile i
      // beginnt das Fenster bei der letzten Zeile j mit day[j] <= day[i] - D (bis 1.6.6 fest min(30, n / 10) Zeilen)
      // Titel: ganze Jahre (Einheit 2), sonst ganze Monate (1), sonst Kalendertage (0)
      rv_len_(fn, "par", np, 3);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), nr = n > 1 ? n - 1 : 0;
      rv_par_(fn, par, 2, par[2] > 0 && std::isfinite(par[2]), "(0, Inf)");
      rv_len_(fn, "x", nx, nr + n); rv_len_(fn, "out", nout, n + 5);
      const double D = std::max(1.0, sl_r_fround(DASH_TAGE_JAHR * par[2], 0));
      const double* day = x + nr;
      for (int64_t i = 0; i < n + 5; ++i) out[i] = SIMLEV_NA;
      out[0] = D; out[1] = 0; out[2] = 0;
      {
        const double m = DASH_MONATE_JAHR * par[2];
        if (m == std::floor(m) && std::fmod(m, (double) DASH_MONATE_JAHR) == 0) {
          out[3] = m / DASH_MONATE_JAHR; out[4] = 2;
        }
        else if (m == std::floor(m)) { out[3] = m; out[4] = 1; }
        else { out[3] = D; out[4] = 0; }
      }
      std::vector<double> g((size_t) n), G((size_t) n);
      if (n > 0) {
        g[0] = 1 + 0.0;
        for (int64_t i = 1; i < n; ++i) g[(size_t) i] = 1 + x[i - 1];
        sl_r_cumprod(n, g.data(), G.data());
      }
      int64_t j = -1, cnt = 0;
      for (int64_t i = 0; i < n; ++i) {
        while (j + 1 < i && day[j + 1] <= day[i] - D) ++j;
        if (j < 0 || !(day[j] <= day[i] - D)) continue;
        if (cnt == 0) out[1] = (double) (i + 1);
        const double a = G[(size_t) i], b = G[(size_t) j], q = a / b;
        const double dd = day[i] - day[j];
        const double e = DASH_TAGE_JAHR / dd, pw = sl_r_pow1(q, e), m1 = pw - 1;
        out[5 + cnt] = m1 * 100;
        ++cnt;
      }
      out[2] = (double) cnt;
      return true;
    }
    case 6: {                                                     // Monatsrenditen (Jahre x 12, zeilenweise)
      rv_len_(fn, "par", np, 3);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), ny = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 3 * n); rv_len_(fn, "out", nout, ny + 12 * ny);
      const double* r = x; const double* yr = x + n; const double* mo = x + 2 * n;
      std::vector<int64_t> key((size_t) n), idx((size_t) n);
      for (int64_t i = 0; i < n; ++i) {
        if (!(mo[i] >= 1 && mo[i] <= 12) || yr[i] != std::floor(yr[i]) || mo[i] != std::floor(mo[i])) return false;
        key[(size_t) i] = (int64_t) yr[i] * 12 + (int64_t) mo[i] - 1;
        idx[(size_t) i] = i;
      }
      std::stable_sort(idx.begin(), idx.end(), [&](int64_t p, int64_t q) { return key[(size_t) p] < key[(size_t) q]; });
      std::vector<double> yrs;
      for (int64_t i = 0; i < n; ++i) {
        const double y = yr[idx[(size_t) i]];
        if (yrs.empty() || yrs.back() != y) yrs.push_back(y);
      }
      if ((int64_t) yrs.size() != ny) return false;
      for (int64_t i = 0; i < ny; ++i) out[i] = yrs[(size_t) i];
      for (int64_t i = 0; i < 12 * ny; ++i) out[ny + i] = SIMLEV_NA;
      std::vector<double> v;
      int64_t row = -1;
      double cury = 0.0;
      for (int64_t i = 0; i < n;) {
        const int64_t k = key[(size_t) idx[(size_t) i]];
        v.clear();
        int64_t e = i;
        for (; e < n && key[(size_t) idx[(size_t) e]] == k; ++e) {
          const double q = r[idx[(size_t) e]];
          v.push_back(1 + q);
        }
        const double y = yr[idx[(size_t) i]];
        if (row < 0 || y != cury) { ++row; cury = y; }
        const double p = sl_r_prod((int64_t) v.size(), v.data(), 0), m1 = p - 1;
        out[ny + 12 * row + (k % 12)] = m1 * 100;
        i = e;
      }
      return true;
    }
    case 7: {                                                     // rollierende Korrelation zweier Renditereihen
      rv_len_(fn, "par", np, 2);
      const int64_t m = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 2 * m); rv_len_(fn, "out", nout, m + 3);
      const int64_t k = std::min<int64_t>(252, m / 4);
      const bool ok = m >= 40 && k >= 10;
      out[0] = (double) k; out[1] = ok ? 1 : 0;
      for (int64_t i = 2; i < m + 3; ++i) out[i] = SIMLEV_NA;
      if (!ok) return true;
      const double* rx = x; const double* ry = x + m;
      std::vector<double> t((size_t) m), c((size_t) m + 1);
      std::vector<double> sx((size_t) (m - k + 1)), sy(sx.size()), sxx(sx.size()), syy(sx.size()), sxy(sx.size());
      auto win = [&](std::vector<double>& o) {
        c[0] = 0;
        sl_r_cumsum(m, t.data(), c.data() + 1);
        for (int64_t j = 0; j <= m - k; ++j) o[(size_t) j] = c[(size_t) (j + k)] - c[(size_t) j];
      };
      for (int64_t i = 0; i < m; ++i) t[(size_t) i] = rx[i];
      win(sx);
      for (int64_t i = 0; i < m; ++i) t[(size_t) i] = ry[i];
      win(sy);
      for (int64_t i = 0; i < m; ++i) t[(size_t) i] = rx[i] * rx[i];
      win(sxx);
      for (int64_t i = 0; i < m; ++i) t[(size_t) i] = ry[i] * ry[i];
      win(syy);
      for (int64_t i = 0; i < m; ++i) t[(size_t) i] = rx[i] * ry[i];
      win(sxy);
      const double kd = (double) k;
      for (int64_t j = 0; j <= m - k; ++j) {
        const double a1 = kd * sxx[(size_t) j], a2 = sx[(size_t) j] * sx[(size_t) j];
        const double b1 = kd * syy[(size_t) j], b2 = sy[(size_t) j] * sy[(size_t) j];
        const double vx = a1 - a2, vy = b1 - b2;
        double rho = SIMLEV_NA;
        if (vx > 0 && vy > 0) {
          const double c1 = kd * sxy[(size_t) j], c2 = sx[(size_t) j] * sy[(size_t) j];
          const double z = c1 - c2, nn = std::sqrt(vx * vy);
          rho = z / nn;
          if (!std::isnan(rho)) rho = rho < -1 ? -1.0 : (rho > 1 ? 1.0 : rho);
        }
        out[3 + j] = rho;
      }
      double ra = SIMLEV_NA;
      if (std::sqrt(sl_r_var(m, rx)) > 0 && std::sqrt(sl_r_var(m, ry)) > 0) {
        sl_ctx cx; sl_ctx_init(&cx);
        int sd0 = 0;
        if (sl_r_cov(&cx, m, 1, m, rx, 1, m, ry, 4, 0, 1, 1, &ra, &sd0) != SL_OK) return false;
      }
      out[2] = ra;
      return true;
    }
    case 8: {                                                     // Tagesrenditen in Prozent, kleinste und größte
      rv_len_(fn, "par", np, 2);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, n); rv_len_(fn, "out", nout, n + 2);
      for (int64_t i = 0; i < n; ++i) out[i] = x[i] * 100;
      out[n] = rv_dash_ext(n, out, false, nullptr); out[n + 1] = rv_dash_ext(n, out, true, nullptr);
      return true;
    }
    case 9: {                                                     // Verteilung: Klassen wie hist(), Normaldichte
      rv_len_(fn, "par", np, 3);
      const int64_t n = rv_i64_(fn, par, 1, 1, RV_N_MAX), nb = rv_i64_(fn, par, 2, 0, RV_N_MAX), nbe = nb < 2 ? 2 : nb;
      rv_len_(fn, "x", nx, n + nb); rv_len_(fn, "out", nout, 4 + 2 * nbe - 1 + 200);
      const double* rt = x;
      const double lo = rv_dash_ext(n, rt, false, nullptr), hi = rv_dash_ext(n, rt, true, nullptr);
      double* br = out + 4;
      double* cnt = br + nbe;
      double* xs = cnt + (nbe - 1);
      double* yn = xs + 100;
      if (nb >= 2) for (int64_t i = 0; i < nb; ++i) br[i] = x[n + i];
      else { br[0] = lo; br[1] = hi == lo ? lo + 1 : hi; }
      // Toleranz wie hist.default: fuzz * median(diff) bei mehr als 5 Grenzen, diff(range(x)) bei höchstens 3,
      // sonst kleinste positive Klassenbreite
      std::vector<double> h((size_t) (nbe - 1)), fb((size_t) nbe);
      for (int64_t i = 0; i + 1 < nbe; ++i) h[(size_t) i] = br[i + 1] - br[i];
      double dd;
      if (nbe > 5) { if (sl_r_median(nbe - 1, h.data(), 0, 0, &dd) != SL_OK) return false; }
      else if (nbe <= 3) dd = hi - lo;
      else {
        std::vector<double> hp;
        for (double q : h) if (q > 0) hp.push_back(q);
        dd = rv_dash_ext((int64_t) hp.size(), hp.data(), false, nullptr);
      }
      const double did = 1e-7 * dd;
      fb[0] = br[0] + (-did);
      for (int64_t i = 1; i < nbe; ++i) fb[(size_t) i] = br[i] + did;
      for (int64_t i = 0; i + 1 < nbe; ++i) cnt[i] = 0;
      for (int64_t i = 0; i < n; ++i) {                          // .Call(C_BinCount, x, fuzzybreaks, right = TRUE, TRUE)
        const double v = rt[i];
        if (!std::isfinite(v)) continue;
        int64_t a = 0, b = nbe - 1;
        if (fb[(size_t) a] <= v && (v < fb[(size_t) b] || v == fb[(size_t) b])) {
          while (b - a >= 2) { const int64_t c = (a + b) / 2; if (v > fb[(size_t) c]) a = c; else b = c; }
          cnt[a] += 1;
        }
      }
      const double mu = sl_r_mean(n, rt), va = sl_r_var(n, rt), sd = va != va ? va : (va >= 0 ? std::sqrt(va) : NAN);
      out[0] = mu; out[1] = sd; out[2] = sd > 0 ? 1 : 0; out[3] = br[1] - br[0];
      // seq(lo, hi, length.out = 100) wie seq.default
      if (lo == hi) for (int i = 0; i < 100; ++i) xs[i] = lo;
      else {
        const double del = hi - lo;
        if (std::isfinite(del)) {
          const double by = del / 99;
          xs[0] = lo; xs[99] = hi;
          for (int i = 1; i < 99; ++i) xs[i] = lo + (double) i * by;
        } else {
          const double f4 = lo / 4, t4 = hi / 4, by = (t4 - f4) / 99;
          xs[0] = f4 * 4; xs[99] = t4 * 4;
          for (int i = 1; i < 99; ++i) xs[i] = (f4 + (double) i * by) * 4;
        }
      }
      sl_ctx cx; sl_ctx_init(&cx);
      if (sl_dnorm(&cx, 100, xs, mu, sd, 0, yn) != SL_OK) return false;
      const double nd = (double) n, bw = out[3];
      for (int i = 0; i < 100; ++i) { const double t1 = yn[i] * nd; yn[i] = t1 * bw; }
      return true;
    }
    case 10: {                                                    // Beträge: Einheit und Stellen (format_amount)
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, rv_n(4) * nx);
      const bool s3 = par[1] != 0;
      for (int64_t i = 0; i < nx; ++i) {
        double o[4];
        rv_dash_betrag(x[i], s3, o);
        out[i] = o[0]; out[nx + i] = o[1]; out[2 * nx + i] = o[2]; out[3 * nx + i] = o[3];
      }
      return true;
    }
    case 11: {                                                    // Strategievergleich: Werte, Differenz, Wertung
      rv_len_(fn, "par", np, 1); rv_len_(fn, "x", nx, 8); rv_len_(fn, "out", nout, 16);
      static const bool lower_better[4] = {false, true, true, false};
      for (int s = 0; s < 2; ++s)
        for (int i = 0; i < 4; ++i) {
          const double v = x[4 * s + i];
          out[4 * s + i] = i < 3 ? (v * 100) : v;
        }
      for (int i = 0; i < 4; ++i) {
        const double a = out[i], b = out[4 + i], d = a - b;
        const bool better = lower_better[i] ? d < 0 : d > 0;
        out[8 + i] = d;
        out[12 + i] = (!std::isfinite(d) || sl_r_fround(d, 2) == 0) ? 0 : (better ? 1 : 2);
      }
      return true;
    }
    case 12: {                                                    // Linien je Vorzeichen mit Übergang an der Nulllinie
      // seit 1.7.0: zwischen zwei endlichen Werten verschiedener Klasse (>= 0 bzw. < 0) ein Punkt auf der Nulllinie,
      // linear in x: t = x_i + (x_{i+1} - x_i) v_i / (v_i - v_{i+1}); beide Linien enthalten ihn. Werte der anderen
      // Klasse und fehlende Werte als NaN (Linie unterbrochen).
      rv_len_(fn, "par", np, 2);
      const int64_t m = rv_i64_(fn, par, 1, 0, RV_N_MAX), cap = m > 0 ? 2 * m - 1 : 0;
      rv_len_(fn, "x", nx, 2 * m); rv_len_(fn, "out", nout, 1 + 3 * cap);
      const double* xs = x; const double* v = x + m;
      double* X = out + 1; double* P = X + cap; double* N = P + cap;
      int64_t k = 0;
      for (int64_t i = 0; i < m; ++i) {
        const double vi = v[i];
        X[k] = xs[i];
        P[k] = vi >= 0 ? vi : NAN;
        N[k] = vi < 0 ? vi : NAN;
        ++k;
        if (i + 1 < m && std::isfinite(vi) && std::isfinite(v[i + 1]) && ((vi >= 0) != (v[i + 1] >= 0))) {
          const double t = xs[i] + (xs[i + 1] - xs[i]) * (vi / (vi - v[i + 1]));
          X[k] = t; P[k] = 0.0; N[k] = 0.0;
          ++k;
        }
      }
      for (int64_t i = k; i < cap; ++i) { X[i] = NAN; P[i] = NAN; N[i] = NAN; }
      out[0] = (double) k;
      return true;
    }
    case 13: {                                                    // Ausschnitt der Zielplanung (plot von planning_goal)
      // seit 1.7.0: Gitterwerte von min(goal / 20, sv / 2) bis max(3 goal, 2 sv), bei goal <= 0 von sv / 20 bis 3 sv;
      // nur Werte > 0 (log10); liegt keiner im Ausschnitt, alle Werte > 0. out n: 1 gezeichnet, 0 nicht
      rv_len_(fn, "par", np, 4);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, n); rv_len_(fn, "out", nout, n);
      const double goal = par[2], sv = par[3];
      const double lo = goal > 0 ? std::min(goal / GOAL_PLOT_TEIL, sv / 2) : sv / GOAL_PLOT_TEIL;
      const double hi = goal > 0 ? std::max(3 * goal, 2 * sv) : 3 * sv;
      int64_t nk = 0;
      for (int64_t i = 0; i < n; ++i) { const bool k = x[i] >= lo && x[i] <= hi && x[i] > 0; out[i] = k ? 1 : 0; nk += k; }
      if (nk == 0) for (int64_t i = 0; i < n; ++i) out[i] = x[i] > 0 ? 1 : 0;
      return true;
    }
    case 14: {                                                    // Zeile der Linie beim besten Wert (Hebeltabelle)
      // seit 1.7.0: par = (14, n, Richtung 0 größer besser / 1 kleiner besser / 2 ohne); out 1: erste Zeile mit dem
      // größten bzw. kleinsten Wert (1-basiert; NaN zählt nicht), 0 ohne Richtung oder ohne Wert
      rv_len_(fn, "par", np, 3);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      const int r = rv_int_(fn, par, 2, 0, 2);
      rv_len_(fn, "x", nx, n); rv_len_(fn, "out", nout, 1);
      int64_t best = -1;
      if (r != 2)
        for (int64_t i = 0; i < n; ++i) {
          if (std::isnan(x[i])) continue;
          if (best < 0 || (r == 0 ? x[i] > x[best] : x[i] < x[best])) best = i;
        }
      out[0] = (double) (best + 1);
      return true;
    }
    default:
      return false;
  }
}

// op 56: uebrige Rechnungen des Bootstraps (bootstrap, bootstrap_validate, bootstrap_study, bootstrap_study_metrics,
// .resolve_auto), par[0] = Art (Beschreibung bei research_vec). Rechenfolge wie der R-Rumpf mit denselben Bausteinen:
// sum() und cumprod() ueber sl_r_sum / sl_r_cumprod, ^ ueber sl_r_pow1, quantile() ueber sl_r_quantile (Typ 7),
// round() ueber sl_r_fround, max() wie R (bst_max2), log() ueber sl_r_log1, Blocklaenge ueber rv_block_length (op 31).
static bool rv_boot(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_boot";
  rv_lmin_(fn, "par", np, 1);
  const int art = rv_int_(fn, par, 0, 0, 7);
  switch (art) {
    case 0: {                                                     // Gewichte: w / sum(w) * length(w)
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
      const double s = sl_r_sum(nx, x, 0), n = (double) nx;
      for (int64_t i = 0; i < nx; ++i) out[i] = x[i] / s * n;
      return true;
    }
    case 1: {                                                     // Versuche, Erfolge, ungueltige, Anteil, Prozent
      rv_len_(fn, "par", np, 2);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 2 * n); rv_len_(fn, "out", nout, 5);
      const double st = sl_r_sum(n, x, 0);
      int64_t nok = 0;
      for (int64_t i = 0; i < n; ++i) if (x[n + i] != 0) ++nok;
      const double ok = (double) nok, null = st - ok, ko = null / st;
      out[0] = st; out[1] = ok; out[2] = null; out[3] = ko; out[4] = 100 * ko;
      return true;
    }
    case 2: {                                                     // haeufigste Laenge, bei Gleichstand die kleinste
      rv_len_(fn, "par", np, 1); rv_lmin_(fn, "x", nx, 1); rv_len_(fn, "out", nout, 1);
      std::vector<double> v(x, x + nx);
      std::sort(v.begin(), v.end());
      double best = v[0];
      int64_t nbest = 0;
      for (int64_t i = 0; i < nx;) {
        int64_t j = i;
        while (j < nx && v[(size_t) j] == v[(size_t) i]) ++j;
        if (j - i > nbest) nbest = j - i, best = v[(size_t) i];
        i = j;
      }
      out[0] = best;
      return true;
    }
    case 3: {                                                     // Kennzahlen: Drawdown-Quantile 0,5/0,9, Handel
      rv_len_(fn, "par", np, 4); rv_len_(fn, "out", nout, 4);
      const int64_t nd = rv_i64_(fn, par, 1, 0, RV_N_MAX), nb = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      const int64_t ns = rv_i64_(fn, par, 3, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, nd + nb + ns);
      bool na = false;
      for (int64_t i = 0; i < nd; ++i) if (x[i] != x[i]) { na = true; break; }
      out[0] = out[1] = SIMLEV_NA; out[3] = na ? 1 : 0;
      if (!na && nd > 0) {
        const double p[2] = {0.5, 0.9};
        if (sl_r_quantile(nd, x, 2, p, 7, out) != SL_OK) return false;
      }
      out[2] = sl_r_sum(nb, x + nd, 0) + sl_r_sum(ns, x + nd + nb, 0);
      return true;
    }
    case 4: {                                                     // Niveau einer Rate in Prozent p. a. ueber Kalendertage
      rv_len_(fn, "par", np, 2);
      const int64_t m = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 2 * m + 1); rv_len_(fn, "out", nout, m + 1);
      const double* t = x + m;
      std::vector<double> f((size_t) m + 1);
      f[0] = 1;
      for (int64_t i = 0; i < m; ++i) f[(size_t) i + 1] = sl_r_pow1(1 + x[i] / 100, (t[i + 1] - t[i]) / 365.25);
      sl_r_cumprod(m + 1, f.data(), out);
      return true;
    }
    case 5: {                                                     // automatische Blocklaenge (.resolve_auto)
      rv_len_(fn, "par", np, 4); rv_len_(fn, "out", nout, 1);
      const int64_t T = rv_i64_(fn, par, 1, 0, RV_N_MAX), k = rv_i64_(fn, par, 2, 1, RV_N_MAX);
      const int spalte = rv_int_(fn, par, 3, 0, 1);
      rv_len_(fn, "x", nx, rv_n(T) * k);
      std::vector<double> l((size_t) nx), b((size_t) (2 * k));
      for (int64_t i = 0; i < nx; ++i) l[(size_t) i] = sl_r_log1(x[i]);
      double mx = 0;
      for (int tr = 0; tr < 2; ++tr) {
        rv_block_length(T, k, l.data(), tr, true, b.data());
        for (int64_t j = 0; j < k; ++j) {
          const double v = b[(size_t) (2 * j + spalte)];
          mx = (tr == 0 && j == 0) ? v : bst_max2(mx, v);
        }
      }
      out[0] = bst_max2(1.0, sl_r_fround(mx, 0));
      return true;
    }
    case 6: {                                                     // Stichprobenmittel (Mittelregel), Drift garch
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 1); rv_lmin_(fn, "x", nx, 1);
      out[0] = slc_mean_ix(nx, x, NULL);
      return true;
    }
    case 7: {                                                     // Prüfung des Verfahrens reset (sl_boot_reset_check)
      rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 3);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), k = rv_i64_(fn, par, 2, 0, INT32_MAX);
      rv_len_(fn, "x", nx, rv_n(n) * k);
      int code = 0, col = 0;
      int64_t row = 0;
      if (sl_boot_reset_check(nullptr, n, (int) k, nx, x, nullptr, &code, &row, &col) != SL_OK) return false;
      out[0] = code; out[1] = (double) row; out[2] = col;
      return true;
    }
    default:
      return false;
  }
}

// op 57: uebrige Rechnungen der Entnahme (withdrawal_rule, withdrawal_simulation, withdrawal_max_rate, .annual_real,
// summary(), print() eines Horizonts, .wd_tariff_par), par[0] = Art (Beschreibung bei research_vec). Rechenfolge wie
// der R-Rumpf mit denselben Bausteinen: sum() ueber sl_r_sum, prod() ueber sl_r_prod, ^ ueber sl_r_pow1, mean() ganzer
// Zahlen ueber sl_r_mean_int, median() ueber sl_r_median, quantile() ueber sl_r_quantile (Typ 7), max() wie R
// (bst_max2), pmax() mit fester Zahl (bst_pmax), min(na.rm = TRUE) wie R (erster kleinster Wert).
static bool rv_wd(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_wd";
  rv_lmin_(fn, "par", np, 1);
  const int art = rv_int_(fn, par, 0, 0, 15);
  switch (art) {
    case 0: {                                                     // exp_return-Standard aus stock_share
      rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
      const double s = par[1];
      out[0] = 5.0 * s / 100 + 1.9 * (1 - s / 100);
      return true;
    }
    case 1: {                                                     // Anschaffungskosten der offenen Lots
      rv_lmin_(fn, "par", np, 3);
      const int64_t na = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "par", np, 3 + na); rv_len_(fn, "out", nout, 2);
      rv_l nlc = rv_n(0);
      for (int64_t a = 0; a < na; ++a) nlc = nlc + rv_i64_(fn, par, 3 + a, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 3 * nlc + na);
      const int64_t nl = nlc.v;
      const double *u = x, *p = x + nl, *vp = x + 2 * nl, *cash = x + 3 * nl;
      std::vector<double> bs((size_t) na), up;
      int64_t o = 0;
      for (int64_t a = 0; a < na; ++a) {
        const int64_t k = (int64_t) par[3 + a];
        up.assign((size_t) k, 0.0);
        for (int64_t i = 0; i < k; ++i) up[(size_t) i] = u[o + i] * p[o + i];
        bs[(size_t) a] = sl_r_sum(k, up.data(), 0) + sl_r_sum(k, vp + o, 0) + cash[a];
        o += k;
      }
      const double basis = sl_r_sum(na, bs.data(), 0);
      out[0] = basis; out[1] = 100 * basis / par[2];
      return true;
    }
    case 2: {                                                     // Anschaffungskosten aus Einzahlungen
      rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 2);
      std::vector<double> f((size_t) nx);
      for (int64_t i = 0; i < nx; ++i) f[(size_t) i] = bst_pmax(x[i], 0);
      const double inv = par[1] + sl_r_sum(nx, f.data(), 0);
      out[0] = inv; out[1] = 100 * inv / par[2];
      return true;
    }
    case 3: {                                                     // alle gleich mit Toleranz (wie all(), NA moeglich)
      rv_len_(fn, "par", np, 2); rv_lmin_(fn, "x", nx, 1); rv_len_(fn, "out", nout, 2);
      bool falsch = false, na = false;
      for (int64_t i = 0; i < nx; ++i) {
        const double d = std::fabs(x[i] - x[0]);
        if (d != d) na = true; else if (!(d < par[1])) falsch = true;
      }
      out[0] = falsch ? 0 : (na ? SIMLEV_NA : 1);
      out[1] = x[0] / 2;
      return true;
    }
    case 4: {                                                     // Rest des Sparer-Pauschbetrags im ersten Planjahr
      rv_len_(fn, "par", np, 3); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 2);
      const bool used = par[2] > 0;
      out[0] = used ? bst_max2(0, par[1] - par[2]) : -1;
      out[1] = used ? 1 : 0;
      return true;
    }
    case 5: {                                                     // Inflation p. a. als Faktor je Periode
      rv_len_(fn, "par", np, 3); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
      out[0] = sl_r_pow1(1 + par[1] / 100, 1 / par[2]);
      return true;
    }
    case 6: {                                                     // Einkommen je Planjahr
      rv_len_(fn, "par", np, 3);
      const int64_t n = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 3 * n);
      rv_par_(fn, par, 1, par[1] == (double) nout, "{Länge von out}");
      const double ny = par[1];
      std::vector<slc_sum> so((size_t) nout);                  // Summen je Jahr nach der Summenregel
      for (int64_t e = 0; e < n; ++e) {
        const double s1 = bst_max2(1, std::ceil(x[e])), e1 = bst_min2(ny, std::floor(x[n + e]));
        if (!(s1 <= e1)) continue;
        for (int64_t k = (int64_t) s1; k <= (int64_t) e1; ++k) so[(size_t) (k - 1)] += x[2 * n + e];
      }
      for (int64_t k = 0; k < nout; ++k) out[k] = so[(size_t) k];
      return true;
    }
    case 7: {                                                     // Erschoepfungsjahr, Erfolg bis zum Horizont
      rv_len_(fn, "par", np, 4);
      const double ppy = par[1];
      const int64_t m = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      const bool mit_h = par[3] != 0;
      rv_len_(fn, "x", nx, mit_h ? 2 * m : m); rv_len_(fn, "out", nout, mit_h ? 4 * m : m);
      for (int64_t i = 0; i < m; ++i) {
        const double dy = std::ceil(x[i] / ppy);
        out[i] = dy;
        if (!mit_h) continue;
        const double H = x[m + i];
        const bool nd = dy != dy, frueh = !nd && dy <= H;
        out[m + i] = (nd || dy > H) ? 1 : 0;
        out[2 * m + i] = frueh ? 1 : 0;
        out[3 * m + i] = frueh ? dy : SIMLEV_NA;
      }
      return true;
    }
    case 8: {                                                     // Schritt der Bisektion
      rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 2); rv_len_(fn, "out", nout, 2);
      out[0] = (x[1] - x[0] > par[1]) ? 1 : 0;
      out[1] = (x[0] + x[1]) / 2;
      return true;
    }
    case 9: {                                                     // Pfade, deren Horizont das Jahr y enthaelt
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, nx);
      for (int64_t i = 0; i < nx; ++i) out[i] = x[i] >= par[1] ? 1 : 0;
      return true;
    }
    case 10: {                                                    // min(x, na.rm = TRUE)
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 2);
      double s = INFINITY;
      bool upd = false;
      for (int64_t i = 0; i < nx; ++i) {
        if (x[i] != x[i]) continue;
        if (!upd || x[i] < s) { s = x[i]; upd = true; }
      }
      out[0] = s; out[1] = upd ? 0 : 1;
      return true;
    }
    case 11: {                                                    // Kennzahlen gezogener Laufzeiten
      rv_len_(fn, "par", np, 1); rv_lmin_(fn, "x", nx, 1); rv_len_(fn, "out", nout, 5);
      std::vector<int64_t> d((size_t) nx);
      double mn = x[0], mx = x[0];
      for (int64_t i = 0; i < nx; ++i) {
        if (!(x[i] == std::floor(x[i])) || std::fabs(x[i]) > 9.0e15) return false;
        d[(size_t) i] = (int64_t) x[i];
        if (x[i] < mn) mn = x[i];
        if (x[i] > mx) mx = x[i];
      }
      out[0] = sl_r_mean_int(nx, d.data());
      if (sl_r_median(nx, x, 0, 0, out + 1) != SL_OK) return false;
      const double p = 0.9;
      if (sl_r_quantile(nx, x, 1, &p, 7, out + 2) != SL_OK) return false;
      out[3] = mn; out[4] = mx;
      return true;
    }
    case 12: {                                                    // Kirchensteuer als Anteil (NaN = keine Angabe)
      rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
      const double ct = par[1];
      out[0] = (ct == ct && ct > 0) ? ct / 100 : 0;
      return true;
    }
    case 13: {                                                    // Satz der Abgeltungsteuer mit Kirchensteuer
      rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
      out[0] = 0.25 / (1 + 0.25 * par[1]);
      return true;
    }
    case 14: {                                                    // reale Renditen bzw. Jahresprodukte
      rv_len_(fn, "par", np, 4);
      const int64_t nr = rv_i64_(fn, par, 1, 0, RV_N_MAX), nc = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      const int64_t ppy = rv_i64_(fn, par, 3, 1, RV_N_MAX);
      rv_len_(fn, "x", nx, rv_n(2) * nr * nc);
      const int64_t ny = ppy == 1 ? nr : nr / ppy;
      rv_len_(fn, "out", nout, ny * nc);
      std::vector<double> real((size_t) (nr * nc));
      for (int64_t i = 0; i < nr * nc; ++i) real[(size_t) i] = x[i] / x[nr * nc + i];
      if (ppy == 1) {
        for (int64_t i = 0; i < nr * nc; ++i) out[i] = real[(size_t) i];
        return true;
      }
      for (int64_t j = 0; j < nc; ++j)
        for (int64_t y = 0; y < ny; ++y) out[y + ny * j] = sl_r_prod(ppy, real.data() + j * nr + y * ppy, 0);
      return true;
    }
    case 15: {                                                    // Konsumzeilen der Zusammenfassung (seit 1.7.0)
      rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0);
      const int64_t last = rv_i64_(fn, par, 1, 1, RV_N_MAX);
      int64_t m = 0;
      std::vector<double> y{1.0};
      for (int64_t j = 10; j < last; j += 10) y.push_back((double) j);
      if (last > 1) y.push_back((double) last);
      m = (int64_t) y.size();
      rv_lmin_(fn, "out", nout, m + 1);
      out[0] = (double) m;
      for (int64_t i = 0; i < nout - 1; ++i) out[i + 1] = i < m ? y[(size_t) i] : 0.0;
      return true;
    }
    default:
      return false;
  }
}

static bool rv_dep(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dep";
  rv_lmin_(fn, "par", np, 1);
  const int art = rv_int_(fn, par, 0, 0, 14);
  switch (art) {
    case 0: {                                                     // .pobs: rank(x, "average") / (n + 1)
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
      std::vector<double> v, rk;
      std::vector<int64_t> pos;
      for (int64_t i = 0; i < nx; ++i) if (x[i] == x[i]) { v.push_back(x[i]); pos.push_back(i); }
      const int64_t m = (int64_t) v.size();
      rk.resize((std::size_t) m);
      if (m > 0 && sl_r_rank(m, v.data(), 0, rk.data()) != 0) return false;
      double nxt = (double) m;                                    // NA zuletzt in ihrer Reihenfolge (na.last = TRUE)
      for (int64_t i = 0; i < nx; ++i) out[i] = -1;
      for (int64_t q = 0; q < m; ++q) out[pos[(std::size_t) q]] = rk[(std::size_t) q];
      for (int64_t i = 0; i < nx; ++i) if (out[i] == -1 && x[i] != x[i]) out[i] = ++nxt;
      const double d = (double) (nx + 1);
      for (int64_t i = 0; i < nx; ++i) out[i] = out[i] / d;
      return true;
    }
    case 1: {                                                     // Vergleich mit einer Schwelle: 0 x >= s, 1 x < s
      rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, nx);
      rv_par_(fn, par, 2, par[2] == 0 || par[2] == 1, "{0, 1}");
      for (int64_t i = 0; i < nx; ++i)
        out[i] = x[i] != x[i] ? SIMLEV_NA : ((par[2] == 0 ? x[i] >= par[1] : x[i] < par[1]) ? 1.0 : 0.0);
      return true;
    }
    case 2: {                                                     // cut(x, breaks) als Code (0 = NA)
      rv_len_(fn, "par", np, 5);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), nb = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, n + nb); rv_len_(fn, "out", nout, n);
      std::vector<double> b(x + n, x + n + nb);
      std::sort(b.begin(), b.end());
      sl_r_bincode(n, x, nb, b.data(), par[3] != 0, par[4] != 0, out);
      for (int64_t i = 0; i < n; ++i) if (out[i] != out[i]) out[i] = 0;
      return true;
    }
    case 3: {                                                     // Zeilen je Klasse 1..nl (Code 0 = NA zaehlt nicht)
      rv_len_(fn, "par", np, 2);
      const int64_t nl = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "out", nout, nl);
      for (int64_t j = 0; j < nl; ++j) out[j] = 0;
      for (int64_t i = 0; i < nx; ++i) {
        const double c = x[i];
        if (c >= 1 && c <= (double) nl && c == std::floor(c)) out[(int64_t) c - 1] += 1;
      }
      return true;
    }
    case 4: {                                                     // max(sd(y), 1e-12) wie R
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 1);
      const double s = rv_sd(nx, x);
      out[0] = s != s ? s : (s >= DEP_S_MIN ? s : DEP_S_MIN);
      return true;
    }
    case 5: {                                                     // min(max(2, Blocklaenge von |y - mean(y)|), n / 10)
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 1);
      double pw[2];
      rv_block_length(nx, 1, x, 1, false, pw);
      double b = pw[0];
      if (b == b) b = b > 2 ? b : 2.0;
      const double h = (double) nx / 10;
      out[0] = b != b ? b : (h < b ? h : b);
      return true;
    }
    case 6: {                                                     // log(M) bzw. diff(log(M)) je Spalte
      rv_len_(fn, "par", np, 4);
      const int64_t nr = rv_i64_(fn, par, 1, 0, RV_N_MAX), nc = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      const bool dif = par[3] != 0;
      rv_len_(fn, "x", nx, rv_n(nr) * nc);
      rv_len_(fn, "out", nout, dif ? (nr > 0 ? nr - 1 : 0) * nc : nr * nc);
      if (!dif) {
        for (int64_t i = 0; i < nx; ++i) out[i] = sl_r_log1(x[i]);
        return true;
      }
      for (int64_t j = 0; j < nc; ++j)
        for (int64_t i = 0; i + 1 < nr; ++i) {
          const double a = sl_r_log1(x[i + 1 + nr * j]), b = sl_r_log1(x[i + nr * j]);
          out[i + (nr - 1) * j] = a - b;
        }
      return true;
    }
    case 7: {                                                     // Laeufe von TRUE mit Laenge >= min_run (rle)
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1 + rv_n(3) * nx);
      const double mr = par[1];
      int64_t m = 0, i = 0;
      double* st = out + 1; double* en = out + 1 + nx; double* ln = out + 1 + 2 * nx;
      for (int64_t q = 1; q < nout; ++q) out[q] = 0;
      while (i < nx) {
        int64_t j = i;
        while (j + 1 < nx && (x[j + 1] != 0) == (x[i] != 0)) ++j;
        const double len = (double) (j - i + 1);
        if (x[i] != 0 && len >= mr) { st[m] = (double) (i + 1); en[m] = (double) (j + 1); ln[m] = len; ++m; }
        i = j + 1;
      }
      out[0] = (double) m;
      return true;
    }
    case 8: {                                                     // Vine: loglik, Parameter, AIC, BIC
      rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 4);
      const int64_t ne = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 2 * ne);
      const double ll = sl_r_sum(ne, x, 0);
      slc_sum k = 0;
      for (int64_t i = 0; i < ne; ++i) k += x[ne + i];
      out[0] = ll; out[1] = k;
      out[2] = 2 * k - 2 * ll;
      out[3] = sl_r_log1(par[2]) * k - 2 * ll;
      return true;
    }
    case 9: {                                                     // Viterbi-Pfad aus lB, log(A), log(p0)
      rv_len_(fn, "par", np, 3);
      const int64_t T = rv_i64_(fn, par, 1, 1, RV_N_MAX), k = rv_i64_(fn, par, 2, 1, INT_MAX);
      rv_len_(fn, "x", nx, rv_n(T) * k + rv_n(k) * k + k); rv_len_(fn, "out", nout, T + 1);
      std::vector<double> lA((std::size_t) (k * k)), lp((std::size_t) k);
      for (int64_t q = 0; q < k * k; ++q) lA[(std::size_t) q] = sl_r_log1(x[T * k + q]);
      for (int64_t q = 0; q < k; ++q) lp[(std::size_t) q] = sl_r_log1(x[T * k + k * k + q]);
      bool nan = false;
      for (int64_t q = 0; q < T * k && !nan; ++q) nan = x[q] != x[q];
      for (double v : lA) nan = nan || v != v;
      for (double v : lp) nan = nan || v != v;
      for (int64_t t = 0; t < T; ++t) out[t] = 0;
      out[T] = nan ? 1.0 : 0.0;
      if (nan) return true;
      std::vector<int32_t> path((std::size_t) T);
      sl_ctx cx; sl_ctx_init(&cx);
      if (sl_hmm_viterbi(&cx, T, (int) k, T * k, x, (int64_t) lA.size(), lA.data(), lp.data(), path.data()) !=
          SL_OK)
        return false;
      for (int64_t t = 0; t < T; ++t) out[t] = path[(std::size_t) t];
      return true;
    }
    case 10: {                                                    // which.max (1-basiert, 0 = kein Wert)
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 1);
      int64_t w = -1;
      for (int64_t i = 0; i < nx; ++i) if (x[i] == x[i] && (w < 0 || x[i] > x[w])) w = i;
      out[0] = (double) (w + 1);
      return true;
    }
    case 11: {                                                    // cut(seq_len(T), k): Klassen, Code 1 = cut scheitert
      rv_len_(fn, "par", np, 3);
      const int64_t T = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      const double k = par[2];
      rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, T + 1);
      for (int64_t t = 0; t < T; ++t) out[t] = 0;
      out[T] = 1;
      if (T < 1 || !(k >= 2) || !(k + 1 < 2147483648.0)) return true;
      const int64_t nb = (int64_t) (k + 1);
      std::vector<double> v((std::size_t) T), br((std::size_t) nb);
      for (int64_t t = 0; t < T; ++t) v[(std::size_t) t] = (double) (t + 1);
      int leer = 0;
      if (sl_r_cut_n(T, v.data(), nb, 1, 0, br.data(), out, &leer) != SL_CUT_OK || leer) {
        for (int64_t t = 0; t < T; ++t) out[t] = 0;
        return true;
      }
      out[T] = 0;
      return true;
    }
    case 12: {                                                    // order(x) (stabil, fehlende zuletzt)
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
      std::vector<int64_t> o((std::size_t) nx);
      int64_t no = 0;
      const int dec = 0;
      if (nx > 0 && (slc_r_order(nx, 1, x, &dec, 1, o.data(), &no) != SL_OK || no != nx)) return false;
      for (int64_t i = 0; i < nx; ++i) out[i] = (double) o[(std::size_t) i];
      return true;
    }
    case 13: {                                                    // min() bzw. max() wie R
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
      rv_par_(fn, par, 1, par[1] == 0 || par[1] == 1, "{0, 1}");
      out[0] = rv_dep_rminmax(nx, x, par[1] != 0);
      return true;
    }
    case 14: {                                                    // copula_fit criterion bic_aic (seit 1.7.1)
      // x = (AIC je Familie, BIC je Familie), par[1] = Zahl m der Familien; out[0] = 1 Unabhaengigkeit (keine Familie
      // mit BIC unter 0, dem Kriterium der Unabhaengigkeit; wie SL_COP_BIC_AIC in sl_vine_fit), sonst 0;
      // out[1 ...] = order(AIC) (stabil, fehlende zuletzt)
      rv_len_(fn, "par", np, 2);
      const int64_t m = rv_i64_(fn, par, 1, 1, RV_N_MAX);
      rv_len_(fn, "x", nx, 2 * m); rv_len_(fn, "out", nout, m + 1);
      bool ind = true;
      for (int64_t i = 0; i < m; ++i) if (x[m + i] < 0) ind = false;
      std::vector<int64_t> o((std::size_t) m);
      int64_t no = 0;
      const int dec = 0;
      if (slc_r_order(m, 1, x, &dec, 1, o.data(), &no) != SL_OK || no != m) return false;
      out[0] = ind ? 1.0 : 0.0;
      for (int64_t i = 0; i < m; ++i) out[1 + i] = (double) o[(std::size_t) i];
      return true;
    }
    default:
      return false;
  }
}

// op 59: uebrige Rechnungen von deep_analysis, data_prep und den gemeinsamen Hilfen, par[0] = Art (Beschreibung bei
// research_vec). Bausteine wie in R: x ^ y ueber sl_r_pow1, .cagr_q ueber sl_cagr_q, sum() ueber sl_r_sum, colMeans()
// ueber sl_r_colsums, cummax() ueber sl_r_cummax, min()/max() wie R ueber rv_dep_rminmax; Bedingungen mit && wie R
// (FALSE vor NA).
static bool rv_da(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_da";
  rv_lmin_(fn, "par", np, 1);
  const int art = rv_int_(fn, par, 0, 0, 10);
  switch (art) {
    case 0: {                                                     // .da_deflate: Faktor und reale Reihen
      rv_len_(fn, "par", np, 6);
      const int64_t n = rv_i64_(fn, par, 1, 1, RV_N_MAX);
      rv_par_(fn, par, 2, par[2] == 0 || par[2] == (double) n, "{0, par[1]}");
      rv_par_(fn, par, 3, par[3] == 0 || par[3] == (double) n, "{0, par[1]}");
      rv_par_(fn, par, 4, par[4] == 0 || par[4] == (double) n, "{0, par[1]}");
      const int64_t nc = (int64_t) par[2], nw = (int64_t) par[3], nf = (int64_t) par[4];
      rv_len_(fn, "x", nx, 2 * n + nc + nw + nf); rv_len_(fn, "out", nout, 2 + 2 * n + nw + nf);
      const double* d = x; const double* c = x + n; const double* v = c + nc; const double* w = v + n;
      const double* fl = w + nw;
      double* f = out + 2;
      if (nc == 0) {
        const double b = 1 + par[5] / 100;
        for (int64_t i = 0; i < n; ++i) f[i] = sl_r_pow1(b, (d[i] - d[0]) / 365.25);
      } else {
        for (int64_t i = 0; i < n; ++i) f[i] = c[i];
      }
      bool na = false;
      int64_t k = 0;
      for (int64_t i = 0; i < n; ++i) {
        if (f[i] != f[i]) na = true;
        else if (k == 0) k = i + 1;
      }
      for (int64_t q = 2 + n; q < nout; ++q) out[q] = 0;
      out[0] = na ? 1.0 : 0.0; out[1] = (double) k;
      if (na) return true;
      const double c0 = f[0];
      for (int64_t i = 0; i < n; ++i) f[i] = f[i] / c0;
      double* o = out + 2 + n;
      for (int64_t i = 0; i < n; ++i) o[i] = v[i] / f[i];
      for (int64_t i = 0; i < nw; ++i) o[n + i] = w[i] / f[i];
      for (int64_t i = 0; i < nf; ++i) o[n + nw + i] = fl[i] / f[i];
      return true;
    }
    case 1: {                                                     // .da_mwrr: CAGR oder Eingaben von .xirr_rate
      rv_len_(fn, "par", np, 4);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), nf = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 2 * n + nf); rv_len_(fn, "out", nout, 5 + 2 * n);
      const double* d = x; const double* w = x + n; const double* fl = w + n;
      const double start = par[3];
      double* t = out + 5; double* a = out + 5 + n;
      for (int64_t q = 0; q < nout; ++q) out[q] = 0;
      out[1] = SIMLEV_NA;
      if (n < 2) return true;                                     // Code 0: NA
      for (int64_t i = 0; i < n; ++i) t[i] = (d[i] - d[0]) / 365.25;
      const double horizon = t[n - 1], end = w[n - 1];
      out[2] = horizon; out[3] = end;
      int64_t m = 0;
      for (int64_t i = 1; i < n; ++i) {
        const double z = nf == n ? fl[i] : 0.0;
        if (z == z && z != 0) { t[m] = t[i]; a[m] = z; ++m; }
      }
      if (m == 0) {
        for (int64_t i = 0; i < n; ++i) t[i] = 0;
        const double c[3] = {start, horizon, end};
        bool falsch = false, na = false;
        for (int q = 0; q < 3; ++q) {
          if (c[q] != c[q]) na = true;
          else if (!(q < 2 ? c[q] > 0 : c[q] >= 0)) falsch = true;
        }
        if (falsch) return true;                                  // Code 0: NA
        if (na) { out[0] = 3; return true; }                      // Code 3: Bedingung NA (Fehler von if)
        out[0] = 1; out[1] = sl_cagr_q(end / start, horizon);
        return true;
      }
      for (int64_t q = m; q > 0; --q) { t[q] = t[q - 1]; a[q] = a[q - 1]; }
      t[0] = 0; a[0] = start;
      for (int64_t q = m + 1; q < n; ++q) { t[q] = 0; a[q] = 0; }
      out[0] = 2; out[4] = (double) (m + 1);                      // Code 2: .xirr_rate mit m + 1 Zahlungen
      return true;
    }
    case 2: {                                                     // sum(buys) + sum(sells)
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
      const int64_t nb = rv_i64_(fn, par, 1, 0, (double) nx);
      out[0] = sl_r_sum(nb, x, 0) + sl_r_sum(nx - nb, x + nb, 0);
      return true;
    }
    case 3: {                                                     // colMeans(M[, 1:12], na.rm = TRUE)
      rv_len_(fn, "par", np, 2);
      const int64_t nr = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "out", nout, 12); rv_len_(fn, "x", nx, 12 * nr);
      slc_r_colsums(nr, 12, x, 1, 1, out);
      return true;
    }
    case 4: {                                                     // v / cummax(v) - 1
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
      sl_r_cummax(nx, x, out);
      for (int64_t i = 0; i < nx; ++i) out[i] = x[i] / out[i] - 1;
      return true;
    }
    case 5: {                                                     // Zeitraum von series_align
      rv_len_(fn, "par", np, 7); rv_len_(fn, "out", nout, 2);
      const int64_t k = rv_i64_(fn, par, 1, 1, RV_N_MAX), ns = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      const int64_t ne = rv_i64_(fn, par, 3, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 2 * k + ns + ne);
      const bool common = par[4] != 0;
      double lo = rv_dep_rminmax(k, x, common), hi = rv_dep_rminmax(k, x + k, !common);
      if (par[5] != 0) {
        std::vector<double> z(x + 2 * k, x + 2 * k + ns);
        z.insert(z.begin(), lo);
        lo = rv_dep_rminmax((int64_t) z.size(), z.data(), true);
      }
      if (par[6] != 0) {
        std::vector<double> z(x + 2 * k + ns, x + 2 * k + ns + ne);
        z.insert(z.begin(), hi);
        hi = rv_dep_rminmax((int64_t) z.size(), z.data(), false);
      }
      out[0] = lo; out[1] = hi;
      return true;
    }
    case 6: {                                                     // Bezugszeile von series_deflate
      rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 2);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), nb = rv_i64_(fn, par, 2, 0, 1);
      rv_len_(fn, "x", nx, 2 * n + nb);
      const double* c = x; const double* d = x + n;
      int64_t k = 0, b = 0;
      for (int64_t i = 0; i < n && k == 0; ++i) if (c[i] == c[i]) k = i + 1;
      if (nb == 0) b = k;
      else {
        const double bd = x[2 * n];
        double best = 0;
        for (int64_t i = 0; i < n; ++i) {
          const double z = std::fabs(d[i] - bd);
          if (z == z && (b == 0 || z < best)) { b = i + 1; best = z; }
        }
      }
      out[0] = (double) k; out[1] = (double) b;
      return true;
    }
    case 7: {                                                     // Preisindex vor seinem ersten Datum NA
      rv_len_(fn, "par", np, 3);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), m = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 2 * n + m); rv_len_(fn, "out", nout, n + 2);
      const double* v = x; const double* d = x + n; const double* fd = x + 2 * n;
      double lo = INFINITY, hi = -INFINITY;
      for (int64_t i = 0; i < m; ++i) {
        if (fd[i] != fd[i]) continue;
        if (fd[i] < lo) lo = fd[i];
        if (fd[i] > hi) hi = fd[i];
      }
      for (int64_t i = 0; i < n; ++i) out[i] = d[i] < lo ? SIMLEV_NA : v[i];
      out[n] = lo; out[n + 1] = hi;
      return true;
    }
    case 8: {                                                     // which.min bzw. which.max (1-basiert, 0 = keiner)
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
      rv_par_(fn, par, 1, par[1] == 0 || par[1] == 1, "{0, 1}");
      const bool mx = par[1] != 0;
      int64_t w = -1;
      for (int64_t i = 0; i < nx; ++i)
        if (x[i] == x[i] && (w < 0 || (mx ? x[i] > x[w] : x[i] < x[w]))) w = i;
      out[0] = (double) (w + 1);
      return true;
    }
    case 9: {                                                     // v[-1] / v[-n] - 1
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx > 0 ? nx - 1 : 0);
      for (int64_t i = 0; i + 1 < nx; ++i) out[i] = x[i + 1] / x[i] - 1;
      return true;
    }
    case 10: {                                                    // length(b) > 0 && mean(b) >= Schwelle
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
      int64_t s = 0;
      for (int64_t i = 0; i < nx; ++i) s += x[i] != 0 ? 1 : 0;
      out[0] = nx > 0 && rv_mean_cnt(s, nx) >= par[1] ? 1.0 : 0.0;
      return true;
    }
    default:
      return false;
  }
}

static bool rv_optat(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_optat";
  rv_lmin_(fn, "par", np, 1);
  const int art = rv_int_(fn, par, 0, 0, 7);
  switch (art) {
    case 0: {                                                     // Verweis auf op 59 Art 9 (v[-1] / v[-n] - 1)
      rv_len_(fn, "par", np, 1);
      const double p9[1] = {9.0};
      return rv_da(nx, x, 1, p9, nout, out);
    }
    case 1: {                                                     // Bereiche wie cutb() von signal_analysis
      rv_len_(fn, "par", np, 4);
      const int64_t n = rv_i64_(fn, par, 1, 1, RV_N_MAX), nb = rv_i64_(fn, par, 3, 0, RV_N_MAX);
      const double k = par[2];
      rv_len_(fn, "x", nx, n + nb); rv_len_(fn, "out", nout, 3 + 2 * n + nb);
      rv_par_(fn, par, 2, nb > 0 || k >= 1, "[1, Inf) ohne Grenzen");
      const int64_t L = n + 1 + nb;
      for (int64_t q = 0; q < nout; ++q) out[q] = 0;
      std::vector<double> br;
      if (nb > 0) {
        br.assign(x + n, x + n + nb);
      } else {
        for (int64_t i = 0; i < n; ++i) if (x[i] != x[i]) return false;   // ohne NA (complete.cases)
        const std::vector<double> u = rv_oa_unique(n, x, true);
        if ((double) u.size() <= k) {
          br.push_back(-INFINITY);
          for (size_t i = 1; i < u.size(); ++i) br.push_back(u[i]);
          br.push_back(INFINITY);
        } else {
          const int64_t np1 = (int64_t) std::ceil(k + 1);
          std::vector<double> p((size_t) np1), q((size_t) np1);
          // seit 1.7.1 Wahrscheinlichkeiten i / (np1 - 1) (bis 1.7.0 seq(0, 1, length.out = np1): 3 * 0.2 ergab
          // 0.6000000000000001, und ein affin umgerechnetes Signal konnte anders eingeteilt werden)
          for (int64_t i = 0; i < np1; ++i) p[(size_t) i] = (double) i / (double) (np1 - 1);
          if (sl_r_quantile(n, x, np1, p.data(), 7, q.data()) != 0) return false;
          br = rv_oa_unique(np1, q.data(), false);
        }
      }
      const int64_t m0 = (int64_t) br.size();
      if (m0 < 1 || m0 > L) return false;
      br[0] = -INFINITY; br[(size_t) (m0 - 1)] = INFINITY;
      std::vector<double> sb;
      for (double b : br) if (b == b) sb.push_back(b);
      std::stable_sort(sb.begin(), sb.end(), [](double a, double b) { return a < b; });
      bool doppelt = false;
      for (size_t i = 1; i < sb.size(); ++i) if (sb[i] == sb[i - 1]) doppelt = true;
      double* ob = out + 2;
      if (doppelt || sb.size() < 2) {                             // Fehler von cut wie bisher: Grenzen vor sort()
        out[0] = 1; out[1] = (double) m0;
        for (int64_t i = 0; i < m0; ++i) ob[i] = br[(size_t) i];
        return true;
      }
      const int64_t m = (int64_t) sb.size();
      out[1] = (double) m;
      for (int64_t i = 0; i < m; ++i) ob[i] = sb[(size_t) i];
      double* code = out + 2 + L;
      sl_r_bincode(n, x, m, sb.data(), 0, 1, code);
      for (int64_t i = 0; i < n; ++i) if (code[i] != code[i]) code[i] = 0;
      return true;
    }
    case 2: {                                                     // ppy aus den Daten: (nr - 1) / Spanne in Jahren
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
      const double lo = rv_dep_rminmax(nx, x, false), hi = rv_dep_rminmax(nx, x, true);
      out[0] = (par[1] - 1) / ((hi - lo) / 365.25);
      return true;
    }
    case 3: {                                                     // result_heatmap: Jahresenden
      rv_len_(fn, "par", np, 3);
      const int64_t m = rv_i64_(fn, par, 1, 1, RV_N_MAX);
      rv_len_(fn, "x", nx, 3 * m); rv_len_(fn, "out", nout, 2 * m + 6);
      const double* d = x; const double* fl = x + m; const double* v = x + 2 * m;
      for (int64_t q = 0; q < nout; ++q) out[q] = 0;
      bool jan1 = m > 1;
      std::vector<int64_t> yr((size_t) m);
      std::vector<int> mon((size_t) m);
      for (int64_t i = 0; i < m; ++i) {
        int64_t y; int mo, dd;
        rv_oa_ymd(d[i], &y, &mo, &dd);
        mon[(size_t) i] = mo;
        if (!(mo == 1 && dd == 1)) jan1 = false;
      }
      std::vector<double> dt((size_t) m);
      for (int64_t i = 0; i < m; ++i) {
        dt[(size_t) i] = jan1 ? d[i] - 1 : d[i];
        int mo, dd;
        rv_oa_ymd(dt[(size_t) i], &yr[(size_t) i], &mo, &dd);
      }
      std::vector<double> gaps;
      double prev = d[0];
      for (int64_t i = 1; i < m; ++i) if (fl[i] == 0) { gaps.push_back(d[i] - prev); prev = d[i]; }
      const int64_t ng = (int64_t) gaps.size();
      const double mx = rv_dep_rminmax(ng, gaps.data(), true);
      const double tol = mx < 7 ? mx : 7.0;                       // min(7, max(gaps)) ohne NA
      bool coarse = false;
      if (ng > 0) {
        double md;
        sl_r_median(ng, gaps.data(), 0, 0, &md);
        coarse = md > 7;
      }
      std::vector<int64_t> ys(yr);                                // !anyDuplicated(yr)
      std::sort(ys.begin(), ys.end());
      bool annual = true;
      for (size_t i = 1; i < ys.size(); ++i) if (ys[i] == ys[i - 1]) annual = false;
      const double dec31 = (double) sl_r_days_from_civil(yr[(size_t) (m - 1)], 12, 31);
      const bool last_ok = dec31 - dt[(size_t) (m - 1)] < tol;
      double* ye = out + 4; double* ve = out + 4 + (m + 1);
      int64_t kk = 0;
      int64_t y0; int mo0, d0;
      rv_oa_ymd(d[0], &y0, &mo0, &d0);
      if (!coarse && mo0 == 1 && d0 == 1) { ye[kk] = (double) (yr[0] - 1); ve[kk] = v[0]; ++kk; }
      for (int64_t i = 0; i < m; ++i) {
        if (i + 1 < m && yr[(size_t) (i + 1)] == yr[(size_t) i]) continue;
        const bool ok = (coarse && !annual) ? mon[(size_t) i] == 12 : (i + 1 < m || last_ok);
        if (ok) { ye[kk] = (double) yr[(size_t) i]; ve[kk] = v[i]; ++kk; }
      }
      double ny = 0;
      if (kk > 0) ny = rv_dep_rminmax(kk, ye, true) - rv_dep_rminmax(kk, ye, false);
      out[0] = ng == 0 ? 1 : 0;
      out[1] = ny;
      out[2] = ny < 1 ? 0 : (par[2] < ny ? par[2] : ny);
      out[3] = (double) kk;
      return true;
    }
    case 4: {                                                     // result_heatmap: Matrix und Zusammenfassung
      rv_len_(fn, "par", np, 4);
      const int64_t k = rv_i64_(fn, par, 1, 1, RV_N_MAX), ny = rv_i64_(fn, par, 2, 1, RV_N_MAX);
      const int64_t H = rv_i64_(fn, par, 3, 1, (double) ny);
      rv_len_(fn, "x", nx, 2 * k); rv_len_(fn, "out", nout, rv_n(ny) * H + 5 * H + ny + 1);
      const double* ye = x; const double* ve = x + k;
      const double y0 = rv_dep_rminmax(k, ye, false);
      std::vector<double> base((size_t) (ny + 1), SIMLEV_NA);
      for (int64_t i = 0; i < k; ++i) {
        const double p = ye[i] - y0;
        if (!(p >= 0 && p <= (double) ny)) return false;
        base[(size_t) p] = ve[i];
      }
      double* M = out;
      for (int64_t q = 0; q < ny * H; ++q) M[q] = SIMLEV_NA;
      for (int64_t i = 0; i < ny; ++i) {
        const int64_t hm = std::min(H, ny - i);
        for (int64_t h = 1; h <= hm; ++h) {
          const double a = base[(size_t) i], b = base[(size_t) (i + h)];
          if (a == a && b == b) M[i + ny * (h - 1)] = sl_cagr_q(b / a, (double) h);
        }
      }
      double* s = out + ny * H;
      int64_t leer = 0;
      std::vector<double> c;
      std::vector<int64_t> neg;
      for (int64_t j = 0; j < H; ++j) {
        c.clear(); neg.clear();
        for (int64_t i = 0; i < ny; ++i) {
          const double a = M[i + ny * j];
          if (a == a) { c.push_back(a); neg.push_back(a < 0 ? 1 : 0); }
        }
        const int64_t nc = (int64_t) c.size();
        if (nc == 0) ++leer;
        s[j] = rv_dep_rminmax(nc, c.data(), false);
        double md;
        sl_r_median(nc, c.data(), 1, 0, &md);
        s[H + j] = md;
        s[2 * H + j] = rv_dep_rminmax(nc, c.data(), true);
        s[3 * H + j] = sl_r_mean_int(nc, neg.data());
        s[4 * H + j] = (double) nc;
      }
      double* yrs = out + ny * H + 5 * H;
      for (int64_t i = 0; i < ny; ++i) yrs[i] = y0 + (double) (i + 1);
      out[nout - 1] = (double) leer;
      return true;
    }
    case 5: {                                                     // Resampling: colMeans(wb), w / sum(w)
      rv_len_(fn, "par", np, 3);
      const int64_t B = rv_i64_(fn, par, 1, 1, RV_N_MAX), N = rv_i64_(fn, par, 2, 1, RV_N_MAX);
      rv_len_(fn, "x", nx, rv_n(B) * N); rv_len_(fn, "out", nout, N);
      slc_r_colsums(B, N, x, 0, 1, out);
      const double sm = sl_r_sum(N, out, 0);
      for (int64_t j = 0; j < N; ++j) out[j] = out[j] / sm;
      return true;
    }
    case 6: {                                                     // portfolio_rolling: Termine und Fensteranfang
      rv_len_(fn, "par", np, 4);
      const int64_t n = rv_i64_(fn, par, 1, 1, RV_N_MAX), m = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, n + m); rv_len_(fn, "out", nout, 1 + 2 * m);
      const double* d = x; const double* rows = x + n;
      for (int64_t q = 0; q < nout; ++q) out[q] = 0;
      const double wd = sl_r_fround(par[3] * 365.25, 0);
      const double first_ok = d[0] + wd;
      std::vector<double> xs;
      double* kept = out + 1; double* lo = out + 1 + m;
      int64_t kk = 0;
      for (int64_t i = 0; i < m; ++i) {
        const int64_t r = (int64_t) rows[i];
        if (r < 1 || r > n) return false;
        if (d[r - 1] >= first_ok) { kept[kk++] = (double) r; xs.push_back(d[r - 1] - wd); }
      }
      if (kk > 0) sl_r_findinterval(n, d, kk, xs.data(), 0, 0, 0, lo);
      for (int64_t i = 0; i < kk; ++i) lo[i] = lo[i] + 1;
      out[0] = (double) kk;
      return true;
    }
    case 7: {                                                     // portfolio_rolling: Gewichte je Termin, Umschlag
      rv_len_(fn, "par", np, 3);
      const int64_t m = rv_i64_(fn, par, 1, 1, RV_N_MAX), N = rv_i64_(fn, par, 2, 1, RV_N_MAX);
      rv_len_(fn, "x", nx, rv_n(m) * N); rv_len_(fn, "out", nout, 1 + m * N + m);
      const double eq = 1.0 / (double) N;
      out[0] = eq;
      double* M = out + 1;
      for (int64_t i = 0; i < m; ++i) {
        bool na = false;
        for (int64_t j = 0; j < N; ++j) if (x[i + m * j] != x[i + m * j]) na = true;
        for (int64_t j = 0; j < N; ++j) M[i + m * j] = na ? eq : x[i + m * j];
      }
      std::vector<double> A((size_t) (m * N));
      for (int64_t i = 0; i < m; ++i)
        for (int64_t j = 0; j < N; ++j) A[(size_t) (i + m * j)] = std::fabs(M[i + m * j] - (i == 0 ? eq : M[i - 1 + m * j]));
      if (slc_r_rowsums(m, N, A.data(), 0, 0, out + 1 + m * N) != 0) return false;
      return true;
    }
    default:
      return false;
  }
}

static bool rv_ofps(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_ofps";
  rv_lmin_(fn, "par", np, 1);
  const int art = rv_int_(fn, par, 0, 0, 13);
  switch (art) {
    case 0: {                                                     // Spalten mit mindestens einem endlichen Wert
      rv_len_(fn, "par", np, 3);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), N = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, rv_n(n) * N); rv_len_(fn, "out", nout, N + 1);
      int64_t m = 0;
      for (int64_t q = 0; q < nout; ++q) out[q] = 0;
      for (int64_t j = 0; j < N; ++j) {
        bool fin = false;
        for (int64_t i = 0; i < n && !fin; ++i) fin = std::isfinite(x[i + n * j]);
        if (fin) out[1 + m++] = (double) (j + 1);
      }
      out[0] = (double) m;
      return true;
    }
    case 1: {                                                     // R - risk_free / 100 / ppy
      rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, nx);
      const double rf = par[1] / 100 / par[2];
      for (int64_t i = 0; i < nx; ++i) out[i] = x[i] - rf;
      return true;
    }
    case 2: {                                                     // overfit_pbo: Regression ja/nein, NA, pbo, prob_loss
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 4);
      const int64_t C = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 3 * C);
      const double* lam = x; const double* isb = x + C; const double* oosb = x + 2 * C;
      int64_t nok = 0, nbad = 0;
      std::vector<int64_t> le, lo;
      for (int64_t c = 0; c < C; ++c) {
        if (isb[c] == isb[c] && oosb[c] == oosb[c]) ++nok;
        if (lam[c] != lam[c]) { ++nbad; continue; }
        le.push_back(lam[c] <= 0 ? 1 : 0);
        if (oosb[c] == oosb[c]) lo.push_back(oosb[c] < 0 ? 1 : 0);
      }
      out[0] = nok >= 2 ? 1.0 : 0.0;
      out[1] = (double) nbad;
      out[2] = le.empty() ? SIMLEV_NA : rv_ofps_mean_lgl(le);
      out[3] = lo.empty() ? SIMLEV_NA : rv_ofps_mean_lgl(lo);
      return true;
    }
    case 3: {                                                     // Druck von overfit_pbo
      rv_len_(fn, "par", np, 5); rv_len_(fn, "out", nout, 3);
      const int64_t nl = rv_i64_(fn, par, 1, 0, RV_N_MAX), nb = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, nl + 2 * nb);
      const double pb = par[3];
      out[0] = std::sqrt(pb * (1 - pb) / par[4]);
      if (sl_r_median(nl, x, 1, 0, out + 1) == SL_ENOMEM) return false;
      const double* ob = x + nl; const double* om = ob + nb;
      std::vector<int64_t> b;
      for (int64_t i = 0; i < nb; ++i)
        if (ob[i] == ob[i] && om[i] == om[i]) b.push_back(ob[i] > om[i] ? 1 : 0);
      out[2] = rv_ofps_mean_lgl(b);
      return true;
    }
    case 4: {                                                     // Histogramm der Logits (Grafik)
      rv_len_(fn, "par", np, 2);
      const int64_t nb = rv_i64_(fn, par, 1, 1, RV_N_MAX);
      rv_len_(fn, "out", nout, 4 + nb);
      double lo = -1.0, hi = 1.0;
      if (nx > 0) {
        lo = hi = x[0];
        for (int64_t i = 1; i < nx; ++i) { if (x[i] < lo) lo = x[i]; if (x[i] > hi) hi = x[i]; }
      }
      if (lo == hi) { lo -= 0.5; hi += 0.5; }
      const double bw = (hi - lo) / (double) nb;
      double* cnt = out + 4;
      for (int64_t k = 0; k < nb; ++k) cnt[k] = 0;
      for (int64_t i = 0; i < nx; ++i) {
        double f = std::floor((x[i] - lo) / bw);
        int64_t k = f < 0 ? 0 : f > (double) (nb - 1) ? nb - 1 : (int64_t) f;
        cnt[k] += 1;
      }
      double mx = 0;
      for (int64_t k = 0; k < nb; ++k) if (cnt[k] > mx) mx = cnt[k];
      out[0] = lo; out[1] = hi; out[2] = bw; out[3] = mx > 1 ? mx : 1.0;
      return true;
    }
    case 5: case 6: {                                             // sort() bzw. order(v, decreasing, na.last)
      const bool srt = art == 5;
      rv_len_(fn, "par", np, srt ? 1 : 3); rv_len_(fn, "out", nout, srt ? nx : nx + 2);
      const int dec = srt ? 0 : (par[1] != 0 ? 1 : 0);
      const int nal = srt ? -1 : rv_int_(fn, par, 2, -1, 1);
      std::vector<int64_t> o((size_t) (nx > 0 ? nx : 1));
      int64_t m = 0;
      if (nx > 0 && slc_r_order(nx, 1, x, &dec, nal, o.data(), &m) != 0) return false;
      if (srt) {
        if (m != nx) return false;                                // sort(): nur ohne NA
        for (int64_t i = 0; i < nx; ++i) out[i] = x[o[i] - 1];
        return true;
      }
      int64_t k = 0;
      for (int64_t i = 0; i < nx; ++i) if (x[i] == x[i]) ++k;
      for (int64_t q = 0; q < nout; ++q) out[q] = 0;
      out[0] = (double) m; out[1] = (double) k;
      for (int64_t i = 0; i < m; ++i) out[2 + i] = (double) o[i];
      return true;
    }
    case 7: {                                                     // bester Hebel: which.max und Gleichstand
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 2);
      int64_t w = -1;
      for (int64_t i = 0; i < nx; ++i)
        if (x[i] == x[i] && (w < 0 || x[i] > x[w])) w = i;
      out[0] = (double) (w + 1); out[1] = 0;
      if (w < 0) return true;
      int64_t k = 0;
      for (int64_t i = 0; i < nx; ++i) if (sl_near_eq3(x[i], x[w], par[1]) == 1) ++k;
      out[1] = k > 1 ? 1.0 : 0.0;
      return true;
    }
    case 8: {                                                     // Hebelreihe: Werte <= 0 als SL_LEV_MIN
      rv_len_(fn, "par", np, 1);
      if (nout != nx + 2) rv_len_(fn, "out", nout, nx + 1);
      bool le = false, na = false;
      for (int64_t i = 0; i < nx; ++i) {
        if (x[i] != x[i]) na = true;
        else if (x[i] <= 0) le = true;
        out[i] = x[i] <= 0 ? SL_LEV_MIN : x[i];
      }
      out[nx] = !le && na ? 1.0 : 0.0;
      if (nout == nx + 2) out[nx + 1] = le ? 1.0 : 0.0;          // seit 1.7.0: Knock-out (ein Wert <= 0)
      return true;
    }
    case 9: {                                                     // planning_lumpsum_vs_dca: Stueckzahl konstant, DCA-Ende
      if (np != 4) rv_len_(fn, "par", np, 3);
      rv_len_(fn, "out", nout, 2);
      const int64_t A = rv_i64_(fn, par, 1, 0, RV_N_MAX), m = rv_i64_(fn, par, 2, 1, RV_N_MAX);
      rv_len_(fn, "x", nx, rv_n(2) * A * m + 4 * A + 3);
      // seit 1.7.0 par[3] = 1: Naeherung erzwingen (Liquidation mit Kosten am Horizont, die die Stueckzahlen der
      // Einmalanlage nicht zeigen)
      bool cst = !(np == 4 && par[3] == 1);
      std::vector<double> u((size_t) m);
      for (int64_t a = 0; a < A; ++a) {
        const double* w = x + 2 * m * a; const double* p = w + m;
        bool ok = true;
        for (int64_t i = 0; i < m; ++i) { u[i] = w[i] / p[i]; if (!std::isfinite(u[i])) ok = false; }
        if (ok) {
          const double t = SL_LS_STUECK * (std::fabs(u[0]) > 1 ? std::fabs(u[0]) : 1.0);
          for (int64_t i = 0; i < m && ok; ++i) ok = std::fabs(u[i] - u[0]) <= t;
        }
        if (!ok) cst = false;
      }
      const double* s = x + 2 * m * A; const double* e = s + 4 * A;
      out[0] = cst ? 1.0 : 0.0;
      if (cst) {
        std::vector<double> v((size_t) (A > 0 ? A : 1));
        for (int64_t a = 0; a < A; ++a) v[a] = s[4 * a] / s[4 * a + 1] * s[4 * a + 2] + s[4 * a + 3];
        out[1] = sl_r_sum(A, v.data(), 0);
      } else {
        out[1] = e[0] * e[1] / e[2];
      }
      return true;
    }
    case 10: {                                                    // a / b bzw. a / b - 1
      rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, nx / 2 * 2); rv_len_(fn, "out", nout, nx / 2);
      const int64_t n = nx / 2;
      for (int64_t i = 0; i < n; ++i) out[i] = par[1] != 0 ? x[i] / x[n + i] - 1 : x[i] / x[n + i];
      return true;
    }
    case 13: {                                                    // planning_lumpsum_vs_dca: Starttermine
      // seit 1.7.0: jeder Monatserste des Kalenders ab dem ersten Datentag bis last_ok ist ein Start, wenn im selben
      // Monat ab dem Ersten eine Zeile mit mindestens einem Kurs (nicht NA/NaN) liegt; out: Zahl m, m Monatserste,
      // m erste Handelstage (Tageszahlen)
      rv_len_(fn, "par", np, 4);
      const int64_t n = rv_i64_(fn, par, 1, 1, RV_N_MAX), A = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, rv_n(n) * (1 + A)); rv_len_(fn, "out", nout, 1 + 2 * n);
      const double last_ok = par[3];
      const double* dy = x;
      std::vector<double> th;
      for (int64_t i = 0; i < n; ++i) {
        bool h = A == 0;
        for (int64_t a = 0; a < A && !h; ++a) { const double v = x[n + a * n + i]; h = v == v; }
        if (h) th.push_back(dy[i]);
      }
      int64_t y; int mo, dd;
      sl_r_civil_from_days((int64_t) std::floor(dy[0]), &y, &mo, &dd);
      int64_t f = sl_r_days_from_civil(y, mo, 1);
      if ((double) f < dy[0]) { if (++mo > 12) { mo = 1; ++y; } f = sl_r_days_from_civil(y, mo, 1); }
      int64_t m = 0;
      std::size_t j = 0;
      while ((double) f <= last_ok && (double) f <= dy[n - 1] && m < n) {
        int64_t y2 = y; int mo2 = mo + 1;
        if (mo2 > 12) { mo2 = 1; ++y2; }
        const int64_t nf = sl_r_days_from_civil(y2, mo2, 1);
        while (j < th.size() && th[j] < (double) f) ++j;
        if (j < th.size() && th[j] < (double) nf) {
          out[1 + m] = (double) f;
          out[1 + n + m] = th[j];
          ++m;
        }
        y = y2; mo = mo2; f = nf;
      }
      out[0] = (double) m;
      for (int64_t i = m; i < n; ++i) { out[1 + i] = 0.0; out[1 + n + i] = 0.0; }
      return true;
    }
    case 12: {                                                    // planning_lumpsum_vs_dca: Zinsen der offenen Raten
      // seit 1.7.0: der noch nicht gezahlte Betrag (amount - gezahlte Raten) liegt mit dem Zins cash_rate als Geld und
      // waechst je Kalendertag mit (1 + cash_rate / 100)^(1 / 365,25) wie das Geld in simulation(); Raten an den Tagen,
      // an denen invested steigt (und am ersten Tag); Rest nach der letzten Rate = Zinsen (mit der letzten Rate angelegt)
      rv_len_(fn, "par", np, 4); rv_len_(fn, "out", nout, 1);
      const int64_t n = rv_i64_(fn, par, 1, 1, RV_N_MAX), M = rv_i64_(fn, par, 3, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 2 + 2 * n);
      const double amount = x[0], rate = x[1], cr = par[2] != par[2] ? 0.0 : par[2];
      const double* inv = x + 2; const double* dy = inv + n;
      double g = 1.0;
      if (cr != 0) { const double b = 1 + cr / 100; sl_r_pow(1, &b, 1 / 365.25, &g); }
      double bal = amount - rate, last = dy[0];
      int64_t paid = 1;
      for (int64_t i = 1; i < n && paid < M; ++i) {
        if (!(inv[i] > inv[i - 1])) continue;
        for (int64_t d = (int64_t) last; d < (int64_t) dy[i]; ++d) bal = bal * g;
        last = dy[i];
        bal = bal - rate;
        ++paid;
      }
      out[0] = bal;
      return true;
    }
    case 11: {                                                    // sharpe_deflated: rho fehlt bzw. rho < 0
      rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 2);
      const double rho = par[1];
      out[0] = rho != rho ? 1.0 : 0.0;
      out[1] = rho < 0 ? 1.0 : 0.0;
      return true;
    }
    default:
      return false;
  }
}

static bool rv_tsp(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_tsp";
  rv_lmin_(fn, "par", np, 1);
  const int art = rv_int_(fn, par, 0, 0, 5);
  switch (art) {
    case 0: {                                                     // EMA der Signale (.sig_ema bzw. .ema)
      rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, nx);
      for (int64_t i = 0; i < nx; ++i) out[i] = SIMLEV_NA;
      const double nd = par[1];
      if (!(std::fabs(nd) < 9e15)) return true;                   // NA oder riesig: kein Platz, alles NA
      const int64_t n = (int64_t) std::trunc(nd);
      bool inf = par[2] != 0.0;
      for (int64_t i = 0; i < nx && !inf; ++i) inf = std::isinf(x[i]);
      int64_t f = 0;
      while (f < nx && std::isnan(x[f])) ++f;
      if (inf) return rv_tsp_ema(x, f < nx ? f : 0, nx, n, out);  // wie .ema: ab dem ersten vorhandenen Wert
      if (f == nx) return true;
      int64_t e = f;
      while (e < nx && !std::isnan(x[e])) ++e;                    // bis vor den naechsten fehlenden Wert
      return rv_tsp_ema(x, f, e, n, out);
    }
    case 1: {                                                     // Hinweise der Handelstage
      rv_len_(fn, "par", np, 5); rv_len_(fn, "out", nout, 3);
      if (par[1] == 0.0) {                                        // Tabelle: Werktage nach Datum, k = par[2]
        double nw = 0;
        for (int64_t i = 0; i < nx; ++i) {
          if (std::isnan(x[i])) { nw = SIMLEV_NA; break; }
          double w = std::fmod(std::floor(x[i]) + 4.0, 7.0);
          if (w < 0) w += 7.0;
          if (w >= 1 && w <= 5) nw += 1;
        }
        const double k = par[2];
        out[0] = (k > 0 && TSP_FENSTER_FAKTOR * k > nw) ? 1.0 : 0.0;
        out[1] = nw;
        out[2] = SIMLEV_NA;
      } else {                                                    // Vektor: c4 = par[3], w = par[4]
        const double c4 = par[3], w = par[4];
        const bool mu = w >= 4 && 5 * c4 >= 4 * w;
        out[0] = mu ? 1.0 : 0.0;
        out[1] = w;
        out[2] = w >= 4 ? (mu ? 1.0 : 0.0) : SIMLEV_NA;
      }
      return true;
    }
    case 2: {                                                     // Fortschreiben auf alle Zeilen
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx + 1);
      int64_t c = 0;
      for (int64_t i = 0; i < nx; ++i) {
        if (x[i] != 0.0) ++c;
        out[i + 1] = c == 0 ? SIMLEV_NA : (double) c;
      }
      out[0] = (double) c;
      return true;
    }
    case 3: {                                                     // gleiche Anteile 1 / n
      rv_len_(fn, "par", np, 2);
      rv_len_(fn, "out", nout, rv_i64_(fn, par, 1, 1, RV_N_MAX));
      const double q = 1.0 / (double) nout;
      for (int64_t i = 0; i < nout; ++i) out[i] = q;
      return true;
    }
    case 4: {                                                     // bootstrap_pooled: L, Pfadlaenge, Laendergewichte
      rv_len_(fn, "par", np, 6);
      const int64_t nc = rv_i64_(fn, par, 1, 1, RV_N_MAX);
      if (nx != 0) rv_len_(fn, "x", nx, nc);
      rv_len_(fn, "out", nout, nc + 2);
      out[0] = std::isnan(par[5]) ? 10 * par[3] : par[5];
      out[1] = std::trunc(std::isnan(par[4]) ? par[2] * par[3] : par[4]);
      std::vector<double> cw((size_t) nc);
      for (int64_t i = 0; i < nc; ++i) cw[(size_t) i] = nx ? x[i] : 1.0 / (double) nc;
      const double s = sl_r_sum(nc, cw.data(), 0);
      for (int64_t i = 0; i < nc; ++i) out[2 + i] = cw[(size_t) i] / s;
      return true;
    }
    case 5: {                                                     // Differenz b - a
      rv_len_(fn, "par", np, 2);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, 2 * n); rv_len_(fn, "out", nout, n);
      for (int64_t i = 0; i < n; ++i) out[i] = x[n + i] - x[i];
      return true;
    }
    default:
      return false;
  }
}

// op 63: uebrige Rechnungen von backcast und scenarios und der Bindungshuellen (Statistik-Hilfen, kleinste Quadrate,
// Kerndichte), par[0] = Art (Beschreibung bei research_vec). Rechenfolge wie die Ausdruecke der Sprachen: x ^ 2 als
// x * x (wie R's Operator ^ mit Exponent 2), expm1 ueber sl_r_math1 (NaN bleibt x), sin wie R's math1 (NaN bleibt x),
// rank() ueber sl_r_rank (Mittel bei Gleichstand), min()/max() wie R (erster kleinster bzw. groesster Wert).
static bool rv_bcsc(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_bcsc";
  rv_lmin_(fn, "par", np, 1);
  const int art = rv_int_(fn, par, 0, 0, 13);
  switch (art) {
    case 0: {                                                     // a * b (b der Laenge n oder 1)
      rv_len_(fn, "par", np, 2);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "out", nout, n);
      if (!(n > 0 && nx == n + 1)) rv_len_(fn, "x", nx, 2 * n);
      const bool eins = nx != 2 * n;
      for (int64_t i = 0; i < n; ++i) out[i] = x[i] * x[n + (eins ? 0 : i)];
      return true;
    }
    case 1: {                                                     // Werte <= 0 als NA (NA/NaN bleiben)
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
      for (int64_t i = 0; i < nx; ++i) out[i] = (x[i] == x[i] && x[i] <= 0) ? SIMLEV_NA : x[i];
      return true;
    }
    case 2: {                                                     // r_squared: c * c bei m - 1 > 2, sonst NA
      rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 1); rv_len_(fn, "out", nout, 1);
      out[0] = par[1] - 1 > 2 ? x[0] * x[0] : SIMLEV_NA;
      return true;
    }
    case 3: {                                                     // drag_per_day: drag / 100 / 365 * 100
      rv_len_(fn, "par", np, 1); rv_len_(fn, "x", nx, 1); rv_len_(fn, "out", nout, 1);
      out[0] = x[0] / 100 / 365 * 100;
      return true;
    }
    case 4: {                                                     // erste Stelle mit Wert (1-basiert, 0 = keine)
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 1);
      out[0] = 0;
      for (int64_t i = 0; i < nx; ++i) if (x[i] == x[i]) { out[0] = (double) (i + 1); break; }
      return true;
    }
    case 5: {                                                     // 100 * expm1(x)
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
      if (nx > 0) sl_r_math1(SL_R_EXPM1, nx, x, out);
      for (int64_t i = 0; i < nx; ++i) out[i] = 100 * out[i];
      return true;
    }
    case 6: {                                                     // (x - mu) ^ 2
      rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, nx);
      const double mu = par[1];
      for (int64_t i = 0; i < nx; ++i) { const double d = x[i] - mu; out[i] = d * d; }
      return true;
    }
    case 7: {                                                     // 1 / n
      rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
      out[0] = 1 / par[1];
      return true;
    }
    case 8: {                                                     // sin(pi * x / 2) (Kendalls tau -> Korrelation)
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
      for (int64_t i = 0; i < nx; ++i) out[i] = std::isnan(x[i]) ? x[i] : sl_sin(M_PI * x[i] / 2);
      return true;
    }
    case 9: {                                                     // rank(v, na.last = "keep") je Spalte
      rv_len_(fn, "par", np, 3);
      const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), m = rv_i64_(fn, par, 2, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, rv_n(n) * m); rv_len_(fn, "out", nout, nx);
      std::vector<double> v, rk;
      std::vector<int64_t> pos;
      for (int64_t j = 0; j < m; ++j) {
        v.clear(); pos.clear();
        for (int64_t i = 0; i < n; ++i) {
          const double z = x[i + n * j];
          if (z == z) { v.push_back(z); pos.push_back(i); } else out[i + n * j] = SIMLEV_NA;
        }
        const int64_t k = (int64_t) v.size();
        rk.resize((std::size_t) k);
        if (k > 0 && sl_r_rank(k, v.data(), 0, rk.data()) != 0) return false;
        for (int64_t q = 0; q < k; ++q) out[pos[(std::size_t) q] + n * j] = rk[(std::size_t) q];
      }
      return true;
    }
    case 10: {                                                    // r + t(r) - diag(diag(r)) (r unten gefuellt)
      rv_len_(fn, "par", np, 2);
      const int64_t k = rv_i64_(fn, par, 1, 1, RV_N_MAX);
      rv_len_(fn, "x", nx, rv_n(k) * k); rv_len_(fn, "out", nout, k * k + 1);
      for (int64_t j = 0; j < k; ++j)
        for (int64_t i = 0; i < k; ++i)
          out[1 + i + k * j] = (x[i + k * j] + x[j + k * i]) - (i == j ? x[i + k * i] : 0.0);
      // k = 1: diag(v) ist in R die Einheitsmatrix der Groesse as.integer(v); nur 1 <= v < 2 passt (sonst Fehler)
      out[0] = (k == 1 && !(x[0] >= 1 && x[0] < 2)) ? 1.0 : 0.0;
      return true;
    }
    case 11: {                                                    // sqrt(x) (NaN bleibt x)
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
      for (int64_t i = 0; i < nx; ++i) out[i] = std::isnan(x[i]) ? x[i] : std::sqrt(x[i]);
      return true;
    }
    case 12: {                                                    // a - b
      rv_len_(fn, "par", np, 1); rv_len_(fn, "x", nx, nx / 2 * 2); rv_len_(fn, "out", nout, nx / 2);
      const int64_t n = nx / 2;
      for (int64_t i = 0; i < n; ++i) out[i] = x[i] - x[n + i];
      return true;
    }
    case 13: {                                                    // Bereich der Kerndichte: min - cut bw, max + cut bw
      rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 2);
      bool ok = nx > 0;
      for (int64_t i = 0; i < nx && ok; ++i) ok = std::isfinite(x[i]);
      if (!ok) { out[0] = 0; out[1] = 1; return true; }
      double lo = x[0], hi = x[0];
      for (int64_t i = 1; i < nx; ++i) { if (x[i] < lo) lo = x[i]; if (x[i] > hi) hi = x[i]; }
      const double cb = par[1] * par[2];
      out[0] = lo - cb;
      out[1] = hi + cb;
      return true;
    }
    default:
      return false;
  }
}

// op 64: uebrige Rechnungen der Engine-Schicht (simulation, summary.SimLevResult, Steuerbericht, offene Lots), par[0] =
// Art (Beschreibung bei research_vec). Bausteine wie in R: sum(na.rm = TRUE) ueber sl_r_sum, round() ueber
// sl_r_fround, max(a, b) wie R ueber bst_max2; fehlende Werte nach IEEE (ein Zustand).
static bool rv_eng(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_eng";
  rv_lmin_(fn, "par", np, 2);
  const int art = rv_int_(fn, par, 0, 0, 2);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  switch (art) {
    case 0: {                                                     // Steuerbericht von simulation()
      rv_len_(fn, "par", np, 2); rv_len_(fn, "x", nx, n + 6); rv_len_(fn, "out", nout, n + 3);
      for (int64_t i = 0; i < n; ++i) out[i] = 100.0 * x[i];
      const double* t = x + n;                                    // used_total, rate, annual, remaining, gains, losses
      out[n] = t[0] * t[1];
      out[n + 1] = bst_max2(0.0, t[2] - t[3]);
      out[n + 2] = t[4] - t[5];
      return true;
    }
    case 1: {                                                     // summary.SimLevResult
      rv_len_(fn, "par", np, 5); rv_len_(fn, "x", nx, n + 5); rv_len_(fn, "out", nout, 4);
      const double* v = x + n;                                    // worth[1], worth[N], twr[N], invested[1], invested[N]
      const bool ext = par[3] != 0, inv = par[4] != 0;
      out[0] = sl_r_fround(par[2] / 365.25, 2.0);
      if (inv) {
        const double s = sl_r_sum(n, x, 1);
        out[1] = v[3] - s;
      } else {
        out[1] = SIMLEV_NA;
      }
      if (ext) {
        out[2] = v[2] - 1.0;
      } else {
        const double den = inv ? v[3] : v[0], q = v[1] / den;
        out[2] = q - 1.0;
      }
      const double iv = inv ? v[4] : v[0], d = v[1] - iv;
      out[3] = d / iv;
      return true;
    }
    case 2: {                                                     // offene Lots wie Engine::open_lots_out
      rv_len_(fn, "par", np, 3);
      const bool hv = par[2] != 0;
      rv_len_(fn, "x", nx, (hv ? 5 : 4) * n); rv_len_(fn, "out", nout, 1 + 4 * n);
      const double *date = x, *rem = x + n, *price = x + 2 * n, *vp = x + 3 * n, *has = x + 4 * n;
      for (int64_t i = 0; i < nout; ++i) out[i] = 0.0;
      int64_t k = 0;
      for (int64_t i = 0; i < n; ++i) if (rem[i] > 0) ++k;
      out[0] = (double) k;
      int64_t j = 0;
      for (int64_t i = 0; i < n; ++i) {
        if (!(rem[i] > 0)) continue;
        out[1 + j] = date[i]; out[1 + k + j] = rem[i]; out[1 + 2 * k + j] = price[i];
        out[1 + 3 * k + j] = (!hv || has[i] != 0) ? vp[i] : 0.0;
        ++j;
      }
      return true;
    }
    default:
      return false;
  }
}

static bool rv_svix(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_svix";
  rv_lmin_(fn, "par", np, 1);
  const int art = rv_int_(fn, par, 0, 0, 3);
  switch (art) {
    case 0:                                                       // Achsenteilung r_pretty
      rv_len_(fn, "par", np, 5); rv_len_(fn, "x", nx, 0); rv_lmin_(fn, "out", nout, 3);
      rv_svix_pretty(par[1], par[2], par[3], par[4], nout - 3, out);
      return true;
    case 1: {                                                     // Wochenendtage (Sa, So), nur mit einem Sonntag
      rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
      bool so = false;
      for (int64_t i = 0; i < nx; ++i) {
        double w = std::fmod(std::floor(x[i]) + 4.0, 7.0);        // 0 Sonntag ... 6 Samstag (wie R %%)
        if (w < 0) w += 7.0;
        out[i] = w;
        if (w == 0) so = true;
      }
      for (int64_t i = 0; i < nx; ++i) out[i] = (so && (out[i] == 0 || out[i] == 6)) ? 1.0 : 0.0;
      return true;
    }
    case 2: {                                                     // cov2cor (sl_r_cov2cor) mit Merker der Warnung
      rv_len_(fn, "par", np, 2);
      const int64_t p = rv_i64_(fn, par, 1, 0, RV_N_MAX);
      rv_len_(fn, "x", nx, rv_n(p) * p); rv_len_(fn, "out", nout, p * p + 1);
      int warn = 0;
      slc_r_cov2cor(p, x, out, &warn);
      out[p * p] = warn ? 1.0 : 0.0;
      return true;
    }
    case 3: {                                                     // Laengen der Zahlungsreihen zusammenfassbar
      rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
      double s = np > 1 ? par[1] : 0;                             // wie Broadcasting: gleich oder 1
      bool ok = true;
      for (int64_t j = 2; j < np && ok; ++j) {
        const double k = par[j];
        if (s != k && s != 1 && k != 1) ok = false;
        else if (s == 1) s = k;
      }
      out[0] = ok ? 1.0 : 0.0;
      return true;
    }
    default:
      return false;
  }
}

// research_vec op 55: Dashboard (rv_dash)
static inline bool rv_op_55(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  return rv_dash(nx, x, np, par, nout, out);
}

// research_vec op 56: Bootstrap (rv_boot)
static inline bool rv_op_56(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  return rv_boot(nx, x, np, par, nout, out);
}

// research_vec op 57: Entnahme (rv_wd)
static inline bool rv_op_57(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  return rv_wd(nx, x, np, par, nout, out);
}

// research_vec op 58: dependence, regimes, vine (rv_dep)
static inline bool rv_op_58(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  return rv_dep(nx, x, np, par, nout, out);
}

// research_vec op 59: deep_analysis, data_prep, Hilfen (rv_da)
static inline bool rv_op_59(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  return rv_da(nx, x, np, par, nout, out);
}

// research_vec op 60: optimize, analysis_tests (rv_optat)
static inline bool rv_op_60(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  return rv_optat(nx, x, np, par, nout, out);
}

// research_vec op 61: overfitting, param_search, sensitivity (rv_ofps)
static inline bool rv_op_61(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  return rv_ofps(nx, x, np, par, nout, out);
}

// research_vec op 62: signals, tactical, planning, tax_tariff (rv_tsp)
static inline bool rv_op_62(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  return rv_tsp(nx, x, np, par, nout, out);
}

// research_vec op 63: backcast, scenarios, Bindungshuellen (rv_bcsc)
static inline bool rv_op_63(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  return rv_bcsc(nx, x, np, par, nout, out);
}

// research_vec op 64: Engine-Schicht (rv_eng)
static inline bool rv_op_64(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  return rv_eng(nx, x, np, par, nout, out);
}

// research_vec op 65: svg, indicators, regime_hmm, dashboard (rv_svix)
static inline bool rv_op_65(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* cx) {
  return rv_svix(nx, x, np, par, nout, out);
}

// Gemeinsamer Einstieg (seit 1.6.5) fuer R (.research_vec), Python (_ext.research_vec) und Julia
// (simlev_c_research_vec). Ops 1 bis 10 gibt es nicht (mehr): 3 bis 5 seit 1.7.0 in core/slc_tak_tac.cpp, 1, 2 und 6
// bis 10 ohne Aufrufer seit 1.8.0 aus dem Bau genommen; eine unbekannte op ist ein interner Fehler. Seit 1.7.0
// (Statistik-Helfer der Sprachen; Matrizen spaltenweise, Indizes 1-basiert):
//   op 11 .sa_lrv: x = (a, b), par = (n, L), out 1 (sl_num_lrv, core/slc_gnu_num.h);
//   op 12 .hac_cov: x = Y (T x k), par = (T, k, lag; NaN = Standard), out k*k + 1 (letztes: 1 = trunc(lag) >= T);
//   op 14 .of_psr / sharpe_probabilistic: x = r (alle Werte), par = (benchmark, ppy, regel), out 2: psr, 1 = weniger als
//         zwei endliche Werte oder sd nicht > Schwelle (regel 0: 0, 1: SL_SD_FLACH);
//   op 15 sharpe_min_track_record: x = r (endlich), par = (target, prob, ppy, regel), out 7: Merker wie op 14, sharpe,
//         periods, needed_periods, needed_years, available_years, sufficient;
//   op 16 .of_col_metric: par = (0, n, N, metric), x = R (n x N), out N + 2 (Zahl der log1p-NaN bei geometric, Zahl
//         der NA-Varianzterme); .of_metric: par = (1, n, m1, m2, m3, metric), x = (s1, v, c1) mit v = s2, sdn bzw. sl,
//         out L + 1 (letztes: Zahl der NA-Varianzterme); metric 0 sharpe, 1 sortino, 2 geometric, 3 mean (pbo_metric);
//   op 17 Standardabweichung je Spalte: x = R, par = (n, N), out 2 N: sd, Merker ohne Schwankung (SL_SD_FLACH);
//   op 19 .of_p_adjust(_log): x = p bzw. log p, par = (M, Verfahren 1 bonferroni, 2 holm, 3 BY, log 0/1), out wie x;
//   op 20 .of_rank_tol / .of_which_max_tol: x = v, par = (j, tol), out 2: Rang, Index (0 = NA, -1 = kein Wert);
//   op 21 sharpe_deflated: x = R, par = (n, N, id, n_trials, effective, linear, bailey, ppy, var_sr, ersatz), out 11
//         (rv_dsr; var_sr p. a. oder NaN, ersatz 0/1 seit 1.7.0);
//   op 22 sharpe_haircut: x = Sharpe Ratios, par = (T, ppy, M, normal, jaehrlich 0/1: x / sqrt(ppy) je Periode), out
//         13 k (rv_haircut);
//   op 23 .qr_scale: x = X (n x p), par = (n, p, intercept 0/1), out n p + 2 p: Z, m, s (qr_scale_p);
//   op 24 .qr_unscale: x = (g, m, s) je p, par = (p, intercept 0/1), out p (qr_unscale_p);
//   op 26 .cvar_hist, op 27 .cdar_hist: x = r, par = (alpha), out 2: Wert, Merker (1 NA/NaN, 2 alpha außerhalb: R-Fehler
//         von quantile; core/slc_gnu_num.h);
//   op 28 .opt_summary: x = (w, S, R), par = (T, N, ppy, risk_free, alpha, nur_gewichte 0/1), out 8 + 2 N + 1
//         (rv_pf_summary);
//   op 29 portfolio_risk_contributions: x = (w, S) bzw. (w, R), par = (T, N, measure 0 volatility / 1 cvar, alpha), out
//         3 N + 5 (rv_risk_contrib);
//   op 30 portfolio_cpcv, Kennzahlen einer Aufteilung: x = r, par = (ppy, regel), out 4 (rv_cpcv_metrics; regel 0 = ohne
//         Prüfung auf Schwankung, wie bis 1.6.6; andere Werte bis zur Korrekturstufe nicht zugelassen);
//   op 41 portfolio_cpcv, Zusammenfassung: x = (Verfahren, Aufteilung, sharpe, volatility, cdar) je n, par = (n, M), out
//         9 M + 1 (rv_cpcv_summary);
//   op 31 .pw_block / bootstrap_block_length: x = X (T x k), par = (T, k, Umformung 0 keine / 1 Betrag / 2 Quadrat der
//         Abweichung vom Mittel, endlich 0/1: nur endliche Werte je Spalte), out 2 k (rv_block_length);
//   op 32 .wquantile: x = (x, w, probs), par = (nx, nw, np), out np + 2: Werte, Code (1 Fehler von if, 2 Fehler von
//         quantile), Warnung der Länge (rv_wquantile);
//   op 33 Wahrscheinlichkeit mit Gewichten: par = (art, n1, n2, richtung, intervall); art 0 bootstrap_probability:
//         x = (v, w) mit v 1/0/NA, n1 = Länge v, n2 = Länge w, out 6 (rv_wprob_v); art 1 gepaarter Vergleich in
//         summary(): x = (a, b, w) je n1 = n2, richtung 0 größer / 1 kleiner ist besser / 2 neutral (Anteil größer),
//         out 10 (rv_wprob_paired); intervall 1 (seit 1.7.0): dahinter 2 Werte Wilson-Intervall 95 % mit der
//         effektiven Pfadzahl (out 8 bzw. 12), intervall 0 wie bis 1.6.6;
//   op 34 weighted.mean: x = (x, w), par = (n, na_rm 0/1), out 1 (rv_wmean);
//   op 42 .calculate_ess: x = (q, d), par = (Verfahren, n, Länge q, Länge d, mit Übergangsmatrix 0/1), out 1 (rv_ess);
//   op 35 param_plateau: x = (v (n), ptr (n + 1, 0-basierte Anfaenge), idx (m, 1-basiert)), par = (n, m, lower_better
//         0/1, isint 0/1, art, regel), out 4 n + 1: Mittel, unguenstigster Wert, valid, ord, nok (rv_ps_plateau; art 0
//         Mittel, seit 1.7.0 art 1 gewichtetes Plateau; regel 0 Reihenfolge nach dem Plateau, seit 1.7.0 regel 1 bei
//         Gleichstand nach dem eigenen Wert);
//   op 36 .tax_rates: par = (rate, church_tax (NaN = keine Angabe), Guenstigerpruefung 0/1, marginal (NaN = keine
//         Angabe), include_soli 0/1, soli_rate, tariff_on 0/1), x leer, out 8 (rv_tax_rates);
//   op 37 result_index / .dashboard_returns: x = (w, F (n x a), t), par = (n, a, nt (0 oder n), art 0/1, base), out 2 n
//         bzw. (n - 1) + 2 n (rv_twr);
//   op 40 .ls_summary: x = adv, par = (n, tol), out 6 (rv_ls_summary);
//   op 43 regime_states: x = (M (T x m), ref (T), day (nd)), par = (T, m, nd, art 0 Spalte / 1 max.col, spalte, lag), out
//         nd + 1 (regime_pick);
//   op 44 regime_hmm vor den Starts: x = X (T x d), par = (T, d, ppy), out d d + 1: ridge, Fenster (hmm_prep), seit
//         1.7.0 out d d + 3: dazu loglik und BIC mit einem Zustand (hmm_eins); art 1: x leer, par = (1, T, d, k), out 3:
//         Mindestzahl der Perioden, Zahl der Parameter, Merker zu viele Parameter (hmm_mindest);
//   op 45 regime_hmm nach dem besten Start: x = (mu (k x d), S (d x d x k), A (k x k), p0 (k), smoothed (T x k)),
//         par = (T, d, k, ppy, ll), out k + k k + 2 k d + 3 k + 1 (hmm_order);
//   op 46 planning_goal, Raster: x = R (S x K), par = (S, K, start, goal, n_grid, regel_oben 0), out 3 + n_grid + 2 + K
//         (goal_grid); seit 1.7.0 mit den Zahlungen: x = (R, cf (h)), par = (..., h), out 3 + n_grid + 2 + K + 1;
//   op 47 Startwert des HMM: x = (X (T x d), cl (T oder leer), ridge (d x d)), par = (T, d, k, win, art 0 Klassen /
//         1 Rang), out k d + d d k + k k + 1 (hmm_init);
//   op 38 calculate_skewness / calculate_kurtosis: x = v, par = (na_rm 0/1, excess 0/1, regel 0 Streuung exakt 0 / 1
//         Rauschschwelle sl_num_sd_eff wie simulation()), out 4: Schiefe, Kurtosis, je 1 = logisches NA (zu wenige Werte,
//         Streuung 0 oder nicht endlich, NA ohne na_rm; sl_num_moments, core/slc_gnu_num.h);
//   op 39 Formeln: par = (welche, na, nb, extra), x = (a, b); 1 .pow1m(a, b), 2 .cagr_q(a, b) (Länge 1: genaue Fassung
//         wie R, sonst R's ^ mit Recycling), 3 .log1mr2(a) (out na + 1, letztes: Zahl der NaN von log), 4 .geo_ret(a),
//         5 .geo_ann(a, extra), 6 .near_eq(a, b, tol = extra) (1, 0, NA);
//   op 25 scenario_risk: x = (r, q) je n, par = (n, alpha), out 8 (rv_scen_risk);
//   op 48 dependence_analysis, rollierende Korrelation: x = X (n x d), par = (n, d, w, regel), out n d (d - 1) / 2 + 1
//         (rv_dep_rollcor; regel 0 = wie bis 1.6.6; regel 1 seit 1.7.0: Fenster, in denen eine der Reihen ohne
//         Schwankung ist (Standardabweichung <= SL_SD_FLACH), NA; letzter Wert: Zahl dieser Fenster);
//   op 49 dependence_analysis, Pruefung auf Schwankung und Blocklaenge: x = X (n x d), par = (n, d, regel), out d + 1
//         (rv_dep_block; regel 0 = Standardabweichung > 0 wie bis 1.6.6; andere Werte nicht zugelassen);
//   op 50 tail_covar: x = (ys (n), Xa (n x na), M (n x m)), par = (n, na, m, q, B), out na (8 + 3 n) (rv_tail_covar; B 0,
//         andere Werte bis zur Korrekturstufe nicht zugelassen);
//   op 51 .front_best / .front_flat: x = (sharpe, expected_return) je n, par = (n), out 2: Punkt "Max. Sharpe" (1-basiert,
//         0 = keiner), 1 = Sharpe Ratio auf der ganzen Grenze gleich;
//   op 52 .opt_flat: x = S (N x N), par = (N, Verfahren 0 alle / 1..10 wie opt_weights, regel), out N: 1 = ohne Schwankung
//         (sqrt(max(diag, 0)) <= SL_SD_FLACH), regel 0 = nur inverse_vol, risk_parity, hrp bei N > 1 (wie bis 1.6.6),
//         regel 1 (seit 1.7.0) dazu max_sharpe und max_diversification;
//   op 53 Standard-block von portfolio_optimize(resample): x leer, par = (T), out 1 (boot_block_std).
//   op 54 Blocksummen von overfit_pbo: x = R (T x N), par = (T, N, S, metric), out 5 S N + 5 N (pbo_blocks);
//   op 55 Dashboard (rv_dash), par[0] = Art: 0 Zahlungen je Tag als Summe über die Anlagen: x = Zahlungen der a Anlagen
//         hintereinander, par = (0, n, a, Längen), Summe der Reihe nach mit Wiederverwendung der kürzeren Länge wie R
//         (andere Gesamtlänge als n: Nullen), out n + 2: Zahlungen, Sparplan (Zahlung ungleich 0 ab Tag 2), Zahl der
//         Längenwarnungen; 1 Gesamtrendite: par = (1, Sparplan 0/1, letzter Indexwert, erster und letzter Depotwert),
//         out 1; 2 Volatilität p. a.: par = (2, sd, ppy), out 1; 3 max(x) wie R: out 2 (Wert, 1 = leer); 4
//         Startkapital: x = Zahlungen am Starttag, par = (4, invested[1]), out 1; 5 rollierende Renditen: x = (Renditen
//         (n - 1), Tageszahlen (n)), par = (5, n, Fenster in Jahren), out n + 5: Fenster in Kalendertagen, erste Zeile
//         mit Wert (1-basiert, 0 ohne), Zahl der Werte, Zahl und Einheit des Titels (0 Tage, 1 Monate, 2 Jahre), Werte
//         (seit 1.7.0; bis 1.6.6 feste Zeilenzahl); 6
//         Monatsrenditen: x = (c(0, Renditen), Jahr, Monat) je n, par = (6, n, Zahl der Jahre ny), out ny + 12 ny:
//         Jahre, Matrix zeilenweise (NA ohne Wert); 7 rollierende Korrelation: x = (rx, ry) je m, par = (7, m), out
//         m + 3: Fenster, zeichenbar 0/1, Gesamtkorrelation, Werte; 8 Tagesrenditen in Prozent: par = (8, n), out
//         n + 2 (dazu kleinste, größte); 9 Verteilung: x = (Renditen in Prozent (n), Klassengrenzen (nb)), par = (9, n,
//         nb), out 4 + 2 nbe - 1 + 200 mit nbe = max(nb, 2): Mittel, sd, sd > 0, Klassenbreite, Grenzen, Anzahlen wie
//         hist(), 100 Stützstellen wie seq(), skalierte Normaldichte; 10 Beträge: x = Beträge, par = (10, signif3),
//         out 4 n: v, Stellen, Einheit 0/1/2, Zustand (1 fehlt: NaN, 0, 0; 2 unendlich: ±Inf, 0, Mio.); 11
//         Strategievergleich: x = (CAGR, max.
//         Drawdown, Volatilität p. a., Sharpe) je Ergebnis, par = (11), out 16: Werte (in Prozent außer Sharpe),
//         Differenz, Wertung 0 neutral, 1 besser, 2 schlechter; seit 1.7.0 12 Linien je Vorzeichen: x = (Tage, Werte)
//         je m, par = (12, m), out 1 + 3 (2 m - 1): Zahl der Punkte k, x, Werte >= 0, Werte < 0 (Übergang an der
//         Nulllinie in beiden, sonst NaN; nach k NaN); 13 Ausschnitt der Zielplanung: x = Gitter (n), par = (13, n, goal,
//         start_value), out n: 1 gezeichnet; 14 Zeile der Linie beim besten Wert: x = Werte (n), par = (14, n, Richtung
//         0/1/2), out 1 (1-basiert, 0 ohne).
//   op 56 Bootstrap (rv_boot), par[0] = Art: 0 Gewichte w / sum(w) * length(w): x = w, par = (0), out wie x; 1 Versuche:
//         x = (tries, ok 0/1) je n, par = (1, n), out 5: Versuche, Erfolge, ungültige, Anteil ungültiger, in Prozent; 2
//         häufigste Länge (bei Gleichstand die kleinste): x = Längen (mindestens eine), par = (2), out 1; 3 Kennzahlen
//         der Studie: x = (drawdowns (nd), buys (nb), sells (ns)), par = (3, nd, nb, ns), out 4: quantile(drawdowns,
//         c(0.5, 0.9)) (NA ohne Werte), sum(buys) + sum(sells), 1 = NA/NaN in drawdowns (Quantile dann NA); 4 Niveau
//         einer Rate: x = (Rate in Prozent p. a. (m), Tage (m + 1)), par = (4, m), out m + 1: cumprod(c(1, (1 + r /
//         100)^(diff(Tage) / 365.25))); 5 automatische Blocklänge: x = Bruttorenditen R (T x k), par = (5, T, k, Spalte
//         0 stationary / 1 circular), out 1: max(1, round(max)) über op 31 von log(R) ohne Umformung und mit Betrag;
//         seit 1.7.0: 6 Stichprobenmittel (Mittelregel slc_mean_ix, Drift "sample" von garch/gjr_garch): x (mindestens
//         ein Wert), par = (6), out 1; 7 Prüfung von reset (sl_boot_reset_check): x = Bruttorenditen (n x k), par =
//         (7, n, k), out 3: Code (0 in Ordnung, 1 Wert >= 2, 2 Spiegelbild 2 mu - v <= 0), Zeile, Spalte (1-basiert).
//   op 57 Entnahme (rv_wd), par[0] = Art: 0 exp_return-Standard: par = (0, stock_share), out 1: 5 s / 100 + 1.9 (1 -
//         s / 100); 1 Anschaffungskosten der offenen Lots: x = (units, price, vp aller Lots, cash je Anlage), par = (1,
//         Zahl der Anlagen na, Endwert sv, Lots je Anlage), out 2: Summe je Anlage sum(units price) + sum(vp) + cash,
//         deren Summe, 100 Basis / sv; 2 Anschaffungskosten aus Einzahlungen: x = Zahlungen ab Tag 2, par = (2,
//         Startbetrag, sv), out 2: Startbetrag + sum(pmax(x, 0)), 100 Betrag / sv; 3 alle gleich: x = v, par = (3, tol),
//         out 2: all(abs(v - v[1]) < tol) (1, 0, NA wie all()), v[1] / 2; 4 Sparer-Pauschbetrag: par = (4, Betrag,
//         schon genutzt), out 2: max(0, Betrag - genutzt) bzw. -1 ohne Nutzung, 1 = genutzt > 0; 5 Inflation je
//         Periode: par = (5, Prozent p. a., ppy), out 1: (1 + i / 100)^(1 / ppy); 6 Einkommen je Planjahr: x = (start,
//         end, amount) je n Eintraege (end auch Inf), par = (6, ny, n), out ny: Summe der Betraege von max(1,
//         ceiling(start)) bis min(ny, floor(end)); 7 Erschoepfungsjahr: x = (Periode der Erschoepfung (m), Horizont (m,
//         nur mit Horizont)), par = (7, ppy, m, mit Horizont 0/1), out m bzw. 4 m: ceiling(Periode / ppy), Erfolg bis
//         zum Horizont (NA oder Jahr > H), 1 = Jahr <= H, Jahr bzw. NA; 8 Bisektion: x = (lower, upper), par = (8,
//         tol), out 2: 1 = upper - lower > tol, (lower + upper) / 2; 9 Horizont ab Jahr y: x = H, par = (9, y), out
//         wie x: H >= y (1/0); 10 min(x, na.rm = TRUE): par = (10), out 2: Wert (Inf ohne Werte), 1 = ohne Werte; 11
//         gezogene Laufzeiten: x = ganze Zahlen (mindestens eine), par = (11), out 5: Mittel, Median, 0,9-Quantil,
//         kleinste, groesste; 12 Kirchensteuer als Anteil: par = (12, Satz in Prozent, NaN = keine Angabe), out 1;
//         13 Abgeltungsteuersatz mit Kirchensteuer: par = (13, k), out 1: 0.25 / (1 + 0.25 k); 14 reale Renditen:
//         x = (Renditen, Inflation) je nr x nc, par = (14, nr, nc, ppy), out nr nc (ppy 1: Quotienten) bzw. (nr %/%
//         ppy) nc: Produkt der Quotienten je Jahr; 15 Konsumzeilen der Zusammenfassung (seit
//         1.7.0): x leer, par = (15, letztes Jahr L >= 1), out mindestens m + 1: m, Jahre 1, 10, 20, ... unter L und L.
//   op 58 dependence, regimes, vine (rv_dep), par[0] = Art: 0 .pobs: x = v, par = (0), out wie x: rank(v, "average") /
//         (n + 1) (NA zuletzt wie rank); 1 Vergleich mit einer Schwelle: x = v, par = (1, s, 0 v >= s / 1 v < s), out wie
//         x: 1, 0, NA; 2 cut(x, breaks) als Code: x = (x (n), breaks (nb)), par = (2, n, nb, right, include_lowest), out n:
//         Intervall der sortierten Grenzen (0 = NA); 3 Zeilen je Klasse: x = Codes, par = (3, nl), out nl; 4 Skala der
//         Quantilsregression: x = y, par = (4), out 1: max(sd(y), 1e-12); 5 Blocklaenge der Tail-Regression: x = y,
//         par = (5), out 1: min(max(2, Blocklaenge "stationary" von |y - mean(y)| wie op 31), n / 10); 6 Logarithmus:
//         x = M (nr x nc), par = (6, nr, nc, diff 0/1), out nr nc: log(M) bzw. (nr - 1) nc: diff(log(M)) je Spalte; 7
//         Laeufe: x = Bedingung 0/1 (n), par = (7, min_run), out 1 + 3 n: Zahl m der Laeufe von TRUE mit Laenge >=
//         min_run, je n Plaetze Anfang, Ende, Laenge (1-basiert); 8 Vine: x = (loglik, Parameterzahl) je ne Paare, par =
//         (8, ne, n), out 4: sum(loglik), Parameter, 2 np - 2 ll, log(n) np - 2 ll; 9 Viterbi: x = (lB (T x k), A
//         (k x k), p0 (k)), par = (9, T, k), out T + 1: Pfad aus lB, log(A), log(p0) (sl_hmm_viterbi), 1 = NA/NaN in lB,
//         log(A) oder log(p0) (Pfad dann 0); 10 which.max: x = v, par = (10), out 1 (1-basiert, 0 = kein Wert); 11
//         cut(seq_len(T), k): par = (11, T, k), out T + 1: Klassen, 1 = cut scheitert (k < 2, T < 1); 12 order(v)
//         (stabil, fehlende zuletzt): par = (12), out wie x (1-basiert); 13 min() bzw. max() wie R (fehlend vor Zahl, leer
//         Inf bzw. -Inf ohne Warnung): par = (13, 0 min / 1 max), out 1; 14 copula_fit mit criterion bic_aic (seit
//         1.7.1): x = (AIC (m), BIC (m)), par = (14, m), out m + 1: 1 = Unabhaengigkeit (kein BIC unter 0), danach
//         order(AIC) (1-basiert).
//   op 59 deep_analysis, data_prep, Hilfen (rv_da), par[0] = Art: 0 .da_deflate: x = (Tage (n), Preisindex (nc = 0
//         oder n), value (n), worth (nw = 0 oder n), flows (nf = 0 oder n)), par = (0, n, nc, nw, nf, inflation), out 2 +
//         2 n + nw + nf: 1 = NA im Preisindex, erste Zeile mit Preisindex (1-basiert, 0 = keine), Faktor f (ohne
//         Preisindex (1 + inflation / 100)^(Tage seit Beginn / 365.25)) / f[1], value / f, worth / f, flows / f; 1
//         .da_mwrr: x = (Tage (n), worth (n), flows (nf; nf != n wie lauter 0)), par = (1, n, nf, start), out 5 + 2 n:
//         Code (0 NA, 1 Wert, 2 .xirr_rate mit m Zahlungen, 3 Bedingung NA), Wert (.cagr_q(end / start, horizon)
//         ohne Zahlungen nach dem Start), horizon, end, m, Zeitpunkte (0 und Jahre der Zahlungen) und Betraege (start
//         und Zahlungen); 2 sum(buys) + sum(sells): x = (buys (nb), sells), par = (2, nb), out 1; 3 colMeans(M,
//         na.rm = TRUE): x = M (nr x 12), par = (3, nr), out 12; 4 v / cummax(v) - 1: par = (4), out wie x; 5 Zeitraum
//         von series_align: x = (Anfaenge (k), Enden (k), start (ns), end (ne)), par = (5, k, ns, ne, common 0/1, mit
//         start 0/1, mit end 0/1), out 2 (max()/min() wie R); 6 Bezugszeile von series_deflate: x = (Preisindex (n),
//         Tage (n), Bezugstag (nb 0/1)), par = (6, n, nb), out 2: erste Zeile mit Preisindex, Bezugszeile (which.min
//         des Abstands; 1-basiert, 0 = keine); 7 Preisindex vor seinem ersten Datum NA: x = (v (n), Tage (n), Tage des
//         Preisindex (m)), par = (7, n, m), out n + 2: v, min, max der Tage ohne NA (leer Inf bzw. -Inf); 8 which.min
//         bzw. which.max: par = (8, 0 min / 1 max), out 1 (1-basiert, 0 = kein Wert); 9 v[-1] / v[-n] - 1: par = (9),
//         out n - 1; 10 Anteil: x = 0/1 (n), par = (10, s), out 1: 1 = n > 0 und mean(x) >= s (wie mean() logischer
//         Werte).
//   op 60 optimize, analysis_tests (rv_optat), par[0] = Art: 0 Verweis auf op 59 Art 9 (gleiche Rechnung v[-1] /
//         v[-n] - 1, x = v, par = (0), out max(n - 1, 0); die Sprachen rufen op 59 Art 9); 1 Bereiche von
//         signal_analysis wie cutb(): x = (v (n, ohne NA), breaks (nb, 0 = aus k)),
//         par = (1, n, k, nb), out 3 + 2 n + nb: Code (0 gut, 1 Grenzen doppelt: Fehler von cut), Zahl m der Grenzen,
//         n + 1 + nb Plaetze fuer die Grenzen (sortiert ohne NA/NaN; bei Code 1 die Grenzen vor sort()), Bereich je Wert
//         (1-basiert, 0 = NA); Grenzen aus k: sort(unique(v)) mit hoechstens k Werten c(-Inf, u[-1], Inf), sonst
//         unique(quantile(v, (0:k) / k)) (seit 1.7.1; bis 1.7.0 seq(0, 1, length.out = k + 1)), erste -Inf, letzte
//         Inf, Bereiche wie cut(include.lowest = TRUE, right = FALSE); 2 ppy aus Daten: x = Tage, par = (2, Zahl nr der Renditen), out 1: (nr - 1) / ((max -
//         min) / 365.25); 3 result_heatmap, Jahresenden: x = (Tage, aufgefuellt 0/1, Werte) je m, par = (3, m,
//         max_years), out 2 m + 6: 1 = keine Luecken (R warnt bei max()), ny, H = min(max_years, ny) (0 bei ny < 1),
//         Zahl k der Jahresenden, Jahre (m + 1 Plaetze), Werte (m + 1 Plaetze); 4 result_heatmap, Matrix: x = (Jahre,
//         Werte) je k, par = (4, k, ny, H), out ny H + 5 H + ny + 1: M (ny x H, .cagr_q), je Haltedauer min, median, max
//         (ohne NA; leer Inf, NA, -Inf), Anteil negativ (leer NaN), Zahl, Startjahre + 1 (ny), Zahl leerer Spalten; 5
//         Resampling: x = wb (B x N), par = (5, B, N), out N: colMeans(wb) / sum(colMeans(wb)); 6 portfolio_rolling mit
//         window: x = (Tage (n), Termine (m, 1-basiert)), par = (6, n, m, window), out 1 + 2 m: Zahl der Termine ab Tag 1 +
//         round(window 365.25), diese Termine, je Termin die erste Zeile mit Tag > Tag des Termins - Fenster
//         (findInterval + 1); 7 portfolio_rolling, Gewichte: x = M (m x N, Zeile mit NA/NaN = gescheitert), par = (7, m,
//         N), out 1 + m N + m: 1 / N, M mit 1 / N in gescheiterten Zeilen, Umschlag rowSums(abs(M - Vorzeile)) (vor der
//         ersten Zeile 1 / N).
//   op 61 overfitting, param_search, sensitivity (rv_ofps), par[0] = Art: 0 Spalten mit endlichem Wert: x = R (n x N),
//         par = (0, n, N), out N + 1: Zahl m, Spalten (1-basiert, Rest 0); 1 Ueberrenditen: x = R, par = (1, risk_free,
//         ppy), out wie x: R - risk_free / 100 / ppy; 2 overfit_pbo: x = (lambda, is_best, oos_best) je C, par = (2, C),
//         out 4: 1 = mindestens zwei Paare is_best/oos_best ohne NA, Zahl NA in lambda, pbo (Anteil lambda <= 0),
//         prob_loss (Anteil oos_best < 0 bei lambda ohne NA; NA ohne Wert, mean() logischer Werte); 3 Druck von
//         overfit_pbo: x = (lambda (nl), oos_best, oos_median (je nb)), par = (3, nl, nb, pbo, n_combos), out 3:
//         sqrt(pbo (1 - pbo) / n_combos), median(lambda, na.rm = TRUE), Anteil oos_best > oos_median ohne NA (leer
//         NaN); 4 Histogramm der Logits: x = endliche Werte, par = (4, nb), out 4 + nb: lo, hi (min/max, leer -1/1,
//         gleich +-0.5), Breite (hi - lo) / nb, max(1, groesste Anzahl), Anzahlen (Klasse floor((v - lo) / Breite),
//         begrenzt auf 0..nb-1); 5 sort(x) ohne NA: par = (5), out wie x; 6 order(v, decreasing, na.last): par = (6,
//         decreasing 0/1, na.last 1 hinten / 0 vorne / -1 entfernen), out n + 2: Zahl m, Zahl der Werte ohne NA,
//         Positionen (1-basiert, Rest 0); 7 bester Hebel: x = v, par = (7, tol), out 2: which.max (1-basiert, 0 =
//         kein Wert), 1 = mehr als ein Wert gleichauf mit dem besten (wie .near_eq); 8 Hebelreihe: par = (8), out n + 1:
//         Werte <= 0 als 1e-8, 1 = kein Wert <= 0, aber NA (R: Fehler von if), mit out n + 2 dazu 1 = Knock-out; 9 planning_lumpsum_vs_dca je Start: x =
//         (je Anlage worth der Einmalanlage und Kurs ab Zeile k (je m)), (je Anlage worth und Kurs am Ende des
//         Sparplans, Kurs am letzten Tag, money), (letzter DCA-Depotwert, letzter und k-ter Indexwert)), par = (9, A,
//         m), out 2: 1 = Stueckzahlen konstant (|u - u[1]| <= 1e-9 max(1, |u[1]|), u = worth / Kurs endlich), DCA-Ende
//         (Summe ueber die Anlagen worth / Kurs * Kurs am letzten Tag + money bzw. letzter Wert * Index am Ende /
//         Index in Zeile k), mit par = (9, A, m, 1) stets die Naeherung (seit 1.7.0); 10 Quotient: x = (a, b) je n, par = (10, minus_1 0/1), out n: a / b bzw. a / b - 1;
//         11 sharpe_deflated: x leer, par = (11, rho), out 2: 1 = rho NA/NaN, 1 = rho < 0; 12 Zinsen der offenen
//         Raten (seit 1.7.0): x = (amount, Rate, invested (n), Tageszahlen (n)), par = (12, n, cash_rate, Zahl der
//         Raten M), out 1: Rest des Geldes nach der M-ten Rate (Zins je Kalendertag (1 + cash_rate / 100)^(1 / 365,25);
//         Raten am ersten Tag und an Tagen mit steigendem invested); 13 Starttermine (seit 1.7.0): x = (Tageszahlen
//         der Zeilen (n, aufsteigend), Kurse je Anlage (A x n)), par = (13, n, A, letzter erlaubter Start), out 1 + 2 n:
//         Zahl m, m Monatserste des Kalenders mit Handelstag im selben Monat ab dem Ersten, m erste Handelstage (Zeile
//         mit mindestens einem Kurs; Rest 0).
//   op 62 signals, tactical, planning, tax_tariff (rv_tsp), par[0] = Art: 0 EMA der Signale: x = v, par = (0, n, 0
//         .sig_ema / 1 .ema), out wie x: Start mit dem Mittel der ersten n Werte, dann filter(a v, 1 - a, "recursive"),
//         a = 2 / (n + 1), sonst NA; .ema ab dem ersten vorhandenen Wert bis zum Ende, .sig_ema bis vor den naechsten
//         fehlenden Wert (mit unendlichen Werten wie .ema); 1 Hinweise der Handelstage: par = (1, 0 Tabelle / 1 Vektor,
//         k, c4, w), Tabelle: x = Tage, out 3: 1 = k > 0 und 20 k > Zahl der Werktage, Zahl der Werktage, NA; Vektor:
//         x leer, out 3: 1 = Wochenendmuster (w >= 4 und 5 c4 >= 4 w), w, Muster ab 4 Wochen (1/0, sonst NA); 2
//         Fortschreiben auf alle Zeilen: x = K (0/1), par = (2), out 1 + n: sum(K), cumsum(K) (0 als NA); 3 gleiche
//         Anteile: par = (3, n), out n: 1 / n; 4 bootstrap_pooled: x = Laendergewichte (0 oder nc Werte), par = (4,
//         nc, years, ppy, periods, L; NaN = nicht gesetzt), out nc + 2: L (Standard 10 ppy), Pfadlaenge (trunc(years
//         ppy) bzw. periods), Gewichte (Standard 1 / nc) / sum(); 5 Differenz: x = (a, b) je n, par = (5, n), out n:
//         b - a.
//   op 63 backcast, scenarios, Bindungshuellen (rv_bcsc), par[0] = Art: 0 Produkt: x = (a (n), b (n oder 1)), par =
//         (0, n), out n: a * b (Index mal Wechselkurs, Quadrat eines Werts); 1 Werte <= 0 als NA: par = (1), out wie
//         x (NA/NaN bleiben); 2 r_squared: x = (Korrelation), par = (2, m), out 1: c * c bei m - 1 > 2, sonst NA;
//         3 drag_per_day: x = (drag), par = (3), out 1: drag / 100 / 365 * 100; 4 erste Stelle mit Wert: par = (4),
//         out 1 (1-basiert, 0 = keine); 5 Renditen in Prozent: par = (5), out wie x: 100 * expm1(x); 6 Abweichung im
//         Quadrat: par = (6, mu), out wie x: (x - mu) ^ 2; 7 x leer, par = (7, n), out 1: 1 / n; 8 Korrelation aus
//         Kendalls tau: par = (8), out wie x: sin(pi * x / 2); 9 Raenge je Spalte: x = U (n x m), par = (9, n, m), out
//         wie x: rank(Spalte, na.last = "keep") (Mittel bei Gleichstand, NA/NaN als NA); 10 Symmetrisierung: x = r
//         (k x k, unten gefuellt, oben 0), par = (10, k), out k * k + 1: 1 = k = 1 und der Wert nicht in [1, 2)
//         (R: Fehler von diag), danach r + t(r) - diag(diag(r)); 11 Wurzel: par = (11), out wie x: sqrt(x) (NaN bleibt x);
//         12 Differenz: x = (a, b) je n, par = (12), out n: a - b; 13 Bereich der Kerndichte: x = v, par = (13,
//         cut, bw), out 2: min(v) - cut bw, max(v) + cut bw, ohne Werte oder mit nicht endlichem Wert 0 und 1.
//   op 64 Engine-Schicht (rv_eng), par[0] = Art, par[1] = n: 0 Steuerbericht von simulation(): x = (bonus je Anlage
//         (n), sparer_pauschbetrag_used_total, effective_tax_rate, sparer_pauschbetrag_annual, _remaining,
//         private_sale_gains_ytd, _losses_ytd), par = (0, n), out n + 3: 100 bonus (partial_exemption), used_total
//         rate (tax_saved), max(0, annual - remaining) (next_year, mit Pauschbetrag), gains - losses (private_sale_net); 1 summary.SimLevResult: x = (Zahlungen des ersten Tags je Anlage (n), worth[1],
//         worth[N], twr_index[N], invested[1], invested[N]), par = (1, n, Zahl der Tage, external_flows 0/1, mit
//         invested 0/1), out 4: n_years round(Tage / 365.25, 2), start_capital invested[1] - sum(Zahlungen, na.rm =
//         TRUE) (NA ohne invested), total_return_twr (twr_index[N] - 1 bzw. worth[N] / invested[1] - 1, ohne invested
//         / worth[1]), return_on_invested (worth[N] - I) / I mit I = invested[N] bzw. worth[1]; 2 offene Lots wie
//         Engine::open_lots_out: x = (date, remaining, price, vp, has_vp (nur mit Merker)) je n Lots, par = (2, n,
//         mit has_vp 0/1), out 1 + 4 n: Zahl k der Lots mit remaining > 0 (NaN zaehlt nicht), dann date, units,
//         price, vp je k Werte (vp 0 bei has_vp = 0), Rest 0.
//   op 65 svg, indicators, regime_hmm, dashboard (rv_svix), par[0] = Art: 0 Achsenteilung r_pretty: x leer, par =
//         (0, lo, hi, n, min_n), out 3 + Platz: Status (0 gut, 1 Teilung 0, 3 Einheit 0; bei 1 und 3 keine Marken;
//         Teilung unendlich: Fehler m.r_pretty), floor(0.5 + nu - ns), Zahl m der Marken, die ersten Marken
//         (ns + i) * unit (lo oder hi nicht endlich: eine Marke 0); 1 Wochenendtage: x = Tage, par = (1), out wie x:
//         1 = Samstag oder Sonntag ((floor(Tag) + 4) %% 7 in 6, 0), wenn ein Sonntag vorkommt, sonst 0 (NA/NaN 0);
//         2 cov2cor: x = V (p x p),
//         par = (2, p), out p * p + 1: cov2cor(V) wie stats (sl_r_cov2cor), 1 = Warnung von cov2cor; 3 Zahlungsreihen
//         des Dashboards: x leer, par = (3, Laengen je Anlage), out 1: 1 = zusammenfassbar (der Reihe nach gleich lang
//         oder Laenge 1, wie Broadcasting), 0 = Meldung c.dash_flows.
//   op 66 Spalten ohne Schwankung (seit 1.7.0, eine Pruefung fuer alle Funktionen, sl_num_flach in core/slc_gnu_num.h):
//         x = X (n x d), par = (n, d, art 0 Werte (Renditen) / 1 Kurse (einfache Renditen aufeinanderfolgender
//         endlicher Werte)), out d: 1 = ohne Schwankung (Standardabweichung der endlichen Werte <= SL_SD_FLACH,
//         mindestens zwei Werte), sonst 0.
// cx (seit 1.7.0, darf NULL sein): Warnungen der Verteilungsbausteine je Aufrufstelle in Reihenfolge, gleiche Texte
// mehrfach. Laengen nx, np, nout sind die tatsaechlichen Laengen der Felder; sie und die Abmessungen aus par[] prueft
// der Kern am Eingang jeder op bzw. Art (interner Fehler mit Feld und Zahlen, rv_len_ und rv_i64_ in
// core/slk_gnu_research.h), ebenso eine unbekannte op. false nur noch, wenn eine Rechnung intern scheitert oder Werte
// in x nicht passen.
static bool research_vec(int op, int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out,
                         sl_ctx* cx = nullptr) {
  const char* fn = "research_vec";
  if (nx < 0 || np < 0 || nout < 0)
    SIMLEV_FAIL("interner Fehler: %s: Länge negativ (x %lld, par %lld, out %lld Werte)", fn, (long long) nx,
                (long long) np, (long long) nout);
  if ((nx > 0 && !x) || (np > 0 && !par) || (nout > 0 && !out))
    SIMLEV_FAIL("interner Fehler: %s: Feld NULL bei Länge > 0 (x %lld, par %lld, out %lld Werte)", fn, (long long) nx,
                (long long) np, (long long) nout);
  switch (op) {
    case 11: return rv_op_11(nx, x, np, par, nout, out, cx);
    case 12: return rv_op_12(nx, x, np, par, nout, out, cx);
    case 14: return rv_op_14(nx, x, np, par, nout, out, cx);
    case 15: return rv_op_15(nx, x, np, par, nout, out, cx);
    case 16: return rv_op_16(nx, x, np, par, nout, out, cx);
    case 17: return rv_op_17(nx, x, np, par, nout, out, cx);
    case 19: return rv_op_19(nx, x, np, par, nout, out, cx);
    case 20: return rv_op_20(nx, x, np, par, nout, out, cx);
    case 21: return rv_op_21(nx, x, np, par, nout, out, cx);
    case 22: return rv_op_22(nx, x, np, par, nout, out, cx);
    case 23: return rv_op_23(nx, x, np, par, nout, out, cx);
    case 24: return rv_op_24(nx, x, np, par, nout, out, cx);
    case 26: case 27: return rv_op_26(op, nx, x, np, par, nout, out, cx);
    case 28: return rv_op_28(nx, x, np, par, nout, out, cx);
    case 29: return rv_op_29(nx, x, np, par, nout, out, cx);
    case 30: return rv_op_30(nx, x, np, par, nout, out, cx);
    case 51: return rv_op_51(nx, x, np, par, nout, out, cx);
    case 52: return rv_op_52(nx, x, np, par, nout, out, cx);
    case 53: return rv_op_53(nx, x, np, par, nout, out, cx);
    case 54: return rv_op_54(nx, x, np, par, nout, out, cx);
    case 55: return rv_op_55(nx, x, np, par, nout, out, cx);
    case 56: return rv_op_56(nx, x, np, par, nout, out, cx);
    case 57: return rv_op_57(nx, x, np, par, nout, out, cx);
    case 58: return rv_op_58(nx, x, np, par, nout, out, cx);
    case 59: return rv_op_59(nx, x, np, par, nout, out, cx);
    case 60: return rv_op_60(nx, x, np, par, nout, out, cx);
    case 61: return rv_op_61(nx, x, np, par, nout, out, cx);
    case 62: return rv_op_62(nx, x, np, par, nout, out, cx);
    case 63: return rv_op_63(nx, x, np, par, nout, out, cx);
    case 64: return rv_op_64(nx, x, np, par, nout, out, cx);
    case 65: return rv_op_65(nx, x, np, par, nout, out, cx);
    case 66: return rv_op_66(nx, x, np, par, nout, out, cx);
    case 41: return rv_op_41(nx, x, np, par, nout, out, cx);
    case 31: return rv_op_31(nx, x, np, par, nout, out, cx);
    case 32: return rv_op_32(nx, x, np, par, nout, out, cx);
    case 33: return rv_op_33(nx, x, np, par, nout, out, cx);
    case 34: return rv_op_34(nx, x, np, par, nout, out, cx);
    case 35: return rv_op_35(nx, x, np, par, nout, out, cx);
    case 36: return rv_op_36(nx, x, np, par, nout, out, cx);
    case 37: return rv_op_37(nx, x, np, par, nout, out, cx);
    case 43: return rv_op_43(nx, x, np, par, nout, out, cx);
    case 44: return rv_op_44(nx, x, np, par, nout, out, cx);
    case 45: return rv_op_45(nx, x, np, par, nout, out, cx);
    case 46: return rv_op_46(nx, x, np, par, nout, out, cx);
    case 47: return rv_op_47(nx, x, np, par, nout, out, cx);
    case 40: return rv_op_40(nx, x, np, par, nout, out, cx);
    case 42: return rv_op_42(nx, x, np, par, nout, out, cx);
    case 25: return rv_op_25(nx, x, np, par, nout, out, cx);
    case 48: return rv_op_48(nx, x, np, par, nout, out, cx);
    case 49: return rv_op_49(nx, x, np, par, nout, out, cx);
    case 50: return rv_op_50(nx, x, np, par, nout, out, cx);
    case 38: return rv_op_38(nx, x, np, par, nout, out, cx);
    case 39: return rv_op_39(nx, x, np, par, nout, out, cx);
    default:
      SIMLEV_FAIL("interner Fehler: %s: op = %d außerhalb {11, 12, 14..17, 19..66}", fn, op);
  }
}
}  // namespace

#endif
