/* core/slc_gfe_boot.cpp – rollierende Volatilität für die Bootstrap-Verfahren (SimLev core)
 * Inhalt:     sl_rolling_vol (Fenster in Zeilen), sl_rolling_vol_days (Fenster in Kalendertagen); ohne Zufall.
 * Verfahren:  je Fenster zwei Durchgänge (korrigierter Zweipass, seit 1.6.5); seit 1.7.0 fehlend, wenn ein Wert im
 *             Fenster nicht endlich ist.
 * Quellen:    Chan, T. F., Golub, G. H., LeVeque, R. J. (1983). Algorithms for computing the sample
 *               variance: analysis and recommendations. The American Statistician 37(3), 242–247
 *               (korrigierter Zweipass der rollierenden Volatilität, seit 1.6.5).
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 */
#include "slc_gkx_internal.h"
#include "slc_gfe_boot.h"
#include "slk_gnu_la.h"

#include <float.h>
#include <stdlib.h>
#include <string.h>
#include "slc_gel_elem.h"

static constexpr auto ROLLVOL_TAGE_MAX = 1e9;
static constexpr auto ROLLVOL_TAGE_MIN = 1.0;
static constexpr int64_t ROLLVOL_POLL_WERTE = (int64_t) 1 << 22;   /* Abbruchpruefung je ~4 Mio. Fensterwerte (einige ms) */
typedef struct { double x; int pos; int32_t id; } evt_rand;

/* ── ohne Zufall ── */

/* Volatilität der Zeilen s ... i (Nettorenditen x - 1) in zwei Durchgängen: Mittel, dann die Summe der
 * Abweichungsquadrate mit Korrekturglied (korrigierter Zweipass, Chan, Golub, LeVeque 1983); seit 1.7.0 fehlend,
 * wenn ein Wert im Fenster nicht endlich ist (bis 1.6.6 still 0) */
static double roll_vol_span(const double *x, int64_t s, int64_t i)
{
    const int64_t cnt = i - s + 1;
    slc_sum sum = 0.0, sd = 0.0, sq = 0.0;   /* Mittel ohne Korrekturschritt: das Chan-Glied korrigiert */
    double m, q;
    int64_t j;
    for (j = s; j <= i; j++) if (!isfinite(x[j])) return slc_na_real();
    if (cnt <= 1) return 0.0;
    for (j = s; j <= i; j++) sum += x[j] - 1.0;
    m = sum / (double) cnt;
    for (j = s; j <= i; j++) { const double d = (x[j] - 1.0) - m; sd += d; sq += d * d; }
    q = (sq - sd * sd / (double) cnt) / (double) (cnt - 1);
    return sqrt(q > 0.0 ? q : 0.0);
}

/* seit 1.6.5: je Fenster zwei Durchgänge statt laufender Summen mit Abziehen
 * (bis 1.6.4 Auslöschung in sq - cnt m^2: Geldmarkt-artige Reihen bis 7e-11, nach Ausreißern dauerhaft
 * bis 5e-10 relativ daneben); Aufwand n * window statt n */
int sl_rolling_vol(sl_ctx *cx, int64_t n, const double *x, int window, double *vol)
{
    int64_t i, w;
    if (window <= 0) return sl_fail(cx, SL_EARG, "window muss positiv sein");
    int64_t arbeit = 0;                                  /* Fensterwerte seit der letzten Abbruchpruefung */
    w = window > n ? n : window;
    for (i = 0; i < n; i++) {
        const int64_t lo = i + 1 < w ? 0 : i - w + 1;
        vol[i] = roll_vol_span(x, lo, i);
        if ((arbeit += i - lo + 1) >= ROLLVOL_POLL_WERTE) { arbeit = 0; if (sl_interrupted(cx)) return SL_EINTR; }
    }
    return SL_OK;
}

/* seit 1.6.5: Fenster in Kalendertagen; Zeile i umfasst die Zeilen j <= i mit
 * day[j] > day[i] - days (day aufsteigend, z. B. Tage seit 1970-01-01) */
int sl_rolling_vol_days(sl_ctx *cx, int64_t n, const double *x, const double *day, double days, double *vol)
{
    int64_t i, s = 0;
    if (!(days >= ROLLVOL_TAGE_MIN && days <= ROLLVOL_TAGE_MAX)) return sl_fail(cx, SL_EARG, "days muss eine Zahl >= 1 sein");
    for (i = 0; i < n; i++) {
        if (!isfinite(day[i]) || (i > 0 && !(day[i] > day[i - 1])))
            return sl_fail(cx, SL_EARG, "interner Fehler: Datum der Zeilen nicht streng aufsteigend");
    }
    int64_t arbeit = 0;                                  /* Fensterwerte seit der letzten Abbruchpruefung */
    for (i = 0; i < n; i++) {
        while (s < i && !(day[s] > day[i] - days)) s++;
        vol[i] = roll_vol_span(x, s, i);
        if ((arbeit += i - s + 1) >= ROLLVOL_POLL_WERTE) { arbeit = 0; if (sl_interrupted(cx)) return SL_EINTR; }
    }
    return SL_OK;
}
