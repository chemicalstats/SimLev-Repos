/* python/src/_ext_ent.cpp -- Hüllen des Bereichs ENT im Modul simlev._ext (Methodentabelle simlev_ext_ent_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
#include "core/slk_ent_withdrawal.h"

namespace {

/* Klasse-2-Größe aus einer 64-Bit-Quelle als int: Bereich [0, 2^31 - 1] */
bool int_ok(Py_ssize_t v, const char* fn, const char* arg) {
    if (v >= 0 && v <= 2147483647) return true;
    PyErr_Format(PyExc_ValueError, "interner Fehler: %s: %s = %zd außerhalb [0, 2147483647]", fn, arg, v);
    return false;
}

/* Länge a b eines Felds ohne Überlauf (a, b >= 0), sonst Meldung */
bool prod_ok(Py_ssize_t a, Py_ssize_t b, Py_ssize_t* p, const char* fn, const char* name) {
    if (a >= 0 && b >= 0 && !__builtin_mul_overflow(a, b, p)) return true;
    PyErr_Format(PyExc_ValueError, "%s: Länge von '%s' nicht darstellbar (%zd x %zd).", fn, name, a, b);
    return false;
}

/* Matrix nr x nc (Zeilen Py_ssize_t, Spalten int) */
bool mat_arg(PyObject* o, Py_ssize_t nr, int nc, ext::Buf& b, const char* name) {
    if (!ext::get(o, b, 'd', false, "wd_simulate", name)) return false;
    Py_ssize_t m = 0;
    if (nr < 0 || nc < 0 || __builtin_mul_overflow(nr, (Py_ssize_t) nc, &m) || m != b.n) {
        PyErr_Format(PyExc_ValueError, "wd_simulate: '%s' passt nicht zu %zd x %d.", name, nr, nc);
        return false;
    }
    return true;
}

PyObject* w_simulate(PyObject*, PyObject* args) {
    PyObject *oR, *oI, *oC, *oB, *orp, *oinc, *oln, *olb, *olv, *olg, *otp, *ozv;
    Py_ssize_t Rr, Ir, Cr, Br;
    int Rc, Ic, Cc, Bc, ppy, rule, start_timing, tax_on, vp_on, keep, horizon_end;
    double start_value, tax_rate, tfs, spb_annual, cost, basis_ratio, loss0, spb_first;
    if (!PyArg_ParseTuple(args, "OniOniOniOniiiOpdOpdddpdddpOOOOdpOO:wd_simulate", &oR, &Rr, &Rc, &oI, &Ir, &Ic,
                          &oC, &Cr, &Cc, &oB, &Br, &Bc, &ppy, &rule, &orp, &start_timing, &start_value, &oinc,
                          &tax_on, &tax_rate, &tfs, &spb_annual, &vp_on, &cost, &basis_ratio, &loss0, &keep,
                          &oln, &olb, &olv, &olg, &spb_first, &horizon_end, &otp, &ozv))
        return nullptr;
    const char* fn = "wd_simulate";
    ext::Buf bR, bI, bC, bB, brp, binc, bln, blb, blv, blg, btp, bzv;
    if (!mat_arg(oR, Rr, Rc, bR, "R") || !mat_arg(oI, Ir, Ic, bI, "INF") || !mat_arg(oC, Cr, Cc, bC, "CAPE") ||
        !mat_arg(oB, Br, Bc, bB, "BASE") || !ext::get(orp, brp, 'd', false, fn, "rp") ||
        !ext::get(oinc, binc, 'd', false, fn, "income_real") || !ext::get(oln, bln, 'd', false, fn, "lot_n") ||
        !ext::get(olb, blb, 'd', false, fn, "lot_basis") || !ext::get(olv, blv, 'd', false, fn, "lot_vp") ||
        !ext::get(olg, blg, 'i', false, fn, "lot_group") || !ext::get(otp, btp, 'd', false, fn, "tariff_par") ||
        !ext::get(ozv, bzv, 'd', false, fn, "zve"))
        return nullptr;
    // Der Kern prueft die Abmessungen selbst (Meldungen wie in R) und liest nur in den
    // geprueften Grenzen; rp hat danach mindestens P_N Werte, income_real mindestens einen.
    PyObject* o[11] = {nullptr};
    Py_ssize_t dims[8] = {0, 0, 0, 0, 0, 0, 0, 0};   // Zeilen (gerade Stellen) und Spalten
    if (!ext::run([&] {
            auto r = simlev::wd_simulate(
                ext::mat(bR, Rr, Rc), ext::mat(bI, Ir, Ic), ext::mat(bC, Cr, Cc), ext::mat(bB, Br, Bc), ppy, rule,
                ext::vec(brp), start_timing != 0, start_value, ext::vec(binc), tax_on != 0, tax_rate, tfs, spb_annual,
                vp_on != 0, cost, basis_ratio, loss0, keep != 0, ext::vec(bln), ext::vec(blb), ext::vec(blv),
                ext::ivec(blg), spb_first, horizon_end != 0, ext::vec(btp), ext::vec(bzv));
            // Liste wie in R: ("wealth", wealth, "spending", ..., "taxes_end", taxes_end)
            const ext::Mat& wealth = std::get<1>(r);
            const ext::Mat& spending = std::get<3>(r);
            const ext::Mat& wealth_end = std::get<17>(r);
            const ext::Mat& tariff_years = std::get<21>(r);
            dims[0] = spending.nr; dims[1] = spending.nc; dims[2] = wealth.nr; dims[3] = wealth.nc;
            dims[4] = wealth_end.nr; dims[5] = wealth_end.nc; dims[6] = tariff_years.nr; dims[7] = tariff_years.nc;
        })) return nullptr;
    // Felder aus dem Speicher des Allokators in der Reihenfolge der Anlage wie in R: wealth, spending, planned,
    // terminal, terminal_nom, taxes, depl, fail, wealth_end, taxes_end, tariff_years (= Rueckgabe terminal_real,
    // terminal_nominal, taxes_real, depletion_period, failed; seit 1.6.4 ohne den Zustand st, den der Kern lokal haelt)
    std::deque<std::vector<double>>& st = ext::alloc().store;
    for (int k = 0; k < 11; k++) {
        const std::size_t sk = (std::size_t) k;
        o[k] = PyByteArray_FromStringAndSize(reinterpret_cast<const char*>(st[sk].data()),
                                             (Py_ssize_t) (st[sk].size() * sizeof(double)));
        if (!o[k]) {
            for (int j = 0; j < k; j++) Py_DECREF(o[j]);
            ext::alloc().reset();
            return nullptr;
        }
        ext::doubles_aus(o[k]);
    }
    ext::alloc().reset();
    return Py_BuildValue("(nnnnnnnn)NNNNNNNNNNN", dims[0], dims[1], dims[2], dims[3], dims[4], dims[5], dims[6],
                         dims[7], o[0], o[1], o[2], o[3], o[4], o[5], o[6], o[7], o[8], o[9], o[10]);
}

bool horizon_arg(PyObject* oH, ext::Buf& bH, Py_ssize_t ny, Py_ssize_t np, const char* fn, const int** H) {
    *H = nullptr;
    if (oH == Py_None) return true;
    if (!ext::get(oH, bH, 'i', false, fn, "H", np)) return false;
    for (Py_ssize_t i = 0; i < np; i++)
        if (bH.i()[i] < 0 || bH.i()[i] > ny) {
            PyErr_Format(PyExc_ValueError, "%s: Horizont %d ausserhalb 0..%zd", fn, bH.i()[i], ny);
            return false;
        }
    *H = bH.i();
    return true;
}

PyObject* w_metrics(PyObject*, PyObject* args) {
    PyObject *osp, *oH, *om, *omn, *odd, *oce, *otot;
    Py_ssize_t ny, np, nfy, nsp = 0;
    double gamma, sv;
    if (!PyArg_ParseTuple(args, "OnnnOddOOOOO:wd_metrics", &osp, &ny, &np, &nfy, &oH, &gamma, &sv, &om, &omn, &odd,
                          &oce, &otot))
        return nullptr;
    const char* fn = "wd_metrics";
    ext::Buf bsp, bH, bm, bmn, bdd, bce, btot;
    const int* H = nullptr;
    if (ny < 0 || np < 0 || nfy < 0 || nfy > ny) {
        PyErr_Format(PyExc_ValueError, "%s: Abmessungen passen nicht", fn);
        return nullptr;
    }
    if (!prod_ok(ny, np, &nsp, fn, "sp") || !ext::get(osp, bsp, 'd', false, fn, "sp", nsp) ||
        !horizon_arg(oH, bH, ny, np, fn, &H) ||
        !ext::get(om, bm, 'd', true, fn, "mean", np) || !ext::get(omn, bmn, 'd', true, fn, "min", np) ||
        !ext::get(odd, bdd, 'd', true, fn, "dd", np) || !ext::get(oce, bce, 'd', true, fn, "ce", np) ||
        !ext::get(otot, btot, 'd', true, fn, "total", np))
        return nullptr;
    std::vector<double> tmp(2 * (std::size_t) ny + 1);
    if (!ext::run([&] {
            simlev::wd_metrics(ny, np, (int64_t) bsp.n, bsp.d(), nfy, (int64_t) bH.n, H, gamma, sv, bm.d(), bmn.d(),
                               bdd.d(), bce.d(), btot.d(), (int64_t) tmp.size(), tmp.data());
        }, false)) return nullptr;
    Py_RETURN_NONE;
}

PyObject* w_pwr(PyObject*, PyObject* args) {
    PyObject *oA, *oH, *oo;
    Py_ssize_t ny, np, nA = 0;
    double legacy;
    if (!PyArg_ParseTuple(args, "OnndOO:wd_pwr", &oA, &ny, &np, &legacy, &oH, &oo)) return nullptr;
    const char* fn = "wd_pwr";
    ext::Buf bA, bH, bo;
    const int* H = nullptr;
    if (ny < 0 || np < 0) {
        PyErr_Format(PyExc_ValueError, "%s: Abmessungen passen nicht", fn);
        return nullptr;
    }
    if (!prod_ok(ny, np, &nA, fn, "AR") || !ext::get(oA, bA, 'd', false, fn, "AR", nA) ||
        !horizon_arg(oH, bH, ny, np, fn, &H) ||
        !ext::get(oo, bo, 'd', true, fn, "out", np))
        return nullptr;
    std::vector<double> w(std::max((std::size_t) ny * (std::size_t) np, 2 * (std::size_t) ny) + 1);
    int64_t path = 0;
    int st = 0;
    if (!ext::run([&] {
            st = simlev::wd_pwr(ny, np, (int64_t) bA.n, bA.d(), legacy, (int64_t) bH.n, H, bo.d(), &path,
                                (int64_t) w.size(), w.data());
        }, false)) return nullptr;
    return Py_BuildValue("(iL)", st, (long long) path);
}

PyObject* w_tariff_count(PyObject*, PyObject* args) {
    PyObject* oM;
    Py_ssize_t N, nM = 0;
    if (!PyArg_ParseTuple(args, "On:wd_tariff_count", &oM, &N)) return nullptr;
    ext::Buf bM;
    if (!prod_ok(N, simlev::TR_N, &nM, "wd_tariff_count", "M") ||
        !ext::get(oM, bM, 'd', false, "wd_tariff_count", "M", nM)) return nullptr;
    int64_t m = 0;
    if (!ext::run([&] { m = simlev::wd_tariff_count(N, (int64_t) bM.n, bM.d()); }, false)) return nullptr;
    return PyLong_FromLongLong((long long) m);
}

PyObject* w_tariff_compact(PyObject*, PyObject* args) {
    PyObject *oM, *oo;
    Py_ssize_t N, ny, nkeep, nM = 0, no = 0;
    if (!PyArg_ParseTuple(args, "OnnnO:wd_tariff_compact", &oM, &N, &ny, &nkeep, &oo)) return nullptr;
    const char* fn = "wd_tariff_compact";
    ext::Buf bM, bo;
    if (!prod_ok(N, simlev::TR_N, &nM, fn, "M") || !prod_ok(nkeep, simlev::TR_N + 1, &no, fn, "out") ||
        !ext::get(oM, bM, 'd', false, fn, "M", nM) || !ext::get(oo, bo, 'd', true, fn, "out", no))
        return nullptr;
    if (ny < 0) {   // seit 1.6.5: bis 1.6.4 Division durch 0 im Kern (Prozess beendet)
        PyErr_Format(PyExc_ValueError, "%s: Abmessungen passen nicht", fn);
        return nullptr;
    }
    int64_t nz = 0;
    if (!ext::run([&] { nz = simlev::wd_tariff_count(N, (int64_t) bM.n, bM.d()); }, false)) return nullptr;
    if (nz != nkeep) {
        PyErr_Format(PyExc_ValueError, "%s: Zahl der Zeilen passt nicht", fn);
        return nullptr;
    }
    if (!ext::run([&] { simlev::wd_tariff_compact(N, (int64_t) bM.n, bM.d(), ny, nkeep, (int64_t) bo.n, bo.d()); },
                  false))
        return nullptr;
    Py_RETURN_NONE;
}

PyObject* w_lots(PyObject*, PyObject* args) {
    PyObject *onl, *ou, *op, *ov, *ow, *oh, *on, *ob, *ovo, *og;
    double sv, tol;
    if (!PyArg_ParseTuple(args, "OOOOOddOOOOO:wd_lots", &onl, &ou, &op, &ov, &ow, &sv, &tol, &oh, &on, &ob, &ovo, &og))
        return nullptr;
    const char* fn = "wd_lots";
    ext::Buf bnl, bu, bp, bv, bw, bh, bn, bb, bvo, bg;
    if (!ext::get(onl, bnl, 'i', false, fn, "nl")) return nullptr;
    if (!int_ok(bnl.n, fn, "na")) return nullptr;
    const int na = (int) bnl.n;
    Py_ssize_t nt = 0;
    for (int a = 0; a < na; a++) nt += bnl.i()[a] > 0 ? bnl.i()[a] : 0;
    if (!ext::get(ou, bu, 'd', false, fn, "units", nt) || !ext::get(op, bp, 'd', false, fn, "price", nt) ||
        !ext::get(ov, bv, 'd', false, fn, "vp", nt) || !ext::get(ow, bw, 'd', false, fn, "wv", na))
        return nullptr;
    if (PyObject_GetBuffer(oh, &bh.view, PyBUF_C_CONTIGUOUS | PyBUF_WRITABLE) < 0) return nullptr;
    bh.held = true;
    if (bh.view.len != na) {
        PyErr_Format(PyExc_ValueError, "%s: Abmessungen passen nicht", fn);
        return nullptr;
    }
    const bool only = on == Py_None;
    if (!only && (!ext::get(on, bn, 'd', true, fn, "n", nt + 1) || !ext::get(ob, bb, 'd', true, fn, "basis", nt + 1) ||
                  !ext::get(ovo, bvo, 'd', true, fn, "vp_out", nt + 1) || !ext::get(og, bg, 'i', true, fn, "group", nt + 1)))
        return nullptr;
    int64_t m = 0;
    int rc = 0;
    if (!ext::run([&] {
            rc = simlev::wd_lots(na, bnl.i(), (int64_t) bu.n, bu.d(), (int64_t) bp.n, bp.d(), (int64_t) bv.n, bv.d(),
                                 (int64_t) bw.n, bw.d(), sv, tol, static_cast<unsigned char*>(bh.view.buf),
                                 (int64_t) bn.n, only ? nullptr : bn.d(), (int64_t) bb.n, only ? nullptr : bb.d(),
                                 (int64_t) bvo.n, only ? nullptr : bvo.d(), (int64_t) bg.n, only ? nullptr : bg.i(),
                                 &m);
        }, false)) return nullptr;
    if (rc != 0) {
        PyErr_Format(PyExc_ValueError, "%s: Abmessungen passen nicht", fn);
        return nullptr;
    }
    return PyLong_FromLongLong((long long) m);
}

}  // namespace

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_ent_wd.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

/* slc_wd_draw_horizon(state | None, type, par (4), vals, prob | None, out int32) */
static PyObject *slc_wd_draw_horizon(PyObject *self, PyObject *args)
{
    PyObject *s, *p, *v, *pr, *o;
    int type, st;
    Py_buffer vs = {}, vp = {}, vv = {}, vpr = {}, vo = {};
    sl_rng r;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiOOOO", &s, &type, &p, &v, &pr, &o)) return NULL;
    if (s != Py_None) {
        if (hull_buf(s, &vs, 1, 1, "B", 32, "state", 0) < 0) return NULL;
        memcpy(r.s, vs.buf, 32);
    }
    if (hull_buf(p, &vp, 0, 8, "d", 4, "par", 0) < 0) { rel(&vs); return NULL; }
    if (hull_buf(v, &vv, 0, 8, "d", -1, "vals", 0) < 0) { rel(&vs); rel(&vp); return NULL; }
    const Py_ssize_t nv = vv.len / 8;
    if (hull_buf(pr, &vpr, 0, 8, "d", nv, "prob", 1) < 0) { rel(&vs); rel(&vp); rel(&vv); return NULL; }
    if (hull_buf(o, &vo, 1, 4, "il", -1, "out", 0) < 0) { rel(&vs); rel(&vp); rel(&vv); rel(&vpr); return NULL; }
    ctx_init(&cx);
    st = sl_wd_draw_horizon(&cx, s == Py_None ? NULL : &r, type, (int64_t) (vp.len / 8), (const double *) vp.buf,
                            (int64_t) nv, (const double *) vv.buf, (int64_t) (vpr.len / 8),
                            pr == Py_None ? NULL : (const double *) vpr.buf, (int64_t) (vo.len / 4),
                            (int32_t *) vo.buf);
    if (st == SL_OK && s != Py_None) memcpy(vs.buf, r.s, 32);
    rel(&vs); rel(&vp); rel(&vv); rel(&vpr); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define DOPT(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 1)
#define LBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "qlL", (len), (what), 0)

static void rel_n(Py_buffer *v, int n) { for (int i = 0; i < n; i++) rel(&v[i]); }
static const double *dp(Py_buffer *v) { return v->obj ? (const double *) v->buf : NULL; }
static double *dw(Py_buffer *v) { return v->obj ? (double *) v->buf : NULL; }

/* slc_wd_monthly(day, price, infl_mode, infl | None, infl_zahl, cape | None, brate | None, ends int64 (n), mret (n),
 * minf (n), mcape (n) | None, mbrate (n) | None) -> (ne, code, bad, jahresdaten) */
static PyObject *slc_wd_monthly(PyObject *self, PyObject *args)
{
    PyObject *o[12];
    int im, st, code = 0, jd = 0;
    double iz;
    int64_t ne = 0, bd = 0;
    Py_buffer b[11] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOdOOOOOOO", &o[0], &o[1], &im, &o[2], &iz, &o[3], &o[4], &o[5], &o[6], &o[7], &o[8],
                          &o[9])) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = b[0].len / 8, n1 = n > 0 ? n : 1;
    int r = DBUF(o[1], &b[1], 0, n, "price");
    if (r == 0) r = DOPT(o[2], &b[2], 0, n, "infl");
    if (r == 0) r = DOPT(o[3], &b[3], 0, n, "cape");
    if (r == 0) r = DOPT(o[4], &b[4], 0, n, "brate");
    if (r == 0) r = LBUF(o[5], &b[5], 1, n1, "ends");
    if (r == 0) r = DBUF(o[6], &b[6], 1, n1, "mret");
    if (r == 0) r = DBUF(o[7], &b[7], 1, n1, "minf");
    if (r == 0) r = DOPT(o[8], &b[8], 1, n1, "mcape");
    if (r == 0) r = DOPT(o[9], &b[9], 1, n1, "mbrate");
    if (r < 0) { rel_n(b, 10); return NULL; }
    ctx_init(&cx);
    st = sl_wd_monthly(&cx, n, dp(&b[0]), (int64_t) (b[1].len / 8), dp(&b[1]), im, (int64_t) (b[2].len / 8), dp(&b[2]),
                       iz, (int64_t) (b[3].len / 8), dp(&b[3]), (int64_t) (b[4].len / 8), dp(&b[4]), 0, &ne,
                       (int64_t *) b[5].buf, (int64_t) (b[6].len / 8), dw(&b[6]), (int64_t) (b[7].len / 8), dw(&b[7]),
                       dw(&b[8]), dw(&b[9]), &code, &bd, &jd, 0, NULL);
    rel_n(b, 10);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(LiLi)", (long long) ne, code, (long long) bd, jd);
}

/* slc_wd_cohorts(mret, minf, mcape | None, mbrate | None, len_m, mpp, step12, wrap, starts int64 (nm), R | None,
 * I | None, C | None, B | None) -> ns; R = None: nur ns und starts. R, I, C, B als C-Felder (ns, np) = spaltenweise */
static PyObject *slc_wd_cohorts(PyObject *self, PyObject *args)
{
    PyObject *o[9];
    long long lm;
    int mpp, s12, wr, st;
    int64_t ns = 0;
    Py_buffer b[9] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOLippOOOOO", &o[0], &o[1], &o[2], &o[3], &lm, &mpp, &s12, &wr, &o[4], &o[5], &o[6],
                          &o[7], &o[8])) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "mret") < 0) return NULL;
    const Py_ssize_t nm = b[0].len / 8;
    int r = DBUF(o[1], &b[1], 0, nm, "minf");
    if (r == 0) r = DOPT(o[2], &b[2], 0, nm + 1, "mcape");
    if (r == 0) r = DOPT(o[3], &b[3], 0, nm + 1, "mbrate");
    if (r == 0) r = LBUF(o[4], &b[4], 1, nm > 0 ? nm : 1, "starts");
    for (int i = 5; r == 0 && i < 9; i++) r = DOPT(o[i], &b[i], 1, -1, "R/I/C/B");
    if (r < 0) { rel_n(b, 9); return NULL; }
    ctx_init(&cx);
    st = sl_wd_cohorts(&cx, nm, dp(&b[0]), (int64_t) (b[1].len / 8), dp(&b[1]), (int64_t) (b[2].len / 8), dp(&b[2]),
                       (int64_t) (b[3].len / 8), dp(&b[3]), (int64_t) lm, mpp, s12, wr, &ns, (int64_t *) b[4].buf, 0,
                       NULL, 0, NULL, 0, NULL, 0, NULL);
    if (st == SL_OK && b[5].obj) {
        const Py_ssize_t need = (Py_ssize_t) (ns * (mpp > 0 ? lm / mpp : 0));
        for (int i = 5; i < 9; i++)
            if (b[i].obj && b[i].len / 8 != need) {
                rel_n(b, 9);
                PyErr_SetString(PyExc_TypeError, "interner Fehler: wd_cohorts: Ausgabe hat die falsche Laenge");
                return NULL;
            }
        st = sl_wd_cohorts(&cx, nm, dp(&b[0]), (int64_t) (b[1].len / 8), dp(&b[1]), (int64_t) (b[2].len / 8), dp(&b[2]),
                           (int64_t) (b[3].len / 8), dp(&b[3]), (int64_t) lm, mpp, s12, wr, &ns, (int64_t *) b[4].buf,
                           (int64_t) (b[5].len / 8), dw(&b[5]), (int64_t) (b[6].len / 8), dw(&b[6]),
                           (int64_t) (b[7].len / 8), dw(&b[7]), (int64_t) (b[8].len / 8), dw(&b[8]));
    }
    rel_n(b, 9);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) ns);
}

/* slc_wd_path_periods(day | None, ends int64, mode, v, out (ne - 1)) -> bad */
static PyObject *slc_wd_path_periods(PyObject *self, PyObject *args)
{
    PyObject *o[4];
    int mode, st, bad = 0;
    Py_buffer b[4] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOO", &o[0], &o[1], &mode, &o[2], &o[3])) return NULL;
    if (DBUF(o[2], &b[2], 0, -1, "v") < 0) return NULL;
    const Py_ssize_t n = b[2].len / 8;
    int r = DOPT(o[0], &b[0], 0, n, "day");
    if (r == 0) r = LBUF(o[1], &b[1], 0, -1, "ends");
    const Py_ssize_t ne = r == 0 ? b[1].len / 8 : 0;
    if (r == 0) r = DBUF(o[3], &b[3], 1, ne > 1 ? ne - 1 : 0, "out");
    if (r < 0) { rel_n(b, 4); return NULL; }
    ctx_init(&cx);
    st = sl_wd_path_periods(&cx, n, dp(&b[0]), ne, (const int64_t *) b[1].buf, mode, (int64_t) (b[2].len / 8),
                            dp(&b[2]), (int64_t) (b[3].len / 8), dw(&b[3]), &bad);
    rel_n(b, 4);
    if (finish(&cx, st) < 0) return NULL;
    return PyBool_FromLong(bad);
}

/* slc_wd_infl_const(day_ends, infl, f (ne - 1)) */
static PyObject *slc_wd_infl_const(PyObject *self, PyObject *args)
{
    PyObject *o[2];
    double infl;
    int st;
    Py_buffer b[2] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OdO", &o[0], &infl, &o[1])) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "day_ends") < 0) return NULL;
    const Py_ssize_t ne = b[0].len / 8;
    if (DBUF(o[1], &b[1], 1, ne > 1 ? ne - 1 : 0, "f") < 0) { rel(&b[0]); return NULL; }
    ctx_init(&cx);
    st = sl_wd_infl_const(&cx, ne, dp(&b[0]), infl, (int64_t) (b[1].len / 8), dw(&b[1]));
    rel_n(b, 2);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

}  /* extern "C" */

#undef DBUF
#undef DOPT
#undef LBUF

extern "C" {

PyMethodDef simlev_ext_ent_methods[] = {
    {"wd_simulate", w_simulate, METH_VARARGS,
     "wd_simulate(R, nr, nc, INF, nr, nc, CAPE, nr, nc, BASE, nr, nc, ppy, rule, rp, start_timing,\n"
     "            start_value, income_real, tax_on, tax_rate, tfs, spb_annual, vp_on, cost, basis_ratio,\n"
     "            loss0, keep, lot_n, lot_basis, lot_vp, lot_group, spb_first, horizon_end, tariff_par, zve)\n"
     "-> (shape, wealth, spending, planned, terminal_real, terminal_nominal, taxes_real,\n"
     "    depletion_period, failed, wealth_end, taxes_end, tariff_years)"},
    {"wd_metrics", w_metrics, METH_VARARGS,
     "wd_metrics(sp, ny, np, nfy, H, gamma, start_value, mean, min, dd, ce, total): Kennzahlen je Pfad"},
    {"wd_pwr", w_pwr, METH_VARARGS, "wd_pwr(AR, ny, np, legacy, H, out) -> (status, path): PWR je Pfad"},
    {"wd_tariff_count", w_tariff_count, METH_VARARGS, "wd_tariff_count(M, N) -> Zahl der Jahreszeilen"},
    {"wd_tariff_compact", w_tariff_compact, METH_VARARGS, "wd_tariff_compact(M, N, ny, nkeep, out): Jahreszeilen"},
    {"wd_lots", w_lots, METH_VARARGS,
     "wd_lots(nl, units, price, vp, wv, sv, tol, held, n | None, basis, vp_out, group) -> Zeilen (seit 1.7.0)"},
    {"slc_wd_draw_horizon", slc_wd_draw_horizon, METH_VARARGS,
     "slc_wd_draw_horizon(state | None, type, par, vals, prob | None, out_int32)  (.draw_horizon, seit 1.7.0)"},
    {"slc_wd_monthly", slc_wd_monthly, METH_VARARGS,
     "slc_wd_monthly(day, price, infl_mode, infl, infl_zahl, cape, brate, ends, mret, minf, mcape, mbrate) -> (ne, code, bad, jahresdaten)"},
    {"slc_wd_cohorts", slc_wd_cohorts, METH_VARARGS,
     "slc_wd_cohorts(mret, minf, mcape, mbrate, len_m, mpp, step12, wrap, starts, R, I, C, B) -> ns"},
    {"slc_wd_path_periods", slc_wd_path_periods, METH_VARARGS, "slc_wd_path_periods(day, ends, mode, v, out) -> bad"},
    {"slc_wd_infl_const", slc_wd_infl_const, METH_VARARGS, "slc_wd_infl_const(day_ends, infl, f)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */
