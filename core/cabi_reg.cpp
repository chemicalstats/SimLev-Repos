/* core/cabi_reg.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich REG (Rahmen core/cabi_iho.h) */
#include "cabi_iho.h"
#include "slk_iho_core.h"
#include "slk_gnu_research.h"
#include "slk_reg_research.h"

/* HMM-EM aus einem Startwert (seit 1.5.0; slk_reg_research.h, hmm_em): X Tn x d, mu k x d, S d x d x k, A k x k
 * (an Ort und Stelle), p0 (k), filt, smooth, lB (Tn x k) -> *status 0 oder 1 (Fehler: Startwert verwerfen), *ll, *iter,
 * seit 1.7.0 *abbruch (1 = die Schleife endete an der Abbruchschranke). Längen hinter dem Feld: n_X (Tn d), n_mu (k d),
 * n_S (d d k), n_A (k k), n_p0 (k), n_ridge (d d), cap_filt, cap_smooth, cap_lB (mindestens Tn k); geprüft im Kern */
SIMLEV_C_EXPORT int simlev_c_hmm_em(const double* X, int64_t n_X, int64_t Tn, int64_t d, int64_t k, double* mu,
                                    int64_t n_mu, double* S, int64_t n_S, double* A, int64_t n_A, double* p0,
                                    int64_t n_p0, int64_t n_iter, double tol, const double* ridge, int64_t n_ridge,
                                    double* filt, int64_t cap_filt, double* smooth, int64_t cap_smooth, double* lB,
                                    int64_t cap_lB, int32_t* status, double* ll, int64_t* iter, int32_t* abbruch) {
    return cabi::run([&] {
        if (Tn < 1 || d < 1 || k < 1 || d > INT_MAX || k > INT_MAX || n_iter < INT_MIN || n_iter > INT_MAX)
            cabi::badcall("hmm_em: Abmessungen passen nicht");
        int it = 0, ab = 0;
        *status = simlev::hmm_em(Tn, (int) d, (int) k, n_X, X, n_mu, mu, n_S, S, n_A, A, n_p0, p0, (int) n_iter,
                                 tol, n_ridge, ridge, ll, cap_filt, filt, cap_smooth, smooth, cap_lB, lB, &it, &ab);
        *iter = it;
        *abbruch = ab;
    });
}

/* Rechenarten des Bereichs, je Rechenart bzw. Unterform eine Funktion mit
 * benannten Argumenten (Kern in core/slk_reg_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem
 * Feld: n_x, cap_out (Laenge von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Auswahl von regime_states (op 43): x = (M (T x m), Enden (T), Tage (nd)), art 0 Spalte / 1 max.col, spalte, lag ->
 * out nd + 1 (Werte, Merker Treffer; regime_pick) */
SIMLEV_C_EXPORT int simlev_c_reg_regime_pick(const double* x, int64_t n_x, double T, double m, double nd, double art,
                                             double spalte, double lag, double* out, int64_t cap_out) {
    const double par[6] = {T, m, nd, art, spalte, lag};
    return cabi::rv_run("reg_regime_pick", 43, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_43(n_x, x, 6, par, cap_out, out, nullptr); });
}

/* Mindestzahl der Perioden von regime_hmm (op 44 Form 1): T, d Spalten, k Zustaende -> out 3 (Mindestzahl, Zahl der
 * Parameter, Merker weniger als 10 Datenwerte je Parameter; hmm_mindest) */
SIMLEV_C_EXPORT int simlev_c_reg_hmm_mindest(double T, double d, double k, double* out, int64_t cap_out) {
    const double par[4] = {1, T, d, k};
    return cabi::rv_run("reg_hmm_mindest", 44, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_op_44(0, nullptr, 4, par, cap_out, out, nullptr); });
}

/* ridge und Fenster von regime_hmm (op 44): x = X (T x d), ppy -> out d d + 1 bzw. d d + 3 (ridge, Fenster, loglik und
 * BIC des Modells mit einem Zustand; hmm_prep) */
SIMLEV_C_EXPORT int simlev_c_reg_hmm_prep(const double* x, int64_t n_x, double T, double d, double ppy, double* out,
                                          int64_t cap_out) {
    const double par[3] = {T, d, ppy};
    return cabi::rv_run("reg_hmm_prep", 44, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_44(n_x, x, 3, par, cap_out, out, nullptr); });
}

/* Ordnung der Zustaende und Kennzahlen von regime_hmm (op 45): x = (mu (k x d), S (d x d x k), A (k x k), p0 (k),
 * smoothed (T x k)), ppy, ll -> out k + k k + 2 k d + 3 k + 1 (hmm_order) */
SIMLEV_C_EXPORT int simlev_c_reg_hmm_order(const double* x, int64_t n_x, double T, double d, double k, double ppy,
                                           double ll, double* out, int64_t cap_out) {
    const double par[5] = {T, d, k, ppy, ll};
    return cabi::rv_run("reg_hmm_order", 45, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_45(n_x, x, 5, par, cap_out, out, nullptr); });
}

/* Startwert des HMM (op 47): x = (X (T x d), Klassen (T, nur art 0), ridge (d x d)), win, art 0 Klassen / 1 Rang -> out
 * k d + d d k + k k + 1 (hmm_init) */
SIMLEV_C_EXPORT int simlev_c_reg_hmm_init(const double* x, int64_t n_x, double T, double d, double k, double win,
                                          double art, double* out, int64_t cap_out) {
    const double par[5] = {T, d, k, win, art};
    return cabi::rv_run("reg_hmm_init", 47, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_op_47(n_x, x, 5, par, cap_out, out, nullptr); });
}

/* Laeufe von TRUE mit Laenge >= min_run wie rle (op 58 Art 7) -> out 1 + 3 nx (Zahl m, Anfaenge, Enden, Laengen) */
SIMLEV_C_EXPORT int simlev_c_reg_runs(const double* x, int64_t n_x, double min_run, double* out, int64_t cap_out) {
    const double par[2] = {7, min_run};
    return cabi::rv_run("reg_runs", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_7(n_x, x, 2, par, cap_out, out); });
}

/* Viterbi-Pfad aus lB, log(A), log(p0) (op 58 Art 9): x = (lB (T x k), A (k x k), p0 (k)) -> out T + 1 (Pfad, Merker
 * NA/NaN) */
SIMLEV_C_EXPORT int simlev_c_reg_viterbi(const double* x, int64_t n_x, double T, double k, double* out,
                                         int64_t cap_out) {
    const double par[3] = {9, T, k};
    return cabi::rv_run("reg_viterbi", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_9(n_x, x, 3, par, cap_out, out); });
}

/* which.max (op 58 Art 10; 1-basiert, 0 = kein Wert) -> out 1 */
SIMLEV_C_EXPORT int simlev_c_reg_which_max(const double* x, int64_t n_x, double* out, int64_t cap_out) {
    const double par[1] = {10};
    return cabi::rv_run("reg_which_max", 58, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_dep_10(n_x, x, 1, par, cap_out, out); });
}
