/*
 * python/src/_ext_common.h -- gemeinsame Hilfen der Python-Huellen von simlev._ext
 *
 * Jede Huelle (_ext_<kern>.cpp) nimmt ihre Felder ueber das
 * Buffer-Protokoll entgegen (numpy-Arrays float64 bzw. int32, zusammenhaengend;
 * keine numpy-Header) und ruft die gemeinsame Kernfunktion (core/<datei>_impl.h,
 * Kopie in src/core/) mit den Sichten ext::Vec/ext::IVec/ext::Mat auf. Am Ende dieser Datei
 * steht Python als Host der Kerne (Schnittstelle in slk_iho_core.h; Gegenstueck zu
 * "R als Host der gemeinsamen Kerne" in r/src/simlev_capi.h):
 *
 *   SIMLEV_FAIL             -> ext::fail: KernelError, in ext::run() zu ValueError mit
 *                              dem Text des Kerns (die Python-Seite macht daraus die
 *                              Fehlerklasse des reinen Python-Kerns)
 *   SIMLEV_CHECK_INTERRUPT  -> PyErr_CheckSignals(); bei Abbruch KeyboardInterrupt (bzw.
 *                              die Ausnahme des Signal-Handlers). Nur dort, wo auch R den
 *                              Benutzerabbruch prueft; der Kern laeuft dann mit
 *                              gehaltener GIL (ext::run(f, false)).
 *   SIMLEV_NUM/MATRIX/COPY  -> Speicher je Thread (ext::Alloc), vor jedem Kern geleert;
 *                              die Huelle kopiert die Ergebnisse danach in Python-Objekte
 *
 * Die frueheren Kerne mit Zufallszahlen (Bootstrap, truncnorm mit der
 * C-Nachbildung von R's RNG in _rng_r.c) sind seit 1.0.0 entfallen; Zufall zieht nur
 * noch die C-Bibliothek slc (_ext_*.cpp).
 *
 * Ohne Abbruchpruefung geben die Huellen die GIL waehrend der Rechnung frei. Die
 * Tagesengine (_ext_sim.cpp, core/slk_sim_engine.h) hat eigenen Zustand und braucht nur diese Makros.
 *
 * Die Huellen pruefen Typ, Laenge und Beschreibbarkeit der Puffer (Schutz vor
 * Fehlaufrufen); fachliche Pruefungen und Umwandlungen wie in R macht die
 * aufrufende Python-Funktion vorher, mit denselben Meldungen wie R.
 */
#ifndef SIMLEV_EXT_COMMON_H
#define SIMLEV_EXT_COMMON_H

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <climits>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <deque>
#include <new>
#include <tuple>
#include <cstring>
#include <vector>

#include "core/slk_iho_core.h"
#include "core/slc_gkx_internal.h"   /* SlcCNum: Zahlen in Meldungen mit Dezimalpunkt (seit 1.7.0) */

namespace ext {

/* Puffer mit automatischer Freigabe */
struct Buf {
    Py_buffer view;
    bool held = false;
    Py_ssize_t n = 0;          /* Anzahl Elemente */
    Buf() { std::memset(&view, 0, sizeof view); }
    ~Buf() { if (held) PyBuffer_Release(&view); }
    Buf(const Buf&) = delete;
    Buf& operator=(const Buf&) = delete;
    double* d() const { return static_cast<double*>(view.buf); }
    int* i() const { return static_cast<int*>(view.buf); }
};

inline bool is_double_format(const char* f) {
    return std::strcmp(f, "d") == 0 || std::strcmp(f, "=d") == 0 || std::strcmp(f, "@d") == 0 ||
           std::strcmp(f, "<d") == 0;
}
inline bool is_int32_format(const char* f) {
    if (std::strcmp(f, "i") == 0 || std::strcmp(f, "=i") == 0 || std::strcmp(f, "@i") == 0 ||
        std::strcmp(f, "<i") == 0) return true;
    return sizeof(long) == 4 && (std::strcmp(f, "l") == 0 || std::strcmp(f, "=l") == 0 || std::strcmp(f, "@l") == 0);
}

/* Puffer holen: double (kind 'd') oder int32 (kind 'i'), zusammenhaengend; len >= 0: Laenge pruefen. Laenge b.n als
 * Py_ssize_t ohne 32-Bit-Grenze (die Kerne nehmen Laengen als int64_t) */
inline bool get(PyObject* obj, Buf& b, char kind, bool writable, const char* fn, const char* name,
                Py_ssize_t len = -1) {
    int flags = PyBUF_C_CONTIGUOUS | PyBUF_FORMAT | (writable ? PyBUF_WRITABLE : 0);
    if (PyObject_GetBuffer(obj, &b.view, flags) < 0) return false;
    b.held = true;
    const char* fmt = b.view.format ? b.view.format : "B";
    const bool okt = kind == 'd' ? (b.view.itemsize == (Py_ssize_t) sizeof(double) && is_double_format(fmt))
                                 : (b.view.itemsize == 4 && is_int32_format(fmt));
    if (!okt) {
        PyErr_Format(PyExc_TypeError, "%s: '%s' muss ein %s-Puffer sein.", fn, name,
                     kind == 'd' ? "double" : "int32");
        return false;
    }
    b.n = b.view.len / b.view.itemsize;
    if (len >= 0 && b.n != len) {
        PyErr_Format(PyExc_ValueError, "%s: '%s' muss die L%snge %zd haben (erhalten: %zd).", fn, name,
                     "\303\244", len, b.n);
        return false;
    }
    return true;
}

/* Sichten fuer die Kernvorlagen: gleicher Aufbau und gleiche Zugriffe wie sl::Vec und
 * sl::NumMat in r/src/simlev_capi.h (Zeiger, Laenge bzw. Zeilen- und Spaltenzahl,
 * Matrizen spaltenweise), damit die Vorlagen in R und Python gleich uebersetzt werden. */
template <class T> struct VecT {
    void* sexp;
    T* ptr;
    Py_ssize_t len;
    T& operator[](Py_ssize_t i) const { return ptr[i]; }
    Py_ssize_t size() const { return len; }
    T* begin() const { return ptr; }
    T* end() const { return ptr + len; }
};
typedef VecT<double> Vec;
typedef VecT<int> IVec;

/* Zeilenzahl als int64_t (Datenlaenge), Spaltenzahl als int */
struct Mat {
    void* sexp;
    double* ptr;
    int64_t nr;
    int nc;
    double& operator()(Py_ssize_t i, Py_ssize_t j) const { return ptr[i + (Py_ssize_t) nr * j]; }
    int64_t nrow() const { return nr; }
    int ncol() const { return nc; }
    double* begin() const { return ptr; }
    double* end() const { return ptr + (Py_ssize_t) nr * nc; }
};

inline Vec vec(const Buf& b) { Vec v = {nullptr, b.d(), b.n}; return v; }
inline IVec ivec(const Buf& b) { IVec v = {nullptr, b.i(), b.n}; return v; }
inline Mat mat(const Buf& b, int64_t nr, int nc) { Mat m = {nullptr, b.d(), nr, nc}; return m; }

/* Felder in vom Aufrufer bereitgestellte Puffer kopieren */
inline void put(const Buf& out, const double* p, Py_ssize_t n) {
    for (Py_ssize_t k = 0; k < n; k++) out.d()[k] = p[k];
}

/* Fehler und Abbruch der Kerne (H::fail, H::check_interrupt), in den Huellen gefangen */
struct KernelError {
    char msg[2048];
};
struct Interrupted {};

/* SIMLEV_FAIL: Format und Argumente wie stop() in R (Texte aus den Kernen) */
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
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

/* SIMLEV_CHECK_INTERRUPT: mit gehaltener GIL direkt (run(..., false)); laeuft der Kern ohne GIL
 * (run mit release_gil, seit 1.8.2 auch Kerne mit Abbruchpruefung), wird sie fuer die Abfrage kurz genommen,
 * wie in py_interrupted_nogil (_ext_slc_hull.h). Die Ausnahme (KeyboardInterrupt) bleibt gesetzt. */
inline void check_interrupt() {
    if (PyGILState_Check()) {
        if (PyErr_CheckSignals() != 0) throw Interrupted();
        return;
    }
    PyGILState_STATE g = PyGILState_Ensure();
    const int r = PyErr_CheckSignals();
    PyGILState_Release(g);
    if (r != 0) throw Interrupted();
}

/* Ergebnisfelder der Kerne (SIMLEV_NUM, SIMLEV_MATRIX, SIMLEV_COPY ...): C++-Speicher je
 * Thread, vor jedem Kernaufruf und nach einem Fehler des Kerns geleert (ext::run); die Huelle kopiert die
 * Ergebnisse danach in Python-Objekte. Ohne GIL nutzbar. */
struct Alloc {
    std::deque<std::vector<double>> store;
    bool flag = false, has_flag = false;
    void reset() {
        store.clear();
        flag = has_flag = false;
    }
    Vec num(Py_ssize_t n, double fill = 0.0) {
        store.emplace_back((std::size_t) n, fill);
        Vec v = {nullptr, store.back().data(), n};
        return v;
    }
    Mat mat(int64_t nr, int nc) {
        store.emplace_back((std::size_t) nr * (std::size_t) nc, 0.0);
        Mat m = {nullptr, store.back().data(), nr, nc};
        return m;
    }
    template <class It> Vec copy(It first, It last) {
        store.emplace_back(first, last);
        Vec v = {nullptr, store.back().data(), (Py_ssize_t) store.back().size()};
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

/* Ausnahme eines Kerns in Python umsetzen (ValueError mit dem Text bzw. KeyboardInterrupt) */
inline void set_kernel_error(const KernelError& e) {
    PyObject* msg = PyUnicode_DecodeUTF8(e.msg, (Py_ssize_t) std::strlen(e.msg), "replace");
    if (msg) {
        PyErr_SetObject(PyExc_ValueError, msg);
        Py_DECREF(msg);
    }
}
inline void set_interrupted() {
    if (!PyErr_Occurred()) PyErr_SetNone(PyExc_KeyboardInterrupt);
}

/* Kern ausfuehren: f() ohne GIL (release_gil) bzw. mit GIL (Kerne mit Abbruchpruefung);
 * Ausnahmen des Kerns in Python-Fehler umsetzen. true, wenn alles in Ordnung ist. */
template <class F> bool run(F f, bool release_gil = true) {
    int st = 0;
    KernelError ke;
    ke.msg[0] = '\0';
    alloc().reset();
    PyThreadState* ts = release_gil ? PyEval_SaveThread() : nullptr;
    try {
        f();
    } catch (const KernelError& e) {
        ke = e;
        st = 1;
    } catch (const Interrupted&) {
        st = 2;
    } catch (const std::bad_alloc&) {
        st = 3;
    } catch (...) {
        st = 4;
    }
    if (ts) PyEval_RestoreThread(ts);
    if (st != 0) alloc().reset();
    switch (st) {
    case 0: return true;
    case 1: set_kernel_error(ke); return false;
    case 2: set_interrupted(); return false;
    case 3: PyErr_NoMemory(); return false;
    default: PyErr_SetString(PyExc_RuntimeError, "simlev._ext: unbekannte C++-Ausnahme im Kern"); return false;
    }
}

/* Auslass (Kernvertrag Regel 6) fuer ein bytearray mit float64-Werten: jedes fehlende double bekommt das eine
 * Bitmuster (sl_na_auslass); bytearray ist untypisiert, die Huelle des Moduls laesst es daher aus */
inline void doubles_aus(PyObject* ba) {
    if (ba && PyByteArray_Check(ba))
        sl_na_auslass(reinterpret_cast<double*>(PyByteArray_AS_STRING(ba)), (int64_t) (PyByteArray_GET_SIZE(ba) / 8));
}

/* Neues float64-Feld als bytearray (mit 0 gefuellt); Python macht daraus np.frombuffer(...) */
inline PyObject* new_doubles(Py_ssize_t n, double** ptr) {
    if (n > PY_SSIZE_T_MAX / (Py_ssize_t) sizeof(double)) return PyErr_NoMemory();   /* n * 8 ohne Ueberlauf */
    PyObject* ba = PyByteArray_FromStringAndSize(nullptr, n * (Py_ssize_t) sizeof(double));
    if (!ba) return nullptr;
    *ptr = reinterpret_cast<double*>(PyByteArray_AS_STRING(ba));
    for (Py_ssize_t k = 0; k < n; k++) (*ptr)[k] = 0.0;
    return ba;
}

/* Bindungen je Rechenart der Research-Koepfe (python/src/_ext_<ber>.cpp): x (double-Puffer,
 * lesend; ox nullptr: Rechenart ohne x) und out (double-Puffer, schreibbar, Laenge vom Aufrufer) holen, f(nx, x, nout,
 * out) legt par[] aus den benannten Argumenten an und rechnet ohne GIL; false (Rechnung scheitert) ist die
 * Meldung "<Name der Bindung>: Abmessungen passen nicht" (ValueError). Rueckgabe None. */
template <class F> PyObject* rv_call(const char* fn, int /* op */, PyObject* ox, PyObject* oout, F f) {
    Buf x, out;
    if ((ox && !get(ox, x, 'd', false, fn, "x")) || !get(oout, out, 'd', true, fn, "out")) return nullptr;
    bool ok = true;
    const double* xp = ox ? (const double*) x.d() : nullptr;
    if (!run([&] { ok = f((int64_t) x.n, xp, (int64_t) out.n, out.d()); })) return nullptr;
    if (!ok) {
        PyErr_Format(PyExc_ValueError, "%s: Abmessungen passen nicht", fn);
        return nullptr;
    }
    Py_RETURN_NONE;
}

}  // namespace ext

/* Python als Host der gemeinsamen Kerne (Schnittstelle in slk_iho_core.h; Gegenstueck
 * zum Abschnitt "R als Host der gemeinsamen Kerne" in r/src/simlev_capi.h) */
namespace simlev_host {
typedef ext::Vec NumVec;
typedef ext::IVec IntVec;
typedef ext::Mat NumMat;
}  // namespace simlev_host

#define SIMLEV_NA (simlev_na_real())
#define SIMLEV_FAIL ext::fail
#define SIMLEV_CHECK_INTERRUPT() ext::check_interrupt()
#define SIMLEV_NUM(...) ext::alloc().num(__VA_ARGS__)
#define SIMLEV_MATRIX(...) ext::alloc().mat(__VA_ARGS__)
#define SIMLEV_COPY(...) ext::alloc().copy(__VA_ARGS__)
#define SIMLEV_COPY_VEC(...) ext::alloc().copy(__VA_ARGS__)
#define SIMLEV_SET_FLAG(v, name, f) ext::alloc().set_flag(f)
#define SIMLEV_DONE(v) (v)
#define SIMLEV_LIST(...) std::make_tuple(__VA_ARGS__)

/* Methodentabellen der Huellen (je Datei eine, zusammengefuehrt in _ext.cpp) */
extern "C" PyMethodDef simlev_ext_gel_methods[];   /* _ext_gel.cpp */
extern "C" PyMethodDef simlev_ext_gpa_methods[];   /* _ext_gpa.cpp */
extern "C" PyMethodDef simlev_ext_gnu_methods[];   /* _ext_gnu.cpp */
extern "C" PyMethodDef simlev_ext_gfe_methods[];   /* _ext_gfe.cpp */
extern "C" PyMethodDef simlev_ext_gsp_methods[];   /* _ext_gsp.cpp */
extern "C" PyMethodDef simlev_ext_gla_methods[];   /* _ext_gla.cpp */
extern "C" PyMethodDef simlev_ext_gop_methods[];   /* _ext_gop.cpp */
extern "C" PyMethodDef simlev_ext_gka_methods[];   /* _ext_gka.cpp */
extern "C" PyMethodDef simlev_ext_gre_methods[];   /* _ext_gre.cpp */
extern "C" PyMethodDef simlev_ext_gzu_methods[];   /* _ext_gzu.cpp */
extern "C" PyMethodDef simlev_ext_gfm_methods[];   /* _ext_gfm.cpp */
extern "C" PyMethodDef simlev_ext_kon_methods[];   /* _ext_kon.cpp */
extern "C" PyMethodDef simlev_ext_idx_methods[];   /* _ext_idx.cpp */
extern "C" PyMethodDef simlev_ext_ind_methods[];   /* _ext_ind.cpp */
extern "C" PyMethodDef simlev_ext_sim_methods[];   /* _ext_sim.cpp */
extern "C" PyMethodDef simlev_ext_sim_research_methods[];   /* _ext_sim_research.cpp */
extern "C" PyMethodDef simlev_ext_aus_methods[];   /* _ext_aus.cpp */
extern "C" PyMethodDef simlev_ext_gmo_methods[];   /* _ext_gmo.cpp */
extern "C" PyMethodDef simlev_ext_boo_methods[];   /* _ext_boo.cpp */
extern "C" PyMethodDef simlev_ext_boo_research_methods[];   /* _ext_boo_research.cpp */
extern "C" PyMethodDef simlev_ext_stu_methods[];   /* _ext_stu.cpp */
extern "C" PyMethodDef simlev_ext_abh_methods[];   /* _ext_abh.cpp */
extern "C" PyMethodDef simlev_ext_reg_methods[];   /* _ext_reg.cpp */
extern "C" PyMethodDef simlev_ext_por_methods[];   /* _ext_por.cpp */
extern "C" PyMethodDef simlev_ext_por_research_methods[];   /* _ext_por_research.cpp */
extern "C" PyMethodDef simlev_ext_tak_methods[];   /* _ext_tak.cpp */
extern "C" PyMethodDef simlev_ext_ent_methods[];   /* _ext_ent.cpp */
extern "C" PyMethodDef simlev_ext_ent_research_methods[];   /* _ext_ent_research.cpp */
extern "C" PyMethodDef simlev_ext_pla_methods[];   /* _ext_pla.cpp */
extern "C" PyMethodDef simlev_ext_pla_research_methods[];   /* _ext_pla_research.cpp */
extern "C" PyMethodDef simlev_ext_sze_methods[];   /* _ext_sze.cpp */
extern "C" PyMethodDef simlev_ext_ueb_methods[];   /* _ext_ueb.cpp */
extern "C" PyMethodDef simlev_ext_ueb_research_methods[];   /* _ext_ueb_research.cpp */
extern "C" PyMethodDef simlev_ext_dsh_methods[];   /* _ext_dsh.cpp */
extern "C" PyMethodDef simlev_ext_iau_methods[];   /* _ext_iau.cpp */
extern "C" PyMethodDef simlev_ext_prn_methods[];   /* _ext_prn.cpp */

#endif
