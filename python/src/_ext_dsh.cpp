/* python/src/_ext_dsh.cpp -- Hüllen des Bereichs DSH im Modul simlev._ext (Methodentabelle simlev_ext_dsh_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_dsh_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne (auch aus
 * slk_gnu_research.h) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_dsh_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_dsh_research.h), je Rechenart eine Funktion
// mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _dsh_dashboard.py)
// ---------------------------------------------------------------------------

namespace {

// dsh_flows_tag(x, n, a, laengen, out): Zahlungen je Tag von .dashboard_returns (op 55 Art 0): x = Zahlungen der a
// Anlagen hintereinander, n Tage, laengen Zahl der Zahlungen je Anlage (a Werte; par[3] ...) -> out n + 2 (Summe je Tag
// ueber die Anlagen mit Wiederverwendung der kuerzeren Laenge wie R, 1 = Zahlungen nach dem Starttag, Zahl der
// Warnungen der Wiederverwendung)
PyObject* py_dsh_flows_tag(PyObject*, PyObject* args) {
    PyObject *ox, *olaengen, *oout;
    double n, a;
    if (!PyArg_ParseTuple(args, "OddOO:dsh_flows_tag", &ox, &n, &a, &olaengen, &oout)) return nullptr;
    ext::Buf laengen;
    if (!ext::get(olaengen, laengen, 'd', false, "dsh_flows_tag", "laengen")) return nullptr;
    return ext::rv_call("dsh_flows_tag", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        std::vector<double> par((size_t) 3 + (size_t) laengen.n);
        par[0] = 0; par[1] = n; par[2] = a;
        for (int64_t i = 0; i < (int64_t) laengen.n; ++i) par[(size_t) (3 + i)] = laengen.d()[i];
        return simlev::rv_dash_0(nx, x, (int64_t) par.size(), par.data(), nout, out);
    });
}

// dsh_total_return(sparplan, index_ende, wert_start, wert_ende, out): Gesamtrendite von plot.SimLevResult und _tot_ret
// (op 55 Art 1): sparplan 0/1 (mit Sparplan aus dem Index: index_ende - 1, sonst wert_ende / wert_start - 1) -> out 1
PyObject* py_dsh_total_return(PyObject*, PyObject* args) {
    PyObject* oout;
    double sparplan, index_ende, wert_start, wert_ende;
    if (!PyArg_ParseTuple(args, "ddddO:dsh_total_return", &sparplan, &index_ende, &wert_start,
                          &wert_ende, &oout)) return nullptr;
    const double par[5] = {1, sparplan, index_ende, wert_start, wert_ende};
    return ext::rv_call("dsh_total_return", 55, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_dash_1(0, nullptr, 5, par, nout, out);
    });
}

// dsh_ann_vol(sd, ppy, out): Volatilitaet p. a. von plot.SimLevResult und _ann_vol (op 55 Art 2): sd * sqrt(ppy) -> out
// 1
PyObject* py_dsh_ann_vol(PyObject*, PyObject* args) {
    PyObject* oout;
    double sd, ppy;
    if (!PyArg_ParseTuple(args, "ddO:dsh_ann_vol", &sd, &ppy, &oout)) return nullptr;
    const double par[3] = {2, sd, ppy};
    return ext::rv_call("dsh_ann_vol", 55, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_dash_2(0, nullptr, 3, par, nout, out);
    });
}

// dsh_max_r(x, out): max(x) wie R von plot.SimLevResult und _max_r (op 55 Art 3) -> out 2 (Wert, 1 = x leer)
PyObject* py_dsh_max_r(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:dsh_max_r", &ox, &oout)) return nullptr;
    const double par[1] = {3};
    return ext::rv_call("dsh_max_r", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_3(nx, x, 1, par, nout, out);
    });
}

// dsh_start_capital(x, invested, out): Startkapital von plot.SimLevResult und _stats_sections (op 55 Art 4): invested -
// sum(x) mit x = Zahlungen am Starttag -> out 1
PyObject* py_dsh_start_capital(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double invested;
    if (!PyArg_ParseTuple(args, "OdO:dsh_start_capital", &ox, &invested, &oout)) return nullptr;
    const double par[2] = {4, invested};
    return ext::rv_call("dsh_start_capital", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_4(nx, x, 2, par, nout, out);
    });
}

// dsh_rolling(x, n, jahre, out): rollierende Renditen von plot.SimLevResult und _rolling_returns (op 55 Art 5): x =
// (Renditen (n - 1), Tage (n)), jahre Fenster in Jahren (> 0) -> out n + 5 (Fenster in Kalendertagen, erste Zeile, Zahl
// der Werte, Zahl und Einheit des Titels, Werte in Prozent)
PyObject* py_dsh_rolling(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, jahre;
    if (!PyArg_ParseTuple(args, "OddO:dsh_rolling", &ox, &n, &jahre, &oout)) return nullptr;
    const double par[3] = {5, n, jahre};
    return ext::rv_call("dsh_rolling", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_5(nx, x, 3, par, nout, out);
    });
}

// dsh_monthly(x, n, ny, out): Monatsrenditen von plot.SimLevResult und _monthly_matrix (op 55 Art 6): x = (Renditen,
// Jahre, Monate) je n, ny Zahl der Jahre -> out ny + 12 ny (Jahre, Matrix Jahre x 12 zeilenweise)
PyObject* py_dsh_monthly(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, ny;
    if (!PyArg_ParseTuple(args, "OddO:dsh_monthly", &ox, &n, &ny, &oout)) return nullptr;
    const double par[3] = {6, n, ny};
    return ext::rv_call("dsh_monthly", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_6(nx, x, 3, par, nout, out);
    });
}

// dsh_rolling_cor(x, m, out): rollierende Korrelation von plot.SimLevResult und _correlation (op 55 Art 7): x = (rx,
// ry) je m -> out m + 3 (Fenster, 1 = zeichenbar, Gesamtkorrelation, Werte)
PyObject* py_dsh_rolling_cor(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double m;
    if (!PyArg_ParseTuple(args, "OdO:dsh_rolling_cor", &ox, &m, &oout)) return nullptr;
    const double par[2] = {7, m};
    return ext::rv_call("dsh_rolling_cor", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_7(nx, x, 2, par, nout, out);
    });
}

// dsh_daily_pct(x, n, out): Tagesrenditen in Prozent von plot.SimLevResult und _panel_distribution (op 55 Art 8) -> out
// n + 2 (Werte, kleinste, groesste)
PyObject* py_dsh_daily_pct(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n;
    if (!PyArg_ParseTuple(args, "OdO:dsh_daily_pct", &ox, &n, &oout)) return nullptr;
    const double par[2] = {8, n};
    return ext::rv_call("dsh_daily_pct", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_8(nx, x, 2, par, nout, out);
    });
}

// dsh_distribution(x, n, nb, out): Verteilung von plot.SimLevResult und _panel_distribution (op 55 Art 9): x =
// (Renditen (n), Grenzen (nb)) -> out 4 + 2 nbe - 1 + 200 (Mittel, sd, 1 = sd > 0, Klassenbreite, Grenzen, Zahlen je
// Klasse, Normaldichte an 100 Stellen)
PyObject* py_dsh_distribution(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, nb;
    if (!PyArg_ParseTuple(args, "OddO:dsh_distribution", &ox, &n, &nb, &oout)) return nullptr;
    const double par[3] = {9, n, nb};
    return ext::rv_call("dsh_distribution", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_9(nx, x, 3, par, nout, out);
    });
}

// dsh_amount(x, signif3, out): Betraege von plot.SimLevResult und _format_amount (op 55 Art 10): signif3 0/1 -> out 4
// nx (Wert, Stellen, Einheit, Zustand)
PyObject* py_dsh_amount(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double signif3;
    if (!PyArg_ParseTuple(args, "OdO:dsh_amount", &ox, &signif3, &oout)) return nullptr;
    const double par[2] = {10, signif3};
    return ext::rv_call("dsh_amount", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_10(nx, x, 2, par, nout, out);
    });
}

// dsh_compare(x, out): Strategievergleich von plot.SimLevResult und _comparison_rows (op 55 Art 11): x = je Strategie 4
// Kennzahlen -> out 16 (Werte, Differenz, Wertung)
PyObject* py_dsh_compare(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:dsh_compare", &ox, &oout)) return nullptr;
    const double par[1] = {11};
    return ext::rv_call("dsh_compare", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_11(nx, x, 1, par, nout, out);
    });
}

// dsh_sign_lines(x, m, out): Linien je Vorzeichen von plot.SimLevResult und _sign_lines (op 55 Art 12): x = (x (m),
// Werte (m)) -> out 1 + 3 (2 m - 1) (Zahl der Punkte, x, Linie >= 0, Linie < 0)
PyObject* py_dsh_sign_lines(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double m;
    if (!PyArg_ParseTuple(args, "OdO:dsh_sign_lines", &ox, &m, &oout)) return nullptr;
    const double par[2] = {12, m};
    return ext::rv_call("dsh_sign_lines", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_12(nx, x, 2, par, nout, out);
    });
}

// dsh_flows_ok(laengen, out): Laengen der Zahlungsreihen zusammenfassbar von .dashboard_returns und _chk_flows (op 65
// Art 3): laengen Zahl der Zahlungen je Anlage (par[1] ...) -> out 1 (1 = der Reihe nach gleich oder 1)
PyObject* py_dsh_flows_ok(PyObject*, PyObject* args) {
    PyObject *olaengen, *oout;
    if (!PyArg_ParseTuple(args, "OO:dsh_flows_ok", &olaengen, &oout)) return nullptr;
    ext::Buf laengen;
    if (!ext::get(olaengen, laengen, 'd', false, "dsh_flows_ok", "laengen")) return nullptr;
    return ext::rv_call("dsh_flows_ok", 65, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        std::vector<double> par((size_t) 1 + (size_t) laengen.n);
        par[0] = 3;
        for (int64_t i = 0; i < (int64_t) laengen.n; ++i) par[(size_t) (1 + i)] = laengen.d()[i];
        return simlev::rv_svix_3(0, nullptr, (int64_t) par.size(), par.data(), nout, out);
    });
}

}  // namespace

extern "C" {

PyMethodDef simlev_ext_dsh_methods[] = {
    {"dsh_flows_tag", py_dsh_flows_tag, METH_VARARGS, "dsh_flows_tag(x, n, a, laengen, out): op 55 Art 0"},
    {"dsh_total_return", py_dsh_total_return, METH_VARARGS, "dsh_total_return(sparplan, index_ende, wert_start, wert_ende, out): op 55 Art 1"},
    {"dsh_ann_vol", py_dsh_ann_vol, METH_VARARGS, "dsh_ann_vol(sd, ppy, out): op 55 Art 2"},
    {"dsh_max_r", py_dsh_max_r, METH_VARARGS, "dsh_max_r(x, out): op 55 Art 3"},
    {"dsh_start_capital", py_dsh_start_capital, METH_VARARGS, "dsh_start_capital(x, invested, out): op 55 Art 4"},
    {"dsh_rolling", py_dsh_rolling, METH_VARARGS, "dsh_rolling(x, n, jahre, out): op 55 Art 5"},
    {"dsh_monthly", py_dsh_monthly, METH_VARARGS, "dsh_monthly(x, n, ny, out): op 55 Art 6"},
    {"dsh_rolling_cor", py_dsh_rolling_cor, METH_VARARGS, "dsh_rolling_cor(x, m, out): op 55 Art 7"},
    {"dsh_daily_pct", py_dsh_daily_pct, METH_VARARGS, "dsh_daily_pct(x, n, out): op 55 Art 8"},
    {"dsh_distribution", py_dsh_distribution, METH_VARARGS, "dsh_distribution(x, n, nb, out): op 55 Art 9"},
    {"dsh_amount", py_dsh_amount, METH_VARARGS, "dsh_amount(x, signif3, out): op 55 Art 10"},
    {"dsh_compare", py_dsh_compare, METH_VARARGS, "dsh_compare(x, out): op 55 Art 11"},
    {"dsh_sign_lines", py_dsh_sign_lines, METH_VARARGS, "dsh_sign_lines(x, m, out): op 55 Art 12"},
    {"dsh_flows_ok", py_dsh_flows_ok, METH_VARARGS, "dsh_flows_ok(laengen, out): op 65 Art 3"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */
