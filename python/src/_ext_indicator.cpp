/*
 * python/src/_ext_indicator.cpp -- Python-Huellen der Indikatorbibliothek (seit 1.6.6)
 *
 * Gemeinsamer Kern mit R und Julia (core/indicator_core_impl.h, Kopie in src/core/); aufgerufen aus
 * simlev.indicators (_ind_call), das vorher die Argumente mit den Meldungen aus core/meldungen.tsv prueft. Masken
 * kommen als int32 (0/1), Tagesnummern und Werte als double, Matrizen spaltenweise; Ergebnisse in vom Aufrufer
 * bereitgestellte Puffer. Fehler hier sind interne Fehler (ValueError mit dem Text des Kerns).
 *
 *   ind_mask(x, filled | None, day | None, mode, mask | None, counts, ppy)   mask int32 (m; None nur bei mode 0 = Vektor),
 *                                                                    counts double (5), ppy double (1)
 *   ind_run(fam, method, X, k, trading | None, day | None, par, n_out, out, info)
 *                                                                    X m x k, trading int32 m x k, out m x n_out, info 4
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
    int mode;
    const char* fn = "ind_mask";
    if (!PyArg_ParseTuple(args, "OOOiOOO:ind_mask", &ox, &of, &od, &mode, &omask, &ocnt, &oppy)) return nullptr;
    ext::Buf x, f, d, mask, cnt, ppy;
    if (!ext::get(ox, x, 'd', false, fn, "x")) return nullptr;
    if (of != Py_None && !ext::get(of, f, 'i', false, fn, "filled", x.n)) return nullptr;
    if (od != Py_None && !ext::get(od, d, 'd', false, fn, "day", x.n)) return nullptr;
    if (omask == Py_None && mode != simlev::ind::MASK_VEKTOR) {
        PyErr_SetString(PyExc_ValueError, "ind_mask: mask fehlt");
        return nullptr;
    }
    if ((omask != Py_None && !ext::get(omask, mask, 'i', true, fn, "mask", x.n)) ||
        !ext::get(ocnt, cnt, 'd', true, fn, "counts", 5) ||
        !ext::get(oppy, ppy, 'd', true, fn, "ppy", 1)) return nullptr;
    if (!ext::run([&] {
            int64_t c[simlev::ind::Z_N];
            simlev::ind::trading_mask(x.d(), x.n, of == Py_None ? nullptr : reinterpret_cast<const int32_t*>(f.i()),
                                      od == Py_None ? nullptr : d.d(), mode,
                                      omask == Py_None ? nullptr : reinterpret_cast<int32_t*>(mask.i()), c,
                                      ppy.d());
            for (int k = 0; k < simlev::ind::Z_N; ++k) cnt.d()[k] = (double) c[k];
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

}  // namespace

PyMethodDef simlev_ext_indicator_methods[] = {
    {"ind_mask", r_ind_mask, METH_VARARGS, "ind_mask(x, filled, day, mode, mask, counts, ppy): Handelstage einer Spalte"},
    {"ind_run", r_ind_run, METH_VARARGS,
     "ind_run(fam, method, X, k, trading, day, par, n_out, out, info): Methode der Indikatorbibliothek"},
    {nullptr, nullptr, 0, nullptr}
};
