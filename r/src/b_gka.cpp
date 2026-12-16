/* r/src/b_gka.cpp -- .Call-Hüllen des Bereichs GKA (Registrierung in init.cpp). */

#include "simlev_capi.h"

// Sicht des Bestands (roll_mean_core, roll_cov_core) auf einen Abschnitt; Ergebnis ist ein R-Vektor
#define SIMLEV_IND_VIEW(p, n) (sl::NumVec{R_NilValue, const_cast<double*>(p), (R_xlen_t) (n)})
#define SIMLEV_IND_PTR(r) (REAL(r))
// slk_por_research.h (eingebunden von slk_ind_core.h) nur fuer roll_mean_core, roll_max_core, roll_cov_core: die
// uebrigen statischen Kerne bleiben hier ungenutzt (ohne Warnung)
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "slk_ind_core.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif
#include <vector>

// logisch bzw. ganzzahlig (0/1) -> int32 (NA ist ein Fehlaufruf)
static std::vector<int32_t> maske(SEXP s, R_xlen_t want, const char* what) {
  if (Rf_xlength(s) != want) sl::stop("indicator: '%s' hat %ld statt %ld Werte", what, (long) Rf_xlength(s), (long) want);
  sl::IntVec v = sl::int_vec(s);
  std::vector<int32_t> out((std::size_t) want);
  for (R_xlen_t i = 0; i < want; ++i) {
    if (v[i] == NA_INTEGER) sl::stop("indicator: '%s' enthaelt NA", what);
    out[(std::size_t) i] = v[i] != 0;
  }
  return out;
}

// seit 1.7.0 mit s_regel (0 oder Bits HANDEL_WERT, HANDEL_POSITIV der Zusatzregel)
extern "C" SEXP C_ind_mask(SEXP s_x, SEXP s_filled, SEXP s_day, SEXP s_mode, SEXP s_regel) {
  return sl::call([&]() -> SEXP {
    sl::NumVec x = sl::num_vec(s_x);
    const R_xlen_t m = x.size();
    std::vector<int32_t> filled;
    if (s_filled != R_NilValue) filled = maske(s_filled, m, "filled");
    sl::NumVec day = {R_NilValue, nullptr, 0};
    if (s_day != R_NilValue) {
      day = sl::num_vec(s_day);
      if (day.size() != m) sl::stop("indicator: 'day' hat %ld statt %ld Werte", (long) day.size(), (long) m);
    }
    const int mode = sl::as_int(s_mode), regel = sl::as_int(s_regel);
    const bool ohne = mode == simlev::ind::MASK_VEKTOR && regel == 0;   // Vektor: nur die Zaehler (Maske ueberall TRUE), mask = NULL
    std::vector<int32_t> mk(ohne ? 0 : (std::size_t) m);
    int64_t cnt[simlev::ind::Z_N];
    double ppy = 0;
    // seit 1.6.6: leeres filled (0 Zeilen) mit gueltigem Zeiger (data() eines leeren Vektors kann
    // nullptr sein, der Kern liest das als "filled fehlt"; Python und Julia uebergeben einen gueltigen Zeiger)
    static const int32_t leer = 0;
    simlev::ind::trading_mask(x.ptr, m, s_filled == R_NilValue ? 0 : (int64_t) filled.size(),
                              s_filled == R_NilValue ? nullptr : (filled.empty() ? &leer : filled.data()),
                              s_day == R_NilValue ? 0 : (int64_t) day.size(), s_day == R_NilValue ? nullptr : day.ptr,
                              mode, regel, ohne ? nullptr : mk.data(), simlev::ind::Z_N, cnt, &ppy);
    SEXP mask = R_NilValue;
    if (!ohne) {
      mask = sl::alloc(LGLSXP, m);
      for (R_xlen_t i = 0; i < m; ++i) LOGICAL(mask)[i] = mk[(std::size_t) i];
    }
    sl::NumVec counts = sl::new_num(simlev::ind::Z_N);
    for (int i = 0; i < simlev::ind::Z_N; ++i) counts[i] = (double) cnt[i];
    return sl::named_list("mask", mask, "counts", counts.sexp, "ppy", ppy);
  });
}

// Gemeinsame Handelstage von k Spalten (seit 1.7.0; trading_mask_gemeinsam): s_n Zeilen; s_X Liste von k Zahlenvektoren
// oder NULL (nur Modus "filled"/"all" ohne Regel); s_filled Liste von k Eintraegen (NULL = Spalte ohne filled, sonst
// logisch/ganzzahlig/Zahl; NA zaehlt als aufgefuellt); s_day Tagesnummern oder NULL -> logischer Vektor
extern "C" SEXP C_ind_mask_gemeinsam(SEXP s_n, SEXP s_X, SEXP s_filled, SEXP s_day, SEXP s_mode, SEXP s_regel) {
  return sl::call([&]() -> SEXP {
    const R_xlen_t m = (R_xlen_t) sl::as_int(s_n);
    if (m < 0 || TYPEOF(s_filled) != VECSXP || (s_X != R_NilValue && TYPEOF(s_X) != VECSXP))
      sl::stop("interner Fehler: indicator: Mehrspaltenmaske");
    const R_xlen_t k = Rf_xlength(s_filled);
    if (s_X != R_NilValue && Rf_xlength(s_X) != k) sl::stop("interner Fehler: indicator: Mehrspaltenmaske");
    sl::NumVec day = {R_NilValue, nullptr, 0};
    if (s_day != R_NilValue) day = sl::num_vec(s_day);
    std::vector<double> X(s_X == R_NilValue ? 0 : (std::size_t) (m * k));
    std::vector<int32_t> F((std::size_t) (m * k)), hat((std::size_t) k);
    for (R_xlen_t j = 0; j < k; ++j) {
      SEXP f = VECTOR_ELT(s_filled, j);
      hat[(std::size_t) j] = f != R_NilValue;
      // Laengen wie bis 1.6.6 je Spalte geprueft (zuerst filled, dann day gegen die Werte der Spalte)
      const R_xlen_t mx = s_X == R_NilValue ? m : Rf_xlength(VECTOR_ELT(s_X, j));
      if (f != R_NilValue && Rf_xlength(f) != mx)
        sl::stop("indicator: '%s' hat %ld statt %ld Werte", "filled", (long) Rf_xlength(f), (long) mx);
      if (s_day != R_NilValue && day.size() != mx)
        sl::stop("indicator: 'day' hat %ld statt %ld Werte", (long) day.size(), (long) mx);
      if (mx != m) sl::stop("interner Fehler: indicator: Mehrspaltenmaske");
      if (s_X != R_NilValue) {
        sl::NumVec x = sl::num_vec(VECTOR_ELT(s_X, j));
        for (R_xlen_t i = 0; i < m; ++i) X[(std::size_t) (j * m + i)] = x[i];
      }
      if (f == R_NilValue) continue;
      int32_t* fj = F.data() + j * m;
      if (TYPEOF(f) == LGLSXP || TYPEOF(f) == INTSXP) {
        const int* v = TYPEOF(f) == LGLSXP ? LOGICAL(f) : INTEGER(f);
        for (R_xlen_t i = 0; i < m; ++i) fj[i] = v[i] == NA_INTEGER || v[i] != 0;
      } else if (TYPEOF(f) == REALSXP) {
        const double* v = REAL(f);
        for (R_xlen_t i = 0; i < m; ++i) fj[i] = std::isnan(v[i]) || v[i] != 0;
      } else {
        sl::stop("'x' must be numeric");
      }
    }
    std::vector<int32_t> mk((std::size_t) m);
    simlev::ind::trading_mask_gemeinsam((int64_t) X.size(), s_X == R_NilValue ? nullptr : X.data(), m, k,
                                        (int64_t) F.size(), F.data(), (int64_t) hat.size(), hat.data(),
                                        s_day == R_NilValue ? 0 : (int64_t) day.size(),
                                        s_day == R_NilValue ? nullptr : day.ptr, sl::as_int(s_mode),
                                        sl::as_int(s_regel), mk.data());
    SEXP mask = sl::alloc(LGLSXP, m);
    for (R_xlen_t i = 0; i < m; ++i) LOGICAL(mask)[i] = mk[(std::size_t) i];
    return mask;
  });
}

#undef SIMLEV_IND_VIEW
#undef SIMLEV_IND_PTR

#include <R.h>
#include <Rinternals.h>

#include <limits.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* linear mit genau einem Wert: Meldung und Aufruf wie bis 1.6.6 (stats::approx in .fill_na) */
static void approx_fehler(sl_ctx *cx)
{
    SEXP call = PROTECT(Rf_lang4(Rf_lang3(Rf_install("::"), Rf_install("stats"), Rf_install("approx")),
                                 Rf_install("ok"), Rf_lang3(Rf_install("["), Rf_install("v"), Rf_install("ok")),
                                 Rf_install("inner")));
    SET_TAG(CDDDR(call), Rf_install("xout"));
    Rf_errorcall(call, "%s", cx->msg);
}

static int int1k(SEXP x, const char *what)
{
    if (TYPEOF(x) != INTSXP || XLENGTH(x) != 1 || INTEGER(x)[0] == NA_INTEGER) bad(what);
    return INTEGER(x)[0];
}

/* 1-basierte Indizes (int64) als integer bzw. double, wenn zu gross; neg = Wert, der NA wird */
static SEXP idx_vec(const int64_t *v, int64_t m, int64_t neg)
{
    int64_t i, mx = 0;
    SEXP out;
    for (i = 0; i < m; i++) if (v[i] > mx) mx = v[i];
    if (mx <= INT_MAX) {
        out = Rf_allocVector(INTSXP, (R_xlen_t) m);
        for (i = 0; i < m; i++) INTEGER(out)[i] = v[i] == neg ? NA_INTEGER : (int) v[i];
    } else {
        out = Rf_allocVector(REALSXP, (R_xlen_t) m);
        for (i = 0; i < m; i++) REAL(out)[i] = v[i] == neg ? NA_REAL : (double) v[i];
    }
    return out;
}

/* alle |floor(Tag)| < 2e9 (dann rechnete .date_ym/.date_key bis 1.6.6 ganzzahlig) */
static int ganz_r(SEXP day)
{
    R_xlen_t i;
    for (i = 0; i < XLENGTH(day); i++) if (!(fabs(floor(REAL(day)[i])) < 2e9)) return 0;
    return 1;
}

/* Jahr und Monat je Tag: list(y, m); ganzzahlig, wenn alle |Tag| < 2e9 (wie .date_ym bis 1.6.6), sonst double */
SEXP C_sl_kal_ym(SEXP day)
{
    sl_ctx cx;
    R_xlen_t i, n;
    int64_t *y;
    int *m, st, ganz;
    SEXP out, sy, sm, nm;
    need_real(day, "kal_ym: day");
    n = XLENGTH(day);
    y = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    m = (int *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int));
    ctx_init(&cx);
    st = sl_kal_ym(&cx, n, REAL(day), y, m);
    finish(&cx, st, 0);
    ganz = ganz_r(day);
    out = PROTECT(Rf_allocVector(VECSXP, 2));
    sy = Rf_allocVector(ganz ? INTSXP : REALSXP, n); SET_VECTOR_ELT(out, 0, sy);
    sm = Rf_allocVector(ganz ? INTSXP : REALSXP, n); SET_VECTOR_ELT(out, 1, sm);
    for (i = 0; i < n; i++) {
        if (ganz) { INTEGER(sy)[i] = (int) y[i]; INTEGER(sm)[i] = m[i]; }
        else { REAL(sy)[i] = (double) y[i]; REAL(sm)[i] = (double) m[i]; }
    }
    nm = PROTECT(Rf_allocVector(STRSXP, 2));
    SET_STRING_ELT(nm, 0, Rf_mkChar("y")); SET_STRING_ELT(nm, 1, Rf_mkChar("m"));
    Rf_setAttrib(out, R_NamesSymbol, nm);
    UNPROTECT(2);
    return out;
}

/* letzte Zeile je Periode (unit 0 Tag ... 4 Jahr) */
SEXP C_sl_kal_period_last(SEXP day, SEXP unit)
{
    sl_ctx cx;
    R_xlen_t n;
    int64_t *idx, m = 0;
    int st;
    need_real(day, "kal_period_last: day");
    n = XLENGTH(day);
    idx = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_period_last(&cx, n, REAL(day), int1k(unit, "kal_period_last: unit"), idx, &m);
    finish(&cx, st, 0);
    return idx_vec(idx, m, -1);
}

/* Tag + k Monate (Recycling) */
SEXP C_sl_kal_add_months(SEXP day, SEXP k)
{
    sl_ctx cx;
    R_xlen_t nd, nk, no;
    int st;
    SEXP out;
    need_real(day, "kal_add_months: day");
    need_real(k, "kal_add_months: k");
    nd = XLENGTH(day); nk = XLENGTH(k);
    no = (nd == 0 || nk == 0) ? 0 : (nd > nk ? nd : nk);
    out = PROTECT(Rf_allocVector(REALSXP, no));
    ctx_init(&cx);
    st = sl_kal_add_months(&cx, nd, REAL(day), nk, REAL(k), no, REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Jahrestage ab dem ersten Tag, step Monate */
SEXP C_sl_kal_anniv_ends(SEXP day, SEXP step)
{
    sl_ctx cx;
    R_xlen_t n;
    int64_t *idx, m = 0, zus = 0;
    int st;
    SEXP o;
    need_real(day, "kal_anniv_ends: day");
    n = XLENGTH(day);
    idx = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_anniv_ends(&cx, n, REAL(day), int1k(step, "kal_anniv_ends: step"), idx, &m, &zus);
    finish(&cx, st, 0);
    /* seit 1.7.0 mit Attribut n_zus: Zahl der Ziele, die auf eine schon belegte Zeile fielen */
    o = PROTECT(idx_vec(idx, m, -1));
    Rf_setAttrib(o, Rf_install("n_zus"), Rf_ScalarReal((double) zus));
    UNPROTECT(1);
    return o;
}

/* as-of: Zahl der t <= x (vor TRUE: mindestens 1), x NA -> NA */
SEXP C_sl_kal_asof(SEXP t, SEXP x, SEXP vor)
{
    sl_ctx cx;
    R_xlen_t nx;
    int64_t *pos;
    int st;
    need_real(t, "kal_asof: t");
    need_real(x, "kal_asof: x");
    nx = XLENGTH(x);
    pos = (int64_t *) R_alloc((size_t) (nx > 0 ? nx : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_asof(&cx, XLENGTH(t), REAL(t), nx, REAL(x), lgl1(vor, "kal_asof: vor"), pos);
    finish(&cx, st, 0);
    return idx_vec(pos, nx, -1);
}

/* Halten: n Zeilen, rows (aufsteigend), M (Matrix double) -> n x ncol(M) */
SEXP C_sl_kal_hold(SEXP n, SEXP rows, SEXP M)
{
    sl_ctx cx;
    R_xlen_t nn, mr, nc;
    int st;
    SEXP out, dim;
    need_real(rows, "kal_hold: rows");
    need_real(M, "kal_hold: M");
    dim = Rf_getAttrib(M, R_DimSymbol);
    if (TYPEOF(dim) != INTSXP || XLENGTH(dim) != 2) bad("kal_hold: M ist keine Matrix");
    mr = INTEGER(dim)[0]; nc = INTEGER(dim)[1];
    {
        const double dn = num1(n, "kal_hold: n");
        if (!(dn >= 0.0 && dn <= (double) INT_MAX) || dn != (double) (int) dn) bad("kal_hold: n");
        nn = (R_xlen_t) dn;
    }
    out = PROTECT(Rf_allocMatrix(REALSXP, (int) nn, (int) nc));
    ctx_init(&cx);
    st = sl_kal_hold(&cx, nn, XLENGTH(rows), REAL(rows), mr, nc, XLENGTH(M), REAL(M), XLENGTH(out), REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* match(x, table) auf Tagen (Werte wie uebergeben) */
SEXP C_sl_kal_match(SEXP x, SEXP table)
{
    sl_ctx cx;
    R_xlen_t nx;
    int64_t *pos;
    int st;
    need_real(x, "kal_match: x");
    need_real(table, "kal_match: table");
    nx = XLENGTH(x);
    pos = (int64_t *) R_alloc((size_t) (nx > 0 ? nx : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_match(&cx, nx, REAL(x), XLENGTH(table), REAL(table), pos);
    finish(&cx, st, 0);
    return idx_vec(pos, nx, 0);
}

/* Spalte fuellen (rolle, fuell wie slc_gka_kal.h). Wie .fill_na bis 1.6.6: ohne Luecke oder nur fehlend die Eingabe
 * selbst; LOCF behaelt integer/logical (ausser mit fuehrenden NA) und von den Attributen nur die Namen (je Zeile der
 * Name der Quellzeile wie v[idx]); linear und Stineman rechnen double und behalten die Attribute. */
SEXP C_sl_kal_spalte(SEXP x, SEXP rolle, SEXP fuell)
{
    sl_ctx cx;
    R_xlen_t i, n, nf = 0;
    int *fehlt, st, fu = int1k(fuell, "kal_spalte: fuell"), np = 0;
    SEXP xd, out;
    if (TYPEOF(x) != REALSXP && TYPEOF(x) != INTSXP && TYPEOF(x) != LGLSXP) bad("kal_spalte: x muss numerisch sein");
    n = XLENGTH(x);
    xd = x;
    if (TYPEOF(x) != REALSXP) { xd = PROTECT(Rf_coerceVector(x, REALSXP)); np++; }
    fehlt = (int *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int));
    out = PROTECT(Rf_allocVector(REALSXP, n)); np++;
    ctx_init(&cx);
    st = sl_kal_spalte(&cx, n, REAL(xd), int1k(rolle, "kal_spalte: rolle"), fu, REAL(out), fehlt);
    if (st == SL_ESMALL) approx_fehler(&cx);
    finish(&cx, st, np);
    for (i = 0; i < n; i++) nf += fehlt[i];
    if (fu != SL_FUELL_NULL && (fu == SL_FUELL_KEINE || nf == 0 || nf == n)) { UNPROTECT(np); return x; }
    if (fu == SL_FUELL_LOCF || fu == SL_FUELL_LOCF_NA) {
        SEXP nm = Rf_getAttrib(x, R_NamesSymbol), nn;
        R_xlen_t first = 0, q;
        if (TYPEOF(x) != REALSXP && !(fu == SL_FUELL_LOCF_NA && fehlt[0])) {
            out = PROTECT(Rf_coerceVector(out, TYPEOF(x))); np++;
        }
        if (!Rf_isNull(nm)) {          /* Namen wie v[idx] bis 1.6.6: je Zeile der Name der Quellzeile */
            while (first < n && fehlt[first]) first++;
            nn = PROTECT(Rf_allocVector(STRSXP, n)); np++;
            for (i = 0, q = first; i < n; i++) {
                if (!fehlt[i]) q = i;
                SET_STRING_ELT(nn, i, STRING_ELT(nm, i < first ? first : q));
            }
            Rf_setAttrib(out, R_NamesSymbol, nn);
        }
    } else {
        DUPLICATE_ATTRIB(out, x);
    }
    UNPROTECT(np);
    return out;
}

/* Perioden je Jahr (zaehlt NULL oder integer/logical der Laenge n) */
SEXP C_sl_kal_ppy(SEXP day, SEXP zaehlt, SEXP regel)
{
    sl_ctx cx;
    R_xlen_t n;
    double ppy = 0;
    int st;
    need_real(day, "kal_ppy: day");
    n = XLENGTH(day);
    if (!Rf_isNull(zaehlt) && ((TYPEOF(zaehlt) != INTSXP && TYPEOF(zaehlt) != LGLSXP) || XLENGTH(zaehlt) != n))
        bad("kal_ppy: zaehlt");
    ctx_init(&cx);
    st = sl_kal_ppy(&cx, n, REAL(day), Rf_isNull(zaehlt) ? 0 : (int64_t) XLENGTH(zaehlt),
                    Rf_isNull(zaehlt) ? NULL : INTEGER(zaehlt), int1k(regel, "kal_ppy: regel"), &ppy);
    finish(&cx, st, 0);
    return Rf_ScalarReal(ppy);
}

/* Tage der Pfade ab start */
SEXP C_sl_kal_pfadtage(SEXP n, SEXP start, SEXP daten)
{
    sl_ctx cx;
    double nn = num1(n, "kal_pfadtage: n");
    int st;
    SEXP out;
    if (!(nn >= 0) || nn > 4.5e15) bad("kal_pfadtage: n");
    if (!Rf_isNull(daten) && TYPEOF(daten) != REALSXP) bad("kal_pfadtage: daten");
    out = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) nn));
    ctx_init(&cx);
    st = sl_kal_pfadtage(&cx, (int64_t) nn, num1(start, "kal_pfadtage: start"),
                         Rf_isNull(daten) ? 0 : (int64_t) XLENGTH(daten), Rf_isNull(daten) ? NULL : REAL(daten),
                         REAL(out));
    finish(&cx, st, 1);
    UNPROTECT(1);
    return out;
}

/* Ausfuehrungszeilen (seit 1.7.0): handel NULL oder logical/integer der Laenge n * k (Handelstage je Spalte), rows NULL
 * (1 ... n) oder double (Zeilen), lag double >= 0 -> Zeilen (integer, n + 1 = nach dem Ende), Laenge m * k */
SEXP C_sl_kal_termin(SEXP handel, SEXP n, SEXP k, SEXP rows, SEXP lag)
{
    sl_ctx cx;
    double nn = num1(n, "kal_termin: n"), kk = num1(k, "kal_termin: k"), lg = num1(lag, "kal_termin: lag");
    int64_t *ri = NULL, *eff, m, i;
    int st;
    if (!(nn >= 0) || nn > 2e9 || !(kk >= 0) || kk > 2e9 || !(lg >= 0) || lg > 9e15) bad("kal_termin: n, k, lag");
    if (!Rf_isNull(handel) && ((TYPEOF(handel) != INTSXP && TYPEOF(handel) != LGLSXP) ||
                               XLENGTH(handel) != (R_xlen_t) (nn * kk)))
        bad("kal_termin: handel");
    if (Rf_isNull(rows)) {
        m = (int64_t) nn;
    } else {
        need_real(rows, "kal_termin: rows");
        m = XLENGTH(rows);
        ri = (int64_t *) R_alloc((size_t) (m > 0 ? m : 1), sizeof(int64_t));
        for (i = 0; i < m; i++) {
            if (!(REAL(rows)[i] >= 1 && REAL(rows)[i] <= nn)) bad("kal_termin: rows");
            ri[i] = (int64_t) REAL(rows)[i];
        }
    }
    const int64_t ne = m * (int64_t) kk > 0 ? m * (int64_t) kk : 1;   /* Platz von eff */
    eff = (int64_t *) R_alloc((size_t) ne, sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_termin(&cx, (int64_t) nn, (int64_t) kk, Rf_isNull(handel) ? 0 : (int64_t) XLENGTH(handel),
                       Rf_isNull(handel) ? NULL : INTEGER(handel), m, ri, (int64_t) lg, ne, eff);
    finish(&cx, st, 0);
    return idx_vec(eff, m * (int64_t) kk, -1);
}

/* Kalenderraster einer Stufenreihe (seit 1.7.0): day (n), X (n * k Werte spaltenweise), k -> list(zeile (1-basiert),
 * Spalten (Liste von k Vektoren auf dem Raster), tage (Rastertage)); NULL: kein Raster (Tage nicht streng steigend oder
 * zu lang) */
SEXP C_sl_kal_raster(SEXP day, SEXP X, SEXP k)
{
    sl_ctx cx;
    R_xlen_t i, j, n;
    double kk = num1(k, "kal_raster: k");
    int64_t g = 0, *zl;
    double *xg;
    int st;
    SEXP res, zv, sp, tg;
    need_real(day, "kal_raster: day");
    need_real(X, "kal_raster: X");
    n = XLENGTH(day);
    if (!(kk >= 0) || kk > 1e6 || (double) XLENGTH(X) != (double) n * kk) bad("kal_raster: X");
    zl = (int64_t *) R_alloc((size_t) (n > 0 ? n : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_kal_raster(&cx, (int64_t) n, REAL(day), (int64_t) kk, 0, NULL, &g, zl, 0, NULL, 0, NULL);
    finish(&cx, st, 0);
    if (g < 0) return R_NilValue;
    const int64_t nxg = g * (int64_t) kk > 0 ? g * (int64_t) kk : 1;   /* Platz von xg */
    xg = (double *) R_alloc((size_t) nxg, sizeof(double));
    tg = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) g));
    ctx_init(&cx);
    st = sl_kal_raster(&cx, (int64_t) n, REAL(day), (int64_t) kk, XLENGTH(X), REAL(X), &g, NULL, nxg, xg, XLENGTH(tg),
                       REAL(tg));
    finish(&cx, st, 1);
    zv = PROTECT(Rf_allocVector(REALSXP, n));
    for (i = 0; i < n; i++) REAL(zv)[i] = (double) zl[i];
    sp = PROTECT(Rf_allocVector(VECSXP, (R_xlen_t) kk));
    for (j = 0; j < (R_xlen_t) kk; j++) {
        SEXP c = Rf_allocVector(REALSXP, (R_xlen_t) g);
        SET_VECTOR_ELT(sp, j, c);
        if (g > 0) memcpy(REAL(c), xg + (int64_t) j * g, sizeof(double) * (size_t) g);
    }
    res = PROTECT(Rf_allocVector(VECSXP, 3));
    SET_VECTOR_ELT(res, 0, zv);
    SET_VECTOR_ELT(res, 1, sp);
    SET_VECTOR_ELT(res, 2, tg);
    UNPROTECT(4);
    return res;
}

/* ── Datenaufbereitung (R/kon_data_prep.R) ── */

/* Kalender von series_align: art (0 day, 1 union, 2 intersect), Tage aller Quellen aneinandergehaengt (tage, double)
 * mit len Tagen je Quelle (double), lo, hi */
SEXP C_sl_kal_kalender(SEXP art, SEXP len, SEXP tage, SEXP lo, SEXP hi)
{
    sl_ctx cx;
    R_xlen_t q, nq;
    int64_t *ln, m, tot = 0;
    int st, a = int1k(art, "kal_kalender: art");
    double l = num1(lo, "kal_kalender: lo"), h = num1(hi, "kal_kalender: hi");
    SEXP out;
    need_real(len, "kal_kalender: len");
    need_real(tage, "kal_kalender: tage");
    nq = XLENGTH(len);
    ln = (int64_t *) R_alloc((size_t) (nq > 0 ? nq : 1), sizeof(int64_t));
    for (q = 0; q < nq; q++) { ln[q] = (int64_t) REAL(len)[q]; tot += ln[q]; }
    if (tot != XLENGTH(tage)) bad("kal_kalender: len");
    ctx_init(&cx);
    st = sl_kal_kalender(&cx, a, nq, ln, XLENGTH(tage), REAL(tage), l, h, 0, NULL, &m);
    finish(&cx, st, 0);
    out = PROTECT(Rf_allocVector(REALSXP, (R_xlen_t) m));
    ctx_init(&cx);
    st = sl_kal_kalender(&cx, a, nq, ln, XLENGTH(tage), REAL(tage), l, h, XLENGTH(out), REAL(out), &m);
    finish(&cx, st, 1);
    out = PROTECT(Rf_xlengthgets(out, (R_xlen_t) m));
    UNPROTECT(2);
    return out;
}

}  /* extern "C" */

#include "slc_gka_prep.h"

extern "C" {

static double num1_bad(SEXP x, const char *what)   /* Meldung ueber bad(), anders als num1 */
{
    if (TYPEOF(x) != REALSXP || XLENGTH(x) != 1) bad(what);
    return REAL(x)[0];
}

static int int1(SEXP x, const char *what)
{
    if (TYPEOF(x) != INTSXP || XLENGTH(x) != 1 || INTEGER(x)[0] == NA_INTEGER) bad(what);
    return INTEGER(x)[0];
}

/* ── Kalenderauffuellung: cols (Liste der Spalten ohne date), day (Tage), d0, nd, filled (1-basierte Stelle von
 * .filled in cols oder 0) -> Liste der aufgefuellten Spalten ── */
SEXP C_sl_cal_fill(SEXP cols, SEXP day, SEXP d0, SEXP nd, SEXP filled)
{
    sl_ctx cx;
    R_xlen_t j, k, m, n;
    int64_t *src;
    int fpos, st;
    SEXP out, v, o;
    if (TYPEOF(cols) != VECSXP || TYPEOF(day) != REALSXP) bad("cal_fill: Typen");
    n = XLENGTH(day);
    m = (R_xlen_t) num1_bad(nd, "cal_fill: nd");
    fpos = int1(filled, "cal_fill: filled");
    src = (int64_t *) R_alloc((size_t) (m > 0 ? m : 1), sizeof(int64_t));
    ctx_init(&cx);
    st = sl_cal_index(&cx, n, REAL(day), num1_bad(d0, "cal_fill: d0"), m, src);
    finish(&cx, st, 0);
    out = PROTECT(Rf_allocVector(VECSXP, XLENGTH(cols)));
    for (k = 0; k < XLENGTH(cols); k++) {
        v = VECTOR_ELT(cols, k);
        if (XLENGTH(v) != n) bad("cal_fill: Spaltenlaenge");
        st = SL_OK;
        switch (TYPEOF(v)) {
        case REALSXP:
            o = Rf_allocVector(REALSXP, m); SET_VECTOR_ELT(out, k, o);
            st = sl_cal_fill_real(&cx, m, src, XLENGTH(v), REAL(v), 1, REAL(o));
            break;
        case INTSXP:
            o = Rf_allocVector(INTSXP, m); SET_VECTOR_ELT(out, k, o);
            st = sl_cal_fill_int(&cx, m, src, XLENGTH(v), INTEGER(v), 1, 0, INTEGER(o));
            break;
        case LGLSXP:
            o = Rf_allocVector(LGLSXP, m); SET_VECTOR_ELT(out, k, o);
            st = sl_cal_fill_int(&cx, m, src, XLENGTH(v), LOGICAL(v), 2, k + 1 == fpos ? 1 : 0, LOGICAL(o));
            break;
        case STRSXP:
            o = Rf_allocVector(STRSXP, m); SET_VECTOR_ELT(out, k, o);
            for (j = 0; j < m; j++) SET_STRING_ELT(o, j, src[j] >= 0 ? STRING_ELT(v, src[j]) : NA_STRING);
            break;
        default:
            UNPROTECT(1);
            bad("cal_fill: Spaltentyp");
        }
        if (st != SL_OK) finish(&cx, st, 1);
    }
    UNPROTECT(1);
    return out;
}

/* ── qt/pt auf mehreren Threads ── */

}  /* extern "C" */
