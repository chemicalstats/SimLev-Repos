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
 *   SIMLEV_CHECK_INTERRUPT()              seit 1.6.7 Abbruchhaken: ruft den mit simlev_c_set_interrupt
 *                                         gesetzten Rueckruf des Hosts (Julia: SLib._intr_cb, wie der
 *                                         Haken der t-Copula); meldet er einen Abbruch, endet der Kern
 *                                         mit Rueckgabecode 2 (SIMLEV_C_INTERRUPT), die Huelle wirft
 *                                         InterruptException. Ohne Haken (NULL) ohne Wirkung. Die Kerne
 *                                         frontier, hmm_em, goal_dp, goal_forward, pbo_cscv, sharpe_boot,
 *                                         reality_check, tail_reg_boot und wf_windows
 *                                         (research_core_impl.h) rufen die Pruefung auf. Bis 1.6.6 ohne
 *                                         Wirkung (Strg-C wirkte erst nach der Rueckkehr des Kerns); bis
 *                                         1.6.2 gab es einen Merker simlev_c_interrupt ohne Aufrufer.
 *   SIMLEV_NUM, MATRIX, COPY              Speicher je Thread (vor jedem Kern geleert); die Huelle
 *                                         kopiert die Ergebnisse in die Felder des Aufrufers
 *   SIMLEV_LIST, DONE, SET_FLAG           Tupel bzw. Merker wie in Python
 *
 * Auswertung (evaluate_core_impl.h): simlev_c_eval_* (Ergebnisobjekt je Aufrufer) und simlev_c_xirr.
 * Entnahme (withdrawal_core_impl.h): simlev_c_wd_simulate, seit 1.5.0 die Auswertung je Pfad simlev_c_wd_metrics,
 * _pwr, _annual_prod, _tariff_count, _tariff_compact.
 * Forschung (research_core_impl.h), seit 1.5.0: simlev_c_hmm_em, simlev_c_goal_dp, simlev_c_pbo_cscv; seit 1.6.3
 * simlev_c_roll_max_core; seit 1.6.7 simlev_c_sharpe_delta, simlev_c_sharpe_boot, simlev_c_reality_check,
 * simlev_c_tail_reg_boot und simlev_c_goal_forward (Zufallszustand sl_rng des Aufrufers), simlev_c_opt_weights und
 * simlev_c_frontier (Gewichte von .opt_core und portfolio_frontier; simlev_c_qp_max_ratio von 1.6.6 entfaellt),
 * simlev_c_wf_windows und simlev_c_wf_series (overfit_walk_forward). (Die kompakte Lot-Ausgabe simlev_c_engine_open_lots_n/_open_lots von 1.6.3 ohne Aufrufer in
 * Julia entfaellt seit 1.6.4; Engine::open_lots_* nutzt nur R. Ebenso simlev_c_hmm_forward_backward ohne Aufrufer im
 * Paket.)
 * Fonds-Wrapper (wrapper_core_impl.h), seit 1.5.1: simlev_c_wrapper_nav.
 * Indikatorbibliothek (indicator_core_impl.h), seit 1.6.6: simlev_c_ind_mask (Handelstage einer Spalte, ppy) und
 * simlev_c_indicator (eine Methode auf m x k Spalten); seit 1.6.7 simlev_c_ind_mask_gemeinsam (gemeinsame Handelstage),
 * simlev_c_sig_cond (signal_volatility) und simlev_c_ind_rotvol (Schwankung der Rotation; indicator_signal.h).
 *
 * Tagesengine (engine_core_impl.h): eigener Zustand im Kern, flache Eingabe (struct Input); Julia
 * uebergibt Zeiger, Laengen und Skalare und holt die Ergebnisse ueber simlev_c_engine_* (julia/src/sim_engine.jl).
 * Die frueheren Engine-Kerne (simulation_core_impl.h, fifo_core_impl.h, tax_core_impl.h) mit ihrem Host auf
 * dem Simulationszustand von Julia (simlev_host::Obj, simlev_c_asset, simlev_c_layout) sind seit 1.4.0
 * entfallen. Geblieben sind feste Groessen und Schrittweiten der flachen Felder; simlev_c_flat_layout meldet sie,
 * Julia prueft sie beim Vorkompilieren.
 *
 * Rueckgabecodes: 0 in Ordnung, 1 Fehler des Kerns (Text), 2 Benutzerabbruch (seit 1.6.7 wieder, ueber den
 * Abbruchhaken; 1.6.3 bis 1.6.6 entfallen), 3 kein Speicher, 4 unbekannte Ausnahme, 5 Fehlaufruf der Huelle
 * (Laengen; Text).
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
#include "slc_internal.h"   /* SlcCNum: Zahlen in Meldungen mit Dezimalpunkt (seit 1.6.7) */

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto CABI_LOTS_MAX = 1000000000;


#define SIMLEV_C_OK 0
#define SIMLEV_C_ERROR 1
#define SIMLEV_C_INTERRUPT 2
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
struct Interrupted {};

/* Abbruchhaken des Hosts (seit 1.6.7): != 0 bei Benutzerabbruch. Ein Zeiger fuer den Prozess, gesetzt beim Laden
 * (Julia SLib.__init__); der Rueckruf entscheidet selbst, aus welchem Thread er wirkt. */
typedef int (*intr_fn)(void*);
inline intr_fn& intr_hook() {
    static intr_fn f = nullptr;
    return f;
}
inline void check_interrupt() {
    intr_fn f = intr_hook();
    if (f != nullptr && f(nullptr) != 0) throw Interrupted();
}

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
    {
        SlcCNum cnum_;
        std::snprintf(e.msg, sizeof e.msg, fmt, a...);
    }
    throw e;
}
template <class... A> [[noreturn]] inline void badcall(const char* fmt, A... a) {
    BadCall e;
    {
        SlcCNum cnum_;
        std::snprintf(e.msg, sizeof e.msg, fmt, a...);
    }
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
    } catch (const Interrupted&) {
        set_error("Benutzerabbruch");
        return SIMLEV_C_INTERRUPT;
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
#define SIMLEV_CHECK_INTERRUPT() cabi::check_interrupt()   /* seit 1.6.7 Abbruchhaken (bis 1.6.6 ohne Wirkung) */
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

/* Abbruchhaken setzen (seit 1.6.7; NULL: ohne Abbruch im Kern) */
SIMLEV_C_EXPORT void simlev_c_set_interrupt(int (*f)(void*)) { cabi::intr_hook() = f; }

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

/* Gewichte von .opt_core (seit 1.6.7; research_core_impl.h opt_weights): R T x N, S N x N, mu und budget N oder NULL,
 * par 7 (ppy, method, risk_free, risk_aversion, alpha, coarse, regel) -> w N, warn 8 (Zaehler), ci 2 (code, info); cx:
 * Text bei Code 4. Unpassende Argumente: Code 5 (BADCALL). */
SIMLEV_C_EXPORT int simlev_c_opt_weights(const double* R, int64_t T, int64_t N, const double* S, const double* mu,
                                         const double* lo, const double* hi, const double* budget, const double* par,
                                         double* w, double* warn, int32_t* ci, sl_ctx* cx) {
    return cabi::run([&] {
        int64_t nw[8];
        int code = 0, info = 0;
        if (N < 1 || N > INT_MAX ||
            !simlev::opt_weights(T, (int) N, R, S, par[0], mu, (int) par[1], lo, hi, par[2], par[3], budget, par[4],
                                 (int) par[5], (int) par[6], w, &code, nw, &info, cx))
            cabi::badcall("opt_weights: Argumente passen nicht");
        for (int i = 0; i < 8; ++i) warn[i] = (double) nw[i];
        ci[0] = code; ci[1] = info;
    });
}

/* Walk-Forward, Fenster (seit 1.6.7; research_core_impl.h wf_windows): R n x N, day n, cols N, nb_ptr (nres + 1) und
 * nb_idx (Nachbarn als CSR) oder NULL, par 10 (train, test, step, anchored, metric, corr, nres, tol, regel, art); rows
 * NULL: nur zaehlen. info 5 (nw, n_flat, n_val, code, wo), info[0] beim Fuellen = Platz; rows nw x 3, sel nw, val nw x 8,
 * tl N (0/1). Unpassende Argumente: Code 5 (BADCALL). */
SIMLEV_C_EXPORT int simlev_c_wf_windows(const double* R, int64_t n, int64_t N, const double* day, const int32_t* cols,
                                        const int64_t* nb_ptr, const int32_t* nb_idx, const double* par, int32_t* rows,
                                        int32_t* sel, double* val, int32_t* tl, double* info, sl_ctx* cx) {
    return cabi::run([&] {
        if (N < 1) cabi::badcall("wf_windows: Argumente passen nicht");
        std::vector<unsigned char> t((size_t) N);
        int64_t nw = rows ? (int64_t) info[0] : 0, nf = 0, nv = 0, wo = 0;
        int code = 0;
        if (!simlev::wf_windows(n, N, R, day, par[0], par[1], par[2], (int) par[3], (int) par[4], (int) par[5], (int64_t) par[6],
                                cols, nb_ptr, nb_idx, par[7], (int) par[8], (int) par[9], &nw, rows, sel, val, &nf, &nv,
                                t.data(), &code, &wo, cx))
            cabi::badcall("wf_windows: Argumente passen nicht");
        if (rows) for (int64_t c = 0; c < N; ++c) tl[c] = t[(size_t) c];
        info[0] = (double) nw; info[1] = (double) nf; info[2] = (double) nv; info[3] = code; info[4] = (double) wo;
    });
}

/* Walk-Forward, Reihen und Zusammenfassung (seit 1.6.7; research_core_impl.h wf_series): R n x N, day n, nw Fenster
 * (rows nw x 3, sel nw, val nw x 8) -> trow (n Plaetze), series (n x 3 Plaetze, genutzt m x 3), out 11 (m, hind, cagr 3,
 * yrs, smry 5). */
SIMLEV_C_EXPORT int simlev_c_wf_series(const double* R, int64_t n, int64_t N, const double* day, int64_t nw,
                                       const int32_t* rows, const int32_t* sel, const double* val, int32_t* trow,
                                       double* series, double* out, sl_ctx* cx) {
    return cabi::run([&] {
        int64_t m = 0;
        int32_t h = 0;
        if (!simlev::wf_series(n, N, R, day, nw, rows, sel, val, &m, trow, series, &h, out + 2, out + 5, out + 6, cx))
            cabi::badcall("wf_series: Argumente passen nicht");
        out[0] = (double) m; out[1] = h;
    });
}

/* Effizienzgrenze (seit 1.6.7; research_core_impl.h frontier): R T x N, S N x N, lo, hi N, par 3 (ppy, n, risk_free) ->
 * W n x N, ret, vol, sharpe, keep (0/1) je n, m, avol je N, info 2 (nneg, code); cx: Text bei Code 4. */
SIMLEV_C_EXPORT int simlev_c_frontier(const double* R, int64_t T, int64_t N, const double* S, const double* lo,
                                      const double* hi, const double* par, double* W, double* ret, double* vol, double* sh,
                                      int32_t* keep, double* m, double* avol, double* info, sl_ctx* cx) {
    return cabi::run([&] {
        if (N < 1 || N > INT_MAX || !(par[1] >= 0) || par[1] > INT_MAX) cabi::badcall("frontier: Argumente passen nicht");
        const int64_t n = (int64_t) par[1];
        std::vector<unsigned char> kp((size_t) n);
        int64_t nneg = 0;
        int code = 0;
        if (!simlev::frontier(T, (int) N, R, S, par[0], lo, hi, n, par[2], W, ret, vol, sh, kp.data(), m, avol, &nneg, &code, cx))
            cabi::badcall("frontier: Argumente passen nicht");
        for (int64_t k = 0; k < n; ++k) keep[k] = kp[k];
        info[0] = (double) nneg; info[1] = code;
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
 * day (m Tagesnummern) oder NULL, mode 0 Vektor / 1 auto / 2 filled / 3 all, seit 1.6.7 regel (0 oder Bits 1 nur mit
 * Wert, 2 nur mit positivem Wert) -> mask (m, 0/1; bei mode 0 ohne regel auch NULL), counts (seit 1.6.7 6: dazu Zeilen
 * ohne Wert nach dem ersten Wert, die die Regel 1 ausnimmt), ppy (1) */
SIMLEV_C_EXPORT int simlev_c_ind_mask(const double* x, int64_t m, const int32_t* filled, const double* day, int mode,
                                      int regel, int32_t* mask, double* counts, double* ppy) {
    return cabi::run([&] {
        if (m < 0) cabi::badcall("ind_mask: Laenge negativ");
        int64_t c[simlev::ind::Z_N];
        simlev::ind::trading_mask(x, m, filled, day, mode, regel, mask, c, ppy);
        for (int k = 0; k < simlev::ind::Z_N; ++k) counts[k] = (double) c[k];
    });
}

/* Seit 1.6.7: gemeinsame Handelstage von k Spalten: X (m x k, spaltenweise) oder NULL, filled (m x k, 0/1) und hat (k,
 * 0/1: Spalte hat filled) oder NULL, day (m) oder NULL, mode 1 auto / 2 nur filled / 3 all, regel wie simlev_c_ind_mask
 * -> mask (m, 0/1) */
SIMLEV_C_EXPORT int simlev_c_ind_mask_gemeinsam(const double* X, int64_t m, int64_t k, const int32_t* filled,
                                                const int32_t* hat, const double* day, int mode, int regel,
                                                int32_t* mask) {
    return cabi::run([&] {
        if (m < 0 || k < 0) cabi::badcall("ind_mask_gemeinsam: Laenge negativ");
        simlev::ind::trading_mask_gemeinsam(X, m, k, filled, hat, day, mode, regel, mask);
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

/* Seit 1.6.7 (indicator_signal.h): Signale von signal_volatility. x (n), handel (n, 0/1) oder NULL (alle Zeilen), nwin,
 * ppy (NaN: Standard der Vektorform), threshold, band, lag, tol (Gleichstandsregel 1, bis 1.6.6 0) -> buy, sell (n, 0/1),
 * nfehl (1; Zahl der fehlenden Renditen, oder NULL) */
SIMLEV_C_EXPORT int simlev_c_sig_cond(const double* x, int64_t n, const int32_t* handel, int nwin, double ppy,
                                      double threshold, double band, int64_t lag, double tol, int32_t* buy,
                                      int32_t* sell, int64_t* nfehl) {
    return cabi::run([&] {
        if (n < 0) cabi::badcall("sig_cond: Laenge negativ");
        simlev::ind::sig_volatility(x, n, handel, nwin, ppy, threshold, band, lag, tol, buy, sell, nfehl);
    });
}

/* Seit 1.6.7 (indicator_signal.h): Schwankung einer Anlage fuer tactical_rotation(weighting = "inverse_vol"). x (n),
 * handel (n, 0/1; Maske mit Regel positiv) oder NULL, nwin -> vol (n), neg (1: Zahl der Kurse < 0) */
SIMLEV_C_EXPORT int simlev_c_ind_rotvol(const double* x, int64_t n, const int32_t* handel, int nwin, double* vol,
                                        int64_t* neg) {
    return cabi::run([&] {
        if (n < 0) cabi::badcall("ind_rotvol: Laenge negativ");
        simlev::ind::rot_vol(x, n, handel, nwin, vol, neg);
    });
}

/* sharpe_test bis vor die Ziehungen (seit 1.6.7; research_core_impl.h, sharpe_delta): ra, rb (T), day (nd), par 8
 * (ppy oder NaN, method, stud, kern, prew, block oder NaN, regel, ident) -> out 9, aux 4, info 4 (block, fertig, code,
 * flags); cx: Warnungen der Verteilungsbausteine. Unpassende Argumente: Code 5 (BADCALL). */
SIMLEV_C_EXPORT int simlev_c_sharpe_delta(const double* ra, const double* rb, int64_t T, const double* day, int64_t nd,
                                          const double* par, double* out, double* aux, double* info, sl_ctx* cx) {
    return cabi::run([&] {
        double blk = 0.0;
        int fertig = 0, code = 0, flags = 0;
        if (!simlev::sharpe_delta(T, ra, rb, nd, day, par[0], (int) par[1], (int) par[2], (int) par[3], (int) par[4], par[5],
                                  (int) par[6], (int) par[7], out, aux, &blk, &fertig, &code, &flags, cx))
            cabi::badcall("sharpe_delta: Argumente passen nicht");
        info[0] = blk; info[1] = fertig; info[2] = code; info[3] = flags;
    });
}

/* sharpe_test, Wiederholungen (seit 1.6.7; sharpe_boot): Zustand rs (wird fortgeschrieben; Julia rechnet auf einer
 * Kopie), ra, rb (T), par 8 (stud, block, B, regel, d0, se, z, ppy) -> out 10 (9 Werte, Zahl der Stichproben ohne
 * Schwankung). */
SIMLEV_C_EXPORT int simlev_c_sharpe_boot(sl_rng* rs, const double* ra, const double* rb, int64_t T, const double* par,
                                         double* out, sl_ctx* cx) {
    return cabi::run([&] {
        int64_t nbad = 0;
        if (!(par[2] >= 0) || !simlev::sharpe_boot(T, ra, rb, (int) par[0], par[1], (int64_t) par[2], par + 4, (int) par[3],
                                                     rs, out, &nbad, cx))
            cabi::badcall("sharpe_boot: Argumente passen nicht");
        out[9] = (double) nbad;
    });
}

/* overfit_reality_check (seit 1.6.7; reality_check): Zustand rs, R (T x K spaltenweise), b (T), block (NaN = Standard),
 * B -> fbar (K), out 6 (p_rc, p_spa, p_spa_lower, p_spa_upper, best 1..K, block). */
SIMLEV_C_EXPORT int simlev_c_reality_check(sl_rng* rs, const double* R, int64_t T, int64_t K, const double* b,
                                           double block, int64_t B, double* fbar, double* out, sl_ctx* cx) {
    return cabi::run([&] {
        int32_t best = 0;
        double blk = 0.0;
        if (!simlev::reality_check(T, K, R, b, block, B, rs, fbar, out, &best, &blk, cx))
            cabi::badcall("reality_check: Argumente passen nicht");
        out[4] = best; out[5] = blk;
    });
}

/* tail_regression, Bootstrap (seit 1.6.7; tail_reg_boot): Zustand rs, y (n), X1 (n x p), tau (nq), est (p x nq), block,
 * B -> se, lo, hi (je p x nq), *n_failed. */
SIMLEV_C_EXPORT int simlev_c_tail_reg_boot(sl_rng* rs, const double* y, const double* X1, int64_t n, int64_t p,
                                           const double* tau, int64_t nq, const double* est, double block, int64_t B,
                                           double* se, double* lo, double* hi, int64_t* n_failed, sl_ctx* cx) {
    return cabi::run([&] {
        if (!simlev::tail_reg_boot(n, p, y, X1, nq, tau, est, block, B, rs, se, lo, hi, n_failed, cx))
            cabi::badcall("tail_reg_boot: Argumente passen nicht");
    });
}

/* tail_covar, Bootstrap (seit 1.6.7; covar_boot): Zustand rs, ys (n), Xa (n x na), M (n x m), q, block, B -> out (7 je
 * Anlage). */
SIMLEV_C_EXPORT int simlev_c_tail_covar_boot(sl_rng* rs, const double* ys, const double* Xa, int64_t n, int64_t na,
                                             const double* M, int64_t m, double q, double block, int64_t B, double* out,
                                             sl_ctx* cx) {
    return cabi::run([&] {
        if (!simlev::covar_boot(n, na, m, ys, Xa, M, q, block, B, rs, out, cx))
            cabi::badcall("tail_covar_boot: Argumente passen nicht");
    });
}

/* Hilfskerne seit 1.6.5 (research_core_impl.h, research_vec): op, x (nx), par (np) -> out (nout, gehoert dem
 * Aufrufer). Unpassende Abmessungen: Code 5 (BADCALL). Seit 1.6.7 cx (sl_ctx, darf NULL sein): Warnungen der
 * Verteilungsbausteine, die Julia danach wie bei den slc-Kernen ausgibt (SLib._finish). */
SIMLEV_C_EXPORT int simlev_c_research_vec(int op, const double* x, int64_t nx, const double* par, int64_t np,
                                          double* out, int64_t nout, sl_ctx* cx) {
    return cabi::run([&] {
        if (nx < 0 || np < 0 || nout < 0) cabi::badcall("research_vec: Laenge negativ");
        if (!simlev::research_vec(op, nx, x, np, par, nout, out, cx))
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
 * (an Ort und Stelle), p0 (k), filt, smooth, lB (Tn x k) -> *status 0 oder 1 (Fehler: Startwert verwerfen), *ll, *iter,
 * seit 1.6.7 *abbruch (1 = die Schleife endete an der Abbruchschranke) */
SIMLEV_C_EXPORT int simlev_c_hmm_em(const double* X, int64_t Tn, int64_t d, int64_t k, double* mu, double* S, double* A,
                                    double* p0, int64_t n_iter, double tol, const double* ridge, double* filt,
                                    double* smooth, double* lB, int32_t* status, double* ll, int64_t* iter,
                                    int32_t* abbruch) {
    return cabi::run([&] {
        if (Tn < 1 || d < 1 || k < 1) cabi::badcall("hmm_em: Abmessungen passen nicht");
        int it = 0, ab = 0;
        *status = simlev::hmm_em((int) Tn, (int) d, (int) k, X, mu, S, A, p0, (int) n_iter, tol, ridge, ll, filt, smooth,
                                 lB, &it, &ab);
        *iter = it;
        *abbruch = ab;
    });
}

/* Vorwaertssimulation von planning_goal() (seit 1.6.7; research_core_impl.h, goal_forward): Zustand rs (wird
 * fortgeschrieben; Julia rechnet auf einer Kopie), R S x K, grid (ng), cf (h), pol (h x ng), start, goal, wmin, n_sim,
 * p_dp -> terminal (n_sim), choice (h x n_sim), success (n_sim; 0/1, NA = INT_MIN), kz (3), *warn */
SIMLEV_C_EXPORT int simlev_c_goal_forward(sl_rng* rs, const double* R, int64_t S, int64_t K, const double* grid,
                                          int64_t ng, const double* cf, int64_t h, const int32_t* pol, double start,
                                          double goal, double wmin, int64_t n_sim, double p_dp, double* terminal,
                                          int32_t* choice, int32_t* success, double* kz, int32_t* warn, sl_ctx* cx) {
    return cabi::run([&] {
        int w = 0;
        if (!simlev::goal_forward(S, K, R, ng, grid, h, cf, pol, start, goal, wmin, n_sim, p_dp, rs, terminal, choice,
                                  success, kz, &w, cx))
            cabi::badcall("goal_forward: Argumente passen nicht");
        *warn = w;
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

/* ---- seit 1.6.7: Lots fuer den Start der Entnahme und Zugang zum Tarifkern ----
 * simlev_c_wd_lots: nl (na), units/price/vp hintereinander, wv (na), sv, tol; held (na) immer, n == NULL: nur held,
 * sonst n, basis, vp_out, group (Platz fuer sum(nl) + 1) und *nout (simlev::wd_lots).
 * simlev_c_wd_tariff_check: par (npar), x (nx Werte bzw. bei mode 3 nx x 5 spaltenweise), mode 1 ESt, 2 Soli, 3
 * Jahresabschluss (out nx x 25), 4 x nach § 32a, 5 Grenzsteuersatz (out nx), 6 Beispielwerte (out nx x 4). */
SIMLEV_C_EXPORT int simlev_c_wd_lots(const int32_t* nl, int64_t na, const double* units, const double* price,
                                     const double* vp, const double* wv, double sv, double tol, unsigned char* held,
                                     double* n, double* basis, double* vp_out, int32_t* group, int64_t* nout) {
    return cabi::run([&] {
        if (na < 0 || na > CABI_LOTS_MAX ||
            simlev::wd_lots((int) na, nl, units, price, vp, wv, sv, tol, held, n, basis, vp_out, group, nout) != 0)
            cabi::badcall("wd_lots: Abmessungen passen nicht");
    });
}

SIMLEV_C_EXPORT int simlev_c_wd_tariff_check(const double* par, int64_t npar, const double* x, int64_t nx, int64_t mode,
                                             double* out) {
    return cabi::run([&] {
        simlev::TariffCore TC;
        std::vector<double> p(par, par + (npar > 0 ? npar : 0));
        if (!TC.init(p) || !TC.on) cabi::badcall("Tarifparameter: falsche L\u00e4nge");
        if (nx < 0 || mode < 1 || mode > 6) cabi::badcall("wd_tariff_check: Abmessungen passen nicht");
        if (mode == 3) {
            double row[simlev::TR_N];
            for (int64_t i = 0; i < nx; i++) {
                double ks = 0.0;
                const double D = TC.close(x[i], x[i + nx], x[i + 2 * nx], x[i + 3 * nx], x[i + 4 * nx], SIMLEV_NA, row, ks);
                row[simlev::TR_YEAR] = SIMLEV_NA;
                for (int c = 0; c < (int) simlev::TR_N; c++) out[i + nx * c] = std::isnan(D) ? SIMLEV_NA : row[c];
            }
        } else if (mode == 6) {
            for (int64_t i = 0; i < nx; i++) {
                const double e = TC.income_tax(x[i]);
                out[i] = e; out[i + nx] = TC.soli(e); out[i + 2 * nx] = x[i] > 0 ? e / x[i] * 100 : SIMLEV_NA;
                out[i + 3 * nx] = TC.marginal(x[i]);
            }
        } else {
            for (int64_t i = 0; i < nx; i++)
                out[i] = mode == 1 ? TC.income_tax(x[i]) : mode == 2 ? TC.soli(x[i]) : mode == 4 ? TC.x_of(x[i])
                                                                                            : TC.marginal(x[i]);
        }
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
