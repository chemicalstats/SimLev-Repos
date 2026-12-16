/* python/src/_ext_abh.cpp -- Hüllen des Bereichs ABH im Modul simlev._ext (Methodentabelle simlev_ext_abh_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_por_research.h mit allen Research-Koepfen: die hier nicht gerufenen statischen Kerne bleiben ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_por_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif
#include "_ext_slc_hull.h"   // py_warn (seit 1.7.0)

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_abh_research.h), je Rechenart bzw. Unterform
// eine Funktion mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _abh_dependence.py,
// _abh_vine.py und _abh_scenarios.py)
// ---------------------------------------------------------------------------

namespace {

// abh_qr_scale(x, n, p, intercept, out): .qr_scale (op 23): x = X (n x p, spaltenweise), intercept 0/1 -> out n p + 2 p
// (Z, m, s; qr_scale_p)
PyObject* py_abh_qr_scale(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, p, intercept;
    if (!PyArg_ParseTuple(args, "OdddO:abh_qr_scale", &ox, &n, &p, &intercept, &oout)) return nullptr;
    const double par[3] = {n, p, intercept};
    return ext::rv_call("abh_qr_scale", 23, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_23(nx, x, 3, par, nout, out, nullptr);
    });
}

// abh_qr_unscale(x, p, intercept, out): .qr_unscale (op 24): x = (g, m, s) je p, intercept 0/1 -> out p (qr_unscale_p)
PyObject* py_abh_qr_unscale(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double p, intercept;
    if (!PyArg_ParseTuple(args, "OddO:abh_qr_unscale", &ox, &p, &intercept, &oout)) return nullptr;
    const double par[2] = {p, intercept};
    return ext::rv_call("abh_qr_unscale", 24, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_24(nx, x, 2, par, nout, out, nullptr);
    });
}

// abh_dep_rollcor(x, n, d, w, regel, out): Rollierende Korrelation von dependence_analysis (op 48): x = X (n x d),
// Fenster w, regel 0/1 -> out n d (d - 1) / 2 + 1 (je Paar die Reihe, zuletzt die Zahl der Fenster ohne Schwankung;
// rv_dep_rollcor)
PyObject* py_abh_dep_rollcor(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, d, w, regel;
    if (!PyArg_ParseTuple(args, "OddddO:abh_dep_rollcor", &ox, &n, &d, &w, &regel, &oout)) return nullptr;
    const double par[4] = {n, d, w, regel};
    return ext::rv_call("abh_dep_rollcor", 48, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_48(nx, x, 4, par, nout, out, nullptr);
    });
}

// abh_dep_block(x, n, d, regel, out): Pruefung auf Schwankung und Blocklaenge von dependence_analysis (op 49): x = X (n
// x d), regel 0 -> out d + 1 (Merker je Spalte, Blocklaenge; rv_dep_block)
PyObject* py_abh_dep_block(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, d, regel;
    if (!PyArg_ParseTuple(args, "OdddO:abh_dep_block", &ox, &n, &d, &regel, &oout)) return nullptr;
    const double par[3] = {n, d, regel};
    return ext::rv_call("abh_dep_block", 49, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_49(nx, x, 3, par, nout, out, nullptr);
    });
}

// abh_tail_covar(x, n, na, m, q, B, out): tail_covar (op 50): x = (ys (n), Xa (n x na), M (n x m)), Quantil q, B 0 ->
// out na (8 + 3 n) (rv_tail_covar)
PyObject* py_abh_tail_covar(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, na, m, q, B;
    if (!PyArg_ParseTuple(args, "OdddddO:abh_tail_covar", &ox, &n, &na, &m, &q, &B, &oout)) return nullptr;
    const double par[5] = {n, na, m, q, B};
    return ext::rv_call("abh_tail_covar", 50, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_50(nx, x, 5, par, nout, out, nullptr);
    });
}

// abh_pobs(x, out): .pobs (op 58 Art 0): rank(x, "average") / (n + 1), NA zuletzt -> out nx
PyObject* py_abh_pobs(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:abh_pobs", &ox, &oout)) return nullptr;
    const double par[1] = {0};
    return ext::rv_call("abh_pobs", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_0(nx, x, 1, par, nout, out);
    });
}

// abh_threshold(x, s, below, out): Vergleich mit einer Schwelle (op 58 Art 1): s, below 0 (x >= s) / 1 (x < s) -> out
// nx (1, 0, NA)
PyObject* py_abh_threshold(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double s, below;
    if (!PyArg_ParseTuple(args, "OddO:abh_threshold", &ox, &s, &below, &oout)) return nullptr;
    const double par[3] = {1, s, below};
    return ext::rv_call("abh_threshold", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_1(nx, x, 3, par, nout, out);
    });
}

// abh_cut_code(x, n, nb, right, include_lowest, out): cut(x, breaks) als Code (op 58 Art 2): x = (Werte (n), Grenzen
// (nb)), right 0/1, include_lowest 0/1 -> out n (Code 0 = NA)
PyObject* py_abh_cut_code(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, nb, right, include_lowest;
    if (!PyArg_ParseTuple(args, "OddddO:abh_cut_code", &ox, &n, &nb, &right, &include_lowest, &oout)) return nullptr;
    const double par[5] = {2, n, nb, right, include_lowest};
    return ext::rv_call("abh_cut_code", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_2(nx, x, 5, par, nout, out);
    });
}

// abh_class_rows(x, nl, out): Zeilen je Klasse 1..nl (op 58 Art 3, Code 0 = NA zaehlt nicht) -> out nl
PyObject* py_abh_class_rows(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double nl;
    if (!PyArg_ParseTuple(args, "OdO:abh_class_rows", &ox, &nl, &oout)) return nullptr;
    const double par[2] = {3, nl};
    return ext::rv_call("abh_class_rows", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_3(nx, x, 2, par, nout, out);
    });
}

// abh_qr_sd(x, out): max(sd(y), 1e-12) wie R (op 58 Art 4) -> out 1
PyObject* py_abh_qr_sd(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:abh_qr_sd", &ox, &oout)) return nullptr;
    const double par[1] = {4};
    return ext::rv_call("abh_qr_sd", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_4(nx, x, 1, par, nout, out);
    });
}

// abh_tail_block(x, out): min(max(2, Blocklaenge von |y - mean(y)|), n / 10) (op 58 Art 5) -> out 1
PyObject* py_abh_tail_block(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:abh_tail_block", &ox, &oout)) return nullptr;
    const double par[1] = {5};
    return ext::rv_call("abh_tail_block", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_5(nx, x, 1, par, nout, out);
    });
}

// abh_log_diff(x, nr, nc, diff, out): log(M) bzw. diff(log(M)) je Spalte (op 58 Art 6): x = M (nr x nc), diff 0/1 ->
// out nr nc bzw. (nr - 1) nc
PyObject* py_abh_log_diff(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double nr, nc, diff;
    if (!PyArg_ParseTuple(args, "OdddO:abh_log_diff", &ox, &nr, &nc, &diff, &oout)) return nullptr;
    const double par[4] = {6, nr, nc, diff};
    return ext::rv_call("abh_log_diff", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_6(nx, x, 4, par, nout, out);
    });
}

// abh_vine_ic(x, ne, n, out): Vine (op 58 Art 8): x = (loglik (ne), Parameterzahl (ne)), n Beobachtungen -> out 4
// (loglik, Parameter, AIC, BIC)
PyObject* py_abh_vine_ic(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double ne, n;
    if (!PyArg_ParseTuple(args, "OddO:abh_vine_ic", &ox, &ne, &n, &oout)) return nullptr;
    const double par[3] = {8, ne, n};
    return ext::rv_call("abh_vine_ic", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_8(nx, x, 3, par, nout, out);
    });
}

// abh_bic_aic_order(x, m, out): copula_fit criterion bic_aic (op 58 Art 14): x = (AIC (m), BIC (m)) -> out m + 1 (1
// Unabhaengigkeit, dann order(AIC))
PyObject* py_abh_bic_aic_order(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double m;
    if (!PyArg_ParseTuple(args, "OdO:abh_bic_aic_order", &ox, &m, &oout)) return nullptr;
    const double par[2] = {14, m};
    return ext::rv_call("abh_bic_aic_order", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_14(nx, x, 2, par, nout, out);
    });
}

// abh_pct_returns(x, out): Renditen in Prozent 100 * expm1(x) (op 63 Art 5) -> out nx
PyObject* py_abh_pct_returns(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:abh_pct_returns", &ox, &oout)) return nullptr;
    const double par[1] = {5};
    return ext::rv_call("abh_pct_returns", 63, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_bcsc_5(nx, x, 1, par, nout, out);
    });
}

// abh_equal_w(n, out): gleiche Gewichte 1 / n (op 63 Art 7) -> out 1
PyObject* py_abh_equal_w(PyObject*, PyObject* args) {
    PyObject* oout;
    double n;
    if (!PyArg_ParseTuple(args, "dO:abh_equal_w", &n, &oout)) return nullptr;
    const double par[2] = {7, n};
    return ext::rv_call("abh_equal_w", 63, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_bcsc_7(0, nullptr, 2, par, nout, out);
    });
}

// abh_tau_cor(x, out): Korrelation aus Kendalls tau sin(pi x / 2) (op 63 Art 8) -> out nx
PyObject* py_abh_tau_cor(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:abh_tau_cor", &ox, &oout)) return nullptr;
    const double par[1] = {8};
    return ext::rv_call("abh_tau_cor", 63, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_bcsc_8(nx, x, 1, par, nout, out);
    });
}

}  // namespace

namespace {

bool need_len(const ext::Buf& b, Py_ssize_t len, const char* fn, const char* name) {
    if (b.n < len) {
        PyErr_Format(PyExc_ValueError, "%s: '%s' ist zu kurz (%zd statt mindestens %zd).", fn, name, b.n, len);
        return false;
    }
    return true;
}

/* Klasse-2-Größe aus einer 64-Bit-Quelle als int: Bereich wie int */
bool int_ok(Py_ssize_t v, const char* fn, const char* arg) {
    if (v >= -2147483647 - 1 && v <= 2147483647) return true;
    PyErr_Format(PyExc_ValueError, "interner Fehler: %s: %s = %zd außerhalb [-2147483648, 2147483647]", fn, arg, v);
    return false;
}

bool mat_dims(const ext::Buf& b, Py_ssize_t nr, int nc, const char* fn, const char* name) {
    if (nr < 0 || nc < 0 || nr * nc != b.n) {
        PyErr_Format(PyExc_ValueError, "%s: '%s' passt nicht zu %zd x %d.", fn, name, nr, nc);
        return false;
    }
    return true;
}

// wf_windows(R, n, N, day, cols, nb_ptr, nb_idx, par, rows, sel, val, tl) -> (nw, n_flat, n_val, code, wo) (seit 1.7.0):
// cols int32 N, nb_ptr double (nres + 1) und nb_idx int32 oder None, par 10 (train, test, step, anchored, metric, corr,
// nres, tol, regel, art); rows None: nur zaehlen, sonst rows int32 nw x 3, sel int32 nw, val nw x 8, tl int32 N mit
// nw = Laenge von sel (Platz); mit Abbruchpruefung (GIL gehalten)
bool warn_ctx(const sl_ctx& cx);   // Warnungen des Kontexts (unten)

PyObject* r_qreg(PyObject*, PyObject* args) {
    PyObject *oy, *oX, *ob0;
    Py_ssize_t n;
    int p, maxit;
    double tau, sc, tol;
    const char* fn = "quantile_reg_core";
    if (!PyArg_ParseTuple(args, "OOnidOddi:quantile_reg_core", &oy, &oX, &n, &p, &tau, &ob0, &sc, &tol, &maxit))
        return nullptr;
    ext::Buf y, X, b0;
    if (!ext::get(oy, y, 'd', false, fn, "y") || !ext::get(oX, X, 'd', false, fn, "X") ||
        !mat_dims(X, n, p, fn, "X") || !ext::get(ob0, b0, 'd', false, fn, "beta0")) return nullptr;
    if (!need_len(y, n, fn, "y") || !need_len(b0, p, fn, "beta0")) return nullptr;
    ext::Vec beta = {nullptr, nullptr, 0};
    if (!ext::run([&] {
            beta = simlev::quantile_reg_core(ext::vec(y), ext::mat(X, n, p), tau, ext::vec(b0), sc, tol, maxit);
        })) return nullptr;
    const bool has_flag = ext::alloc().has_flag, flag = ext::alloc().flag;
    if (!has_flag) return Py_BuildValue("(OO)", Py_None, Py_False);      // p = 0: leeres Ergebnis ohne Attribut
    PyObject* ba = PyByteArray_FromStringAndSize(reinterpret_cast<const char*>(beta.ptr),
                                                 beta.len * (Py_ssize_t) sizeof(double));
    ext::alloc().reset();
    if (!ba) return nullptr;
    ext::doubles_aus(ba);
    return Py_BuildValue("(NO)", ba, flag ? Py_True : Py_False);
}

PyObject* r_kendall(PyObject*, PyObject* args) {
    PyObject *ox, *oy;
    const char* fn = "kendall_tau_core";
    if (!PyArg_ParseTuple(args, "OO:kendall_tau_core", &ox, &oy)) return nullptr;
    ext::Buf x, y;
    if (!ext::get(ox, x, 'd', false, fn, "x") || !ext::get(oy, y, 'd', false, fn, "y", x.n)) return nullptr;
    double r = 0.0;
    if (!ext::run([&] { r = simlev::kendall_tau_core(ext::vec(x), ext::vec(y)); })) return nullptr;
    return PyFloat_FromDouble(r);
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression. Zufallszustand als schreibbarer
// Puffer von 32 Byte (wie _ext_boo.cpp): Rechnung auf einer Kopie, Rueckschreiben nur bei Erfolg. Mit GIL
// (Abbruchpruefung je Wiederholung). Warnungen des Kontexts nach der Rechnung (py_warn).
// ---------------------------------------------------------------------------

struct State {
    Py_buffer view;
    bool held = false;
    State() { std::memset(&view, 0, sizeof view); }
    ~State() { if (held) PyBuffer_Release(&view); }
};

bool get_state(PyObject* o, State& st, sl_rng* r) {
    if (PyObject_GetBuffer(o, &st.view, PyBUF_C_CONTIGUOUS | PyBUF_WRITABLE) < 0) return false;
    st.held = true;
    if (st.view.len != 32) { PyErr_SetString(PyExc_TypeError, "interner Fehler: Zufallszustand muss 32 Byte haben"); return false; }
    std::memcpy(r->s, st.view.buf, 32);
    return true;
}

bool warn_ctx(const sl_ctx& cx) {
    for (int i = 0; i < cx.n_warn; i++)
        if (py_warn(cx.warn[i]) < 0) return false;
    return true;
}

// tail_reg_boot(state, y, X1, n, p, tau, est, par, se, lo, hi, info): X1 spaltenweise n x p, est p x nq, par (block, B),
// se/lo/hi p * nq, info 1 (n_failed)
PyObject* r_tail_reg_boot(PyObject*, PyObject* args) {
    PyObject *os, *oy, *oX, *otau, *oest, *opar, *ose, *olo, *ohi, *oinf;
    Py_ssize_t n;
    int p;
    const char* fn = "tail_reg_boot";
    if (!PyArg_ParseTuple(args, "OOOniOOOOOOO:tail_reg_boot", &os, &oy, &oX, &n, &p, &otau, &oest, &opar, &ose, &olo, &ohi,
                          &oinf)) return nullptr;
    State S;
    sl_rng r;
    ext::Buf y, X, tau, est, par, se, lo, hi, inf;
    if (!get_state(os, S, &r) || !ext::get(oy, y, 'd', false, fn, "y", n) || !ext::get(oX, X, 'd', false, fn, "X1") ||
        !mat_dims(X, n, p, fn, "X1") || !ext::get(otau, tau, 'd', false, fn, "tau")) return nullptr;
    const Py_ssize_t m = (Py_ssize_t) p * tau.n;
    if (!ext::get(oest, est, 'd', false, fn, "est", m) || !ext::get(opar, par, 'd', false, fn, "par", 2) ||
        !ext::get(ose, se, 'd', true, fn, "se", m) || !ext::get(olo, lo, 'd', true, fn, "lo", m) ||
        !ext::get(ohi, hi, 'd', true, fn, "hi", m) || !ext::get(oinf, inf, 'd', true, fn, "info", 1)) return nullptr;
    if (!(par.d()[1] >= 0)) { PyErr_SetString(PyExc_ValueError, "interner Fehler: tail_reg_boot B"); return nullptr; }
    bool ok = true;
    int64_t nf = 0;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::tail_reg_boot(n, p, y.d(), (int64_t) X.n, X.d(), (int64_t) tau.n, tau.d(), (int64_t) est.n,
                                       est.d(), par.d()[0], (int64_t) par.d()[1], &r, (int64_t) se.n, se.d(),
                                       (int64_t) lo.n, lo.d(), (int64_t) hi.n, hi.d(), &nf, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: tail_reg_boot%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    inf.d()[0] = (double) nf;
    std::memcpy(S.view.buf, r.s, 32);
    if (!warn_ctx(cx)) return nullptr;
    Py_RETURN_NONE;
}

// tail_covar_boot(state, ys, Xa, n, na, M, m, par, out): Xa spaltenweise n x na, M n x m (m = 0: leer), par (q, block,
// B), out 7 na
PyObject* r_tail_covar_boot(PyObject*, PyObject* args) {
    PyObject *os, *oy, *oX, *oM, *opar, *oout;
    Py_ssize_t n;
    int na, m;
    const char* fn = "tail_covar_boot";
    if (!PyArg_ParseTuple(args, "OOOniOiOO:tail_covar_boot", &os, &oy, &oX, &n, &na, &oM, &m, &opar, &oout)) return nullptr;
    State S;
    sl_rng r;
    ext::Buf y, X, M, par, out;
    if (!get_state(os, S, &r) || !ext::get(oy, y, 'd', false, fn, "ys", n) || !ext::get(oX, X, 'd', false, fn, "Xa") ||
        !mat_dims(X, n, na, fn, "Xa") || !ext::get(oM, M, 'd', false, fn, "M") ||
        !ext::get(opar, par, 'd', false, fn, "par", 3) || !ext::get(oout, out, 'd', true, fn, "out", (Py_ssize_t) 7 * na))
        return nullptr;
    if (m < 0 || M.n != n * m || !(par.d()[2] >= 1)) {
        PyErr_SetString(PyExc_ValueError, "interner Fehler: tail_covar_boot");
        return nullptr;
    }
    bool ok = true;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::covar_boot(n, na, m, y.d(), (int64_t) X.n, X.d(), (int64_t) M.n, M.d(), par.d()[0], par.d()[1],
                                    (int64_t) par.d()[2], &r, (int64_t) out.n, out.d(), &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: tail_covar_boot%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    std::memcpy(S.view.buf, r.s, 32);
    if (!warn_ctx(cx)) return nullptr;
    Py_RETURN_NONE;
}

}  // namespace

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_abh_cop.h"
#include "core/slc_abh_vine.h"

extern "C" {

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

static int fbuf(PyObject *o, Py_buffer *v, int writable, const char *what)
{ return hull_buf(o, v, writable, 8, "d", -1, what, 0); }

/* slc_cop_eval(fam, rot, par (2), u, v, what, nthreads, out) -> flag */
static PyObject *slc_cop_eval(PyObject *self, PyObject *args)
{
    PyObject *par, *u, *v, *out;
    int fam, rot, what, nt, st, flag = 0;
    Py_buffer bp, bu, bv, bo;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iiOOOiiO", &fam, &rot, &par, &u, &v, &what, &nt, &out)) return NULL;
    if (hull_buf(par, &bp, 0, 8, "d", 2, "par (float64, 2)", 0) < 0) return NULL;
    if (fbuf(u, &bu, 0, "u (float64)") < 0) { rel(&bp); return NULL; }
    if (fbuf(v, &bv, 0, "v (float64)") < 0) { rel(&bp); rel(&bu); return NULL; }
    if (fbuf(out, &bo, 1, "out (float64)") < 0) { rel(&bp); rel(&bu); rel(&bv); return NULL; }
    if (N(bu) != N(bv) || N(bu) != N(bo)) {
        rel(&bp); rel(&bu); rel(&bv); rel(&bo);
        PyErr_SetString(PyExc_ValueError, "interner Fehler: cop_eval Laengen");
        return NULL;
    }
    ctx_init(&cx);
    st = sl_cop_eval(&cx, fam, rot, N(bp), (const double *) bp.buf, N(bu), (const double *) bu.buf, N(bv),
                     (const double *) bv.buf, what, nt, (double *) bo.buf, &flag);
    rel(&bp); rel(&bu); rel(&bv); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    return PyBool_FromLong(flag);
}

/* slc_cop_loglik(fam, rot, par, u, v, nthreads) -> Summe */
static PyObject *slc_cop_loglik(PyObject *self, PyObject *args)
{
    PyObject *par, *u, *v;
    int fam, rot, nt, st;
    double ll = 0;
    Py_buffer bp, bu, bv;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iiOOOi", &fam, &rot, &par, &u, &v, &nt)) return NULL;
    if (hull_buf(par, &bp, 0, 8, "d", 2, "par (float64, 2)", 0) < 0) return NULL;
    if (fbuf(u, &bu, 0, "u (float64)") < 0) { rel(&bp); return NULL; }
    if (fbuf(v, &bv, 0, "v (float64)") < 0) { rel(&bp); rel(&bu); return NULL; }
    if (N(bu) != N(bv)) {
        rel(&bp); rel(&bu); rel(&bv);
        PyErr_SetString(PyExc_ValueError, "interner Fehler: cop_loglik Laengen");
        return NULL;
    }
    ctx_init(&cx);
    st = sl_cop_loglik(&cx, fam, rot, N(bp), (const double *) bp.buf, N(bu), (const double *) bu.buf, N(bv),
                       (const double *) bv.buf, nt, &ll);
    rel(&bp); rel(&bu); rel(&bv);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(ll);
}

/* slc_cop_tau(fam, rot, par) -> tau */
static PyObject *slc_cop_tau(PyObject *self, PyObject *args)
{
    PyObject *par;
    int fam, rot, st;
    double t = 0;
    Py_buffer bp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iiO", &fam, &rot, &par)) return NULL;
    if (hull_buf(par, &bp, 0, 8, "d", 2, "par (float64, 2)", 0) < 0) return NULL;
    ctx_init(&cx);
    st = sl_cop_tau(&cx, fam, rot, N(bp), (const double *) bp.buf, &t);
    rel(&bp);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(t);
}

/* slc_cop_tau_par(fam, rot, tau, par) -> erster Parameter */
static PyObject *slc_cop_tau_par(PyObject *self, PyObject *args)
{
    PyObject *par;
    int fam, rot, st;
    double tau, p = 0;
    Py_buffer bp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iidO", &fam, &rot, &tau, &par)) return NULL;
    if (hull_buf(par, &bp, 0, 8, "d", 2, "par (float64, 2)", 0) < 0) return NULL;
    ctx_init(&cx);
    st = sl_cop_tau_par(&cx, fam, rot, tau, N(bp), (const double *) bp.buf, &p);
    rel(&bp);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(p);
}

/* slc_cop_tail(fam, rot, par) -> (unten, oben) */
static PyObject *slc_cop_tail(PyObject *self, PyObject *args)
{
    PyObject *par;
    int fam, rot, st;
    double lam[2] = {0, 0};
    Py_buffer bp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iiO", &fam, &rot, &par)) return NULL;
    if (hull_buf(par, &bp, 0, 8, "d", 2, "par (float64, 2)", 0) < 0) return NULL;
    ctx_init(&cx);
    st = sl_cop_tail(&cx, fam, rot, N(bp), (const double *) bp.buf, (int64_t) (sizeof lam / sizeof lam[0]), lam);
    rel(&bp);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(dd)", lam[0], lam[1]);
}

/* slc_cop_fit(fam, rot, u, v, nthreads, res (SL_COP_R_LEN + 2)[, opt]): Ergebnisfelder und Tail-Koeffizienten; opt =
 * Schalter SL_COP_FIT_* (seit 1.7.0, Standard 0) */
static PyObject *slc_cop_fit(PyObject *self, PyObject *args)
{
    PyObject *u, *v, *res;
    int fam, rot, nt, st, opt = 0;
    Py_buffer bu, bv, br;
    sl_ctx cx;
    double *r;
    (void) self;
    if (!PyArg_ParseTuple(args, "iiOOiO|i", &fam, &rot, &u, &v, &nt, &res, &opt)) return NULL;
    if (fbuf(u, &bu, 0, "u (float64)") < 0) return NULL;
    if (fbuf(v, &bv, 0, "v (float64)") < 0) { rel(&bu); return NULL; }
    if (hull_buf(res, &br, 1, 8, "d", SL_COP_R_LEN + 2, "res (float64)", 0) < 0) { rel(&bu); rel(&bv); return NULL; }
    if (N(bu) != N(bv)) {
        rel(&bu); rel(&bv); rel(&br);
        PyErr_SetString(PyExc_ValueError, "interner Fehler: cop_fit Laengen");
        return NULL;
    }
    r = (double *) br.buf;
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;   /* Strg-C schon während der Schätzung */
    Py_BEGIN_ALLOW_THREADS
    st = sl_cop_fit(&cx, fam, rot, opt, N(bu), (const double *) bu.buf, N(bv), (const double *) bv.buf, nt, N(br), r);
    if (st == SL_OK) {
        double p[2];
        p[0] = r[SL_COP_R_PAR1]; p[1] = r[SL_COP_R_PAR2];
        if (sl_cop_npar(fam) == 0) r[SL_COP_R_LEN] = r[SL_COP_R_LEN + 1] = 0.0;
        else st = sl_cop_tail(&cx, fam, rot, (int64_t) (sizeof p / sizeof p[0]), p, N(br) - SL_COP_R_LEN,
                              r + SL_COP_R_LEN);
    }
    Py_END_ALLOW_THREADS
    rel(&bu); rel(&bv); rel(&br);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_cop_select(fam (int32), rot (int32), crit, u, v, nthreads, res (nc x SL_COP_R_LEN, zeilenweise)) -> best (0-basiert) */
static PyObject *slc_cop_select(PyObject *self, PyObject *args)
{
    PyObject *fam, *rot, *u, *v, *res;
    int crit, nt, st, best = -1;
    Py_buffer bf, bo, bu, bv, br;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOOiO", &fam, &rot, &crit, &u, &v, &nt, &res)) return NULL;
    if (hull_buf(fam, &bf, 0, 4, "i", -1, "fam (int32)", 0) < 0) return NULL;
    if (hull_buf(rot, &bo, 0, 4, "i", N(bf), "rot (int32)", 0) < 0) { rel(&bf); return NULL; }
    if (fbuf(u, &bu, 0, "u (float64)") < 0) { rel(&bf); rel(&bo); return NULL; }
    if (fbuf(v, &bv, 0, "v (float64)") < 0) { rel(&bf); rel(&bo); rel(&bu); return NULL; }
    if (hull_buf(res, &br, 1, 8, "d", N(bf) * SL_COP_R_LEN, "res (float64)", 0) < 0) {
        rel(&bf); rel(&bo); rel(&bu); rel(&bv); return NULL;
    }
    if (N(bu) != N(bv) || !int_ok(N(bf), "sl_cop_select", "nc")) {
        rel(&bf); rel(&bo); rel(&bu); rel(&bv); rel(&br);
        if (!PyErr_Occurred()) PyErr_SetString(PyExc_ValueError, "interner Fehler: cop_select Laengen");
        return NULL;
    }
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;
    Py_BEGIN_ALLOW_THREADS
    st = sl_cop_select(&cx, (int) N(bf), (const int *) bf.buf, N(bo), (const int *) bo.buf, crit, N(bu),
                       (const double *) bu.buf, N(bv), (const double *) bv.buf, nt, N(br), (double *) br.buf, &best);
    Py_END_ALLOW_THREADS
    rel(&bf); rel(&bo); rel(&bu); rel(&bv); rel(&br);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(best);
}

/* slc_cop_indep_test(n, tau) -> (stat, p) */
static PyObject *slc_cop_indep_test(PyObject *self, PyObject *args)
{
    long long n;
    double tau, s, p;
    (void) self;
    if (!PyArg_ParseTuple(args, "Ld", &n, &tau)) return NULL;
    sl_cop_indep_test((int64_t) n, tau, &s, &p);
    return Py_BuildValue("(dd)", s, p);
}

/* ── Vine-Copulas (seit 1.6.6) ── */

static int ibuf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t len, const char *what, int opt)
{ return hull_buf(o, v, writable, 4, "i", len, what, opt); }

/* slc_vine_fit(U (d x n zeilenweise), n, d, cfam, crot, structure, trunc, crit, level, order|None, nthreads,
 *              M, EI, EG, ED, TM, INFO) */
static PyObject *slc_vine_fit(PyObject *self, PyObject *args)
{
    PyObject *U, *cf, *cr, *ord, *M, *EI, *EG, *ED, *TM, *INF;
    long long n;
    int d, structure, trunc, crit, nt, st, ne, gmax;
    double level;
    Py_buffer bU, bf, br, bo, bM, bEI, bEG, bED, bTM, bI;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiOOiiidOiOOOOOO", &U, &n, &d, &cf, &cr, &structure, &trunc, &crit, &level, &ord, &nt,
                          &M, &EI, &EG, &ED, &TM, &INF)) return NULL;
    if (d < 2 || n < 0) { PyErr_SetString(PyExc_ValueError, "interner Fehler: vine_fit d, n"); return NULL; }
    ne = d * (d - 1) / 2; gmax = d - 2 > 1 ? d - 2 : 1;
    memset(&bU, 0, sizeof bU); memset(&bf, 0, sizeof bf); memset(&br, 0, sizeof br); memset(&bo, 0, sizeof bo);
    memset(&bM, 0, sizeof bM); memset(&bEI, 0, sizeof bEI); memset(&bEG, 0, sizeof bEG); memset(&bED, 0, sizeof bED);
    memset(&bTM, 0, sizeof bTM); memset(&bI, 0, sizeof bI);
    if (hull_buf(U, &bU, 0, 8, "d", (Py_ssize_t) (n * d), "U (float64)", 0) < 0 ||
        ibuf(cf, &bf, 0, -1, "cfam (int32)", 0) < 0 || ibuf(cr, &br, 0, -1, "crot (int32)", 0) < 0 ||
        ibuf(ord, &bo, 0, d, "order (int32)", 1) < 0 || ibuf(M, &bM, 1, (Py_ssize_t) d * d, "M (int32)", 0) < 0 ||
        ibuf(EI, &bEI, 1, (Py_ssize_t) ne * SL_VINE_I_LEN, "EI (int32)", 0) < 0 ||
        ibuf(EG, &bEG, 1, (Py_ssize_t) ne * gmax, "EG (int32)", 0) < 0 ||
        hull_buf(ED, &bED, 1, 8, "d", (Py_ssize_t) ne * SL_VINE_D_LEN, "ED (float64)", 0) < 0 ||
        hull_buf(TM, &bTM, 1, 8, "d", (Py_ssize_t) d * d, "TM (float64)", 0) < 0 || ibuf(INF, &bI, 1, 2, "INFO (int32)", 0) < 0) {
        rel(&bU); rel(&bf); rel(&br); rel(&bo); rel(&bM); rel(&bEI); rel(&bEG); rel(&bED); rel(&bTM); rel(&bI);
        return NULL;
    }
    if (N(bf) != N(br) || !int_ok(N(bf), "sl_vine_fit", "nc")) {
        rel(&bU); rel(&bf); rel(&br); rel(&bo); rel(&bM); rel(&bEI); rel(&bEG); rel(&bED); rel(&bTM); rel(&bI);
        if (!PyErr_Occurred()) PyErr_SetString(PyExc_ValueError, "interner Fehler: vine_fit cfam, crot");
        return NULL;
    }
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;
    Py_BEGIN_ALLOW_THREADS
    st = sl_vine_fit(&cx, (int64_t) n, d, N(bU), (const double *) bU.buf, (int) (bf.len / 4), (const int *) bf.buf,
                     N(br), (const int *) br.buf, structure, trunc, crit, level, bo.obj ? N(bo) : 0,
                     bo.obj ? (const int *) bo.buf : NULL, nt, N(bM), (int *) bM.buf, N(bEI), (int *) bEI.buf, N(bEG),
                     (int *) bEG.buf, N(bED), (double *) bED.buf, N(bTM), (double *) bTM.buf, N(bI), (int *) bI.buf);
    Py_END_ALLOW_THREADS
    rel(&bU); rel(&bf); rel(&br); rel(&bo); rel(&bM); rel(&bEI); rel(&bEG); rel(&bED); rel(&bTM); rel(&bI);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_vine_paare(d) -> int: Zahl der Paare d (d - 1) / 2 einer Vine (sl_vine_paare) */
static PyObject *slc_vine_paare(PyObject *self, PyObject *args)
{
    int d, st;
    int64_t ne = 0;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "i", &d)) return NULL;
    ctx_init(&cx);
    st = sl_vine_paare(&cx, d, &ne);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) ne);
}

/* slc_vine_order(M, d, s_idx, s_lo, s_hi, out) */
static PyObject *slc_vine_order(PyObject *self, PyObject *args)
{
    PyObject *M, *si, *sl, *sh, *out;
    int d, st;
    Py_buffer bM, bs, bl, bh, bo;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiOOOO", &M, &d, &si, &sl, &sh, &out)) return NULL;
    memset(&bM, 0, sizeof bM); memset(&bs, 0, sizeof bs); memset(&bl, 0, sizeof bl); memset(&bh, 0, sizeof bh);
    memset(&bo, 0, sizeof bo);
    if (ibuf(M, &bM, 0, (Py_ssize_t) d * d, "M (int32)", 0) < 0 || ibuf(si, &bs, 0, -1, "s_idx (int32)", 0) < 0 ||
        fbuf(sl, &bl, 0, "s_lo (float64)") < 0 || fbuf(sh, &bh, 0, "s_hi (float64)") < 0 ||
        ibuf(out, &bo, 1, d, "out (int32)", 0) < 0 || N(bl) != bs.len / 4 || N(bh) != bs.len / 4 ||
        !int_ok(N(bs), "sl_vine_order", "ns")) {
        rel(&bM); rel(&bs); rel(&bl); rel(&bh); rel(&bo);
        if (!PyErr_Occurred()) PyErr_SetString(PyExc_ValueError, "interner Fehler: vine_order Laengen");
        return NULL;
    }
    ctx_init(&cx);
    st = sl_vine_order(&cx, d, N(bM), (const int *) bM.buf, (int) (bs.len / 4), (const int *) bs.buf, N(bl),
                       (const double *) bl.buf, N(bh), (const double *) bh.buf, (int *) bo.buf);
    rel(&bM); rel(&bs); rel(&bl); rel(&bh); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_vine_sim(state, M, d, var1, var2, fam, rot, par (ne x 2 zeilenweise), N, s_idx, s_lo, s_hi, nthreads, U (d x N
 *              zeilenweise)) -> (hits, drawn, flag) */
static PyObject *slc_vine_sim(PyObject *self, PyObject *args)
{
    PyObject *S, *M, *v1, *v2, *fa, *ro, *pa, *si, *sl, *sh, *U;
    long long nn;
    int d, nt, st, ne, flag = 0;
    int64_t hits = 0;
    double drawn = 0;
    sl_rng r;
    Py_buffer bS, bM, b1, b2, bf, br, bp, bs, bl, bh, bU;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOOOOOLOOOiO", &S, &M, &d, &v1, &v2, &fa, &ro, &pa, &nn, &si, &sl, &sh, &nt, &U)) return NULL;
    if (d < 2 || nn < 0) { PyErr_SetString(PyExc_ValueError, "interner Fehler: vine_sim d, N"); return NULL; }
    ne = d * (d - 1) / 2;
    memset(&bS, 0, sizeof bS); memset(&bM, 0, sizeof bM); memset(&b1, 0, sizeof b1); memset(&b2, 0, sizeof b2);
    memset(&bf, 0, sizeof bf); memset(&br, 0, sizeof br); memset(&bp, 0, sizeof bp); memset(&bs, 0, sizeof bs);
    memset(&bl, 0, sizeof bl); memset(&bh, 0, sizeof bh); memset(&bU, 0, sizeof bU);
    if (PyObject_GetBuffer(S, &bS, PyBUF_C_CONTIGUOUS | PyBUF_WRITABLE) < 0) return NULL;
    if (bS.len != 32) { rel(&bS); PyErr_SetString(PyExc_TypeError, "interner Fehler: Zufallszustand muss 32 Byte haben"); return NULL; }
    if (ibuf(M, &bM, 0, (Py_ssize_t) d * d, "M (int32)", 0) < 0 || ibuf(v1, &b1, 0, ne, "var1 (int32)", 0) < 0 ||
        ibuf(v2, &b2, 0, ne, "var2 (int32)", 0) < 0 || ibuf(fa, &bf, 0, ne, "fam (int32)", 0) < 0 ||
        ibuf(ro, &br, 0, ne, "rot (int32)", 0) < 0 ||
        hull_buf(pa, &bp, 0, 8, "d", (Py_ssize_t) ne * 2, "par (float64)", 0) < 0 ||
        ibuf(si, &bs, 0, -1, "s_idx (int32)", 0) < 0 || fbuf(sl, &bl, 0, "s_lo (float64)") < 0 ||
        fbuf(sh, &bh, 0, "s_hi (float64)") < 0 ||
        hull_buf(U, &bU, 1, 8, "d", (Py_ssize_t) (nn * d), "U (float64)", 0) < 0 || N(bl) != bs.len / 4 ||
        N(bh) != bs.len / 4 ||
        !int_ok(N(bs), "sl_vine_sim", "ns")) {
        rel(&bS); rel(&bM); rel(&b1); rel(&b2); rel(&bf); rel(&br); rel(&bp); rel(&bs); rel(&bl); rel(&bh); rel(&bU);
        if (!PyErr_Occurred()) PyErr_SetString(PyExc_ValueError, "interner Fehler: vine_sim Laengen");
        return NULL;
    }
    memcpy(r.s, bS.buf, 32);
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;
    Py_BEGIN_ALLOW_THREADS
    st = sl_vine_sim(&cx, d, N(bM), (const int *) bM.buf, N(b1), (const int *) b1.buf, N(b2), (const int *) b2.buf,
                     N(bf), (const int *) bf.buf, N(br), (const int *) br.buf, N(bp), (const double *) bp.buf, &r,
                     (int64_t) nn, (int) (bs.len / 4), (const int *) bs.buf, N(bl), (const double *) bl.buf, N(bh),
                     (const double *) bh.buf, nt, N(bU), (double *) bU.buf, &hits, &drawn, &flag);
    Py_END_ALLOW_THREADS
    if (st == SL_OK) memcpy(bS.buf, r.s, 32);
    rel(&bS); rel(&bM); rel(&b1); rel(&b2); rel(&bf); rel(&br); rel(&bp); rel(&bs); rel(&bl); rel(&bh); rel(&bU);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Ldi)", (long long) hits, drawn, flag);
}

}  /* extern "C" */

#undef N

#define PY_SSIZE_T_CLEAN

#include "core/slc_abh_dep.h"
#include "core/slc_abh_scen.h"

extern "C" {

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, w, len, what) hull_buf((o), (v), (w), 1, "B?", (len), (what), 0)
#define IBUF(o, v, w, len, what) hull_buf((o), (v), (w), 4, "il", (len), (what), 0)
#define LBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "qlL", (len), (what), 0)

static void rel_n(Py_buffer *v, int n) { for (int i = 0; i < n; i++) rel(&v[i]); }

/* slc_dep_tail(x, y, u | None, v | None, nf, p, regel, out (6 np)) -> (m, code) */
static PyObject *slc_dep_tail(PyObject *self, PyObject *args)
{
    PyObject *o[6], *out;
    double nf;
    int regel, st, code = 0;
    int64_t m = 0;
    Py_buffer b[7] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOdOiO", &o[0], &o[1], &o[2], &o[3], &nf, &o[4], &regel, &out)) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "x") < 0) return NULL;
    const Py_ssize_t n = b[0].len / 8;
    int r = DBUF(o[1], &b[1], 0, n, "y");
    const int mit = o[2] != Py_None;
    if (r == 0 && mit) r = DBUF(o[2], &b[2], 0, n, "u");
    if (r == 0 && mit) r = DBUF(o[3], &b[3], 0, n, "v");
    if (r == 0) r = DBUF(o[4], &b[4], 0, -1, "p");
    if (r == 0) r = DBUF(out, &b[5], 1, 6 * (b[4].len / 8), "out");
    if (r < 0) { rel_n(b, 7); return NULL; }
    ctx_init(&cx);
    st = sl_dep_tail(&cx, n, (const double *) b[0].buf, b[1].len / 8, (const double *) b[1].buf, mit ? b[2].len / 8 : 0,
                     mit ? (const double *) b[2].buf : NULL, mit ? b[3].len / 8 : 0,
                     mit ? (const double *) b[3].buf : NULL, nf, b[4].len / 8, (const double *) b[4].buf, regel,
                     b[5].len / 8, (double *) b[5].buf, &m, &code);
    rel_n(b, 7);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Li)", (long long) m, code);
}

/* slc_dep_regime_breaks(cv, k, br (k)) -> nbr */
static PyObject *slc_dep_regime_breaks(PyObject *self, PyObject *args)
{
    PyObject *c, *o;
    int k, st, nb = 0;
    Py_buffer b[2] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiO", &c, &k, &o)) return NULL;
    if (k < 1) { PyErr_SetString(PyExc_ValueError, "interner Fehler: dep_regime_breaks k"); return NULL; }
    if (DBUF(c, &b[0], 0, -1, "cv") < 0) return NULL;
    if (DBUF(o, &b[1], 1, k, "br") < 0) { rel(&b[0]); return NULL; }
    ctx_init(&cx);
    st = sl_dep_regime_breaks(&cx, b[0].len / 8, (const double *) b[0].buf, k, b[1].len / 8, (double *) b[1].buf, &nb);
    rel_n(b, 2);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(nb);
}

/* slc_dep_regime_cor(X, n, d, reg int32, nlev, pi int32, pj int32, rank, out (npair nlev)) */
static PyObject *slc_dep_regime_cor(PyObject *self, PyObject *args)
{
    PyObject *o[4], *out;
    long long n, d;
    int nlev, rank, st;
    Py_buffer b[5] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOiOOpO", &o[0], &n, &d, &o[1], &nlev, &o[2], &o[3], &rank, &out)) return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (n * d), "X");
    if (r == 0) r = IBUF(o[1], &b[1], 0, (Py_ssize_t) n, "reg");
    if (r == 0) r = IBUF(o[2], &b[2], 0, -1, "pi");
    const Py_ssize_t np = b[2].len / 4;
    if (r == 0) r = IBUF(o[3], &b[3], 0, np, "pj");
    if (r == 0) r = DBUF(out, &b[4], 1, np * nlev, "out");
    if (r < 0) { rel_n(b, 5); return NULL; }
    ctx_init(&cx);
    st = sl_dep_regime_cor(&cx, n, d, b[0].len / 8, (const double *) b[0].buf, b[1].len / 4, (const int32_t *) b[1].buf,
                           nlev, np, (const int32_t *) b[2].buf, b[3].len / 4, (const int32_t *) b[3].buf, rank,
                           b[4].len / 8, (double *) b[4].buf);
    rel_n(b, 5);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_dep_cond_stats(X, n, d, cv, reg int32, nlev, pi, pj, ppy, tail_q, regel, out (10 npair nlev), mean_state (nlev),
 * warn int32 (npair nlev)) */
static PyObject *slc_dep_cond_stats(PyObject *self, PyObject *args)
{
    PyObject *o[5], *out[3];
    long long n, d;
    int nlev, regel, st;
    double ppy, tq;
    Py_buffer b[8] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOOiOOddiOOO", &o[0], &n, &d, &o[1], &o[2], &nlev, &o[3], &o[4], &ppy, &tq, &regel,
                          &out[0], &out[1], &out[2])) return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (n * d), "X");
    if (r == 0) r = DBUF(o[1], &b[1], 0, (Py_ssize_t) n, "cv");
    if (r == 0) r = IBUF(o[2], &b[2], 0, (Py_ssize_t) n, "reg");
    if (r == 0) r = IBUF(o[3], &b[3], 0, -1, "pi");
    const Py_ssize_t np = b[3].len / 4;
    if (r == 0) r = IBUF(o[4], &b[4], 0, np, "pj");
    if (r == 0) r = DBUF(out[0], &b[5], 1, 10 * np * nlev, "out");
    if (r == 0) r = DBUF(out[1], &b[6], 1, nlev, "mean_state");
    if (r == 0) r = IBUF(out[2], &b[7], 1, np * nlev, "warn");
    if (r < 0) { rel_n(b, 8); return NULL; }
    ctx_init(&cx);
    st = sl_dep_cond_stats(&cx, n, d, b[0].len / 8, (const double *) b[0].buf, b[1].len / 8, (const double *) b[1].buf,
                           b[2].len / 4, (const int32_t *) b[2].buf, nlev, np, (const int32_t *) b[3].buf, b[4].len / 4,
                           (const int32_t *) b[4].buf, ppy, tq, regel, b[5].len / 8, (double *) b[5].buf, b[6].len / 8,
                           (double *) b[6].buf, b[7].len / 4, (int *) b[7].buf);
    rel_n(b, 8);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_dep_boot(state, X, n, d, reg int32, nlev, pi, pj, B, block, cs (10 npair nlev), regel, ci (2 npair nlev),
 * dif (8 npair), nfin int64 (2 npair)) */
static PyObject *slc_dep_boot(PyObject *self, PyObject *args)
{
    PyObject *s, *o[5], *out[3];
    long long n, d, B;
    int nlev, regel, st;
    double block;
    Py_buffer vs = {}, b[8] = {};
    sl_rng rr;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOLLOiOOLdOiOOO", &s, &o[0], &n, &d, &o[1], &nlev, &o[2], &o[3], &B, &block, &o[4],
                          &regel, &out[0], &out[1], &out[2])) return NULL;
    if (hull_buf(s, &vs, 1, 1, "B", 32, "state", 0) < 0) return NULL;
    memcpy(rr.s, vs.buf, 32);
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (n * d), "X");
    if (r == 0) r = IBUF(o[1], &b[1], 0, (Py_ssize_t) n, "reg");
    if (r == 0) r = IBUF(o[2], &b[2], 0, -1, "pi");
    const Py_ssize_t np = b[2].len / 4;
    if (r == 0) r = IBUF(o[3], &b[3], 0, np, "pj");
    if (r == 0) r = DBUF(out[0], &b[4], 1, 2 * np * nlev, "ci");
    if (r == 0) r = DBUF(out[1], &b[5], 1, 8 * np, "dif");
    if (r == 0) r = LBUF(out[2], &b[6], 1, 2 * np, "nfin");
    if (r == 0) r = DBUF(o[4], &b[7], 0, 10 * np * nlev, "cs");
    if (r < 0) { rel(&vs); rel_n(b, 8); return NULL; }
    ctx_init(&cx);
    st = sl_dep_boot(&cx, &rr, n, d, b[0].len / 8, (const double *) b[0].buf, b[1].len / 4, (const int32_t *) b[1].buf,
                     nlev, np, (const int32_t *) b[2].buf, b[3].len / 4, (const int32_t *) b[3].buf, B, block,
                     b[7].len / 8, (const double *) b[7].buf, regel, b[4].len / 8, (double *) b[4].buf, b[5].len / 8,
                     (double *) b[5].buf, b[6].len / 8, (int64_t *) b[6].buf);
    if (st == SL_OK) memcpy(vs.buf, rr.s, 32);
    rel(&vs); rel_n(b, 8);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_dep_basis(X, n, d, day, window, q, regel, C (3 d d), sd0 int32 (3), tail (6 npair nq), ptab ((3 + 2 nq) npair))
 * -> (ppy, window) */
static PyObject *slc_dep_basis(PyObject *self, PyObject *args)
{
    PyObject *o[3], *out[4];
    long long n, d;
    int regel, st;
    double w, ppy = 0, win = 0;
    Py_buffer b[7] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOdOiOOOO", &o[0], &n, &d, &o[1], &w, &o[2], &regel, &out[0], &out[1], &out[2],
                          &out[3])) return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (n * d), "X");
    if (r == 0) r = DBUF(o[1], &b[1], 0, (Py_ssize_t) n, "day");
    if (r == 0) r = DBUF(o[2], &b[2], 0, -1, "q");
    const Py_ssize_t nq = b[2].len / 8, np = (Py_ssize_t) (d * (d - 1) / 2);
    if (r == 0) r = DBUF(out[0], &b[3], 1, (Py_ssize_t) (3 * d * d), "C");
    if (r == 0) r = IBUF(out[1], &b[4], 1, 3, "sd0");
    if (r == 0) r = DBUF(out[2], &b[5], 1, 6 * np * nq, "tail");
    if (r == 0) r = DBUF(out[3], &b[6], 1, (3 + 2 * nq) * np, "ptab");
    if (r < 0) { rel_n(b, 7); return NULL; }
    ctx_init(&cx);
    st = sl_dep_basis(&cx, n, d, b[0].len / 8, (const double *) b[0].buf, b[1].len / 8, (const double *) b[1].buf, w,
                      nq, (const double *) b[2].buf, regel, &ppy, &win, b[3].len / 8, (double *) b[3].buf,
                      b[4].len / 4, (int *) b[4].buf, b[5].len / 8, (double *) b[5].buf, b[6].len / 8,
                      (double *) b[6].buf);
    rel_n(b, 7);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(dd)", ppy, win);
}

/* slc_dep_pair_stats(L, n, d, agg, q, regel, out (5 npair), warn int32 (npair)) -> (code, wo) */
static PyObject *slc_dep_pair_stats(PyObject *self, PyObject *args)
{
    PyObject *l, *out, *w;
    long long n, d, agg;
    double q;
    int regel, st, code = 0;
    int64_t wo = 0;
    Py_buffer b[3] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLLdiOO", &l, &n, &d, &agg, &q, &regel, &out, &w)) return NULL;
    const Py_ssize_t np = (Py_ssize_t) (d * (d - 1) / 2);
    int r = DBUF(l, &b[0], 0, (Py_ssize_t) (n * d), "L");
    if (r == 0) r = DBUF(out, &b[1], 1, 5 * np, "out");
    if (r == 0) r = IBUF(w, &b[2], 1, np, "warn");
    if (r < 0) { rel_n(b, 3); return NULL; }
    ctx_init(&cx);
    st = sl_dep_pair_stats(&cx, n, d, b[0].len / 8, (const double *) b[0].buf, agg, q, regel, b[1].len / 8,
                           (double *) b[1].buf, &code, &wo, b[2].len / 4, (int *) b[2].buf);
    rel_n(b, 3);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(iL)", code, (long long) wo);
}

/* slc_dep_path_pick(npath, max_paths, regel, idx int32 | None) -> m */
static PyObject *slc_dep_path_pick(PyObject *self, PyObject *args)
{
    PyObject *o;
    long long np;
    double mp;
    int regel, st;
    int64_t m = 0;
    Py_buffer b = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "LdiO", &np, &mp, &regel, &o)) return NULL;
    if (o != Py_None && IBUF(o, &b, 1, -1, "idx") < 0) return NULL;
    ctx_init(&cx);
    st = sl_dep_path_pick(&cx, np, mp, regel, o == Py_None ? 0 : b.len / 4, o == Py_None ? NULL : (int32_t *) b.buf,
                          &m);
    if (st == SL_OK && o != Py_None && m != b.len / 4) st = sl_fail(&cx, SL_EARG, "interner Fehler: dep_path_pick idx");
    rel(&b);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) m);
}

/* slc_dep_paths_sum(P, nm, np, h, out (4 nm)) */
static PyObject *slc_dep_paths_sum(PyObject *self, PyObject *args)
{
    PyObject *p, *h, *out;
    long long nm, np;
    int st;
    Py_buffer b[3] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOO", &p, &nm, &np, &h, &out)) return NULL;
    int r = DBUF(p, &b[0], 0, (Py_ssize_t) (nm * np), "P");
    if (r == 0) r = DBUF(h, &b[1], 0, (Py_ssize_t) nm, "h");
    if (r == 0) r = DBUF(out, &b[2], 1, (Py_ssize_t) (4 * nm), "out");
    if (r < 0) { rel_n(b, 3); return NULL; }
    ctx_init(&cx);
    st = sl_dep_paths_sum(&cx, nm, np, b[0].len / 8, (const double *) b[0].buf, b[1].len / 8, (const double *) b[1].buf,
                          b[2].len / 8, (double *) b[2].buf);
    rel_n(b, 3);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_dep_dcc(Z, n, k, regel, Qb (k k), Rt (n k (k - 1) / 2), flat uint8 (k), ij int32 (2)) -> (code, a, b, nll,
 * loglik_const, lr, p) */
static PyObject *slc_dep_dcc(PyObject *self, PyObject *args)
{
    PyObject *z, *out[4];
    long long n, k;
    int regel, st, code = 0;
    double a = 0, b = 0, nll = 0, te[3];
    Py_buffer bf[5] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLiOOOO", &z, &n, &k, &regel, &out[0], &out[1], &out[2], &out[3])) return NULL;
    int r = DBUF(z, &bf[0], 0, (Py_ssize_t) (n * k), "Z");
    if (r == 0) r = DBUF(out[0], &bf[1], 1, (Py_ssize_t) (k * k), "Qb");
    if (r == 0) r = DBUF(out[1], &bf[2], 1, (Py_ssize_t) (n * (k * (k - 1) / 2)), "Rt");
    if (r == 0) r = BBUF(out[2], &bf[3], 1, (Py_ssize_t) k, "flat");
    if (r == 0) r = IBUF(out[3], &bf[4], 1, 2, "ij");
    if (r < 0) { rel_n(bf, 5); return NULL; }
    ctx_init(&cx);
    st = sl_dep_dcc(&cx, n, k, bf[0].len / 8, (const double *) bf[0].buf, regel, bf[1].len / 8, (double *) bf[1].buf,
                    &a, &b, &nll, bf[2].len / 8, (double *) bf[2].buf, &code, (unsigned char *) bf[3].buf,
                    bf[4].len / 4, (int32_t *) bf[4].buf, (int64_t) (sizeof te / sizeof te[0]), te);
    rel_n(bf, 5);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(iddd" "ddd)", code, a, b, nll, te[0], te[1], te[2]);
}

/* slc_scen_cop_fit(X, T, k, fam, nthreads, R (k k), flat uint8 (k)) -> (nu, korr, rand, sdk) */
static PyObject *slc_scen_cop_fit(PyObject *self, PyObject *args)
{
    PyObject *o, *out[2];
    long long T;
    int k, fam, nt, st, korr = 0, rnd = 0, sdk = 0;
    double nu = 0;
    Py_buffer b[3] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiiiOO", &o, &T, &k, &fam, &nt, &out[0], &out[1])) return NULL;
    int r = DBUF(o, &b[0], 0, (Py_ssize_t) (T * k), "X");
    if (r == 0) r = DBUF(out[0], &b[1], 1, (Py_ssize_t) k * k, "R");
    if (r == 0) r = BBUF(out[1], &b[2], 1, k, "flat");
    if (r < 0) { rel_n(b, 3); return NULL; }
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;
    Py_BEGIN_ALLOW_THREADS
    st = sl_scen_cop_fit(&cx, T, k, b[0].len / 8, (const double *) b[0].buf, fam, nt, b[1].len / 8, (double *) b[1].buf,
                         &nu, &korr, &rnd, &sdk, (unsigned char *) b[2].buf);
    Py_END_ALLOW_THREADS
    rel_n(b, 3);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(diii)", nu, korr, rnd, sdk);
}

/* slc_scen_cop_draw(state, n, k, R (k k), nu, st int32 (ns), lo, hi, nthreads, Z (n k)) -> (hits, drawn) */
static PyObject *slc_scen_cop_draw(PyObject *self, PyObject *args)
{
    PyObject *s, *o[4], *out;
    long long n;
    int k, nt, st;
    int64_t hits = 0;
    double nu, drawn = 0;
    Py_buffer vs = {}, b[5] = {};
    sl_rng rr;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiOdOOOiO", &s, &n, &k, &o[0], &nu, &o[1], &o[2], &o[3], &nt, &out)) return NULL;
    if (hull_buf(s, &vs, 1, 1, "B", 32, "state", 0) < 0) return NULL;
    memcpy(rr.s, vs.buf, 32);
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) k * k, "R");
    if (r == 0) r = IBUF(o[1], &b[1], 0, -1, "st");
    const Py_ssize_t ns = b[1].len / 4;
    if (r == 0) r = DBUF(o[2], &b[2], 0, ns, "lo");
    if (r == 0) r = DBUF(o[3], &b[3], 0, ns, "hi");
    if (r == 0) r = DBUF(out, &b[4], 1, (Py_ssize_t) (n * k), "Z");
    if (r == 0 && !int_ok(ns, "sl_scen_cop_draw", "ns")) r = -1;
    if (r < 0) { rel(&vs); rel_n(b, 5); return NULL; }
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;
    Py_BEGIN_ALLOW_THREADS
    st = sl_scen_cop_draw(&cx, &rr, n, k, b[0].len / 8, (const double *) b[0].buf, nu, (int) ns,
                          (const int32_t *) b[1].buf, b[2].len / 8, (const double *) b[2].buf, b[3].len / 8,
                          (const double *) b[3].buf, nt, b[4].len / 8, (double *) b[4].buf, &hits, &drawn);
    Py_END_ALLOW_THREADS
    if (st == SL_OK) memcpy(vs.buf, rr.s, 32);
    rel(&vs); rel_n(b, 5);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Ld)", (long long) hits, drawn);
}

/* slc_scen_cop_margins(X, T, k, Z, n, art, nu, nthreads, Y (n k), summ (4 k), C (k k)) -> sd0 */
static PyObject *slc_scen_cop_margins(PyObject *self, PyObject *args)
{
    PyObject *o[2], *out[3];
    long long T, n;
    int k, art, nt, st, sd0 = 0;
    double nu;
    Py_buffer b[5] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiOLidiOOO", &o[0], &T, &k, &o[1], &n, &art, &nu, &nt, &out[0], &out[1], &out[2]))
        return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (T * k), "X");
    if (r == 0) r = DBUF(o[1], &b[1], 0, (Py_ssize_t) (n * k), "Z");
    if (r == 0) r = DBUF(out[0], &b[2], 1, (Py_ssize_t) (n * k), "Y");
    if (r == 0) r = DBUF(out[1], &b[3], 1, (Py_ssize_t) 4 * k, "summ");
    if (r == 0) r = DBUF(out[2], &b[4], 1, (Py_ssize_t) k * k, "C");
    if (r < 0) { rel_n(b, 5); return NULL; }
    ctx_init(&cx);
    st = sl_scen_cop_margins(&cx, T, k, b[0].len / 8, (const double *) b[0].buf, n, b[1].len / 8,
                             (const double *) b[1].buf, art, nu, nt, b[2].len / 8, (double *) b[2].buf, b[3].len / 8,
                             (double *) b[3].buf, b[4].len / 8, (double *) b[4].buf, &sd0);
    rel_n(b, 5);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(sd0);
}

}  /* extern "C" */

#undef DBUF
#undef BBUF
#undef IBUF
#undef LBUF

#define PY_SSIZE_T_CLEAN

#include "core/slc_gkx_ctx.h"
#include "core/slc_gzu_rng.h"
#include "core/slc_models.h"

/* Methodentabelle mit C-Bindung (Deklaration in _ext_common.h) */
extern "C" {

/* ── Puffer: bis zu 40 je Aufruf, gemeinsam freigegeben ── */

typedef struct { Py_buffer b[40]; int nb; } bufs;

static void bufs_free(bufs *B)
{
    int i;
    for (i = 0; i < B->nb; i++) PyBuffer_Release(&B->b[i]);
    B->nb = 0;
}

/* kind 'd' float64, 'i' int32; n >= 0: verlangte Laenge; Ergebnis Zeiger oder NULL (Ausnahme) */
static void *buf(bufs *B, PyObject *o, int writable, char kind, Py_ssize_t n, Py_ssize_t *len, const char *what)
{
    Py_buffer *v = &B->b[B->nb];
    int flags = PyBUF_C_CONTIGUOUS | PyBUF_FORMAT | (writable ? PyBUF_WRITABLE : 0);
    char f;
    if (PyObject_GetBuffer(o, v, flags) < 0) return NULL;
    B->nb++;
    f = v->format ? v->format[strlen(v->format) - 1] : 0;
    if ((kind == 'd' && (v->itemsize != 8 || f != 'd')) || (kind == 'i' && (v->itemsize != 4 || (f != 'i' && f != 'l')))) {
        PyErr_Format(PyExc_TypeError, "interner Fehler: %s hat den falschen Typ", what);
        return NULL;
    }
    if (n >= 0 && v->len / v->itemsize != n) {
        PyErr_Format(PyExc_TypeError, "interner Fehler: %s hat die falsche Laenge", what);
        return NULL;
    }
    if (len) *len = v->len / v->itemsize;
    return v->buf;
}

#define D(o, n, w) ((const double *) buf(&B, (o), 0, 'd', (n), NULL, (w)))
#define DW(o, n, w) ((double *) buf(&B, (o), 1, 'd', (n), NULL, (w)))
#define I(o, n, w) ((const int32_t *) buf(&B, (o), 0, 'i', (n), NULL, (w)))
#define IW(o, n, w) ((int32_t *) buf(&B, (o), 1, 'i', (n), NULL, (w)))
#define FAIL_IF(c) do { if (c) { bufs_free(&B); return NULL; } } while (0)

/* ── GARCH ── */

/* ── GPD ── */

/* ── DCC ── */

/* (Z, n, k, a, b, Qbar, keep, R_out or None) -> (nll, ok) */
static PyObject *slc_dcc_filter(PyObject *self, PyObject *args)
{
    PyObject *Z, *Q, *R;
    Py_ssize_t n;
    int k, keep, ok = 0, st;
    double a, b, nll = 0.0;
    Py_ssize_t lz = 0, lq = 0, lr = 0;
    bufs B = {};
    const double *zp, *qp;
    double *rp = NULL;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OniddOpO", &Z, &n, &k, &a, &b, &Q, &keep, &R)) return NULL;
    zp = (const double *) buf(&B, Z, 0, 'd', n * k, &lz, "Z"); FAIL_IF(!zp);
    qp = (const double *) buf(&B, Q, 0, 'd', (Py_ssize_t) k * k, &lq, "Qbar"); FAIL_IF(!qp);
    if (keep) { rp = (double *) buf(&B, R, 1, 'd', n * ((Py_ssize_t) k * (k - 1) / 2), &lr, "R"); FAIL_IF(!rp); }
    ctx_init(&cx);
    st = sl_dcc_filter(&cx, n, k, lz, zp, a, b, lq, qp, keep, &nll, lr, rp, &ok);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(dO)", nll, ok ? Py_True : Py_False);
}

/* (Z, n, k, Qbar) -> (a, b, nll, code, th1, th2) */
static PyObject *slc_dcc_fit(PyObject *self, PyObject *args)
{
    PyObject *Z, *Q;
    Py_ssize_t n;
    int k, st, code = 0;
    double a = 0.0, b = 0.0, nll = 0.0, th[2] = {0.0, 0.0};
    Py_ssize_t lz = 0, lq = 0;
    bufs B = {};
    const double *zp, *qp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OniO", &Z, &n, &k, &Q)) return NULL;
    zp = (const double *) buf(&B, Z, 0, 'd', n * k, &lz, "Z"); FAIL_IF(!zp);
    qp = (const double *) buf(&B, Q, 0, 'd', (Py_ssize_t) k * k, &lq, "Qbar"); FAIL_IF(!qp);
    ctx_init(&cx);
    st = sl_dcc_fit(&cx, n, k, lz, zp, lq, qp, 0, NULL, &a, &b, &nll, &code, (int64_t) (sizeof th / sizeof th[0]), th);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(dddidd)", a, b, nll, code, th[0], th[1]);
}

/* ── Backcast ── */

/* Daten der Zielfunktion: x (None: Regression), c1, c2 (None erlaubt), sp, dr, pos (int32, 1-basiert), logp */
typedef struct { int m, nobs; const double *x, *c1, *c2, *sp, *dr, *logp; const int32_t *pos; } bc_in;

/* Problem (x, c1, c2, lev, sp, dr, pos, logp, objective, loss, horizon, hw) am Anfang der Argumente */
#define BC_PA(a) (a).m, (a).x, (a).c1, (a).c2, lev, (a).sp, (a).dr, (a).nobs, (a).pos, (a).logp, obj, loss, hor, hw, 0
#define BC_PARSE(fmt, ...) PyArg_ParseTuple(args, "OOOdOOOOiiid" fmt, &x, &c1, &c2, &lev, &sp, &dr, &pos, &logp, &obj, \
    &loss, &hor, &hw, __VA_ARGS__)

/* ── MS-GARCH, HMM ── */

/* ── Bootstrap-Kerne: erstes Argument der Zustand (32 Byte), Ausgaben vom Aufrufer ── */

#define BOOT_DONE(st)                                                    \
    do {                                                                 \
        if ((st) == SL_OK) memcpy(sdst, r.s, 32);                        \
        bufs_free(&B);                                                   \
        if (finish(&cx, (st)) < 0) return NULL;                          \
        Py_RETURN_NONE;                                                  \
    } while (0)

/* ── ohne Zufall ── */

}  /* extern "C" */

#undef D
#undef DW
#undef I
#undef IW
#undef FAIL_IF
#undef BC_PA
#undef BC_PARSE
#undef BOOT_DONE

extern "C" {

PyMethodDef simlev_ext_abh_methods[] = {
    {"tail_covar_boot", r_tail_covar_boot, METH_VARARGS, "tail_covar_boot(state, ys, Xa, n, na, M, m, par, out): Bootstrap von tail_covar"},
    {"quantile_reg_core", r_qreg, METH_VARARGS,
     "quantile_reg_core(y, X, n, p, tau, beta0, sc, tol, maxit) -> (beta | None, optimal)"},
    {"kendall_tau_core", r_kendall, METH_VARARGS, "kendall_tau_core(x, y) -> float"},
    {"tail_reg_boot", r_tail_reg_boot, METH_VARARGS, "tail_reg_boot(state, y, X1, n, p, tau, est, par, se, lo, hi, info): Bootstrap von tail_regression"},
    {"slc_cop_eval", slc_cop_eval, METH_VARARGS, "slc_cop_eval(fam, rot, par, u, v, what, nthreads, out) -> flag"},
    {"slc_cop_loglik", slc_cop_loglik, METH_VARARGS, "slc_cop_loglik(fam, rot, par, u, v, nthreads) -> Summe der Log-Dichte"},
    {"slc_cop_tau", slc_cop_tau, METH_VARARGS, "slc_cop_tau(fam, rot, par) -> Kendalls tau"},
    {"slc_cop_tau_par", slc_cop_tau_par, METH_VARARGS, "slc_cop_tau_par(fam, rot, tau, par) -> erster Parameter"},
    {"slc_cop_tail", slc_cop_tail, METH_VARARGS, "slc_cop_tail(fam, rot, par) -> (unten, oben)"},
    {"slc_cop_fit", slc_cop_fit, METH_VARARGS, "slc_cop_fit(fam, rot, u, v, nthreads, res[, opt])"},
    {"slc_cop_select", slc_cop_select, METH_VARARGS, "slc_cop_select(fam, rot, crit, u, v, nthreads, res) -> best"},
    {"slc_cop_indep_test", slc_cop_indep_test, METH_VARARGS, "slc_cop_indep_test(n, tau) -> (stat, p)"},
    {"slc_vine_fit", slc_vine_fit, METH_VARARGS, "slc_vine_fit(U, n, d, cfam, crot, structure, trunc, crit, level, order, nthreads, M, EI, EG, ED, TM, INFO)"},
    {"slc_vine_paare", slc_vine_paare, METH_VARARGS, "slc_vine_paare(d) -> int"},
    {"slc_vine_order", slc_vine_order, METH_VARARGS, "slc_vine_order(M, d, s_idx, s_lo, s_hi, out)"},
    {"slc_vine_sim", slc_vine_sim, METH_VARARGS, "slc_vine_sim(state, M, d, var1, var2, fam, rot, par, N, s_idx, s_lo, s_hi, nthreads, U) -> (hits, drawn, flag)"},
    {"slc_dep_tail", slc_dep_tail, METH_VARARGS, "slc_dep_tail(x, y, u, v, nf, p, regel, out) -> (m, code)  (seit 1.7.0)"},
    {"slc_dep_regime_breaks", slc_dep_regime_breaks, METH_VARARGS, "slc_dep_regime_breaks(cv, k, br) -> nbr  (seit 1.7.0)"},
    {"slc_dep_regime_cor", slc_dep_regime_cor, METH_VARARGS,
     "slc_dep_regime_cor(X, n, d, reg, nlev, pi, pj, rank, out)  (seit 1.7.0)"},
    {"slc_dep_cond_stats", slc_dep_cond_stats, METH_VARARGS,
     "slc_dep_cond_stats(X, n, d, cv, reg, nlev, pi, pj, ppy, tail_q, regel, out, mean_state, warn)  (seit 1.7.0)"},
    {"slc_dep_boot", slc_dep_boot, METH_VARARGS,
     "slc_dep_boot(state, X, n, d, reg, nlev, pi, pj, B, block, cs, regel, ci, dif, nfin)  (seit 1.7.0)"},
    {"slc_dep_basis", slc_dep_basis, METH_VARARGS,
     "slc_dep_basis(X, n, d, day, window, q, regel, C, sd0, tail, ptab) -> (ppy, window)  (seit 1.7.0)"},
    {"slc_dep_pair_stats", slc_dep_pair_stats, METH_VARARGS,
     "slc_dep_pair_stats(L, n, d, agg, q, regel, out, warn) -> (code, wo)  (seit 1.7.0)"},
    {"slc_dep_path_pick", slc_dep_path_pick, METH_VARARGS, "slc_dep_path_pick(npath, max_paths, regel, idx) -> m  (seit 1.7.0)"},
    {"slc_dep_paths_sum", slc_dep_paths_sum, METH_VARARGS, "slc_dep_paths_sum(P, nm, np, h, out)  (seit 1.7.0)"},
    {"slc_dep_dcc", slc_dep_dcc, METH_VARARGS, "slc_dep_dcc(Z, n, k, regel, Qb, Rt, flat, ij) -> (code, a, b, nll)  (seit 1.7.0)"},
    {"slc_scen_cop_fit", slc_scen_cop_fit, METH_VARARGS,
     "slc_scen_cop_fit(X, T, k, fam, nthreads, R, flat) -> (nu, korr, rand, sdk)  (seit 1.7.0)"},
    {"slc_scen_cop_draw", slc_scen_cop_draw, METH_VARARGS,
     "slc_scen_cop_draw(state, n, k, R, nu, st, lo, hi, nthreads, Z) -> (hits, drawn)  (seit 1.7.0)"},
    {"slc_scen_cop_margins", slc_scen_cop_margins, METH_VARARGS,
     "slc_scen_cop_margins(X, T, k, Z, n, art, nu, nthreads, Y, summ, C) -> sd0  (seit 1.7.0)"},
    {"slc_dcc_filter", slc_dcc_filter, METH_VARARGS, "DCC-Filter"},
    {"slc_dcc_fit", slc_dcc_fit, METH_VARARGS, "DCC-Schätzung"},
    {"abh_qr_scale", py_abh_qr_scale, METH_VARARGS, "abh_qr_scale(x, n, p, intercept, out): op 23"},
    {"abh_qr_unscale", py_abh_qr_unscale, METH_VARARGS, "abh_qr_unscale(x, p, intercept, out): op 24"},
    {"abh_dep_rollcor", py_abh_dep_rollcor, METH_VARARGS, "abh_dep_rollcor(x, n, d, w, regel, out): op 48"},
    {"abh_dep_block", py_abh_dep_block, METH_VARARGS, "abh_dep_block(x, n, d, regel, out): op 49"},
    {"abh_tail_covar", py_abh_tail_covar, METH_VARARGS, "abh_tail_covar(x, n, na, m, q, B, out): op 50"},
    {"abh_pobs", py_abh_pobs, METH_VARARGS, "abh_pobs(x, out): op 58 Art 0"},
    {"abh_threshold", py_abh_threshold, METH_VARARGS, "abh_threshold(x, s, below, out): op 58 Art 1"},
    {"abh_cut_code", py_abh_cut_code, METH_VARARGS, "abh_cut_code(x, n, nb, right, include_lowest, out): op 58 Art 2"},
    {"abh_class_rows", py_abh_class_rows, METH_VARARGS, "abh_class_rows(x, nl, out): op 58 Art 3"},
    {"abh_qr_sd", py_abh_qr_sd, METH_VARARGS, "abh_qr_sd(x, out): op 58 Art 4"},
    {"abh_tail_block", py_abh_tail_block, METH_VARARGS, "abh_tail_block(x, out): op 58 Art 5"},
    {"abh_log_diff", py_abh_log_diff, METH_VARARGS, "abh_log_diff(x, nr, nc, diff, out): op 58 Art 6"},
    {"abh_vine_ic", py_abh_vine_ic, METH_VARARGS, "abh_vine_ic(x, ne, n, out): op 58 Art 8"},
    {"abh_bic_aic_order", py_abh_bic_aic_order, METH_VARARGS, "abh_bic_aic_order(x, m, out): op 58 Art 14"},
    {"abh_pct_returns", py_abh_pct_returns, METH_VARARGS, "abh_pct_returns(x, out): op 63 Art 5"},
    {"abh_equal_w", py_abh_equal_w, METH_VARARGS, "abh_equal_w(n, out): op 63 Art 7"},
    {"abh_tau_cor", py_abh_tau_cor, METH_VARARGS, "abh_tau_cor(x, out): op 63 Art 8"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */
