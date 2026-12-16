/* core/slc_por_pf.h – Portfolio-Schätzer: Kovarianz, Risikoparität, HRP, CPCV-Masken (SimLev core, seit 1.7.0)
 * Zweck:      Kovarianzschätzer (.opt_cov: sample, ledoit_wolf, ewma, denoise, gerber, gerber_a1), Risikoparität mit
 *             Budgets (.risk_parity), Hierarchical Risk Parity (.hrp) und die Test-/Trainingsmasken einer Aufteilung von
 *             portfolio_cpcv an je einer Stelle für R, Python und Julia (bis 1.6.6 je Sprache eine Fassung in
 *             por_optimize.R/.py/.jl). Prüfungen, Namen, Meldungstexte und Ergebnisobjekte bleiben in den Sprachen; die
 *             Kennzahlen (.opt_summary, portfolio_risk_contributions, CPCV) rechnet (por_cvar_hist, por_cdar_hist, por_opt_summary, por_risk_contrib, por_cpcv_metrics, por_cpcv_summary).
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Matrizen spaltenweise. Datenabhängige
 *             Meldungen kommen als Code bzw. Zähler zurück (die Sprache setzt den Text an der bisherigen Stelle);
 *             Fehler der Bausteine (sl_r_cov, sl_eigen_sym, sl_solve_spd) mit Status und Text des Bausteins.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/pf_fuzz.R (gegen R 1.6.6) und der Katalog (optimierung).
 */
#ifndef SLC_POR_PF_H
#define SLC_POR_PF_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Kovarianzschätzer (.opt_cov): R T x N; type 1 sample, 2 ledoit_wolf, 3 ewma, 4 denoise, 5 gerber, 6 gerber_a1;
 * S N x N = Schätzer * scale. *code: 0, 1 = Ledoit-Wolf nicht definiert (d^2 nicht > 0), 2 = NA in if (!all(pos)),
 * 3 = NA in if (sum(pos) > 0) (beide denoise; R: Fehler „missing value where TRUE/FALSE needed“), 4 = Fehler eines
 * Bausteins (cov, eigen; Text in cx->msg, Status SL_OK, damit die Sprache vorher die Warnungen ausgibt). warn[0..nwmax-1]:
 * Warnstellen von cov2cor in Reihenfolge (1 = cov2cor(S), 2 = cov2cor(C2), beide denoise), *nwarn deren Zahl.
 * Längen: n_R = T N, cap_S mindestens N N (falsch: interner Fehler). */
int sl_pf_cov(sl_ctx *cx, int64_t T, int64_t N, int64_t n_R, const double *R, int type, double scale, int64_t cap_S,
              double *S, int *code, int *warn, int nwmax, int *nwarn) SL_NOTHROW;
/* Risikoparität (.risk_parity): S N x N, b N; w N. *code: 0, 1 = NA in der Bedingung der Schrittweitensuche (while),
 * 2 = NA im Abbruchtest (if) (R: Fehler „missing value where TRUE/FALSE needed“), 4 = Fehler von solve (Text in
 * cx->msg, Status SL_OK); nwarn[0] 1, wenn ein Diagonalwert negativ ist
 * (sqrt(diag(S))), nwarn[1] Zahl der log-Aufrufe mit NaN (R: „NaNs produced“). Längen: n_S = N N, n_b = N,
 * cap_nwarn mindestens 2 (falsch: interner Fehler). */
int sl_pf_risk_parity(sl_ctx *cx, int N, int64_t n_S, const double *S, int64_t n_b, const double *b, double *w,
                      int *code, int64_t cap_nwarn, int64_t *nwarn) SL_NOTHROW;
/* Hierarchical Risk Parity (.hrp): S N x N (N >= 2); w N. *nwarn: 1, wenn cov2cor warnt; *code 1 = nicht endlicher
 * Abstand (R: Fehler von stats::hclust, arg 10). Länge: n_S = N N (falsch: interner Fehler). */
int sl_pf_hrp(sl_ctx *cx, int N, int64_t n_S, const double *S, double *w, int *nwarn, int *code) SL_NOTHROW;
/* Masken einer Aufteilung von portfolio_cpcv: grp T Gruppennummern, combo k Testgruppen; test/train T (0/1); purge
 * Perioden vor jedem Testblock, max(purge, embargo) danach aus dem Training. grp, test, train bei T > 0 und combo bei
 * k > 0 nicht NULL (sonst interner Fehler). */
int sl_pf_cpcv_masks(sl_ctx *cx, int64_t T, const int32_t *grp, int k, const int32_t *combo, int64_t purge,
                     int64_t embargo, unsigned char *test, unsigned char *train) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
