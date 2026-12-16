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
 * C-Bibliothek slc (_ext_*.cpp). Seit 1.0.0 ist die Erweiterung Pflicht (kein Schalter
 * SIMLEV_NO_EXT, keine reinen Python-Kerne mehr); die Huellen der entfallenen Kerne
 * (Bootstrap, DCC, MS-GARCH-Filter, rugarch, evd, imputeTS, truncnorm, R-Zufall) sind entfernt.
 *
 * Auslass der Fehlwerte (Kernvertrag Regel 6): jede Funktion des Moduls laeuft ueber auslass_call. Nach einem
 * erfolgreichen Aufruf setzt sl_na_auslass (core/slc_gkx_ctx.cpp) in einem Durchgang jedes fehlende double auf das
 * eine Bitmuster: in schreibbaren float64-Feldern der Argumente (die slc-Huellen schreiben dorthin) und des
 * Ergebnisses (auch in Tupeln, Listen und Woerterbuechern) und in Python-Zahlen des Ergebnisses. bytearray ist
 * untypisiert und bleibt hier unberuehrt; die Huellen, die Zahlen als bytearray liefern, setzen das Muster selbst
 * (ext::doubles_aus). Python zeigt jeden fehlenden Wert als nan.
 */
#include "_ext_common.h"

#include <new>
#include <vector>

static PyMethodDef* const tables[] = {
    simlev_ext_gel_methods,   /* _ext_gel.cpp */
    simlev_ext_gpa_methods,   /* _ext_gpa.cpp */
    simlev_ext_gnu_methods,   /* _ext_gnu.cpp */
    simlev_ext_gfe_methods,   /* _ext_gfe.cpp */
    simlev_ext_gsp_methods,   /* _ext_gsp.cpp */
    simlev_ext_gla_methods,   /* _ext_gla.cpp */
    simlev_ext_gop_methods,   /* _ext_gop.cpp */
    simlev_ext_gka_methods,   /* _ext_gka.cpp */
    simlev_ext_gre_methods,   /* _ext_gre.cpp */
    simlev_ext_gzu_methods,   /* _ext_gzu.cpp */
    simlev_ext_gfm_methods,   /* _ext_gfm.cpp */
    simlev_ext_kon_methods,   /* _ext_kon.cpp */
    simlev_ext_idx_methods,   /* _ext_idx.cpp */
    simlev_ext_ind_methods,   /* _ext_ind.cpp */
    simlev_ext_sim_methods,   /* _ext_sim.cpp */
    simlev_ext_sim_research_methods,   /* _ext_sim_research.cpp */
    simlev_ext_aus_methods,   /* _ext_aus.cpp */
    simlev_ext_gmo_methods,   /* _ext_gmo.cpp */
    simlev_ext_boo_methods,   /* _ext_boo.cpp */
    simlev_ext_boo_research_methods,   /* _ext_boo_research.cpp */
    simlev_ext_stu_methods,   /* _ext_stu.cpp */
    simlev_ext_abh_methods,   /* _ext_abh.cpp */
    simlev_ext_reg_methods,   /* _ext_reg.cpp */
    simlev_ext_por_methods,   /* _ext_por.cpp */
    simlev_ext_por_research_methods,   /* _ext_por_research.cpp */
    simlev_ext_tak_methods,   /* _ext_tak.cpp */
    simlev_ext_ent_methods,   /* _ext_ent.cpp */
    simlev_ext_ent_research_methods,   /* _ext_ent_research.cpp */
    simlev_ext_pla_methods,   /* _ext_pla.cpp */
    simlev_ext_pla_research_methods,   /* _ext_pla_research.cpp */
    simlev_ext_sze_methods,   /* _ext_sze.cpp */
    simlev_ext_ueb_methods,   /* _ext_ueb.cpp */
    simlev_ext_ueb_research_methods,   /* _ext_ueb_research.cpp */
    simlev_ext_dsh_methods,   /* _ext_dsh.cpp */
    simlev_ext_iau_methods,   /* _ext_iau.cpp */
    simlev_ext_prn_methods,   /* _ext_prn.cpp */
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
        /* Allein gehaltenes Tupel (frisches Ergebnis): Eintrag an Ort und Stelle ersetzen. Sonst (Tupel in einem
         * Behaelter: dessen Referenz und die des Aufrufers) eine flache Kopie mit dem Ersatz zurueckgeben; der
         * Aufrufer haengt sie ein. */
        const Py_ssize_t n = PyTuple_GET_SIZE(o);
        PyObject* neu = nullptr;
        for (Py_ssize_t i = 0; i < n; i++) {
            PyObject* e = PyTuple_GET_ITEM(o, i);
            Py_INCREF(e);
            PyObject* ne = auslass_obj(e, tiefe + 1);
            if (!ne) { Py_XDECREF(neu); Py_DECREF(o); return nullptr; }
            if (ne == e) { Py_DECREF(ne); continue; }
            if (!neu && Py_REFCNT(o) == 1) {
                PyTuple_SET_ITEM(o, i, ne);   /* alte Referenz des Tupels frei */
                Py_DECREF(e);
                continue;
            }
            if (!neu) {
                neu = PyTuple_New(n);
                if (!neu) { Py_DECREF(ne); Py_DECREF(o); return nullptr; }
                for (Py_ssize_t j = 0; j < n; j++) {
                    PyObject* x = PyTuple_GET_ITEM(o, j);
                    Py_INCREF(x);
                    PyTuple_SET_ITEM(neu, j, x);
                }
            }
            PyObject* alt = PyTuple_GET_ITEM(neu, i);
            PyTuple_SET_ITEM(neu, i, ne);
            Py_DECREF(alt);
        }
        if (neu) { Py_DECREF(o); return neu; }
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
            /* Wert eines vorhandenen Schluessels: Reihenfolge bleibt */
            if (nv != v && PyDict_SetItem(o, k, nv) < 0) { Py_DECREF(nv); Py_DECREF(o); return nullptr; }
            Py_DECREF(nv);
        }
        return o;
    }
    auslass_puffer(o);
    return o;
}

/* self: die urspruengliche Funktion. Der Auslass gilt auch fuer die Argumente, weil die Kerne in Felder des Aufrufers
 * schreiben (Ausgabefelder) und die Bindung Ein- und Ausgabefelder nicht unterscheidet: in jedem schreibbaren,
 * C-zusammenhaengenden float64-Feld der Argumente bekommt ein fehlender Wert das eine Bitmuster, auch in einem
 * reinen Eingabefeld (der Wert bleibt fehlend, nur die Bits aendern sich). */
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
    try {
        if (all_methods.empty()) {
            for (PyMethodDef* t : tables)
                for (PyMethodDef* m = t; m->ml_name != nullptr; ++m) all_methods.push_back(*m);
            all_methods.push_back(PyMethodDef{nullptr, nullptr, 0, nullptr});
        }
    } catch (const std::bad_alloc&) {
        all_methods.clear();
        PyErr_NoMemory();
        return nullptr;
    }
    ext_module.m_methods = all_methods.data();
    PyObject* m = PyModule_Create(&ext_module);
    if (!m) return nullptr;
    try {
        if (aus_methods.empty()) {
            aus_methods.reserve(all_methods.size());
            for (const PyMethodDef& d : all_methods) {
                if (d.ml_name == nullptr) break;
                aus_methods.push_back(PyMethodDef{d.ml_name, (PyCFunction) (void (*)(void)) auslass_call,
                                                  METH_VARARGS | METH_KEYWORDS, d.ml_doc});
            }
        }
    } catch (const std::bad_alloc&) {
        aus_methods.clear();
        Py_DECREF(m);
        PyErr_NoMemory();
        return nullptr;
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
