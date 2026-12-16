/* core/slc_gel_elem.cpp – eigene Elementarfunktionen in double (SimLev core)
 * Verfahren:  exp(x) nach Tang (1989), tabellengestützt mit N = 128: k = nächste ganze Zahl zu x·128/ln 2,
 *               r = (x − k·L1) − k·L2 mit L1 + L2 = ln(2)/128 (L1 mit 35 Bit, k·L1 und x − k·L1 exakt),
 *               |r| <= ln(2)/256; k = 128 m + j (0 <= j < 128); exp(x) = 2^m · 2^(j/128) · exp(r) mit
 *               exp(r) − 1 = p = r1 + (r2 + r² (1/2 + r/6 + r²/24 + r³/120)) (Taylor-Reihe, Rest < r^6/720 <
 *               2^-60) und 2^(j/128) = S_hi + S_lo als Tabelle: Ergebnis 2^m (S_hi + (S_lo + S·p)), S = S_hi + S_lo.
 *               2^m über die Bits; m > 1022 in zwei Schritten (Überlauf zu +Inf); subnormales Ergebnis mit einer
 *               einzigen Rundung: V = 2^(m+1022) (S_hi + Rest), 1 + V auf 53 Bit gerundet (Raster 2^-52, nach dem
 *               Faktor 2^-1022 das Raster 2^-1074 der subnormalen Zahlen; Rest der Summe 1 + 2^(m+1022) S_hi exakt
 *               mit Fast2Sum, Muller u. a. 2018, Kap. 4), dann 1 abgezogen (exakt).
 *             log(x) nach Tang (1990), tabellengestützt mit N = 128: x = 2^m · y, 1 <= y < 2 (subnormales x vorher
 *               mit 2^54 skaliert), F = 1 + j/128 nächst y, f = y − F (exakt), U = 2f/(2F + f),
 *               ln x = (m·LN2_HI + ln F_hi) + (m·LN2_LO + ln F_lo + U + U³/12 + U^5/80); LN2_HI und ln F_hi sind
 *               Vielfache von 2^-42, die erste Klammer ist exakt. Nahe 1 (|x − 1| < 1/16) ohne Tabelle: f = x − 1
 *               (exakt), U = 2f/(2 + f) geteilt in U1 (24 Bit) und U2 = (2(f − U1) − U1·f1 − U1·f2)/(2 + f)
 *               mit f = f1 + f2 (f1 24 Bit), ln x = U1 + (U2 + U³ (c1 + U² (c2 + … + U² c6))),
 *               c_k = 1/((2k+1) 4^k) aus ln(1 + f) = 2 artanh(U/2).
 *             log1p(x): |x| < 1/16 wie log nahe 1 mit f = x (exakt); sonst 1 + x = s + e (Fast2Sum) und
 *               ln s + e/s, e/s in der kleinen Summe des Tabellenwegs von log (eine Rundung; Goldberg 1991).
 *             log2(x), log10(x): Zerlegung und Reihe wie log, ln(1 + u) mal 1/ln b; Tabellen log_b(1 + j/128) als hi
 *               (Vielfaches von 2^-42) + lo, m + hi bzw. m log10(2)_hi + hi exakt; nahe 1 ln x = U1 + R und
 *               U1 (24 Bit) mal 1/ln b auf 29 Bit exakt. log2(2^k) = k, log10(10^k) = k.
 *             expm1(x) nach Tang (1992): |x| < 1/16 Taylor-Reihe bis x^10/10!, x + Rest; sonst wie exp,
 *               exp(x) = 2^m (S_hi + T) und expm1 = 2^m ((S_hi − 2^-m) + T) für −1 <= m <= 52 (S_hi − 2^-m exakt),
 *               2^m (S_hi + (T − 2^-m)) für m > 52, −1 + 2^m S_hi mit Fast2Sum für m < −1.
 *             tanh(x) = E/(E + 2) mit E = expm1(2|x|) als Paar hi + lo und Division mit Rest (Dekker 1971); |x| < 2^-28
 *               tanh x = x, |x| >= 22 tanh x = ±1.
 *             pow(x, y) = exp(y ln x): ln x als Paar mit relativem Fehler um 2^-70 (Tang 1990 mit U = 2f/(2F + f) =
 *               U1 + U2 und U^3/12 + U^5/80 + U^7/448), y ln x exakt als Paar (ln x geteilt in 26 Bit + Rest, y nach
 *               Veltkamp), exp eines Paars wie exp (Rest in r2), Über- und Unterlauf wie exp. Sonderfälle nach C99
 *               Anhang F.10.4.4; exakte Fälle pow(x, 1) = x, pow(x, −1) = 1/x, pow(x, 2) = x x, pow(x, 1/2) =
 *               sqrt(x); exakt darstellbare Ergebnisse (etwa ganze Potenzen) exakt.
 *             hypot(x, y) = sqrt(x^2 + y^2) mit x^2 + y^2 exakt als Summe von Paaren (Dekker 1971), sqrt mit einem
 *               Newton-Schritt im Paar; Skalierung mit 2^±600, subnormales Ergebnis mit einer Rundung (Raster 2^-474
 *               vor dem Faktor 2^-600); |y| < 2^-30 |x| ergibt |x|.
 *             atan(x): |x| < 1/8 Reihe bis x^19/19; 1/8 <= |x| < 256: c = |x| auf 6 Bit gerundet, atan x = atan c +
 *               atan t, t = (x − c)/(1 + x c) (x − c exakt, |t| <= 2^-7), Tabelle atan(c) als hi + lo; |x| >= 256:
 *               pi/2 − atan(1/x).
 *             asin(x): |x| < 1/16 Reihe bis x^15; 1/16 <= |x| < 48,5/64 Taylor-Reihe bis h^12 um c = j/64
 *               (h = x − c exakt, Glieder aus der Differentialgleichung (1 − x^2) g' = x g für g = asin'),
 *               A1 h exakt; sonst asin x = pi/2 − 2 asin(s), s = sqrt((1 − x)/2) als Paar.
 *             sin, cos, tan: |x| = k pi/64 + d, |d| <= pi/128: für |x| < 2^15 nach Cody, Waite (1980) mit pi/64 =
 *               P1 + P2 + P3 (P1, P2 mit 33 Bit), sonst und bei |d| < 2^-40 nach Payne, Hanek (1983) aus den Bits
 *               von 2/pi (ganze Zahlen zu 32 Bit, Rest auf 192 Bit); sin(i pi/64 + d) = S cos d + C sin d und
 *               cos(i pi/64 + d) = C cos d − S sin d mit Tabelle S, C = sin, cos(i pi/64) als hi + lo
 *               (i = k mod 32, Viertel (k div 32) mod 4) und Taylor-Reihen von sin d, cos d; C_hi d bzw. S_hi d
 *               exakt (Dekker 1971). tan = sin/cos als Paare mit Division mit Rest.
 *             Sonderwerte nach IEEE 754 und C99 Anhang F: exp(NaN) = NaN, exp(+Inf) = +Inf, exp(−Inf) = +0,
 *               Überlauf +Inf, Unterlauf +0 bzw. subnormal; log(NaN) = NaN, log(±0) = −Inf, log(x < 0) = NaN,
 *               log(+Inf) = +Inf, log(1) = +0; ebenso log1p, log2, log10, expm1, tanh, atan, asin, sin, cos,
 *               tan (±0 bleibt ±0 bei den ungeraden Funktionen, sin/cos/tan(±Inf) = NaN), pow (F.10.4.4), hypot
 *               (F.10.4.3: hypot(±Inf, NaN) = +Inf).
 *             Exakte Bausteine: TwoSum (Knuth 1997), Fast2Sum (Muller u. a. 2018), Produkt mit Fehler über die
 *               Teilung nach Veltkamp (Dekker 1971); runden auf ganze Zahlen über ±1,5 · 2^52.
 *             Nur double, ohne fma und ohne long double; Ergebnis bitgleich auf jeder IEEE-Maschine mit denselben
 *             Bauschaltern (keine Kontraktion). Prüfung: Sollwerte hoher Stellenzahl in tests/werkzeuge/numerik/
 *             (elem_abnahme.py).
 * Quellen:    Tang, P. T. P. (1989). Table-driven implementation of the exponential function in IEEE
 *               floating-point arithmetic. ACM Transactions on Mathematical Software 15(2), 144–157.
 *             Tang, P. T. P. (1990). Table-driven implementation of the logarithm function in IEEE floating-point
 *               arithmetic. ACM Transactions on Mathematical Software 16(4), 378–400.
 *             Tang, P. T. P. (1992). Table-driven implementation of the expm1 function in IEEE floating-point
 *               arithmetic. ACM Transactions on Mathematical Software 18(2), 211–222.
 *             Cody, W. J., Waite, W. (1980). Software Manual for the Elementary Functions. Prentice-Hall
 *               (Bereichsreduktion mit geteilter Konstante).
 *             Payne, M. H., Hanek, R. N. (1983). Radian reduction for trigonometric functions. ACM SIGNUM
 *               Newsletter 18(1), 19–24.
 *             Dekker, T. J. (1971). A floating-point technique for extending the available precision. Numerische
 *               Mathematik 18, 224–242 (Teilung, exaktes Produkt, Division und Wurzel im Paar).
 *             Knuth, D. E. (1997). The Art of Computer Programming, Bd. 2, 3. Aufl., Addison-Wesley, Abschnitt 4.2.2
 *               (TwoSum).
 *             Goldberg, D. (1991). What every computer scientist should know about floating-point arithmetic. ACM
 *               Computing Surveys 23(1), 5–48 (log1p über 1 + x und Korrektur).
 *             Muller, J.-M. (2016). Elementary Functions: Algorithms and Implementation, 3. Aufl., Birkhäuser
 *               (Tabellenverfahren, Bereichsreduktion).
 *             Muller, J.-M. u. a. (2018). Handbook of Floating-Point Arithmetic, 2. Aufl., Birkhäuser, Kap. 4
 *               (Fast2Sum).
 *             IEEE 754-2019, Abschnitt 9.2 (empfohlene Funktionen, Sonderwerte); ISO/IEC 9899:2011, Anhang F.10.
 * Konstanten: selbst hergeleitet (core/gen_constants.py): Tabellen 2^(j/128) und ln(1 + j/128), log2 und log10 von
 *             1 + j/128, sin und cos von i pi/64, atan der 6-Bit-Zahlen in [1/8, 256], Taylor-Glieder von asin um
 *             j/64 (je hi + lo), die Bits von 2/pi (pi nach Machin mit 450 Stellen, Probe nach Euler), ln 2, ln(2)/128,
 *             pi/64, pi/2 und log10 2 geteilt, 128/ln 2, 64/pi, 1/ln 2 und 1/ln 10, die Reihenglieder als Brüche,
 *             die Grenzen von exp. Eigene Wahl statt der Werte der Quellen: N = 128 bzw. 64 Stützstellen,
 *             Taylor- statt Minimax-Polynome.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: Rmpfr (MPFR, 200 Bit) für die Sollwerte; libm des Systems nur für die Laufzeit.
 */
#if defined(__FAST_MATH__)
#error "Gemeinsame Kerne duerfen nicht mit -ffast-math uebersetzt werden (Bitgleichheit)."
#endif

#define SLC_NEED_ELEM_TABLES
#include "slc_gel_elem.h"
#include "slc_constants.h"

#include <stdint.h>
#include <string.h>

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr int ELEM_M_SUBNORMAL = -1022;   /* exp: m <= -1022 kann ein subnormales Ergebnis geben */
static constexpr int ELEM_M_GROSS = 1022;         /* exp: m > 1022 in zwei Schritten (2^m nicht darstellbar) */
static constexpr uint64_t ELEM_BITS_VZ = 0x8000000000000000;          /* Vorzeichenbit */
static constexpr uint64_t ELEM_BITS_EXP_RAND = 0x4086200000000000;    /* Bits von 708: exp prüft Grenzen darüber */
static constexpr uint64_t ELEM_BITS_NORMAL_MIN = 0x0010000000000000;   /* Bits von 2^-1022 */
static constexpr uint64_t ELEM_BITS_INF = 0x7ff0000000000000;          /* Bits von +Inf */
static constexpr uint64_t ELEM_BITS_NAH_UNTEN = 0x3fee000000000001;    /* log ohne Tabelle: über 15/16 ... */
static constexpr uint64_t ELEM_BITS_NAH_OBEN = 0x3ff1000000000000;     /* ... und unter 17/16 */
static constexpr double ELEM_SPLIT = 134217729.0;                /* 2^27 + 1: Teilung in 26 + 27 Bit (Veltkamp) */
/* ELEM_RUND und nearbyint runden beide im aktuellen Rundungsmodus und setzen FE_TONEAREST voraus (dann nächste
 * ganze Zahl, bei |a| < 2^51 für beide Formen bitgleich) */
static constexpr double ELEM_RUND = 0x1.8p52;                    /* (a + 1,5 · 2^52) - 1,5 · 2^52: a auf ganz gerundet */
static constexpr uint64_t ELEM_BITS_MANT = 0x000fffffffffffff;      /* Bits der Mantisse */
static constexpr uint64_t ELEM_BITS_1_16 = 0x3fb0000000000000;      /* 1/16: log1p ohne Tabelle, expm1 als Reihe */
static constexpr uint64_t ELEM_BITS_2_M53 = 0x3ca0000000000000;     /* 2^-53: log1p(x) = x darunter */
static constexpr uint64_t ELEM_BITS_2_M54 = 0x3c90000000000000;     /* 2^-54: expm1(x) = x darunter */
static constexpr double ELEM_EXPM1_MINUS = -40.0;                /* expm1(x) = -1 (gerundet) darunter */
static constexpr int ELEM_EXPM1_M_EINS = 52;                     /* expm1: 2^-m klein gegen S für m > 52 */
static constexpr double ELEM_KLEIN = 0x1p-28;                    /* tanh, atan, asin: f(x) = x darunter */
static constexpr double ELEM_TANH_EINS = 22.0;                   /* tanh(x) = 1 (gerundet) darüber */
static constexpr double ELEM_ASIN_TAB = 0.0625;                  /* asin: Reihe darunter, Tabelle darüber */
static constexpr double ELEM_ASIN_WURZEL = 0.7578125;            /* asin: 48,5/64, darüber über sqrt((1 - x)/2) */
static constexpr double ELEM_ATAN_TAB = 0.125;                   /* atan: Reihe darunter, Tabelle darüber */
static constexpr double ELEM_ATAN_INV = 256.0;                   /* atan: pi/2 - atan(1/x) darüber */
static constexpr uint64_t ELEM_BITS_6_HALB = 0x0000400000000000;    /* atan: Runden auf 6 Bit (2^46, halbe Einheit) ... */
static constexpr uint64_t ELEM_BITS_6_REST = 0x00007fffffffffff;    /* ... und Abschneiden der übrigen 47 Bit */
static constexpr uint64_t ELEM_ATAN6_B0 = 0x7f80;                   /* atan: Bits von 1/8 >> 47 (Eintrag 0) */
static constexpr double ELEM_POW_ZMAX = 710.0;                   /* pow: exp(z) = +Inf darüber */
static constexpr double ELEM_POW_ZMIN = -746.0;                  /* pow: exp(z) = 0 darunter */
static constexpr double ELEM_POW_YGANZ = 0x1p53;                 /* pow: |y| darüber gerade ganze Zahl */
static constexpr double ELEM_POW_YGROSS = 0x1p64;                /* pow: |y| darüber Über- oder Unterlauf (x != 1) */
static constexpr double ELEM_HYPOT_GROSS = 0x1p500;              /* hypot: darüber mit 2^-600 skaliert */
static constexpr double ELEM_HYPOT_KLEIN = 0x1p-500;             /* hypot: darunter mit 2^600 skaliert */
static constexpr double ELEM_HYPOT_VERH = 0x1p-30;               /* hypot: |y| < 2^-30 |x| ergibt |x| */
static constexpr double ELEM_HYPOT_SUB = 0x1p-422;               /* hypot: skaliertes Ergebnis darunter subnormal */
static constexpr double ELEM_TRIG_DIREKT = 0x1.9p-6;             /* sin, cos, tan: |x| < 0.0244 < pi/128 ohne Reduktion */
static constexpr double ELEM_TRIG_KLEIN = 0x1p-27;               /* sin x = tan x = x, cos x = 1 darunter */
static constexpr double ELEM_TRIG_CW = 0x1p15;                   /* Reduktion nach Cody, Waite darunter (k < 2^20) */
static constexpr double ELEM_TRIG_CW_MIN = 0x1p-40;              /* kleinerer Rest: Payne, Hanek */

static inline uint64_t bits_(double x) { uint64_t u; memcpy(&u, &x, sizeof u); return u; }
static inline double dbl_(uint64_t u) { double x; memcpy(&x, &u, sizeof x); return x; }
static inline double pow2_(int m) { return dbl_((uint64_t) (m + 1023) << 52); }   /* -1022 <= m <= 1023 */
static inline double hoch24_(double x) { return dbl_(bits_(x) & ~(uint64_t) 0x1fffffff); }   /* 24 Bit */
static inline double hoch26_(double x) { return dbl_(bits_(x) & ~(uint64_t) 0x7ffffff); }    /* 26 Bit */

double slc_elem_exp(double x)
{
    if ((bits_(x) & ~ELEM_BITS_VZ) >= ELEM_BITS_EXP_RAND) {   /* |x| >= 708 oder NaN */
        if (!(x == x)) return x + x;
        if (x > SLC_EXP_INF) return INFINITY;
        if (x < SLC_EXP_NULL) return 0.0;
    }
    const double kd = nearbyint(x * SLC_EXP_INVL);   /* nächste ganze Zahl (FE_TONEAREST, wie ELEM_RUND) */
    const int k = (int) kd;
    const double r1 = x - kd * SLC_EXP_L1, r2 = -kd * SLC_EXP_L2, r = r1 + r2;
    const double q = r * r * (SLC_EXP_C2 + r * (SLC_EXP_C3 + r * (SLC_EXP_C4 + r * SLC_EXP_C5)));
    const double p = r1 + (r2 + q);
    const int j = k & (SLC_EXP_N - 1), m = (k - j) / SLC_EXP_N;
    const double shi = slc_exp2_tab[2 * j], slo = slc_exp2_tab[2 * j + 1];
    const double tlo = slo + (shi + slo) * p, t = shi + tlo;
    if (m > ELEM_M_SUBNORMAL && m <= ELEM_M_GROSS) return t * pow2_(m);
    if (m > ELEM_M_GROSS) return (t * pow2_(m - 2)) * 4.0;
    /* m <= ELEM_M_SUBNORMAL: V = 2^(m+1022) t; V >= 1 normal, sonst subnormal: 1 + V einmal auf 53 Bit runden (Raster 2^-52
     * = Raster 2^-1074 nach dem Faktor 2^-1022), dann 1 abziehen (exakt) */
    const double sc = pow2_(m + 1022), v = t * sc;
    if (v >= 1) return v * 0x1p-1022;
    const double a = shi * sc, b = tlo * sc, w = 1 + a, e = (1 - w) + a;
    return ((w + (e + b)) - 1) * 0x1p-1022;
}

/* ln(1 + f) für exaktes f, 0 < |f| < 1/16: U = 2f/(2 + f) = U1 + U2, ln(1 + f) = U1 + R mit R = U2 + Reihenrest */
static inline void log_f_(double f, double &u1, double &r)
{
    const double g = 1 / (2 + f), u = 2 * f * g;
    const double f1 = hoch24_(f), f2 = f - f1;
    u1 = hoch24_(u);
    const double u2 = ((2 * (f - u1) - u1 * f1) - u1 * f2) * g;
    const double v = u * u;
    const double q = u * v * (SLC_LOG_C1 + v * (SLC_LOG_C2 + v * (SLC_LOG_C3 + v * (SLC_LOG_C4
                     + v * (SLC_LOG_C5 + v * SLC_LOG_C6)))));
    r = u2 + q;
}

/* log nahe 1 (|x - 1| < 1/16): f = x - 1 exakt */
static double log_nah1_(double x)
{
    const double f = x - 1;
    if (f == 0) return 0.0;
    double u1, r;
    log_f_(f, u1, r);
    return u1 + r;
}

/* Zerlegung x = 2^m y (b = Bits des normalen x, m0 = Exponentenkorrektur), F = 1 + j/128 nächst y, u = (y - F)/F
 * (gerundet) und q = ln(1 + u) - u (Reihe); ln y = ln F + u + q */
static inline const double *log_zerl_(uint64_t b, int m0, int &m, int &j, double &u, double &q)
{
    m = m0 + (int) (b >> 52) - 1023;
    const uint64_t man = b & (((uint64_t) 1 << 52) - 1);
    const double y = dbl_(man | ((uint64_t) 1023 << 52));
    j = (int) ((man + ((uint64_t) 1 << 44)) >> 45);                     /* nächstes j/128 zu y - 1, 0 ... 128 */
    const double *T = slc_log_tab + 3 * j;
    const double F = 1 + j * (1.0 / SLC_LOG_N), f = y - F;
    u = f * T[0];
    const double v = u * u;
    q = v * ((SLC_LOG_D2 + u * SLC_LOG_D3) + v * ((SLC_LOG_D4 + u * SLC_LOG_D5) + v * (SLC_LOG_D6 + u * SLC_LOG_D7)));
    return T;
}

/* log mit Tabelle für normales x = 2^m y; KORR: k (klein) zum Ergebnis, ohne zweite Rundung (log1p) */
template <bool KORR>
static inline double log_tab_(uint64_t b, int m0, double k)
{
    int m, j;
    double u, q;
    const double *T = log_zerl_(b, m0, m, j, u, q);
    const double a = m * SLC_LOG_LN2_HI + T[1];
    const double c = KORR ? (m * SLC_LOG_LN2_LO + T[2]) + k : m * SLC_LOG_LN2_LO + T[2];
    return a + (c + (u + q));
}

double slc_elem_log(double x)
{
    const uint64_t b = bits_(x);
    if (b - ELEM_BITS_NORMAL_MIN >= ELEM_BITS_INF - ELEM_BITS_NORMAL_MIN) {   /* nicht positiv-normal-endlich */
        if (!(x == x)) return x + x;
        if (!(x > 0)) return x == 0 ? -INFINITY : NAN;
        if (x == INFINITY) return x;
        return log_tab_<false>(bits_(x * 0x1p54), -54, 0);                             /* subnormal */
    }
    if (b - ELEM_BITS_NAH_UNTEN < ELEM_BITS_NAH_OBEN - ELEM_BITS_NAH_UNTEN) return log_nah1_(x);
    return log_tab_<false>(b, 0, 0);
}

/* ══ übrige Funktionen ══════════════════════════════════════════════════════════════════════════════════════════ */

/* ── exakte Bausteine: Summe und Produkt mit Rundungsfehler (Knuth 1997, 4.2.2; Dekker 1971) ── */
static inline void two_sum_(double a, double b, double &s, double &e)
{
    s = a + b;
    const double bb = s - a;
    e = (a - (s - bb)) + (b - bb);
}
static inline void fast_two_sum_(double a, double b, double &s, double &e)   /* |a| >= |b| oder a = 0 */
{
    s = a + b;
    e = b - (s - a);
}
static inline void split_(double a, double &h, double &l)
{
    const double c = ELEM_SPLIT * a;
    h = c - (c - a);
    l = a - h;
}
static inline void two_prod_(double a, double b, double &p, double &e)   /* |a|, |b| < 2^996 */
{
    double a1, a2, b1, b2;
    p = a * b;
    split_(a, a1, a2);
    split_(b, b1, b2);
    e = ((a1 * b1 - p) + a1 * b2 + a2 * b1) + a2 * b2;
}
/* (nh + nl)/(dh + dl) mit einer Rundung am Ende; Zähler und Nenner normalisiert (|nl|, |dl| um 2^-53 |nh|, |dh|) */
static inline double div_dd_(double nh, double nl, double dh, double dl)
{
    const double q = nh / dh;
    double p, pe;
    two_prod_(q, dh, p, pe);
    return q + (((nh - p) - pe) + (nl - q * dl)) / dh;
}

/* ── log1p ── */
double slc_elem_log1p(double x)
{
    const uint64_t a = bits_(x) & ~ELEM_BITS_VZ;
    if (a < ELEM_BITS_1_16) {                                       /* |x| < 1/16: f = x exakt */
        if (a < ELEM_BITS_2_M53) return x;                            /* ±0, subnormal, |x| < 2^-53 */
        double u1, r;
        log_f_(x, u1, r);
        return u1 + r;
    }
    if (!(x == x)) return x + x;
    if (!(x > -1)) return x == -1 ? -INFINITY : NAN;
    if (x == INFINITY) return x;
    const double s = 1 + x, e = x < 1 ? (1 - s) + x : (x - s) + 1;   /* 1 + x = s + e (Fast2Sum) */
    return log_tab_<true>(bits_(s), 0, e / s);
}

/* ── log2, log10 ── */
template <int B>   /* 2 oder 10 */
static inline double logb_(double x)
{
    uint64_t b = bits_(x);
    int m0 = 0;
    if (b - ELEM_BITS_NORMAL_MIN >= ELEM_BITS_INF - ELEM_BITS_NORMAL_MIN) {   /* nicht positiv-normal-endlich */
        if (!(x == x)) return x + x;
        if (!(x > 0)) return x == 0 ? -INFINITY : NAN;
        if (x == INFINITY) return x;
        b = bits_(x * 0x1p54);                                                 /* subnormal */
        m0 = -54;
    } else if (b - ELEM_BITS_NAH_UNTEN < ELEM_BITS_NAH_OBEN - ELEM_BITS_NAH_UNTEN) {   /* nahe 1 */
        const double f = x - 1;
        if (f == 0) return 0.0;
        double u1, r;
        log_f_(f, u1, r);
        return B == 2 ? u1 * SLC_LOG2_INV_HI + (u1 * SLC_LOG2_INV_LO + r * SLC_LOG2_INV)
                      : u1 * SLC_LOG10_INV_HI + (u1 * SLC_LOG10_INV_LO + r * SLC_LOG10_INV);
    }
    int m, j;
    double u, q;
    log_zerl_(b, m0, m, j, u, q);
    if (B == 2) {
        const double *T = slc_log2_tab + 2 * j;
        return (m + T[0]) + (T[1] + (u + q) * SLC_LOG2_INV);
    }
    const double *T = slc_log10_tab + 2 * j;
    return (m * SLC_LOG10_2_HI + T[0]) + ((m * SLC_LOG10_2_LO + T[1]) + (u + q) * SLC_LOG10_INV);
}

double slc_elem_log2(double x) { return logb_<2>(x); }
double slc_elem_log10(double x) { return logb_<10>(x); }

/* ── expm1 und tanh ── */
/* expm1(x) = hi + lo (nicht normalisiert, ohne die letzte Rundung) für endliches x, ELEM_EXPM1_MINUS <= x <= SLC_EXP_INF */
static inline void expm1_dd_(double x, double &hi, double &lo)
{
    if ((bits_(x) & ~ELEM_BITS_VZ) < ELEM_BITS_1_16) {                 /* |x| < 1/16: Taylor-Reihe */
        const double x2 = x * x, x4 = x2 * x2;
        const double p = (SLC_EXPM1_C3 + x * SLC_EXPM1_C4) + x2 * (SLC_EXPM1_C5 + x * SLC_EXPM1_C6)
                         + x4 * ((SLC_EXPM1_C7 + x * SLC_EXPM1_C8) + x2 * (SLC_EXPM1_C9 + x * SLC_EXPM1_C10));
        hi = x;
        lo = x2 * (SLC_EXPM1_C2 + x * p);
        return;
    }
    const double kd = nearbyint(x * SLC_EXP_INVL);   /* nächste ganze Zahl (FE_TONEAREST, wie ELEM_RUND) */
    const int k = (int) kd;
    const double r1 = x - kd * SLC_EXP_L1, r2 = -kd * SLC_EXP_L2, r = r1 + r2;
    const double q = r * r * (SLC_EXP_C2 + r * (SLC_EXP_C3 + r * (SLC_EXP_C4 + r * SLC_EXP_C5)));
    const double p = r1 + (r2 + q);
    const int j = k & (SLC_EXP_N - 1), m = (k - j) / SLC_EXP_N;
    const double shi = slc_exp2_tab[2 * j], slo = slc_exp2_tab[2 * j + 1];
    const double tlo = slo + (shi + slo) * p;                         /* exp(x) = 2^m (shi + tlo) */
    if (m > ELEM_M_GROSS) {
        hi = ((shi + tlo) * pow2_(m - 2)) * 4.0;
        lo = 0.0;
    } else if (m > ELEM_EXPM1_M_EINS) {
        const double s = pow2_(m);
        hi = shi * s;
        lo = (tlo - pow2_(-m)) * s;
    } else if (m >= -1) {                                             /* shi - 2^-m exakt */
        const double s = pow2_(m);
        hi = (shi - pow2_(-m)) * s;
        lo = tlo * s;
    } else {                                                          /* -1 + 2^m shi mit Fast2Sum */
        const double s = pow2_(m);
        double e;
        fast_two_sum_(-1.0, shi * s, hi, e);
        lo = e + tlo * s;
    }
}

double slc_elem_expm1(double x)
{
    if (!(x == x)) return x + x;
    if (x > SLC_EXP_INF) return INFINITY;
    if (x < ELEM_EXPM1_MINUS) return -1.0;
    if ((bits_(x) & ~ELEM_BITS_VZ) < ELEM_BITS_2_M54) return x;        /* ±0, subnormal, |x| < 2^-54 */
    double hi, lo;
    expm1_dd_(x, hi, lo);
    return hi + lo;
}

double slc_elem_tanh(double x)
{
    const double ax = fabs(x);
    if (!(ax < ELEM_TANH_EINS)) return ax == ax ? copysign(1.0, x) : x + x;
    if (ax < ELEM_KLEIN) return x;
    double e0, e1, eh, el, d0, d1, dh, dl;
    expm1_dd_(2 * ax, e0, e1);                                        /* tanh = E/(E + 2), E = expm1(2|x|) */
    two_sum_(e0, e1, eh, el);
    two_sum_(2.0, eh, d0, d1);
    fast_two_sum_(d0, d1 + el, dh, dl);
    return copysign(div_dd_(eh, el, dh, dl), x);
}

/* ── pow ── */
/* ln x = hi + lo (|lo| höchstens um ulp(hi)) für positives endliches x, relativer Fehler um 2^-70 (Tang 1990 mit
 * U = 2f/(2F + f) = U1 + U2) */
static inline void log_dd_(double x, double &hi, double &lo)
{
    uint64_t b = bits_(x);
    int m0 = 0;
    if (b < ELEM_BITS_NORMAL_MIN) {
        b = bits_(x * 0x1p54);
        m0 = -54;
    }
    const int m = m0 + (int) (b >> 52) - 1023;
    const uint64_t man = b & ELEM_BITS_MANT;
    const double y = dbl_(man | ((uint64_t) 1023 << 52));
    const int j = (int) ((man + ((uint64_t) 1 << 44)) >> 45);
    const double *T = slc_log_tab + 3 * j;
    const double F = 1 + j * (1.0 / SLC_LOG_N), f = y - F;
    const double g = 1 / (F + y), v = 2 * f * g;
    const double u1 = hoch24_(v), f1 = hoch24_(f), f2 = f - f1;
    const double u2 = ((2 * (f - u1 * F) - u1 * f1) - u1 * f2) * g;
    const double w = v * v;
    const double pr = v * w * (SLC_LOG_C1 + w * (SLC_LOG_C2 + w * SLC_LOG_C3));
    const double A = m * SLC_LOG_LN2_HI + T[1], B = m * SLC_LOG_LN2_LO + T[2];
    double e;
    fast_two_sum_(A, u1, hi, e);                                      /* A = 0 oder |A| >= ln(256/255) > |u1| */
    lo = e + (B + (u2 + pr));
}

/* exp(zh + zl) wie slc_elem_exp, zl klein */
static inline double exp_dd_(double zh, double zl)
{
    if (zh > ELEM_POW_ZMAX) return INFINITY;
    if (zh < ELEM_POW_ZMIN) return 0.0;
    const double kd = (zh * SLC_EXP_INVL + ELEM_RUND) - ELEM_RUND;   /* nächste ganze Zahl (|zh 128/ln 2| < 2^51) */
    const int k = (int) kd;
    const double r1 = zh - kd * SLC_EXP_L1, r2 = zl - kd * SLC_EXP_L2, r = r1 + r2;
    const double q = r * r * (SLC_EXP_C2 + r * (SLC_EXP_C3 + r * (SLC_EXP_C4 + r * SLC_EXP_C5)));
    const double p = r1 + (r2 + q);
    const int j = k & (SLC_EXP_N - 1), m = (k - j) / SLC_EXP_N;
    const double shi = slc_exp2_tab[2 * j], slo = slc_exp2_tab[2 * j + 1];
    const double tlo = slo + (shi + slo) * p, t = shi + tlo;
    if (m > ELEM_M_SUBNORMAL && m <= ELEM_M_GROSS) return t * pow2_(m);
    if (m > ELEM_M_GROSS) return (t * pow2_(m - 2)) * 4.0;
    const double sc = pow2_(m + 1022), vv = t * sc;
    if (vv >= 1) return vv * 0x1p-1022;
    const double a = shi * sc, bb = tlo * sc, ww = 1 + a, ee = (1 - ww) + a;
    return ((ww + (ee + bb)) - 1) * 0x1p-1022;
}

/* y ganz: 1 gerade, 2 ungerade, 0 nicht ganz (floor und fmod sind exakt) */
static inline int pow_ganz_(double y)
{
    if (fabs(y) >= ELEM_POW_YGANZ) return 1;
    if (y != floor(y)) return 0;
    return fmod(y, 2.0) != 0 ? 2 : 1;
}

double slc_elem_pow(double x, double y);

/* Sonderfälle von pow (C99 Anhang F.10.4.4): y = 0, x = 1, NaN, ±0, ±Inf, x < 0 */
static double pow_sonder_(double x, double y)
{
    if (y == 0 || x == 1) return 1.0;
    if (!(x == x) || !(y == y)) return x + y;
    const double ay = fabs(y);
    if (ay == INFINITY) {
        const double ax = fabs(x);
        if (ax == 1) return 1.0;
        return (ax < 1) == (y > 0) ? 0.0 : INFINITY;
    }
    if (x == 0 || fabs(x) == INFINITY) {
        const double r = (x == 0) == (y < 0) ? INFINITY : 0.0;
        return signbit(x) && pow_ganz_(y) == 2 ? -r : r;
    }
    const int yg = pow_ganz_(y);                                      /* x < 0 endlich */
    if (yg == 0) return NAN;
    const double r = slc_elem_pow(-x, y);
    return yg == 2 ? -r : r;
}

double slc_elem_pow(double x, double y)
{
    const double ay = fabs(y);
    if (!(x > 0 && x < INFINITY && ay < INFINITY) || y == 0 || x == 1) return pow_sonder_(x, y);
    if (y == 1) return x;                                             /* exakte Fälle */
    if (y == -1) return 1 / x;
    if (y == 2) return x * x;
    if (y == 0.5) return sqrt(x);
    if (ay > ELEM_POW_YGROSS) return (x > 1) == (y > 0) ? INFINITY : 0.0;
    double lh, ll, y1, y2, zh, ze;
    log_dd_(x, lh, ll);
    const double l1 = hoch26_(lh), l2 = (lh - l1) + ll;               /* ln x = l1 + l2, l1 mit 26 Bit */
    split_(y, y1, y2);                                                /* y1 l1, y2 l1 exakt */
    fast_two_sum_(y1 * l1, y2 * l1, zh, ze);
    return exp_dd_(zh, ze + y * l2);
}

/* ── hypot ── */
double slc_elem_hypot(double x, double y)
{
    double ax = fabs(x), ay = fabs(y);
    if (ax == INFINITY || ay == INFINITY) return INFINITY;
    if (!(ax == ax) || !(ay == ay)) return x + y;
    if (ax < ay) {
        const double t = ax;
        ax = ay;
        ay = t;
    }
    if (ay == 0 || ay < ax * ELEM_HYPOT_VERH) return ax;
    double sc = 1.0;
    if (ax > ELEM_HYPOT_GROSS) {
        ax *= 0x1p-600;
        ay *= 0x1p-600;
        sc = 0x1p600;
    } else if (ay < ELEM_HYPOT_KLEIN) {
        ax *= 0x1p600;
        ay *= 0x1p600;
        sc = 0x1p-600;
    }
    double p1, e1, p2, e2, s, se, hh, he;
    two_prod_(ax, ax, p1, e1);
    two_prod_(ay, ay, p2, e2);
    two_sum_(p1, p2, s, se);
    const double lo = se + (e1 + e2), h = sqrt(s);
    two_prod_(h, h, hh, he);
    const double k = (((s - hh) - he) + lo) / (2 * h);
    if (sc < 1 && h < ELEM_HYPOT_SUB) {                               /* subnormales Ergebnis: eine Rundung */
        double t, te;
        fast_two_sum_(ELEM_HYPOT_SUB, h, t, te);                      /* Raster von t: 2^-474 = 2^600 · 2^-1074 */
        return ((t + (te + k)) - ELEM_HYPOT_SUB) * 0x1p-600;
    }
    return sc * (h + k);
}

/* ── atan, asin ── */
double slc_elem_atan(double x)
{
    const double ax = fabs(x);
    double r;
    if (!(ax == ax)) return x + x;
    if (ax < ELEM_ATAN_TAB) {                                         /* Reihe */
        if (ax < ELEM_KLEIN) return x;
        const double z = x * x, z2 = z * z, z4 = z2 * z2;
        const double p = ((SLC_ATAN_Q3 + z * SLC_ATAN_Q5) + z2 * (SLC_ATAN_Q7 + z * SLC_ATAN_Q9))
                         + z4 * (((SLC_ATAN_Q11 + z * SLC_ATAN_Q13) + z2 * (SLC_ATAN_Q15 + z * SLC_ATAN_Q17))
                                 + z4 * SLC_ATAN_Q19);
        return x + x * z * p;
    }
    if (ax < ELEM_ATAN_INV) {                                         /* atan x = atan c + atan t, c mit 6 Bit */
        const uint64_t cb = (bits_(ax) + ELEM_BITS_6_HALB) & ~ELEM_BITS_6_REST;
        const double c = dbl_(cb), *T = slc_atan6_tab + 2 * (int) ((cb >> 47) - ELEM_ATAN6_B0);
        const double t = (ax - c) / (1 + ax * c), z = t * t;            /* ax - c exakt, |t| <= 2^-7 */
        double s, e;
        fast_two_sum_(T[0], t, s, e);
        r = s + (e + (T[1] + t * z * (SLC_ATAN_Q3 + z * (SLC_ATAN_Q5 + z * (SLC_ATAN_Q7 + z * SLC_ATAN_Q9)))));
    } else {                                                          /* pi/2 - atan(1/x), 1/x <= 2^-8 */
        const double v = 1 / ax, z = v * v;
        r = SLC_ELEM_PIO2_HI + (SLC_ELEM_PIO2_LO - (v + v * z * (SLC_ATAN_Q3 + z * (SLC_ATAN_Q5 + z * SLC_ATAN_Q7))));
    }
    return x < 0 ? -r : r;
}

/* asin(xh + xl) = hi + lo für 0 <= xh < 48,5/64, |xl| höchstens um 2^-53 xh */
static inline void asin_halb_(double xh, double xl, double &hi, double &lo)
{
    if (xh < ELEM_ASIN_TAB) {                                         /* Reihe */
        const double z = xh * xh, z2 = z * z, z4 = z2 * z2;
        const double p = ((SLC_ASIN_R3 + z * SLC_ASIN_R5) + z2 * (SLC_ASIN_R7 + z * SLC_ASIN_R9))
                         + z4 * ((SLC_ASIN_R11 + z * SLC_ASIN_R13) + z2 * SLC_ASIN_R15);
        hi = xh;
        lo = xl + xh * z * p;
        return;
    }
    const int j = (int) (xh * SLC_EXP_N / 2 + 0.5);                   /* Taylor-Reihe um c = j/64 */
    const double h = xh - j * (2.0 / SLC_EXP_N), *A = slc_asin_tab + 17 * (j - 4);   /* h exakt, |h| <= 1/128 */
    double h1, h2, e;
    split_(h, h1, h2);
    const double p = A[2] * h, pe = ((A[3] * h1 - p) + A[3] * h2 + A[4] * h1) + A[4] * h2;   /* A1 h = p + pe */
    const double hq = h * h, h4 = hq * hq;
    const double r = hq * (((A[6] + h * A[7]) + hq * (A[8] + h * A[9]))
                           + h4 * (((A[10] + h * A[11]) + hq * (A[12] + h * A[13]))
                                   + h4 * ((A[14] + h * A[15]) + hq * A[16])));
    fast_two_sum_(A[0], p, hi, e);
    lo = e + (pe + (A[1] + (A[5] * h + (xl * A[2] + r))));
}

double slc_elem_asin(double x)
{
    const double ax = fabs(x);
    if (!(ax <= 1)) return x == x ? NAN : x + x;
    if (ax < ELEM_KLEIN) return x;
    double hi, lo, r;
    if (ax < ELEM_ASIN_WURZEL) {
        asin_halb_(ax, 0.0, hi, lo);
        r = hi + lo;
    } else {                                                          /* pi/2 - 2 asin(sqrt((1 - x)/2)) */
        const double z = (1 - ax) * 0.5;                              /* exakt */
        double sh = 0.0, sl = 0.0, e;
        if (z > 0) {
            const double s0 = sqrt(z), d = hoch26_(s0);               /* d^2 exakt, z - d^2 exakt */
            fast_two_sum_(d, (z - d * d) / (s0 + d), sh, sl);
        }
        asin_halb_(sh, sl, hi, lo);
        fast_two_sum_(SLC_ELEM_PIO2_HI, -2 * hi, r, e);
        r += e + (SLC_ELEM_PIO2_LO - 2 * lo);
    }
    return x < 0 ? -r : r;
}

/* ── sin, cos, tan ── */
/* Bits pos ... pos + 63 der Zahl in p (Teile zu 32 Bit, kleinster zuerst; 0 <= pos, pos + 96 <= 32 · Teile) */
static inline uint64_t bits64_(const uint32_t *p, int pos)
{
    const int w = pos >> 5, o = pos & 31;
    const uint64_t a = (uint64_t) p[w] | ((uint64_t) p[w + 1] << 32);
    return o == 0 ? a : (a >> o) | ((uint64_t) p[w + 2] << (64 - o));
}

static inline int clz64_(uint64_t v)   /* v != 0 */
{
    int n = 0;
    if (!(v >> 32)) { n += 32; v <<= 32; }
    if (!(v >> 48)) { n += 16; v <<= 16; }
    if (!(v >> 56)) { n += 8; v <<= 8; }
    if (!(v >> 60)) { n += 4; v <<= 4; }
    if (!(v >> 62)) { n += 2; v <<= 2; }
    if (!(v >> 63)) n += 1;
    return n;
}

/* Payne, Hanek (1983): |x| 64/pi = k + f mit k mod 128 und |f| <= 1/2 aus den Bits von 2/pi; d = f pi/64 = dh + dl */
static int trig_ph_(double ax, double &dh, double &dl)
{
    const uint64_t b = bits_(ax);
    const int e = (int) (b >> 52) - 1075;                             /* ax = M 2^e, ax normal */
    const uint64_t M = (b & ELEM_BITS_MANT) | ((uint64_t) 1 << 52);
    const int l0 = e >= 3 ? (e - 3) / 32 : 0;                         /* Teile vor l0: Vielfache von 8 in ax 2/pi */
    uint32_t p[12] = {0};                                             /* p[1 ...] = M · Bits l0 ... l0 + 6 */
    for (int a = 0; a < 2; a++) {
        const uint64_t ma = a ? M >> 32 : M & 0xffffffffu;
        uint64_t c = 0;
        for (int i = 0; i < 7; i++) {
            const uint64_t t = ma * slc_trig_2pi[l0 + 6 - i] + p[1 + i + a] + c;
            p[1 + i + a] = (uint32_t) t;
            c = t >> 32;
        }
        p[8 + a] = (uint32_t) c;
    }
    const int sh = 32 * l0 + 224 - e - 5 + 32;                         /* Lage des Kommas von ax 64/pi in p */
    int k = (int) (bits64_(p, sh) & 127);
    uint64_t f0 = bits64_(p, sh - 64), f1 = bits64_(p, sh - 128), f2 = bits64_(p, sh - 192);
    const bool neg = f0 >> 63;
    if (neg) {                                                        /* f >= 1/2: k + 1 und f - 1 */
        k = (k + 1) & 127;
        f2 = ~f2 + 1;
        f1 = ~f1 + (f2 == 0);
        f0 = ~f0 + (f2 == 0 && f1 == 0);
    }
    int sc = 0;
    if (f0 == 0) {
        f0 = f1;
        f1 = f2;
        f2 = 0;
        sc = 64;
        if (f0 == 0) {
            dh = dl = 0.0;
            return k;
        }
    }
    const int lz = clz64_(f0);
    if (lz) {
        f0 = (f0 << lz) | (f1 >> (64 - lz));
        f1 = (f1 << lz) | (f2 >> (64 - lz));
    }
    sc += lz;
    const double fh = (double) (f0 >> 11) * pow2_(-53 - sc);
    const double fl = (double) (((f0 & 0x7ff) << 42) | (f1 >> 22)) * pow2_(-106 - sc);
    double ph, pe;
    two_prod_(fh, SLC_TRIG_PI64_HI, ph, pe);
    fast_two_sum_(ph, pe + (fh * SLC_TRIG_PI64_LO + fl * SLC_TRIG_PI64_HI), dh, dl);
    if (neg) {
        dh = -dh;
        dl = -dl;
    }
    return k;
}

/* |x| = k pi/64 + d (k mod 128), |d| <= pi/128 (ungefähr), d = dh + dl; endliches |x| >= ELEM_TRIG_DIREKT */
static inline int trig_red_(double ax, double &dh, double &dl)
{
    if (ax < ELEM_TRIG_CW) {                                          /* Cody, Waite: pi/64 = P1 + P2 + P3 */
        const double kd = (ax * SLC_TRIG_INV + ELEM_RUND) - ELEM_RUND;   /* nächste ganze Zahl */
        const double t = ax - kd * SLC_TRIG_P1, w = kd * SLC_TRIG_P2;
        double rh, re;
        two_sum_(t, -w, rh, re);
        fast_two_sum_(rh, re - kd * SLC_TRIG_P3, dh, dl);
        if (fabs(dh) >= ELEM_TRIG_CW_MIN) return (int) kd & 127;
    }
    return trig_ph_(ax, dh, dl);
}

/* sin d = dh + sr, cos d = 1 + cr für d = dh + dl, |d| <= pi/128 */
static inline void trig_d_(double dh, double dl, double &sr, double &cr)
{
    const double z = dh * dh;
    sr = dl + dh * z * (SLC_TRIG_S3 + z * (SLC_TRIG_S5 + z * (SLC_TRIG_S7 + z * SLC_TRIG_S9)));
    cr = z * (SLC_TRIG_C2 + z * (SLC_TRIG_C4 + z * (SLC_TRIG_C6 + z * SLC_TRIG_C8))) - dl * dh;
}

/* sin(i pi/64 + d) = S cos d + C sin d = h + l */
static inline void sin_th_(int i, double dh, double sr, double cr, double &h, double &l)
{
    const double *T = slc_trig_tab + 4 * i;
    double p, pe, e;
    two_prod_(T[2], dh, p, pe);
    fast_two_sum_(T[0], p, h, e);
    l = e + (pe + ((T[1] + T[3] * dh) + (T[0] * cr + T[2] * sr)));
}

/* cos(i pi/64 + d) = C cos d - S sin d = h + l */
static inline void cos_th_(int i, double dh, double sr, double cr, double &h, double &l)
{
    const double *T = slc_trig_tab + 4 * i;
    double p, pe, e;
    two_prod_(T[0], dh, p, pe);
    fast_two_sum_(T[2], -p, h, e);
    l = e + (((T[3] - T[1] * dh) + (T[2] * cr - T[0] * sr)) - pe);
}

double slc_elem_sin(double x)
{
    const double ax = fabs(x);
    double dh, dl, sr, cr, h, l;
    if (ax < ELEM_TRIG_DIREKT) {
        if (ax < ELEM_TRIG_KLEIN) return x;
        trig_d_(x, 0.0, sr, cr);
        return x + sr;
    }
    if (!(ax < INFINITY)) return x - x;
    const int k = trig_red_(ax, dh, dl), i = k & 31, n = (k >> 5) & 3;
    trig_d_(dh, dl, sr, cr);
    if (n & 1) cos_th_(i, dh, sr, cr, h, l);
    else sin_th_(i, dh, sr, cr, h, l);
    const double r = h + l;
    return (x < 0) != ((n & 2) != 0) ? -r : r;
}

double slc_elem_cos(double x)
{
    const double ax = fabs(x);
    double dh, dl, sr, cr, h, l;
    if (ax < ELEM_TRIG_DIREKT) {
        if (ax < ELEM_TRIG_KLEIN) return 1.0;
        trig_d_(ax, 0.0, sr, cr);
        return 1 + cr;
    }
    if (!(ax < INFINITY)) return x - x;
    const int k = trig_red_(ax, dh, dl), i = k & 31, n = (k >> 5) & 3;
    trig_d_(dh, dl, sr, cr);
    if (n & 1) sin_th_(i, dh, sr, cr, h, l);
    else cos_th_(i, dh, sr, cr, h, l);
    const double r = h + l;
    return n == 1 || n == 2 ? -r : r;
}

double slc_elem_tan(double x)
{
    const double ax = fabs(x);
    double dh, dl, sr, cr, sh, sl, ch, cl;
    if (ax < ELEM_TRIG_DIREKT) {
        if (ax < ELEM_TRIG_KLEIN) return x;
        trig_d_(x, 0.0, sr, cr);
        fast_two_sum_(1.0, cr, ch, cl);
        return div_dd_(x, sr, ch, cl);                                /* (x + sr)/(1 + cr) */
    }
    if (!(ax < INFINITY)) return x - x;
    const int k = trig_red_(ax, dh, dl), i = k & 31, n = (k >> 5) & 3;
    trig_d_(dh, dl, sr, cr);
    sin_th_(i, dh, sr, cr, sh, sl);
    cos_th_(i, dh, sr, cr, ch, cl);
    fast_two_sum_(sh, sl, sh, sl);
    fast_two_sum_(ch, cl, ch, cl);
    const double r = n & 1 ? -div_dd_(ch, cl, sh, sl) : div_dd_(sh, sl, ch, cl);
    return x < 0 ? -r : r;
}
