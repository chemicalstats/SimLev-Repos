/* core/slc_ent_wd.h – Rechnungen der Entnahmephase (SimLev core, seit 1.7.0)
 * Zweck:      Laufzeiten ziehen (.draw_horizon: withdrawal_horizon() je Typ), Monatsraster und Kohorten von
 *             withdrawal_cohorts() und die Periodenwerte der Pfade von withdrawal_paths() an einer Stelle für R, Python
 *             und Julia (bis 1.6.6 je Sprache eine Fassung in withdrawal.R/.py/.jl, frühere Dateinamen). Prüfungen, Meldungen (aus Codes),
 *             Hauptstrom aus dem Startwert, Wahl der Eingabeart und die Ergebnisobjekte bleiben in den Sprachen.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Zufall nur über sl_rng (die Hüllen
 *             rechnen auf einer Kopie des Zustands und schreiben ihn bei Erfolg zurück). Füllen nur über sl_kal_spalte,
 *             Monatsenden über sl_kal_period_last, Quotienten über sl_ret_quot (slc_gre_ret.cpp), Potenzen, Produkte und
 *             kumulierte Produkte über sl_r_pow_rec, sl_r_prod, sl_r_cumprod (wie R). Indizes 1-basiert.
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/entp_fuzz.R und wdp_fuzz.R (gegen R 1.6.6), Katalog (entnahme),
 *             Familie wd.
 */
#ifndef SLC_ENT_WD_H
#define SLC_ENT_WD_H

#include <stdint.h>

#include "slc_gkx_ctx.h"
#include "slc_gzu_rng.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Längen der Felder (alle Funktionen dieses Kopfs): n_<feld> = Zahl der Werte eines Eingabefelds (geprüft auf
 * Gleichheit), cap_<feld> = Platz eines Ausgabefelds (geprüft auf mindestens); ein Feld, das NULL sein darf, hat dann
 * die Länge 0. Falsche Längen und Werte außerhalb der Bereiche: SL_EARG mit Text „interner Fehler: <Funktion>: …“,
 * vor jeder Arbeit und vor jeder Ziehung. */

/* Laufzeittypen von withdrawal_horizon() */
enum { SL_WD_HZ_FIXED = 0, SL_WD_HZ_UNIFORM = 1, SL_WD_HZ_DISCRETE = 2, SL_WD_HZ_NORMAL = 3, SL_WD_HZ_TRIANGULAR = 4,
       SL_WD_HZ_SAMPLE = 5 };

/* Laufzeiten ziehen (.draw_horizon). par 4: min, max, mean bzw. mode, sd (nicht benutzte Werte beliebig); vals nv
 * Jahre (fixed: vals[0]; discrete, sample: die Liste), prob nv Gewichte (nur discrete) oder NULL. rs darf nur bei
 * fixed NULL sein. Ziehungen: uniform, discrete, sample je eine Stichprobe sl_sample(Länge, n, mit Zurücklegen, prob)
 * aus min:max bzw. vals; normal sl_rnorm(n, mean, sd), gerundet wie R's round(), dann auf [min, max] begrenzt;
 * triangular sl_runif(n) (auch bei max == min), Umkehrfunktion der Dreiecksverteilung, gerundet. out n:
 * as.integer(pmax(1, ·)). Längen: n_par = 4 (0 bei NULL), n_prob = nv (0 bei NULL). Bereiche (Umwandlung nach int32):
 * fixed, discrete, sample: jeder benutzte Wert von vals NaN oder <= 2147483647; uniform, normal, triangular: max
 * (par[1]) <= 2147483647; triangular dazu min <= mode <= max (par[0] <= par[2] <= par[1]). */
int sl_wd_draw_horizon(sl_ctx *cx, sl_rng *rs, int type, int64_t n_par, const double *par, int64_t nv,
                       const double *vals, int64_t n_prob, const double *prob, int64_t n, int32_t *out) SL_NOTHROW;

/* Inflation in withdrawal_cohorts(): keine, Spalte als Preisindex-Niveau, Spalte als Rate in Prozent p. a., Zahl */
enum { SL_WD_INFL_KEINE = 0, SL_WD_INFL_NIVEAU = 1, SL_WD_INFL_RATE = 2, SL_WD_INFL_ZAHL = 3 };
/* Codes von sl_wd_monthly (Reihenfolge der Prüfungen wie 1.6.6) */
enum { SL_WD_GUT = 0, SL_WD_MONATSLUECKE = 1, SL_WD_NIVEAU_KURS = 2, SL_WD_NIVEAU_INDEX = 3, SL_WD_RATE_FAKTOR = 4 };

/* Monatsraster der Kohorten (withdrawal_cohorts bis vor die Kohortenbildung). n Zeilen, day aufsteigend und endlich;
 * price, infl (Modus NIVEAU, RATE), cape, brate (je NULL möglich) roh mit n Werten; gefüllt über sl_kal_spalte (LOCF,
 * führende Lücke mit dem ersten Wert; Kurs Rolle kurs, die übrigen Rolle stufe). *ne Monatsenden (letzte Zeile je
 * Kalendermonat), ends (Platz n, 1-basiert); mret, minf (Platz n - 1) Quotienten aufeinanderfolgender Monatsenden von
 * Kurs bzw. Preisindex (keine Inflation: 1; Rate: kumuliert prod (1 + r / 100)^(Tage / 365.25) über alle Zeilen; Zahl:
 * (1 + infl_zahl / 100)^((Monatsende - erstes Monatsende) / 365.25)); mcape, mbrate (Platz n oder NULL) die Werte an
 * den Monatsenden. *code (SL_WD_*): erste Monatslücke (*bad = k: Monatsenden k und k + 1; *jahresdaten = Median der
 * Monatsabstände >= 12), Kurs bzw. Index an einem Monatsende vorhanden, aber nicht endlich oder <= 0 (*bad = Monatsende),
 * Monatsfaktor der Rate nicht endlich oder <= 0; bei code != 0 sind die Ausgaben unvollständig. regel 0 = Regeln von
 * 1.6.6 (andere Werte vorgesehen: interner Fehler). luecke (2 Werte oder NULL): Monatsenden mit fortgeschriebenem Kurs
 * bzw. Index (nur gezählt). Längen: n_price = n, n_infl, n_cape, n_brate je n (0 bei NULL), cap_mret und cap_minf
 * >= n - 1, cap_luecke >= 2 (0 bei NULL); day, ends, mcape, mbrate n. */
int sl_wd_monthly(sl_ctx *cx, int64_t n, const double *day, int64_t n_price, const double *price, int infl_mode,
                  int64_t n_infl, const double *infl, double infl_zahl, int64_t n_cape, const double *cape,
                  int64_t n_brate, const double *brate, int regel, int64_t *ne, int64_t *ends, int64_t cap_mret,
                  double *mret, int64_t cap_minf, double *minf, double *mcape, double *mbrate, int *code, int64_t *bad,
                  int *jahresdaten, int64_t cap_luecke, int64_t *luecke) SL_NOTHROW;
/* Kohorten aus nm Monatsrenditen mret, minf (mcape, mbrate: nm + 1 Werte oder NULL): Starts 1 ... nm (step12: 1, 13,
 * ...), ohne wrap nur Starts mit s + len_m - 1 <= nm; je Kohorte len_m Monate ab s (modulo nm). len_m Vielfaches von
 * mpp; R, I (len_m / mpp) x ns spaltenweise: Produkt je mpp Monate (sl_r_prod; mpp 1: die Werte);
 * C, B (oder NULL) Wert zu Periodenbeginn. *ns, starts (Platz nm). R = NULL: nur ns und starts. Längen: n_minf = nm,
 * n_mcape, n_mbrate = nm + 1 (0 bei NULL; gelesen werden die ersten nm), cap_R, cap_I, cap_C, cap_B >= (len_m / mpp) ns
 * (0 bei NULL; ns aus einem Zähllauf vor der Arbeit); mret nm. */
int sl_wd_cohorts(sl_ctx *cx, int64_t nm, const double *mret, int64_t n_minf, const double *minf, int64_t n_mcape,
                  const double *mcape, int64_t n_mbrate, const double *mbrate, int64_t len_m, int mpp, int step12,
                  int wrap, int64_t *ns, int64_t *starts, int64_t cap_R, double *R, int64_t cap_I, double *I,
                  int64_t cap_C, double *C, int64_t cap_B, double *B) SL_NOTHROW;

/* Periodenwerte der Pfade (withdrawal_paths) */
enum { SL_WD_PFAD_NIVEAU = 0, SL_WD_PFAD_RATE = 1, SL_WD_PFAD_BEGINN = 2 };
/* Ein Pfad v (n Werte) an den Periodenenden ends (ne, 1-basiert, aufsteigend; aus sl_kal_anniv_ends): mode NIVEAU
 * out[k] = v[e(k+1)] / v[e(k)]; RATE wie NIVEAU auf dem Niveau prod (1 + v / 100)^(Tage / 365.25) über die Tage day (n
 * Werte); BEGINN out[k] = v[e(k)]. out ne - 1 Werte; *bad = 1, wenn ein Wert von out nicht endlich oder <= 0 ist (NIVEAU,
 * RATE), sonst 0. day nur bei RATE (sonst NULL möglich). Längen: n_v = n (0 bei NULL), cap_out >= ne - 1. */
int sl_wd_path_periods(sl_ctx *cx, int64_t n, const double *day, int64_t ne, const int64_t *ends, int mode,
                       int64_t n_v, const double *v, int64_t cap_out, double *out, int *bad) SL_NOTHROW;
/* Inflation als Zahl je Periode: f[k] = (1 + infl / 100)^((day_ends[k+1] - day_ends[k]) / 365.25), k < ne - 1.
 * Längen: day_ends ne, cap_f >= ne - 1. */
int sl_wd_infl_const(sl_ctx *cx, int64_t ne, const double *day_ends, double infl, int64_t cap_f,
                     double *f) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif
