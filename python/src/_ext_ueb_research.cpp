/* python/src/_ext_ueb_research.cpp -- Hüllen der Rechenarten des Bereichs UEB im Modul simlev._ext
 * (Methodentabelle simlev_ext_ueb_research_methods am Ende, zusammengeführt in _ext.cpp). Eigene Übersetzungseinheit
 * neben _ext_ueb.cpp, damit die Einheit der Überanpassungstests (PBO, Reality Check, Sharpe-Bootstrap,
 * Walk-Forward) unverändert bleibt. */

#include "_ext_common.h"
/* slk_ueb_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne (auch aus den
 * eingebundenen Koepfen, ueber slk_por_research.h die der Bereiche ABH, REG, POR mit ungenutztem Parameter
 * cx) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#pragma GCC diagnostic ignored "-Wunused-parameter"
#endif
#include "core/slk_ueb_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif
#include "_ext_slc_hull.h"   // py_warn

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_ueb_research.h), je Rechenart bzw. Unterform
// eine Funktion mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h bzw. rv_call_cx unten; Python-Seite
// in _ueb_overfitting.py, _ueb_analysis_tests.py, _ueb_param_search.py, _ueb_sensitivity.py und _pz_ueb.py)
// ---------------------------------------------------------------------------

namespace {

// Rahmen der Rechenarten mit Warnungen der Verteilungsbausteine (op 14, 15, 21, 22): wie ext::rv_call, f bekommt
// dazu den Kontext; die Warnungen gibt die Huelle nach der Rechnung aus (py_warn).
template <class F> PyObject* rv_call_cx(const char* fn, int op, PyObject* ox, PyObject* oout, F f) {
    sl_ctx cx;
    sl_ctx_init(&cx);
    PyObject* r = ext::rv_call(fn, op, ox, oout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return f(nx, x, nout, out, &cx);
    });
    if (!r) return nullptr;
    for (int i = 0; i < cx.n_warn; i++)
        if (py_warn(cx.warn[i]) < 0) { Py_DECREF(r); return nullptr; }
    return r;
}

// ueb_sharpe_psr(x, benchmark, ppy, regel, out): Probabilistic Sharpe Ratio von sharpe_probabilistic und .of_psr (op
// 14): x = r (alle Werte, der Kern nimmt die endlichen), regel 1 Schwelle 1e-10 -> out 2 (psr, 1 = weniger als zwei
// endliche Werte oder sd nicht ueber der Schwelle); Warnungen der Verteilungsbausteine nach der Rechnung (py_warn)
PyObject* py_ueb_sharpe_psr(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double benchmark, ppy, regel;
    if (!PyArg_ParseTuple(args, "OdddO:ueb_sharpe_psr", &ox, &benchmark, &ppy, &regel, &oout)) return nullptr;
    const double par[3] = {benchmark, ppy, regel};
    return rv_call_cx("ueb_sharpe_psr", 14, ox, oout,
                      [&](int64_t nx, const double* x, int64_t nout, double* out, sl_ctx* cx) {
        return simlev::rv_op_14(nx, x, 3, par, nout, out, cx);
    });
}

// ueb_sharpe_min_track(x, target, prob, ppy, regel, out): sharpe_min_track_record (op 15): x = r (endlich) -> out 7
// (Merker wie op 14, sharpe, periods, needed_periods, needed_years, available_years, sufficient); Warnungen der
// Verteilungsbausteine nach der Rechnung (py_warn)
PyObject* py_ueb_sharpe_min_track(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double target, prob, ppy, regel;
    if (!PyArg_ParseTuple(args, "OddddO:ueb_sharpe_min_track", &ox, &target, &prob, &ppy, &regel,
                          &oout)) return nullptr;
    const double par[4] = {target, prob, ppy, regel};
    return rv_call_cx("ueb_sharpe_min_track", 15, ox, oout,
                      [&](int64_t nx, const double* x, int64_t nout, double* out, sl_ctx* cx) {
        return simlev::rv_op_15(nx, x, 4, par, nout, out, cx);
    });
}

// ueb_col_metric(x, n, N, metric, out): Kennzahl je Spalte von .of_col_metric (op 16 Form 0): x = R (n x N), metric 0
// sharpe / 1 sortino / 2 geometric / 3 mean -> out N + 2 (Kennzahlen, Zahl der log1p-NaN bei geometric, Zahl der
// NA-Varianzterme)
PyObject* py_ueb_col_metric(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, N, metric;
    if (!PyArg_ParseTuple(args, "OdddO:ueb_col_metric", &ox, &n, &N, &metric, &oout)) return nullptr;
    const double par[4] = {0, n, N, metric};
    return ext::rv_call("ueb_col_metric", 16, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_16(nx, x, 4, par, nout, out, nullptr);
    });
}

// ueb_of_metric(x, n, m1, m2, m3, metric, out): Kennzahl aus Summen-Statistiken von .of_metric (op 16 Form 1): x = (s1
// (m1), Varianzterm bzw. sdn bzw. sl (m2), c1 (m3)), n Zahl der Perioden -> out L + 1 (Kennzahlen, Zahl der
// NA-Varianzterme)
PyObject* py_ueb_of_metric(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, m1, m2, m3, metric;
    if (!PyArg_ParseTuple(args, "OdddddO:ueb_of_metric", &ox, &n, &m1, &m2, &m3, &metric, &oout)) return nullptr;
    const double par[6] = {1, n, m1, m2, m3, metric};
    return ext::rv_call("ueb_of_metric", 16, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_16(nx, x, 6, par, nout, out, nullptr);
    });
}

// ueb_col_sd(x, n, N, out): Standardabweichung je Spalte von .of_drop_flat (op 17): x = R (n x N) -> out 2 N (sd,
// Merker ohne Schwankung)
PyObject* py_ueb_col_sd(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, N;
    if (!PyArg_ParseTuple(args, "OddO:ueb_col_sd", &ox, &n, &N, &oout)) return nullptr;
    const double par[2] = {n, N};
    return ext::rv_call("ueb_col_sd", 17, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_17(nx, x, 2, par, nout, out, nullptr);
    });
}

// ueb_sharpe_deflated(x, n, N, id, n_trials, effective, linear, bailey, ppy, var_sr, ersatz, out): sharpe_deflated (op
// 21): x = R (n x N), id gewaehlte Spalte (0 = beste), n_trials NaN = keine Angabe, effective, linear, bailey 0/1,
// var_sr NaN = keine Angabe, ersatz 0/1 -> out 11 (rv_dsr); Warnungen der Verteilungsbausteine nach der Rechnung
// (py_warn)
PyObject* py_ueb_sharpe_deflated(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, N, id, n_trials, effective, linear, bailey, ppy, var_sr, ersatz;
    if (!PyArg_ParseTuple(args, "OddddddddddO:ueb_sharpe_deflated", &ox, &n, &N, &id, &n_trials,
                          &effective, &linear, &bailey, &ppy, &var_sr, &ersatz, &oout)) return nullptr;
    const double par[10] = {n, N, id, n_trials, effective, linear, bailey, ppy, var_sr, ersatz};
    return rv_call_cx("ueb_sharpe_deflated", 21, ox, oout,
                      [&](int64_t nx, const double* x, int64_t nout, double* out, sl_ctx* cx) {
        return simlev::rv_op_21(nx, x, 10, par, nout, out, cx);
    });
}

// ueb_sharpe_haircut(x, T, ppy, M, normal, jaehrlich, out): sharpe_haircut (op 22): x = Sharpe Ratios, T Perioden, M
// Zahl der Tests, normal 0/1, jaehrlich 1: x / sqrt(ppy) je Periode -> out 13 nx (rv_haircut); Warnungen der
// Verteilungsbausteine nach der Rechnung (py_warn)
PyObject* py_ueb_sharpe_haircut(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, ppy, M, normal, jaehrlich;
    if (!PyArg_ParseTuple(args, "OdddddO:ueb_sharpe_haircut", &ox, &T, &ppy, &M, &normal, &jaehrlich,
                          &oout)) return nullptr;
    const double par[5] = {T, ppy, M, normal, jaehrlich};
    return rv_call_cx("ueb_sharpe_haircut", 22, ox, oout,
                      [&](int64_t nx, const double* x, int64_t nout, double* out, sl_ctx* cx) {
        return simlev::rv_op_22(nx, x, 5, par, nout, out, cx);
    });
}

// ueb_param_plateau(x, n, m, lower_better, isint, art, regel, out): Plateau von .ps_plateau (op 35): x = (v (n), ptr (n
// + 1, 0-basierte Anfaenge), idx (m, 1-basiert)), lower_better, isint 0/1, art 1 gewichtet, regel 1 Gleichstand nach
// dem eigenen Wert -> out 4 n + 1 (rv_ps_plateau)
PyObject* py_ueb_param_plateau(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, m, lower_better, isint, art, regel;
    if (!PyArg_ParseTuple(args, "OddddddO:ueb_param_plateau", &ox, &n, &m, &lower_better, &isint,
                          &art, &regel, &oout)) return nullptr;
    const double par[6] = {n, m, lower_better, isint, art, regel};
    return ext::rv_call("ueb_param_plateau", 35, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_35(nx, x, 6, par, nout, out, nullptr);
    });
}

// ueb_pbo_blocks(x, T, N, S, metric, out): Blocksummen von overfit_pbo (op 54): x = R (T x N), S Bloecke (Teiler von
// T), metric 0..3 -> out 5 S N + 5 N (pbo_blocks)
PyObject* py_ueb_pbo_blocks(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, N, S, metric;
    if (!PyArg_ParseTuple(args, "OddddO:ueb_pbo_blocks", &ox, &T, &N, &S, &metric, &oout)) return nullptr;
    const double par[4] = {T, N, S, metric};
    return ext::rv_call("ueb_pbo_blocks", 54, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_54(nx, x, 4, par, nout, out, nullptr);
    });
}

// ueb_best_line(x, n, richtung, out): Zeile der Linie beim besten Wert von .sens_best_line (op 55 Art 14): x = Werte
// (n), richtung 0 groesser besser / 1 kleiner besser / 2 ohne -> out 1 (Zeile 1-basiert, 0 ohne Linie)
PyObject* py_ueb_best_line(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, richtung;
    if (!PyArg_ParseTuple(args, "OddO:ueb_best_line", &ox, &n, &richtung, &oout)) return nullptr;
    const double par[3] = {14, n, richtung};
    return ext::rv_call("ueb_best_line", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_14(nx, x, 3, par, nout, out);
    });
}

// ueb_ratio_m1(x, out): v[-1] / v[-n] - 1 von .ret_from, sharpe_test und param_search (op 59 Art 9) -> out nx - 1
PyObject* py_ueb_ratio_m1(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:ueb_ratio_m1", &ox, &oout)) return nullptr;
    const double par[1] = {9};
    return ext::rv_call("ueb_ratio_m1", 59, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_da_9(nx, x, 1, par, nout, out);
    });
}

// ueb_ppy_dates(x, nr, out): ppy aus den Daten von sharpe_min_track_record (op 60 Art 2): x = Tage, nr Zahl der
// Renditen -> out 1 ((nr - 1) / Spanne in Jahren)
PyObject* py_ueb_ppy_dates(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double nr;
    if (!PyArg_ParseTuple(args, "OdO:ueb_ppy_dates", &ox, &nr, &oout)) return nullptr;
    const double par[2] = {2, nr};
    return ext::rv_call("ueb_ppy_dates", 60, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_optat_2(nx, x, 2, par, nout, out);
    });
}

// ueb_finite_cols(x, n, N, out): Spalten mit mindestens einem endlichen Wert von .of_returns (op 61 Art 0): x = R (n x
// N) -> out N + 1 (Zahl m, Spalten 1-basiert)
PyObject* py_ueb_finite_cols(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, N;
    if (!PyArg_ParseTuple(args, "OddO:ueb_finite_cols", &ox, &n, &N, &oout)) return nullptr;
    const double par[3] = {0, n, N};
    return ext::rv_call("ueb_finite_cols", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_0(nx, x, 3, par, nout, out);
    });
}

// ueb_excess(x, risk_free, ppy, out): R - risk_free / 100 / ppy von .of_returns (op 61 Art 1) -> out nx
PyObject* py_ueb_excess(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double risk_free, ppy;
    if (!PyArg_ParseTuple(args, "OddO:ueb_excess", &ox, &risk_free, &ppy, &oout)) return nullptr;
    const double par[3] = {1, risk_free, ppy};
    return ext::rv_call("ueb_excess", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_1(nx, x, 3, par, nout, out);
    });
}

// ueb_pbo_stats(x, C, out): Kennzahlen von overfit_pbo (op 61 Art 2): x = (lambda, is_best, oos_best) je C -> out 4
// (Regression 1/0, Zahl ohne Kennzahl, pbo, prob_loss)
PyObject* py_ueb_pbo_stats(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double C;
    if (!PyArg_ParseTuple(args, "OdO:ueb_pbo_stats", &ox, &C, &oout)) return nullptr;
    const double par[2] = {2, C};
    return ext::rv_call("ueb_pbo_stats", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_2(nx, x, 2, par, nout, out);
    });
}

// ueb_pbo_print(x, nl, nb, pbo, n_combos, out): Druck von overfit_pbo (op 61 Art 3): x = (lambda (nl), oos_best (nb),
// oos_median (nb)) -> out 3 (Standardfehler, Median der Logits, Anteil OOS vor Median)
PyObject* py_ueb_pbo_print(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double nl, nb, pbo, n_combos;
    if (!PyArg_ParseTuple(args, "OddddO:ueb_pbo_print", &ox, &nl, &nb, &pbo, &n_combos, &oout)) return nullptr;
    const double par[5] = {3, nl, nb, pbo, n_combos};
    return ext::rv_call("ueb_pbo_print", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_3(nx, x, 5, par, nout, out);
    });
}

// ueb_logit_hist(x, nb, out): Histogramm der Logits der Grafik von overfit_pbo (op 61 Art 4): x = Logits, nb Klassen ->
// out 4 + nb (lo, hi, Breite, groesste Zahl, Zahlen je Klasse)
PyObject* py_ueb_logit_hist(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double nb;
    if (!PyArg_ParseTuple(args, "OdO:ueb_logit_hist", &ox, &nb, &oout)) return nullptr;
    const double par[2] = {4, nb};
    return ext::rv_call("ueb_logit_hist", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_4(nx, x, 2, par, nout, out);
    });
}

// ueb_sort(x, out): sort() von overfit_pbo (op 61 Art 5): x ohne NA -> out nx
PyObject* py_ueb_sort(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:ueb_sort", &ox, &oout)) return nullptr;
    const double par[1] = {5};
    return ext::rv_call("ueb_sort", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_5_6(nx, x, 1, par, nout, out);
    });
}

// ueb_order(x, decreasing, na_last, out): order(x, decreasing, na.last) von .of_order (op 61 Art 6): decreasing 0/1,
// na_last 1 hinten / 0 vorne / -1 entfernen -> out nx + 2 (Zahl m, Zahl der Werte ohne NA, Indizes 1-basiert)
PyObject* py_ueb_order(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double decreasing, na_last;
    if (!PyArg_ParseTuple(args, "OddO:ueb_order", &ox, &decreasing, &na_last, &oout)) return nullptr;
    const double par[3] = {6, decreasing, na_last};
    return ext::rv_call("ueb_order", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_5_6(nx, x, 3, par, nout, out);
    });
}

// ueb_dsr_rho(rho, out): rho fehlt bzw. rho < 0 von sharpe_deflated (op 61 Art 11) -> out 2
PyObject* py_ueb_dsr_rho(PyObject*, PyObject* args) {
    PyObject* oout;
    double rho;
    if (!PyArg_ParseTuple(args, "dO:ueb_dsr_rho", &rho, &oout)) return nullptr;
    const double par[2] = {11, rho};
    return ext::rv_call("ueb_dsr_rho", 61, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_ofps_11(0, nullptr, 2, par, nout, out);
    });
}

}  // namespace

extern "C" {

PyMethodDef simlev_ext_ueb_research_methods[] = {
    {"ueb_sharpe_psr", py_ueb_sharpe_psr, METH_VARARGS, "ueb_sharpe_psr(x, benchmark, ppy, regel, out): op 14"},
    {"ueb_sharpe_min_track", py_ueb_sharpe_min_track, METH_VARARGS, "ueb_sharpe_min_track(x, target, prob, ppy, regel, out): op 15"},
    {"ueb_col_metric", py_ueb_col_metric, METH_VARARGS, "ueb_col_metric(x, n, N, metric, out): op 16 Form 0"},
    {"ueb_of_metric", py_ueb_of_metric, METH_VARARGS, "ueb_of_metric(x, n, m1, m2, m3, metric, out): op 16 Form 1"},
    {"ueb_col_sd", py_ueb_col_sd, METH_VARARGS, "ueb_col_sd(x, n, N, out): op 17"},
    {"ueb_sharpe_deflated", py_ueb_sharpe_deflated, METH_VARARGS, "ueb_sharpe_deflated(x, n, N, id, n_trials, effective, linear, bailey, ppy, var_sr, ersatz, out): op 21"},
    {"ueb_sharpe_haircut", py_ueb_sharpe_haircut, METH_VARARGS, "ueb_sharpe_haircut(x, T, ppy, M, normal, jaehrlich, out): op 22"},
    {"ueb_param_plateau", py_ueb_param_plateau, METH_VARARGS, "ueb_param_plateau(x, n, m, lower_better, isint, art, regel, out): op 35"},
    {"ueb_pbo_blocks", py_ueb_pbo_blocks, METH_VARARGS, "ueb_pbo_blocks(x, T, N, S, metric, out): op 54"},
    {"ueb_best_line", py_ueb_best_line, METH_VARARGS, "ueb_best_line(x, n, richtung, out): op 55 Art 14"},
    {"ueb_ratio_m1", py_ueb_ratio_m1, METH_VARARGS, "ueb_ratio_m1(x, out): op 59 Art 9"},
    {"ueb_ppy_dates", py_ueb_ppy_dates, METH_VARARGS, "ueb_ppy_dates(x, nr, out): op 60 Art 2"},
    {"ueb_finite_cols", py_ueb_finite_cols, METH_VARARGS, "ueb_finite_cols(x, n, N, out): op 61 Art 0"},
    {"ueb_excess", py_ueb_excess, METH_VARARGS, "ueb_excess(x, risk_free, ppy, out): op 61 Art 1"},
    {"ueb_pbo_stats", py_ueb_pbo_stats, METH_VARARGS, "ueb_pbo_stats(x, C, out): op 61 Art 2"},
    {"ueb_pbo_print", py_ueb_pbo_print, METH_VARARGS, "ueb_pbo_print(x, nl, nb, pbo, n_combos, out): op 61 Art 3"},
    {"ueb_logit_hist", py_ueb_logit_hist, METH_VARARGS, "ueb_logit_hist(x, nb, out): op 61 Art 4"},
    {"ueb_sort", py_ueb_sort, METH_VARARGS, "ueb_sort(x, out): op 61 Art 5"},
    {"ueb_order", py_ueb_order, METH_VARARGS, "ueb_order(x, decreasing, na_last, out): op 61 Art 6"},
    {"ueb_dsr_rho", py_ueb_dsr_rho, METH_VARARGS, "ueb_dsr_rho(rho, out): op 61 Art 11"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */
