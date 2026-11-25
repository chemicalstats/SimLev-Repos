/*
 * python/src/_ext_indicator.cpp -- Python-Huellen der Indikatorbibliothek (seit 1.6.6)
 *
 * Gemeinsamer Kern mit R und Julia (core/indicator_core_impl.h, Kopie in src/core/); aufgerufen aus
 * simlev.indicators (_ind_call), das vorher die Argumente mit den Meldungen aus core/meldungen.tsv prueft. Masken
 * kommen als int32 (0/1), Tagesnummern und Werte als double, Matrizen spaltenweise; Ergebnisse in vom Aufrufer
 * bereitgestellte Puffer. Fehler hier sind interne Fehler (ValueError mit dem Text des Kerns).
 *
 *   ind_mask(x, filled | None, day | None, mode, regel, mask | None, counts, ppy)   mask int32 (m; None nur bei mode 0 =
 *                                                                    Vektor ohne regel), counts double (5), ppy double (1);
 *                                                                    regel seit 1.6.7 (0 oder Bits HANDEL_WERT/_POSITIV)
 *   ind_mask_gemeinsam(X | None, k, filled | None, hat | None, day | None, mode, regel, mask)   (seit 1.6.7) X m x k
 *                                                                    double, filled m x k und hat k int32, mask int32 m
 *   ind_run(fam, method, X, k, trading | None, day | None, par, n_out, out, info)
 *                                                                    X m x k, trading int32 m x k, out m x n_out, info 4
 *   sig_cond(x, handel | None, n, ppy, threshold, band, lag, tol, buy, sell) -> Zahl der fehlenden Renditen
 *            (seit 1.6.7, indicator_signal.h) Signale
 *                                                                    von signal_volatility; handel, buy, sell int32 (m)
 *   ind_rotvol(x, handel | None, n, vol, neg)                        (seit 1.6.7) Schwankung der Rotation; vol double (m),
 *                                                                    neg double (1): Zahl der Kurse < 0
 */
#include "_ext_common.h"
/* research_core_impl.h nur fuer roll_mean_core, roll_max_core, roll_cov_core: die uebrigen statischen Kerne bleiben hier
 * ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/research_core_impl.h"

/* Sicht des Bestands (roll_mean_core, roll_cov_core) auf einen Abschnitt; Ergebnis ist eine Sicht ext::Vec */
#define SIMLEV_IND_VIEW(p, n) (ext::Vec{nullptr, const_cast<double*>(p), (Py_ssize_t) (n)})
#define SIMLEV_IND_PTR(r) ((r).ptr)
#include "core/indicator_core_impl.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

namespace {

PyObject* r_ind_mask(PyObject*, PyObject* args) {
    PyObject *ox, *of, *od, *omask, *ocnt, *oppy;
    int mode, regel;
    const char* fn = "ind_mask";
    if (!PyArg_ParseTuple(args, "OOOiiOOO:ind_mask", &ox, &of, &od, &mode, &regel, &omask, &ocnt, &oppy)) return nullptr;
    ext::Buf x, f, d, mask, cnt, ppy;
    if (!ext::get(ox, x, 'd', false, fn, "x")) return nullptr;
    if (of != Py_None && !ext::get(of, f, 'i', false, fn, "filled", x.n)) return nullptr;
    if (od != Py_None && !ext::get(od, d, 'd', false, fn, "day", x.n)) return nullptr;
    if (omask == Py_None && (mode != simlev::ind::MASK_VEKTOR || regel != 0)) {
        PyErr_SetString(PyExc_ValueError, "ind_mask: mask fehlt");
        return nullptr;
    }
    if ((omask != Py_None && !ext::get(omask, mask, 'i', true, fn, "mask", x.n)) ||
        !ext::get(ocnt, cnt, 'd', true, fn, "counts", simlev::ind::Z_N) ||
        !ext::get(oppy, ppy, 'd', true, fn, "ppy", 1)) return nullptr;
    if (!ext::run([&] {
            int64_t c[simlev::ind::Z_N];
            simlev::ind::trading_mask(x.d(), x.n, of == Py_None ? nullptr : reinterpret_cast<const int32_t*>(f.i()),
                                      od == Py_None ? nullptr : d.d(), mode, regel,
                                      omask == Py_None ? nullptr : reinterpret_cast<int32_t*>(mask.i()), c,
                                      ppy.d());
            for (int k = 0; k < simlev::ind::Z_N; ++k) cnt.d()[k] = (double) c[k];
        })) return nullptr;
    Py_RETURN_NONE;
}

PyObject* r_ind_mask_gemeinsam(PyObject*, PyObject* args) {
    PyObject *oX, *of, *oh, *od, *omask;
    Py_ssize_t k;
    int mode, regel;
    const char* fn = "ind_mask_gemeinsam";
    if (!PyArg_ParseTuple(args, "OnOOOiiO:ind_mask_gemeinsam", &oX, &k, &of, &oh, &od, &mode, &regel, &omask))
        return nullptr;
    ext::Buf X, f, h, d, mask;
    if (!ext::get(omask, mask, 'i', true, fn, "mask")) return nullptr;
    const Py_ssize_t m = mask.n;
    if (k < 0 || (oX != Py_None && !ext::get(oX, X, 'd', false, fn, "X", m * k)) ||
        (of != Py_None && !ext::get(of, f, 'i', false, fn, "filled", m * k)) ||
        (oh != Py_None && !ext::get(oh, h, 'i', false, fn, "hat", k)) ||
        (od != Py_None && !ext::get(od, d, 'd', false, fn, "day", m))) {
        if (!PyErr_Occurred()) PyErr_SetString(PyExc_ValueError, "ind_mask_gemeinsam: Abmessungen passen nicht");
        return nullptr;
    }
    if (!ext::run([&] {
            simlev::ind::trading_mask_gemeinsam(oX == Py_None ? nullptr : X.d(), m, k,
                                                of == Py_None ? nullptr : reinterpret_cast<const int32_t*>(f.i()),
                                                oh == Py_None ? nullptr : reinterpret_cast<const int32_t*>(h.i()),
                                                od == Py_None ? nullptr : d.d(), mode, regel,
                                                reinterpret_cast<int32_t*>(mask.i()));
        })) return nullptr;
    Py_RETURN_NONE;
}

PyObject* r_ind_run(PyObject*, PyObject* args) {
    PyObject *oX, *otr, *od, *opar, *oout, *oinfo;
    int fam, method, k, nout;
    const char* fn = "ind_run";
    if (!PyArg_ParseTuple(args, "iiOiOOOiOO:ind_run", &fam, &method, &oX, &k, &otr, &od, &opar, &nout, &oout, &oinfo))
        return nullptr;
    ext::Buf X, tr, d, par, out, info;
    if (!ext::get(oX, X, 'd', false, fn, "X")) return nullptr;
    if (k < 1 || X.n % k != 0 || nout < 1) {
        PyErr_SetString(PyExc_ValueError, "ind_run: Abmessungen passen nicht");
        return nullptr;
    }
    const Py_ssize_t m = X.n / k;
    if (otr != Py_None && !ext::get(otr, tr, 'i', false, fn, "trading", X.n)) return nullptr;
    if (od != Py_None && !ext::get(od, d, 'd', false, fn, "day", m)) return nullptr;
    if (!ext::get(opar, par, 'd', false, fn, "par") || !ext::get(oout, out, 'd', true, fn, "out", m * nout) ||
        !ext::get(oinfo, info, 'd', true, fn, "info", 4)) return nullptr;
    if (!ext::run([&] {
            simlev::ind::Call c;
            c.fam = fam; c.method = method;
            c.X = X.d(); c.m = m; c.k = k;
            c.trading = otr == Py_None ? nullptr : reinterpret_cast<const int32_t*>(tr.i());
            c.day = od == Py_None ? nullptr : d.d();
            c.par = par.d(); c.n_par = (int) par.n;
            c.out = out.d(); c.n_out = nout;
            c.info = info.d();
            simlev::ind::run(c);
        })) return nullptr;
    Py_RETURN_NONE;
}

PyObject* r_sig_cond(PyObject*, PyObject* args) {
    PyObject *ox, *oh, *ob, *os;
    int n;
    double ppy, thr, band, tol;
    long long lag;
    const char* fn = "sig_cond";
    if (!PyArg_ParseTuple(args, "OOidddLdOO:sig_cond", &ox, &oh, &n, &ppy, &thr, &band, &lag, &tol, &ob, &os))
        return nullptr;
    ext::Buf x, h, b, s;
    if (!ext::get(ox, x, 'd', false, fn, "x")) return nullptr;
    if ((oh != Py_None && !ext::get(oh, h, 'i', false, fn, "handel", x.n)) ||
        !ext::get(ob, b, 'i', true, fn, "buy", x.n) || !ext::get(os, s, 'i', true, fn, "sell", x.n)) return nullptr;
    int64_t nf = 0;
    if (!ext::run([&] {
            simlev::ind::sig_volatility(x.d(), x.n, oh == Py_None ? nullptr : reinterpret_cast<const int32_t*>(h.i()),
                                        n, ppy, thr, band, (int64_t) lag, tol, reinterpret_cast<int32_t*>(b.i()),
                                        reinterpret_cast<int32_t*>(s.i()), &nf);
        })) return nullptr;
    return PyLong_FromLongLong((long long) nf);
}

PyObject* r_ind_rotvol(PyObject*, PyObject* args) {
    PyObject *ox, *oh, *ov, *on;
    int n;
    const char* fn = "ind_rotvol";
    if (!PyArg_ParseTuple(args, "OOiOO:ind_rotvol", &ox, &oh, &n, &ov, &on)) return nullptr;
    ext::Buf x, h, v, ng;
    if (!ext::get(ox, x, 'd', false, fn, "x")) return nullptr;
    if ((oh != Py_None && !ext::get(oh, h, 'i', false, fn, "handel", x.n)) ||
        !ext::get(ov, v, 'd', true, fn, "vol", x.n) || !ext::get(on, ng, 'd', true, fn, "neg", 1)) return nullptr;
    if (!ext::run([&] {
            int64_t k = 0;
            simlev::ind::rot_vol(x.d(), x.n, oh == Py_None ? nullptr : reinterpret_cast<const int32_t*>(h.i()), n,
                                 v.d(), &k);
            ng.d()[0] = (double) k;
        })) return nullptr;
    Py_RETURN_NONE;
}

}  // namespace

PyMethodDef simlev_ext_indicator_methods[] = {
    {"ind_mask", r_ind_mask, METH_VARARGS,
     "ind_mask(x, filled, day, mode, regel, mask, counts, ppy): Handelstage einer Spalte"},
    {"ind_mask_gemeinsam", r_ind_mask_gemeinsam, METH_VARARGS,
     "ind_mask_gemeinsam(X, k, filled, hat, day, mode, regel, mask): gemeinsame Handelstage von k Spalten"},
    {"ind_run", r_ind_run, METH_VARARGS,
     "ind_run(fam, method, X, k, trading, day, par, n_out, out, info): Methode der Indikatorbibliothek"},
    {"sig_cond", r_sig_cond, METH_VARARGS,
     "sig_cond(x, handel, n, ppy, threshold, band, lag, tol, buy, sell): Signale von signal_volatility"},
    {"ind_rotvol", r_ind_rotvol, METH_VARARGS,
     "ind_rotvol(x, handel, n, vol, neg): Schwankung einer Anlage fuer die Rotation"},
    {nullptr, nullptr, 0, nullptr}
};
