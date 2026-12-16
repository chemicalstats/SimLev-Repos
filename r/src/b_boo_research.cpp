/* r/src/b_boo_research.cpp -- .Call-Hüllen der Rechenarten des Bereichs BOO (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_boo_research.h"

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_boo_research.h), je Rechenart bzw. Unterform
// eine .Call-Huelle mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite
// in R/boo_bootstrap.R, R/boo_planning.R, R/stu_bootstrap.R und R/pz_boo.R). Eigene Uebersetzungseinheit neben
// b_boo.cpp, damit die Einheit der Bootstrap-Rechnung unveraendert bleibt.
// ---------------------------------------------------------------------------

// Blocklaenge nach Politis und White von bootstrap_block_length und .pw_block (op 31): x = X (T x k, spaltenweise),
// umformung 0 keine / 1 Betrag / 2 Quadrat der Abweichung vom Mittel, endlich 0/1 (nur endliche Werte je Spalte) -> out
// 2 k (je Spalte stationary, circular; rv_block_length)
extern "C" SEXP C_boo_block_length(SEXP s_x, SEXP s_T, SEXP s_k, SEXP s_umformung, SEXP s_endlich, SEXP s_nout) {
  return sl::rv_call("boo_block_length", 31, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {sl::as_double(s_T), sl::as_double(s_k), sl::as_double(s_umformung),
        sl::as_double(s_endlich)};
    return simlev::rv_op_31(nx, x, 4, par, nout, out, nullptr);
  });
}

// Wahrscheinlichkeit mit Gewichten von bootstrap_probability (op 33 Form 0): x = (v (n1, 1/0/NA), w (n2)), richtung
// 0..2 (ohne Wirkung), intervall 0/1 (Wilson-Intervall 95 % dahinter) -> out 6 bzw. 8 (rv_wprob_v, rv_wilson)
extern "C" SEXP C_boo_wprob(SEXP s_x, SEXP s_n1, SEXP s_n2, SEXP s_richtung, SEXP s_intervall, SEXP s_nout) {
  return sl::rv_call("boo_wprob", 33, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[5] = {0, sl::as_double(s_n1), sl::as_double(s_n2), sl::as_double(s_richtung),
        sl::as_double(s_intervall)};
    return simlev::rv_op_33(nx, x, 5, par, nout, out, nullptr);
  });
}

// Gepaarter Vergleich von summary() einer Studie (op 33 Form 1): x = (a, b, w je n1), n2 = n1, richtung 0 groesser / 1
// kleiner / 2 neutral, intervall 0/1 (Wilson-Intervall 95 % dahinter) -> out 10 bzw. 12 (rv_wprob_paired, rv_wilson)
extern "C" SEXP C_boo_wprob_paired(SEXP s_x, SEXP s_n1, SEXP s_n2, SEXP s_richtung, SEXP s_intervall, SEXP s_nout) {
  return sl::rv_call("boo_wprob_paired", 33, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[5] = {1, sl::as_double(s_n1), sl::as_double(s_n2), sl::as_double(s_richtung),
        sl::as_double(s_intervall)};
    return simlev::rv_op_33(nx, x, 5, par, nout, out, nullptr);
  });
}

// Effektive Stichprobengroesse von .calculate_ess (op 42): x = (q (nq), d (nd)), method 0..14 (Verfahren), n, tm 0/1
// (mit Uebergangsmatrix) -> out 1 (rv_ess)
extern "C" SEXP C_boo_ess(SEXP s_x, SEXP s_method, SEXP s_n, SEXP s_nq, SEXP s_nd, SEXP s_tm, SEXP s_nout) {
  return sl::rv_call("boo_ess", 42, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[5] = {sl::as_double(s_method), sl::as_double(s_n), sl::as_double(s_nq), sl::as_double(s_nd),
        sl::as_double(s_tm)};
    return simlev::rv_op_42(nx, x, 5, par, nout, out, nullptr);
  });
}

// Gewichte w / sum(w) * length(w) (op 56 Art 0) -> out nx
extern "C" SEXP C_boo_weights(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("boo_weights", 56, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {0};
    return simlev::rv_boot_0(nx, x, 1, par, nout, out);
  });
}

// Versuche von bootstrap() (op 56 Art 1): x = (Versuche (n), Erfolg 1/0 (n)) -> out 5 (Versuche, Erfolge, ungueltige,
// Anteil, Prozent)
extern "C" SEXP C_boo_tries(SEXP s_x, SEXP s_n, SEXP s_nout) {
  return sl::rv_call("boo_tries", 56, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {1, sl::as_double(s_n)};
    return simlev::rv_boot_1(nx, x, 2, par, nout, out);
  });
}

// haeufigste Laenge, bei Gleichstand die kleinste (op 56 Art 2) -> out 1
extern "C" SEXP C_boo_mode_len(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("boo_mode_len", 56, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {2};
    return simlev::rv_boot_2(nx, x, 1, par, nout, out);
  });
}

// automatische Blocklaenge von .resolve_auto (op 56 Art 5): x = Bruttorenditen (T x k, spaltenweise), spalte 0
// stationary / 1 circular -> out 1
extern "C" SEXP C_boo_auto_block(SEXP s_x, SEXP s_T, SEXP s_k, SEXP s_spalte, SEXP s_nout) {
  return sl::rv_call("boo_auto_block", 56, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[4] = {5, sl::as_double(s_T), sl::as_double(s_k), sl::as_double(s_spalte)};
    return simlev::rv_boot_5(nx, x, 4, par, nout, out);
  });
}

// Stichprobenmittel (Mittelregel; Drift garch) (op 56 Art 6) -> out 1
extern "C" SEXP C_boo_mean_sample(SEXP s_x, SEXP s_nout) {
  return sl::rv_call("boo_mean_sample", 56, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[1] = {6};
    return simlev::rv_boot_6(nx, x, 1, par, nout, out);
  });
}

// Pruefung des Verfahrens reset (op 56 Art 7, sl_boot_reset_check): x = Bruttorenditen (n x k, spaltenweise) -> out 3
// (Code, Zeile, Spalte)
extern "C" SEXP C_boo_reset_check(SEXP s_x, SEXP s_n, SEXP s_k, SEXP s_nout) {
  return sl::rv_call("boo_reset_check", 56, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[3] = {7, sl::as_double(s_n), sl::as_double(s_k)};
    return simlev::rv_boot_7(nx, x, 3, par, nout, out);
  });
}

// bootstrap_pooled (op 62 Art 4): x = Laendergewichte (nc) oder leer, years, ppy, periods und L (NaN = nicht gesetzt)
// -> out nc + 2 (L, Pfadlaenge, Laendergewichte / Summe)
extern "C" SEXP C_boo_pooled_setup(SEXP s_x, SEXP s_nc, SEXP s_years, SEXP s_ppy, SEXP s_periods, SEXP s_L,
                                   SEXP s_nout) {
  return sl::rv_call("boo_pooled_setup", 62, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[6] = {4, sl::as_double(s_nc), sl::as_double(s_years), sl::as_double(s_ppy),
        sl::as_double(s_periods), sl::as_double(s_L)};
    return simlev::rv_tsp_4(nx, x, 6, par, nout, out);
  });
}
