// Eigene Elementarfunktionen (14) und glibc gegen MPFR: Anteil nicht korrekt gerundeter Ergebnisse, groesster Fehler in ULP,
// Zeit je Aufruf. Wahrheit: MPFR mit Zielgenauigkeit 53 Bit und Rundung zum Naechsten (korrekt gerundet, mit Subnormalen),
// ULP-Fehler gegen MPFR mit 200 Bit. Bauen: g++ -O2 -ffp-contract=off -fno-fast-math -I<core> m_elem14.cpp <core>/slc_gel_elem.cpp
//        /usr/lib/x86_64-linux-gnu/libmpfr.so.6 -o m_elem14     Aufruf: m_elem14 <N je Funktion> [zeit]
#include <cmath>
#include <cstdio>
#include <cstring>
#include <cstdint>
#include <random>
#include <chrono>
#include <vector>
#include "slc_gel_elem.h"
extern "C" {  // MPFR 4 ABI (libmpfr.so.6), ohne Kopfdatei
typedef long mpfr_prec_t; typedef int mpfr_sign_t; typedef long mpfr_exp_t;
typedef struct { mpfr_prec_t p; mpfr_sign_t s; mpfr_exp_t e; unsigned long *d; } mpfr_s; typedef mpfr_s *mpfr_ptr; typedef const mpfr_s *mpfr_srcptr;
void mpfr_init2(mpfr_ptr, mpfr_prec_t); void mpfr_clear(mpfr_ptr); int mpfr_set_d(mpfr_ptr, double, int); double mpfr_get_d(mpfr_srcptr, int);
int mpfr_set_emin(mpfr_exp_t); int mpfr_set_emax(mpfr_exp_t); int mpfr_subnormalize(mpfr_ptr, int, int); int mpfr_check_range(mpfr_ptr, int, int);
int mpfr_sub(mpfr_ptr, mpfr_srcptr, mpfr_srcptr, int); int mpfr_abs(mpfr_ptr, mpfr_srcptr, int); int mpfr_set(mpfr_ptr, mpfr_srcptr, int);
int mpfr_exp(mpfr_ptr, mpfr_srcptr, int); int mpfr_log(mpfr_ptr, mpfr_srcptr, int); int mpfr_log1p(mpfr_ptr, mpfr_srcptr, int);
int mpfr_expm1(mpfr_ptr, mpfr_srcptr, int); int mpfr_pow(mpfr_ptr, mpfr_srcptr, mpfr_srcptr, int); int mpfr_sin(mpfr_ptr, mpfr_srcptr, int);
int mpfr_cos(mpfr_ptr, mpfr_srcptr, int); int mpfr_tan(mpfr_ptr, mpfr_srcptr, int); int mpfr_atan(mpfr_ptr, mpfr_srcptr, int);
int mpfr_asin(mpfr_ptr, mpfr_srcptr, int); int mpfr_tanh(mpfr_ptr, mpfr_srcptr, int); int mpfr_log10(mpfr_ptr, mpfr_srcptr, int);
int mpfr_log2(mpfr_ptr, mpfr_srcptr, int); int mpfr_hypot(mpfr_ptr, mpfr_srcptr, mpfr_srcptr, int);
}
typedef int (*M1)(mpfr_ptr, mpfr_srcptr, int); typedef int (*M2)(mpfr_ptr, mpfr_srcptr, mpfr_srcptr, int);
struct F { const char *n; double (*own1)(double); double (*lib1)(double); double (*own2)(double, double); double (*lib2)(double, double); M1 m1; M2 m2; int dom; };
static double g_pow(double x, double y) { return std::pow(x, y); }
static double g_hyp(double x, double y) { return std::hypot(x, y); }
#define G1(f) static double g_##f(double x) { return std::f(x); }
G1(exp) G1(log) G1(log1p) G1(expm1) G1(sin) G1(cos) G1(tan) G1(atan) G1(asin) G1(tanh) G1(log10) G1(log2)
// korrekt gerundeter double-Wert (53 Bit, RNDN, Exponentenbereich von double)
static double wahr53(const F &f, double x, double y) {
    mpfr_s a, b, r; mpfr_init2(&a, 53); mpfr_init2(&b, 53); mpfr_init2(&r, 53);
    mpfr_set_d(&a, x, 0); mpfr_set_d(&b, y, 0);
    int t = f.m1 ? f.m1(&r, &a, 0) : f.m2(&r, &a, &b, 0); t = mpfr_check_range(&r, t, 0); mpfr_subnormalize(&r, t, 0);
    double v = mpfr_get_d(&r, 0); mpfr_clear(&a); mpfr_clear(&b); mpfr_clear(&r); return v;
}
// Fehler in ULP des korrekt gerundeten Werts gegen 200-Bit-Wert
static double ulp200(const F &f, double x, double y, double v, double tr) {
    if (!std::isfinite(tr) || !std::isfinite(v)) return (v == tr || (std::isnan(v) && std::isnan(tr))) ? 0 : INFINITY;
    mpfr_s a, b, r, d; mpfr_init2(&a, 200); mpfr_init2(&b, 200); mpfr_init2(&r, 200); mpfr_init2(&d, 200);
    mpfr_set_d(&a, x, 0); mpfr_set_d(&b, y, 0); if (f.m1) f.m1(&r, &a, 0); else f.m2(&r, &a, &b, 0);
    mpfr_set_d(&d, v, 0); mpfr_sub(&d, &d, &r, 0); mpfr_abs(&d, &d, 0); double e = mpfr_get_d(&d, 0);
    double u = std::nextafter(std::fabs(tr), INFINITY) - std::fabs(tr); if (u == 0 || !std::isfinite(u)) u = std::fabs(tr) * 2.220446049250313e-16;
    mpfr_clear(&a); mpfr_clear(&b); mpfr_clear(&r); mpfr_clear(&d); return e / u;
}
int main(int argc, char **argv) {
    mpfr_set_emin(-1073); mpfr_set_emax(1024);
    long N = argc > 1 ? atol(argv[1]) : 100000; bool zeit = argc > 2 && !strcmp(argv[2], "zeit");
    F fs[] = {{"exp", slc_elem_exp, g_exp, 0, 0, mpfr_exp, 0, 0}, {"log", slc_elem_log, g_log, 0, 0, mpfr_log, 0, 1},
              {"log1p", slc_elem_log1p, g_log1p, 0, 0, mpfr_log1p, 0, 2}, {"expm1", slc_elem_expm1, g_expm1, 0, 0, mpfr_expm1, 0, 3},
              {"pow", 0, 0, slc_elem_pow, g_pow, 0, mpfr_pow, 4}, {"sin", slc_elem_sin, g_sin, 0, 0, mpfr_sin, 0, 5},
              {"cos", slc_elem_cos, g_cos, 0, 0, mpfr_cos, 0, 5}, {"tan", slc_elem_tan, g_tan, 0, 0, mpfr_tan, 0, 5},
              {"atan", slc_elem_atan, g_atan, 0, 0, mpfr_atan, 0, 6}, {"asin", slc_elem_asin, g_asin, 0, 0, mpfr_asin, 0, 7},
              {"tanh", slc_elem_tanh, g_tanh, 0, 0, mpfr_tanh, 0, 8}, {"log10", slc_elem_log10, g_log10, 0, 0, mpfr_log10, 0, 1},
              {"log2", slc_elem_log2, g_log2, 0, 0, mpfr_log2, 0, 1}, {"hypot", 0, 0, slc_elem_hypot, g_hyp, 0, mpfr_hypot, 9}};
    printf("funktion\tbereich\tN\tfalsch_eigen\tfalsch_glibc\tanteil_eigen\tanteil_glibc\tmax_ulp_eigen\tmax_ulp_glibc\tns_eigen\tns_glibc\n");
    for (auto &f : fs) {
        std::mt19937_64 g(20261129 + f.dom); std::uniform_real_distribution<double> u(0, 1);
        std::vector<double> x(N), y(N, 0.0);
        const char *ber = "";
        for (long i = 0; i < N; i++) {
            double s = u(g) < 0.5 ? -1 : 1;
            switch (f.dom) {
            case 0: x[i] = -40 + 80 * u(g); ber = "U(-40,40)"; break;
            case 1: x[i] = std::exp(-50 + 100 * u(g)); ber = "exp(U(-50,50))"; break;
            case 2: case 3: x[i] = (i % 2) ? s * std::exp(-40 + 40 * u(g)) * (f.dom == 2 && s < 0 ? 0.99 : 1) : -0.5 + 10.5 * u(g); ber = "+-exp(U(-40,0)) | U(-0.5,10)"; break;
            case 4: x[i] = std::exp(-5 + 10 * u(g)); y[i] = -20 + 40 * u(g); ber = "x=exp(U(-5,5)), y=U(-20,20)"; break;
            case 5: x[i] = -20 + 40 * u(g); ber = "U(-20,20)"; break;
            case 6: x[i] = s * std::exp(-20 + 30 * u(g)); ber = "+-exp(U(-20,10))"; break;
            case 7: x[i] = -1 + 2 * u(g); ber = "U(-1,1)"; break;
            case 8: x[i] = -20 + 40 * u(g); ber = "U(-20,20)"; break;
            case 9: x[i] = s * std::exp(-20 + 40 * u(g)); y[i] = (u(g) < 0.5 ? -1 : 1) * std::exp(-20 + 40 * u(g)); ber = "+-exp(U(-20,20)) je Argument"; break;
            }
        }
        long bo = 0, bl = 0; double mo = 0, ml = 0;
        for (long i = 0; i < N; i++) {
            double tr = wahr53(f, x[i], y[i]);
            double a = f.own1 ? f.own1(x[i]) : f.own2(x[i], y[i]); double b = f.lib1 ? f.lib1(x[i]) : f.lib2(x[i], y[i]);
            bool oka = (a == tr) || (std::isnan(a) && std::isnan(tr)); bool okb = (b == tr) || (std::isnan(b) && std::isnan(tr));
            if (!oka) { bo++; mo = std::fmax(mo, ulp200(f, x[i], y[i], a, tr)); }
            if (!okb) { bl++; ml = std::fmax(ml, ulp200(f, x[i], y[i], b, tr)); }
        }
        double no = NAN, nl = NAN;
        if (zeit) {
            volatile double sm = 0; int R = 5; double bo_ = 1e30, bl_ = 1e30;
            for (int r = 0; r < R; r++) {
                auto t0 = std::chrono::steady_clock::now();
                if (f.own1) for (long i = 0; i < N; i++) sm += f.own1(x[i]); else for (long i = 0; i < N; i++) sm += f.own2(x[i], y[i]);
                auto t1 = std::chrono::steady_clock::now();
                if (f.lib1) for (long i = 0; i < N; i++) sm += f.lib1(x[i]); else for (long i = 0; i < N; i++) sm += f.lib2(x[i], y[i]);
                auto t2 = std::chrono::steady_clock::now();
                bo_ = std::fmin(bo_, std::chrono::duration<double, std::nano>(t1 - t0).count() / N);
                bl_ = std::fmin(bl_, std::chrono::duration<double, std::nano>(t2 - t1).count() / N);
            }
            no = bo_; nl = bl_;
        }
        printf("%s\t%s\t%ld\t%ld\t%ld\t%.6f\t%.6f\t%.4f\t%.4f\t%.2f\t%.2f\n", f.n, ber, N, bo, bl, (double) bo / N, (double) bl / N, mo, ml, no, nl);
        fflush(stdout);
    }
}
