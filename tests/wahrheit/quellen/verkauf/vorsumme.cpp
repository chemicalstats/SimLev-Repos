// Gegenrechnung zum Lesen der Lots bis zur Menge (sell_count, core/slk_sim_engine.h): Vorsummen der Summenregel des
// Kerns (slc_acc, Neumaier, core/slk_gnu_la.h) über positive Summanden sinken nach weiteren Summanden höchstens um
// etwa 6 eps relativ unter eine frühere Vorsumme (eps = 2^-53); sell_count liest, bis die Vorsumme 1e-9 relativ über der
// Menge liegt. Geprüft: größter relativer Rückgang gegen das bisherige Maximum der Vorsummen und größter relativer
// Fehler gegen die Summe in __float128, je Folgenart und Länge, feste Startwerte.
// Ausgabe: je Zelle "vorsumme\tart=..\tn=..\tfolgen=..\trueckgang_max=..\tfehler_max=..\tschranke_rueckgang=..\t
// schranke_fehler=.." und am Ende "gesamt\tfolgen=..\trueckgang_max=..\tueber_schranke=..".
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <vector>
#include <quadmath.h>
static inline double sl_na() { return NAN; }   // wie in summe/r1_summe.cpp (Kern ohne Kontext)
#define SL_NOTHROW
#include "slk_gnu_la.h"

static uint64_t zst;
static double gleich() {   // SplitMix64, gleichverteilt in (0, 1)
  uint64_t z = (zst += 0x9E3779B97F4A7C15ULL);
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
  z ^= z >> 31;
  return ((double) (z >> 11) + 0.5) * 0x1.0p-53;
}

// Folgenarten: Stückzahlen offener Lots (positiv), auch gezielt an der Rundungsgrenze der laufenden Summe
static void folge(int art, int n, std::vector<double>& x) {
  x.resize((std::size_t) n);
  double s = 0;
  for (int i = 0; i < n; ++i) {
    double v;
    switch (art) {
      case 0: v = std::exp(std::log(1e-6) + gleich() * (std::log(1e12) - std::log(1e-6))); break;   // 1e-6 bis 1e12
      case 1: v = i == 0 ? 1e12 : 1e-6 * (0.5 + gleich()); break;                                     // groß, dann winzig
      case 2: v = (i % 2 == 0) ? 1e9 * (0.5 + gleich()) : 1e-7 * (0.5 + gleich()); break;              // abwechselnd
      case 3: {                                                                                         // halbe ulp
        const double u = s > 0 ? std::nextafter(s, INFINITY) - s : 1.0;
        v = i == 0 ? 1.0 + gleich() : u * (0.49 + 0.02 * gleich());
        break;
      }
      case 4: v = std::ldexp(1.0 + gleich(), 40 - (i % 80)); break;                                    // fallend
      default: v = 1000.0 * (0.5 + gleich()) / 3.0; break;                                              // Sparplan
    }
    x[(std::size_t) i] = v;
    s += v;
  }
}

int main() {
  const char* name[] = {"breit", "gross_winzig", "abwechselnd", "halbe_ulp", "fallend", "sparplan"};
  const int laengen[] = {10, 1000, 100000};
  const double eps = 0x1.0p-53;
  int gesamt = 0, ueber = 0;
  double r_ges = 0;
  std::vector<double> x;
  for (int art = 0; art < 6; ++art)
    for (int n : laengen) {
      const int folgen = n >= 100000 ? 5 : 40;
      double r_max = 0, f_max = 0;
      for (int k = 0; k < folgen; ++k) {
        zst = 0x5EED0000ULL + (uint64_t) (art * 1000003 + n * 7 + k);
        folge(art, n, x);
        slc_acc a{0.0, 0.0};
        __float128 q = 0;
        double hoch = 0;
        for (int i = 0; i < n; ++i) {
          slc_acc_add(&a, x[(std::size_t) i]);
          q += (__float128) x[(std::size_t) i];
          const double v = slc_acc_val(&a);
          if (v > hoch) hoch = v;
          const double r = (hoch - v) / hoch;
          if (r > r_max) r_max = r;
          const double f = (double) fabsq(((__float128) v - q) / q);
          if (f > f_max) f_max = f;
        }
      }
      const double s_r = 6 * eps * (1 + n * eps), s_f = 3 * eps * (1 + n * eps);
      gesamt += folgen;
      if (r_max > s_r || f_max > s_f) ueber += folgen;
      if (r_max > r_ges) r_ges = r_max;
      std::printf("vorsumme\tart=%s\tn=%d\tfolgen=%d\trueckgang_max=%.3e\tfehler_max=%.3e\tschranke_rueckgang=%.3e\t"
                  "schranke_fehler=%.3e\n", name[art], n, folgen, r_max, f_max, s_r, s_f);
    }
  std::printf("gesamt\tfolgen=%d\trueckgang_max=%.3e\tueber_schranke=%d\n", gesamt, r_ges, ueber);
  return 0;
}
