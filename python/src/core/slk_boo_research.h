// core/slk_boo_research.h
// Rechenkerne des Bootstraps: Blocklaenge, gewichtete Quantile , reine
// Rechnung ohne R, Python und Julia.
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA: R ruft die Kerne ueber die
// .Call-Huellen in r/src/b_boo_research.cpp auf (sie wandeln nur die R-Objekte um),
// Python ueber das Erweiterungsmodul simlev._ext (python/src/_ext_boo_research.cpp).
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
// Inhalt:     bst_min2, rv_pw_block, rv_block_length, rv_wquantile, rv_op_31, rv_op_33, rv_op_42; Rechenarten
//             rv_boot_0 bis rv_boot_2, rv_boot_5 bis rv_boot_7, rv_tsp_4.
#ifndef SLK_BOO_RESEARCH_H
#define SLK_BOO_RESEARCH_H

// Gleitkomma: Diese Datei setzt selbst kein Pragma und prueft __FAST_MATH__ nicht. Abbruch bei -ffast-math und
// (nur unter Clang) #pragma STDC FP_CONTRACT OFF stehen in slc_gkx_internal.h (ueber slk_gnu_research.h eingebunden).
// GCC beachtet das Pragma nicht und bekommt -ffp-contract=off als Schalter: R (r/src/Makevars), Python (setup.py)
// und Julia (julia/deps/build.jl) uebersetzen damit und setzen SIMLEV_FP_CONTRACT_BY_FLAG.

#include "slk_iho_core.h"
#include "slc_gsp_special.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gnu_rbase2.h"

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
#include "slk_gnu_research.h"
#include "slk_sim_research.h"
#include "slc_models.h"

#define WILSON_P_OBEN (0.975)   /* Wilson-Intervall 95 %: z = qnorm(0,975) */
#define PW_N_MIN 20
#define PW_KN_MIN 5.0
#define PW_M_FAKTOR 2.0
#define PW_KERN_FLACH 0.5
namespace simlev {
static inline double bst_min2(double a, double b) { return simlev_min2(a, b); }
static inline double bst_pmin(double x, double c) { return x != x ? x : (x < c ? x : c); }
// gleiche Werte im Sinn von unique() (fehlende Werte untereinander gleich, 0 == -0)
static inline bool bst_same(double a, double b) {
  if (a == a || b == b) return a == b;
  return true;
}

// .pw_block (Politis, White 2004; Fenster nach Patton, Politis, White 2009): out 2 (stationär, zirkulär)
static void rv_pw_block(int64_t n, const double* x, double* out) {
  out[0] = out[1] = 1.0;
  if (n < PW_N_MIN) return;
  const double dn = (double) n, l10 = sl_log10(dn);
  const double KN = std::max(PW_KN_MIN, std::sqrt(l10));
  const double mmax = std::ceil(std::sqrt(dn)) + KN;
  const double bmax = std::ceil(std::min(3 * std::sqrt(dn), dn / 3));
  const double crit = 2 * std::sqrt(l10 / dn);
  const double m = sl_r_mean(n, x);
  std::vector<double> xc((size_t) n), pr((size_t) n);
  for (int64_t i = 0; i < n; ++i) xc[(size_t) i] = x[i] - m;
  auto acov = [&](int64_t k) {
    for (int64_t i = 0; i < n - k; ++i)
      pr[(size_t) i] = xc[(size_t) i] * xc[(size_t) (i + k)];
    return sl_r_sum(n - k, pr.data(), 0) / dn;
  };
  const double r0 = acov(0);
  if (!std::isfinite(r0) || r0 <= 0) return;
  const int64_t L = (int64_t) std::floor(mmax);
  std::vector<double> A((size_t) L);
  std::vector<char> insig((size_t) L);
  for (int64_t k = 1; k <= L; ++k) {
    A[(size_t) (k - 1)] = acov(k);
    insig[(size_t) (k - 1)] = std::fabs(A[(size_t) (k - 1)] / r0) < crit;
  }
  const int64_t KNi = (int64_t) std::ceil(KN);
  int64_t mhat = 0;
  for (int64_t k = 1; k <= std::max<int64_t>(0, L - KNi + 1) && !mhat; ++k) {
    bool all = true;
    for (int64_t j = k; j < k + KNi; ++j) if (!insig[(size_t) (j - 1)]) { all = false; break; }
    if (all) mhat = k;
  }
  if (!mhat) {
    for (int64_t k = L; k >= 1; --k) if (!insig[(size_t) (k - 1)]) { mhat = k; break; }
    if (!mhat) mhat = 1;
  }
  const double M = std::min(PW_M_FAKTOR * (double) mhat, std::floor(mmax));
  const int64_t Mi = (int64_t) M;
  std::vector<double> t1((size_t) Mi), t2((size_t) Mi);
  for (int64_t k = 1; k <= Mi; ++k) {
    const double t = std::fabs((double) k / M);
    const double lam = t <= PW_KERN_FLACH ? 1.0 : (t <= 1 ? 2 * (1 - t) : 0.0);
    t1[(size_t) (k - 1)] = lam * (double) k * A[(size_t) (k - 1)];
    t2[(size_t) (k - 1)] = lam * A[(size_t) (k - 1)];
  }
  const double G = 2 * sl_r_sum(Mi, t1.data(), 0);
  const double g0 = r0 + 2 * sl_r_sum(Mi, t2.data(), 0);
  if (g0 <= 0) return;
  const double n13 = sl_r_pow1(dn, 1.0 / 3);
  const double b_sb = sl_r_pow1(2 * (G * G) / (2 * (g0 * g0)), 1.0 / 3) * n13;
  const double b_cb = sl_r_pow1(2 * (G * G) / ((4.0 / 3) * (g0 * g0)), 1.0 / 3) * n13;
  out[0] = bst_min2(bst_max2(1.0, b_sb), bmax);
  out[1] = bst_min2(bst_max2(1.0, b_cb), bmax);
}

// bootstrap_block_length: X T x k; je Spalte (endlich = 1: nur endliche Werte) Umformung 0 keine, 1 |v - mean(v)|,
// 2 (v - mean(v))^2, dann .pw_block; out 2 k (je Spalte stationär, zirkulär)
static void rv_block_length(int64_t T, int64_t k, const double* X, int tr, bool endlich, double* out) {
  std::vector<double> v((size_t) T);
  for (int64_t j = 0; j < k; ++j) {
    int64_t m = 0;
    for (int64_t i = 0; i < T; ++i) {
      const double a = X[i + T * j];
      if (!endlich || std::isfinite(a)) v[(size_t) m++] = a;
    }
    if (tr != 0) {
      const double mu = sl_r_mean(m, v.data());
      for (int64_t i = 0; i < m; ++i) {
        const double d = v[(size_t) i] - mu;
        v[(size_t) i] = tr == 1 ? std::fabs(d) : d * d;
      }
    }
    rv_pw_block(m, v.data(), out + 2 * j);
  }
}

// .wquantile(x, w, probs) mit R's Regeln: ok = is.finite(x) & is.finite(w) (Recycling), x[ok], w[ok]; gleiche Gewichte
// -> quantile Typ 7; sonst gewichteter Typ 7 (Akinshin 2023) mit Kish-Stichprobengröße. *code: 0, 1 = Fehler von
// if (!(sw > 0)) (NA), 2 = Fehler von quantile (NA in x); *lw = 1: Warnung der Länge aus is.finite(x) & is.finite(w).
static bool rv_wquantile(int64_t nx, const double* x, int64_t nw, const double* w, int64_t np, const double* p,
                         double* out, int* code, int* lw) {
  *code = 0; *lw = 0;
  for (int64_t i = 0; i < np; ++i) out[i] = SIMLEV_NA;
  if (nx == 0 || nw == 0) return true;
  const int64_t L = std::max(nx, nw);
  if (L % std::min(nx, nw) != 0) *lw = 1;
  std::vector<double> xo, wo;
  for (int64_t i = 0; i < L; ++i) {
    if (!(std::isfinite(x[i % nx]) && std::isfinite(w[i % nw]))) continue;
    xo.push_back(i < nx ? x[i] : SIMLEV_NA);
    wo.push_back(i < nw ? w[i] : SIMLEV_NA);
  }
  const int64_t m = (int64_t) xo.size();
  if (m == 0) return true;
  bool eq = true;
  for (int64_t i = 1; i < m && eq; ++i) eq = bst_same(wo[(size_t) i], wo[0]);
  if (eq) {
    for (int64_t i = 0; i < m; ++i) if (xo[(size_t) i] != xo[(size_t) i]) { *code = 2; return true; }
    return sl_r_quantile(m, xo.data(), np, p, 7, out) == SL_OK;
  }
  const double sw = sl_r_sum(m, wo.data(), 0);
  if (sw != sw) { *code = 1; return true; }
  if (!(sw > 0)) return true;
  std::vector<int64_t> o((size_t) m);
  int64_t no = 0; const int dec = 0;
  if (slc_r_order(m, 1, xo.data(), &dec, 1, o.data(), &no) != 0 || no != m) return false;
  std::vector<double> xs((size_t) m), ws((size_t) m), r((size_t) m), l((size_t) m), sq((size_t) m), t((size_t) m);
  for (int64_t i = 0; i < m; ++i) {
    xs[(size_t) i] = xo[(size_t) (o[(size_t) i] - 1)];
    const double a = wo[(size_t) (o[(size_t) i] - 1)];
    ws[(size_t) i] = a / sw;
    sq[(size_t) i] = ws[(size_t) i] * ws[(size_t) i];
  }
  sl_r_cumsum(m, ws.data(), r.data());
  r[(size_t) (m - 1)] = 1;
  l[0] = 0;
  for (int64_t i = 1; i < m; ++i) l[(size_t) i] = r[(size_t) (i - 1)];
  const double ne = 1 / sl_r_sum(m, sq.data(), 0);
  for (int64_t k = 0; k < np; ++k) {
    const double a = (ne - 1) * p[k] / ne;
    for (int64_t i = 0; i < m; ++i) {
      const double fr = bst_pmin(bst_pmax((r[(size_t) i] - a) * ne, 0), 1);
      const double fl = bst_pmin(bst_pmax((l[(size_t) i] - a) * ne, 0), 1);
      const double d = fr - fl;
      t[(size_t) i] = d * xs[(size_t) i];
    }
    out[k] = sl_r_sum(m, t.data(), 0);
  }
  return true;
}

// gewichteter Anteil, effektive Zahl und Standardfehler aus Gewichten wo und Treffern vo (R: w[ok] * v[ok] mit
// Recycling); out 6: p, neff, se, Zahl ok, 1 = sqrt eines negativen Werts (R: „NaNs produced“), 1 = Warnung der Länge
static void rv_wprob_core(const std::vector<double>& wo, const std::vector<double>& vo, int64_t nok, double* out) {
  const int64_t a = (int64_t) wo.size(), b = (int64_t) vo.size();
  const int64_t L = (a == 0 || b == 0) ? 0 : std::max(a, b);
  std::vector<double> pr((size_t) (L > 0 ? L : 1)), sq((size_t) (a > 0 ? a : 1));
  for (int64_t i = 0; i < L; ++i) {
    const double u = wo[(size_t) (i % a)], v = vo[(size_t) (i % b)];
    pr[(size_t) i] = u * v;
  }
  for (int64_t i = 0; i < a; ++i) sq[(size_t) i] = wo[(size_t) i] * wo[(size_t) i];
  const double num = sl_r_sum(L, pr.data(), 0), den = sl_r_sum(a, wo.data(), 0), s2 = sl_r_sum(a, sq.data(), 0);
  const double p = num / den;
  const double neff = den * den / s2;
  const double q1 = 1 - p, pq = p * q1, q = pq / neff;
  out[0] = p; out[1] = neff;
  out[2] = std::sqrt(q);
  out[3] = (double) nok;
  out[4] = q < 0 ? 1.0 : 0.0;
  out[5] = (L > 0 && L % std::min(a, b) != 0) ? 1.0 : 0.0;
}

// bootstrap_probability: v nv (1, 0, NA), w nw; R: ok = !is.na(v), w[ok] (logischer Index mit Recycling bzw. NA über
// das Ende), v[ok]
static void rv_wprob_v(int64_t nv, const double* v, int64_t nw, const double* w, double* out) {
  std::vector<double> wo, vo;
  int64_t nok = 0;
  for (int64_t i = 0; i < nv; ++i) if (!(v[i] != v[i])) { vo.push_back(v[i]); ++nok; }
  if (nv > 0) {
    const int64_t L = std::max(nv, nw);
    for (int64_t i = 0; i < L; ++i) {
      const double vi = v[i % nv];
      if (vi != vi) continue;
      if (nv >= nw) wo.push_back(i < nw ? w[i] : SIMLEV_NA); else wo.push_back(w[i]);
    }
  }
  rv_wprob_core(wo, vo, nok, out);
}

// Wilson-Intervall (Wilson 1927) zum Anteil p mit der effektiven Zahl n (Kish), Niveau 95 % (z = qnorm(0,975)):
// (p + z^2/(2n) -+ z sqrt(p (1 - p)/n + z^2/(4 n^2))) / (1 + z^2/n); out 2: untere, obere Grenze (n nicht > 0: NA)
static void rv_wilson(double p, double n, double* out) {
  if (!(n > 0) || p != p) { out[0] = out[1] = SIMLEV_NA; return; }
  const double z = sl_qnorm1(WILSON_P_OBEN, 1), z2 = z * z;
  const double den = 1 + z2 / n, mid = p + z2 / (2 * n);
  const double q = p * (1 - p) / n + z2 / (4 * n * n);
  const double h = z * std::sqrt(q > 0 ? q : 0.0);
  const double lo = (mid - h) / den, hi = (mid + h) / den;
  out[0] = lo < 0 ? 0.0 : lo; out[1] = hi > 1 ? 1.0 : hi;
}

// gepaarter Vergleich in summary(): dif = a - b, besser nach richtung (0 dif > 0, 1 dif < 0, 2 neutral: dif > 0), ok = is.finite(dif);
// out 6 wie rv_wprob_core, dahinter .wquantile(dif, w, c(0.05, 0.5, 0.95)) und dessen Code
static bool rv_wprob_paired(int64_t n, const double* a, const double* b, const double* w, int richtung, double* out) {
  std::vector<double> dif((size_t) n), wo, bo;
  int64_t nok = 0;
  for (int64_t i = 0; i < n; ++i) {
    dif[(size_t) i] = a[i] - b[i];
    if (!std::isfinite(dif[(size_t) i])) continue;
    wo.push_back(w[i]);
    bo.push_back(richtung == 1 ? (dif[(size_t) i] < 0 ? 1.0 : 0.0) : (dif[(size_t) i] > 0 ? 1.0 : 0.0));
    ++nok;
  }
  rv_wprob_core(wo, bo, nok, out);
  static const double pr[3] = {0.05, 0.5, 0.95};
  int code = 0, lw = 0;
  if (!rv_wquantile(n, dif.data(), n, w, 3, pr, out + 6, &code, &lw)) return false;
  out[9] = code;
  return true;
}

// .calculate_ess: Verfahren 1 raw, 2 wild, 3 reset, 4 garch, 5 gjr_garch, 6 stationary, 7 block, 8 circular, 9 regime,
// 10 evt, 11 tails, 12 ms_garch, 13 ms_ar_garch_m, 14 tvtp_ms_garch, 0 sonst; q np Werte des Parameters (Standard
// der Sprache eingesetzt), d nd Diagonale der Übergangsmatrix (nur regime, mit_trans = 1); max(1, ess) wie R
static double rv_ess(int method, double n, int64_t np, const double* q, int64_t nd, const double* d, bool mit_trans) {
  double r = 1.0;
  switch (method) {
    case 6: case 7: case 8:
      for (int64_t i = 0; i < np; ++i) r = bst_max2(r, n / q[i]);
      return r;
    case 9: {
      double ms = 1;
      if (mit_trans) {
        std::vector<double> v((size_t) (nd > 0 ? nd : 1));
        for (int64_t i = 0; i < nd; ++i) v[(size_t) i] = 1 / bst_pmax(1 - d[i], 1e-6);
        ms = sl_r_mean(nd, v.data());
      }
      for (int64_t i = 0; i < np; ++i) {
        const double km = q[i] * ms;
        r = bst_max2(r, n / km);
      }
      return r;
    }
    case 10: case 11:
      for (int64_t i = 0; i < np; ++i) r = bst_max2(r, n * (1 - 2 * q[i]));
      return r;
    case 12: case 13: case 14:
      for (int64_t i = 0; i < np; ++i) r = bst_max2(r, n / (q[i] * 2));
      return r;
    default:
      return bst_max2(r, n);
  }
}

// op 31 (boo_block_length; Belegung in core/README.md)
static inline bool rv_op_31(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_31";
  rv_len_(fn, "par", np, 4);
  const int64_t T = rv_i64_(fn, par, 0, 0, RV_N_MAX), k = rv_i64_(fn, par, 1, 0, RV_N_MAX);
  const int tr = rv_int_(fn, par, 2, 0, 2);
  rv_len_(fn, "x", nx, rv_n(T) * k); rv_len_(fn, "out", nout, 2 * k);
  rv_block_length(T, k, x, tr, par[3] != 0, out);
  return true;
}

// op 33 (boo_wprob, boo_wprob_paired; Belegung in core/README.md)
static inline bool rv_op_33(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_33";
  rv_len_(fn, "par", np, 5);
  rv_par_(fn, par, 4, par[4] == 0 || par[4] == 1, "{0, 1}");     // intervall 1 (seit 1.7.0): Wilson dahinter
  const int art = rv_int_(fn, par, 0, 0, 1), ri = rv_int_(fn, par, 3, 0, 2);
  const bool iv = par[4] == 1;
  const int64_t n1 = rv_i64_(fn, par, 1, 0, RV_N_MAX), n2 = rv_i64_(fn, par, 2, 0, RV_N_MAX);
  if (art == 0) {
    rv_len_(fn, "x", nx, n1 + n2); rv_len_(fn, "out", nout, iv ? 8 : 6);
    rv_wprob_v(n1, x, n2, x + n1, out);
    if (iv) rv_wilson(out[0], out[1], out + 6);
    return true;
  }
  rv_par_(fn, par, 2, n2 == n1, "{par[1]}");
  rv_len_(fn, "x", nx, 3 * n1); rv_len_(fn, "out", nout, iv ? 12 : 10);
  if (!rv_wprob_paired(n1, x, x + n1, x + 2 * n1, ri, out)) return false;
  if (iv) rv_wilson(out[0], out[1], out + 10);
  return true;
}

// op 42 (boo_ess; Belegung in core/README.md)
static inline bool rv_op_42(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out, sl_ctx* /* cx */) {
  const char* fn = "rv_op_42";
  rv_len_(fn, "par", np, 5); rv_len_(fn, "out", nout, 1);
  const int64_t nq = rv_i64_(fn, par, 2, 0, RV_N_MAX), nd = rv_i64_(fn, par, 3, 0, RV_N_MAX);
  const int method = rv_int_(fn, par, 0, 0, 14);
  rv_len_(fn, "x", nx, nq + nd);
  out[0] = rv_ess(method, par[1], nq, x, nd, x + nq, par[4] != 0);
  return true;
}

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (Aufruf ueber die Bindungen je Rechenart): par[] in der
// Belegung aus core/README.md, die Bindung legt es mit ihren benannten Argumenten an.
// ---------------------------------------------------------------------------

// op 56 Art 0 (rv_boot; boo_weights): Gewichte: w / sum(w) * length(w)
static inline bool rv_boot_0(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_boot";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, nx);
  const double s = sl_r_sum(nx, x, 0), n = (double) nx;
  for (int64_t i = 0; i < nx; ++i) out[i] = x[i] / s * n;
  return true;
}

// op 56 Art 1 (rv_boot; boo_tries): Versuche, Erfolge, ungueltige, Anteil, Prozent
static inline bool rv_boot_1(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_boot";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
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

// op 56 Art 2 (rv_boot; boo_mode_len): haeufigste Laenge, bei Gleichstand die kleinste
static inline bool rv_boot_2(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_boot";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
  rv_len_(fn, "par", np, 1); rv_lmin_(fn, "x", nx, 1); rv_len_(fn, "out", nout, 1);
  for (int64_t i = 0; i < nx; ++i)                              // NaN waere nie sich selbst gleich (Schleife unten)
    if (!std::isfinite(x[i])) SIMLEV_FAIL("interner Fehler: %s: x nicht endlich", fn);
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

// op 56 Art 5 (rv_boot; boo_auto_block): automatische Blocklaenge (.resolve_auto)
static inline bool rv_boot_5(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_boot";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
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

// op 56 Art 6 (rv_boot; boo_mean_sample): Stichprobenmittel (Mittelregel), Drift garch
static inline bool rv_boot_6(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_boot";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
  rv_len_(fn, "par", np, 1); rv_len_(fn, "out", nout, 1); rv_lmin_(fn, "x", nx, 1);
  out[0] = slc_mean_ix(nx, x, NULL);
  return true;
}

// op 56 Art 7 (rv_boot; boo_reset_check): Prüfung des Verfahrens reset (sl_boot_reset_check)
static inline bool rv_boot_7(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_boot";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 7);
  rv_len_(fn, "par", np, 3); rv_len_(fn, "out", nout, 3);
  const int64_t n = rv_i64_(fn, par, 1, 0, RV_N_MAX), k = rv_i64_(fn, par, 2, 0, INT32_MAX);
  rv_len_(fn, "x", nx, rv_n(n) * k);
  int code = 0, col = 0;
  int64_t row = 0;
  if (sl_boot_reset_check(nullptr, n, (int) k, nx, x, nullptr, &code, &row, &col) != SL_OK) return false;
  out[0] = code; out[1] = (double) row; out[2] = col;
  return true;
}

// op 62 Art 4 (rv_tsp; boo_pooled_setup): bootstrap_pooled: L, Pfadlaenge, Laendergewichte
static inline bool rv_tsp_4(int64_t nx, const double* x, int64_t np, const double* par, int64_t nout, double* out) {
  const char* fn = "rv_tsp";
  rv_lmin_(fn, "par", np, 1);
  rv_int_(fn, par, 0, 0, 5);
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
}  // namespace

#endif
