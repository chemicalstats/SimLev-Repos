/* core/slc_gpa_prep.h – Threads und Parallelplan, Pfadaufbau im Bootstrap, qt/pt auf mehreren Threads, t-Copula
 *                       (SimLev core, seit 1.6.0)
 * Inhalt:     Threads, Prozessoren, Speicher und Parallelplan (sl_nprocs, sl_par_threads, sl_par_run, sl_mem_avail,
 *             sl_mem_self, sl_load_running, sl_par_free, sl_child_guard, sl_par_probe, sl_par_plan; Umsetzung in
 *             slc_gpa_prep.cpp), Pfadaufbau im Bootstrap (sl_boot_path, sl_boot_path_src; slc_boo_bootpath.cpp),
 *             qt/pt elementweise auf mehreren Threads (sl_pt_mt, sl_qt_mt; slc_gsp_special.cpp) und die
 *             Profil-Likelihood der t-Copula (sl_tcop_fit, sl_tcop_nu; slc_abh_tcop.cpp).
 * Zweck:      Rechenarbeit, die bis 1.5.2 jede Sprache selbst erledigte (R, Python, Julia je eine Fassung), in
 *             einem Kern. Eingabeprüfung, Meldungen und Ergebnisobjekte bleiben in den Sprachen.
 * Threads:    nthreads <= 0: Höchstwert sl_nprocs() = Zahl der nutzbaren Prozessoren, mindestens 1 (seit 1.6.4;
 *  bis 1.6.3 Zahl der Prozessoren, höchstens 8); mehr wird auf den Höchstwert begrenzt; 1: nacheinander. Nur mit SLC_THREADS
 *             übersetzt (alle Builds außer Windows), sonst nacheinander. Das Ergebnis hängt nicht von der
 *             Zahl der Threads ab (jedes Element unabhängig, Warnungen als Vereinigung der Merker).
 */
#ifndef SLC_GPA_PREP_H
#define SLC_GPA_PREP_H

#include <stdint.h>

#include "slc_gkx_ctx.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ── Threads (slc_gpa_prep.cpp) ─────────────────────────────────────────────────
 * Zahl der nutzbaren logischen Prozessoren (mindestens 1) = Höchstwert für Parallelität (seit 1.6.4, eine Quelle für
 * cores und Threads in R, Python und Julia; unter Linux seit 1.7.0 höchstens die dem Prozess erlaubten: Affinität und
 * aufgerundetes CPU-Kontingent der cgroup). */
int  sl_nprocs(void) SL_NOTHROW;
/* Prüfschalter für Tests (nicht oeffentlich): SIMLEV_TEST_PARALLEL = p (1 bis 9 ASCII-Ziffern, p >= 1), sonst 0; mit p
 * gelten p Prozessoren und ein fester Plan des parallelen Pfads (slc_gpa_prep.cpp, vor sl_nprocs). */
int  sl_par_test(void) SL_NOTHROW;
/* Zahl der Threads für n Elemente: nthreads <= 0 oder größer als sl_nprocs(): sl_nprocs(); höchstens n / min_per
 * Threads (mindestens 1). */
int  sl_par_threads(int nthreads, int64_t n, int64_t min_per) SL_NOTHROW;
/* Freier Arbeitsspeicher in Bytes laut System (Linux MemAvailable), unbekannt -1 (seit 1.6.4). */
double sl_mem_avail(void) SL_NOTHROW;
/* Arbeitsspeicher des eigenen Prozesses in Bytes (resident, Linux /proc/self/statm), unbekannt -1 (seit 1.6.4). */
double sl_mem_self(void) SL_NOTHROW;
/* Laufende Prozesse laut System einschliesslich des eigenen (Linux /proc/loadavg ohne laufende Threads anderer Prozesse
 * mit groesserem nice; macOS getloadavg), unbekannt -1, und
 * freie Prozessoren max(1, nprocs - (running - 1)) (running < 0: nprocs) (seit 1.6.4). */
double sl_load_running(void) SL_NOTHROW;
int  sl_par_free(int nprocs, double running) SL_NOTHROW;
/* Kindprozess nach dem Fork schuetzen (seit 1.6.4): Linux PR_SET_PDEATHSIG = SIGTERM, beim Ende des
 * Elternprozesses parent_pid endet das Kind; 1 mit Schutz, 0 ohne (macOS, Windows). */
int  sl_child_guard(long parent_pid) SL_NOTHROW;
#ifdef SLC_ZAEHLBAU
/* Nur im Zählbau: Zähler (.gcda) des Kindprozesses schreiben, vor seinem Ende über _exit (slc_gpa_prep.cpp). */
void sl_zaehl_sichern(void) SL_NOTHROW;
#endif
/* Messzeit vor dem Plan: die Huellen rechnen Einheiten nacheinander, bis so viel Zeit vergangen ist (Start eines weiteren
 * Laufs des Systems sys in Sekunden bei self_bytes Bytes im eigenen Prozess), und planen dann den Rest (seit 1.6.4). */
double sl_par_probe(int sys, double self_bytes) SL_NOTHROW;
/* Planer fuer cores = "auto" (seit 1.6.4): Zahl der Laeufe c (Rueckgabe, 1 ... min(nprocs,
 * max_runs, n)) und Kern-Threads je Lauf (*threads) fuer n weitere Einheiten mit gemessener Rechenzeit unit_s (Sekunden)
 * und Ergebnisgroesse unit_bytes je Einheit; sys: 0 R (Fork), 1 Python (Fork-Prozess), 2 Julia (Task); self_bytes:
 * Arbeitsspeicher des eigenen Prozesses (sl_mem_self; Start und Speicher eines Forks wachsen damit); running: laufende
 * Prozesse einschliesslich des eigenen (sl_load_running; < 0 unbekannt), c hoechstens sl_par_free(nprocs, running). Waehlt das
 * kleinste c mit der kuerzesten geschaetzten Laufzeit c * Start + ceil(n / c) * (unit_s + Zusatz je Einheit), c = 1,
 * wenn kein c > 1 schneller ist; alle Laeufe zusammen hoechstens mem_avail Bytes (mem_avail < 0: ohne Grenze).
 * Threads: c = 1: env_threads (>= 1, hoechstens nprocs), sonst nprocs; c > 1: freie Prozessoren / c, mindestens 1, hoechstens
 * env_threads. nprocs und running sind Argumente (Probe der Regel fuer andere Rechnergroessen und Fremdlast); die
 * Huellen geben sl_nprocs() und sl_load_running(). */
int  sl_par_plan(int sys, int nprocs, int max_runs, int env_threads, int64_t n, double unit_s, double unit_bytes,
                 double mem_avail, double self_bytes, double running, int *threads) SL_NOTHROW;
/* fn(arg, lo, hi, part) für nt zusammenhängende Teile part = 0 ... nt-1 von [0, n) (Teil 0 im aufrufenden Thread) */
typedef void (*sl_range_fn)(void *arg, int64_t lo, int64_t hi, int part);
void sl_par_run(int nt, int64_t n, sl_range_fn fn, void *arg) SL_NOTHROW;

/* ── Pfadaufbau im Bootstrap (slc_boo_bootpath.cpp) ───────────────────────────── */
typedef struct sl_letf {
    int    base;             /* Spalte der Indexrenditen (0-basiert) */
    double L;                /* Hebel */
    int    rate_col;         /* Zusatzspalte der Finanzierung (0-basiert) oder -1: rate */
    double rate;
    int    days_col;         /* Zusatzspalte der Tage, -1: days, SL_LETF_TAGE: Kalendertage der gezogenen Zeile */
    double days;
    double rate_basis, ter_basis, expense, spread;
} sl_letf;
/* days_col: Tage je Zeile aus tage[idx - 1] (Kalendertage der gezogenen Zeile in den Daten; seit 1.7.0) */
enum { SL_LETF_TAGE = -2 };
/* ret: n_out × k Renditen (spaltenweise); idx: n_out Quellzeilen (1-basiert) der Zusatzreihen aux (n_aux × na);
 * aux_ratio: NULL oder n_aux × na; aux_start: NULL oder na Werte (sonst aux[1, ] / aux_ratio[1, ]); level: na
 * Merker. tage: n_tage Kalendertage je Quellzeile (für days_col SL_LETF_TAGE; sonst NULL erlaubt).
 * P: (n_out + 1) × (k + nL + na); lv: NULL oder (n_out + 1) × na (Niveau-Variante, falls aux_ratio).
 * Rückgabe 1 = gültiger Pfad, 0 = ungültig (Rendite nicht endlich oder <= 0, Hebelrendite nicht endlich),
 * sonst Fehlerstatus < 0 (-SL_EARG). Längen: n_ret = n_out k, n_idx = n_out, n_aux_werte = n_aux na, n_aux_ratio =
 * n_aux na, n_aux_start = na, n_level = na (aux_ratio, aux_start, level NULL: 0), cap_P >= (n_out + 1) (k + nL + na),
 * cap_lv >= (n_out + 1) na (lv NULL: 0). */
int  sl_boot_path(sl_ctx *cx, int64_t n_out, int k, int64_t n_ret, const double *ret, int64_t n_idx, const int64_t *idx,
                  int64_t n_aux, int na, int64_t n_aux_werte, const double *aux, int64_t n_aux_ratio,
                  const double *aux_ratio, int64_t n_aux_start, const double *aux_start, int64_t n_level,
                  const int *level, int nL, const sl_letf *letf, int64_t n_tage, const double *tage, double start,
                  int64_t cap_P, double *P, int64_t cap_lv, double *lv) SL_NOTHROW;
/* wie sl_boot_path mit ret = src[idx, ] (seit 1.6.3): src n_src × k mit Element (r, j) bei src[r rs + j cs], idx
 * n_out Zeilen (1-basiert, 1..n_src) für Renditen und Zusatzreihen; Ergebnis Bit für Bit wie sl_boot_path auf der
 * Kopie. Längen: n_src_werte = (n_src - 1) rs + (k - 1) cs + 1 (0 bei k = 0), übrige wie sl_boot_path. */
int  sl_boot_path_src(sl_ctx *cx, int64_t n_out, int k, int64_t n_src_werte, const double *src, int64_t n_src,
                      int64_t rs, int64_t cs, int64_t n_idx, const int64_t *idx, int64_t n_aux, int na,
                      int64_t n_aux_werte, const double *aux, int64_t n_aux_ratio, const double *aux_ratio,
                      int64_t n_aux_start, const double *aux_start, int64_t n_level, const int *level, int nL,
                      const sl_letf *letf, int64_t n_tage, const double *tage, double start, int64_t cap_P, double *P,
                      int64_t cap_lv, double *lv) SL_NOTHROW;

/* ── t-Verteilung auf mehreren Threads (slc_gsp_special.cpp) ──────────────────── */
int  sl_pt_mt(sl_ctx *cx, int64_t n, const double *t, double df, int lower, double *out, int nthreads) SL_NOTHROW;
int  sl_qt_mt(sl_ctx *cx, int64_t n, const double *p, double df, int lower, double *out, int nthreads) SL_NOTHROW;

/* ── t-Copula (slc_abh_tcop.cpp) ────────────────────────────────────────────────
 * Profil-Likelihood in nu wie .cop_fit_t (R 1.5.2): best = (atanh rho, nu, -loglik). *flag = 1, wenn eine
 * Auswertung nicht endlich war oder der Kontext Warnungen sammelte (bis 1.6.6 rechnete der Host dann selbst; seit 1.7.0
 * ruft nur sl_cop_fit diese Funktion und meldet flag im Ergebnisfeld SL_COP_R_FLAG). Längen: n_v = n, cap_best >= 3. */
int  sl_tcop_fit(sl_ctx *cx, int64_t n, const double *u, int64_t n_v, const double *v, int nthreads, int64_t cap_best,
                 double *best, int *flag) SL_NOTHROW;
/* nu der t-Copula von scenario_copula: optimize(-ll_t, c(lower, upper), tol); U Tn × k Pseudo-Beobachtungen,
 * Ri = R^-1 (k × k), ldR = log det R. *flag wie oben. Längen: n_U = Tn k, n_Ri = k k. */
int  sl_tcop_nu(sl_ctx *cx, int64_t Tn, int k, int64_t n_U, const double *U, int64_t n_Ri, const double *Ri, double ldR,
                double lower, double upper, double tol, int nthreads, double *nu, int *flag) SL_NOTHROW;

#ifdef __cplusplus
}
#endif

#endif /* SLC_GPA_PREP_H */
