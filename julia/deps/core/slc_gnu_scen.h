/* core/slc_gnu_scen.h – gemeinsame Hilfen der Szenariokerne: Arbeitsspeicher und Teilmatrix (SimLev core, seit 1.7.0)
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/dep_fuzz.R, scen_fuzz.R und ep_fuzz.R (gegen R 1.6.6), copula_fuzz.R,
 *             vine_fuzz.R und der Katalog (planung, copula, vine).
 *
 * Inhalt:     sub_mat.
 */
#ifndef SLC_GNU_SCEN_H
#define SLC_GNU_SCEN_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

#ifdef __cplusplus
}
#endif


#ifdef __cplusplus
#include <float.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
namespace {
/* Arbeitsspeicher mit Freigabe am Ende des Aufrufs */
struct Mem {
    void *p[32];
    int n = 0;
    void *get(size_t b) { if (n >= 32) return NULL; void *q = malloc(b ? b : 1); if (q) p[n++] = q; return q; }
    double *d(int64_t m) { return (double *) get((size_t) (m > 0 ? m : 1) * sizeof(double)); }
    ~Mem() { for (int i = 0; i < n; i++) free(p[i]); }
};
/* Teilmatrix R[a, b] (k x k spaltenweise; a, b 0-basierte Indizes) */
inline void sub_mat(const double *R, int k, int na, const int *a, int nb, const int *b, double *out)
{
    for (int j = 0; j < nb; j++) for (int i = 0; i < na; i++) out[(size_t) j * na + i] = R[(size_t) b[j] * k + a[i]];
}
}  // namespace
#endif

#endif
