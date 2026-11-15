/*
 * core/simlev_cabi.cpp -- C-ABI-Huelle der geteilten C++-Kerne (dritter Host: Julia)
 *
 * Die geteilten Kerne (simlev_core.h, research_core_impl.h, withdrawal_core_impl.h, tariff_core_impl.h,
 * engine_core_impl.h) rechnen in R (Huellen r/src/<kern>.cpp) und Python
 * (python/src/_ext_<kern>.cpp) aus derselben Quelle. Diese Datei stellt sie hinter einer
 * reinen C-Schnittstelle bereit (extern "C"; nur Zeiger, Laengen und Skalare), ueber die Julia sie
 * per ccall aufruft (julia/src/cabi.jl). Gebaut von julia/deps/build.jl in die Bibliothek libslc
 * (neben den C-Quellen von slc), mit denselben Gleitkomma-Schaltern wie R und Python
 * (-O2 -ffp-contract=off -fno-fast-math, SIMLEV_FP_CONTRACT_BY_FLAG wie Python). Kanonisch in core/,
 * Kopie in julia/deps/core/ (core/sync.py); R und Python bauen sie nicht.
 *
 * Host-Namen aus simlev_core.h:
 *
 *   simlev_host::NumVec, IntVec, NumMat   Sichten (Zeiger, Laenge; Matrizen spaltenweise), gleicher
 *                                         Aufbau wie in R und Python
 *   SIMLEV_NA                             NA_real_ (simlev_na_real())
 *   SIMLEV_FAIL(fmt, ...)                 C++-Ausnahme mit dem Text; die Huelle faengt sie und gibt
 *                                         SIMLEV_C_ERROR zurueck, der Text steht danach in
 *                                         simlev_c_last_error() (je Thread). Kein longjmp ueber
 *                                         Julia-Rahmen.
 *   SIMLEV_CHECK_INTERRUPT()              ohne Wirkung: Julia bricht nur zwischen zwei Aufrufen ab (wie
 *                                         slc, julia/src/slib.jl); Strg-C wirkt erst nach der Rueckkehr
 *                                         des Kerns. Die Kerne hmm_em, goal_dp und pbo_cscv
 *                                         (research_core_impl.h) rufen die Pruefung auf, sie wirkt nur
 *                                         in R und Python. Seit 1.6.3 ohne den frueheren Merker
 *                                         simlev_c_interrupt (kein Aufrufer in Julia).
 *   SIMLEV_NUM, MATRIX, COPY              Speicher je Thread (vor jedem Kern geleert); die Huelle
 *                                         kopiert die Ergebnisse in die Felder des Aufrufers
 *   SIMLEV_LIST, DONE, SET_FLAG           Tupel bzw. Merker wie in Python
 *
 * Auswertung (evaluate_core_impl.h): simlev_c_eval_* (Ergebnisobjekt je Aufrufer) und simlev_c_xirr.
 * Entnahme (withdrawal_core_impl.h): simlev_c_wd_simulate, seit 1.5.0 die Auswertung je Pfad simlev_c_wd_metrics,
 * _pwr, _annual_prod, _tariff_count, _tariff_compact.
 * Forschung (research_core_impl.h), seit 1.5.0: simlev_c_hmm_em, simlev_c_goal_dp, simlev_c_pbo_cscv; seit 1.6.3
 * simlev_c_roll_max_core. (Die kompakte Lot-Ausgabe simlev_c_engine_open_lots_n/_open_lots von 1.6.3 ohne Aufrufer in
 * Julia entfaellt seit 1.6.4; Engine::open_lots_* nutzt nur R. Ebenso simlev_c_hmm_forward_backward ohne Aufrufer im
 * Paket.)
 * Fonds-Wrapper (wrapper_core_impl.h), seit 1.5.1: simlev_c_wrapper_nav.
 * Indikatorbibliothek (indicator_core_impl.h), seit 1.6.6: simlev_c_ind_mask (Handelstage einer Spalte, ppy) und
 * simlev_c_indicator (eine Methode auf m x k Spalten).
 *
 * Tagesengine (engine_core_impl.h): eigener Zustand im Kern, flache Eingabe (struct Input); Julia
 * uebergibt Zeiger, Laengen und Skalare und holt die Ergebnisse ueber simlev_c_engine_* (julia/src/sim_engine.jl).
 * Die frueheren Engine-Kerne (simulation_core_impl.h, fifo_core_impl.h, tax_core_impl.h) mit ihrem Host auf
 * dem Simulationszustand von Julia (simlev_host::Obj, simlev_c_asset, simlev_c_layout) sind seit 1.4.0
 * entfallen. Geblieben sind feste Groessen und Schrittweiten der flachen Felder; simlev_c_flat_layout meldet sie,
 * Julia prueft sie beim Vorkompilieren.
 *
 * Rueckgabecodes: 0 in Ordnung, 1 Fehler des Kerns (Text), 3 kein Speicher, 4 unbekannte Ausnahme,
 * 5 Fehlaufruf der Huelle (Laengen; Text). Code 2 (Benutzerabbruch) entfiel in 1.6.3.
 */
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <deque>
#include <new>
#include <tuple>
#include <vector>

#include "simlev_core.h"

#define SIMLEV_C_OK 0
#define SIMLEV_C_ERROR 1
#define SIMLEV_C_NOMEM 3
#define SIMLEV_C_UNKNOWN 4
#define SIMLEV_C_BADCALL 5

#if defined(__GNUC__)
#define SIMLEV_C_EXPORT extern "C" __attribute__((visibility("default")))
#else
#define SIMLEV_C_EXPORT extern "C"
#endif

namespace cabi {

typedef std::ptrdiff_t idx_t;

template <class T> struct VecT {
    T* ptr;
    idx_t len;
    T& operator[](idx_t i) const { return ptr[i]; }
    idx_t size() const { return len; }
    T* begin() const { return ptr; }
    T* end() const { return ptr + len; }
};
typedef VecT<double> Vec;
typedef VecT<int> IVec;

struct Mat {
    double* ptr;
    int nr, nc;
    double& operator()(idx_t i, idx_t j) const { return ptr[i + (idx_t) nr * j]; }
    int nrow() const { return nr; }
    int ncol() const { return nc; }
    double* begin() const { return ptr; }
    double* end() const { return ptr + (idx_t) nr * nc; }
};

inline Vec vec(const double* p, idx_t n) { Vec v = {const_cast<double*>(p), n}; return v; }
inline IVec ivec(const int* p, idx_t n) { IVec v = {const_cast<int*>(p), n}; return v; }
inline Mat mat(const double* p, int nr, int nc) { Mat m = {const_cast<double*>(p), nr, nc}; return m; }

struct KernelError {
    char msg[2048];
};
struct BadCall {
    char msg[512];
};

inline char* last_error() {
    static thread_local char buf[2048] = {0};
    return buf;
}
inline void set_error(const char* m) { std::snprintf(last_error(), 2048, "%s", m); }

#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wformat-security"
#pragma GCC diagnostic ignored "-Wformat-nonliteral"
#endif
template <class... A> [[noreturn]] inline void fail(const char* fmt, A... a) {
    KernelError e;
    std::snprintf(e.msg, sizeof e.msg, fmt, a...);
    throw e;
}
template <class... A> [[noreturn]] inline void badcall(const char* fmt, A... a) {
    BadCall e;
    std::snprintf(e.msg, sizeof e.msg, fmt, a...);
    throw e;
}
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

/* Ergebnisfelder der Kerne: Speicher je Thread, vor jedem Kern und (seit 1.6.5) nach ihm geleert */
struct Alloc {
    std::deque<std::vector<double>> store;
    bool flag = false, has_flag = false;
    void reset() {
        store.clear();
        flag = has_flag = false;
    }
    Vec num(idx_t n, double fill = 0.0) {
        store.emplace_back((std::size_t) n, fill);
        Vec v = {store.back().data(), n};
        return v;
    }
    Mat mat(int nr, int nc) {
        store.emplace_back((std::size_t) nr * (std::size_t) nc, 0.0);
        Mat m = {store.back().data(), nr, nc};
        return m;
    }
    template <class It> Vec copy(It first, It last) {
        store.emplace_back(first, last);
        Vec v = {store.back().data(), (idx_t) store.back().size()};
        return v;
    }
    void set_flag(bool f) {
        flag = f;
        has_flag = true;
    }
};
inline Alloc& alloc() {
    static thread_local Alloc a;
    return a;
}

/* Kern ausfuehren; Ausnahmen in Rueckgabecodes umsetzen (Text in last_error(), nur bei Fehler gesetzt) */
/* Leert den Speicher beim Verlassen von run, auch im Fehlerweg (seit 1.6.5: bis 1.6.4 blieben die
 * Ergebnisfelder bis zum nächsten Kernaufruf desselben Threads belegt, z. B. 93 MB nach wd_simulate mit 60 000
 * Pfaden); die Exporte kopieren die Felder schon innerhalb von f */
struct AllocRelease {
    ~AllocRelease() {
        Alloc& al = alloc();
        if (!al.store.empty() || al.has_flag) al.reset();
    }
};

template <class F> int run(F f) {
    try {
        AllocRelease rel;
        Alloc& al = alloc();
        if (!al.store.empty() || al.has_flag) al.reset();   /* meist schon leer */
        f();
        return SIMLEV_C_OK;
    } catch (const KernelError& e) {
        set_error(e.msg);
        return SIMLEV_C_ERROR;
    } catch (const BadCall& e) {
        set_error(e.msg);
        return SIMLEV_C_BADCALL;
    } catch (const std::bad_alloc&) {
        set_error("kein Speicher");
        return SIMLEV_C_NOMEM;
    } catch (...) {
        set_error("unbekannte C++-Ausnahme im Kern");
        return SIMLEV_C_UNKNOWN;
    }
}

inline void put(double* out, idx_t want, const double* p, idx_t n, const char* fn, const char* what) {
    if (n != want) badcall("%s: '%s' hat %td statt %td Werte.", fn, what, n, want);
    for (idx_t k = 0; k < n; k++) out[k] = p[k];
}

}  // namespace cabi

/* ---------------------------------------------------------------------------
 * C-ABI als Host der gemeinsamen Kerne (Schnittstelle in simlev_core.h)
 * ------------------------------------------------------------------------- */
namespace simlev_host {

typedef cabi::Vec NumVec;
typedef cabi::IVec IntVec;
typedef cabi::Mat NumMat;

}  // namespace simlev_host

#define SIMLEV_NA (simlev_na_real())
#define SIMLEV_FAIL cabi::fail
#define SIMLEV_CHECK_INTERRUPT() ((void) 0)   /* Julia: Abbruch nur zwischen Aufrufen (wie slc) */
#define SIMLEV_NUM(...) cabi::alloc().num(__VA_ARGS__)
#define SIMLEV_MATRIX(...) cabi::alloc().mat(__VA_ARGS__)
#define SIMLEV_COPY(...) cabi::alloc().copy(__VA_ARGS__)
#define SIMLEV_COPY_VEC(...) cabi::alloc().copy(__VA_ARGS__)
#define SIMLEV_SET_FLAG(v, name, f) cabi::alloc().set_flag(f)
#define SIMLEV_DONE(v) (v)
#define SIMLEV_LIST(...) std::make_tuple(__VA_ARGS__)

#include "research_core_impl.h"
#include "wrapper_core_impl.h"     /* NAV von wrapper_nav() (seit 1.5.1) */
#include "withdrawal_core_impl.h"
#include "engine_core_impl.h"   /* Tagesengine (eigener Zustand, ohne Host-Objekte) */
#include "evaluate_core_impl.h" /* Auswertung von simulation(), xirr */
/* Indikatorbibliothek (seit 1.6.6): Sicht des Bestands (roll_mean_core, roll_cov_core) auf einen Abschnitt */
#define SIMLEV_IND_VIEW(p, n) (cabi::vec((p), (cabi::idx_t) (n)))
#define SIMLEV_IND_PTR(r) ((r).ptr)
#include "indicator_core_impl.h"

/* ===========================================================================
 * Exportierte Funktionen (Praefix simlev_c_). Laengen als int64_t, Matrizen spaltenweise.
 * ========================================================================= */

SIMLEV_C_EXPORT const char* simlev_c_last_error(void) { return cabi::last_error(); }

/* ---- research_core_impl.h ---- */

SIMLEV_C_EXPORT int simlev_c_proj_box_simplex(const double* v, const double* lo, const double* hi, int64_t n,
                                              double* out) {
    return cabi::run([&] { simlev::proj_box_simplex(v, lo, hi, (int) n, out); });
}

SIMLEV_C_EXPORT int simlev_c_qp_box_simplex(const double* Q, int64_t nr, int64_t nc, const double* c, int64_t nc_c,
                                            const double* lo, int64_t nlo, const double* hi, int64_t nhi,
                                            const double* w0, int64_t nw0, double L, int64_t maxit, double tol,
                                            double* out) {
    return cabi::run([&] {
        cabi::Vec w = simlev::qp_box_simplex(cabi::mat(Q, (int) nr, (int) nc), cabi::vec(c, nc_c), cabi::vec(lo, nlo),
                                             cabi::vec(hi, nhi), cabi::vec(w0, nw0), L, (int) maxit, tol);
        cabi::put(out, nc, w.ptr, w.len, "qp_box_simplex", "w");
    });
}

SIMLEV_C_EXPORT int simlev_c_qp_max_ratio(const double* Q, int64_t nr, int64_t nc, const double* m, int64_t nm,
                                          double rf, const double* lo, int64_t nlo, const double* hi, int64_t nhi,
                                          double* out) {
    return cabi::run([&] {
        cabi::Vec w = simlev::qp_max_ratio(cabi::mat(Q, (int) nr, (int) nc), cabi::vec(m, nm), rf, cabi::vec(lo, nlo),
                                           cabi::vec(hi, nhi));
        cabi::put(out, nc, w.ptr, w.len, "qp_max_ratio", "w");
    });
}

SIMLEV_C_EXPORT int simlev_c_min_cvar_core(const double* R, int64_t T, int64_t N, double alpha, const double* lo,
                                           int64_t nlo, const double* hi, int64_t nhi, const double* w0, int64_t nw0,
                                           double zeta0, const double* sc, int64_t nsc, int64_t maxit, double* out) {
    return cabi::run([&] {
        cabi::Vec x = simlev::min_cvar_core(cabi::mat(R, (int) T, (int) N), alpha, cabi::vec(lo, nlo),
                                            cabi::vec(hi, nhi), cabi::vec(w0, nw0), zeta0, cabi::vec(sc, nsc),
                                            (int) maxit);
        cabi::put(out, N + 1, x.ptr, x.len, "min_cvar_core", "x");   // seit 1.6.5: N Gewichte + Grenzmerker
    });
}

SIMLEV_C_EXPORT int simlev_c_min_cdar_core(const double* R, int64_t T, int64_t N, double alpha, const double* lo,
                                           int64_t nlo, const double* hi, int64_t nhi, int64_t iters, double* out) {
    return cabi::run([&] {
        cabi::Vec b = simlev::min_cdar_core(cabi::mat(R, (int) T, (int) N), alpha, cabi::vec(lo, nlo),
                                            cabi::vec(hi, nhi), (int) iters);
        cabi::put(out, N, b.ptr, b.len, "min_cdar_core", "best");
    });
}

/* *optimal: -1 ohne Ergebnis (p = 0), sonst 0/1; out mit p Werten */
SIMLEV_C_EXPORT int simlev_c_quantile_reg_core(const double* y, int64_t ny, const double* X, int64_t n, int64_t p,
                                               double tau, const double* b0, int64_t nb0, double sc, double tol,
                                               int64_t maxit, double* out, int* optimal) {
    return cabi::run([&] {
        cabi::Vec b = simlev::quantile_reg_core(cabi::vec(y, ny), cabi::mat(X, (int) n, (int) p), tau, cabi::vec(b0, nb0),
                                                sc, tol, (int) maxit);
        if (!cabi::alloc().has_flag) {
            *optimal = -1;
            return;
        }
        cabi::put(out, p, b.ptr, b.len, "quantile_reg_core", "beta");
        *optimal = cabi::alloc().flag ? 1 : 0;
    });
}

SIMLEV_C_EXPORT int simlev_c_roll_mean_core(const double* x, int64_t m, int n, double* out) {
    return cabi::run([&] {
        cabi::Vec r = simlev::roll_mean_core(cabi::vec(x, m), n);
        cabi::put(out, m, r.ptr, r.len, "roll_mean_core", "out");
    });
}

SIMLEV_C_EXPORT int simlev_c_roll_cov_core(const double* x, int64_t mx, const double* y, int64_t my, int n,
                                           double* out) {
    return cabi::run([&] {
        cabi::Vec r = simlev::roll_cov_core(cabi::vec(x, mx), cabi::vec(y, my), n);
        cabi::put(out, mx, r.ptr, r.len, "roll_cov_core", "out");
    });
}

/* Indikatorbibliothek (seit 1.6.6, indicator_core_impl.h). Handelstage einer Spalte: x (m), filled (m, 0/1) oder NULL,
 * day (m Tagesnummern) oder NULL, mode 0 Vektor / 1 auto / 2 filled / 3 all -> mask (m, 0/1; bei mode 0 auch NULL),
 * counts (5), ppy (1) */
SIMLEV_C_EXPORT int simlev_c_ind_mask(const double* x, int64_t m, const int32_t* filled, const double* day, int mode,
                                      int32_t* mask, double* counts, double* ppy) {
    return cabi::run([&] {
        if (m < 0) cabi::badcall("ind_mask: Laenge negativ");
        int64_t c[simlev::ind::Z_N];
        simlev::ind::trading_mask(x, m, filled, day, mode, mask, c, ppy);
        for (int k = 0; k < simlev::ind::Z_N; ++k) counts[k] = (double) c[k];
    });
}

/* Eine Methode: X (m x k, spaltenweise), trading (m x k, 0/1) oder NULL, day (m) oder NULL, par (n_par, NaN = nicht
 * gesetzt) -> out (m x n_out), info (4: Anlauf, laengster Abschnitt, ppy, seit 1.6.6 Zeilen
 * ohne Schwankung) */
SIMLEV_C_EXPORT int simlev_c_indicator(int fam, int method, const double* X, int64_t m, int k, const int32_t* trading,
                                       const double* day, const double* par, int n_par, double* out, int n_out,
                                       double* info) {
    return cabi::run([&] {
        if (m < 0 || k < 1 || n_par < 0 || n_out < 1) cabi::badcall("indicator: Abmessungen passen nicht");
        simlev::ind::Call c;
        c.fam = fam; c.method = method;
        c.X = X; c.m = m; c.k = k;
        c.trading = trading; c.day = day;
        c.par = par; c.n_par = n_par;
        c.out = out; c.n_out = n_out;
        c.info = info;
        simlev::ind::run(c);
    });
}

/* Hilfskerne seit 1.6.5 (research_core_impl.h, research_vec): op, x (nx), par (np) -> out (nout, gehoert dem
 * Aufrufer). Unpassende Abmessungen: Code 5 (BADCALL). */
SIMLEV_C_EXPORT int simlev_c_research_vec(int op, const double* x, int64_t nx, const double* par, int64_t np,
                                          double* out, int64_t nout) {
    return cabi::run([&] {
        if (nx < 0 || np < 0 || nout < 0) cabi::badcall("research_vec: Laenge negativ");
        if (!simlev::research_vec(op, nx, x, np, par, nout, out))
            cabi::badcall("research_vec: Abmessungen passen nicht (op %d)", op);
    });
}

/* Rollierendes Maximum (seit 1.6.3; research_core_impl.h, roll_max_core): out[i] = max(x[max(0, i - w + 1) .. i])
 * fuer m Werte, NaN als -Inf; zero 0 (erstes Auftreten, R) bzw. 1 (-0 < +0, Julia). out (m) gehoert dem Aufrufer,
 * der Kern schreibt direkt hinein. w < 1 oder zero nicht 0/1: Code 5 (BADCALL), out unveraendert. */
SIMLEV_C_EXPORT int simlev_c_roll_max_core(const double* x, int64_t m, int64_t w, int zero, double* out) {
    return cabi::run([&] {
        if (m < 0) cabi::badcall("roll_max_core: Laenge negativ");
        if (simlev::roll_max_core(m, x, w, zero, out) != 0)
            cabi::badcall("roll_max_core: Fenster muss >= 1 und zero 0 oder 1 sein");
    });
}

SIMLEV_C_EXPORT int simlev_c_kendall_tau_core(const double* x, const double* y, int64_t n, double* out) {
    return cabi::run([&] { *out = simlev::kendall_tau_core(cabi::vec(x, n), cabi::vec(y, n)); });
}

/* HMM-EM aus einem Startwert (seit 1.5.0; research_core_impl.h, hmm_em): X Tn x d, mu k x d, S d x d x k, A k x k
 * (an Ort und Stelle), p0 (k), filt, smooth, lB (Tn x k) -> *status 0 oder 1 (Fehler: Startwert verwerfen), *ll, *iter */
SIMLEV_C_EXPORT int simlev_c_hmm_em(const double* X, int64_t Tn, int64_t d, int64_t k, double* mu, double* S, double* A,
                                    double* p0, int64_t n_iter, double tol, const double* ridge, double* filt,
                                    double* smooth, double* lB, int32_t* status, double* ll, int64_t* iter) {
    return cabi::run([&] {
        if (Tn < 1 || d < 1 || k < 1) cabi::badcall("hmm_em: Abmessungen passen nicht");
        int it = 0;
        *status = simlev::hmm_em((int) Tn, (int) d, (int) k, X, mu, S, A, p0, (int) n_iter, tol, ridge, ll, filt, smooth,
                                 lB, &it);
        *iter = it;
    });
}

/* Rueckwaertsrekursion von planning_goal() (seit 1.5.0; research_core_impl.h, goal_dp): R S x K, grid (ng), cf (h),
 * tie (K) -> stat (K), pol (h x ng), val (ng x (h + 1)), *p_dp, *ncoll (-1 bei Fehler der Verteilungen) */
SIMLEV_C_EXPORT int simlev_c_goal_dp(const double* R, int64_t S, int64_t K, const double* grid, int64_t ng,
                                     const double* cf, int64_t h, double goal, double wmin, double wmax, double sv,
                                     const double* tie, double* stat, int32_t* pol, double* val, double* p_dp,
                                     int64_t* ncoll) {
    return cabi::run([&] {
        if (S < 1 || K < 1 || ng < 2 || h < 1) cabi::badcall("goal_dp: Abmessungen passen nicht");
        *ncoll = simlev::goal_dp((int) S, (int) K, R, (int) ng, grid, (int) h, cf, goal, wmin, wmax, sv, tie, stat, pol,
                                 val, p_dp);
    });
}

/* CSCV von overfit_pbo() (seit 1.5.0; research_core_impl.h, pbo_cscv): B 5 x S x N, T 5 x N, combos S/2 x C (1-basiert),
 * metric 0..3 -> lam, isb, oosb, oosm (je C) */
SIMLEV_C_EXPORT int simlev_c_pbo_cscv(const double* B, const double* T, const int32_t* combos, int64_t C, double half,
                                      int64_t metric, int64_t S, int64_t N, double* lam, double* isb, double* oosb,
                                      double* oosm) {
    return cabi::run([&] {
        if (S < 2 || S % 2 || N < 1 || C < 0 || metric < 0 || metric > 3) cabi::badcall("pbo_cscv: Abmessungen passen nicht");
        for (int64_t i = 0; i < C * (S / 2); i++)
            if (combos[i] < 1 || combos[i] > S) cabi::badcall("pbo_cscv: Block ausserhalb 1..%lld", (long long) S);
        simlev::pbo_cscv((int) S, (int) N, (int) C, B, T, combos, half, (int) metric, lam, isb, oosb, oosm);
    });
}

/* NAV eines Fonds-Wrappers (seit 1.5.1; wrapper_core_impl.h, wrapper_nav_core): G, day, yr (je n), fee, pf, S, d0
 * -> nav, gross, fee_t, acc, paid, hwm (je n); *bad = -1 oder erster Tag (0-basiert) ohne Anteilswert */
SIMLEV_C_EXPORT int simlev_c_wrapper_nav(int64_t n, const double* G, const double* day, const int64_t* yr, double fee,
                                         double pf, double S, double d0, double* nav, double* gross, double* fee_t,
                                         double* acc, double* paid, double* hwm, int64_t* bad) {
    return cabi::run([&] {
        if (n < 0) cabi::badcall("wrapper_nav: Abmessungen passen nicht");
        *bad = simlev::wrapper_nav_core(n, G, day, yr, fee, pf, S, d0, nav, gross, fee_t, acc, paid, hwm);
    });
}

/* ---- withdrawal_core_impl.h ----
 * mats: R, INF, CAPE, BASE (Zeiger) mit dims[8] (nr, nc je Matrix). Ergebnis in out[11] (Felder in der
 * Reihenfolge wealth, spending, planned, terminal_real, terminal_nominal, taxes_real, depletion_period,
 * failed, wealth_end, taxes_end, tariff_years (25 x (ny + 1) Pfade)) mit den Laengen outlen[11]; odims[8]: ny, paths, wealth
 * (nr, nc), wealth_end (nr, nc), tariff_years (nr, nc). tariff_par/zve wie in R (leer = ohne Tarifweg). */
SIMLEV_C_EXPORT int simlev_c_wd_simulate(const double* const* mats, const int64_t* dims, int64_t ppy, int64_t rule,
                                         const double* rp, int64_t nrp, int start_timing, double start_value,
                                         const double* income, int64_t ninc, int tax_on, double tax_rate, double tfs,
                                         double spb_annual, int vp_on, double cost, double basis_ratio, double loss0,
                                         int keep, const double* lot_n, int64_t nln, const double* lot_basis,
                                         int64_t nlb, const double* lot_vp, int64_t nlv, const int* lot_group,
                                         int64_t nlg, double spb_first, int horizon_end, const double* tariff_par,
                                         int64_t ntp, const double* zve, int64_t nzv, double* const* out,
                                         const int64_t* outlen, int64_t* odims) {
    return cabi::run([&] {
        auto r = simlev::wd_simulate(
            cabi::mat(mats[0], (int) dims[0], (int) dims[1]), cabi::mat(mats[1], (int) dims[2], (int) dims[3]),
            cabi::mat(mats[2], (int) dims[4], (int) dims[5]), cabi::mat(mats[3], (int) dims[6], (int) dims[7]),
            (int) ppy, (int) rule, cabi::vec(rp, nrp), start_timing != 0, start_value, cabi::vec(income, ninc),
            tax_on != 0, tax_rate, tfs, spb_annual, vp_on != 0, cost, basis_ratio, loss0, keep != 0,
            cabi::vec(lot_n, nln), cabi::vec(lot_basis, nlb), cabi::vec(lot_vp, nlv), cabi::ivec(lot_group, nlg),
            spb_first, horizon_end != 0, cabi::vec(tariff_par, ntp), cabi::vec(zve, nzv));
        const cabi::Mat& wealth = std::get<1>(r);
        const cabi::Mat& spending = std::get<3>(r);
        const cabi::Mat& wealth_end = std::get<17>(r);
        const cabi::Mat& tariff_years = std::get<21>(r);
        odims[0] = spending.nr; odims[1] = spending.nc; odims[2] = wealth.nr; odims[3] = wealth.nc;
        odims[4] = wealth_end.nr; odims[5] = wealth_end.nc; odims[6] = tariff_years.nr; odims[7] = tariff_years.nc;
        /* Speicher in der Reihenfolge der Anlage: wealth, spending, planned, terminal, terminal_nom, taxes,
         * depl, fail, wealth_end, taxes_end, tariff_years (seit 1.6.4 ohne den Zustand st, den der Kern lokal haelt) */
        std::deque<std::vector<double>>& st = cabi::alloc().store;
        if (st.size() < 11) cabi::badcall("wd_simulate: unerwartete Ergebnisse");
        for (int k = 0; k < 11; k++) {
            const std::size_t sk = (std::size_t) k;
            cabi::put(out[k], outlen[k], st[sk].data(), (cabi::idx_t) st[sk].size(), "wd_simulate", "Ergebnis");
        }
    });
}

/* ---- Auswertung je Pfad der Entnahme (seit 1.5.0; withdrawal_core_impl.h) ----
 * Reine Funktionen auf Zeigern; Julia legt die Ergebnisfelder an (julia/src/withdrawal_core.jl).
 * simlev_c_wd_metrics: sp ny x np (spaltenweise), nfy, H (np Werte 0..ny) oder NULL, gamma, start_value; out[5]:
 *   mean, min, dd, ce, total (je np). simlev_c_wd_pwr: AR ny x np, legacy, H oder NULL, out (np) -> *status
 *   (0, 1 nicht endlich, 2 Median < 0.5, 3 negativ), *path. simlev_c_wd_annual_prod: real nr x nc, ppy -> out
 *   (nr / ppy) x nc. simlev_c_wd_tariff_count/_compact: M 25 x N -> nkeep bzw. out nkeep x 26. */
static void wd_horizon(const int* H, int64_t ny, int64_t np, const char* fn) {
    if (!H) return;
    for (int64_t i = 0; i < np; i++)
        if (H[i] < 0 || H[i] > ny) cabi::badcall("%s: Horizont %d ausserhalb 0..%lld", fn, H[i], (long long) ny);
}

SIMLEV_C_EXPORT int simlev_c_wd_metrics(const double* sp, int64_t ny, int64_t np, int64_t nfy, const int* H,
                                        double gamma, double start_value, double* const* out) {
    return cabi::run([&] {
        if (ny < 0 || np < 0 || nfy < 0 || nfy > ny) cabi::badcall("wd_metrics: Abmessungen passen nicht");
        wd_horizon(H, ny, np, "wd_metrics");
        std::vector<double> tmp(2 * (std::size_t) ny + 1);
        simlev::wd_metrics(ny, np, sp, nfy, H, gamma, start_value, out[0], out[1], out[2], out[3], out[4], tmp.data());
    });
}

SIMLEV_C_EXPORT int simlev_c_wd_pwr(const double* AR, int64_t ny, int64_t np, double legacy, const int* H, double* out,
                                    int32_t* status, int64_t* path) {
    return cabi::run([&] {
        if (ny < 0 || np < 0) cabi::badcall("wd_pwr: Abmessungen passen nicht");
        wd_horizon(H, ny, np, "wd_pwr");
        std::vector<double> w(std::max((std::size_t) ny * (std::size_t) np, 2 * (std::size_t) ny) + 1);
        *status = simlev::wd_pwr(ny, np, AR, legacy, H, out, path, w.data());
    });
}

SIMLEV_C_EXPORT int simlev_c_wd_annual_prod(const double* real, int64_t nr, int64_t nc, int64_t ppy, double* out) {
    return cabi::run([&] {
        if (nr < 0 || nc < 0 || ppy < 1) cabi::badcall("wd_annual_prod: Abmessungen passen nicht");
        simlev::wd_annual_prod(nr, nc, real, ppy, out);
    });
}

SIMLEV_C_EXPORT int64_t simlev_c_wd_tariff_count(const double* M, int64_t N) {
    return N < 0 ? 0 : simlev::wd_tariff_count(N, M);
}

SIMLEV_C_EXPORT int simlev_c_wd_tariff_compact(const double* M, int64_t N, int64_t ny, int64_t nkeep, double* out) {
    return cabi::run([&] {
        if (ny < 0) cabi::badcall("wd_tariff_compact: Abmessungen passen nicht");   // seit 1.6.5
        if (N < 0 || simlev::wd_tariff_count(N, M) != nkeep) cabi::badcall("wd_tariff_compact: Zahl der Zeilen passt nicht");
        simlev::wd_tariff_compact(N, M, ny, nkeep, out);
    });
}

/* ---- Tagesengine (engine_core_impl.h, flache Eingabe struct Input) ----
 * Ablauf in Julia (julia/src/sim_engine.jl): h = simlev_c_engine_new(); simlev_c_engine_run(h, ...) rechnet und
 * schreibt die Report-Vektoren (Zeiger reports, 5 je Asset: worth, money, flows, total, share) an Ort und Stelle;
 * simlev_c_engine_counts und _lots/_sells/_taxes/_prices/_events/_rows holen die uebrigen Ergebnisse;
 * simlev_c_engine_free(h). Das Engine-Objekt gehoert dem Aufrufer (kein globaler Zustand; je Thread eigene
 * Objekte). Eingaben wie python/src/_ext_engine.cpp (sim_engine_run): ai[AI_N na], ad[AD_N na], ci[CI_N],
 * cd[CD_N], fees[15] (seit 1.6.5 mit Depotgebuehr), tot0[TT_N], tariff_par[n_tariff_par], zve[2 n_zve] (Jahr, zvE);
 * event_w und base_rates:
 * nullptr oder je Asset ein Zeiger (nullptr ohne Spalte). Der Kern rechnet vorher die
 * Vorbereitung (prepare_core_impl.h): pi[PI_N], pd[PD_N], start[na], filled[n] bzw. nullptr, event[n] bzw.
 * nullptr, Tage der Plaene (d_*, b_*); flags_out[n] erhaelt die Tagesflags (Freibetragstage fuer das Ergebnis).
 * Rueckgabe von simlev_c_engine_run: 0 in Ordnung, 6 Abbruch (NA in einer Bedingung bzw. Split-Verhaeltnis;
 * Angaben ueber simlev_c_engine_counts), sonst wie die uebrigen Exporte. */
SIMLEV_C_EXPORT void* simlev_c_engine_new(void) { return new (std::nothrow) simlev_engine::Engine(); }
SIMLEV_C_EXPORT void simlev_c_engine_free(void* h) { delete static_cast<simlev_engine::Engine*>(h); }

SIMLEV_C_EXPORT int simlev_c_engine_run(void* h, int64_t n, int64_t na, const double* day,
                                        const double* const* prices, const double* const* sig_buy,
                                        const double* const* sig_sell, const double* const* event_w,
                                        const double* const* base_rates, const int32_t* ai, const double* ad,
                                        const int32_t* ci, const double* cd, const double* fees,
                                        const double* tot0, const double* tariff_par, int64_t n_tariff_par,
                                        const double* zve, int64_t n_zve, double* const* reports,
                                        const int32_t* pi, const double* pd, const double* start, const int32_t* filled,
                                        const int32_t* event, int64_t d_nd, const double* d_days,
                                        const int32_t* d_dcode, int64_t b_nd, const double* b_days,
                                        const int32_t* b_dcode, int32_t* flags_out) {
    int rcode = 0;
    const int rc = cabi::run([&] {
        simlev_engine::Engine& E = *static_cast<simlev_engine::Engine*>(h);
        simlev_engine::Input I;
        I.n = n; I.na = na; I.day = day;
        I.price = prices; I.sig_buy = sig_buy; I.sig_sell = sig_sell; I.event_w = event_w; I.base_rates = base_rates;
        I.ai = ai; I.ad = ad; I.ci = ci; I.cd = cd; I.fees = fees; I.tot0 = tot0;
        I.tariff_par = tariff_par; I.n_tariff_par = n_tariff_par; I.zve = zve; I.n_zve = n_zve; I.reports = reports;
        simlev_prepare::PrepFlat F;
        F.pi = pi; F.pd = pd; F.start = start; F.filled = filled; F.event = event;
        F.d_nd = d_nd; F.d_days = d_days; F.d_dcode = d_dcode; F.b_nd = b_nd; F.b_days = b_days; F.b_dcode = b_dcode;
        const int bad = E.setup_prepared(I, F);
        if (bad) cabi::badcall("simlev_c_engine_run: Eingabe passt nicht (%d).", bad);
        for (int64_t i = 0; i < n; i++) flags_out[i] = E.prep_flags[(std::size_t) i];
        rcode = E.run();
    });
    if (rc != SIMLEV_C_OK) return rc;
    return rcode != 0 ? 6 : SIMLEV_C_OK;
}

/* Vorbereiteter Kernlauf (seit 1.6.5; evaluate_core_impl.h simlev_run::run_prepared):
 * Tagesengine und Auswertung in einem Aufruf (Julia: src/sim_prepared.jl). h aus simlev_c_engine_new, he aus
 * simlev_c_eval_new; Eingaben der Engine wie simlev_c_engine_run, dazu die Teile der Auswertung ohne den Lauf: day (n),
 * filled nullptr oder n Werte 0/1, sc[3] start_date, stopp_date, start_value; rf nullptr oder n_rf Werte, rf_ok.
 * Die Ergebnisse holen simlev_c_engine_* (h) und simlev_c_eval_get (he); cnt[2] wie simlev_c_eval_run. Rueckgabe wie
 * simlev_c_engine_run: 0 in Ordnung (Engine und Auswertung gerechnet), 6 Abbruch der Engine (Auswertung nicht
 * gerechnet), sonst wie die uebrigen Exporte. */
SIMLEV_C_EXPORT int simlev_c_run_prepared(void* h, void* he, int64_t n, int64_t na, const double* day,
                                          const double* const* prices, const double* const* sig_buy,
                                          const double* const* sig_sell, const double* const* event_w,
                                          const double* const* base_rates, const int32_t* ai, const double* ad,
                                          const int32_t* ci, const double* cd, const double* fees,
                                          const double* tot0, const double* tariff_par, int64_t n_tariff_par,
                                          const double* zve, int64_t n_zve, double* const* reports,
                                          const int32_t* pi, const double* pd, const double* start,
                                          const int32_t* filled, const int32_t* event, int64_t d_nd,
                                          const double* d_days, const int32_t* d_dcode, int64_t b_nd,
                                          const double* b_days, const int32_t* b_dcode, int32_t* flags_out,
                                          const double* ev_day, const int32_t* ev_filled, const double* sc,
                                          const double* rf, int64_t n_rf, int32_t rf_ok, int64_t* cnt) {
    int rcode = 0;
    const int rc = cabi::run([&] {
        simlev_engine::Engine& E = *static_cast<simlev_engine::Engine*>(h);
        simlev_eval::Result& R = *static_cast<simlev_eval::Result*>(he);
        R = simlev_eval::Result();
        simlev_engine::Input I;
        I.n = n; I.na = na; I.day = day;
        I.price = prices; I.sig_buy = sig_buy; I.sig_sell = sig_sell; I.event_w = event_w; I.base_rates = base_rates;
        I.ai = ai; I.ad = ad; I.ci = ci; I.cd = cd; I.fees = fees; I.tot0 = tot0;
        I.tariff_par = tariff_par; I.n_tariff_par = n_tariff_par; I.zve = zve; I.n_zve = n_zve; I.reports = reports;
        simlev_prepare::PrepFlat F;
        F.pi = pi; F.pd = pd; F.start = start; F.filled = filled; F.event = event;
        F.d_nd = d_nd; F.d_days = d_days; F.d_dcode = d_dcode; F.b_nd = b_nd; F.b_days = b_days; F.b_dcode = b_dcode;
        simlev_run::EvalStatic S;
        S.day = ev_day; S.filled = ev_filled; S.start_date = sc[0]; S.stopp_date = sc[1]; S.start_value = sc[2];
        S.rf = rf; S.n_rf = n_rf; S.rf_ok = rf_ok;
        int bad = 0;
        rcode = simlev_run::run_prepared(E, I, F, S, R, &bad);
        if (rcode == 1) cabi::badcall("simlev_c_run_prepared: Eingabe passt nicht (%d).", bad);
        if (rcode == 3) cabi::badcall("simlev_c_run_prepared: Eingabe der Auswertung passt nicht.");
        for (int64_t i = 0; i < n; i++) flags_out[i] = E.prep_flags[(std::size_t) i];
        cnt[0] = (int64_t) R.um.size();
        cnt[1] = (int64_t) R.msgs.size();
    });
    if (rc != SIMLEV_C_OK) return rc;
    return rcode == 2 ? 6 : SIMLEV_C_OK;
}

/* calculate_dates_flags() ueber den Kern (prepare_core_impl.h, dates_flags): si[SI_N] (on, years,
 * quarter, end, skip, has_days, step), start, days/dcode (nd Werte, nullptr ohne days), out[n] 0/1 */
SIMLEV_C_EXPORT int simlev_c_dates_flags(int64_t n, const double* dates, const int32_t* si, double start, int64_t nd,
                                         const double* days, const int32_t* dcode, int32_t liquidate, int32_t* out) {
    return cabi::run([&] {
        simlev_prepare::dates_flags(n, dates, simlev_prepare::sched_of(si, start, nd, days, dcode), liquidate, out);
    });
}

/* status[8 na], totals[TT_N]; je Asset nlots, nsells, ntaxes, px_changed; cnt[5] Ereignisse, Ganzzahlen der
 * Ereignisse (Jahre, Assets), Jahreszeilen, KiSt-Salden, Werte der details-Ereignisse; scal[2] fee_paid, tax_unpaid
 * (seit 1.6.4 ohne refund_due: ohne Leser);
 * *err_code Code, *err_d0 Wert zum Code (ohne Abbruch beide 0; seit 1.6.3 ohne Stelle, Tag, Asset: ohne Leser) */
SIMLEV_C_EXPORT void simlev_c_engine_counts(void* h, double* status, double* totals, int64_t* nlots, int64_t* nsells,
                                            int64_t* ntaxes, int32_t* px_changed, int64_t* cnt, double* scal,
                                            int32_t* err_code, double* err_d0) {
    const simlev_engine::Engine& E = *static_cast<simlev_engine::Engine*>(h);
    E.status_out(status);
    E.totals_out(totals);
    for (int k = 0; k < E.na; k++) {
        nlots[k] = (int64_t) E.buys[(std::size_t) k].size();
        nsells[k] = (int64_t) E.sells[(std::size_t) k].size();
        ntaxes[k] = (int64_t) E.taxes[(std::size_t) k].size();
        px_changed[k] = E.px_changed[(std::size_t) k];
    }
    cnt[0] = (int64_t) E.events.size(); cnt[1] = (int64_t) E.ev_ints.size();
    cnt[2] = (int64_t) E.rows.size(); cnt[3] = (int64_t) E.ks.size(); cnt[4] = (int64_t) E.ev_vals.size();
    scal[0] = E.fee_paid; scal[1] = E.tax_unpaid;
    *err_code = E.err.code;   /* seit 1.6.3 ohne site, day, asset (ohne Leser) */
    *err_d0 = E.err.d0;
}

/* Lots von Asset a (0-basiert): je Lot date, count, price, remaining, original, vp, has_vp */
SIMLEV_C_EXPORT void simlev_c_engine_lots(void* h, int64_t a, double* out) {
    static_cast<simlev_engine::Engine*>(h)->lots_out((int) a, out);
}
/* Verkaeufe von Asset a: je Verkauf date, count, price, gain, taxes, regime, exempt, has_exempt */
SIMLEV_C_EXPORT void simlev_c_engine_sells(void* h, int64_t a, double* out) {
    static_cast<simlev_engine::Engine*>(h)->sells_out((int) a, out);
}
/* Steuerbuchungen von Asset a: je Eintrag kind, event_date, assessment_date, gross, bonus, taxable, spb_used, paid */
SIMLEV_C_EXPORT void simlev_c_engine_taxes(void* h, int64_t a, double* out) {
    static_cast<simlev_engine::Engine*>(h)->taxes_out((int) a, out);
}
/* Kursreihe von Asset a (n Werte; nach Splits umgerechnet) */
SIMLEV_C_EXPORT void simlev_c_engine_prices(void* h, int64_t a, double* out) {
    const std::vector<double>& x = static_cast<simlev_engine::Engine*>(h)->px[(std::size_t) a];
    for (std::size_t i = 0; i < x.size(); i++) out[i] = x[i];
}
/* Ereignisse: ints[9 k] code, site, day, asset (0-basiert, -1 ohne), aux, y_off, ny, v_off, nv; dbls[2 k] d0, d1;
 * years[cnt[1]] Ganzzahlen (Jahre der Bezeichnungen, Assets); vals[cnt[4]] Werte der details-Ereignisse */
SIMLEV_C_EXPORT void simlev_c_engine_events(void* h, int32_t* ints, double* dbls, int32_t* years, double* vals) {
    const simlev_engine::Engine& E = *static_cast<simlev_engine::Engine*>(h);
    E.events_out(ints, dbls);
    for (std::size_t j = 0; j < E.ev_ints.size(); j++) years[j] = E.ev_ints[j];
    for (std::size_t j = 0; j < E.ev_vals.size(); j++) vals[j] = E.ev_vals[j];
}
/* Jahreszeilen des Tarifwegs (TR_N je Zeile) und KiSt-Salden (Jahr, Betrag) */
SIMLEV_C_EXPORT void simlev_c_engine_rows(void* h, double* rows, double* ks) {
    const simlev_engine::Engine& E = *static_cast<simlev_engine::Engine*>(h);
    E.rows_out(rows);
    E.ks_out(ks);
}

/* ── Auswertung von simulation() (evaluate_core_impl.h; Julia: src/sim_evaluate.jl) ─────────────────
 * h = simlev_c_eval_new(); simlev_c_eval_run(h, ...) rechnet; cnt[2] = Zeilen von undefined_metrics, Warnungen;
 * simlev_c_eval_get holt die Ergebnisse; simlev_c_eval_free(h). Eingaben wie python/src/_ext_engine.cpp
 * (sim_evaluate): je Asset Zeiger auf total, flows, worth, money, price (n); filled nullptr oder n Werte 0/1;
 * sc[4] start_date, stopp_date, start_value, tax_unpaid; rf nullptr oder n_rf Werte. Rueckgabe 0 (auch bei einem
 * Abbruch des Kerns, err in simlev_c_eval_get), 5 bei fehlerhafter Eingabe. */
SIMLEV_C_EXPORT void* simlev_c_eval_new(void) { return new (std::nothrow) simlev_eval::Result(); }
SIMLEV_C_EXPORT void simlev_c_eval_free(void* h) { delete static_cast<simlev_eval::Result*>(h); }
SIMLEV_C_EXPORT int simlev_c_eval_run(void* h, int64_t n, int64_t na, const double* const* total,
                                      const double* const* flows, const double* const* worth,
                                      const double* const* money, const double* const* price, const double* day,
                                      const int32_t* filled, const double* sc, const double* status_money,
                                      const double* n_buys, const double* n_sells, const double* rf, int64_t n_rf,
                                      int32_t rf_ok, int64_t* cnt) {
    return cabi::run([&] {
        simlev_eval::Result& R = *static_cast<simlev_eval::Result*>(h);
        R = simlev_eval::Result();
        simlev_eval::In I;
        I.n = n; I.na = na; I.total = total; I.flows = flows; I.worth = worth; I.money = money; I.price = price;
        I.day = day; I.filled = filled;
        I.start_date = sc[0]; I.stopp_date = sc[1]; I.start_value = sc[2]; I.tax_unpaid = sc[3];
        I.status_money = status_money; I.n_buys = n_buys; I.n_sells = n_sells; I.rf = rf; I.n_rf = n_rf; I.rf_ok = rf_ok;
        if (simlev_eval::evaluate(I, R) == 2) cabi::badcall("simlev_c_eval_run: Eingabe passt nicht.");
        cnt[0] = (int64_t) R.um.size();
        cnt[1] = (int64_t) R.msgs.size();
    });
}
/* tw, twr, inv, dd [n]; scal[3] cagr, ttwror, open_tax_debt; ints[2] has_ext_flows, longest_dd;
 * stats[20]; buys, sells [na]; why_i[4], why_v[6] (je cagr/ttwror: gesetzt, detail bzw. v0..v2);
 * um_i[3 k] metric, reason, detail; um_v[3 k]; msg_c[m], msg_v[4 m]; *err_phase (seit 1.6.3 nur die gelesenen Felder,
 * ohne skew_lgl, kurt_lgl, why.reason, err_site) */
SIMLEV_C_EXPORT void simlev_c_eval_get(void* h, double* tw, double* twr, double* inv, double* dd, double* scal,
                                       int32_t* ints, double* stats, double* buys, double* sells, int32_t* why_i,
                                       double* why_v, int32_t* um_i, double* um_v, int32_t* msg_c, double* msg_v,
                                       int32_t* err_phase) {
    const simlev_eval::Result& R = *static_cast<simlev_eval::Result*>(h);
    std::copy(R.total_worth.begin(), R.total_worth.end(), tw);
    std::copy(R.twr_index.begin(), R.twr_index.end(), twr);
    std::copy(R.invested.begin(), R.invested.end(), inv);
    std::copy(R.drawdowns.begin(), R.drawdowns.end(), dd);
    scal[0] = R.cagr; scal[1] = R.ttwror; scal[2] = R.open_tax_debt;
    ints[0] = R.has_ext_flows; ints[1] = R.longest_dd;
    std::copy(R.stats, R.stats + simlev_eval::ST_N, stats);
    std::copy(R.buys.begin(), R.buys.end(), buys);
    std::copy(R.sells.begin(), R.sells.end(), sells);
    for (int k = 0; k < 2; k++) {
        why_i[2 * k] = R.why_set[k]; why_i[2 * k + 1] = R.why[k].detail;
        for (int j = 0; j < 3; j++) why_v[3 * k + j] = R.why[k].v[j];
    }
    for (std::size_t i = 0; i < R.um.size(); i++) {
        um_i[3 * i] = R.um[i].metric; um_i[3 * i + 1] = R.um[i].reason; um_i[3 * i + 2] = R.um[i].detail;
        for (int j = 0; j < 3; j++) um_v[3 * i + j] = R.um[i].v[j];
    }
    for (std::size_t i = 0; i < R.msgs.size(); i++) {
        msg_c[i] = R.msgs[i].code;
        for (int j = 0; j < 4; j++) msg_v[4 * i + j] = R.msgs[i].v[j];
    }
    *err_phase = R.err_phase;
}

/* xirr (.xirr_rate): *value; Warnungen von uniroot als Codes in wcodes (hoechstens cap, *nw ihre Zahl) */
SIMLEV_C_EXPORT int simlev_c_xirr(int64_t n, const double* t, const double* amount, double end_value, double horizon,
                                  double* value, int32_t* wcodes, int64_t cap, int64_t* nw) {
    return cabi::run([&] {
        std::vector<simlev_eval::Msg> m;
        *value = simlev_eval::xirr(n, t, amount, end_value, horizon, &m);
        *nw = (int64_t) m.size();
        for (std::size_t i = 0; i < m.size() && (int64_t) i < cap; i++) wcodes[i] = m[i].code;
    });
}

/* Feldlagen der flachen Felder: Julia und die Kerne teilen keine Strukturen, wohl aber feste
 * Groessen und Schrittweiten der flachen Ein- und Ausgaben, die julia/src/sim_engine.jl und sim_evaluate.jl als
 * Zahlen annehmen (_CABI_LAYOUT). Julia vergleicht sie beim Vorkompilieren mit diesen Werten; eine Abweichung
 * (der Kern liest oder schreibt sonst neben die Felder von Julia) bricht mit Namen und Werten ab. Wert k:
 * 0 AI_N, 1 AD_N, 2 CI_N, 3 CD_N, 4 TT_N, 5 PI_N, 6 PD_N, 7 SI_N, 8 TR_N, 9 ST_N, dann die Werte je Eintrag von
 * 10 status_out, 11 lots_out, 12 sells_out, 13 taxes_out und 14, 15 events_out (Ganzzahlen, Zahlen); die
 * letzten sechs stehen dort als Zahlen und sind hier mitzufuehren. Danach -1. Als switch ohne Feld und Schleife:
 * So bleibt der Maschinencode der uebrigen Funktionen dieser Einheit unveraendert (geprueft; eine Fassung mit
 * lokalem Feld aenderte die Codeerzeugung anderer Funktionen). */
SIMLEV_C_EXPORT int64_t simlev_c_flat_layout(int64_t k) {
    switch (k) {
    case 0: return simlev_engine::AI_N; case 1: return simlev_engine::AD_N; case 2: return simlev_engine::CI_N;
    case 3: return simlev_engine::CD_N; case 4: return simlev_engine::TT_N; case 5: return simlev_prepare::PI_N;
    case 6: return simlev_prepare::PD_N; case 7: return simlev_prepare::SI_N; case 8: return simlev::TR_N;
    case 9: return simlev_eval::ST_N; case 10: return 8; case 11: return 7; case 12: return 8; case 13: return 8;
    case 14: return 9; case 15: return 2; default: return -1;
    }
}
