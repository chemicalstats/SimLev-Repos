/*
 * python/src/_ext_research.cpp -- Python-Huellen der Kerne aus research_core_impl.h
 *
 * Gemeinsamer Kern mit R und Julia (core/research_core_impl.h, Kopie in src/core/);
 * aufgerufen aus simlev._optimize_core, _dependence_core und _signals_core, die vorher
 * wie R umwandeln. Matrizen
 * kommen spaltenweise als flache double-Puffer mit Zeilen- und Spaltenzahl;
 * Ergebnisse fester Laenge schreibt der Kern in vom Aufrufer bereitgestellte
 * Puffer (out), Ergebnisse veraenderlicher Laenge kommen als bytearray zurueck.
 *
 *   proj_box_simplex(v, lo, hi, out)
 *   qp_box_simplex(Q, nr, nc, cvec, lo, hi, w0, L, maxit, tol, out)
 *   opt_weights(R, T, N, S, mu, lo, hi, budget, par, w, warn), frontier(R, T, N, S, lo, hi, par, W, ret, vol, sharpe, keep,
 *     m, avol)  (seit 1.6.7; Gewichte von .opt_core und portfolio_frontier; bis 1.6.6 qp_max_ratio)
 *   wf_windows(R, n, N, day, cols, nb_ptr, nb_idx, par, rows, sel, val, tl) -> (nw, n_flat, n_val, code, wo),
 *   wf_series(R, n, N, day, rows, sel, val, trow, series, out) -> m  (seit 1.6.7; overfit_walk_forward; rows None: nur
 *     zaehlen; nb_ptr double, nb_idx int32 oder None)
 *   min_cvar_core(R, T, N, alpha, lo, hi, w0, zeta0, scales, maxit, out)
 *   min_cdar_core(R, T, N, alpha, lo, hi, iters, out)
 *   quantile_reg_core(y, X, n, p, tau, beta0, sc, tol, maxit) -> (beta | None, optimal)
 *   hmm_em(X, Tn, d, k, mu, S, A, p0, n_iter, tol, ridge, filt, smooth, lB) -> (status, ll, iter, abbruch)  (seit 1.5.0;
 *     mu, S, A an Ort und Stelle; Matrizen spaltenweise)
 *   goal_dp(R, S, K, grid, cf, goal, wmin, wmax, sv, tie, static, policy, value) -> (collapsed, p_dp)  (seit 1.5.0;
 *     policy int32 horizon x ng, value ng x (horizon + 1))
 *   pbo_cscv(B, T, combos, half, metric, S, N, lam, isb, oosb, oosm)  (seit 1.5.0; B 5 x S x N, T 5 x N, combos
 *     int32 S/2 x C 1-basiert)
 *   wrapper_nav_core(G, day, yr, fee, pf, S, d0, nav, gross, fee_t, acc, paid, hwm) -> bad  (seit 1.5.1;
 *     core/wrapper_core_impl.h; yr int32; bad -1 oder erster Tag ohne Anteilswert, 0-basiert)
 *   roll_mean_core(x, n, out)
 *   kendall_tau_core(x, y) -> float
 *   roll_cov_core(x, y, n, out)
 *   roll_max_core(x, w, zero, out)  (seit 1.6.3; rollierendes Maximum, NaN als -Inf, zero 0/1 wie im Kern)
 *   sharpe_delta(ra, rb, day, par, out, aux, info), sharpe_boot(state, ra, rb, par, out),
 *   reality_check(state, R, T, K, b, par, fbar, out), tail_reg_boot(state, y, X1, n, p, tau, est, par, se, lo, hi, info)
 *     (seit 1.6.7; sharpe_test, overfit_reality_check, Bootstrap von tail_regression; state = Zufallszustand, 32 Byte)
 *
 * Die Huellen pruefen die Laengen so, dass der Kern nur innerhalb der Puffer liest
 * und schreibt (die R-Kerne setzen dieselben Laengen stillschweigend voraus); andere
 * Eingaben weisen die aufrufenden Python-Funktionen vorher ab (die reinen Python-Kerne
 * als Rueckfall sind seit 1.0.0 entfallen).
 */
#include "_ext_common.h"
#include "core/research_core_impl.h"
#include "core/wrapper_core_impl.h"
#include "_ext_slc_hull.h"   // py_warn (seit 1.6.7)

namespace {

bool need_len(const ext::Buf& b, Py_ssize_t len, const char* fn, const char* name) {
    if (b.n < len) {
        PyErr_Format(PyExc_ValueError, "%s: '%s' ist zu kurz (%zd statt mindestens %zd).", fn, name, b.n, len);
        return false;
    }
    return true;
}

bool mat_dims(const ext::Buf& b, int nr, int nc, const char* fn, const char* name) {
    if (nr < 0 || nc < 0 || (Py_ssize_t) nr * nc != b.n) {
        PyErr_Format(PyExc_ValueError, "%s: '%s' passt nicht zu %d x %d.", fn, name, nr, nc);
        return false;
    }
    return true;
}


PyObject* r_proj(PyObject*, PyObject* args) {
    PyObject *ov, *olo, *ohi, *oout;
    const char* fn = "proj_box_simplex";
    if (!PyArg_ParseTuple(args, "OOOO:proj_box_simplex", &ov, &olo, &ohi, &oout)) return nullptr;
    ext::Buf v, lo, hi, out;
    if (!ext::get(ov, v, 'd', false, fn, "v")) return nullptr;
    const Py_ssize_t n = v.n;
    if (!ext::get(olo, lo, 'd', false, fn, "lo", n) || !ext::get(ohi, hi, 'd', false, fn, "hi", n) ||
        !ext::get(oout, out, 'd', true, fn, "out", n)) return nullptr;
    if (!ext::run([&] { simlev::proj_box_simplex(v.d(), lo.d(), hi.d(), (int) n, out.d()); })) return nullptr;
    Py_RETURN_NONE;
}

PyObject* r_qp(PyObject*, PyObject* args) {
    PyObject *oQ, *oc, *olo, *ohi, *ow0, *oout;
    int nr, nc, maxit;
    double L, tol;
    const char* fn = "qp_box_simplex";
    if (!PyArg_ParseTuple(args, "OiiOOOOdidO:qp_box_simplex", &oQ, &nr, &nc, &oc, &olo, &ohi, &ow0, &L,
                          &maxit, &tol, &oout)) return nullptr;
    ext::Buf Q, c, lo, hi, w0, out;
    if (!ext::get(oQ, Q, 'd', false, fn, "Q") || !mat_dims(Q, nr, nc, fn, "Q") ||
        !ext::get(oc, c, 'd', false, fn, "cvec") || !ext::get(olo, lo, 'd', false, fn, "lo") ||
        !ext::get(ohi, hi, 'd', false, fn, "hi") || !ext::get(ow0, w0, 'd', false, fn, "w0") ||
        !ext::get(oout, out, 'd', true, fn, "out", nc)) return nullptr;
    if (nr < nc) {
        PyErr_Format(PyExc_ValueError, "%s: 'Q' braucht mindestens so viele Zeilen wie Spalten.", fn);
        return nullptr;
    }
    if (!need_len(c, nc, fn, "cvec") || !need_len(lo, nc, fn, "lo") || !need_len(hi, nc, fn, "hi") ||
        !need_len(w0, nc, fn, "w0")) return nullptr;
    if (!ext::run([&] {
            ext::Vec w = simlev::qp_box_simplex(ext::mat(Q, nr, nc), ext::vec(c), ext::vec(lo), ext::vec(hi),
                                                ext::vec(w0), L, maxit, tol);
            ext::put(out, w.ptr, w.len);
        })) return nullptr;
    Py_RETURN_NONE;
}

// opt_weights(R, T, N, S, mu, lo, hi, budget, par, w, warn) -> (code, info, msg) (seit 1.6.7): R T x N und S N x N
// spaltenweise, mu und budget N oder None, par 7 = (ppy, method, risk_free, risk_aversion, alpha, coarse, regel), w N,
// warn 8 (Zaehler; research_core_impl.h opt_weights)
PyObject* r_opt_weights(PyObject*, PyObject* args) {
    PyObject *oR, *oS, *omu, *olo, *ohi, *obu, *opar, *ow, *owarn;
    int T, N;
    const char* fn = "opt_weights";
    if (!PyArg_ParseTuple(args, "OiiOOOOOOOO:opt_weights", &oR, &T, &N, &oS, &omu, &olo, &ohi, &obu, &opar, &ow, &owarn))
        return nullptr;
    ext::Buf R, S, mu, lo, hi, bu, par, w, warn;
    if (!ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, T, N, fn, "R") || !ext::get(oS, S, 'd', false, fn, "S") ||
        !mat_dims(S, N, N, fn, "S") || !ext::get(olo, lo, 'd', false, fn, "lo", N) ||
        !ext::get(ohi, hi, 'd', false, fn, "hi", N) || !ext::get(opar, par, 'd', false, fn, "par", 7) ||
        !ext::get(ow, w, 'd', true, fn, "w", N) || !ext::get(owarn, warn, 'd', true, fn, "warn", 8)) return nullptr;
    if (omu != Py_None && !ext::get(omu, mu, 'd', false, fn, "mu", N)) return nullptr;
    if (obu != Py_None && !ext::get(obu, bu, 'd', false, fn, "budget", N)) return nullptr;
    const double* q = par.d();
    bool ok = true;
    int code = 0, info = 0;
    int64_t nw[8];
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::opt_weights(T, N, R.d(), S.d(), q[0], omu != Py_None ? mu.d() : nullptr, (int) q[1], lo.d(), hi.d(), q[2],
                                     q[3], obu != Py_None ? bu.d() : nullptr, q[4], (int) q[5], (int) q[6], w.d(), &code, nw,
                                     &info, &cx);
        })) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: opt_weights%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    for (int i = 0; i < 8; ++i) warn.d()[i] = (double) nw[i];
    return Py_BuildValue("iis", code, info, code == 4 ? cx.msg : "");
}

// frontier(R, T, N, S, lo, hi, par, W, ret, vol, sharpe, keep, m, avol) -> (nneg, code, msg) (seit 1.6.7): par 3 =
// (ppy, n, risk_free), W n x N spaltenweise, keep int32 (0/1); mit Abbruchpruefung (GIL gehalten)
PyObject* r_frontier(PyObject*, PyObject* args) {
    PyObject *oR, *oS, *olo, *ohi, *opar, *oW, *oret, *ovol, *osh, *okeep, *om, *oav;
    int T, N;
    const char* fn = "frontier";
    if (!PyArg_ParseTuple(args, "OiiOOOOOOOOOOO:frontier", &oR, &T, &N, &oS, &olo, &ohi, &opar, &oW, &oret, &ovol, &osh,
                          &okeep, &om, &oav)) return nullptr;
    ext::Buf R, S, lo, hi, par, W, ret, vol, sh, keep, m, av;
    if (!ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, T, N, fn, "R") || !ext::get(oS, S, 'd', false, fn, "S") ||
        !mat_dims(S, N, N, fn, "S") || !ext::get(olo, lo, 'd', false, fn, "lo", N) ||
        !ext::get(ohi, hi, 'd', false, fn, "hi", N) || !ext::get(opar, par, 'd', false, fn, "par", 3)) return nullptr;
    const double* q = par.d();
    if (!(q[1] >= 0) || q[1] > INT_MAX) { PyErr_SetString(PyExc_ValueError, "interner Fehler: frontier: n"); return nullptr; }
    const Py_ssize_t n = (Py_ssize_t) q[1];
    if (!ext::get(oW, W, 'd', true, fn, "W", n * N) || !ext::get(oret, ret, 'd', true, fn, "ret", n) ||
        !ext::get(ovol, vol, 'd', true, fn, "vol", n) || !ext::get(osh, sh, 'd', true, fn, "sharpe", n) ||
        !ext::get(okeep, keep, 'i', true, fn, "keep", n) || !ext::get(om, m, 'd', true, fn, "m", N) ||
        !ext::get(oav, av, 'd', true, fn, "avol", N)) return nullptr;
    bool ok = true;
    int code = 0;
    int64_t nneg = 0;
    std::vector<unsigned char> kp((size_t) n);
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::frontier(T, N, R.d(), S.d(), q[0], lo.d(), hi.d(), (int64_t) n, q[2], W.d(), ret.d(), vol.d(), sh.d(),
                                  kp.data(), m.d(), av.d(), &nneg, &code, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: frontier%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    for (Py_ssize_t k = 0; k < n; ++k) keep.i()[k] = kp[k];
    return Py_BuildValue("Lis", (long long) nneg, code, code == 4 ? cx.msg : "");
}

// wf_windows(R, n, N, day, cols, nb_ptr, nb_idx, par, rows, sel, val, tl) -> (nw, n_flat, n_val, code, wo) (seit 1.6.7):
// cols int32 N, nb_ptr double (nres + 1) und nb_idx int32 oder None, par 10 (train, test, step, anchored, metric, corr,
// nres, tol, regel, art); rows None: nur zaehlen, sonst rows int32 nw x 3, sel int32 nw, val nw x 8, tl int32 N mit
// nw = Laenge von sel (Platz); mit Abbruchpruefung (GIL gehalten)
bool warn_ctx(const sl_ctx& cx);   // Warnungen des Kontexts (unten)
PyObject* r_wf_windows(PyObject*, PyObject* args) {
    PyObject *oR, *oday, *ocols, *optr, *oidx, *opar, *orows, *osel, *oval, *otl;
    int n, N;
    const char* fn = "wf_windows";
    if (!PyArg_ParseTuple(args, "OiiOOOOOOOOO:wf_windows", &oR, &n, &N, &oday, &ocols, &optr, &oidx, &opar, &orows, &osel,
                          &oval, &otl)) return nullptr;
    ext::Buf R, day, cols, pb, ib, par, rows, sel, val, tl;
    if (!ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, n, N, fn, "R") || !ext::get(oday, day, 'd', false, fn, "day", n) ||
        !ext::get(ocols, cols, 'i', false, fn, "cols", N) || !ext::get(opar, par, 'd', false, fn, "par", 10)) return nullptr;
    const double* q = par.d();
    std::vector<int64_t> ptr;
    const int32_t* idx = nullptr;
    if (optr != Py_None) {
        if (!(q[6] >= 0) || !ext::get(optr, pb, 'd', false, fn, "nb_ptr", (Py_ssize_t) q[6] + 1) ||
            !ext::get(oidx, ib, 'i', false, fn, "nb_idx")) return nullptr;
        ptr.assign(pb.d(), pb.d() + pb.n);
        if (ptr.back() > (int64_t) ib.n) { PyErr_SetString(PyExc_ValueError, "interner Fehler: wf_windows: nb_idx"); return nullptr; }
        idx = ib.i();
    }
    int32_t *pr = nullptr, *ps = nullptr;
    double* pv = nullptr;
    int64_t nw = 0;
    if (orows != Py_None) {
        if (!ext::get(osel, sel, 'i', true, fn, "sel")) return nullptr;
        nw = (int64_t) sel.n;
        if (!ext::get(orows, rows, 'i', true, fn, "rows", 3 * nw) || !ext::get(oval, val, 'd', true, fn, "val", 8 * nw) ||
            !ext::get(otl, tl, 'i', true, fn, "tl", N)) return nullptr;
        pr = rows.i(); ps = sel.i(); pv = val.d();
    }
    bool ok = true;
    int code = 0;
    int64_t nf = 0, nv = 0, wo = 0;
    std::vector<unsigned char> t((size_t) N);
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::wf_windows(n, N, R.d(), day.d(), q[0], q[1], q[2], (int) q[3], (int) q[4], (int) q[5], (int64_t) q[6],
                                    cols.i(), ptr.empty() ? nullptr : ptr.data(), idx, q[7], (int) q[8], (int) q[9], &nw, pr, ps,
                                    pv, &nf, &nv, t.data(), &code, &wo, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_SetString(PyExc_ValueError, "interner Fehler: wf_windows"); return nullptr; }
    if (pr) for (int k = 0; k < N; ++k) tl.i()[k] = t[(size_t) k];
    if (!warn_ctx(cx)) return nullptr;
    return Py_BuildValue("LLLiL", (long long) nw, (long long) nf, (long long) nv, code, (long long) wo);
}

// wf_series(R, n, N, day, rows, sel, val, trow, series, out) -> m (seit 1.6.7): rows int32 nw x 3, sel int32 nw, val
// nw x 8; trow int32 n Plaetze, series 3 n Plaetze (genutzt m x 3 spaltenweise), out 10 (hind, cagr 3, yrs, smry 5)
PyObject* r_wf_series(PyObject*, PyObject* args) {
    PyObject *oR, *oday, *orows, *osel, *oval, *otr, *ose, *oout;
    int n, N;
    const char* fn = "wf_series";
    if (!PyArg_ParseTuple(args, "OiiOOOOOOO:wf_series", &oR, &n, &N, &oday, &orows, &osel, &oval, &otr, &ose, &oout))
        return nullptr;
    ext::Buf R, day, rows, sel, val, tr, se, out;
    if (!ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, n, N, fn, "R") || !ext::get(oday, day, 'd', false, fn, "day", n) ||
        !ext::get(osel, sel, 'i', false, fn, "sel")) return nullptr;
    const int64_t nw = (int64_t) sel.n;
    if (!ext::get(orows, rows, 'i', false, fn, "rows", 3 * nw) || !ext::get(oval, val, 'd', false, fn, "val", 8 * nw) ||
        !ext::get(otr, tr, 'i', true, fn, "trow", n) || !ext::get(ose, se, 'd', true, fn, "series", 3 * (Py_ssize_t) n) ||
        !ext::get(oout, out, 'd', true, fn, "out", 10)) return nullptr;
    bool ok = true;
    int64_t m = 0;
    int32_t h = 0;
    double* o = out.d();
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::wf_series(n, N, R.d(), day.d(), nw, rows.i(), sel.i(), val.d(), &m, tr.i(), se.d(), &h, o + 1, o + 4,
                                   o + 5, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_SetString(PyExc_ValueError, "interner Fehler: wf_series"); return nullptr; }
    o[0] = h;
    return PyLong_FromLongLong((long long) m);
}

PyObject* r_cvar(PyObject*, PyObject* args) {
    PyObject *oR, *olo, *ohi, *ow0, *osc, *oout;
    int T, N, maxit;
    double alpha, zeta0;
    const char* fn = "min_cvar_core";
    if (!PyArg_ParseTuple(args, "OiidOOOdOiO:min_cvar_core", &oR, &T, &N, &alpha, &olo, &ohi, &ow0, &zeta0,
                          &osc, &maxit, &oout)) return nullptr;
    ext::Buf R, lo, hi, w0, sc, out;
    if (!ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, T, N, fn, "R") ||
        !ext::get(olo, lo, 'd', false, fn, "lo") || !ext::get(ohi, hi, 'd', false, fn, "hi") ||
        !ext::get(ow0, w0, 'd', false, fn, "w0") || !ext::get(osc, sc, 'd', false, fn, "scales") ||
        !ext::get(oout, out, 'd', true, fn, "out", N + 1)) return nullptr;
    if (!need_len(lo, N, fn, "lo") || !need_len(hi, N, fn, "hi") || !need_len(w0, N, fn, "w0")) return nullptr;
    if (!ext::run([&] {
            ext::Vec x = simlev::min_cvar_core(ext::mat(R, T, N), alpha, ext::vec(lo), ext::vec(hi), ext::vec(w0),
                                               zeta0, ext::vec(sc), maxit);
            ext::put(out, x.ptr, x.len);
        })) return nullptr;
    Py_RETURN_NONE;
}

PyObject* r_cdar(PyObject*, PyObject* args) {
    PyObject *oR, *olo, *ohi, *oout;
    int T, N, iters;
    double alpha;
    const char* fn = "min_cdar_core";
    if (!PyArg_ParseTuple(args, "OiidOOiO:min_cdar_core", &oR, &T, &N, &alpha, &olo, &ohi, &iters, &oout))
        return nullptr;
    ext::Buf R, lo, hi, out;
    if (!ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, T, N, fn, "R") ||
        !ext::get(olo, lo, 'd', false, fn, "lo") || !ext::get(ohi, hi, 'd', false, fn, "hi") ||
        !ext::get(oout, out, 'd', true, fn, "out", N)) return nullptr;
    if (!need_len(lo, N, fn, "lo") || !need_len(hi, N, fn, "hi")) return nullptr;
    if (!ext::run([&] {
            ext::Vec best = simlev::min_cdar_core(ext::mat(R, T, N), alpha, ext::vec(lo), ext::vec(hi), iters);
            ext::put(out, best.ptr, best.len);
        })) return nullptr;
    Py_RETURN_NONE;
}

PyObject* r_qreg(PyObject*, PyObject* args) {
    PyObject *oy, *oX, *ob0;
    int n, p, maxit;
    double tau, sc, tol;
    const char* fn = "quantile_reg_core";
    if (!PyArg_ParseTuple(args, "OOiidOddi:quantile_reg_core", &oy, &oX, &n, &p, &tau, &ob0, &sc, &tol, &maxit))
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

PyObject* r_hmm_em(PyObject*, PyObject* args) {
    PyObject *oX, *omu, *oS, *oA, *op0, *orid, *of, *osm, *olb;
    int Tn, d, k, n_iter;
    double tol;
    const char* fn = "hmm_em";
    if (!PyArg_ParseTuple(args, "OiiiOOOOidOOOO:hmm_em", &oX, &Tn, &d, &k, &omu, &oS, &oA, &op0, &n_iter, &tol, &orid,
                          &of, &osm, &olb)) return nullptr;
    if (Tn < 1 || d < 1 || k < 1) {
        PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    ext::Buf X, mu, S, A, p0, rid, f, sm, lb;
    const Py_ssize_t TK = (Py_ssize_t) Tn * k;
    if (!ext::get(oX, X, 'd', false, fn, "X", (Py_ssize_t) Tn * d) ||
        !ext::get(omu, mu, 'd', true, fn, "mu", (Py_ssize_t) k * d) ||
        !ext::get(oS, S, 'd', true, fn, "S", (Py_ssize_t) d * d * k) ||
        !ext::get(oA, A, 'd', true, fn, "A", (Py_ssize_t) k * k) || !ext::get(op0, p0, 'd', true, fn, "p0", k) ||
        !ext::get(orid, rid, 'd', false, fn, "ridge", (Py_ssize_t) d * d) ||
        !ext::get(of, f, 'd', true, fn, "filtered", TK) || !ext::get(osm, sm, 'd', true, fn, "smoothed", TK) ||
        !ext::get(olb, lb, 'd', true, fn, "lB", TK)) return nullptr;
    int st = 0, iter = 0, abbruch = 0;
    double ll = 0.0;
    if (!ext::run([&] {
            st = simlev::hmm_em(Tn, d, k, X.d(), mu.d(), S.d(), A.d(), p0.d(), n_iter, tol, rid.d(), &ll, f.d(), sm.d(),
                                lb.d(), &iter, &abbruch);
        }, false)) return nullptr;                       // mit GIL: Abbruchpruefung je Iteration
    return Py_BuildValue("(idii)", st, ll, iter, abbruch);
}

PyObject* r_goal_dp(PyObject*, PyObject* args) {
    PyObject *oR, *og, *ocf, *otie, *ost, *opol, *ov;
    int S, K;
    double goal, wmin, wmax, sv;
    const char* fn = "goal_dp";
    if (!PyArg_ParseTuple(args, "OiiOOddddOOOO:goal_dp", &oR, &S, &K, &og, &ocf, &goal, &wmin, &wmax, &sv, &otie, &ost,
                          &opol, &ov)) return nullptr;
    ext::Buf R, g, cf, tie, st, pol, v;
    if (S < 1 || K < 1 || !ext::get(oR, R, 'd', false, fn, "R", (Py_ssize_t) S * K) ||
        !ext::get(og, g, 'd', false, fn, "grid") || !ext::get(ocf, cf, 'd', false, fn, "cf") ||
        !ext::get(otie, tie, 'd', false, fn, "tie", K) || !ext::get(ost, st, 'd', true, fn, "static", K)) {
        if (!PyErr_Occurred()) PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    const int ng = (int) g.n, h = (int) cf.n;
    if (ng < 2 || h < 1) {
        PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    if (!ext::get(opol, pol, 'i', true, fn, "policy", (Py_ssize_t) h * ng) ||
        !ext::get(ov, v, 'd', true, fn, "value", (Py_ssize_t) ng * (h + 1))) return nullptr;
    int64_t nc = 0;
    double p_dp = 0.0;
    if (!ext::run([&] {
            nc = simlev::goal_dp(S, K, R.d(), ng, g.d(), h, cf.d(), goal, wmin, wmax, sv, tie.d(), st.d(), pol.i(), v.d(),
                                 &p_dp);
        }, false)) return nullptr;                       // mit GIL: Abbruchpruefung je Periode
    if (nc < 0) {
        PyErr_Format(PyExc_ValueError, "%s: Fehler der Normalverteilung", fn);
        return nullptr;
    }
    return Py_BuildValue("(Ld)", (long long) nc, p_dp);
}

PyObject* r_wrapper_nav(PyObject*, PyObject* args) {
    PyObject *oG, *od, *oy, *o1, *o2, *o3, *o4, *o5, *o6;
    double fee, pf, S, d0;
    const char* fn = "wrapper_nav_core";
    if (!PyArg_ParseTuple(args, "OOOddddOOOOOO:wrapper_nav_core", &oG, &od, &oy, &fee, &pf, &S, &d0, &o1, &o2, &o3, &o4,
                          &o5, &o6))
        return nullptr;
    ext::Buf G, day, yr, nav, gross, fe, acc, paid, hwm;
    if (!ext::get(oG, G, 'd', false, fn, "G")) return nullptr;
    const Py_ssize_t n = G.n;
    if (!ext::get(od, day, 'd', false, fn, "day", n) || !ext::get(oy, yr, 'i', false, fn, "yr", n) ||
        !ext::get(o1, nav, 'd', true, fn, "nav", n) || !ext::get(o2, gross, 'd', true, fn, "gross", n) ||
        !ext::get(o3, fe, 'd', true, fn, "fee_t", n) || !ext::get(o4, acc, 'd', true, fn, "acc", n) ||
        !ext::get(o5, paid, 'd', true, fn, "paid", n) || !ext::get(o6, hwm, 'd', true, fn, "hwm", n)) return nullptr;
    std::vector<int64_t> y((std::size_t) n);
    for (Py_ssize_t i = 0; i < n; i++) y[(std::size_t) i] = yr.i()[i];
    int64_t bad = -1;
    if (!ext::run([&] {
            bad = simlev::wrapper_nav_core(n, G.d(), day.d(), y.data(), fee, pf, S, d0, nav.d(), gross.d(), fe.d(), acc.d(),
                                           paid.d(), hwm.d());
        }, false)) return nullptr;
    return PyLong_FromLongLong((long long) bad);
}

PyObject* r_pbo_cscv(PyObject*, PyObject* args) {
    PyObject *oB, *oT, *oc, *ol, *oi, *oo, *om;
    double half;
    int metric, S, N;
    const char* fn = "pbo_cscv";
    if (!PyArg_ParseTuple(args, "OOOdiiiOOOO:pbo_cscv", &oB, &oT, &oc, &half, &metric, &S, &N, &ol, &oi, &oo, &om))
        return nullptr;
    if (S < 2 || S % 2 || N < 1) {
        PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    if (metric < 0 || metric > 3) {   // seit 1.6.4 wie die Julia-Huelle
        PyErr_Format(PyExc_ValueError, "%s: metric muss 0, 1, 2 oder 3 sein", fn);
        return nullptr;
    }
    ext::Buf B, T, cb, lam, isb, oosb, oosm;
    if (!ext::get(oB, B, 'd', false, fn, "B", (Py_ssize_t) 5 * S * N) || !ext::get(oT, T, 'd', false, fn, "T", (Py_ssize_t) 5 * N) ||
        !ext::get(oc, cb, 'i', false, fn, "combos")) return nullptr;
    if (cb.n % (S / 2)) {
        PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    const int C = (int) (cb.n / (S / 2));
    for (Py_ssize_t i = 0; i < cb.n; i++)
        if (cb.i()[i] < 1 || cb.i()[i] > S) {
            PyErr_Format(PyExc_ValueError, "%s: Block ausserhalb 1..%d", fn, S);
            return nullptr;
        }
    if (!ext::get(ol, lam, 'd', true, fn, "lam", C) || !ext::get(oi, isb, 'd', true, fn, "isb", C) ||
        !ext::get(oo, oosb, 'd', true, fn, "oosb", C) || !ext::get(om, oosm, 'd', true, fn, "oosm", C)) return nullptr;
    if (!ext::run([&] {
            simlev::pbo_cscv(S, N, C, B.d(), T.d(), cb.i(), half, metric, lam.d(), isb.d(), oosb.d(), oosm.d());
        }, false)) return nullptr;                       // mit GIL: Abbruchpruefung je Block
    Py_RETURN_NONE;
}

PyObject* r_rmean(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    int n;
    const char* fn = "roll_mean_core";
    if (!PyArg_ParseTuple(args, "OiO:roll_mean_core", &ox, &n, &oout)) return nullptr;
    ext::Buf x, out;
    if (!ext::get(ox, x, 'd', false, fn, "x") || !ext::get(oout, out, 'd', true, fn, "out", x.n)) return nullptr;
    if (!ext::run([&] {
            ext::Vec r = simlev::roll_mean_core(ext::vec(x), n);
            ext::put(out, r.ptr, r.len);
        })) return nullptr;
    Py_RETURN_NONE;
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

PyObject* r_rcov(PyObject*, PyObject* args) {
    PyObject *ox, *oy, *oout;
    int n;
    const char* fn = "roll_cov_core";
    if (!PyArg_ParseTuple(args, "OOiO:roll_cov_core", &ox, &oy, &n, &oout)) return nullptr;
    ext::Buf x, y, out;
    if (!ext::get(ox, x, 'd', false, fn, "x") || !ext::get(oy, y, 'd', false, fn, "y") ||
        !ext::get(oout, out, 'd', true, fn, "out", x.n)) return nullptr;
    if (!ext::run([&] {
            ext::Vec r = simlev::roll_cov_core(ext::vec(x), ext::vec(y), n);
            ext::put(out, r.ptr, r.len);
        })) return nullptr;
    Py_RETURN_NONE;
}

// Rollierendes Maximum (seit 1.6.3): out[i] = max(x[max(0, i - w + 1) .. i]), NaN als -Inf; w >= 1, zero 0 oder 1
PyObject* r_rmax(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    Py_ssize_t w;
    int zero;
    const char* fn = "roll_max_core";
    if (!PyArg_ParseTuple(args, "OniO:roll_max_core", &ox, &w, &zero, &oout)) return nullptr;
    ext::Buf x, out;
    if (!ext::get(ox, x, 'd', false, fn, "x") || !ext::get(oout, out, 'd', true, fn, "out", x.n)) return nullptr;
    if (w < 1 || (zero != 0 && zero != 1)) {
        PyErr_SetString(PyExc_ValueError, "roll_max_core: Fenster muss >= 1 und zero 0 oder 1 sein");
        return nullptr;
    }
    if (!ext::run([&] { simlev::roll_max_core(x.n, x.d(), w, zero, out.d()); })) return nullptr;
    Py_RETURN_NONE;
}

// Hilfskerne seit 1.6.5 (simlev::research_vec): op, x, par, out (out vom Aufrufer, Laenge = Ergebnislaenge)
PyObject* r_research_vec(PyObject*, PyObject* args) {
    PyObject *ox, *op_, *oout;
    int op;
    const char* fn = "research_vec";
    if (!PyArg_ParseTuple(args, "iOOO:research_vec", &op, &ox, &op_, &oout)) return nullptr;
    ext::Buf x, par, out;
    if (!ext::get(ox, x, 'd', false, fn, "x") || !ext::get(op_, par, 'd', false, fn, "par") ||
        !ext::get(oout, out, 'd', true, fn, "out")) return nullptr;
    bool ok = true;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] { ok = simlev::research_vec(op, x.n, x.d(), par.n, par.d(), out.n, out.d(), &cx); })) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "research_vec: Abmessungen passen nicht (op %d)", op); return nullptr; }
    // seit 1.6.7: Warnungen der Verteilungsbausteine wie finish in _ext_slc_hull.h
    for (int i = 0; i < cx.n_warn; i++)
        if (py_warn(cx.warn[i]) < 0) return nullptr;
    Py_RETURN_NONE;
}

// ---------------------------------------------------------------------------
// Seit 1.6.7: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression. Zufallszustand als schreibbarer
// Puffer von 32 Byte (wie _ext_slc_models.cpp): Rechnung auf einer Kopie, Rueckschreiben nur bei Erfolg. Mit GIL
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

// sharpe_delta(ra, rb, day, par, out, aux, info): par 8 wie R C_sharpe_delta, out 9, aux 4, info 4 (block, fertig, code, flags)
PyObject* r_sharpe_delta(PyObject*, PyObject* args) {
    PyObject *ora, *orb, *oday, *opar, *oout, *oaux, *oinf;
    const char* fn = "sharpe_delta";
    if (!PyArg_ParseTuple(args, "OOOOOOO:sharpe_delta", &ora, &orb, &oday, &opar, &oout, &oaux, &oinf)) return nullptr;
    ext::Buf ra, rb, day, par, out, aux, inf;
    if (!ext::get(ora, ra, 'd', false, fn, "ra") || !ext::get(orb, rb, 'd', false, fn, "rb", ra.n) ||
        !ext::get(oday, day, 'd', false, fn, "day") || !ext::get(opar, par, 'd', false, fn, "par", 8) ||
        !ext::get(oout, out, 'd', true, fn, "out", 9) || !ext::get(oaux, aux, 'd', true, fn, "aux", 4) ||
        !ext::get(oinf, inf, 'd', true, fn, "info", 4)) return nullptr;
    const double* q = par.d();
    bool ok = true;
    double blk = 0.0;
    int fertig = 0, code = 0, flags = 0;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::sharpe_delta((int64_t) ra.n, ra.d(), rb.d(), (int64_t) day.n, day.d(), q[0], (int) q[1], (int) q[2],
                                      (int) q[3], (int) q[4], q[5], (int) q[6], (int) q[7], out.d(), aux.d(), &blk, &fertig,
                                      &code, &flags, &cx);
        })) return nullptr;
    if (!ok) { PyErr_SetString(PyExc_ValueError, "interner Fehler: sharpe_delta"); return nullptr; }
    inf.d()[0] = blk; inf.d()[1] = fertig; inf.d()[2] = code; inf.d()[3] = flags;
    if (!warn_ctx(cx)) return nullptr;
    Py_RETURN_NONE;
}

// goal_forward(state, R, S, K, grid, cf, policy, par, terminal, choice, success, kz) -> warn (seit 1.6.7): R spaltenweise
// S x K, policy int32 horizon x ng spaltenweise, par (start, goal, wmin, n_sim, p_dp), choice int32 horizon x n_sim,
// success int32 (0/1, NA = INT_MIN), kz 3 (p_sim, se, tol)
PyObject* r_goal_forward(PyObject*, PyObject* args) {
    PyObject *os, *oR, *og, *ocf, *opol, *opar, *ot, *och, *osu, *okz;
    int S, K;
    const char* fn = "goal_forward";
    if (!PyArg_ParseTuple(args, "OOiiOOOOOOOO:goal_forward", &os, &oR, &S, &K, &og, &ocf, &opol, &opar, &ot, &och, &osu, &okz))
        return nullptr;
    State St;
    sl_rng r;
    ext::Buf R, g, cf, pol, par, t, ch, su, kz;
    if (!get_state(os, St, &r) || !ext::get(oR, R, 'd', false, fn, "R", (Py_ssize_t) S * K) ||
        !ext::get(og, g, 'd', false, fn, "grid") || !ext::get(ocf, cf, 'd', false, fn, "cf") ||
        !ext::get(opol, pol, 'i', false, fn, "policy", g.n * cf.n) || !ext::get(opar, par, 'd', false, fn, "par", 5))
        return nullptr;
    const double* q = par.d();
    if (!(q[3] >= 1)) { PyErr_SetString(PyExc_ValueError, "interner Fehler: goal_forward n_sim"); return nullptr; }
    const Py_ssize_t n = (Py_ssize_t) q[3];
    if (!ext::get(ot, t, 'd', true, fn, "terminal", n) || !ext::get(och, ch, 'i', true, fn, "choice", cf.n * n) ||
        !ext::get(osu, su, 'i', true, fn, "success", n) || !ext::get(okz, kz, 'd', true, fn, "kz", 3))
        return nullptr;
    bool ok = true;
    int warn = 0;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::goal_forward(S, K, R.d(), (int64_t) g.n, g.d(), (int64_t) cf.n, cf.d(), pol.i(), q[0], q[1], q[2],
                                      (int64_t) n, q[4], &r, t.d(), ch.i(), su.i(), kz.d(), &warn, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: goal_forward%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    std::memcpy(St.view.buf, r.s, 32);
    if (!warn_ctx(cx)) return nullptr;
    return PyLong_FromLong(warn);
}

// sharpe_boot(state, ra, rb, par, out): par 8 wie R C_sharpe_boot, out 10 (9 Werte, n_bad)
PyObject* r_sharpe_boot(PyObject*, PyObject* args) {
    PyObject *os, *ora, *orb, *opar, *oout;
    const char* fn = "sharpe_boot";
    if (!PyArg_ParseTuple(args, "OOOOO:sharpe_boot", &os, &ora, &orb, &opar, &oout)) return nullptr;
    State S;
    sl_rng r;
    ext::Buf ra, rb, par, out;
    if (!get_state(os, S, &r) || !ext::get(ora, ra, 'd', false, fn, "ra") || !ext::get(orb, rb, 'd', false, fn, "rb", ra.n) ||
        !ext::get(opar, par, 'd', false, fn, "par", 8) || !ext::get(oout, out, 'd', true, fn, "out", 10)) return nullptr;
    const double* q = par.d();
    if (!(q[2] >= 0)) { PyErr_SetString(PyExc_ValueError, "interner Fehler: sharpe_boot B"); return nullptr; }
    bool ok = true;
    int64_t nbad = 0;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::sharpe_boot((int64_t) ra.n, ra.d(), rb.d(), (int) q[0], q[1], (int64_t) q[2], q + 4, (int) q[3], &r,
                                     out.d(), &nbad, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: sharpe_boot%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    out.d()[9] = (double) nbad;
    std::memcpy(S.view.buf, r.s, 32);
    if (!warn_ctx(cx)) return nullptr;
    Py_RETURN_NONE;
}

// reality_check(state, R, T, K, b, par, fbar, out): R spaltenweise T x K, par (block oder NaN, B), out 6 (p 4, best, block)
PyObject* r_reality_check(PyObject*, PyObject* args) {
    PyObject *os, *oR, *ob, *opar, *ofb, *oout;
    int T, K;
    const char* fn = "reality_check";
    if (!PyArg_ParseTuple(args, "OOiiOOOO:reality_check", &os, &oR, &T, &K, &ob, &opar, &ofb, &oout)) return nullptr;
    State S;
    sl_rng r;
    ext::Buf R, b, par, fb, out;
    if (!get_state(os, S, &r) || !ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, T, K, fn, "R") ||
        !ext::get(ob, b, 'd', false, fn, "b", T) || !ext::get(opar, par, 'd', false, fn, "par", 2) ||
        !ext::get(ofb, fb, 'd', true, fn, "fbar", K) || !ext::get(oout, out, 'd', true, fn, "out", 6)) return nullptr;
    if (!(par.d()[1] >= 0)) { PyErr_SetString(PyExc_ValueError, "interner Fehler: reality_check B"); return nullptr; }
    bool ok = true;
    int32_t best = 0;
    double blk = 0.0;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::reality_check(T, K, R.d(), b.d(), par.d()[0], (int64_t) par.d()[1], &r, fb.d(), out.d(), &best,
                                       &blk, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: reality_check%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    out.d()[4] = best; out.d()[5] = blk;
    std::memcpy(S.view.buf, r.s, 32);
    if (!warn_ctx(cx)) return nullptr;
    Py_RETURN_NONE;
}

// tail_reg_boot(state, y, X1, n, p, tau, est, par, se, lo, hi, info): X1 spaltenweise n x p, est p x nq, par (block, B),
// se/lo/hi p * nq, info 1 (n_failed)
PyObject* r_tail_reg_boot(PyObject*, PyObject* args) {
    PyObject *os, *oy, *oX, *otau, *oest, *opar, *ose, *olo, *ohi, *oinf;
    int n, p;
    const char* fn = "tail_reg_boot";
    if (!PyArg_ParseTuple(args, "OOOiiOOOOOOO:tail_reg_boot", &os, &oy, &oX, &n, &p, &otau, &oest, &opar, &ose, &olo, &ohi,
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
            ok = simlev::tail_reg_boot(n, p, y.d(), X.d(), (int64_t) tau.n, tau.d(), est.d(), par.d()[0], (int64_t) par.d()[1],
                                       &r, se.d(), lo.d(), hi.d(), &nf, &cx);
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
    int n, na, m;
    const char* fn = "tail_covar_boot";
    if (!PyArg_ParseTuple(args, "OOOiiOiOO:tail_covar_boot", &os, &oy, &oX, &n, &na, &oM, &m, &opar, &oout)) return nullptr;
    State S;
    sl_rng r;
    ext::Buf y, X, M, par, out;
    if (!get_state(os, S, &r) || !ext::get(oy, y, 'd', false, fn, "ys", n) || !ext::get(oX, X, 'd', false, fn, "Xa") ||
        !mat_dims(X, n, na, fn, "Xa") || !ext::get(oM, M, 'd', false, fn, "M") ||
        !ext::get(opar, par, 'd', false, fn, "par", 3) || !ext::get(oout, out, 'd', true, fn, "out", (Py_ssize_t) 7 * na))
        return nullptr;
    if (m < 0 || M.n != (Py_ssize_t) n * m || !(par.d()[2] >= 1)) {
        PyErr_SetString(PyExc_ValueError, "interner Fehler: tail_covar_boot");
        return nullptr;
    }
    bool ok = true;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::covar_boot(n, na, m, y.d(), X.d(), M.d(), par.d()[0], par.d()[1], (int64_t) par.d()[2], &r, out.d(),
                                    &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: tail_covar_boot%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    std::memcpy(S.view.buf, r.s, 32);
    if (!warn_ctx(cx)) return nullptr;
    Py_RETURN_NONE;
}

}  // namespace

PyMethodDef simlev_ext_research_methods[] = {
    {"proj_box_simplex", r_proj, METH_VARARGS, "proj_box_simplex(v, lo, hi, out)"},
    {"qp_box_simplex", r_qp, METH_VARARGS, "qp_box_simplex(Q, nr, nc, cvec, lo, hi, w0, L, maxit, tol, out)"},
    {"opt_weights", r_opt_weights, METH_VARARGS, "opt_weights(R, T, N, S, mu, lo, hi, budget, par, w, warn): Gewichte von .opt_core"},
    {"frontier", r_frontier, METH_VARARGS, "frontier(R, T, N, S, lo, hi, par, W, ret, vol, sharpe, keep, m, avol): portfolio_frontier"},
    {"tail_covar_boot", r_tail_covar_boot, METH_VARARGS, "tail_covar_boot(state, ys, Xa, n, na, M, m, par, out): Bootstrap von tail_covar"},
    {"wf_windows", r_wf_windows, METH_VARARGS, "wf_windows(R, n, N, day, cols, nb_ptr, nb_idx, par, rows, sel, val, tl): Fenster von overfit_walk_forward"},
    {"wf_series", r_wf_series, METH_VARARGS, "wf_series(R, n, N, day, rows, sel, val, trow, series, out): Reihen von overfit_walk_forward"},
    {"min_cvar_core", r_cvar, METH_VARARGS, "min_cvar_core(R, T, N, alpha, lo, hi, w0, zeta0, scales, maxit, out)"},
    {"min_cdar_core", r_cdar, METH_VARARGS, "min_cdar_core(R, T, N, alpha, lo, hi, iters, out)"},
    {"quantile_reg_core", r_qreg, METH_VARARGS,
     "quantile_reg_core(y, X, n, p, tau, beta0, sc, tol, maxit) -> (beta | None, optimal)"},
    {"goal_forward", r_goal_forward, METH_VARARGS,
     "goal_forward(state, R, S, K, grid, cf, policy, par, terminal, choice, success, kz) -> warn  (seit 1.6.7)"},
    {"goal_dp", r_goal_dp, METH_VARARGS,
     "goal_dp(R, S, K, grid, cf, goal, wmin, wmax, sv, tie, static, policy, value) -> (collapsed, p_dp)"},
    {"pbo_cscv", r_pbo_cscv, METH_VARARGS, "pbo_cscv(B, T, combos, half, metric, S, N, lam, isb, oosb, oosm)"},
    {"hmm_em", r_hmm_em, METH_VARARGS,
     "hmm_em(X, Tn, d, k, mu, S, A, p0, n_iter, tol, ridge, filtered, smoothed, lB) -> (status, ll, iter)"},
    {"wrapper_nav_core", r_wrapper_nav, METH_VARARGS,
     "wrapper_nav_core(G, day, yr, fee, pf, S, d0, nav, gross, fee_t, acc, paid, hwm) -> bad"},
    {"roll_mean_core", r_rmean, METH_VARARGS, "roll_mean_core(x, n, out)"},
    {"kendall_tau_core", r_kendall, METH_VARARGS, "kendall_tau_core(x, y) -> float"},
    {"roll_cov_core", r_rcov, METH_VARARGS, "roll_cov_core(x, y, n, out)"},
    {"roll_max_core", r_rmax, METH_VARARGS, "roll_max_core(x, w, zero, out): rollierendes Maximum (NaN als -Inf)"},
    {"research_vec", r_research_vec, METH_VARARGS, "research_vec(op, x, par, out): Hilfskerne seit 1.6.5"},
    {"sharpe_delta", r_sharpe_delta, METH_VARARGS, "sharpe_delta(ra, rb, day, par, out, aux, info): sharpe_test bis vor die Ziehungen"},
    {"sharpe_boot", r_sharpe_boot, METH_VARARGS, "sharpe_boot(state, ra, rb, par, out): Wiederholungen von sharpe_test"},
    {"reality_check", r_reality_check, METH_VARARGS, "reality_check(state, R, T, K, b, par, fbar, out): overfit_reality_check"},
    {"tail_reg_boot", r_tail_reg_boot, METH_VARARGS, "tail_reg_boot(state, y, X1, n, p, tau, est, par, se, lo, hi, info): Bootstrap von tail_regression"},
    {nullptr, nullptr, 0, nullptr}
};
