/*
 * python/src/_ext.cpp -- CPython-Erweiterung simlev._ext
 *
 * Ein Modul fuer alle gemeinsamen Kerne von R und Python. Jede Huelle steht in
 * ihrer eigenen Datei _ext_<kern>.cpp und liefert eine Methodentabelle; dieses
 * Modul fuegt sie zusammen. Die Kerne selbst sind Byte-fuer-Byte-Kopien der
 * kanonischen Quellen in core/ (src/core/, core/sync.py).
 *
 * Ein Modul statt eines je Kern: ein Bau- und Ladeschritt, ein gemeinsamer Satz
 * Hilfen (_ext_common.h) und ein Wheel-Inhalt. Seit 1.0.0 auch die Huellen der
 * C-Bibliothek slc (_ext_slc*.cpp). Seit 1.0.0 ist die Erweiterung Pflicht (kein Schalter
 * SIMLEV_NO_EXT, keine reinen Python-Kerne mehr); die Huellen der entfallenen Kerne
 * (Bootstrap, DCC, MS-GARCH-Filter, rugarch, evd, imputeTS, truncnorm, R-Zufall) sind entfernt.
 */
#include "_ext_common.h"

#include <vector>

static PyMethodDef* const tables[] = {
    simlev_ext_research_methods,
    simlev_ext_withdrawal_methods,
    simlev_ext_engine_methods,
    simlev_ext_slc_methods,     /* C-Bibliothek slc (_ext_slc.cpp) */
    simlev_ext_slc_linalg_methods,  /* _ext_slc_linalg.cpp */
    simlev_ext_slc_opt_methods, /* Optimierer der C-Bibliothek slc (_ext_slc_opt.cpp) */
    simlev_ext_slc_models_methods, /* Modelle der C-Bibliothek slc (_ext_slc_models.cpp) */
    simlev_ext_slc_rbase_methods, /* Grundfunktionen mit R-Regeln (_ext_slc_rbase.cpp) */
    simlev_ext_slc_prep_methods, /* seit 1.6.0: Kerne fuer Wirtsfunktionen, Brent fmin (_ext_slc_prep.cpp) */
    simlev_ext_slc_rbase2_methods, /* Grundfunktionen mit R-Regeln, Teil 2 (_ext_slc_rbase2.cpp, seit 1.6.0) */
    simlev_ext_indicator_methods, /* Indikatorbibliothek (_ext_indicator.cpp, seit 1.6.6) */
    simlev_ext_slc_cop_methods, /* Copula-Familien (_ext_slc_cop.cpp, seit 1.6.6) */
};

static std::vector<PyMethodDef> all_methods;

static struct PyModuleDef ext_module = {
    PyModuleDef_HEAD_INIT, "_ext",
    "Gemeinsame Rechenkerne von R und Python fuer simlev (Kopien der Quellen aus core/).",
    -1, nullptr, nullptr, nullptr, nullptr, nullptr
};

PyMODINIT_FUNC PyInit__ext(void)
{
    if (all_methods.empty()) {
        for (PyMethodDef* t : tables)
            for (PyMethodDef* m = t; m->ml_name != nullptr; ++m) all_methods.push_back(*m);
        all_methods.push_back(PyMethodDef{nullptr, nullptr, 0, nullptr});
    }
    ext_module.m_methods = all_methods.data();
    return PyModule_Create(&ext_module);
}
