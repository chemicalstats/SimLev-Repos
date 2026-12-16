/* python/src/_ext_por_research.cpp -- Hüllen der Rechenarten des Bereichs POR im Modul simlev._ext
 * (Methodentabelle simlev_ext_por_research_methods am Ende, zusammengeführt in _ext.cpp). Eigene Übersetzungseinheit
 * neben _ext_por.cpp, damit die Einheit der Optimierung (Effizienzgrenze, min_cvar) unverändert bleibt. */

#include "_ext_common.h"
/* slk_por_research.h mit allen Research-Koepfen: die hier nicht gerufenen statischen Kerne und die ungenutzten
 * Parameter der Koepfe anderer Bereiche bleiben ohne Warnung */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#pragma GCC diagnostic ignored "-Wunused-parameter"
#endif
#include "core/slk_por_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_por_research.h), je Rechenart bzw. Unterform
// eine Funktion mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _por_optimize.py,
// _por_scenarios.py, _por_util.py, _reg_util.py, _pz_por.py und _pz_ueb.py)
// ---------------------------------------------------------------------------

namespace {

// por_p_adjust(x, M, verfahren, log_p, out): p.adjust(p, method, n = M) von .of_p_adjust und .of_p_adjust_log (op 19):
// x = p bzw. log p, verfahren 1 bonferroni / 2 holm / 3 BY, log_p 0/1 -> out nx (rv_p_adjust)
PyObject* py_por_p_adjust(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double M, verfahren, log_p;
    if (!PyArg_ParseTuple(args, "OdddO:por_p_adjust", &ox, &M, &verfahren, &log_p, &oout)) return nullptr;
    const double par[3] = {M, verfahren, log_p};
    return ext::rv_call("por_p_adjust", 19, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_19(nx, x, 3, par, nout, out, nullptr);
    });
}

// por_rank_tol(x, j, tol, out): Rang mit Toleranz und erster Punkt am Hoechstwert von .of_rank_tol und
// .of_which_max_tol (op 20): x = v, j (1-basiert, 0 = keiner), tol -> out 2 (Rang, Index; 0 = NA, -1 = kein Wert;
// rv_rank_tol)
PyObject* py_por_rank_tol(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double j, tol;
    if (!PyArg_ParseTuple(args, "OddO:por_rank_tol", &ox, &j, &tol, &oout)) return nullptr;
    const double par[2] = {j, tol};
    return ext::rv_call("por_rank_tol", 20, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_20(nx, x, 2, par, nout, out, nullptr);
    });
}

// por_cvar_hist(x, alpha, out): historischer CVaR von .cvar_hist (op 26): x = r -> out 2 (Wert, Merker 1 NA/NaN, 2
// alpha ausserhalb; sl_num_cvar_hist)
PyObject* py_por_cvar_hist(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double alpha;
    if (!PyArg_ParseTuple(args, "OdO:por_cvar_hist", &ox, &alpha, &oout)) return nullptr;
    const double par[1] = {alpha};
    return ext::rv_call("por_cvar_hist", 26, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_26(26, nx, x, 1, par, nout, out, nullptr);
    });
}

// por_cdar_hist(x, alpha, out): CDaR der kumulierten, nicht aufgezinsten Rendite von .cdar_hist (op 27): x = r -> out 2
// (Wert, Merker 1 NA/NaN, 2 alpha ausserhalb; sl_num_cdar_hist)
PyObject* py_por_cdar_hist(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double alpha;
    if (!PyArg_ParseTuple(args, "OdO:por_cdar_hist", &ox, &alpha, &oout)) return nullptr;
    const double par[1] = {alpha};
    return ext::rv_call("por_cdar_hist", 27, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_26(27, nx, x, 1, par, nout, out, nullptr);
    });
}

// por_opt_summary(x, T, N, ppy, risk_free, alpha, nur_gewichte, out): Kennzahlen eines Gewichtsvektors von .opt_summary
// (op 28): x = (w (N), S (N x N), R (T x N; ohne bei nur_gewichte 1)) -> out 8 + 2 N + 1 (rv_pf_summary)
PyObject* py_por_opt_summary(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, N, ppy, risk_free, alpha, nur_gewichte;
    if (!PyArg_ParseTuple(args, "OddddddO:por_opt_summary", &ox, &T, &N, &ppy, &risk_free, &alpha,
                          &nur_gewichte, &oout)) return nullptr;
    const double par[6] = {T, N, ppy, risk_free, alpha, nur_gewichte};
    return ext::rv_call("por_opt_summary", 28, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_28(nx, x, 6, par, nout, out, nullptr);
    });
}

// por_risk_contrib(x, T, N, measure, alpha, out): Risikobeitraege von portfolio_risk_contributions (op 29): x = (w, S)
// bei measure 0 volatility bzw. (w, R) bei 1 cvar -> out 3 N + 5 (rv_risk_contrib)
PyObject* py_por_risk_contrib(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, N, measure, alpha;
    if (!PyArg_ParseTuple(args, "OddddO:por_risk_contrib", &ox, &T, &N, &measure, &alpha, &oout)) return nullptr;
    const double par[4] = {T, N, measure, alpha};
    return ext::rv_call("por_risk_contrib", 29, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_29(nx, x, 4, par, nout, out, nullptr);
    });
}

// por_cpcv_metrics(x, ppy, regel, out): Kennzahlen einer Aufteilung von portfolio_cpcv (op 30): x = r, regel 0 -> out 4
// (rv_cpcv_metrics)
PyObject* py_por_cpcv_metrics(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double ppy, regel;
    if (!PyArg_ParseTuple(args, "OddO:por_cpcv_metrics", &ox, &ppy, &regel, &oout)) return nullptr;
    const double par[2] = {ppy, regel};
    return ext::rv_call("por_cpcv_metrics", 30, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_30(nx, x, 2, par, nout, out, nullptr);
    });
}

// por_cpcv_summary(x, n, M, out): Zusammenfassung von portfolio_cpcv (op 41): x = (Verfahren, Aufteilung, sharpe,
// volatility, cdar) je n -> out 9 M + 1 (rv_cpcv_summary)
PyObject* py_por_cpcv_summary(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, M;
    if (!PyArg_ParseTuple(args, "OddO:por_cpcv_summary", &ox, &n, &M, &oout)) return nullptr;
    const double par[2] = {n, M};
    return ext::rv_call("por_cpcv_summary", 41, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_41(nx, x, 2, par, nout, out, nullptr);
    });
}

// por_front_best(x, n, out): Punkt "Max. Sharpe" der Effizienzgrenze von .front_best und .front_flat (op 51): x =
// (sharpe, expected_return) je n -> out 2 (Punkt 1-basiert, 0 = keiner; 1 = Sharpe Ratio auf der ganzen Grenze gleich)
PyObject* py_por_front_best(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n;
    if (!PyArg_ParseTuple(args, "OdO:por_front_best", &ox, &n, &oout)) return nullptr;
    const double par[1] = {n};
    return ext::rv_call("por_front_best", 51, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_51(nx, x, 1, par, nout, out, nullptr);
    });
}

// por_opt_flat(x, N, verfahren, regel, out): Anlagen ohne Schwankung von .opt_core bzw. .opt_flat (op 52): x = S (N x
// N), verfahren 0 alle / 1..10 wie opt_weights, regel 0/1 -> out N (1 = ohne Schwankung)
PyObject* py_por_opt_flat(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double N, verfahren, regel;
    if (!PyArg_ParseTuple(args, "OdddO:por_opt_flat", &ox, &N, &verfahren, &regel, &oout)) return nullptr;
    const double par[3] = {N, verfahren, regel};
    return ext::rv_call("por_opt_flat", 52, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_52(nx, x, 3, par, nout, out, nullptr);
    });
}

// por_block_std(T, out): Standard-block von portfolio_optimize(resample) (op 53) -> out 1 (boot_block_std)
PyObject* py_por_block_std(PyObject*, PyObject* args) {
    PyObject* oout;
    double T;
    if (!PyArg_ParseTuple(args, "dO:por_block_std", &T, &oout)) return nullptr;
    const double par[1] = {T};
    return ext::rv_call("por_block_std", 53, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_op_53(0, nullptr, 1, par, nout, out, nullptr);
    });
}

// por_which_minmax(x, maximum, out): which.min bzw. which.max von _which_min und _which_max (op 59 Art 8): maximum 0
// min / 1 max -> out 1 (1-basiert, 0 = keiner)
PyObject* py_por_which_minmax(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double maximum;
    if (!PyArg_ParseTuple(args, "OdO:por_which_minmax", &ox, &maximum, &oout)) return nullptr;
    const double par[2] = {8, maximum};
    return ext::rv_call("por_which_minmax", 59, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_da_8(nx, x, 2, par, nout, out);
    });
}

// por_resample_mean(x, B, N, out): Resampling von portfolio_optimize (op 60 Art 5): x = wb (B x N, spaltenweise) -> out
// N (colMeans(wb), w / sum(w))
PyObject* py_por_resample_mean(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double B, N;
    if (!PyArg_ParseTuple(args, "OddO:por_resample_mean", &ox, &B, &N, &oout)) return nullptr;
    const double par[3] = {5, B, N};
    return ext::rv_call("por_resample_mean", 60, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_optat_5(nx, x, 3, par, nout, out);
    });
}

// por_rolling_dates(x, n, m, window, out): Termine und Fensteranfang von portfolio_rolling (op 60 Art 6): x = (Tage
// (n), Zeilen (m)), window in Jahren -> out 1 + 2 m (Zahl der Termine, Zeilen, Fensteranfang)
PyObject* py_por_rolling_dates(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, m, window;
    if (!PyArg_ParseTuple(args, "OdddO:por_rolling_dates", &ox, &n, &m, &window, &oout)) return nullptr;
    const double par[4] = {6, n, m, window};
    return ext::rv_call("por_rolling_dates", 60, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_optat_6(nx, x, 4, par, nout, out);
    });
}

// por_rolling_weights(x, m, N, out): Gewichte je Termin und Umschlag von portfolio_rolling (op 60 Art 7): x = M (m x N,
// spaltenweise) -> out 1 + m N + m (gleiches Gewicht, Gewichte mit NA-Zeilen gleich gewichtet, Umschlag je Termin)
PyObject* py_por_rolling_weights(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double m, N;
    if (!PyArg_ParseTuple(args, "OddO:por_rolling_weights", &ox, &m, &N, &oout)) return nullptr;
    const double par[3] = {7, m, N};
    return ext::rv_call("por_rolling_weights", 60, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_optat_7(nx, x, 3, par, nout, out);
    });
}

// por_sq_dev(x, mu, out): (x - mu) ^ 2 von scenario_entropy_pooling (op 63 Art 6) -> out nx
PyObject* py_por_sq_dev(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double mu;
    if (!PyArg_ParseTuple(args, "OdO:por_sq_dev", &ox, &mu, &oout)) return nullptr;
    const double par[2] = {6, mu};
    return ext::rv_call("por_sq_dev", 63, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_bcsc_6(nx, x, 2, par, nout, out);
    });
}

}  // namespace

extern "C" {

PyMethodDef simlev_ext_por_research_methods[] = {
    {"por_p_adjust", py_por_p_adjust, METH_VARARGS, "por_p_adjust(x, M, verfahren, log_p, out): op 19"},
    {"por_rank_tol", py_por_rank_tol, METH_VARARGS, "por_rank_tol(x, j, tol, out): op 20"},
    {"por_cvar_hist", py_por_cvar_hist, METH_VARARGS, "por_cvar_hist(x, alpha, out): op 26"},
    {"por_cdar_hist", py_por_cdar_hist, METH_VARARGS, "por_cdar_hist(x, alpha, out): op 27"},
    {"por_opt_summary", py_por_opt_summary, METH_VARARGS, "por_opt_summary(x, T, N, ppy, risk_free, alpha, nur_gewichte, out): op 28"},
    {"por_risk_contrib", py_por_risk_contrib, METH_VARARGS, "por_risk_contrib(x, T, N, measure, alpha, out): op 29"},
    {"por_cpcv_metrics", py_por_cpcv_metrics, METH_VARARGS, "por_cpcv_metrics(x, ppy, regel, out): op 30"},
    {"por_cpcv_summary", py_por_cpcv_summary, METH_VARARGS, "por_cpcv_summary(x, n, M, out): op 41"},
    {"por_front_best", py_por_front_best, METH_VARARGS, "por_front_best(x, n, out): op 51"},
    {"por_opt_flat", py_por_opt_flat, METH_VARARGS, "por_opt_flat(x, N, verfahren, regel, out): op 52"},
    {"por_block_std", py_por_block_std, METH_VARARGS, "por_block_std(T, out): op 53"},
    {"por_which_minmax", py_por_which_minmax, METH_VARARGS, "por_which_minmax(x, maximum, out): op 59 Art 8"},
    {"por_resample_mean", py_por_resample_mean, METH_VARARGS, "por_resample_mean(x, B, N, out): op 60 Art 5"},
    {"por_rolling_dates", py_por_rolling_dates, METH_VARARGS, "por_rolling_dates(x, n, m, window, out): op 60 Art 6"},
    {"por_rolling_weights", py_por_rolling_weights, METH_VARARGS, "por_rolling_weights(x, m, N, out): op 60 Art 7"},
    {"por_sq_dev", py_por_sq_dev, METH_VARARGS, "por_sq_dev(x, mu, out): op 63 Art 6"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */
