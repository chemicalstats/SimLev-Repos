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
 *
 * Auslass der Fehlwerte (Kernvertrag Regel 6): jede Funktion des Moduls laeuft ueber auslass_call. Nach einem
 * erfolgreichen Aufruf setzt sl_na_auslass (core/slc_ctx.cpp) in einem Durchgang jedes fehlende double auf das
 * eine Bitmuster: in schreibbaren float64-Feldern der Argumente (die slc-Huellen schreiben dorthin) und des
 * Ergebnisses (auch in Tupeln, Listen und Woerterbuechern) und in Python-Zahlen des Ergebnisses. bytearray ist
 * untypisiert und bleibt hier unberuehrt; die Huellen, die Zahlen als bytearray liefern, setzen das Muster selbst
 * (ext::doubles_aus). Python zeigt jeden fehlenden Wert als nan.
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
    simlev_ext_slc_kal_methods,  /* seit 1.6.7: Kalender-, Fuell- und Haltebausteine (_ext_slc_kal.cpp) */
    simlev_ext_slc_sig_methods,  /* seit 1.6.7: Signal-Bausteine (_ext_slc_sig.cpp) */
    simlev_ext_slc_idx_methods,  /* seit 1.6.7: Indexreihen (_ext_slc_idx.cpp) */
    simlev_ext_slc_pf_methods,   /* seit 1.6.7: Portfolio-Schätzer (_ext_slc_pf.cpp) */
    simlev_ext_slc_bst_methods,  /* seit 1.6.7: Hilfsrechnungen des Bootstraps (_ext_slc_bst.cpp) */
    simlev_ext_slc_ps_methods,   /* seit 1.6.7: Parametersuche (_ext_slc_ps.cpp) */
    simlev_ext_slc_da_methods,   /* seit 1.6.7: Auswertung result_analysis (_ext_slc_da.cpp) */
    simlev_ext_slc_tac_methods,  /* seit 1.6.7: Taktik (_ext_slc_tac.cpp) */
    simlev_ext_slc_chk_methods,  /* seit 1.6.7: Auslöser und Prüfung von Kursreihen (_ext_slc_chk.cpp) */
    simlev_ext_slc_wd_methods,   /* seit 1.6.7: Laufzeiten der Entnahme (_ext_slc_wd.cpp) */
    simlev_ext_slc_ana_methods,  /* seit 1.6.7: Signal-Analyse und Periodenrenditen (_ext_slc_ana.cpp) */
    simlev_ext_slc_dep_methods,  /* seit 1.6.7: Kennzahlen von Abhängigkeit und Szenarien (_ext_slc_dep.cpp) */
    simlev_ext_slc_ret_methods,  /* seit 1.6.7: Renditen aus Kursreihen (_ext_slc_ret.cpp) */
    simlev_ext_slc_rbase2_methods, /* Grundfunktionen mit R-Regeln, Teil 2 (_ext_slc_rbase2.cpp, seit 1.6.0) */
    simlev_ext_indicator_methods, /* Indikatorbibliothek (_ext_indicator.cpp, seit 1.6.6) */
    simlev_ext_slc_cop_methods, /* Copula-Familien (_ext_slc_cop.cpp, seit 1.6.6) */
};

static std::vector<PyMethodDef> all_methods;
static std::vector<PyMethodDef> aus_methods;   /* je Funktion die Huelle auslass_call (gleicher Name, gleiche Hilfe) */

/* float64-Feld des Objekts (Pufferprotokoll, Format d, schreibbar, zusammenhaengend) auf das Muster setzen */
static void auslass_puffer(PyObject* o) {
    if (PyBytes_Check(o) || PyByteArray_Check(o) || PyUnicode_Check(o) || !PyObject_CheckBuffer(o)) return;
    Py_buffer v;
    if (PyObject_GetBuffer(o, &v, PyBUF_C_CONTIGUOUS | PyBUF_FORMAT | PyBUF_WRITABLE) < 0) {
        PyErr_Clear();
        return;
    }
    const char* f = v.format ? v.format : "B";
    if ((*f == '<' || *f == '=' || *f == '@') && f[1] != '\0') f++;
    if (v.itemsize == 8 && f[0] == 'd' && f[1] == '\0') sl_na_auslass(static_cast<double*>(v.buf), (int64_t) (v.len / 8));
    PyBuffer_Release(&v);
}

/* Ergebnisobjekt: Felder setzen, Python-Zahlen ersetzen. Gibt eine neue Referenz zurueck (o selbst oder Ersatz),
 * nimmt die Referenz von o. */
static PyObject* auslass_obj(PyObject* o, int tiefe) {
    if (PyFloat_CheckExact(o)) {
        const double x = PyFloat_AS_DOUBLE(o);
        if (x == x) return o;
        double y = x;
        if (sl_na_auslass(&y, 1) == 0) return o;
        Py_DECREF(o);
        return PyFloat_FromDouble(y);
    }
    if (tiefe > 8) return o;
    if (PyTuple_CheckExact(o)) {
        const Py_ssize_t n = PyTuple_GET_SIZE(o);
        for (Py_ssize_t i = 0; i < n; i++) {
            PyObject* e = PyTuple_GET_ITEM(o, i);
            Py_INCREF(e);
            PyObject* ne = auslass_obj(e, tiefe + 1);
            if (!ne) { Py_DECREF(o); return nullptr; }
            if (ne != e && Py_REFCNT(o) == 1) {
                PyTuple_SET_ITEM(o, i, ne);   /* frisches Tupel: Eintrag ersetzen (alte Referenz unten frei) */
                Py_DECREF(e);
            } else {
                Py_DECREF(ne);
            }
        }
        return o;
    }
    if (PyList_CheckExact(o)) {
        const Py_ssize_t n = PyList_GET_SIZE(o);
        for (Py_ssize_t i = 0; i < n; i++) {
            PyObject* e = PyList_GET_ITEM(o, i);
            Py_INCREF(e);
            PyObject* ne = auslass_obj(e, tiefe + 1);
            if (!ne) { Py_DECREF(o); return nullptr; }
            if (ne != e) PyList_SetItem(o, i, ne);   /* stiehlt ne, gibt e (Listenreferenz) frei */
            else Py_DECREF(ne);
        }
        return o;
    }
    if (PyDict_CheckExact(o)) {
        PyObject *k, *v;
        Py_ssize_t pos = 0;
        while (PyDict_Next(o, &pos, &k, &v)) {
            Py_INCREF(v);
            PyObject* nv = auslass_obj(v, tiefe + 1);
            if (!nv) { Py_DECREF(o); return nullptr; }
            if (nv != v) PyDict_SetItem(o, k, nv);   /* Wert eines vorhandenen Schluessels: Reihenfolge bleibt */
            Py_DECREF(nv);
        }
        return o;
    }
    auslass_puffer(o);
    return o;
}

/* self: die urspruengliche Funktion */
static PyObject* auslass_call(PyObject* self, PyObject* args, PyObject* kw) {
    PyObject* r = PyObject_Call(self, args, kw);
    if (!r) return nullptr;
    if (args) {
        const Py_ssize_t n = PyTuple_GET_SIZE(args);
        for (Py_ssize_t i = 0; i < n; i++) auslass_puffer(PyTuple_GET_ITEM(args, i));
    }
    if (kw) {
        PyObject *k, *v;
        Py_ssize_t pos = 0;
        while (PyDict_Next(kw, &pos, &k, &v)) auslass_puffer(v);
    }
    return auslass_obj(r, 0);
}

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
    PyObject* m = PyModule_Create(&ext_module);
    if (!m) return nullptr;
    if (aus_methods.empty()) {
        aus_methods.reserve(all_methods.size());
        for (const PyMethodDef& d : all_methods) {
            if (d.ml_name == nullptr) break;
            aus_methods.push_back(PyMethodDef{d.ml_name, (PyCFunction) (void (*)(void)) auslass_call,
                                              METH_VARARGS | METH_KEYWORDS, d.ml_doc});
        }
    }
    PyObject* modname = PyModule_GetNameObject(m);
    if (!modname) { Py_DECREF(m); return nullptr; }
    for (PyMethodDef& d : aus_methods) {
        PyObject* orig = PyObject_GetAttrString(m, d.ml_name);
        PyObject* f = orig ? PyCFunction_NewEx(&d, orig, modname) : nullptr;
        Py_XDECREF(orig);
        if (!f || PyObject_SetAttrString(m, d.ml_name, f) < 0) {
            Py_XDECREF(f);
            Py_DECREF(modname);
            Py_DECREF(m);
            return nullptr;
        }
        Py_DECREF(f);
    }
    Py_DECREF(modname);
    return m;
}
