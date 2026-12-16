/* einfachere Alternative zu b8_roll_var: gleitende Summen in double auf verschobenen Daten (x - c),
   c = Fenstermittel beim Neuaufbau, Neuaufbau alle n Schritte (amortisiert O(1) je Zeile) oder wenn der Waechter anschlaegt.
   Bauen: gcc -O2 -ffp-contract=off -fno-fast-math -shared -fPIC */
#include <math.h>
#define WGRENZE 1024.0
void r2_roll_var(const double* x, const int* plen, const int* pn, const int* psample, double* out, int* neuauf) {
  const int len = *plen, n = *pn; const double nn = (double) n, div = *psample ? nn - 1.0 : nn;
  double c = 0, s1 = 0, s2 = 0, smax = 0; int bad = 0, run = 1, seit = 0; *neuauf = 0;
  for (int i = 0; i < len; ++i) {
    run = (i > 0 && x[i] == x[i - 1]) ? run + 1 : 1;
    int neu = (i == n - 1) || (i >= n && seit >= n);
    if (i < n - 1) { out[i] = NAN; continue; }
    for (int versuch = 0; versuch < 2; ++versuch) {
      if (neu) {
        double m = 0; int k0 = i - n + 1, cnt = 0; bad = 0;
        for (int k = k0; k <= i; ++k) { if (isfinite(x[k])) { m += x[k]; ++cnt; } else ++bad; }
        c = cnt ? m / cnt : 0; s1 = 0; s2 = 0;
        for (int k = k0; k <= i; ++k) if (isfinite(x[k])) { const double d = x[k] - c; s1 += d; s2 += d * d; }
        smax = s2; seit = 0; ++*neuauf;
      } else if (versuch == 0) {
        if (isfinite(x[i])) { const double d = x[i] - c; s1 += d; s2 += d * d; } else ++bad;
        const double o = x[i - n]; if (isfinite(o)) { const double d = o - c; s1 -= d; s2 -= d * d; } else --bad;
        ++seit; if (s2 > smax) smax = s2;
      }
      if (bad > 0) { out[i] = NAN; break; }
      if (run >= n) { out[i] = 0.0; break; }
      const double v = s2 - s1 * s1 / nn;
      if (!neu && !(v * WGRENZE >= smax)) { neu = 1; continue; }   /* auch bei NaN/Inf: neu aufbauen */
      out[i] = v > 0 ? v / div : (v == v ? 0.0 : NAN); break;
    }
  }
}
