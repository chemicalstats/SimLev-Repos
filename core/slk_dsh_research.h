// core/slk_dsh_research.h
// Rechenkerne des Dashboards , reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_dsh.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_dsh.cpp).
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
// Inhalt:     rv_dash_ext, rv_dash_betrag; Rechenarten rv_dash_0 bis rv_dash_12 (mit
//             DASH_TAGE_JAHR und DASH_MONATE_JAHR) und rv_svix_3.
#ifndef SLK_DSH_RESEARCH_H
#define SLK_DSH_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (hier eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gsp_special.h"
#include "slc_gkx_internal.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gel_elem.h"
#include "slc_gnu_rbase2.h"
#include "slk_gnu_research.h"

#include <vector>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>

#define DASH_EINHEIT_MIO 1e6
#define DASH_EINHEIT_TSD 1e3
#define DASH_RUND_TOL (1e-8)
#define DASH_TSD_GANZ 1000
#define DASH_TAGE_JAHR 365.25   /* Kalendertage je Jahr: Fenster und Annualisierung der rollierenden Renditen */
#define DASH_MONATE_JAHR 12     /* Titel der rollierenden Renditen: ganze Jahre bzw. Monate */
namespace simlev {

// ── Dashboard (plot.SimLevResult, plot_dashboard; seit 1.7.0) ───────────────────────────────────────────────────────
// R's max(x) bzw. min(x) ohne na.rm (summary.c rmax/rmin): erstes NaN, ein NA geht jedem NaN vor; leer: -Inf bzw. Inf
// und *leer = 1 (R warnt dann).
static double rv_dash_ext(int64_t n, const double* x, bool mx, int* leer) {
  double s = 0.0;
  bool upd = false;
  for (int64_t i = 0; i < n; ++i) {
    if (std::isnan(x[i])) { s = x[i]; upd = true; break; }
    else if ((mx ? x[i] > s : x[i] < s) || !upd) { s = x[i]; upd = true; }
  }
  if (leer) *leer = upd ? 0 : 1;
  return upd ? s : (mx ? -INFINITY : INFINITY);
}

// R's max(a, b) zweier Zahlen (NaN bzw. NA bleibt)
static inline double rv_dash_max2(double a, double b) { return simlev_max2(a, b); }

// sprintf("%.*f", d, v) als Zahl (as.numeric des Textes; "Inf", "NaN" wie R)
static double rv_dash_fmtnum(int d, double v) {
  char buf[512];
  SlcCNum cnum_;   // Text und Lesen mit Dezimalpunkt (seit 1.7.0)
  std::snprintf(buf, sizeof buf, "%.*f", d, v);
  return std::strtod(buf, nullptr);
}

// Wahl von Einheit und Nachkommastellen eines Betrags (format_amount): v = z / u, d Stellen, Einheit 0 (1), 1 (Tsd.),
// 2 (Mio.); Achsenwerte (s3 = 0) mit so vielen Stellen (0 bis 3), dass sie bis 1e-8 relativ exakt sind, Endwert
// (s3 = 1) mit 3 gültigen Stellen; erreicht der gerundete Betrag 1000, die nächste Einheit. Vergleiche mit NaN sind
// falsch; Zustand 1 = z fehlt, 2 = z unendlich. Seit 1.7.0 zeichnen die Sprachen beide Fälle statt abzubrechen:
// fehlend v = NaN, 0 Stellen, ohne Einheit (Text „NA“); unendlich v = z, 0 Stellen, Mio. („Inf Mio.“, „-Inf Mio.“).
static void rv_dash_betrag(double z, bool s3, double* o) {
  if (std::isnan(z)) { o[0] = z; o[1] = 0; o[2] = 0; o[3] = 1; return; }
  if (std::isinf(z)) { o[0] = z; o[1] = 0; o[2] = 2; o[3] = 2; return; }
  double u = std::fabs(z) >= DASH_EINHEIT_MIO ? DASH_EINHEIT_MIO : (std::fabs(z) >= DASH_EINHEIT_TSD ? DASH_EINHEIT_TSD : 1.0);
  double v = 0.0, d = 0.0;
  auto pick = [&](double uu) {
    u = uu;
    v = z / uu;
    if (s3) {
      const double lg = std::floor(sl_log10(rv_dash_max2(std::fabs(v), 1.0)));
      d = rv_dash_max2(0.0, 2 - lg);
    } else {
      d = 3;
      for (int k = 0; k <= 2; ++k)
        if (std::fabs(v - sl_r_fround(v, k)) < DASH_RUND_TOL * rv_dash_max2(1.0, std::fabs(v))) { d = k; break; }
    }
  };
  pick(u);
  const bool dok = d >= 0 && d <= 3;
  if (dok && u < DASH_EINHEIT_MIO && std::fabs(rv_dash_fmtnum((int) d, v)) >= DASH_TSD_GANZ) pick(u * DASH_TSD_GANZ);
  if (s3 && d > 0 && d <= 3 && std::fabs(rv_dash_fmtnum((int) d, v)) >= sl_r_pow1(10.0, 3 - d)) d -= 1;
  o[0] = v; o[1] = d; o[2] = u == DASH_EINHEIT_MIO ? 2 : (u == DASH_EINHEIT_TSD ? 1 : 0); o[3] = 0;
}

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

// op 55 Art 0 (rv_dash; dsh_flows_tag): Zahlungen je Tag: Summe über die Anlagen
static inline bool rv_dash_0(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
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

// op 55 Art 1 (rv_dash; dsh_total_return): Gesamtrendite: Index bzw. Endwert / Startwert
static inline bool rv_dash_1(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 5); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
  if (par[1] != 0) out[0] = par[2] - 1;
  else { const double q = par[4] / par[3]; out[0] = q - 1; }
  return true;
}

// op 55 Art 2 (rv_dash; dsh_ann_vol): Volatilität p. a.: sd * sqrt(ppy)
static inline bool rv_dash_2(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 3); rv_len_(fn, "x", nx, 0); rv_len_(fn, "out", nout, 1);
  const double r = std::sqrt(par[2]);
  out[0] = par[1] * r;
  return true;
}

// op 55 Art 3 (rv_dash; dsh_max_r): max(x) wie R
static inline bool rv_dash_3(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 2);
  int leer = 0;
  out[0] = rv_dash_ext(nx, x, true, &leer); out[1] = leer;
  return true;
}

// op 55 Art 4 (rv_dash; dsh_start_capital): Startkapital: invested[1] - sum(Zahlungen am Starttag)
static inline bool rv_dash_4(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, 1);
  const double s = sl_r_sum(nx, x, 0);
  out[0] = par[1] - s;
  return true;
}

// op 55 Art 5 (rv_dash; dsh_rolling): rollierende Renditen, kalendergenau annualisiert
static inline bool rv_dash_5(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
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

// op 55 Art 6 (rv_dash; dsh_monthly): Monatsrenditen (Jahre x 12, zeilenweise)
static inline bool rv_dash_6(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 3);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), ny = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, 3 * n); rv_len_(fn, "out", nout, ny + 12 * ny);
  const double* r = x; const double* yr = x + n; const double* mo = x + 2 * n;
  std::vector<int64_t> key((size_t) n), idx((size_t) n);
  for (int64_t i = 0; i < n; ++i) {
    if (!(mo[i] >= 1 && mo[i] <= 12) || !(std::fabs(yr[i]) <= 1e15) || yr[i] != std::floor(yr[i]) ||
        mo[i] != std::floor(mo[i])) return false;                 // Jahr unendlich: Ueberlauf des Schluessels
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

// op 55 Art 7 (rv_dash; dsh_rolling_cor): rollierende Korrelation zweier Renditereihen
static inline bool rv_dash_7(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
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

// op 55 Art 8 (rv_dash; dsh_daily_pct): Tagesrenditen in Prozent, kleinste und größte
static inline bool rv_dash_8(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 2);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  rv_len_(fn, "x", nx, n); rv_len_(fn, "out", nout, n + 2);
  for (int64_t i = 0; i < n; ++i) out[i] = x[i] * 100;
  out[n] = rv_dash_ext(n, out, false, nullptr); out[n + 1] = rv_dash_ext(n, out, true, nullptr);
  return true;
}

// op 55 Art 9 (rv_dash; dsh_distribution): Verteilung: Klassen wie hist(), Normaldichte
static inline bool rv_dash_9(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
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

// op 55 Art 10 (rv_dash; dsh_amount): Beträge: Einheit und Stellen (format_amount)
static inline bool rv_dash_10(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "par", np, 2); rv_len_(fn, "out", nout, rv_n(4) * nx);
  const bool s3 = par[1] != 0;
  for (int64_t i = 0; i < nx; ++i) {
    double o[4];
    rv_dash_betrag(x[i], s3, o);
    out[i] = o[0]; out[nx + i] = o[1]; out[2 * nx + i] = o[2]; out[3 * nx + i] = o[3];
  }
  return true;
}

// op 55 Art 11 (rv_dash; dsh_compare): Strategievergleich: Werte, Differenz, Wertung
static inline bool rv_dash_11(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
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

// op 55 Art 12 (rv_dash; dsh_sign_lines): Linien je Vorzeichen mit Übergang an der Nulllinie
static inline bool rv_dash_12(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_dash";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 14);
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

// op 65 Art 3 (rv_svix; dsh_flows_ok): Laengen der Zahlungsreihen zusammenfassbar
static inline bool rv_svix_3(int64_t nx, const double* /* x */, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_svix";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 3);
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
}  // namespace

#endif
