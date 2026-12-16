/* core/cabi_iho.h – Rahmen der C-ABI-Bindung für Julia: Fehler- und Abbruchbehandlung, Felder und Matrizen,
 * Wirtsmakros der geteilten Kerne (simlev_host). Eingebunden von core/cabi_<ber>.cpp (je Bereich die exportierten
 * Funktionen simlev_c_*). Beschreibung der Schnittstelle: Kopfkommentar von core/cabi_iho.cpp. */
#ifndef CABI_IHO_H
#define CABI_IHO_H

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

#include "slc_gkx_internal.h"   /* SlcCNum: Zahlen in Meldungen mit Dezimalpunkt (seit 1.7.0) */

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */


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

/* Matrixsicht (spaltenweise): Zeilenzahl als int64_t (Datenlaenge), Spaltenzahl als int */
struct Mat {
    double* ptr;
    int64_t nr;
    int nc;
    double& operator()(idx_t i, idx_t j) const { return ptr[i + (idx_t) nr * j]; }
    int64_t nrow() const { return nr; }
    int ncol() const { return nc; }
    double* begin() const { return ptr; }
    double* end() const { return ptr + (idx_t) nr * nc; }
};

inline Vec vec(const double* p, idx_t n) { Vec v = {const_cast<double*>(p), n}; return v; }
inline IVec ivec(const int* p, idx_t n) { IVec v = {const_cast<int*>(p), n}; return v; }
inline Mat mat(const double* p, int64_t nr, int nc) { Mat m = {const_cast<double*>(p), nr, nc}; return m; }

struct KernelError {
    char msg[2048];
};
struct BadCall {
    char msg[512];
};
struct Interrupted {};

/* Abbruchhaken des Hosts (seit 1.7.0): != 0 bei Benutzerabbruch. Ein Zeiger fuer den Prozess, gesetzt beim Laden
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
    Mat mat(int64_t nr, int nc) {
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

/* Bindungen je Rechenart der Research-Koepfe (core/cabi_<ber>.cpp): negative Laenge oder
 * NULL bei Laenge > 0 ist Code 5 (BADCALL) mit dem Namen der Bindung (mit_x false: Rechenart ohne Feld x); f() legt
 * par[] aus den benannten Argumenten an und rechnet, false (Rechnung scheitert) ist Code 5 mit der Meldung
 * "<Name der Bindung>: Abmessungen passen nicht". */
template <class F> int rv_run(const char* name, int /* op */, bool mit_x, const double* x, int64_t nx, double* out,
                              int64_t nout, F f) {
    return run([&] {
        if (nx < 0 || nout < 0) badcall("%s: Laenge negativ", name);
        if (mit_x && ((nx > 0 && !x) || (nout > 0 && !out)))
            badcall("%s: Feld NULL bei Laenge > 0 (x %lld, out %lld Werte)", name, (long long) nx, (long long) nout);
        if (!mit_x && nout > 0 && !out)
            badcall("%s: Feld NULL bei Laenge > 0 (out %lld Werte)", name, (long long) nout);
        if (!f()) badcall("%s: Abmessungen passen nicht", name);
    });
}

}  // namespace cabi

/* ---------------------------------------------------------------------------
 * C-ABI als Host der gemeinsamen Kerne (Schnittstelle in slk_iho_core.h)
 * ------------------------------------------------------------------------- */
namespace simlev_host {

typedef cabi::Vec NumVec;
typedef cabi::IVec IntVec;
typedef cabi::Mat NumMat;

}  // namespace simlev_host

#define SIMLEV_NA (simlev_na_real())
#define SIMLEV_FAIL cabi::fail
#define SIMLEV_CHECK_INTERRUPT() cabi::check_interrupt()   /* seit 1.7.0 Abbruchhaken (bis 1.6.6 ohne Wirkung) */
#define SIMLEV_NUM(...) cabi::alloc().num(__VA_ARGS__)
#define SIMLEV_MATRIX(...) cabi::alloc().mat(__VA_ARGS__)
#define SIMLEV_COPY(...) cabi::alloc().copy(__VA_ARGS__)
#define SIMLEV_COPY_VEC(...) cabi::alloc().copy(__VA_ARGS__)
#define SIMLEV_SET_FLAG(v, name, f) cabi::alloc().set_flag(f)
#define SIMLEV_DONE(v) (v)
#define SIMLEV_LIST(...) std::make_tuple(__VA_ARGS__)

/* Indikatorbibliothek (seit 1.6.6): Sicht des Bestands (roll_mean_core, roll_cov_core) auf einen Abschnitt */
#define SIMLEV_IND_VIEW(p, n) (cabi::vec((p), (cabi::idx_t) (n)))
#define SIMLEV_IND_PTR(r) ((r).ptr)

#endif
