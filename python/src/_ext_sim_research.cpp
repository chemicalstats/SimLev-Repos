/* python/src/_ext_sim_research.cpp -- Hüllen der Rechenarten des Bereichs SIM im Modul simlev._ext
 * (Methodentabelle simlev_ext_sim_research_methods am Ende, zusammengeführt in _ext.cpp). Eigene Übersetzungseinheit
 * neben _ext_sim.cpp, damit die Engine-Einheit unverändert bleibt. */

#include "_ext_common.h"
/* slk_sim_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne bleiben hier ungenutzt (ohne
 * Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_sim_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_sim_research.h), je Rechenart eine Funktion mit
// benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _sim_phases.py,
// _sim_withdrawal.py, _sim_tax_tariff.py, _sim_evaluate.py und _sim_result.py))
// ---------------------------------------------------------------------------

namespace {

// sim_tax_rates(rate, church_tax, guenstigerpruefung, marginal, include_soli, soli_rate, tariff_on, out): Saetze von
// .tax_rates (op 36): rate, church_tax (NaN = keine Angabe), guenstigerpruefung 0/1, marginal (NaN = keine Angabe),
// include_soli 0/1, soli_rate, tariff_on 0/1 -> out 8 (tax_rate, marginal, soli_rate, effective, church_k, soli_factor,
// personal, Fall)
PyObject* py_sim_tax_rates(PyObject*, PyObject* args) {
    PyObject* oout;
    double rate, church_tax, guenstigerpruefung, marginal, include_soli, soli_rate, tariff_on;
    if (!PyArg_ParseTuple(args, "dddddddO:sim_tax_rates", &rate, &church_tax, &guenstigerpruefung, &marginal,
                          &include_soli, &soli_rate, &tariff_on, &oout)) return nullptr;
    const double par[7] = {rate, church_tax, guenstigerpruefung, marginal, include_soli, soli_rate, tariff_on};
    return ext::rv_call("sim_tax_rates", 36, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_op_36(0, nullptr, 7, par, nout, out, nullptr);
    });
}

// sim_flat_tax_rate(church_k, out): Satz der Abgeltungsteuer mit Kirchensteuer (op 57 Art 13): church_k (Kirchensteuer
// als Anteil) -> out 1 (0,25 / (1 + 0,25 church_k))
PyObject* py_sim_flat_tax_rate(PyObject*, PyObject* args) {
    PyObject* oout;
    double church_k;
    if (!PyArg_ParseTuple(args, "dO:sim_flat_tax_rate", &church_k, &oout)) return nullptr;
    const double par[2] = {13, church_k};
    return ext::rv_call("sim_flat_tax_rate", 57, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_wd_13(0, nullptr, 2, par, nout, out);
    });
}

// sim_tariff_diff(x, n, out): Differenz von tax_tariff_compare (op 62 Art 5): x = (a (n), b (n)) -> out n (b - a)
PyObject* py_sim_tariff_diff(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n;
    if (!PyArg_ParseTuple(args, "OdO:sim_tariff_diff", &ox, &n, &oout)) return nullptr;
    const double par[2] = {5, n};
    return ext::rv_call("sim_tariff_diff", 62, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_tsp_5(nx, x, 2, par, nout, out);
    });
}

// sim_tax_report(x, n, out): Zahlen des Steuerberichts von simulation() (op 64 Art 0): x = (bonus (n), used_total,
// rate, annual, remaining, gains, losses) -> out n + 3 (100 bonus, Ersparnis, genutzter Pauschbetrag, Saldo)
PyObject* py_sim_tax_report(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n;
    if (!PyArg_ParseTuple(args, "OdO:sim_tax_report", &ox, &n, &oout)) return nullptr;
    const double par[2] = {0, n};
    return ext::rv_call("sim_tax_report", 64, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_eng_0(nx, x, 2, par, nout, out);
    });
}

// sim_summary(x, n, n_days, external_flows, mit_invested, out): Kennzahlen von summary.SimLevResult (op 64 Art 1): x =
// (Zahlungen des Starttags (n), worth[1], worth[N], twr[N], invested[1], invested[N]), n_days, external_flows 0/1,
// mit_invested 0/1 -> out 4 (Jahre, Startkapital, Gesamtrendite, Rendite auf das Eingezahlte)
PyObject* py_sim_summary(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, n_days, external_flows, mit_invested;
    if (!PyArg_ParseTuple(args, "OddddO:sim_summary", &ox, &n, &n_days, &external_flows, &mit_invested, &oout)) return nullptr;
    const double par[5] = {1, n, n_days, external_flows, mit_invested};
    return ext::rv_call("sim_summary", 64, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_eng_1(nx, x, 5, par, nout, out);
    });
}

// sim_open_lots(x, n, has_vp, out): Offene Lots wie Engine::open_lots_out (op 64 Art 2): x = (Datum, Rest, Preis, vp
// (je n), mit has_vp 1 dazu has (n)) -> out 1 + 4 n (Zahl k, dann Datum, Rest, Preis, vp der offenen Lots)
PyObject* py_sim_open_lots(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, has_vp;
    if (!PyArg_ParseTuple(args, "OddO:sim_open_lots", &ox, &n, &has_vp, &oout)) return nullptr;
    const double par[3] = {2, n, has_vp};
    return ext::rv_call("sim_open_lots", 64, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_eng_2(nx, x, 3, par, nout, out);
    });
}

}  // namespace

extern "C" {

PyMethodDef simlev_ext_sim_research_methods[] = {
    {"sim_tax_rates", py_sim_tax_rates, METH_VARARGS, "sim_tax_rates(rate, church_tax, guenstigerpruefung, marginal, include_soli, soli_rate, tariff_on, out): op 36"},
    {"sim_flat_tax_rate", py_sim_flat_tax_rate, METH_VARARGS, "sim_flat_tax_rate(church_k, out): op 57 Art 13"},
    {"sim_tariff_diff", py_sim_tariff_diff, METH_VARARGS, "sim_tariff_diff(x, n, out): op 62 Art 5"},
    {"sim_tax_report", py_sim_tax_report, METH_VARARGS, "sim_tax_report(x, n, out): op 64 Art 0"},
    {"sim_summary", py_sim_summary, METH_VARARGS, "sim_summary(x, n, n_days, external_flows, mit_invested, out): op 64 Art 1"},
    {"sim_open_lots", py_sim_open_lots, METH_VARARGS, "sim_open_lots(x, n, has_vp, out): op 64 Art 2"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */
