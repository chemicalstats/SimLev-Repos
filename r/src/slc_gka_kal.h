/* core/slc_gka_kal.h – Kalender-, Füll- und Haltebausteine (SimLev core, seit 1.7.0)
 * Inhalt:     sl_kal_key, sl_kal_ym, sl_kal_period_last, sl_kal_monat, sl_kal_add_months, sl_kal_seq_month,
 *             sl_kal_anniv_ends, sl_kal_asof, sl_kal_hold, sl_kal_match, sl_kal_spalte, sl_kal_ppy, sl_kal_fenster,
 *             sl_kal_pfadtage, sl_kal_termin, sl_kal_raster, sl_kal_kalender (Umsetzung in slc_gka_kal.cpp).
 * Zweck:      Periodenschlüssel und Periodenenden, Monatsaddition mit und ohne Begrenzung auf das Monatsende, Jahrestage,
 *             as-of-Suche, Halten von Entscheidungszeilen, match() auf Tagen, Füllen einer Spalte und kleine
 *             Kalenderhilfen (Perioden je Jahr, Fenster, Pfadtage, seit 1.7.0 Ausführungszeilen) und der Kalender von
 *             series_align an je einer Stelle für R, Python und Julia (bis 1.6.6 je Sprache eine Fassung:
 *             .date_key/.date_ym, .period_last, .period_ends, .anniv_ends, .add_months, .fill_na, .hold_rows,
 *             .step_series, .date_match). Die Spaltenschritte der Datenaufbereitung stehen in slc_kon_kal.h.
 *             Eingabeprüfung, Meldungen und Ergebnisobjekte bleiben in den Sprachen.
 * Regeln:     eigener SimLev-Code, Regeln von SimLev 1.6.6 (R ist die Referenz). Tage sind Tagesnummern seit
 *             1970-01-01 als double; Kalender proleptisch gregorianisch (sl_r_civil_from_days, Hinnant), ganze Tage
 *             über floor. Indizes 1-basiert wie R. NA = NA_real_ (SLR_NA), fehlend heißt NA oder NaN.
 * Rollen:     sl_kal_spalte ist die einzige Stelle für „wie wird eine Spalte gefüllt“ (Rolle kurs/stufe/ereignis);
 *             seit 1.7.0 übergibt jede Aufrufstelle die Füllung ihres bisherigen Verhaltens; sl_kal_raster legt eine
 *             Spalte mit der Rolle stufe auf alle Kalendertage (Indikatoren und Signale, Fenster in Kalendertagen).
 * Prüfung:    Gleichlauf tests/werkzeuge/gleichlauf/kal_fuzz.R, handel_fuzz.R, folge_fuzz.R und aufb_fuzz.R (gegen
 *             R 1.6.6), mom_fuzz.R, cal_fuzz.R und der Katalog (daten, planung, entnahme, statistik, modelle).
 */
#ifndef SLC_GKA_KAL_H
#define SLC_GKA_KAL_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv) */
static constexpr auto KAL_TAG_MAX = 1e15;   /* größter Betrag eines ganzen Tages (Tagesnummer), sonst nicht gültig */

#ifdef __cplusplus
extern "C" {
#endif

/* Rollen einer Spalte (Attribut roles der Tabelle; seit 1.7.0) */
enum { SL_ROLLE_KURS = 0, SL_ROLLE_STUFE = 1, SL_ROLLE_EREIGNIS = 2 };
/* Füllungen: keine, LOCF (führende Lücke mit dem ersten Wert), LOCF mit führenden NA, linear (approx über die
 * Positionen, außen erster/letzter Wert), linear mit führenden NA, Stineman (innere Lücken), Stineman mit führenden
 * NA, fehlend -> 0 */
enum { SL_FUELL_KEINE = 0, SL_FUELL_LOCF = 1, SL_FUELL_LOCF_NA = 2, SL_FUELL_LINEAR = 3, SL_FUELL_LINEAR_NA = 4,
       SL_FUELL_STINE = 5, SL_FUELL_STINE_NA = 6, SL_FUELL_NULL = 7 };
/* Einheiten der Periodenschlüssel */
enum { SL_KAL_TAG = 0, SL_KAL_WOCHE = 1, SL_KAL_MONAT = 2, SL_KAL_QUARTAL = 3, SL_KAL_JAHR = 4 };

/* Schlüssel je Tag (unit 1 ... 4): Woche = Tagesnummer des Montags der ISO-Woche, Monat 12 y + m, Quartal
 * 4 y + (m - 1) div 3, Jahr y. Zwei Tage haben genau dann denselben Schlüssel, wenn sie in derselben Periode liegen.
 * Tage müssen endlich sein mit |Tag| <= 1e15 (sonst SL_EARG). */
int sl_kal_key(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t *key) SL_NOTHROW;
/* Jahr und Monat (1 ... 12) je Tag; Bedingungen wie sl_kal_key */
int sl_kal_ym(sl_ctx *cx, int64_t n, const double *day, int64_t *y, int *m) SL_NOTHROW;
/* Letzte Zeile jeder Periode (1-basiert) in idx (Platz für n), *m = Anzahl; unit 0: alle Zeilen. Nicht endliche
 * Tage wie bis 1.6.6 der Textweg von R: NA ist mit keinem Tag vergleichbar (beide Nachbarzeilen sind dort kein
 * Periodenende), NaN, Inf und -Inf bilden je eine eigene Periode. Leere Eingabe: *m = 0. */
int sl_kal_period_last(sl_ctx *cx, int64_t n, const double *day, int unit, int64_t *idx, int64_t *m) SL_NOTHROW;

/* Zieltag z + k Monate auf das Monatsende begrenzt (31.01. + 1 = 28.02./29.02.); z ganzzahliger Tag. Für
 * |z| <= 1e15, |k| <= 1e13 ohne Überlauf. Gemeinsam mit sl_mom_back (slc_ind_prep.cpp). */
int64_t sl_kal_monat(int64_t z, int64_t k) SL_NOTHROW;
/* Tag + k Kalendermonate (.add_months): Recycling über day (nd) und k (nk), nout = max(nd, nk) (0, wenn eines leer
 * ist); Tag mit floor, k abgeschnitten; NA, NaN, nicht endlich oder außerhalb des Bereichs -> NA. */
int sl_kal_add_months(sl_ctx *cx, int64_t nd, const double *day, int64_t nk, const double *k, int64_t nout,
                      double *out) SL_NOTHROW;
/* Zweites Element von seq.Date(Tag, by = "k months" bzw. "k years", length.out = 2) (seit 1.7.0): Tag + k Monate
 * (unit SL_KAL_MONAT) bzw. k Jahre (SL_KAL_JAHR) ohne Begrenzung auf das Monatsende (31.01. + 1 Monat = 03.03.,
 * 29.02. + 1 Jahr = 01.03.); dieselbe Monatsrechnung wie sl_kal_monat. Tag mit floor; NA, nicht endlich oder
 * Betrag > 1e15 -> NA; Betrag von k höchstens 1e12. */
int sl_kal_seq_month(sl_ctx *cx, int64_t n, const double *day, int64_t k, int unit, double *out) SL_NOTHROW;
/* Jahrestage ab dem ersten Tag (.anniv_ends): Ziele = erster Tag + 0, step, 2 step, ... Monate (auf das Monatsende
 * begrenzt) bis zum letzten Tag; je Ziel die letzte Zeile mit Tag <= Ziel, doppelte entfernt (Reihenfolge des
 * Auftretens). Tag mit floor (ein Tag mit Bruchteil zählt als sein ganzer Tag); abgerundet aufsteigend, endlich; idx
 * Platz für n, *m = Anzahl. n_zus (oder NULL): Zahl der Ziele, die auf eine schon belegte Zeile fielen (Zeilen gröber
 * als step; nur gezählt). */
int sl_kal_anniv_ends(sl_ctx *cx, int64_t n, const double *day, int step, int64_t *idx, int64_t *m,
                      int64_t *n_zus) SL_NOTHROW;

/* as-of: pos[i] = Zahl der t[j] <= x[i] (findInterval; t aufsteigend ohne NA, sonst SL_EARG mit R's Text);
 * vor = 1: 0 wird 1 (vor dem ersten Tag der erste Wert); x NA/NaN -> -1. */
int sl_kal_asof(sl_ctx *cx, int64_t nt, const double *t, int64_t nx, const double *x, int vor, int64_t *pos) SL_NOTHROW;
/* Halten (.hold_rows): Zeile i (1 ... n) erhält Zeile k von M (mr × nc, spaltenweise), k = Zahl der rows <= i
 * (rows aufsteigend), vor der ersten Entscheidungszeile NA_real_. out n × nc spaltenweise.
 * Längen: n_M = mr nc, cap_out >= n nc. */
int sl_kal_hold(sl_ctx *cx, int64_t n, int64_t nr, const double *rows, int64_t mr, int64_t nc, int64_t n_M,
                const double *M, int64_t cap_out, double *out) SL_NOTHROW;
/* match(x, table) auf Tagen: erste Fundstelle (1-basiert), 0 = keine; Vergleich der Werte mit == (0 == -0, NA und
 * NaN ohne Treffer). Das Abrunden der Tage macht der Aufrufer. */
int sl_kal_match(sl_ctx *cx, int64_t nx, const double *x, int64_t nt, const double *table, int64_t *pos) SL_NOTHROW;

/* Spalte nach Rolle füllen (einzige Füllstelle): rolle SL_ROLLE_*, fuell SL_FUELL_*; wert n Werte; fehlt (oder NULL)
 * fehlt[i] = 1, wo x NA oder NaN ist. Ohne Lücke oder nur fehlend: wert = x. Linear mit genau einem Wert: SL_ESMALL
 * mit dem Text von approx(). */
int sl_kal_spalte(sl_ctx *cx, int64_t n, const double *x, int rolle, int fuell, double *wert, int *fehlt) SL_NOTHROW;

/* Perioden je Jahr: m = Zahl der gezählten Zeilen (zaehlt != 0; NULL = alle n), Spanne = (day[n-1] - day[0]) / 365.25
 * Jahre; regel 0: (m - 1) / Spanne, 1: m / Spanne, 2: m / max(Spanne, 1e-9), 3: (m - 1) / Spanne mit Spanne = (größter -
 * kleinster Tag ohne fehlende) / 365.25 (Reihenfolge der Tage beliebig). n = 0: NA. Länge: n_zaehlt = n (zaehlt
 * NULL: 0). */
int sl_kal_ppy(sl_ctx *cx, int64_t n, const double *day, int64_t n_zaehlt, const int *zaehlt, int regel,
               double *ppy) SL_NOTHROW;
/* Fenster: lo[i] = erste Zeile (1-basiert) des Fensters, das in Zeile i endet; modus 0: breite Zeilen
 * (lo = max(1, i - breite + 1)), modus 1: Kalendertage (erste Zeile j mit day[j] > day[i] - breite; day aufsteigend). */
int sl_kal_fenster(sl_ctx *cx, int64_t n, const double *day, int modus, double breite, int64_t *lo) SL_NOTHROW;
/* Tage der Pfade (einzige Stelle, die Pfadtage bildet; seit 1.7.0 eine Pfadzeile = ein Handelstag): mit daten (nd >= 2
 * Tage der Daten, ganz abgerundet streng steigend) ist day[0] der erste Tag ab floor(start) mit dem Wochentag des ersten
 * Datentags, danach folgen die Abstände der Daten der Reihe nach (bei längeren Pfaden wieder von vorn); ohne daten
 * (NULL oder nd < 2) Montag bis Freitag ab floor(start). start endlich, |start| <= 1e15. */
int sl_kal_pfadtage(sl_ctx *cx, int64_t n, double start, int64_t nd, const double *daten, double *day) SL_NOTHROW;
/* Ausführungszeilen von Terminen je Spalte (einzige Stelle, die Termine auf Handelstage legt): handel n × k (0/1,
 * spaltenweise; NULL = alle Zeilen; eine Spalte ohne Handelstag zählt in allen Zeilen, Handelstage kommen von
 * trading_mask), rows m Zeilen 1 ... n (NULL = 1 ... n, dann m = n). lag >= 1: der lag-te Handelstag nach der Zeile
 * (Handelstage nach ihrer Lage gezählt: tr[c + lag], c = Zahl der Handelstage <= Zeile); lag = 0: der erste Handelstag
 * ab der Zeile. Über das Ende hinaus: n + 1. eff m × k (1-basiert). Längen: n_handel = n k (handel NULL: 0),
 * cap_eff >= m k. */
int sl_kal_termin(sl_ctx *cx, int64_t n, int64_t k, int64_t n_handel, const int *handel, int64_t m,
                  const int64_t *rows, int64_t lag, int64_t cap_eff, int64_t *eff) SL_NOTHROW;

/* Kalenderraster einer Stufenreihe (seit 1.7.0; Fenster und lag auf Spalten mit der Rolle stufe zählen Kalendertage):
 * n Zeilen mit Tagen day (endlich, abgerundet streng steigend) auf alle Kalendertage von floor(day[0]) bis
 * floor(day[n-1]). *G = Zahl der Rastertage, -1, wenn die Tage nicht streng steigen oder das Raster mehr als
 * KAL_RASTER_MAX Tage hätte (der Aufrufer rechnet dann auf den Zeilen), 0 bei n = 0. zeile (n oder NULL):
 * Rasterposition je Zeile (1-basiert). tage (G oder NULL): Rastertage floor(day[0]) + 0 ... G - 1. XG (G × k oder
 * NULL): je Spalte von X (n × k, spaltenweise) und Rastertag der Wert der letzten Zeile mit Tag <= Rastertag und
 * vorhandenem Wert (sl_kal_spalte, Rolle stufe, LOCF ohne Rückwärtsfüllen; davor NA). Längen: n_X = n k (X NULL:
 * 0); cap_XG >= G k, cap_tage >= G (geprüft, sobald G feststeht; XG bzw. tage NULL: 0). */
int sl_kal_raster(sl_ctx *cx, int64_t n, const double *day, int64_t k, int64_t n_X, const double *X, int64_t *G,
                  int64_t *zeile, int64_t cap_XG, double *XG, int64_t cap_tage, double *tage) SL_NOTHROW;

/* Datenaufbereitung (seit 1.7.0; bis 1.6.6 je Sprache in series_align, series_align_macro, series_splice,
 * series_deflate und series_convert_currency). Prüfungen, Hinweise und Meldungen bleiben in den Sprachen. */
/* Kalender von series_align: art 0 alle Kalendertage von lo bis hi (wie seq.Date(lo, hi, by = "day") =
 * seq.int(0, hi - lo, 1) + lo), 1 sortierte Vereinigung der Tage aller Quellen ohne Doppelte (die erste Darstellung
 * bleibt), 2 Tage der ersten Quelle, die in allen Quellen stehen; danach nur Tage in [lo, hi]. tage: nq Quellen
 * aneinandergehängt (len[q] Tage je Quelle). out NULL: *m = Platz, den out braucht; sonst *m = Zahl der Tage.
 * Längen: n_tage = Summe von len; cap_out >= Platz aus dem Lauf mit out NULL (out NULL: 0). */
int sl_kal_kalender(sl_ctx *cx, int art, int64_t nq, const int64_t *len, int64_t n_tage, const double *tage, double lo,
                    double hi, int64_t cap_out, double *out, int64_t *m) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

/* Bindungswechsel: im Teil definiert, von anderen Teilen gerufen (C++-Bindung) */
int sortiert_(int64_t n, const double *t);
int match_(sl_ctx *cx, int64_t nx, const double *x, int64_t nt, const double *t, int64_t *pos);
int ganz_(double d, double lim, int64_t *z);
int vgl_ti_(const void *a, const void *b);
int64_t schluessel_(int64_t z, int unit);

#endif
