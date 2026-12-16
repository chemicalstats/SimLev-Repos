/* core/slc_abh_cop.cpp – bivariate Copula-Familien (SimLev core, seit 1.6.6)
 *
 * Verfahren:
 *   Schreibweise: x = -log u, y = -log v; h1(u | v) = dC/dv, h2(v | u) = dC/du.
 *   Unabhängigkeit: c = 1, h1 = u, h2 = v, C = u v.
 *   Gauß, t: Dichte in derselben Rechenfolge wie .cop_ll/.cop_g_ll/.cop_t_ll bis 1.6.6 (R, Python, Julia); h1 =
 *     Phi((x - rho y) / sqrt(1 - rho^2)) mit x = Phi^-1(u), y = Phi^-1(v) bzw. t_{nu+1}((x - rho y) / s),
 *     s = sqrt((nu + y^2)(1 - rho^2) / (nu + 1)), x = t_nu^-1(u); Umkehrungen geschlossen.
 *   Clayton, Gumbel, Frank: Dichte wie .cop_ll (gleiche Bits wie copula_fit bis 1.6.5); h, C und Umkehrungen im
 *     Logarithmus: Clayton L = log(u^-th + v^-th - 1) = M + log1p(e^-M expm1(m)) mit M, m = max, min(-th log u,
 *     -th log v), h1 = exp((-th - 1) log v - (1 + 1/th) L), h1^-1 geschlossen; Frank h1 = e^(-th v)(1 - e^(-th u)) / D mit
 *     dem Nenner D von .cop_ll (ohne Auslöschung), h1^-1(p | v) = -log1p(w) / th mit w = p expm1(-th) / (e^(-th v)(1 -
 *     p) + p), bei 1 + w < 1e-3 (seit 1.7.1) -(logaddexp(a, log p - th) - logaddexp(a, log p)) / th, a = -th v + log1p(-p);
 *     Gumbel als Tawn mit psi1 = psi2 = 1, Umkehrung numerisch.
 *   Joe (Joe 2014, Familie B5): C = 1 - s^(1/th), s = a + b - a b, a = (1 - u)^th, b = (1 - v)^th; log s = l_a +
 *     log1p(e^(l_b - l_a)(-expm1(l_a))) mit l_a >= l_b, l = th log1p(-u); log c = (1/th - 2) log s + (th - 1)(log1p(-u) +
 *     log1p(-v)) + log(th - 1 + s); h1 = s^(1/th - 1)(1 - v)^(th - 1)(1 - a).
 *   Extremwert-Copulas C = exp(-l(x, y)): c = exp(-l + x + y)(l_x l_y - l_xy), h1 = exp(-l + y) l_y, h2 = exp(-l + x) l_x.
 *     Galambos (Galambos 1975): l = x + y - g, g = (x^-d + y^-d)^(-1/d) = m (1 + (m/M)^d)^(-1/d); 1 - g_y =
 *     -expm1(-((d + 1)/d) log(1 + (y/x)^d)), log g_xy = log(d + 1) + (2d + 1) log g - (d + 1)(log x + log y); Log-Dichte
 *     von Galambos und Tawn ganz im Logarithmus (log1mexp, logaddexp), endlich bis d bzw. th = 60 an den Ecken.
 *     Tawn (Tawn 1988, asymmetrisches logistisches Modell): l = (1 - psi1) x + (1 - psi2) y + G, G = ((psi1 x)^th +
 *     (psi2 y)^th)^(1/th) im Logarithmus; G_x = psi1 (psi1 x / G)^(th - 1), -l_xy = (th - 1) G_x G_y / G. Typ 1: psi1 = psi,
 *     psi2 = 1; Typ 2: psi1 = 1, psi2 = psi (wie VineCopula 104/204, Skizze CO §2.4). Gedreht wie VineCopula: Typ 1 bei 0,
 *     180, 90, 270 Grad = 104, 114, 124, 134; Typ 2 = 204, 214, 224, 234 (seit 1.7.1; bei 90/270 dreht SimLev die Grundcopula
 *     des anderen Typs, tawn_dreh_; gegen VineCopula 2.6.1 und rvinecopulib 1.0.0.1.0 geprüft).
 *   Rotation (SimLev-Regel): 90: C = v - C0(1 - u, v), h1 = 1 - h1_0(1 - u | v), h2 = h2_0(v | 1 - u); 180: C = u + v - 1 +
 *     C0(1 - u, 1 - v), h1 = 1 - h1_0(1 - u | 1 - v), h2 = 1 - h2_0(1 - v | 1 - u); 270: C = u - C0(u, 1 - v), h1 = h1_0(u |
 *     1 - v), h2 = 1 - h2_0(1 - v | u); Umkehrungen entsprechend.
 *   Umkehrung numerisch (Gumbel, Joe, Galambos, Tawn): Brent-Nullstelle (sl_r_zeroin2 wie stats::uniroot) in u auf
 *     [0, 1] mit f(0) = -p, f(1) = 1 - p, tol 1e-15, höchstens 100 Schritte (Skizze CO §3.2; je Punkt ohne Zustand).
 *   Kendalls tau: Gauß/t 2/pi asin rho, Clayton th/(th + 2), Gumbel 1 - 1/th; Frank 1 - 4/th + 4 D1(th)/th (Debye,
 *     |th| < 0,05 Reihe th/9 - th^3/900 + th^5/52920); Joe 1 + 4 int phi/phi' mit dem Generator phi(t) = -log(1 - (1 -
 *     t)^th) (Formel für archimedische Copulas; gegen die geschlossene Form mit Digamma der Skizze und pyvinecopulib
 *     geprüft); Galambos, Tawn int t(1 - t) A''(t)/A(t) dt (Pickands-Funktion A, Formel wie VineCopula BiCopPar2Tau);
 *     Integrale mit adaptiver Gauß-Legendre-Quadratur (20 Knoten per Newton aus der Dreiterm-Rekursion der
 *     Legendre-Polynome, Halbierung bis |I - I_links - I_rechts| <= 1e-15 |I| bzw. Tiefe 30).
 *   Anpassung (Pseudo-ML auf Rängen, Genest, Ghoudi & Rivest 1995): Gauß Brent in atanh rho auf [-20, 20] (tol 1e-10),
 *     t Profil-Likelihood (sl_tcop_fit), Clayton in log th auf [log 1e-4, log 60], Gumbel und Joe in log(th - 1) auf
 *     [log 1e-5, log 60], Frank auf [-60, 60], Galambos in log d auf [log 1e-2, log 60] (Brent wie stats::optimize, tol
 *     eps^(1/4), Wert am Ergebnis); Tawn projizierter BFGS (sl_minimize) in (log(th - 1), psi) auf [log 1e-5, log 60] x
 *     [0,05, 1] mit zwei Starts (th der Gumbel-Anpassung derselben Rotation mit psi = 0,95; 1 + 2 (th - 1) mit psi =
 *     0,5); der bessere Endpunkt zählt (Gleichstand: der erste), der Gumbel-Punkt (psi = 1) nur, wenn er echt besser ist.
 *     Randhinweis wie copula_fit: Optimum im letzten Promille des Suchbereichs zur starken Abhängigkeit (Bit 0 von edge);
 *     seit 1.7.0 Bit 1 für den zweiten Parameter am unteren Rand (t: nu an 2, im letzten Promille der untersten
 *     Rastermasche [2, 2 + 2^-4]; Tawn: psi an 0,05, im letzten Promille von [0,05, 1]).
 *     Mit dem Schalter SL_COP_FIT_ZEIGEN (copula_fit) gilt die Güte einer t-Anpassung mit nu > 500 für (rho, 500).
 *   Auswahl: AIC = 2 k + 2 nll, BIC = log(n) k + 2 nll; Unabhängigkeit 0; nur ein echt kleineres Kriterium ersetzt.
 *   Unabhängigkeitstest (Genest & Favre 2007): T = sqrt(9 n (n - 1) / (2 (2 n + 5))) |tau|, p = 2 (1 - Phi(T)).
 * Quellen:    Brent, R. P. (1973). Algorithms for Minimization without Derivatives. Prentice-Hall, Kap. 4 und 5.
 *             Galambos, J. (1975). Order statistics of samples from multivariate distributions. Journal of the
 *               American Statistical Association 70(351), 674–680.
 *             Genest, C., Favre, A.-C. (2007). Everything you always wanted to know about copula modeling but were
 *               afraid to ask. Journal of Hydrologic Engineering 12(4), 347–368.
 *             Genest, C., Ghoudi, K., Rivest, L.-P. (1995). Biometrika 82(3), 543–552.
 *             Joe, H. (2014). Dependence Modeling with Copulas. Chapman & Hall/CRC (Familien, Tail-Koeffizienten).
 *             Tawn, J. A. (1988). Bivariate extreme value theory: Models and estimation. Biometrika 75(3), 397–415.
 *             Mächler, M. (2012). Accurately Computing log(1 - exp(-|a|)). Vignette des R-Pakets Rmpfr (log1mexp).
 * Konstanten: pi; Suchbereiche und Toleranzen oben.
 * Reinraum:   eigener SimLev-Code nach den Formeln der Quellen; kein Code aus VineCopula, vinecopulib, evd oder
 *             copula.
 * Prüforakel: pyvinecopulib 1.0.1 (Joe, Tawn, alte Familien), evd 2.3-7.1 (Galambos, Tawn); für die alten Familien die
 *             Sprachfassungen von copula_fit, .cop_ll und .cop_lambda bis 1.6.6 (Bit für Bit; Zufallsfamilie copalt_fuzz.R
 *             gegen R 1.6.6).
 */
#include "slc_gkx_internal.h"
#include "slc_gsp_special.h"
#include "slk_gnu_la.h"
#include "slc_gnu_num.h"
#include "slc_abh_cop.h"
#include "slc_gop_opt.h"
#include "slc_gpa_prep.h"
#include "slc_gel_rbase.h"
#include "slc_gnu_rbase.h"
#include "slc_gop_rbase.h"

#include <float.h>
#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto COP_OMG_LOG_GRENZE = 40;
static constexpr auto COP_FRANK_NULL = 1e-8;
static constexpr auto COP_FRANK_LOG = 1e-3;
static constexpr auto COP_NU_DIREKT = 64;
static constexpr auto GL_IT_MAX = 100;
static constexpr auto GL_TOL = 1e-16;
static constexpr auto QUAD_NEV_MAX = 200000;
static constexpr auto QUAD_TIEFE_MAX = 30;
static constexpr auto COP_JOE_REIHE = 1e-8;
static constexpr auto COP_TAU_NULL = 1e-8;
static constexpr auto COP_TAU_REIHE = 0.05;
static constexpr auto COP_T_NU_ZEIGEN = 500;
static constexpr auto COP_FIT1_TOL = 1e-10;
static constexpr auto COP_TAWN_PSI_MIN = 0.05;
static constexpr auto COP_RAND_ANTEIL = 1e-3;
static constexpr auto COP_T_NU_MASCHE = 0.0625;


static const double PI_ = 3.141592653589793238462643383279502884;
static const double UMAX_ = 1 - SL_COP_UMIN;

static inline double clamp_(double u) { return u < SL_COP_UMIN ? SL_COP_UMIN : (u > UMAX_ ? UMAX_ : u); }
static inline double log1pexp_(double z) { return z > 0 ? z + sl_log1p(sl_exp(-z)) : sl_log1p(sl_exp(z)); }
/* log(1 - e^-q) für q >= 0 (Mächler 2012) und log(e^a + e^b) */
static inline double log1mexp_(double q) { return q > 0.6931471805599453 ? sl_log1p(-sl_exp(-q)) : sl_log(-sl_expm1(-q)); }
static inline double logaddexp_(double a, double b)
{
    double M = a > b ? a : b, m = a > b ? b : a;
    if (M == -INFINITY) return M;
    return M + sl_log1p(sl_exp(m - M));
}
/* Galambos: log(1 - g_y) = log(1 - (1 + e^z)^(-e)) mit z = d (log y - log x); für z < -40 log(e) + z (sonst löscht
 * log1p(e^z) aus, Fehler unter 1e-17) */
static inline double log_omg_(double e, double z) { return z < -COP_OMG_LOG_GRENZE ? sl_log(e) + z : log1mexp_(e * log1pexp_(z)); }
static inline double max_(double a, double b) { return a > b ? a : b; }
static inline double min_(double a, double b) { return a > b ? b : a; }
/* seit 1.7.1: Tawn bei 90 und 270 Grad mit dem anderen Typ der Grundcopula, damit Typ und Drehung wie in VineCopula
 * (124/134, 224/234) und rvinecopulib heißen; die SimLev-Drehung c0(1 - u, v) bzw. c0(u, 1 - v) vertauscht bei Tawn die
 * Rollen der Reihen gegenüber diesen Paketen. Bis 1.7.0 rechnete Typ 1 bei 90/270 mit der Grundcopula Typ 1 (= VineCopula
 * 224/234). Auch tau (Quadratur) mit dem Typ der Grundcopula; lambda ist in psi1, psi2 symmetrisch. */
static inline int tawn_dreh_(int fam, int rot)
{
    if (!(rot == 90 || rot == 270)) return fam;
    return fam == SL_COP_TAWN1 ? SL_COP_TAWN2 : fam == SL_COP_TAWN2 ? SL_COP_TAWN1 : fam;
}


int sl_cop_npar(int fam)
{
    switch (fam) {
    case SL_COP_INDEP: return 0;
    case SL_COP_GAUSS: case SL_COP_CLAYTON: case SL_COP_GUMBEL: case SL_COP_FRANK: case SL_COP_JOE:
    case SL_COP_GALAMBOS: return 1;
    case SL_COP_T: case SL_COP_TAWN1: case SL_COP_TAWN2: return 2;
    default: return -1;
    }
}

static int radial_(int fam) { return fam == SL_COP_INDEP || fam == SL_COP_GAUSS || fam == SL_COP_T || fam == SL_COP_FRANK; }

/* Länge des Parameterfelds: NULL nur mit n_par = 0, sonst mindestens soll Werte (gelesen werden die ersten soll) */
static int pruef_par_(sl_ctx *cx, const char *fn, int64_t n_par, const double *par, int64_t soll)
{
    if (par == NULL) return slc_pruef_len(cx, fn, "par", n_par, 0);
    return slc_pruef_cap(cx, fn, "par", n_par, soll);
}

/* Zahl der gelesenen Parameter (0 bei unbekannter Familie; die Familie prüft die Rechnung) */
static int64_t npar_soll_(int fam) { const int np = sl_cop_npar(fam); return np > 0 ? np : 0; }

int sl_cop_valid(sl_ctx *cx, int fam, int rot, int64_t n_par, const double *par, int *valid)
{
    *valid = 0;
    if (pruef_par_(cx, "sl_cop_valid", n_par, par, npar_soll_(fam)) != SL_OK) return cx->status;
    *valid = slc_cop_valid(fam, rot, par);
    return SL_OK;
}

int slc_cop_valid(int fam, int rot, const double *par)
{
    int np = sl_cop_npar(fam);
    if (np < 0) return 0;
    if (rot != 0 && rot != 90 && rot != 180 && rot != 270) return 0;
    if (rot != 0 && radial_(fam)) return 0;
    if (np > 0 && par == NULL) return 0;
    switch (fam) {
    case SL_COP_INDEP: return 1;
    case SL_COP_GAUSS: return isfinite(par[0]) && fabs(par[0]) < 1;
    case SL_COP_T: return isfinite(par[0]) && fabs(par[0]) < 1 && par[1] > 0 && !isnan(par[1]);
    case SL_COP_CLAYTON: return isfinite(par[0]) && par[0] > 0;
    case SL_COP_GUMBEL: case SL_COP_JOE: return isfinite(par[0]) && par[0] >= 1;
    case SL_COP_FRANK: return isfinite(par[0]);
    case SL_COP_GALAMBOS: return isfinite(par[0]) && par[0] > 0;
    default: return isfinite(par[0]) && par[0] >= 1 && par[1] >= 0 && par[1] <= 1;   /* Tawn */
    }
}

/* ── Punktfunktionen der ungedrehten Familien (u, v in (0, 1)); what: LOGC, H1, H2, CDF ── */

/* L = log(u^-th + v^-th - 1) = M + log1p(e^-M expm1(m)) mit M, m = max, min(A, B). Seit 1.6.6:
 * läuft expm1(m) über (m > 709,78, erst ab th > 30,8 an der Schranke 1e-10), dann L = M + log1p(e^(m -
 * M)) – der fehlende Summand e^-M liegt dort unter 1e-308; bis dahin ergab das Produkt Inf (h = 0) oder 0 * Inf (NaN).
 * Sonst unverändert (bitgleich) */
static double clayton_L_(double A, double B)
{
    const double M = max_(A, B), m = min_(A, B), e = sl_expm1(m);
    if (e == INFINITY) return M + sl_log1p(sl_exp(m - M));
    return M + sl_log1p(sl_exp(-M) * e);
}

static double pt_clayton_(double th, double u, double v, int what)
{
    double lu, lv, A, B, L;
    if (what == SL_COP_LOGC) {   /* Rechenfolge wie .cop_ll */
        double r = sl_log1p(th) - (1 + th) * (sl_log(u) + sl_log(v)) - (2 + 1 / th) * sl_log(sl_r_pow1(u, -th) + sl_r_pow1(v, -th) - 1);
        if (isfinite(r)) return r;
        /* seit 1.6.6: nicht endlich (u^-th läuft über) – ganz im Logarithmus mit L wie oben;
         * bitgleich, wo die Formel von .cop_ll endlich ist */
        lu = sl_log(u); lv = sl_log(v);
        return sl_log1p(th) - (1 + th) * (lu + lv) - (2 + 1 / th) * clayton_L_(-th * lu, -th * lv);
    }
    lu = sl_log(u); lv = sl_log(v); A = -th * lu; B = -th * lv;
    L = clayton_L_(A, B);
    if (what == SL_COP_H1) return sl_exp((-th - 1) * lv - (1 + 1 / th) * L);
    if (what == SL_COP_H2) return sl_exp((-th - 1) * lu - (1 + 1 / th) * L);
    return sl_exp(-L / th);
}

/* u mit h1(u | v) = p */
static double hinv_clayton_(double th, double p, double v)
{
    double B = -th * sl_log(v), c = -(th / (th + 1)) * sl_log(p);
    return sl_exp(-log1pexp_(B + sl_log(sl_expm1(c))) / th);
}

static double pt_frank_(double th, double u, double v, int what)
{
    double D;
    if (fabs(th) < COP_FRANK_NULL)
        return what == SL_COP_LOGC ? 0.0 : what == SL_COP_H1 ? u : what == SL_COP_H2 ? v : u * v;
    if (what == SL_COP_LOGC) {   /* wie .cop_ll seit 1.6.5 */
        double e1 = -sl_expm1(-th);
        D = sl_exp(-th * u) * (-sl_expm1(-th * v)) + sl_exp(-th * v) * (-sl_expm1(-th * (1 - v)));
        return sl_log(th * e1) - th * (u + v) - 2 * sl_log(fabs(D));
    }
    if (what == SL_COP_H1) {
        D = sl_exp(-th * u) * (-sl_expm1(-th * v)) + sl_exp(-th * v) * (-sl_expm1(-th * (1 - v)));
        return sl_exp(-th * v) * (-sl_expm1(-th * u)) / D;
    }
    if (what == SL_COP_H2) {
        D = sl_exp(-th * v) * (-sl_expm1(-th * u)) + sl_exp(-th * u) * (-sl_expm1(-th * (1 - u)));
        return sl_exp(-th * u) * (-sl_expm1(-th * v)) / D;
    }
    {
        /* seit 1.6.6: ist 1 + w nahe 0 (w <= -1/2, nur th > 0), C = -(log D - log(1 - e^-th)) / th mit
         * dem Nenner D = (1 - e^-th) - (1 - e^-th u)(1 - e^-th v) ohne Auslöschung (wie die Dichte); bis dahin löschte
         * 1 + w aus (th = 60: C(0,7; 0,7) = Inf) */
        const double w = sl_expm1(-th * u) * sl_expm1(-th * v) / sl_expm1(-th);
        if (w > -0.5) return -sl_log1p(w) / th;
        D = sl_exp(-th * u) * (-sl_expm1(-th * v)) + sl_exp(-th * v) * (-sl_expm1(-th * (1 - v)));
        return -(sl_log(D) - sl_log(-sl_expm1(-th))) / th;
    }
}

static double hinv_frank_(double th, double p, double v)
{
    double w, a, lp;
    if (fabs(th) < COP_FRANK_NULL) return p;
    w = p * sl_expm1(-th) / (sl_exp(-th * v) * (1 - p) + p);
    /* seit 1.7.1: ist 1 + w < COP_FRANK_LOG (nur th > 0, ab th = 6,9 möglich), u = -(log(e^a + p e^-th) -
     * log(e^a + p)) / th mit a = -th v + log(1 - p) über logaddexp ohne Auslöschung; bis 1.7.0 löschte 1 + w aus
     * (Fehler 2e-3 bei th = 34, 0,38 bei th = 60, Ziehungen auf der Schranke 1 - 1e-10). Oberhalb der Schwelle bleibt
     * log1p(w) (relativ <= 3e-14; die Form im Logarithmus wäre bei 1 + w nahe 1 ungenau). */
    if (!(1 + w < COP_FRANK_LOG) || !(p > 0 && p < 1)) return -sl_log1p(w) / th;
    a = -th * v + sl_log1p(-p); lp = sl_log(p);
    return -(logaddexp_(a, lp - th) - logaddexp_(a, lp)) / th;
}

static double tawn_lc_(double th, double p1, double p2, double lp1, double lp2, double x, double y, double lx, double ly);

static double pt_gumbel_logc_(double th, double u, double v)   /* wie .cop_ll */
{
    double a = -sl_log(u), b = -sl_log(v), A = sl_r_pow1(a, th) + sl_r_pow1(b, th), A1 = sl_r_pow1(A, 1 / th), r;
    r = -A1 + a + b + (th - 1) * (sl_log(a) + sl_log(b)) + (2 / th - 2) * sl_log(A) + sl_log1p((th - 1) / A1);
    if (isfinite(r)) return r;
    /* seit 1.6.6: nicht endlich (a^th unter- oder überläuft) – ganz im Logarithmus als Tawn mit
     * psi1 = psi2 = 1; bitgleich, wo die Formel von .cop_ll endlich ist */
    return tawn_lc_(th, 1.0, 1.0, 0.0, 0.0, a, b, sl_log(a), sl_log(b));
}

/* Log-Dichten von Joe, Galambos und Tawn aus den von den Parametern unabhängigen Größen (l1u = log1p(-u), l1v; bzw.
 * x = -log u, y = -log v, lx = log x, ly = log y); die Anpassung rechnet diese einmal je Punkt vorab (gleiche Bits wie
 * die Auswertung über pt_*) */
static double joe_lc_(double th, double l1u, double l1v)
{
    double la = th * l1u, lb = th * l1v, hi = max_(la, lb), lo = min_(la, lb), ls;
    ls = hi + sl_log1p(sl_exp(lo - hi) * (-sl_expm1(hi)));
    return (1 / th - 2) * ls + (th - 1) * (l1u + l1v) + sl_log(th - 1 + sl_exp(ls));
}

static double gal_lc_(double d, double lx, double ly)   /* ganz im Logarithmus (sonst bei d = 60 an den Ecken log 0) */
{
    double lm = min_(lx, ly), lM = max_(lx, ly), lg = lm - sl_log1p(sl_exp(d * (lm - lM))) / d, e = (d + 1) / d;
    return sl_exp(lg) + logaddexp_(log_omg_(e, d * (lx - ly)) + log_omg_(e, d * (ly - lx)),
                                sl_log(d + 1) + (2 * d + 1) * lg - (d + 1) * (lx + ly));
}

/* lp1 = log p1, lp2 = log p2; th > 1, p1, p2 > 0 */
static double tawn_lc_(double th, double p1, double p2, double lp1, double lp2, double x, double y, double lx, double ly)
{
    double la = lp1 + lx, lb = lp2 + ly, M = max_(la, lb), lG, lgx, lgy;
    lG = M + sl_log1p(sl_exp(th * (min_(la, lb) - M))) / th;
    lgx = lp1 + (th - 1) * (la - lG); lgy = lp2 + (th - 1) * (lb - lG);
    /* ganz im Logarithmus: l_x l_y + (th - 1) G_x G_y / G */
    return p1 * x + p2 * y - sl_exp(lG) +
           logaddexp_((p1 == 1 ? lgx : sl_log(1 - p1 + sl_exp(lgx))) + (p2 == 1 ? lgy : sl_log(1 - p2 + sl_exp(lgy))),
                      sl_log(th - 1) + lgx + lgy - lG);
}

static double pt_joe_(double th, double u, double v, int what)
{
    double l1u = sl_log1p(-u), l1v = sl_log1p(-v), la, lb, hi, lo, ls;
    if (what == SL_COP_LOGC) return joe_lc_(th, l1u, l1v);
    la = th * l1u; lb = th * l1v; hi = max_(la, lb); lo = min_(la, lb);
    ls = hi + sl_log1p(sl_exp(lo - hi) * (-sl_expm1(hi)));
    switch (what) {
    case SL_COP_H1: return sl_exp((1 / th - 1) * ls + (th - 1) * l1v) * (-sl_expm1(la));
    case SL_COP_H2: return sl_exp((1 / th - 1) * ls + (th - 1) * l1u) * (-sl_expm1(lb));
    default:
        /* seit 1.6.6: für kleine u, v ist s = 1 - (1 - a)(1 - b) nahe 1; log s = log1p(-expm1(l_a)
         * expm1(l_b)) ohne Auslöschung (bis dahin relativ bis 6e-7 bei u = v = 1e-10) */
        if (sl_expm1(la) * sl_expm1(lb) < 0.5) ls = sl_log1p(-(sl_expm1(la) * sl_expm1(lb)));
        return -sl_expm1(ls / th);
    }
}

static double pt_galambos_(double d, double u, double v, int what)
{
    double x = -sl_log(u), y = -sl_log(v), lx = sl_log(x), ly = sl_log(y), lm = min_(lx, ly), lM = max_(lx, ly), g, e;
    if (what == SL_COP_LOGC) return gal_lc_(d, lx, ly);
    g = sl_exp(lm - sl_log1p(sl_exp(d * (lm - lM))) / d);
    e = (d + 1) / d;
    switch (what) {
    case SL_COP_H1: return sl_exp(-x + g) * (-sl_expm1(-e * log1pexp_(d * (ly - lx))));
    case SL_COP_H2: return sl_exp(-y + g) * (-sl_expm1(-e * log1pexp_(d * (lx - ly))));
    default: return sl_exp(-x - y + g);
    }
}

static double pt_tawn_(double th, double p1, double p2, double u, double v, int what)
{
    double x, y, la, lb, M, lG, G, Gx, Gy, E;
    if (th == 1 || p1 == 0 || p2 == 0)
        return what == SL_COP_LOGC ? 0.0 : what == SL_COP_H1 ? u : what == SL_COP_H2 ? v : u * v;
    x = -sl_log(u); y = -sl_log(v);
    if (what == SL_COP_LOGC) return tawn_lc_(th, p1, p2, sl_log(p1), sl_log(p2), x, y, sl_log(x), sl_log(y));
    la = sl_log(p1) + sl_log(x); lb = sl_log(p2) + sl_log(y);
    M = max_(la, lb);
    lG = M + sl_log1p(sl_exp(th * (min_(la, lb) - M))) / th;
    G = sl_exp(lG);
    Gx = sl_exp(sl_log(p1) + (th - 1) * (la - lG)); Gy = sl_exp(sl_log(p2) + (th - 1) * (lb - lG));
    E = p1 * x + p2 * y - G;
    switch (what) {
    case SL_COP_H1: return sl_exp(-x + E) * (1 - p2 + Gy);
    case SL_COP_H2: return sl_exp(-y + E) * (1 - p1 + Gx);
    default: return sl_exp(-x - y + E);
    }
}

/* ungedrehte Familie außer Gauß/t */
static double pt_eval_(int fam, const double *par, double u, double v, int what)
{
    switch (fam) {
    case SL_COP_INDEP: return what == SL_COP_LOGC ? 0.0 : what == SL_COP_H1 ? u : what == SL_COP_H2 ? v : u * v;
    case SL_COP_CLAYTON: return pt_clayton_(par[0], u, v, what);
    case SL_COP_GUMBEL:
        return what == SL_COP_LOGC ? pt_gumbel_logc_(par[0], u, v) : pt_tawn_(par[0], 1.0, 1.0, u, v, what);
    case SL_COP_FRANK: return pt_frank_(par[0], u, v, what);
    case SL_COP_JOE: return pt_joe_(par[0], u, v, what);
    case SL_COP_GALAMBOS: return pt_galambos_(par[0], u, v, what);
    case SL_COP_TAWN1: return pt_tawn_(par[0], par[1], 1.0, u, v, what);
    default: return pt_tawn_(par[0], 1.0, par[1], u, v, what);   /* SL_COP_TAWN2 */
    }
}

/* numerische Umkehrung: which 1 löst h1(x | c) = p nach x, which 2 h2(x | c) = p */
typedef struct { int fam, which; const double *par; double c, p; } hinv_t;

static double hinv_f_(double x, void *info)
{
    hinv_t *H = (hinv_t *) info;
    double z = clamp_(x);
    return (H->which == 1 ? pt_eval_(H->fam, H->par, z, H->c, SL_COP_H1) : pt_eval_(H->fam, H->par, H->c, z, SL_COP_H2)) - H->p;
}

static double hinv_num_(int fam, const double *par, int which, double p, double c, int *flag)
{
    hinv_t H;
    int it = 0;
    double r;
    if (isnan(p) || isnan(c)) return p + c;
    if (p <= 0) return 0.0;
    if (p >= 1) return 1.0;
    H.fam = fam; H.which = which; H.par = par; H.c = c; H.p = p;
    r = sl_r_zeroin2(hinv_f_, &H, 0.0, 1.0, -p, 1 - p, 1e-15, 100, &it);
    if (it < 0) *flag = 1;
    return r;
}

/* ungedrehte Umkehrung (außer Gauß/t): which 1 = u zu h1 = p bei v = c; 2 = v zu h2 = p bei u = c */
static double hinv0_(int fam, const double *par, int which, double p, double c, int *flag)
{
    switch (fam) {
    case SL_COP_INDEP: return p;
    case SL_COP_CLAYTON: return hinv_clayton_(par[0], p, c);   /* austauschbar: h2(v | u) = h1(v | u) */
    case SL_COP_FRANK: return hinv_frank_(par[0], p, c);
    default: return hinv_num_(fam, par, which, p, c, flag);
    }
}

/* gedrehte Auswertung eines Punkts (außer Gauß/t); u, v schon begrenzt */
static double pt_rot_(int fam, int rot, const double *par, double u, double v, int what, int *flag)
{
    const int fu = rot == 90 || rot == 180, fv = rot == 180 || rot == 270;
    double uu = fu ? 1 - u : u, vv = fv ? 1 - v : v, r;
    fam = tawn_dreh_(fam, rot);
    switch (what) {
    case SL_COP_LOGC: return pt_eval_(fam, par, uu, vv, SL_COP_LOGC);
    case SL_COP_H1: r = pt_eval_(fam, par, uu, vv, SL_COP_H1); return fu ? 1 - r : r;
    case SL_COP_H2: r = pt_eval_(fam, par, uu, vv, SL_COP_H2); return fv ? 1 - r : r;
    case SL_COP_CDF:
        r = pt_eval_(fam, par, uu, vv, SL_COP_CDF);
        return rot == 0 ? r : rot == 90 ? v - r : rot == 180 ? u + v - 1 + r : u - r;
    case SL_COP_HINV1:   /* u enthält p, v die Bedingung */
        r = hinv0_(fam, par, 1, fu ? 1 - u : u, vv, flag);
        return clamp_(fu ? 1 - r : r);
    default:             /* SL_COP_HINV2: v enthält p, u die Bedingung */
        r = hinv0_(fam, par, 2, fv ? 1 - v : v, uu, flag);
        return clamp_(fv ? 1 - r : r);
    }
}

/* ── elementweise auf mehreren Threads (außer Gauß/t) ── */

typedef struct {
    int fam, rot, what;
    const double *par, *u, *v;
    double *out;
    int flag[64];
} pe_t;

static void pe_range_(void *arg, int64_t lo, int64_t hi, int part)
{
    pe_t *P = (pe_t *) arg;
    int64_t i;
    int fl = 0;
    for (i = lo; i < hi; i++) {
        /* p der Umkehrung bleibt unbegrenzt */
        double u = P->what == SL_COP_HINV1 ? P->u[i] : clamp_(P->u[i]);
        double v = P->what == SL_COP_HINV2 ? P->v[i] : clamp_(P->v[i]);
        double r = pt_rot_(P->fam, P->rot, P->par, u, v, P->what, &fl);
        /* seit 1.6.6: h auf [0, 1] (Rundung lag bis 1 + 9e-13 bzw. -2e-13 daneben) */
        if (P->what == SL_COP_H1 || P->what == SL_COP_H2) r = r < 0 ? 0.0 : (r > 1 ? 1.0 : r);
        P->out[i] = r;
    }
    P->flag[part & 63] |= fl;
}

static int pe_run_(int fam, int rot, const double *par, int64_t n, const double *u, const double *v, int what,
                   int nthreads, double *out, int *flag)
{
    pe_t P;
    int nt, i;
    memset(&P, 0, sizeof P);
    P.fam = fam; P.rot = rot; P.what = what; P.par = par; P.u = u; P.v = v; P.out = out;
    nt = sl_par_threads(nthreads, n, (what == SL_COP_HINV1 || what == SL_COP_HINV2) ? 256 : 2048);
    if (nt > 64) nt = 64;
    sl_par_run(nt, n, pe_range_, &P);
    for (i = 0; i < 64; i++) *flag |= P.flag[i];
    return SL_OK;
}

/* ── Gauß und t (vektoriell über sl_qnorm/sl_qt) ── */

static double t_c0_(sl_ctx *cx, double nu)   /* wie .cop_t_c0 bis 1.6.6 und slc_abh_tcop.cpp */
{
    double a, ia2, x[3], y[3];
    if (nu <= COP_NU_DIREKT) {
        x[0] = (nu + 2) / 2; x[1] = nu / 2; x[2] = (nu + 1) / 2;
        sl_lgamma(cx, 3, x, y);
        return y[0] + y[1] - 2 * y[2];
    }
    a = nu / 2; ia2 = 1 / (a * a);
    return ((((31.0 / 9216 * ia2 - 17.0 / 7168) * ia2 + 1.0 / 320) * ia2 - 1.0 / 96) * ia2 + 1.0 / 4) / a;
}

static int ell_eval_(sl_ctx *cx, int fam, const double *par, int64_t n, const double *u, const double *v, int what,
                     int nthreads, double *out, int *flag)
{
    const int t = fam == SL_COP_T;
    const double r = par[0], nu = t ? par[1] : 0.0;
    double *w, *a, *b, *q;
    int64_t i;
    int st = SL_OK, nw0 = cx->n_warn;
    if (what == SL_COP_CDF) return sl_fail(cx, SL_EARG, "cop_eval: Verteilung der Gauss- und t-Copula nicht verfuegbar");
    w = (double *) malloc(sizeof(double) * (size_t) (4 * n + 1));
    if (!w) return sl_fail(cx, SL_ENOMEM, "cop_eval: kein Speicher");
    a = w; b = w + n; q = w + 2 * n;
    /* a = Quantil der ersten, b der zweiten Koordinate (bei der Umkehrung: p bleibt unbegrenzt) */
    for (i = 0; i < n; i++) { a[i] = what == SL_COP_HINV1 ? u[i] : clamp_(u[i]); b[i] = what == SL_COP_HINV2 ? v[i] : clamp_(v[i]); }
    if (what == SL_COP_HINV1 || what == SL_COP_HINV2) {
        /* p -> Quantil mit nu + 1 (t) bzw. Phi^-1; Bedingung -> Quantil mit nu */
        double *pp = what == SL_COP_HINV1 ? a : b, *cc = what == SL_COP_HINV1 ? b : a;
        if (t) {
            st = sl_qt_mt(cx, n, pp, nu + 1, 1, q, nthreads);
            if (st == SL_OK) st = sl_qt_mt(cx, n, cc, nu, 1, q + n, nthreads);
        } else {
            st = sl_qnorm(cx, n, pp, 0.0, 1.0, 1, q);
            if (st == SL_OK) st = sl_qnorm(cx, n, cc, 0.0, 1.0, 1, q + n);
        }
        if (st == SL_OK) {
            const double s1 = sqrt((1 - r) * (1 + r));
            for (i = 0; i < n; i++) {
                double c = q[n + i], s = t ? sqrt((nu + c * c) * ((1 - r) * (1 + r)) / (nu + 1)) : s1;
                q[i] = q[i] * s + r * c;
            }
            st = t ? sl_pt_mt(cx, n, q, nu, 1, out, nthreads) : sl_pnorm(cx, n, q, 0.0, 1.0, 1, out);
        }
        if (st == SL_OK) for (i = 0; i < n; i++) out[i] = clamp_(out[i]);
    } else {
        if (t) {
            st = sl_qt_mt(cx, n, a, nu, 1, q, nthreads);
            if (st == SL_OK) st = sl_qt_mt(cx, n, b, nu, 1, q + n, nthreads);
        } else {
            st = sl_qnorm(cx, n, a, 0.0, 1.0, 1, q);
            if (st == SL_OK) st = sl_qnorm(cx, n, b, 0.0, 1.0, 1, q + n);
        }
        if (st == SL_OK && what == SL_COP_LOGC) {
            const double *x = q, *y = q + n, tr = 2 * r;
            if (!t) {
                const double r2 = r * r, A = -0.5 * sl_log1mr2(r), D = 2 * ((1 - r) * (1 + r));
                for (i = 0; i < n; i++) out[i] = A - (r2 * (x[i] * x[i] + y[i] * y[i]) - tr * x[i] * y[i]) / D;
            } else {
                const double A = t_c0_(cx, nu) - 0.5 * sl_log1mr2(r), E = (nu + 2) / 2, D = nu * ((1 - r) * (1 + r)),
                             h = (nu + 1) / 2;
                for (i = 0; i < n; i++) {
                    double x2 = x[i] * x[i], y2 = y[i] * y[i];
                    out[i] = A - E * sl_log1p((x2 - tr * x[i] * y[i] + y2) / D) + h * (sl_log1p(x2 / nu) + sl_log1p(y2 / nu));
                }
            }
        } else if (st == SL_OK) {
            /* H1: Argument (x - r y)/s bei Bedingung y; H2 vertauscht */
            const double *x = what == SL_COP_H1 ? q : q + n, *y = what == SL_COP_H1 ? q + n : q;
            const double s1 = sqrt((1 - r) * (1 + r));
            for (i = 0; i < n; i++) {
                double s = t ? sqrt((nu + y[i] * y[i]) * ((1 - r) * (1 + r)) / (nu + 1)) : s1;
                a[i] = (x[i] - r * y[i]) / s;
            }
            st = t ? sl_pt_mt(cx, n, a, nu + 1, 1, out, nthreads) : sl_pnorm(cx, n, a, 0.0, 1.0, 1, out);
        }
    }
    free(w);
    if (cx->n_warn > nw0) *flag = 1;
    return st;
}

int sl_cop_eval(sl_ctx *cx, int fam, int rot, int64_t n_par, const double *par, int64_t n, const double *u, int64_t n_v,
                const double *v, int what, int nthreads, double *out, int *flag)
{
    *flag = 0;
    if (pruef_par_(cx, "sl_cop_eval", n_par, par, npar_soll_(fam)) != SL_OK ||
        slc_pruef_len(cx, "sl_cop_eval", "v", n_v, n) != SL_OK)
        return cx->status;
    return slc_cop_eval_innen(cx, fam, rot, par, n, u, v, what, nthreads, out, flag);
}

int slc_cop_eval_innen(sl_ctx *cx, int fam, int rot, const double *par, int64_t n, const double *u, const double *v,
                       int what, int nthreads, double *out, int *flag)
{
    *flag = 0;
    if (!slc_cop_valid(fam, rot, par))
        return sl_fail(cx, SL_EARG, "cop_eval: Familie, Rotation oder Parameter ungueltig");
    if (what < SL_COP_LOGC || what > SL_COP_CDF) return sl_fail(cx, SL_EARG, "cop_eval: what ungueltig");
    if (n < 1) return SL_OK;
    if (fam == SL_COP_GAUSS || fam == SL_COP_T) return ell_eval_(cx, fam, par, n, u, v, what, nthreads, out, flag);
    return pe_run_(fam, rot, par, n, u, v, what, nthreads, out, flag);
}

int sl_cop_loglik(sl_ctx *cx, int fam, int rot, int64_t n_par, const double *par, int64_t n, const double *u,
                  int64_t n_v, const double *v, int nthreads, double *ll)
{
    double *t, s;
    int st, flag;
    *ll = 0.0;
    if (pruef_par_(cx, "sl_cop_loglik", n_par, par, npar_soll_(fam)) != SL_OK ||
        slc_pruef_len(cx, "sl_cop_loglik", "v", n_v, n) != SL_OK)
        return cx->status;
    if (sl_cop_npar(fam) < 0 || !(rot == 0 || rot == 90 || rot == 180 || rot == 270) || (rot != 0 && radial_(fam)))
        return sl_fail(cx, SL_EARG, "cop_loglik: Familie oder Rotation ungueltig");
    /* seit 1.7.0: Parameter außerhalb des Bereichs wie eine nicht endliche Summe (.cop_ll bis 1.6.6: z. B. rho = 1) */
    if (!slc_cop_valid(fam, rot, par)) { *ll = -1e10; return SL_OK; }
    if (fam == SL_COP_INDEP || (fam == SL_COP_FRANK && fabs(par[0]) < COP_FRANK_NULL) || n < 1) return SL_OK;
    t = (double *) malloc(sizeof(double) * (size_t) n);
    if (!t) return sl_fail(cx, SL_ENOMEM, "cop_loglik: kein Speicher");
    st = slc_cop_eval_innen(cx, fam, rot, par, n, u, v, SL_COP_LOGC, nthreads, t, &flag);
    if (st == SL_OK) { s = sl_r_sum(n, t, 0); *ll = isfinite(s) ? s : -1e10; }
    free(t);
    return st;
}

/* ── Quadratur (adaptive Gauß-Legendre, 20 Knoten) ── */

#define GL_M 20
typedef double (*qfn_)(double t, void *d);

static void gl_nodes_(double *x, double *w)
{
    int i, k, j;
    for (i = 0; i < GL_M / 2; i++) {
        double z = sl_cos(PI_ * (i + 0.75) / (GL_M + 0.5)), p0, p1, p2, dp = 1;
        for (k = 0; k < GL_IT_MAX; k++) {
            double z0 = z;
            p0 = 1; p1 = z;
            for (j = 2; j <= GL_M; j++) { p2 = ((2 * j - 1) * z * p1 - (j - 1) * p0) / j; p0 = p1; p1 = p2; }
            dp = GL_M * (z * p1 - p0) / (z * z - 1);
            z = z0 - p1 / dp;
            if (fabs(z - z0) <= GL_TOL) break;
        }
        /* Gewicht mit dem letzten Newton-Punkt */
        p0 = 1; p1 = z;
        for (j = 2; j <= GL_M; j++) { p2 = ((2 * j - 1) * z * p1 - (j - 1) * p0) / j; p0 = p1; p1 = p2; }
        dp = GL_M * (z * p1 - p0) / (z * z - 1);
        x[i] = -z; x[GL_M - 1 - i] = z;
        w[i] = w[GL_M - 1 - i] = 2 / ((1 - z * z) * dp * dp);
    }
}

typedef struct { qfn_ f; void *d; const double *x, *w; double tol; int nev; } cquad_t;

static double gl_(cquad_t *Q, double a, double b)
{
    double c = 0.5 * (a + b), h = 0.5 * (b - a); slc_sum s = 0.0;
    int i;
    for (i = 0; i < GL_M; i++) s += Q->w[i] * Q->f(c + h * Q->x[i], Q->d);
    Q->nev += GL_M;
    return s * h;
}

static double quad_rec_(cquad_t *Q, double a, double b, double I, int depth)
{
    double c = 0.5 * (a + b), L = gl_(Q, a, c), R = gl_(Q, c, b);
    if (depth >= QUAD_TIEFE_MAX || fabs(L + R - I) <= Q->tol || Q->nev > QUAD_NEV_MAX) return L + R;
    return quad_rec_(Q, a, c, L, depth + 1) + quad_rec_(Q, c, b, R, depth + 1);
}

/* Integral von f über [a, b]: grobe Schätzung aus 8 Teilen, danach adaptive Halbierung mit tol = 1e-15 |Schätzung| */
static double quad_(qfn_ f, void *d, double a, double b)
{
    double x[GL_M], w[GL_M], I[8], h = (b - a) / 8; slc_sum s = 0.0;
    cquad_t Q;
    int i;
    gl_nodes_(x, w);
    Q.f = f; Q.d = d; Q.x = x; Q.w = w; Q.tol = 0; Q.nev = 0;
    for (i = 0; i < 8; i++) { I[i] = gl_(&Q, a + i * h, i == 7 ? b : a + (i + 1) * h); s += I[i]; }
    Q.tol = 1e-15 * fabs(s) + 1e-300;
    s = 0;
    for (i = 0; i < 8; i++) s += quad_rec_(&Q, a + i * h, i == 7 ? b : a + (i + 1) * h, I[i], 0);
    return s;
}

static double q_joe_(double t, void *d)   /* phi(t)/phi'(t), phi = -log(1 - (1 - t)^th) */
{
    double th = *(const double *) d, lw = th * sl_log1p(-t), w = sl_exp(lw), omw = -sl_expm1(lw);
    double r = w < COP_JOE_REIHE ? -1 - 0.5 * w : sl_log1p(-w) / w;
    return r * omw * (1 - t) / th;
}

static double q_debye_(double t, void *d) { (void) d; return t == 0 ? 1.0 : t / sl_expm1(t); }

/* t(1 - t) A''(t) / A(t) der Galambos-Copula */
static double q_galambos_(double t, void *dp)
{
    double d = *(const double *) dp, lt = sl_log(t), ls = sl_log1p(-t), lm = min_(lt, ls), lM = max_(lt, ls), lg;
    lg = lm - sl_log1p(sl_exp(d * (lm - lM))) / d;
    return sl_exp(sl_log(d + 1) + (2 * d + 1) * lg - (d + 1) * (lt + ls)) / (1 - sl_exp(lg));
}

typedef struct { double th, p1, p2; } tawn_q;

static double q_tawn_(double t, void *dp)
{
    const tawn_q *T = (const tawn_q *) dp;
    double lt = sl_log(t), ls = sl_log1p(-t), la = sl_log(T->p1) + ls, lb = sl_log(T->p2) + lt, M = max_(la, lb), lB, A;
    lB = M + sl_log1p(sl_exp(T->th * (min_(la, lb) - M))) / T->th;
    A = (1 - T->p1) * (1 - t) + (1 - T->p2) * t + sl_exp(lB);
    return sl_exp(sl_log(T->th - 1) + T->th * (sl_log(T->p1) + sl_log(T->p2)) + (T->th - 1) * (lt + ls) + (1 - 2 * T->th) * lB) / A;
}

static double tau0_(int fam, const double *par)   /* ungedreht */
{
    double th;
    switch (fam) {
    case SL_COP_INDEP: return 0.0;
    case SL_COP_GAUSS: case SL_COP_T: return 2 / PI_ * sl_asin(par[0]);
    case SL_COP_CLAYTON: return par[0] / (par[0] + 2);
    case SL_COP_GUMBEL: return 1 - 1 / par[0];
    case SL_COP_FRANK: {
        double a;
        th = par[0]; a = fabs(th);
        if (a < COP_TAU_NULL) return 0.0;
        if (a < COP_TAU_REIHE) { double t2 = th * th; return th * (1.0 / 9 - t2 * (1.0 / 900 - t2 / 52920)); }
        {
            double D1 = quad_(q_debye_, NULL, 0.0, a) / a, tp = 1 - 4 / a + 4 * D1 / a;
            return th < 0 ? -tp : tp;
        }
    }
    case SL_COP_JOE:
        th = par[0];
        if (th == 1) return 0.0;
        return 1 + 4 * quad_(q_joe_, &th, 0.0, 1.0);
    case SL_COP_GALAMBOS:
        th = par[0];
        return quad_(q_galambos_, &th, 0.0, 0.5) + quad_(q_galambos_, &th, 0.5, 1.0);
    default: {
        tawn_q T;
        double ts;
        T.th = par[0];
        T.p1 = fam == SL_COP_TAWN1 ? par[1] : 1.0;
        T.p2 = fam == SL_COP_TAWN1 ? 1.0 : par[1];
        if (T.th == 1 || T.p1 == 0 || T.p2 == 0) return 0.0;
        ts = T.p1 / (T.p1 + T.p2);
        return quad_(q_tawn_, &T, 0.0, ts) + quad_(q_tawn_, &T, ts, 1.0);
    }
    }
}

int sl_cop_tau(sl_ctx *cx, int fam, int rot, int64_t n_par, const double *par, double *tau)
{
    double t;
    if (pruef_par_(cx, "sl_cop_tau", n_par, par, npar_soll_(fam)) != SL_OK) return cx->status;
    if (!slc_cop_valid(fam, rot, par))
        return sl_fail(cx, SL_EARG, "cop_tau: Familie, Rotation oder Parameter ungueltig");
    t = tau0_(tawn_dreh_(fam, rot), par);
    *tau = (rot == 90 || rot == 270) ? -t : t;
    return SL_OK;
}

typedef struct { int fam; double par[2], target; } tp_t;

static double tp_f_(double x, void *info)
{
    tp_t *T = (tp_t *) info;
    double p[2];
    p[0] = x; p[1] = T->par[1];
    return tau0_(T->fam, p) - T->target;
}

int sl_cop_tau_par(sl_ctx *cx, int fam, int rot, double tau, int64_t n_par, const double *par, double *par1)
{
    double t = (rot == 90 || rot == 270) ? -tau : tau, lo, hi, flo, fhi;
    tp_t T;
    int it = 0;
    *par1 = NAN;
    /* gelesen wird nur psi = par[1] bei Tawn */
    if (pruef_par_(cx, "sl_cop_tau_par", n_par, par, (fam == SL_COP_TAWN1 || fam == SL_COP_TAWN2) ? 2 : 0) != SL_OK)
        return cx->status;
    if (sl_cop_npar(fam) < 1 || !(rot == 0 || rot == 90 || rot == 180 || rot == 270) || (rot != 0 && radial_(fam)))
        return sl_fail(cx, SL_EARG, "cop_tau_par: Familie oder Rotation ungueltig");
    if (!(t > -1 && t < 1)) return sl_fail(cx, SL_EARG, "cop_tau_par: tau ausserhalb (-1, 1)");
    switch (fam) {
    case SL_COP_GAUSS: case SL_COP_T: *par1 = sl_sin(PI_ * t / 2); return SL_OK;
    case SL_COP_CLAYTON:
        if (!(t > 0)) return sl_fail(cx, SL_EARG, "cop_tau_par: tau ausserhalb des Bereichs der Familie");
        *par1 = 2 * t / (1 - t); return SL_OK;
    case SL_COP_GUMBEL:
        if (!(t >= 0)) return sl_fail(cx, SL_EARG, "cop_tau_par: tau ausserhalb des Bereichs der Familie");
        *par1 = 1 / (1 - t); return SL_OK;
    case SL_COP_FRANK: lo = -700; hi = 700; if (t == 0) { *par1 = 0.0; return SL_OK; } break;
    case SL_COP_GALAMBOS: lo = 1e-4; hi = 200; break;
    default: lo = 1; hi = 200; break;   /* Joe, Tawn */
    }
    if ((fam == SL_COP_TAWN1 || fam == SL_COP_TAWN2) && !(par && par[1] >= 0 && par[1] <= 1))
        return sl_fail(cx, SL_EARG, "cop_tau_par: psi ungueltig");
    T.fam = tawn_dreh_(fam, rot); T.par[0] = 0; T.par[1] = (fam == SL_COP_TAWN1 || fam == SL_COP_TAWN2) ? par[1] : 0; T.target = t;
    flo = tp_f_(lo, &T); fhi = tp_f_(hi, &T);
    if (flo == 0) { *par1 = lo; return SL_OK; }
    if (!(flo < 0 && fhi > 0)) return sl_fail(cx, SL_EARG, "cop_tau_par: tau ausserhalb des Bereichs der Familie");
    *par1 = sl_r_zeroin2(tp_f_, &T, lo, hi, flo, fhi, 1e-13, 200, &it);
    return SL_OK;
}

int sl_cop_tail(sl_ctx *cx, int fam, int rot, int64_t n_par, const double *par, int64_t cap_lam, double *lam)
{
    double lo = 0, up = 0, p1, p2;
    if (pruef_par_(cx, "sl_cop_tail", n_par, par, npar_soll_(fam)) != SL_OK ||
        slc_pruef_cap(cx, "sl_cop_tail", "lam", cap_lam, 2) != SL_OK)
        return cx->status;
    if (!slc_cop_valid(fam, rot, par))
        return sl_fail(cx, SL_EARG, "cop_tail: Familie, Rotation oder Parameter ungueltig");
    switch (fam) {
    case SL_COP_T: {
        double q = -sqrt((par[1] + 1) * (1 - par[0]) / (1 + par[0])), r;
        int st = sl_pt(cx, 1, &q, par[1] + 1, 1, &r);
        if (st != SL_OK) return st;
        lo = up = 2 * r;
        break;
    }
    case SL_COP_CLAYTON: lo = sl_r_pow1(2.0, -1 / par[0]); break;
    case SL_COP_GUMBEL: case SL_COP_JOE: up = 2 - sl_r_pow1(2.0, 1 / par[0]); break;
    case SL_COP_GALAMBOS: up = sl_r_pow1(2.0, -1 / par[0]); break;
    case SL_COP_TAWN1: case SL_COP_TAWN2:
        p1 = fam == SL_COP_TAWN1 ? par[1] : 1.0; p2 = fam == SL_COP_TAWN1 ? 1.0 : par[1];
        up = p1 + p2 - sl_r_pow1(sl_r_pow1(p1, par[0]) + sl_r_pow1(p2, par[0]), 1 / par[0]);
        break;
    default: break;
    }
    if (rot == 180) { double z = lo; lo = up; up = z; }
    if (rot == 90 || rot == 270) lo = up = 0.0;
    lam[0] = lo; lam[1] = up;
    return SL_OK;
}

void sl_cop_indep_test(int64_t n, double tau, double *stat, double *pval)
{
    double nn = (double) n, T = sqrt(9 * nn * (nn - 1) / (2 * (2 * nn + 5))) * fabs(tau);
    *stat = T;
    *pval = 2 * sl_pnorm1(T, 0);
}

/* ── Anpassung ── */

/* stats::optimize wie in slc_abh_tcop.cpp: f über fcn1 (nicht endlich -> DBL_MAX), danach der Wert am Ergebnis (gemerkt) */
#define FCN1_MEMO 256
typedef struct {
    double (*f)(double, void *);
    void *data;
    int nm;
    double mx[FCN1_MEMO], mf[FCN1_MEMO];
} fcn1_data;

static double fcn1_(double x, void *p)
{
    fcn1_data *F = (fcn1_data *) p;
    double v = F->f(x, F->data);
    if (F->nm < FCN1_MEMO) { F->mx[F->nm] = x; F->mf[F->nm] = v; F->nm++; }
    if (!isfinite(v)) return DBL_MAX;
    return v;
}

static double optimize_(double (*f)(double, void *), void *data, double lo, double hi, double tol, double *obj)
{
    fcn1_data F;
    double x;
    int i;
    F.f = f; F.data = data; F.nm = 0;
    x = sl_fmin(lo, hi, fcn1_, &F, tol);
    for (i = F.nm - 1; i >= 0; i--)
        if (memcmp(&F.mx[i], &x, sizeof x) == 0) { *obj = F.mf[i]; return x; }
    *obj = f(x, data);
    return x;
}

typedef struct {
    sl_ctx *cx;
    int fam, nthreads, st, tr;   /* tr: Umrechnung der Unbekannten (0 th, 1 tanh, 2 exp, 3 1 + exp) */
    int64_t n;
    const double *u, *v;         /* gedreht (copula_fit dreht vor der Dichte) */
    double *x, *y, *x2, *y2, *terms;   /* Gauß: x, y, x^2, y^2; Joe: x, y = log1p(-u), log1p(-v); EV: x, y, x2 = log x,
                                        * y2 = log y */
    double psi;                  /* Tawn: zweiter Parameter (im Optimierer gesetzt) */
} fit_t;

/* Log-Dichte aus den Vorabgrößen (Joe, Galambos, Tawn), elementweise auf mehreren Threads */
typedef struct { fit_t *F; const double *p; } pc_t;

static void pc_range_(void *arg, int64_t lo, int64_t hi, int part)
{
    pc_t *P = (pc_t *) arg;
    fit_t *F = P->F;
    const double th = P->p[0];
    int64_t i;
    (void) part;
    if (F->fam == SL_COP_JOE) {
        for (i = lo; i < hi; i++) F->terms[i] = joe_lc_(th, F->x[i], F->y[i]);
    } else if (F->fam == SL_COP_GALAMBOS) {
        for (i = lo; i < hi; i++) F->terms[i] = gal_lc_(th, F->x2[i], F->y2[i]);
    } else {
        const double p1 = F->fam == SL_COP_TAWN1 ? P->p[1] : 1.0, p2 = F->fam == SL_COP_TAWN1 ? 1.0 : P->p[1];
        if (th == 1 || p1 == 0 || p2 == 0) { for (i = lo; i < hi; i++) F->terms[i] = 0.0; return; }
        {
            const double lp1 = sl_log(p1), lp2 = sl_log(p2);
            for (i = lo; i < hi; i++) F->terms[i] = tawn_lc_(th, p1, p2, lp1, lp2, F->x[i], F->y[i], F->x2[i], F->y2[i]);
        }
    }
}

/* -loglik der ungedrehten Familie an p (wie -.cop_ll: Summe, nicht endlich -> -(-1e10)) */
static double nll_(fit_t *F, const double *p)
{
    int64_t i;
    double s;
    if (F->st != SL_OK) return 1e10;
    if (sl_interrupted(F->cx)) { F->st = SL_EINTR; return 1e10; }
    if (F->fam == SL_COP_GAUSS) {
        const double r = p[0], r2 = r * r, A = -0.5 * sl_log1mr2(r), D = 2 * ((1 - r) * (1 + r)), tr = 2 * r;
        for (i = 0; i < F->n; i++) F->terms[i] = A - (r2 * (F->x2[i] + F->y2[i]) - tr * F->x[i] * F->y[i]) / D;
    } else if (F->fam == SL_COP_FRANK && fabs(p[0]) < COP_FRANK_NULL) {
        return -0.0;   /* .cop_ll gibt 0 zurück, f = -0 */
    } else if (F->fam == SL_COP_JOE || F->fam == SL_COP_GALAMBOS || F->fam == SL_COP_TAWN1 || F->fam == SL_COP_TAWN2) {
        pc_t P;
        int nt;
        P.F = F; P.p = p;
        nt = sl_par_threads(F->nthreads, F->n, 1024);
        if (nt > 64) nt = 64;
        sl_par_run(nt, F->n, pc_range_, &P);
    } else {
        pe_t P;
        int nt;
        memset(&P, 0, sizeof P);
        P.fam = F->fam; P.rot = 0; P.what = SL_COP_LOGC; P.par = p; P.u = F->u; P.v = F->v; P.out = F->terms;
        nt = sl_par_threads(F->nthreads, F->n, 2048);
        if (nt > 64) nt = 64;
        sl_par_run(nt, F->n, pe_range_, &P);
    }
    s = sl_r_sum(F->n, F->terms, 0);
    return -(isfinite(s) ? s : -1e10);
}

static double f1_(double z, void *d)
{
    fit_t *F = (fit_t *) d;
    double p[2];
    p[0] = F->tr == 1 ? sl_tanh(z) : F->tr == 2 ? sl_exp(z) : F->tr == 3 ? 1 + sl_exp(z) : z;
    p[1] = F->psi;
    return nll_(F, p);
}

static double f2_(const double *z, void *d)   /* Tawn: z = (log(th - 1), psi) */
{
    fit_t *F = (fit_t *) d;
    double p[2];
    p[0] = 1 + sl_exp(z[0]); p[1] = z[1];
    return nll_(F, p);
}

static void res_init_(double *res)
{
    int i;
    for (i = 0; i < SL_COP_R_LEN; i++) res[i] = 0.0;
    res[SL_COP_R_PAR1] = res[SL_COP_R_PAR2] = NAN;
}

/* Brent für eine Familie mit einem Parameter: Unbekannte z auf [lo, hi], Umrechnung tr; zmin und nll zurück */
static double fit1_(fit_t *F, int tr, double lo, double hi, double tol, double *nll)
{
    F->tr = tr;
    return optimize_(f1_, F, lo, hi, tol, nll);
}

int sl_cop_fit(sl_ctx *cx, int fam, int rot, int opt, int64_t n, const double *u, int64_t n_v, const double *v,
               int nthreads, int64_t cap_res, double *res)
{
    fit_t F;
    double *buf = NULL, z, nll = 0, k = 1, edge = 0, p1 = NAN, p2 = NAN;
    const double tol4 = sl_pow(DBL_EPSILON, 0.25), l60 = sl_log(60.0);
    int64_t i;
    int st = SL_OK, flag = 0;
    if (slc_pruef_len(cx, "sl_cop_fit", "v", n_v, n) != SL_OK ||
        slc_pruef_cap(cx, "sl_cop_fit", "res", cap_res, SL_COP_R_LEN) != SL_OK)
        return cx->status;
    res_init_(res);
    if (sl_cop_npar(fam) < 0 || !(rot == 0 || rot == 90 || rot == 180 || rot == 270) || (rot != 0 && radial_(fam)))
        return sl_fail(cx, SL_EARG, "cop_fit: Familie oder Rotation ungueltig");
    if (n < 1) return sl_fail(cx, SL_EARG, "cop_fit: keine Beobachtungen");
    if (fam == SL_COP_INDEP) {
        res[SL_COP_R_NLL] = 0.0; res[SL_COP_R_K] = 0; res[SL_COP_R_AIC] = res[SL_COP_R_BIC] = 0.0;
        return SL_OK;
    }
    if (fam == SL_COP_T) {
        double best[3];
        st = sl_tcop_fit(cx, n, u, n_v, v, nthreads, (int64_t) (sizeof best / sizeof best[0]), best, &flag);
        if (st != SL_OK) return st;
        p1 = sl_tanh(best[0]); p2 = best[1] < COP_T_NU_ZEIGEN ? best[1] : 500.0; nll = best[2]; k = 2;
        edge = 1 - fabs(p1) <= 1e-12;
        /* Bit 1: nu an 2, im letzten Promille der untersten Rastermasche [2, 2 + 2^-4] (die Suche in log(nu - 2) ist
         * dort flach, weil nu - 2 unter etwa 1e-14 in double nicht mehr aufgelöst wird) */
        if (best[1] - 2 <= COP_RAND_ANTEIL * COP_T_NU_MASCHE) edge += 2;
        if ((opt & SL_COP_FIT_ZEIGEN) && best[1] > COP_T_NU_ZEIGEN) {   /* Güte an den gezeigten Parametern (rho, 500) */
            double pz[2], ll;
            pz[0] = p1; pz[1] = 500.0;
            st = sl_cop_loglik(cx, SL_COP_T, 0, (int64_t) (sizeof pz / sizeof pz[0]), pz, n, u, n_v, v, nthreads, &ll);
            if (st != SL_OK) return st;
            nll = -ll;
        }
        goto fertig;
    }
    fam = tawn_dreh_(fam, rot);   /* seit 1.7.1 (Tawn bei 90/270) */
    memset(&F, 0, sizeof F);
    F.cx = cx; F.fam = fam; F.n = n; F.nthreads = nthreads; F.st = SL_OK; F.psi = NAN;
    buf = (double *) malloc(sizeof(double) * (size_t) (7 * n));
    if (!buf) return sl_fail(cx, SL_ENOMEM, "cop_fit: kein Speicher");
    {
        double *uu = buf, *vv = buf + n;
        const int fu = rot == 90 || rot == 180, fv = rot == 180 || rot == 270;
        for (i = 0; i < n; i++) {   /* wie .cop_ll: erst drehen (bei Rängen begrenzt die Schranke nichts) */
            double a = clamp_(u[i]), b = clamp_(v[i]);
            uu[i] = fu ? 1 - a : a; vv[i] = fv ? 1 - b : b;
        }
        F.u = uu; F.v = vv; F.x = buf + 2 * n; F.y = buf + 3 * n; F.x2 = buf + 4 * n; F.y2 = buf + 5 * n;
        F.terms = buf + 6 * n;
    }
    if (fam == SL_COP_JOE) {
        for (i = 0; i < n; i++) { F.x[i] = sl_log1p(-F.u[i]); F.y[i] = sl_log1p(-F.v[i]); }
    } else if (fam == SL_COP_GALAMBOS || fam == SL_COP_TAWN1 || fam == SL_COP_TAWN2) {
        for (i = 0; i < n; i++) {
            F.x[i] = -sl_log(F.u[i]); F.y[i] = -sl_log(F.v[i]); F.x2[i] = sl_log(F.x[i]); F.y2[i] = sl_log(F.y[i]);
        }
    }
    switch (fam) {
    case SL_COP_GAUSS: {
        int s1 = sl_qnorm(cx, n, F.u, 0.0, 1.0, 1, F.x);
        if (s1 == SL_OK) s1 = sl_qnorm(cx, n, F.v, 0.0, 1.0, 1, F.y);
        if (s1 != SL_OK) { st = s1; break; }
        for (i = 0; i < n; i++) { F.x2[i] = F.x[i] * F.x[i]; F.y2[i] = F.y[i] * F.y[i]; }
        z = fit1_(&F, 1, -20, 20, COP_FIT1_TOL, &nll);
        p1 = sl_tanh(z); edge = 1 - fabs(p1) <= 1e-12;
        break;
    }
    case SL_COP_CLAYTON:
        z = fit1_(&F, 2, sl_log(1e-4), l60, tol4, &nll);
        p1 = sl_exp(z); edge = z > l60 - 1e-3 * (l60 - sl_log(1e-4));
        break;
    case SL_COP_GUMBEL: case SL_COP_JOE:
        z = fit1_(&F, 3, sl_log(1e-5), l60, tol4, &nll);
        p1 = 1 + sl_exp(z); edge = z > l60 - 1e-3 * (l60 - sl_log(1e-5));
        break;
    case SL_COP_FRANK:
        z = fit1_(&F, 0, -60, 60, tol4, &nll);
        p1 = z; edge = fabs(z) > 60 - 1e-3 * 120;
        break;
    case SL_COP_GALAMBOS:
        z = fit1_(&F, 2, sl_log(1e-2), l60, tol4, &nll);
        p1 = sl_exp(z); edge = z > l60 - 1e-3 * (l60 - sl_log(1e-2));
        break;
    default: {   /* Tawn */
        double zg, ng, x0[2], xa[2], xb[2], fa, fb, lo[2], hi[2], pg[2];
        sl_opt_ctrl ctrl;
        int code, iter, nfev, s1;
        /* Gumbel derselben Rotation (Startwert) */
        F.fam = SL_COP_GUMBEL;
        zg = fit1_(&F, 3, sl_log(1e-5), l60, tol4, &ng);
        F.fam = fam;
        if (F.st != SL_OK) { st = F.st; break; }
        /* psi ab 0,05: darunter fängt der Grat am Rand einzelne Beobachtungen (unechte Treffer) */
        lo[0] = sl_log(1e-5); hi[0] = l60; lo[1] = COP_TAWN_PSI_MIN; hi[1] = 1;
        sl_opt_ctrl_default(&ctrl, SL_OPT_PBFGS);
        xa[0] = zg; xa[1] = 0.95;
        s1 = sl_minimize(cx, SL_OPT_PBFGS, 2, xa, 2, lo, 2, hi, 0, &ctrl, f2_, NULL, &F, &fa, &code, &iter, &nfev);
        if (s1 == SL_OK && F.st == SL_OK) {
            xb[0] = zg + sl_log(2.0); if (xb[0] > hi[0]) xb[0] = hi[0];
            xb[1] = 0.5;
            s1 = sl_minimize(cx, SL_OPT_PBFGS, 2, xb, 2, lo, 2, hi, 0, &ctrl, f2_, NULL, &F, &fb, &code, &iter, &nfev);
        }
        if (F.st != SL_OK) { st = F.st; break; }
        if (s1 != SL_OK) { st = s1; break; }
        x0[0] = xa[0]; x0[1] = xa[1]; nll = fa;
        if (fb < nll) { x0[0] = xb[0]; x0[1] = xb[1]; nll = fb; }
        pg[0] = zg; pg[1] = 1.0;
        fb = f2_(pg, &F);
        if (fb < nll) { x0[0] = zg; x0[1] = 1.0; nll = fb; }
        p1 = 1 + sl_exp(x0[0]); p2 = x0[1]; k = 2;
        edge = x0[0] > l60 - 1e-3 * (l60 - sl_log(1e-5));
        if (x0[1] <= COP_TAWN_PSI_MIN + COP_RAND_ANTEIL * (1 - COP_TAWN_PSI_MIN)) edge += 2;   /* Bit 1: psi an 0,05 */
        break;
    }
    }
    if (st == SL_OK && F.st != SL_OK) st = F.st;
    free(buf);
    if (st != SL_OK) return st;
fertig:
    res[SL_COP_R_PAR1] = p1; res[SL_COP_R_PAR2] = p2; res[SL_COP_R_NLL] = nll; res[SL_COP_R_K] = k;
    res[SL_COP_R_AIC] = 2 * k + 2 * nll; res[SL_COP_R_BIC] = sl_log((double) n) * k + 2 * nll;
    res[SL_COP_R_EDGE] = edge; res[SL_COP_R_FLAG] = flag;
    return SL_OK;
}

int sl_cop_select(sl_ctx *cx, int nc, const int *fam, int64_t n_rot, const int *rot, int crit, int64_t n,
                  const double *u, int64_t n_v, const double *v, int nthreads, int64_t cap_res, double *res, int *best)
{
    int i, st;
    double bc = INFINITY;
    int64_t sres;
    *best = -1;
    if (slc_pruef_len(cx, "sl_cop_select", "rot", n_rot, nc) != SL_OK ||
        slc_pruef_len(cx, "sl_cop_select", "v", n_v, n) != SL_OK ||
        slc_pruef_prod(cx, "sl_cop_select", "res", nc, SL_COP_R_LEN, &sres) != SL_OK ||
        slc_pruef_cap(cx, "sl_cop_select", "res", cap_res, sres) != SL_OK)
        return cx->status;
    if (nc < 1 || (crit != SL_COP_AIC && crit != SL_COP_BIC)) return sl_fail(cx, SL_EARG, "cop_select: Kandidaten oder Kriterium ungueltig");
    for (i = 0; i < nc; i++) {
        double *r = res + (int64_t) i * SL_COP_R_LEN, c;
        st = sl_cop_fit(cx, fam[i], rot[i], 0, n, u, n_v, v, nthreads, SL_COP_R_LEN, r);
        if (st != SL_OK) return st;
        c = r[crit == SL_COP_AIC ? SL_COP_R_AIC : SL_COP_R_BIC];
        if (*best < 0 || c < bc) { *best = i; bc = c; }
    }
    return SL_OK;
}
