/* Prototyp: gleitende Varianz, Korrelation, Regressionssteigung in O(len) unabhaengig vom Fenster.
   Verfahren: gleitende Summen (Sx, Sxx, Sy, Syy, Sxy bzw. T = Summe j*y_j) in doppelter Arbeitsgenauigkeit (Paar hoch/tief,
   fehlerfreie Umformungen TwoSum [Knuth], TwoProduct mit Veltkamp-Teilung [Dekker 1971]; ohne fma, ohne fast-math),
   Neuaufbau alle 4096 Schritte, Fehlwerte ueber Zaehler, exakt flaches Fenster ueber die Lauflaenge gleicher Werte.
   Wahrheit: je Fenster zwei Durchgaenge in __float128. Bauen: gcc -O2 -ffp-contract=off -fno-fast-math -shared -fPIC */
#include <math.h>
#include <quadmath.h>
typedef struct { double h, l; } dd;
static inline dd two_sum(double a, double b) { double s = a + b, bb = s - a; dd r = { s, (a - (s - bb)) + (b - bb) }; return r; }
static inline dd fast_two_sum(double a, double b) { double s = a + b; dd r = { s, b - (s - a) }; return r; }
static inline dd two_prod(double a, double b) {
  const double C = 134217729.0; double p = a * b, t = C * a, ah = t - (t - a), al = a - ah; t = C * b;
  double bh = t - (t - b), bl = b - bh; dd r = { p, ((ah * bh - p) + ah * bl + al * bh) + al * bl }; return r; }
static inline dd dd_add(dd a, dd b) { dd s = two_sum(a.h, b.h), t = two_sum(a.l, b.l); s.l += t.h; s = fast_two_sum(s.h, s.l); s.l += t.l; return fast_two_sum(s.h, s.l); }
static inline dd dd_neg(dd a) { dd r = { -a.h, -a.l }; return r; }
static inline dd dd_mul(dd a, dd b) { dd p = two_prod(a.h, b.h); p.l += a.h * b.l + a.l * b.h; return fast_two_sum(p.h, p.l); }
static inline dd dd_div_d(dd a, double b) { double q1 = a.h / b; dd r = dd_add(a, dd_neg(two_prod(q1, b))); return fast_two_sum(q1, (r.h + r.l) / b); }
static inline dd dd_d(double a) { dd r = { a, 0.0 }; return r; }
#define NEU 4096
/* zentrierte Summe Sab - Sa*Sb/n als double */
static inline double zentriert(dd sab, dd sa, dd sb, double n) { dd r = dd_add(sab, dd_neg(dd_div_d(dd_mul(sa, sb), n))); return r.h + r.l; }

/* Ersatzweg je Zeile: zwei Durchgaenge mit Korrekturterm (Chan/Golub/LeVeque 1983), O(n) */
static double zwei_durchgaenge(const double* x, int a, int n) {
  double m = 0; for (int k = a; k < a + n; ++k) m += x[k]; m /= n;
  double q = 0, e = 0; for (int k = a; k < a + n; ++k) { const double d = x[k] - m; q += d * d; e += d; }
  return q - e * e / n; }
#define GRENZE 562949953421312.0   /* 2^49: gleitende Summe gilt nur, solange groesste Quadratsumme seit Neuaufbau / Abweichungssumme darunter */
void b8_roll_var(const double* x, const int* plen, const int* pn, const int* psample, double* out, int* ersatz) {
  const int len = *plen, n = *pn; const double nn = (double) n, div = *psample ? nn - 1.0 : nn;
  dd s1 = { 0, 0 }, s2 = { 0, 0 }; int bad = 0, run = 1; double smax = 0; ersatz[0] = ersatz[1] = 0;
  for (int i = 0; i < len; ++i) {
    run = (i > 0 && x[i] == x[i - 1]) ? run + 1 : 1;
    int neu = i >= n && (i - n) % NEU == NEU - 1;
    for (int versuch = 0; versuch < 2; ++versuch) {
      if (neu) {
        s1 = dd_d(0); s2 = dd_d(0); bad = 0; smax = 0;
        for (int k = i - n + 1; k <= i; ++k) { if (!isfinite(x[k])) { ++bad; continue; } s1 = dd_add(s1, dd_d(x[k])); s2 = dd_add(s2, two_prod(x[k], x[k])); }
      } else if (versuch == 0) {
        if (isfinite(x[i])) { s1 = dd_add(s1, dd_d(x[i])); s2 = dd_add(s2, two_prod(x[i], x[i])); } else ++bad;
        if (i >= n) { const double o = x[i - n]; if (isfinite(o)) { s1 = dd_add(s1, dd_d(-o)); s2 = dd_add(s2, dd_neg(two_prod(o, o))); } else --bad; }
      }
      if (s2.h > smax) smax = s2.h;
      if (i < n - 1 || bad > 0) { out[i] = NAN; break; }
      if (run >= n) { out[i] = 0.0; break; }
      double v = zentriert(s2, s1, s1, nn);
      if (v * GRENZE < smax) {
        if (!neu && v * GRENZE >= s2.h) { neu = 1; ++ersatz[0]; continue; }      /* alter Ausreisser: Summen neu aufbauen, O(n) einmal */
        v = zwei_durchgaenge(x, i - n + 1, n); ++ersatz[1];                      /* Niveau >> Streuung: diese Zeile ueber zwei Durchgaenge */
      }
      out[i] = v > 0 ? v / div : 0.0; break;
    }
  }
}
/* Korrelation von x und y (aus = 0) bzw. Steigung von y auf x (aus = 1) */
void b8_roll_xy(const double* x, const double* y, const int* plen, const int* pn, const int* paus, double* out) {
  const int len = *plen, n = *pn; const double nn = (double) n;
  dd sx = { 0, 0 }, sy = { 0, 0 }, sxx = { 0, 0 }, syy = { 0, 0 }, sxy = { 0, 0 }; int bad = 0, rx = 1, ry = 1;
  for (int i = 0; i < len; ++i) {
    rx = (i > 0 && x[i] == x[i - 1]) ? rx + 1 : 1; ry = (i > 0 && y[i] == y[i - 1]) ? ry + 1 : 1;
    const int neu = i >= n && (i - n) % NEU == NEU - 1;
    if (neu) { sx = sy = sxx = syy = sxy = dd_d(0); bad = 0; }
    for (int k = neu ? i - n + 1 : i; k <= i; ++k) {
      if (!(isfinite(x[k]) && isfinite(y[k]))) { ++bad; continue; }
      sx = dd_add(sx, dd_d(x[k])); sy = dd_add(sy, dd_d(y[k])); sxx = dd_add(sxx, two_prod(x[k], x[k])); syy = dd_add(syy, two_prod(y[k], y[k])); sxy = dd_add(sxy, two_prod(x[k], y[k]));
    }
    if (!neu && i >= n) { const double a = x[i - n], b = y[i - n];
      if (!(isfinite(a) && isfinite(b))) --bad;
      else { sx = dd_add(sx, dd_d(-a)); sy = dd_add(sy, dd_d(-b)); sxx = dd_add(sxx, dd_neg(two_prod(a, a))); syy = dd_add(syy, dd_neg(two_prod(b, b))); sxy = dd_add(sxy, dd_neg(two_prod(a, b))); } }
    if (i < n - 1 || bad > 0) { out[i] = NAN; continue; }
    if (rx >= n || (*paus == 0 && ry >= n)) { out[i] = NAN; continue; }          /* flaches Fenster: nicht bestimmt */
    const double vx = zentriert(sxx, sx, sx, nn), cxy = zentriert(sxy, sx, sy, nn);
    if (*paus == 1) { out[i] = vx > 0 ? cxy / vx : NAN; continue; }
    const double vy = zentriert(syy, sy, sy, nn); out[i] = (vx > 0 && vy > 0) ? cxy / sqrt(vx * vy) : NAN;
  }
}
/* Steigung von y auf die Zeit 0..n-1: T = Summe j*y_j gleitend */
void b8_roll_slope_t(const double* y, const int* plen, const int* pn, double* out) {
  const int len = *plen, n = *pn; const double nn = (double) n, sxx = nn * (nn * nn - 1.0) / 12.0, h = (nn - 1.0) / 2.0;
  dd s = { 0, 0 }, T = { 0, 0 }; int bad = 0;
  for (int i = 0; i < len; ++i) {
    if (i < n || (i - n) % NEU == NEU - 1) {
      if (i == n - 1 || i >= n) { s = T = dd_d(0); bad = 0;
        for (int k = i - n + 1; k <= i; ++k) { if (!isfinite(y[k])) { ++bad; continue; } s = dd_add(s, dd_d(y[k])); T = dd_add(T, two_prod((double) (k - (i - n + 1)), y[k])); } }
    } else {
      const double o = isfinite(y[i - n]) ? y[i - n] : 0.0, e = isfinite(y[i]) ? y[i] : 0.0;
      bad += !isfinite(y[i]); bad -= !isfinite(y[i - n]);
      dd rest = dd_add(s, dd_d(-o));                      /* Summe ohne den ausscheidenden Wert */
      T = dd_add(dd_add(T, dd_neg(rest)), two_prod(nn - 1.0, e)); s = dd_add(rest, dd_d(e));
    }
    if (i < n - 1 || bad > 0) { out[i] = NAN; continue; }
    dd z = dd_add(T, dd_neg(dd_mul(s, dd_d(h)))); out[i] = (z.h + z.l) / sxx;
  }
}
/* Wahrheit in __float128, zwei Durchgaenge je Fenster. art: 0 Varianz von x, 1 Korrelation, 2 Steigung y auf x, 3 Steigung y auf Zeit */
void b8_wahr(const double* x, const double* y, const int* plen, const int* pn, const int* part, const int* psample, double* out) {
  const int len = *plen, n = *pn, art = *part;
  for (int i = 0; i < len; ++i) {
    if (i < n - 1) { out[i] = NAN; continue; }
    __float128 mx = 0, my = 0, vx = 0, vy = 0, c = 0; int bad = 0;
    for (int k = i - n + 1; k <= i; ++k) { const double a = art == 3 ? (double) (k - (i - n + 1)) : x[k]; if (!isfinite(a) || !isfinite(y[k])) { bad = 1; break; } mx += a; my += y[k]; }
    if (bad) { out[i] = NAN; continue; }
    mx /= n; my /= n;
    for (int k = i - n + 1; k <= i; ++k) { const __float128 a = (art == 3 ? (double) (k - (i - n + 1)) : x[k]) - mx, b = y[k] - my; vx += a * a; vy += b * b; c += a * b; }
    if (art == 0) out[i] = (double) (vx / (*psample ? n - 1 : n));
    else if (art == 1) out[i] = (vx > 0 && vy > 0) ? (double) (c / sqrtq(vx * vy)) : NAN;
    else out[i] = vx > 0 ? (double) (c / vx) : NAN;
  }
}
