/* python/src/_ext_pla.cpp -- Hüllen des Bereichs PLA im Modul simlev._ext (Methodentabelle simlev_ext_pla_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_por_research.h mit allen Research-Koepfen: die hier nicht gerufenen statischen Kerne und die Bausteine des
 * Verteilers research_vec (slk_iba_verteiler.h, nur in _ext_iba.cpp) bleiben ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_por_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif
#include "_ext_slc_hull.h"   // py_warn (seit 1.7.0)

namespace {

// wf_windows(R, n, N, day, cols, nb_ptr, nb_idx, par, rows, sel, val, tl) -> (nw, n_flat, n_val, code, wo) (seit 1.7.0):
// cols int32 N, nb_ptr double (nres + 1) und nb_idx int32 oder None, par 10 (train, test, step, anchored, metric, corr,
// nres, tol, regel, art); rows None: nur zaehlen, sonst rows int32 nw x 3, sel int32 nw, val nw x 8, tl int32 N mit
// nw = Laenge von sel (Platz); mit Abbruchpruefung (GIL gehalten)
bool warn_ctx(const sl_ctx& cx);   // Warnungen des Kontexts (unten)

/* Klasse-2-Größe aus einer 64-Bit-Quelle als int: Bereich [0, 2^31 - 1] */
bool int_ok(Py_ssize_t v, const char* fn, const char* arg) {
    if (v >= 0 && v <= 2147483647) return true;
    PyErr_Format(PyExc_ValueError, "interner Fehler: %s: %s = %zd außerhalb [0, 2147483647]", fn, arg, v);
    return false;
}

/* Länge a b eines Felds (a, b >= 0) ohne Überlauf; sonst -1 (die Aufrufer prüfen das vor ext::get) */
Py_ssize_t prod_n(Py_ssize_t a, Py_ssize_t b) {
    Py_ssize_t p = 0;
    return a >= 0 && b >= 0 && !__builtin_mul_overflow(a, b, &p) ? p : -1;
}

PyObject* r_goal_dp(PyObject*, PyObject* args) {
    PyObject *oR, *og, *ocf, *otie, *ost, *opol, *ov;
    Py_ssize_t S;
    int K;
    double goal, wmin, wmax, sv;
    const char* fn = "goal_dp";
    if (!PyArg_ParseTuple(args, "OniOOddddOOOO:goal_dp", &oR, &S, &K, &og, &ocf, &goal, &wmin, &wmax, &sv, &otie, &ost,
                          &opol, &ov)) return nullptr;
    ext::Buf R, g, cf, tie, st, pol, v;
    if (S < 1 || K < 1 || prod_n(S, K) < 0 || !ext::get(oR, R, 'd', false, fn, "R", prod_n(S, K)) ||
        !ext::get(og, g, 'd', false, fn, "grid") || !ext::get(ocf, cf, 'd', false, fn, "cf") ||
        !ext::get(otie, tie, 'd', false, fn, "tie", K) || !ext::get(ost, st, 'd', true, fn, "static", K)) {
        if (!PyErr_Occurred()) PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    if (!int_ok(g.n, fn, "ng") || !int_ok(cf.n, fn, "h")) return nullptr;
    const int ng = (int) g.n, h = (int) cf.n;
    if (ng < 2 || h < 1) {
        PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    if (!ext::get(opol, pol, 'i', true, fn, "policy", (Py_ssize_t) h * ng) ||
        !ext::get(ov, v, 'd', true, fn, "value", (Py_ssize_t) ng * ((Py_ssize_t) h + 1))) return nullptr;
    int64_t nc = 0;
    double p_dp = 0.0;
    if (!ext::run([&] {
            nc = simlev::goal_dp(S, K, (int64_t) R.n, R.d(), ng, g.d(), h, cf.d(), goal, wmin, wmax, sv,
                                 (int64_t) tie.n, tie.d(), st.d(), (int64_t) pol.n, pol.i(), (int64_t) v.n, v.d(),
                                 &p_dp);
        }, false)) return nullptr;                       // mit GIL: Abbruchpruefung je Periode
    if (nc < 0) {
        PyErr_Format(PyExc_ValueError, "%s: Fehler der Normalverteilung", fn);
        return nullptr;
    }
    return Py_BuildValue("(Ld)", (long long) nc, p_dp);
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression. Zufallszustand als schreibbarer
// Puffer von 32 Byte (wie _ext_boo.cpp): Rechnung auf einer Kopie, Rueckschreiben nur bei Erfolg. Mit GIL
// (Abbruchpruefung je Wiederholung). Warnungen des Kontexts wie research_vec.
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

// goal_forward(state, R, S, K, grid, cf, policy, par, terminal, choice, success, kz) -> warn (seit 1.7.0): R spaltenweise
// S x K, policy int32 horizon x ng spaltenweise, par (start, goal, wmin, n_sim, p_dp), choice int32 horizon x n_sim,
// success int32 (0/1, NA = INT_MIN), kz 3 (p_sim, se, tol)
PyObject* r_goal_forward(PyObject*, PyObject* args) {
    PyObject *os, *oR, *og, *ocf, *opol, *opar, *ot, *och, *osu, *okz;
    Py_ssize_t S;
    int K;
    const char* fn = "goal_forward";
    if (!PyArg_ParseTuple(args, "OOniOOOOOOOO:goal_forward", &os, &oR, &S, &K, &og, &ocf, &opol, &opar, &ot, &och, &osu, &okz))
        return nullptr;
    State St;
    sl_rng r;
    ext::Buf R, g, cf, pol, par, t, ch, su, kz;
    if (S < 0 || K < 0 || prod_n(S, K) < 0) {
        PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    if (!get_state(os, St, &r) || !ext::get(oR, R, 'd', false, fn, "R", prod_n(S, K)) ||
        !ext::get(og, g, 'd', false, fn, "grid") || !ext::get(ocf, cf, 'd', false, fn, "cf") ||
        !ext::get(opol, pol, 'i', false, fn, "policy", prod_n(g.n, cf.n)) ||
        !ext::get(opar, par, 'd', false, fn, "par", 5))
        return nullptr;
    const double* q = par.d();
    if (!(q[3] >= 1 && q[3] <= 9007199254740992.0)) {
        PyErr_SetString(PyExc_ValueError, "interner Fehler: goal_forward n_sim");
        return nullptr;
    }
    const Py_ssize_t n = (Py_ssize_t) q[3];
    if (prod_n(cf.n, n) < 0) {
        PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    if (!ext::get(ot, t, 'd', true, fn, "terminal", n) ||
        !ext::get(och, ch, 'i', true, fn, "choice", prod_n(cf.n, n)) ||
        !ext::get(osu, su, 'i', true, fn, "success", n) || !ext::get(okz, kz, 'd', true, fn, "kz", 3))
        return nullptr;
    bool ok = true;
    int warn = 0;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::goal_forward(S, K, (int64_t) R.n, R.d(), (int64_t) g.n, g.d(), (int64_t) cf.n, cf.d(),
                                      (int64_t) pol.n, pol.i(), q[0], q[1], q[2], (int64_t) n, q[4], &r, t.d(),
                                      (int64_t) ch.n, ch.i(), su.i(), (int64_t) kz.n, kz.d(), &warn, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: goal_forward%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    std::memcpy(St.view.buf, r.s, 32);
    if (!warn_ctx(cx)) return nullptr;
    return PyLong_FromLong(warn);
}

}  // namespace

extern "C" {

PyMethodDef simlev_ext_pla_methods[] = {
    {"goal_forward", r_goal_forward, METH_VARARGS,
     "goal_forward(state, R, S, K, grid, cf, policy, par, terminal, choice, success, kz) -> warn  (seit 1.7.0)"},
    {"goal_dp", r_goal_dp, METH_VARARGS,
     "goal_dp(R, S, K, grid, cf, goal, wmin, wmax, sv, tie, static, policy, value) -> (collapsed, p_dp)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */
