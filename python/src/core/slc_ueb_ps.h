/* core/slc_ueb_ps.h – Parametersuche (SimLev core, seit 1.7.0)
 * Zweck:      Rasterwerte einer Dimension (.ps_levels), Abbildung gleichverteilter Zahlen auf Werte (.ps_map), Ziehung
 *             des Versuchsplans (.ps_design) und Nachbarschaften im Parameterraum (.ps_neighbours) an je einer Stelle
 *             für R, Python und Julia (bis 1.6.6 je Sprache eine Fassung in param_search.R/.py/.jl, frühere Dateinamen). Prüfungen,
 *             Tabellen, Nebenbedingungen, Gleichheit der Werte (match, unique der Zeilen), Faktorcodes und
 *             Meldungstexte bleiben in den Sprachen; das Plateau rechnet research_vec (op 35).
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Zufall nur in sl_ps_lhs über den
 *             übergebenen Strom.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/ps_fuzz.R (gegen R 1.6.6) und der Katalog (forschung).
 */
#ifndef SLC_UEB_PS_H
#define SLC_UEB_PS_H

#include <stdint.h>

#include "slc.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Rasterwerte wie .ps_levels: kind 1 seq(lower, upper, by = step) (sl_r_seq_by), 2 exp(seq(log(lower), log(upper),
 * length.out = n)), 3 seq(lower, upper, length.out = n) (sl_r_seq_out); integer: round (sl_r_fround(x, 0)); danach
 * unique (erstes Auftreten, -0 == 0). out NULL: *nout = Länge vor unique; sonst stehen in out *nout Plätze bereit,
 * danach *nout = Länge nach unique. typ (nur R): Bit 0/1/2 = lower/upper/step als integer getypt; *rint = 1, wenn
 * base::seq.default ein integer-Ergebnis gibt (round und exp geben double). regel 0 = wie 1.6.6; andere Werte bis zur
 * Korrekturstufe interner Fehler. */
int sl_ps_levels(sl_ctx *cx, double lower, double upper, double step, int64_t n, int kind, int integer, int typ,
                 int regel, double *out, int64_t *nout, int *rint) SL_NOTHROW;
/* .ps_map: kind 0 diskret mit L Werten: out = Stelle min(L, floor(u L) + 1) (1-basiert); kind 1 lower + u (upper -
 * lower), kind 2 exp(log(lower) + u (log(upper) - log(lower))); integer: round. regel wie sl_ps_levels. */
int sl_ps_map(sl_ctx *cx, int64_t m, const double *u, int kind, int64_t L, double lower, double upper, int integer,
              int regel, double *out) SL_NOTHROW;
/* Zufallszahlen des Versuchsplans, U m x p spaltenweise: je Spalte lhs = 1: s = sl_sample(m) (ohne Zurücklegen),
 * dann r = sl_runif(m, 0, 1), U = (s - r) / m; lhs = 0: U = sl_runif(m, 0, 1) (Ziehfolge wie 1.6.6). */
int sl_ps_lhs(sl_ctx *cx, sl_rng *rs, int64_t m, int p, int lhs, double *U) SL_NOTHROW;
/* Rasternachbarn: L n x d Stufen 1..nl[j] (0 = fehlt), radius >= 0 ganzzahlig. Nachbarn von i: alle r, deren Stufen
 * alle vorhanden sind und |L[r, j] - L[i, j]| <= radius je j; Zeilen mit fehlender Stufe ohne Nachbarn; je Punkt
 * aufsteigend, 1-basiert. ptr n + 1 (ptr[0] = 0); idx NULL: nur ptr füllen. Weg wie R 1.6.6: Zellen und
 * (2 radius + 1)^d Versätze, wenn (2 radius + 1)^d <= n und prod(nl) <= 2^52, sonst paarweise (gleiche Mengen). */
int sl_ps_neighbours_grid(sl_ctx *cx, int64_t n, int d, const int32_t *L, const int64_t *nl, double radius,
                          int64_t *ptr, int32_t *idx) SL_NOTHROW;
/* Zufallssuche/LHS: X n x p (Zahlen bzw. Faktorcodes, NA erlaubt). Je Spalte rank (average; NA und NaN zuletzt in
 * ihrer Reihenfolge wie rank(na.last = TRUE)), (r - min) / (max - min), bei max == min r * 0; Abstände wie
 * stats::dist (sl_r_dist, euklidisch); je Punkt die ersten kk = min(k, n) von order(D[i, ]) (stabil, NA zuletzt).
 * idx kk x n (Punkt je Spalte), 1-basiert. */
int sl_ps_neighbours_knn(sl_ctx *cx, int64_t n, int p, const double *X, double k, int32_t *idx) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_UEB_PS_H */
