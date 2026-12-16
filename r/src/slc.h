/* core/slc.h – öffentliche Schnittstelle (C-ABI) der Bibliothek slc (SimLev core): Sammelkopf
 *
 * Inhalt:     nur Einbindungen; wer slc.h einbindet, sieht alle Erklärungen der Bibliothek: slc_gkx_ctx.h
 *             (Kontext, Fehlwerte), slc_gzu_rng.h (Zufallsgenerator, Ziehungen), slc_gsp_special.h
 *             (Normalverteilung, lgamma, unvollständige Beta, t, logistisch), slc_gla_linalg.h, slc_gop_opt.h,
 *             slc_gfe_boot.h (Fensterkerne), slc_models.h. Die Dateien des Kerns und der Bindungen binden die
 *             Köpfe ein, deren Erklärungen sie benutzen, nicht slc.h.
 * Verfahren:  in den eingebundenen Köpfen; jede Kerndatei nennt ihre Quellen.
 * Quellen:    Literatur je Kerndatei.
 * Konstanten: core/slc_constants.h, erzeugt von core/gen_constants.py.
 * Reinraum:   geschrieben nur nach den genannten Quellen; kein Code und keine
 *             Koeffizienten aus R, Netlib, ACM- oder RSS-Algorithmen oder Paketen.
 * Prüforakel: R 4.3.3 (nur Plausibilität).
 *
 * Regeln:
 *   - C++17 (gnu++17, seit 1.6.0; bis 1.5.2 C99) im gemeinsamen Teil von C und C++: keine Klassen,
 *     keine Ausnahmen, Schnittstelle mit C-Bindung (extern "C"); kein longjmp, kein exit, keine
 *     Ausgabe; kein globaler Zustand, alle Funktionen wiedereintrittsfähig;
 *   - Funktionen, die scheitern oder warnen können, nehmen sl_ctx * als erstes Argument und
 *     geben den Status zurück (SL_OK = 0); der Text steht in cx->msg, Warnungen in cx->warn
 *     (der Host gibt sie nach dem Aufruf in Reihenfolge aus);
 *   - Ausgabefelder legt der Host an; Längen int64_t; Indizes in Ergebnissen 1-basiert (int32_t);
 *   - Fehlwerte (Kernvertrag Regel 6): ein Wert ist eine Zahl oder fehlend (x != x); der Kern unterscheidet
 *     nicht zwischen NA und NaN und rechnet nach IEEE; das Bitmuster setzt erst der Auslass (sl_na_auslass);
 *     ein ungültiger Parameter ergibt einen fehlenden Wert und genau eine Warnung "<funktion>: NaN erzeugt";
 *   - nur double, kein fma (-ffp-contract=off), kein fast-math.
 *
 * Kanonischer Ort: core/. Kopien (core/sync.py): r/src/, python/src/core/, julia/deps/core/.
 */
#ifndef SLC_H
#define SLC_H

#include "slc_gkx_ctx.h"   /* Kontext, Fehler, Warnungen, Abbruch, Version, Fehlwerte */
#include "slc_gzu_rng.h"   /* Zufallsgenerator xoshiro256** und Ziehungen */
#include "slc_gsp_special.h"   /* Normalverteilung, lgamma, unvollständige Beta, t, logistisch */
#include "slc_gla_linalg.h"   /* lineare Algebra, Matrixprodukt, kleinste Quadrate, Stineman, Spline, Kerndichte */
#include "slc_gop_opt.h"   /* Optimierer und numerischer Gradient */
#include "slc_gfe_boot.h"   /* Fensterkerne (gleitender Mittelwert, rollierende Volatilität) */
#include "slc_models.h"   /* Modelle (GARCH/GJR, GPD, DCC, MS-GARCH und HMM, Bootstrap-Kerne) */

#endif /* SLC_H */
