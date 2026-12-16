// core/slk_ind_stat.h -- Familien Ordnung und Momente der Indikatorbibliothek (seit 1.6.6): gleitende
// Ordnungsstatistiken, Korrelation und Regression auf einem lückenlosen Abschnitt (nur endliche Werte, nur Handelstage;
// Treiber in slk_ind_core.h).
//
// GEMEINSAME QUELLE FUER R, PYTHON UND JULIA, eingebunden nur von core/slk_ind_core.h (Kopien wie alle geteilten
// Kerne, core/sync.py).
//
// Ordnung (indicator_quantile #2, indicator_ma method = "median"; §4 P2/P3; Sonderfallliste 3.2):
//   ind_ordnung     Fenwick-Baum (Fenwick 1994) über die Ränge der verschiedenen Werte des Abschnitts (einmal sortiert,
//                   O(m log m)); Einfügen, Entfernen, Zahl der Werte bis Rang r und k-kleinster Wert je O(log m). Null
//                   zählt als +0 (-0 und +0 sind derselbe Rang, Sonderfallliste A11).
//   ind_median      Median wie R median(): ungerades n der mittlere Wert, gerades n mean() der beiden mittleren
//                   (sl_r_mean, wie R)
//   ind_quantile    Quantil Art 7 (Hyndman & Fan 1996; Rechnung wie slc_quantile7 = stats::quantile in R 4.3.3)
//   ind_mad         constant * Median der |x - Median| wie R mad(); der k-kleinste Abstand über die beiden sortierten
//                   Folgen links und rechts des Medians (Auswahl aus zwei sortierten Folgen, O(log n) Schritte zu je
//                   O(log m); bei geradem n beide mittleren Abstände aus einer Auswahl)
//   ind_prank       Perzentilrang 0 … 100: (Zahl kleiner + h · Zahl gleich) / n · 100 mit h = 0,5 (ties = "half",
//                   Lehrbuch Roscoe 1975, wie TTR exact.multiplier) bzw. 0 ("below", Connors 2012); current = "include":
//                   Fenster der letzten n Werte mit dem aktuellen (NA vorn n - 1), "exclude": die n Werte davor (NA vorn
//                   n); gerechnet als (100 · s) / n (eine Rundung)
//
// Momente (indicator_correlation #3, indicator_regression #4; #4, §1.1, §4; Sonderfallliste 3.3, 3.4;
//):
//   ind_momente     zwei Durchgänge je Fenster wie roll_cov_core (Mittel mx = (sum x) / n, Abweichungen dx = x - mx,
//                   Korrektur mit cx = sum dx): Sxy = sum dx dy - cx cy / n; Kovarianz (Population) = Sxy / n Bit für
//                   Bit wie roll_cov_core
//   ind_correlation cor = Sxy / (sqrt(Sxx) sqrt(Syy)), auf [-1, 1] begrenzt; flach (alle Werte gleich oder Sxx <= 0
//                   bzw. Syy <= 0): NA (3.1);
//                   cov als Stichprobe: (Sxy / n) * (n / (n - 1)) (wie R cov und TTR runCov)
//   ind_regression  Regression von x auf den Regressor r (Zeit j = 0 … n - 1 bzw. y): b = Sxr / Srr,
//                   intercept a = (mx + cx / n) - b (mr + cr / n) (bei der Zeit Wert an der ältesten Zeile),
//                   value = a + b (n - 1), forecast = a + b n, angle = atan(b) in Grad, r2 = cor², t = b / sqrt(SSR /
//                   ((n - 2) Srr)) mit SSR = sum ((dx - cx / n) - b (dr - cr / n))² (dritter Durchgang),
//                   cor = Korrelation; gegen die Zeit im flachen Fenster der Vorwert, im ersten Fenster eines Abschnitts 0
//                   (Ehlers 2020, CTI; Sonderfallliste 4.2); clenow = expm1(ppy b) r2 auf log x,
//                   flach 0 (4.4). Sxx <= 0 (x flach): slope 0, intercept = Mittel, r2 und t NA (4.3, 4.7); Srr <= 0 (y
//                   flach): slope, intercept, r2, t, cor NA (4.6). Seit 1.6.6 t NA auch bei Reststreuung
//                   sqrt(SSR / (n - 2)) <= 16 sqrt(n) eps (1 + max|x|) (exakte Gerade, 4.5; Schwelle wie 186/187).
//
// Quellen: Fenwick, P. M. (1994), A New Data Structure for Cumulative Frequency Tables, Software – Practice and
// Experience 24(3), 327-336; Hyndman, R. J. & Fan, Y. (1996), Sample Quantiles in Statistical Packages, The American
// Statistician 50(4), 361-365; Ehlers, J. F. (2020), Correlation As A Trend Indicator, TASC Mai 2020 (Traders' Tips);
// Clenow, A. F. (2015), Stocks on the Move (sekundär);  Eigene Umsetzung.
#ifndef SLK_IND_STAT_H
#define SLK_IND_STAT_H
#include "slk_ind_grund.h"

#include <algorithm>
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto IND_SORT_GRENZE_3 = 2048;
static constexpr auto IND_SORT_GRENZE_4 = 64;
static constexpr auto IND_SORT_GRENZE_SONST = 512;
static constexpr auto IND_REG_EPS_FAKTOR = 16.0;


namespace simlev {
namespace ind {

// ---------------------------------------------------------------------------
// Ordnungsstruktur
// ---------------------------------------------------------------------------

struct ind_ordnung {
  std::vector<double> u;      // verschiedene Werte des Abschnitts, aufsteigend (Null als +0)
  std::vector<int64_t> rk;    // Rang (1-basiert) je Zeile
  std::vector<int32_t> bit;   // Fenwick-Baum der Anzahlen je Rang (1-basiert; höchstens n je Knoten, 32 Bit für den
                              // Zwischenspeicher)
  int64_t U = 0, stufe = 1;

  void init(const double* x, int64_t len) {
    u.resize((std::size_t) len);
    for (int64_t i = 0; i < len; ++i) u[(std::size_t) i] = x[i] == 0 ? 0.0 : x[i];
    std::sort(u.begin(), u.end());
    u.erase(std::unique(u.begin(), u.end()), u.end());
    U = (int64_t) u.size();
    rk.resize((std::size_t) len);
    for (int64_t i = 0; i < len; ++i)
      rk[(std::size_t) i] = (int64_t) (std::lower_bound(u.begin(), u.end(), x[i] == 0 ? 0.0 : x[i]) - u.begin()) + 1;
    bit.assign((std::size_t) (U + 1), 0);
    stufe = 1;
    while (stufe * 2 <= U) stufe *= 2;
  }
  void add(int64_t r, int64_t d) {
    for (; r <= U; r += r & (-r)) bit[(std::size_t) r] += (int32_t) d;
  }
  int64_t prefix(int64_t r) const {            // Zahl der Werte mit Rang <= r
    int64_t s = 0;
    for (; r > 0; r -= r & (-r)) s += bit[(std::size_t) r];
    return s;
  }
  int64_t select(int64_t k) const {            // kleinster Rang r mit prefix(r) >= k (1 <= k <= Zahl im Fenster)
    int64_t pos = 0;
    for (int64_t s = stufe; s > 0; s >>= 1)
      if (pos + s <= U && bit[(std::size_t) (pos + s)] < k) { pos += s; k -= bit[(std::size_t) (pos)]; }
    return pos + 1;
  }
  double kth(int64_t k) const { return u[(std::size_t) (select(k) - 1)]; }
  // Rang des größten Werts <= v (0: keiner)
  int64_t rang_bis(double v) const {
    return (int64_t) (std::upper_bound(u.begin(), u.end(), v) - u.begin());
  }
  // gemeinsame Schnittstelle mit ind_sortfenster (seit 1.6.6): Zeile t hinein bzw. hinaus, Zahl der Werte
  // im Fenster <= v (v mit Null als +0), Zahl kleiner bzw. gleich dem Wert der Zeile t
  void rein(int64_t t) { add(rk[(std::size_t) t], 1); }
  void raus(int64_t t) { add(rk[(std::size_t) t], -1); }
  int64_t bis(double v) const { return prefix(rang_bis(v)); }
  void kl_gl(int64_t t, int64_t* kl, int64_t* gl) const {
    const int64_t r = rk[(std::size_t) t];
    *kl = prefix(r - 1);
    *gl = prefix(r) - *kl;
  }
};

// Seit 1.6.6: zweites Verfahren für kleine Fenster – die n Werte des Fensters
// sortiert (Null als +0 wie ind_ordnung), Einfügen und Entfernen per Binärsuche und Verschieben (O(n) je Zeile, aber
// ohne das Sortieren des ganzen Abschnitts und ohne Baumzugriffe über alle Ränge). kth, bis und kl_gl liefern dieselben
// Werte und Zahlen wie ind_ordnung, die Ergebnisse sind daher Bit für Bit gleich. Schwelle je Statistik (gemessen auf
// 200000 Zeilen): Median und Quantil bis n = 512 (dort 1,4- bis 1,5-mal schneller, Gleichstand
// bei n = 1500 bis 2000), MAD bis 2048 (bei 2000 noch 3,8-mal), Perzentilrang bis 64 (1,4-mal; Gleichstand bei 128)
static inline int64_t ind_sort_grenze(int stat) { return stat == 3 ? IND_SORT_GRENZE_3 : stat == 4 ? IND_SORT_GRENZE_4 : IND_SORT_GRENZE_SONST; }

struct ind_sortfenster {
  const double* x = nullptr;
  std::vector<double> w;      // Werte im Fenster, aufsteigend (Null als +0)
  int64_t c = 0;

  static double norm(double v) { return v == 0 ? 0.0 : v; }
  void init(const double* xx, int64_t n) { x = xx; w.assign((std::size_t) (n + 1), 0.0); c = 0; }
  void rein(int64_t t) {
    const double v = norm(x[t]);
    double* b = w.data();
    double* p = std::upper_bound(b, b + c, v);
    std::move_backward(p, b + c, b + c + 1);
    *p = v;
    ++c;
  }
  void raus(int64_t t) {
    const double v = norm(x[t]);
    double* b = w.data();
    double* p = std::lower_bound(b, b + c, v);
    std::move(p + 1, b + c, p);
    --c;
  }
  double kth(int64_t k) const { return w[(std::size_t) (k - 1)]; }
  int64_t bis(double v) const { return (int64_t) (std::upper_bound(w.data(), w.data() + c, v) - w.data()); }
  void kl_gl(int64_t t, int64_t* kl, int64_t* gl) const {
    const double v = norm(x[t]);
    const double* b = w.data();
    *kl = (int64_t) (std::lower_bound(b, b + c, v) - b);
    *gl = (int64_t) (std::upper_bound(b, b + c, v) - b) - *kl;
  }
};

// Median der n Werte im Fenster (wie R median: gerades n mean() der beiden mittleren); O = ind_ordnung oder
// ind_sortfenster (seit 1.6.6)
template <class O>
static double ind_median_o(const O& o, int64_t n) {
  if (n % 2) return o.kth((n + 1) / 2);
  const double z[2] = {o.kth(n / 2), o.kth(n / 2 + 1)};
  return sl_r_mean(2, z);
}

// Quantil Art 7 (Rechnung wie slc_quantile7)
template <class O>
static double ind_quantile_o(const O& o, int64_t n, double p) {
  const double index = 1.0 + (double) (n - 1) * p;
  const double lof = std::floor(index);
  const int64_t lo = (int64_t) lof;                 // 1-basiert
  const double xl = o.kth(lo);
  if (!(index > lof) || lo + 1 > n) return xl;
  const double xh = o.kth(lo + 1);
  if (xh == xl) return xl;
  const double h = index - lof;
  return (1.0 - h) * xl + h * xh;
}

// k-kleinster Abstand |v - c| der n Werte im Fenster (und mit zwei = true in *nach der (k + 1)-kleinste); links
// (Werte <= c, cl Stück) A_i = c - kth(cl - i + 1), rechts B_i = kth(cl + i) - c, beide aufsteigend; Auswahl des
// k-ten aus beiden Folgen: kleinstes i mit A_{i+1} >= B_{k-i}, dann k-ter = max(A_i, B_{k-i}),
// (k + 1)-ter = min(A_{i+1}, B_{k-i+1})
template <class O>
static double ind_abstand_k(const O& o, int64_t n, double c, int64_t cl, int64_t k, bool zwei, double* nach) {
  const int64_t cr = n - cl;
  auto A = [&](int64_t i) { return c - o.kth(cl - i + 1); };
  auto B = [&](int64_t i) { return o.kth(cl + i) - c; };
  int64_t lo = k - cr > 0 ? k - cr : 0, hi = k < cl ? k : cl;
  while (lo < hi) {
    const int64_t i = lo + (hi - lo) / 2;
    if (A(i + 1) < B(k - i)) lo = i + 1; else hi = i;
  }
  const int64_t j = k - lo;
  double d;
  if (lo == 0) d = B(j);
  else if (j == 0) d = A(lo);
  else { const double a = A(lo), b = B(j); d = a > b ? a : b; }
  if (zwei) {
    if (lo + 1 > cl) *nach = B(j + 1);
    else if (j + 1 > cr) *nach = A(lo + 1);
    else { const double a = A(lo + 1), b = B(j + 1); *nach = a < b ? a : b; }
  }
  return d;
}

// MAD wie R mad(x, center = median(x), constant)
template <class O>
static double ind_mad_o(const O& o, int64_t n, double constant) {
  const double c = ind_median_o(o, n);
  const int64_t cl = o.bis(c == 0 ? 0.0 : c);
  double med;
  if (n % 2) {
    med = ind_abstand_k(o, n, c, cl, (n + 1) / 2, false, nullptr);
  } else {
    double z[2];
    z[0] = ind_abstand_k(o, n, c, cl, n / 2, true, z + 1);
    med = sl_r_mean(2, z);
  }
  return constant * med;
}

// Lauf über die Fenster mit der Ordnungsstruktur o (schon initialisiert, leer)
template <class O>
static void ind_ordnung_lauf(O& o, int stat, int64_t len, int64_t n, double prob, double constant, bool half,
                             bool vorher, double* out) {
  const double dn = (double) n;
  int64_t kl, gl;
  for (int64_t t = 0; t < len; ++t) {
    if (vorher && t >= n) {
      o.kl_gl(t, &kl, &gl);
      const double s = half ? (double) kl + 0.5 * (double) gl : (double) kl;
      out[t] = (100.0 * s) / dn;
    }
    if (t >= n) o.raus(t - n);
    o.rein(t);
    if (vorher || t < n - 1) continue;
    switch (stat) {
    case 1: out[t] = ind_median_o(o, n); break;
    case 2: out[t] = ind_quantile_o(o, n, prob); break;
    case 3: out[t] = ind_mad_o(o, n, constant); break;
    default: {
      o.kl_gl(t, &kl, &gl);
      const double s = half ? (double) kl + 0.5 * (double) gl : (double) kl;
      out[t] = (100.0 * s) / dn;
    }
    }
  }
}

// stat: 1 median, 2 quantile, 3 mad, 4 percent_rank (Kennzahlen von indicator_quantile); half, include für
// percent_rank. Seit 1.6.6 Fenster bis ind_sort_grenze(stat) Werte über ind_sortfenster, größere
// über den Fenwick-Baum (beide bitgleich)
static void ind_ordnung_fenster(int stat, const double* x, int64_t len, int64_t n, double prob, double constant,
                                bool half, bool include, double* out) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
  const bool vorher = stat == 4 && !include;        // Fenster der n Werte vor t
  if (n + (vorher ? 1 : 0) > len) return;
  if (n <= ind_sort_grenze(stat)) {
    ind_sortfenster o;
    o.init(x, n);
    ind_ordnung_lauf(o, stat, len, n, prob, constant, half, vorher, out);
  } else {
    ind_ordnung o;
    o.init(x, len);
    ind_ordnung_lauf(o, stat, len, n, prob, constant, half, vorher, out);
  }
}

// ---------------------------------------------------------------------------
// Momente
// ---------------------------------------------------------------------------

struct ind_mom { double mx, my, cx, cy, sxx, syy, sxy; bool xkonst, ykonst; };

// Fenster x[0 .. n - 1], y[0 .. n - 1]; Rechnung wie roll_cov_core (Bestand), dazu Sxx und Syy
static ind_mom ind_momente(const double* x, const double* y, int64_t n) {
  slc_sum sx = 0.0, sy = 0.0;
  ind_mom M;
  M.xkonst = M.ykonst = true;
  for (int64_t k = 0; k < n; ++k) {
    sx += x[k]; sy += y[k];
    if (x[k] != x[0]) M.xkonst = false;
    if (y[k] != y[0]) M.ykonst = false;
  }
  M.mx = sx / (double) n; M.my = sy / (double) n;
  slc_sum c = 0.0, cxx = 0.0, cyy = 0.0, cx = 0.0, cy = 0.0;
  for (int64_t k = 0; k < n; ++k) {
    const double dx = x[k] - M.mx, dy = y[k] - M.my;
    c += dx * dy; cxx += dx * dx; cyy += dy * dy; cx += dx; cy += dy;
  }
  M.cx = cx; M.cy = cy;
  M.sxy = c - cx * cy / (double) n;
  M.sxx = cxx - cx * cx / (double) n;
  M.syy = cyy - cy * cy / (double) n;
  return M;
}

static inline double ind_cor(const ind_mom& M) {
  double r = M.sxy / (std::sqrt(M.sxx) * std::sqrt(M.syy));
  if (r > 1.0) r = 1.0;
  if (r < -1.0) r = -1.0;   // Sonderfallliste 3.3
  return r;
}

// indicator_correlation: cov = false Korrelation, true Kovarianz (Stichprobe); x, y je len Werte
static void ind_correlation(const double* x, const double* y, int64_t len, int64_t n, bool cov, double* out) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
  if (n > len) return;
  const double dn = (double) n, f = dn / (double) (n - 1);
  ind_poll poll;
  for (int64_t i = n - 1; i < len; ++i) {
    poll(n);
    const ind_mom M = ind_momente(x + (i - n + 1), y + (i - n + 1), n);
    if (cov) out[i] = (M.sxy / dn) * f;
    else out[i] = (M.xkonst || M.ykonst || !(M.sxx > 0) || !(M.syy > 0)) ? SIMLEV_NA : ind_cor(M);
  }
}

// indicator_regression: out je Methode (Kennzahlen von indicator_regression); y = nullptr: gegen die Zeit
static void ind_regression(int method, const double* x, const double* y, int64_t len, int64_t n, double ppy,
                           double* out) {
  for (int64_t i = 0; i < len; ++i) out[i] = SIMLEV_NA;
  if (n > len) return;
  const double dn = (double) n;
  std::vector<double> zeit;
  if (y == nullptr) {
    zeit.resize((std::size_t) n);
    for (int64_t j = 0; j < n; ++j) zeit[(std::size_t) j] = (double) j;
  }
  double vor = 0.0;                                  // CTI: Vorwert, im ersten Fenster 0 (Ehlers 2020)
  const double grad = 180.0 / 3.141592653589793;
  ind_poll poll;
  for (int64_t i = n - 1; i < len; ++i) {
    poll(n);
    const double* xw = x + (i - n + 1);
    const double* rw = y == nullptr ? zeit.data() : y + (i - n + 1);
    const ind_mom M = ind_momente(xw, rw, n);
    const bool xflach = M.xkonst || !(M.sxx > 0), rflach = M.ykonst || !(M.syy > 0);
    if (method == IND_REGRESSION_COR) {
      if (y == nullptr) { if (!xflach) vor = ind_cor(M); out[i] = vor; }
      else out[i] = (xflach || rflach) ? SIMLEV_NA : ind_cor(M);
      continue;
    }
    if (rflach) continue;                            // y flach: alles NA (4.6)
    const double b = xflach ? 0.0 : M.sxy / M.syy;
    const double a = (M.mx + M.cx / dn) - b * (M.my + M.cy / dn);
    double v = SIMLEV_NA;
    switch (method) {
    case IND_REGRESSION_VALUE: v = a + b * (dn - 1.0); break;
    case IND_REGRESSION_FORECAST: v = a + b * dn; break;
    case IND_REGRESSION_ANGLE: v = sl_atan(b) * grad; break;
    case IND_REGRESSION_SLOPE: v = b; break;
    case IND_REGRESSION_INTERCEPT: v = a; break;
    case IND_REGRESSION_R2:
      if (!xflach) { const double r = ind_cor(M); v = r * r; }
      break;
    case IND_REGRESSION_T:
      if (!xflach) {
        const double kx = M.cx / dn, kr = M.cy / dn;
        slc_sum ssr = 0.0;
        for (int64_t k = 0; k < n; ++k) {
          const double e = ((xw[k] - M.mx) - kx) - b * ((rw[k] - M.my) - kr);
          ssr += e * e;
        }
        // seit 1.6.6: Reststreuung im Rundungsrauschen (sqrt(SSR / (n - 2)) <=
        // 16 sqrt(n) eps (1 + max|x|), Schwelle "ohne Schwankung" wie indicator_sharpe): NA (Sonderfallliste
        // 4.5); bis 1.6.5 hing t bei einer exakten Gerade von der Rundung ab (NA oder bis 3e15)
        double mxa = 0.0;
        for (int64_t k = 0; k < n; ++k) { const double a2 = std::fabs(xw[k]); if (a2 > mxa) mxa = a2; }
        if (std::sqrt(ssr / (dn - 2.0)) <= IND_REG_EPS_FAKTOR * std::sqrt(dn) * 2.220446049250313e-16 * (1.0 + mxa)) break;
        v = b / std::sqrt(ssr / ((dn - 2.0) * M.syy));
      }
      break;
    case IND_REGRESSION_CLENOW:
      if (xflach) v = 0.0;                           // Sonderfallliste 4.4
      else { const double r = ind_cor(M); v = sl_expm1(ppy * b) * (r * r); }
      break;
    default: SIMLEV_FAIL("interner Fehler: indicator_regression: Methode %d", method);
    }
    out[i] = v;
  }
}

}  // namespace ind
}  // namespace simlev

#endif
