// src/indicator_core.cpp
// .Call-Huellen der Indikatorbibliothek (seit 1.6.6; Rechnung in src/indicator_core_impl.h, kanonisch in
// core/, Kopie ueber core/sync.py). Wandelt nur die R-Objekte um; die Pruefung der Argumente mit den Meldungen macht
// .ind_call (R/indicators.R) vorher, Fehler hier sind interne Fehler.
//
//   C_ind_mask(x, filled, day, mode)          Handelstage einer Spalte -> list(mask (logisch; NULL bei mode 0 = Vektor),
//                                             counts (5), ppy)
//   C_ind_run(fam, method, X, trading, day, par, n_out)
//                                             Methode auf der Matrix X (m x k) -> list(out (m x n_out), info (4; seit 1.6.6
//                                             mit Zeilen ohne Schwankung))
//   C_sig_cond(x, handel, n, ppy, threshold, band, lag, tol)
//                                             (seit 1.6.7, indicator_signal.h) Signale von signal_volatility -> list(buy, sell)
//   C_ind_rotvol(x, handel, n)                (seit 1.6.7) Schwankung der Rotation -> list(vol, neg)
#include "simlev_capi.h"

// Sicht des Bestands (roll_mean_core, roll_cov_core) auf einen Abschnitt; Ergebnis ist ein R-Vektor
#define SIMLEV_IND_VIEW(p, n) (sl::NumVec{R_NilValue, const_cast<double*>(p), (R_xlen_t) (n)})
#define SIMLEV_IND_PTR(r) (REAL(r))
// research_core_impl.h (eingebunden von indicator_core_impl.h) nur fuer roll_mean_core, roll_max_core, roll_cov_core: die
// uebrigen statischen Kerne bleiben hier ungenutzt (ohne Warnung)
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "indicator_core_impl.h"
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

// seit 1.6.7 mit s_regel (0 oder Bits HANDEL_WERT, HANDEL_POSITIV der Zusatzregel)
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
    simlev::ind::trading_mask(x.ptr, m, s_filled == R_NilValue ? nullptr : (filled.empty() ? &leer : filled.data()),
                              s_day == R_NilValue ? nullptr : day.ptr, mode, regel, ohne ? nullptr : mk.data(), cnt, &ppy);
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

// Gemeinsame Handelstage von k Spalten (seit 1.6.7; trading_mask_gemeinsam): s_n Zeilen; s_X Liste von k Zahlenvektoren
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
    simlev::ind::trading_mask_gemeinsam(s_X == R_NilValue ? nullptr : X.data(), m, k, F.data(), hat.data(),
                                        s_day == R_NilValue ? nullptr : day.ptr, sl::as_int(s_mode),
                                        sl::as_int(s_regel), mk.data());
    SEXP mask = sl::alloc(LGLSXP, m);
    for (R_xlen_t i = 0; i < m; ++i) LOGICAL(mask)[i] = mk[(std::size_t) i];
    return mask;
  });
}

extern "C" SEXP C_ind_run(SEXP s_fam, SEXP s_method, SEXP s_X, SEXP s_trading, SEXP s_day, SEXP s_par, SEXP s_nout) {
  return sl::call([&]() -> SEXP {
    sl::NumVec X = sl::num_vec(s_X), par = sl::num_vec(s_par);
    // seit 1.6.6: s_nout = c(n_out, k) und X als Vektor (m * k Werte, ohne matrix()-Kopie in R);
    // Ausgabe dann bei n_out = 1 als Vektor (ohne Spaltenkopie out[, 1]); sonst wie bisher X als Matrix, n_out einzeln
    const bool vek = Rf_length(s_nout) == 2;
    R_xlen_t m;
    int k, nout;
    if (vek) {
      sl::IntVec nk = sl::int_vec(s_nout);
      nout = nk[0];
      k = nk[1];
      if (k < 1 || X.size() % k != 0) sl::stop("indicator: X passt nicht zu k");
      m = X.size() / k;
    } else {
      SEXP dim = Rf_getAttrib(s_X, R_DimSymbol);
      if (Rf_length(dim) != 2) sl::stop("indicator: X muss eine Matrix sein");
      m = INTEGER(dim)[0];
      k = INTEGER(dim)[1];
      nout = sl::as_int(s_nout);
    }
    if (nout < 1) sl::stop("indicator: n_out ungueltig");
    std::vector<int32_t> tr;
    if (s_trading != R_NilValue) tr = maske(s_trading, m * k, "trading");
    sl::NumVec day = {R_NilValue, nullptr, 0};
    if (s_day != R_NilValue) {
      day = sl::num_vec(s_day);
      if (day.size() != m) sl::stop("indicator: 'day' hat %ld statt %ld Werte", (long) day.size(), (long) m);
    }
    SEXP out_s;
    double* out_p;
    if (vek && nout == 1) {
      sl::NumVec o = sl::new_num(m);
      out_s = o.sexp; out_p = o.ptr;
    } else {
      sl::NumMat o = sl::new_mat((int) m, nout);
      out_s = o.sexp; out_p = o.ptr;
    }
    sl::NumVec info = sl::new_num(4);
    simlev::ind::Call c;
    c.fam = sl::as_int(s_fam); c.method = sl::as_int(s_method);
    c.X = X.ptr; c.m = m; c.k = k;
    static const int32_t leer = 0;   // seit 1.6.6: gueltiger Zeiger auch bei 0 Zeilen
    c.trading = s_trading == R_NilValue ? nullptr : (tr.empty() ? &leer : tr.data());
    c.day = s_day == R_NilValue ? nullptr : day.ptr;
    c.par = par.ptr; c.n_par = (int) par.size();
    c.out = out_p; c.n_out = nout;
    c.info = info.ptr;
    simlev::ind::run(c);
    return sl::named_list("out", out_s, "info", info.sexp);
  });
}

// Seit 1.6.7 (indicator_signal.h): Signale von signal_volatility; handel logisch (n) oder NULL, ppy NaN = Standard der
// Vektorform, lag als Zahl -> list(buy, sell (logisch, n), fehl (Zahl der fehlenden Renditen))
extern "C" SEXP C_sig_cond(SEXP s_x, SEXP s_handel, SEXP s_n, SEXP s_ppy, SEXP s_thr, SEXP s_band, SEXP s_lag,
                           SEXP s_tol) {
  return sl::call([&]() -> SEXP {
    sl::NumVec x = sl::num_vec(s_x);
    const R_xlen_t n = x.size();
    std::vector<int32_t> h;
    if (s_handel != R_NilValue) h = maske(s_handel, n, "handel");
    static const int32_t leer = 0;
    const double lag = sl::as_double(s_lag);
    if (!(lag >= 0 && lag <= 9.0e15)) sl::stop("interner Fehler: sig_cond: lag");
    SEXP b = sl::alloc(LGLSXP, n), s = sl::alloc(LGLSXP, n);
    int64_t nf = 0;
    simlev::ind::sig_volatility(x.ptr, n, s_handel == R_NilValue ? nullptr : (h.empty() ? &leer : h.data()),
                                sl::as_int(s_n), sl::as_double(s_ppy), sl::as_double(s_thr), sl::as_double(s_band),
                                (int64_t) lag, sl::as_double(s_tol), LOGICAL(b), LOGICAL(s), &nf);
    return sl::named_list("buy", b, "sell", s, "fehl", (double) nf);
  });
}

// Seit 1.6.7 (indicator_signal.h): Schwankung einer Anlage fuer tactical_rotation(weighting = "inverse_vol"); handel
// logisch (n) oder NULL -> list(vol (n), neg (Zahl der Kurse < 0))
extern "C" SEXP C_ind_rotvol(SEXP s_x, SEXP s_handel, SEXP s_n) {
  return sl::call([&]() -> SEXP {
    sl::NumVec x = sl::num_vec(s_x);
    const R_xlen_t n = x.size();
    std::vector<int32_t> h;
    if (s_handel != R_NilValue) h = maske(s_handel, n, "handel");
    static const int32_t leer = 0;
    sl::NumVec vol = sl::new_num(n);
    int64_t neg = 0;
    simlev::ind::rot_vol(x.ptr, n, s_handel == R_NilValue ? nullptr : (h.empty() ? &leer : h.data()), sl::as_int(s_n),
                         vol.ptr, &neg);
    return sl::named_list("vol", vol.sexp, "neg", (double) neg);
  });
}
