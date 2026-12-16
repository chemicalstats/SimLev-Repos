/* python/src/_ext_gpa.cpp -- Hüllen des Bereichs GPA im Modul simlev._ext (Methodentabelle simlev_ext_gpa_methods am Ende, zusammengeführt in _ext.cpp). */

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_gpa_prep.h"

extern "C" {

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

/* slc_qt_mt / slc_pt_mt (x, out, df, lower, nthreads) */
typedef int (*tmt_fn)(sl_ctx *, int64_t, const double *, double, int, double *, int);

/* slc_nprocs(): Zahl der Prozessoren, mindestens 1 (seit 1.6.4; Höchstwert für cores und Threads; simlev/_gzu_lib.py) */
static PyObject *slc_nprocs(PyObject *s, PyObject *a) { (void) s; (void) a; return PyLong_FromLong(sl_nprocs()); }

/* slc_mem_avail(): freier Arbeitsspeicher in Bytes (-1 unbekannt); slc_par_plan(sys, nprocs, max_runs, env, n, unit_s,
 * unit_bytes, mem, self_bytes, running) -> (Laeufe, Kern-Threads je Lauf) (seit 1.6.4, Planer fuer cores = "auto"; simlev/_gpa_lib.py par_plan) */
static PyObject *slc_mem_avail(PyObject *s, PyObject *a) { (void) s; (void) a; return PyFloat_FromDouble(sl_mem_avail()); }
static PyObject *slc_mem_self(PyObject *s, PyObject *a) { (void) s; (void) a; return PyFloat_FromDouble(sl_mem_self()); }
static PyObject *slc_load_running(PyObject *s, PyObject *a) { (void) s; (void) a; return PyFloat_FromDouble(sl_load_running()); }
/* slc_child_guard(parent_pid): Kindprozess nach dem Fork schuetzen (seit 1.6.4; simlev/_r/parallel.py) */
static PyObject *slc_child_guard(PyObject *s, PyObject *a)
{
    long pp;
    (void) s;
    if (!PyArg_ParseTuple(a, "l", &pp)) return NULL;
    return PyLong_FromLong(sl_child_guard(pp));
}
#ifdef SLC_ZAEHLBAU
/* slc_zaehl_sichern(): nur im Zählbau, Zähler des Kindprozesses schreiben (tests/werkzeuge/ordnung/huellenzaehler.py) */
static PyObject *slc_zaehl_sichern(PyObject *s, PyObject *a) { (void) s; (void) a; sl_zaehl_sichern(); Py_RETURN_NONE; }
#endif
static PyObject *slc_par_probe(PyObject *s, PyObject *a)
{
    int sys;
    double self_b;
    (void) s;
    if (!PyArg_ParseTuple(a, "id", &sys, &self_b)) return NULL;
    return PyFloat_FromDouble(sl_par_probe(sys, self_b));
}

static PyObject *slc_par_plan(PyObject *self, PyObject *args)
{
    int sys, np, mr, env, th = 1, c;
    long long n;
    double us, ub, mem, self_b, run;
    (void) self;
    if (!PyArg_ParseTuple(args, "iiiiLddddd", &sys, &np, &mr, &env, &n, &us, &ub, &mem, &self_b, &run)) return NULL;
    c = sl_par_plan(sys, np, mr, env, (int64_t) n, us, ub, mem, self_b, run, &th);
    return Py_BuildValue("(ii)", c, th);
}

}  /* extern "C" */

#undef N

extern "C" {

PyMethodDef simlev_ext_gpa_methods[] = {
    {"slc_nprocs", slc_nprocs, METH_NOARGS, "slc_nprocs(): Zahl der Prozessoren, mindestens 1"},
    {"slc_mem_avail", slc_mem_avail, METH_NOARGS, "slc_mem_avail(): freier Arbeitsspeicher in Bytes (-1 unbekannt)"},
    {"slc_load_running", slc_load_running, METH_NOARGS, "slc_load_running(): laufende Prozesse laut System (-1 unbekannt)"},
    {"slc_child_guard", slc_child_guard, METH_VARARGS, "slc_child_guard(parent_pid): Kindprozess schuetzen (Linux PR_SET_PDEATHSIG)"},
#ifdef SLC_ZAEHLBAU
    {"slc_zaehl_sichern", slc_zaehl_sichern, METH_NOARGS, "slc_zaehl_sichern(): nur im Zaehlbau, Zaehler des Kindprozesses schreiben"},
#endif
    {"slc_mem_self", slc_mem_self, METH_NOARGS, "slc_mem_self(): Arbeitsspeicher des eigenen Prozesses in Bytes (-1 unbekannt)"},
    {"slc_par_probe", slc_par_probe, METH_VARARGS, "slc_par_probe(sys, self_bytes): Messzeit vor dem Plan in Sekunden"},
    {"slc_par_plan", slc_par_plan, METH_VARARGS, "slc_par_plan(sys, nprocs, max_runs, env, n, unit_s, unit_bytes, mem, self_bytes, running) -> (Laeufe, Threads)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */
