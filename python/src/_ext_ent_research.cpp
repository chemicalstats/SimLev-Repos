/* python/src/_ext_ent_research.cpp -- Hüllen der Rechenarten des Bereichs ENT im Modul simlev._ext
 * (Methodentabelle simlev_ext_ent_research_methods am Ende, zusammengeführt in _ext.cpp). Eigene Übersetzungseinheit
 * neben _ext_ent.cpp, damit die Einheit der Entnahmesimulation unverändert bleibt. */

#include "_ext_common.h"
/* slk_ent_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne (auch aus den
 * eingebundenen Koepfen) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_ent_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_ent_research.h), je Rechenart eine Funktion mit
// benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _ent_bootstrap.py und
// _ent_withdrawal.py)
// ---------------------------------------------------------------------------

namespace {

// ent_wquantile(x, n1, n2, n3, out): gewichtete Quantile von .wquantile (op 32): x = (x (n1), w (n2), probs (n3)) ->
// out n3 + 2 (Werte, Code 1 Fehler von if / 2 Fehler von quantile, Merker der Laengenwarnung; rv_wquantile)
PyObject* py_ent_wquantile(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n1, n2, n3;
    if (!PyArg_ParseTuple(args, "OdddO:ent_wquantile", &ox, &n1, &n2, &n3, &oout)) return nullptr;
    const double par[3] = {n1, n2, n3};
    return ext::rv_call("ent_wquantile", 32, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_32(nx, x, 3, par, nout, out, nullptr);
    });
}

// ent_wmean(x, n, na_rm, out): weighted.mean(x, w, na.rm) von .wmean (op 34): x = (x, w) je n, na_rm 0/1 -> out 1
// (rv_wmean)
PyObject* py_ent_wmean(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, na_rm;
    if (!PyArg_ParseTuple(args, "OddO:ent_wmean", &ox, &n, &na_rm, &oout)) return nullptr;
    const double par[2] = {n, na_rm};
    return ext::rv_call("ent_wmean", 34, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_34(nx, x, 2, par, nout, out, nullptr);
    });
}

// ent_exp_return_std(stock_share, out): exp_return-Standard aus stock_share von withdrawal_rule (op 57 Art 0) -> out 1
PyObject* py_ent_exp_return_std(PyObject*, PyObject* args) {
    PyObject* oout;
    double stock_share;
    if (!PyArg_ParseTuple(args, "dO:ent_exp_return_std", &stock_share, &oout)) return nullptr;
    const double par[2] = {0, stock_share};
    return ext::rv_call("ent_exp_return_std", 57, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_wd_0(0, nullptr, 2, par, nout, out);
    });
}

// ent_cost_lots(x, na, sv, lots, out): Anschaffungskosten der offenen Lots von withdrawal_simulation (op 57 Art 1): x =
// (Stueckzahlen, Kurse, Vorabpauschalen je Lot, Geld je Anlage), na Anlagen, sv Endwert, lots Zahl der Lots je Anlage
// (na Werte; par[3] ...) -> out 2 (Kosten, Prozent von sv)
PyObject* py_ent_cost_lots(PyObject*, PyObject* args) {
    PyObject *ox, *olots, *oout;
    double na, sv;
    if (!PyArg_ParseTuple(args, "OddOO:ent_cost_lots", &ox, &na, &sv, &olots, &oout)) return nullptr;
    ext::Buf lots;
    if (!ext::get(olots, lots, 'd', false, "ent_cost_lots", "lots")) return nullptr;
    return ext::rv_call("ent_cost_lots", 57, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        std::vector<double> par((size_t) 3 + (size_t) lots.n);
        par[0] = 1; par[1] = na; par[2] = sv;
        for (int64_t i = 0; i < (int64_t) lots.n; ++i) par[(size_t) (3 + i)] = lots.d()[i];
        return simlev::rv_wd_1(nx, x, (int64_t) par.size(), par.data(), nout, out);
    });
}

// ent_cost_flows(x, start, sv, out): Anschaffungskosten aus Einzahlungen von withdrawal_simulation (op 57 Art 2): x =
// Zahlungen, start Startbetrag, sv Endwert -> out 2 (Kosten, Prozent von sv)
PyObject* py_ent_cost_flows(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double start, sv;
    if (!PyArg_ParseTuple(args, "OddO:ent_cost_flows", &ox, &start, &sv, &oout)) return nullptr;
    const double par[3] = {2, start, sv};
    return ext::rv_call("ent_cost_flows", 57, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_wd_2(nx, x, 3, par, nout, out);
    });
}

// ent_all_equal(x, tol, out): alle gleich mit Toleranz (wie all(), NA moeglich) von withdrawal_simulation (op 57 Art 3)
// -> out 2 (1/0/NA, x[1] / 2)
PyObject* py_ent_all_equal(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double tol;
    if (!PyArg_ParseTuple(args, "OdO:ent_all_equal", &ox, &tol, &oout)) return nullptr;
    const double par[2] = {3, tol};
    return ext::rv_call("ent_all_equal", 57, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_wd_3(nx, x, 2, par, nout, out);
    });
}

// ent_saver_allowance(betrag, genutzt, out): Rest des Sparer-Pauschbetrags im ersten Planjahr von withdrawal_simulation
// (op 57 Art 4): betrag, genutzt -> out 2 (Rest bzw. -1, 1 = genutzt)
PyObject* py_ent_saver_allowance(PyObject*, PyObject* args) {
    PyObject* oout;
    double betrag, genutzt;
    if (!PyArg_ParseTuple(args, "ddO:ent_saver_allowance", &betrag, &genutzt, &oout)) return nullptr;
    const double par[3] = {4, betrag, genutzt};
    return ext::rv_call("ent_saver_allowance", 57, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_wd_4(0, nullptr, 3, par, nout, out);
    });
}

// ent_infl_period(prozent, ppy, out): Inflation p. a. als Faktor je Periode von withdrawal_simulation (op 57 Art 5) ->
// out 1
PyObject* py_ent_infl_period(PyObject*, PyObject* args) {
    PyObject* oout;
    double prozent, ppy;
    if (!PyArg_ParseTuple(args, "ddO:ent_infl_period", &prozent, &ppy, &oout)) return nullptr;
    const double par[3] = {5, prozent, ppy};
    return ext::rv_call("ent_infl_period", 57, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_wd_5(0, nullptr, 3, par, nout, out);
    });
}

// ent_income_year(x, ny, n, out): Einkommen je Planjahr von withdrawal_simulation (op 57 Art 6): x = (Beginn, Ende,
// Betrag) je n, ny = Laenge von out -> out ny
PyObject* py_ent_income_year(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double ny, n;
    if (!PyArg_ParseTuple(args, "OddO:ent_income_year", &ox, &ny, &n, &oout)) return nullptr;
    const double par[3] = {6, ny, n};
    return ext::rv_call("ent_income_year", 57, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_wd_6(nx, x, 3, par, nout, out);
    });
}

// ent_exhaust_year(x, ppy, m, mit_h, out): Erschoepfungsjahr und Erfolg bis zum Horizont von withdrawal_simulation (op
// 57 Art 7): x = Perioden (m), bei mit_h 1 dahinter Horizonte (m) -> out m bzw. 4 m
PyObject* py_ent_exhaust_year(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double ppy, m, mit_h;
    if (!PyArg_ParseTuple(args, "OdddO:ent_exhaust_year", &ox, &ppy, &m, &mit_h, &oout)) return nullptr;
    const double par[4] = {7, ppy, m, mit_h};
    return ext::rv_call("ent_exhaust_year", 57, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_wd_7(nx, x, 4, par, nout, out);
    });
}

// ent_bisect_step(x, tol, out): Schritt der Bisektion von withdrawal_max_rate (op 57 Art 8): x = (lower, upper) -> out
// 2 (weiter 1/0, Mitte)
PyObject* py_ent_bisect_step(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double tol;
    if (!PyArg_ParseTuple(args, "OdO:ent_bisect_step", &ox, &tol, &oout)) return nullptr;
    const double par[2] = {8, tol};
    return ext::rv_call("ent_bisect_step", 57, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_wd_8(nx, x, 2, par, nout, out);
    });
}

// ent_horizon_from(x, y, out): Pfade, deren Horizont das Jahr y enthaelt, von summary() (op 57 Art 9): x = Horizonte ->
// out nx (1/0)
PyObject* py_ent_horizon_from(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double y;
    if (!PyArg_ParseTuple(args, "OdO:ent_horizon_from", &ox, &y, &oout)) return nullptr;
    const double par[2] = {9, y};
    return ext::rv_call("ent_horizon_from", 57, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_wd_9(nx, x, 2, par, nout, out);
    });
}

// ent_min_narm(x, out): min(x, na.rm = TRUE) von .wd_min_narm und summary() (op 57 Art 10) -> out 2 (Wert, 1 = kein
// Wert)
PyObject* py_ent_min_narm(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:ent_min_narm", &ox, &oout)) return nullptr;
    const double par[1] = {10};
    return ext::rv_call("ent_min_narm", 57, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_wd_10(nx, x, 1, par, nout, out);
    });
}

// ent_draw_stats(x, out): Kennzahlen gezogener Laufzeiten von summary() und print() eines Horizonts (op 57 Art 11) ->
// out 5 (Mittel, Median, 0,9-Quantil, kleinster, groesster Wert)
PyObject* py_ent_draw_stats(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:ent_draw_stats", &ox, &oout)) return nullptr;
    const double par[1] = {11};
    return ext::rv_call("ent_draw_stats", 57, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_wd_11(nx, x, 1, par, nout, out);
    });
}

// ent_church_share(satz, out): Kirchensteuer als Anteil von withdrawal_simulation (op 57 Art 12): satz in Prozent, NaN
// = keine Angabe -> out 1
PyObject* py_ent_church_share(PyObject*, PyObject* args) {
    PyObject* oout;
    double satz;
    if (!PyArg_ParseTuple(args, "dO:ent_church_share", &satz, &oout)) return nullptr;
    const double par[2] = {12, satz};
    return ext::rv_call("ent_church_share", 57, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_wd_12(0, nullptr, 2, par, nout, out);
    });
}

// ent_real_returns(x, nr, nc, ppy, out): reale Renditen bzw. Jahresprodukte von .annual_real (op 57 Art 14): x = (R, I)
// je nr x nc -> out ny nc
PyObject* py_ent_real_returns(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double nr, nc, ppy;
    if (!PyArg_ParseTuple(args, "OdddO:ent_real_returns", &ox, &nr, &nc, &ppy, &oout)) return nullptr;
    const double par[4] = {14, nr, nc, ppy};
    return ext::rv_call("ent_real_returns", 57, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_wd_14(nx, x, 4, par, nout, out);
    });
}

// ent_consumption_rows(last, out): Konsumzeilen der Zusammenfassung von summary() (op 57 Art 15): last letztes Jahr ->
// out mindestens m + 1 (Zahl m, Jahre 1, 10, 20, ..., last)
PyObject* py_ent_consumption_rows(PyObject*, PyObject* args) {
    PyObject* oout;
    double last;
    if (!PyArg_ParseTuple(args, "dO:ent_consumption_rows", &last, &oout)) return nullptr;
    const double par[2] = {15, last};
    return ext::rv_call("ent_consumption_rows", 57, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_wd_15(0, nullptr, 2, par, nout, out);
    });
}

}  // namespace

extern "C" {

PyMethodDef simlev_ext_ent_research_methods[] = {
    {"ent_wquantile", py_ent_wquantile, METH_VARARGS, "ent_wquantile(x, n1, n2, n3, out): op 32"},
    {"ent_wmean", py_ent_wmean, METH_VARARGS, "ent_wmean(x, n, na_rm, out): op 34"},
    {"ent_exp_return_std", py_ent_exp_return_std, METH_VARARGS, "ent_exp_return_std(stock_share, out): op 57 Art 0"},
    {"ent_cost_lots", py_ent_cost_lots, METH_VARARGS, "ent_cost_lots(x, na, sv, lots, out): op 57 Art 1"},
    {"ent_cost_flows", py_ent_cost_flows, METH_VARARGS, "ent_cost_flows(x, start, sv, out): op 57 Art 2"},
    {"ent_all_equal", py_ent_all_equal, METH_VARARGS, "ent_all_equal(x, tol, out): op 57 Art 3"},
    {"ent_saver_allowance", py_ent_saver_allowance, METH_VARARGS, "ent_saver_allowance(betrag, genutzt, out): op 57 Art 4"},
    {"ent_infl_period", py_ent_infl_period, METH_VARARGS, "ent_infl_period(prozent, ppy, out): op 57 Art 5"},
    {"ent_income_year", py_ent_income_year, METH_VARARGS, "ent_income_year(x, ny, n, out): op 57 Art 6"},
    {"ent_exhaust_year", py_ent_exhaust_year, METH_VARARGS, "ent_exhaust_year(x, ppy, m, mit_h, out): op 57 Art 7"},
    {"ent_bisect_step", py_ent_bisect_step, METH_VARARGS, "ent_bisect_step(x, tol, out): op 57 Art 8"},
    {"ent_horizon_from", py_ent_horizon_from, METH_VARARGS, "ent_horizon_from(x, y, out): op 57 Art 9"},
    {"ent_min_narm", py_ent_min_narm, METH_VARARGS, "ent_min_narm(x, out): op 57 Art 10"},
    {"ent_draw_stats", py_ent_draw_stats, METH_VARARGS, "ent_draw_stats(x, out): op 57 Art 11"},
    {"ent_church_share", py_ent_church_share, METH_VARARGS, "ent_church_share(satz, out): op 57 Art 12"},
    {"ent_real_returns", py_ent_real_returns, METH_VARARGS, "ent_real_returns(x, nr, nc, ppy, out): op 57 Art 14"},
    {"ent_consumption_rows", py_ent_consumption_rows, METH_VARARGS, "ent_consumption_rows(last, out): op 57 Art 15"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */
