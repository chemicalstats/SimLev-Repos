#!/usr/bin/env python3
# tests/werkzeuge/gleichlauf/run.py – Gleichlaufprüfung (seit 1.0.0; seit 1.4.1 unter tests/; bis 1.5.1 run.sh):
# erzeugt die Fälle der Generatoren mit dem aktuellen R neu – alle Fälle, nicht nur die im Katalog abgelegten – und
# vergleicht Python und Julia streng dagegen (Vorzeichen der Null, Ausgaben, Warnungen; fehlend = fehlend); die
# Zufallsprüfungen aus FUZZ_REF vergleichen Python und Julia mit R neu (seit 1.7.0; bis 1.6.6 mit der abgelegten Referenz
# der Vorversion) und R neu mit dieser Referenz (seit 1.7.0 nur Hinweis: Änderungen gegen die Vorversion prüft die
# Änderungsbilanz tests/werkzeuge/bilanz/bilanz.py). Seit 1.7.0 gelten die erwarteten Abweichungen gegen R aus
# tests/werkzeuge/gleichlauf/erwartet.tsv (vergleich.{py,jl} --erwartet; rbase_fuzz_cmp.{py,jl} mit eigenen Klassen).
#
#   tests/werkzeuge/gleichlauf/run.py [--quick | --full] [--out ORDNER] [--no-build] [--jobs N] [bereich ...]
#   tests/werkzeuge/gleichlauf/run.py --ref-erzeugen K [--ersetzen] [--jobs N] [name ...]
#
#   --quick     jede 20. Fall-Kennung (Prüfsumme, SIMLEV_GEN_SUBSET=20), kleine Engine-Läufe und kleine
#               Zufallsprüfungen (Standard)
#   --full      alle Fälle, Engine-Läufe wie im Katalog (500 bzw. 1000 Zufallsfälle), volle Zufallsprüfungen
#               und faelle_diff: die neu erzeugten Katalogdateien müssen Byte für Byte tests/<gruppe>/faelle entsprechen
#   --out DIR   Arbeitsordner (Standard tests/werkzeuge/gleichlauf/out; relativ zur Repo-Wurzel); darin rlib/, faelle/
#               (Auswahl wie im Katalog), faelle/alle/ (alle Fälle), cases/, stress/, fuzz/, Protokolle *.txt und bericht.txt
#   --no-build  R, Python und Julia nicht neu bauen (R-Bibliothek DIR/rlib muss bestehen)
#   --jobs N    (seit 1.6.2) höchstens N Schritte gleichzeitig (Standard 2 bzw. die Zahl der Prozessoren, wenn kleiner);
#               ein Schritt beginnt, sobald seine Voraussetzungen fertig sind (z. B. Python und Julia gegen die abgelegte
#               Referenz, während R die nächste Zufallsprüfung rechnet). --jobs 1: nacheinander wie bis 1.6.1. Seit 1.6.3
#               läuft Julia immer nur in einem Prozess zur Zeit (die übrigen Schritte daneben), und bereite Schritte beginnen
#               nach ihrer Dauer im letzten bericht.txt des Arbeitsordners (längste zuerst; ohne Angabe in der Reihenfolge
#               des Eintrags)
#   bereich ... nur diese Generatoren tests/gleichlauf/erzeugen/<bereich>.R (engine mit Engine-Läufen)
#
#   --ref-erzeugen K  (seit 1.6.2) einziger Weg zu den Referenzausgaben: erzeugt mit der R-Bibliothek der Kennung K aus
#               REFLIBS (eingefroren, z. B. R 1.6.2) die Zufallsfälle aller FUZZ_REF-Einträge mit Referenz K (oder nur
#               der genannten) für --quick und --full und legt sie unter REFDIR/K ab (Umgebung
#               SIMLEV_GLEICHLAUF_REF, Standard ~/gleichlauf_ref): quick/<name>_fuzz.jsonl.gz, full/<name>_fuzz.jsonl.gz und manifest.json
#               (Kennung, Fassung der Bibliothek, R-Version, je Name und Modus Startwert, Fallzahl, SHA-256 der Datei und
#               des Skripts, seit 1.6.3 auch der Hilfsdateien, die das Skript mit source() lädt). Die Ablage entsteht mit
#               gzip -9 (SIMLEV_GZIP_STUFE=9; Arbeitsdateien seit 1.6.3 mit Stufe 1). Vorhandene Einträge bleiben, außer
#               mit --ersetzen. Baut und vergleicht nichts.
#
# Referenzen einmal je Versionsschritt (seit 1.6.2): Der übliche Lauf liest die Referenz nur. Fehlt sie, passen Fallzahl,
# Startwert oder Prüfsumme nicht, scheitert der Schritt mit einer Meldung (nichts wird still neu erzeugt). Neue
# Referenz nach einem Versionsschritt: R der neuen Fassung als eigene Bibliothek bauen und einfrieren, Eintrag in REFLIBS
# (nur die letzte Fassung), Referenz in FUZZ_REF umstellen, run.py --ref-erzeugen K. Die Referenzfälle des Katalogs
# tests/<gruppe>/faelle schreibt nur tests/werkzeuge/erzeugen.py (ref_tools.R verweigert das Schreiben in tests/ sonst).
#
# Schritte: 1 bauen (R CMD INSTALL --preclean, Python build_ext --inplace --force, Julia Pkg.build), core/sync.py --check;
# 2 Zufallsprüfung der Engine tests/werkzeuge/zufall/engine_faelle.R und engine_stress.R (nur hier, nichts abgelegt;
# packen.py -> faelle/alle/zufall_engine); 3 Bereiche erzeugen (SIMLEV_GEN_ALLE=1); 3b Breitenprüfung: die bisherigen
# Einzelfälle der Bereiche (tests/werkzeuge/breite/<bereich>.R, nichts abgelegt -> faelle/alle/breite_<bereich>);
# 4 Python und Julia gegen faelle/alle (tests/werkzeuge/gleichlauf/vergleich.{py,jl}); 4b faelle_diff (nur --full und
# ohne Bereichsliste, sonst SIMLEV_GEN_NUR_ALLE=1: die Dateien je Gruppe liest dann niemand; in der Teilmenge ziehen
# manche Generatoren ihre Eingaben in anderer Folge); 5 Zufallsprüfungen (ohne Bereichsliste immer, mit Liste nur bei
# --full), Fälle werden nicht abgelegt:
#   date_fuzz.R + _cmp.{py,jl} Datumsformat (auch Schalter, %OS), as.Date  quick 500, full 10000 Formate (+ Hälfte %OS)
#   rbase_fuzz.R + _cmp.{py,jl} Kerne core/slc_g*_rbase*.cpp (Summen, order …)  quick 200, full 5000 Fälle je Kern
#   tariff_fuzz.R (1.3.0)       Tarifkern core/slk_sim_tariff.h gegen      quick 200, full 10000 Fälle je Teil
#                              .tariff_income_tax/.tariff_soli/.tariff_close (nur R; Kern in allen Sprachen gleich)
#   ind_fuzz.R (1.6.6)         Indikatorbibliothek core/slk_ind_core.h  quick 300, full 2000 Fälle
#                              (Zufallsfamilie ind; Python und Julia mit vergleich.{py,jl} gegen R neu)
#   cop_fuzz.R (1.6.6)         Copula-Familien core/slc_abh_cop.cpp, copula_fit      quick 300, full 2000 Fälle
#                              (Zufallsfamilie cop wie ind; Zeile kern=sprache: alte Familien Kern = Sprache)
#   vine_fuzz.R (1.6.6)        Vine-Copulas core/slc_abh_vine.cpp, copula_vine_fit,  quick 60, full 600 Fälle
#                              scenario_copula neu (Zeile eigenschaften: Matrix, Kürzung, Struktur, Bänder)
#   (diese vier mit dem aktuellen R als Orakel: R-Basisfunktionen bzw. R-Code, frisch erzeugt)
#   FUZZ_REF (seit 1.4.0)      je Eintrag tests/werkzeuge/gleichlauf/<name>_fuzz.R, quick 300, full 2000 Fälle: R neu
#                              gegen die abgelegte Referenz (sim_fuzz_cmp.py; seit 1.7.0 Hinweis, kein Fehler; fehlt sie,
#                              entfällt nur dieser Vergleich mit einem Hinweis), Python
#                              und Julia (vergleich.{py,jl}) gegen R neu (bis 1.6.6 gegen die Referenz); bitgleich mit
#                              Ausgabe, print(), Warnungen und Fehlertexten bis auf erwartet.tsv.
#                              Seit 1.6.3 prüft je Sprache ein Prozess alle Referenzen (Protokoll weiter je Name).
#                              Familien: sim, sched, metric (simulation(), Vorbereitung, Kennzahlen; seit 1.4.0), approx,
#                              wd, hmm, goal, pbo (1.5.0), nav, rolling, study (1.5.1), libm (1.5.2), cal, boot, copula,
#                              mom, eigen, clust, vec, cor, padj, fmt (1.6.0), prec (1.6.2: expm1/log1p, CAGR,
#                              Periodenaggregation, Copula-Dichte, Fehler in ulp gegen Rmpfr), kal (1.7.0: Kalender-,
#                              Füll- und Haltebausteine), handel (1.7.0: Handelstag-Regeln), sig (1.7.0:
#                              Signal-Bausteine), folge (1.7.0: R-Nachbildungen für Folgen, Einteilen und Datum), idx
#                              (1.7.0: Indexreihen), aufb (1.7.0: Datenaufbereitung), vol (1.7.0: Volatilität
#                              von signal_volatility und der Rotation), copalt (1.7.0: alte Copula-Familien,
#                              copula_fit, .cop_ll, .cop_lambda im Kern), st (1.7.0: Statistik-Helfer und Renditeformeln
#                              im Kern), bc (1.7.0: Rückrechnung im Kern; Zielfunktion und Fits weichen gewollt in den
#                              letzten Stellen ab); eigen seit 1.6.2 zusätzlich
#                              gegen eine hochgenaue Rechnung (Rmpfr). Seit 1.6.2 alle gegen eine Fassung (R 1.6.2, seit 1.6.3 R
#                              1.6.3, seit 1.6.4 R 1.6.4, seit 1.6.6 R 1.6.6; bis 1.6.1 gegen R 1.3.0 bis 1.5.2, je Familie die Fassung vor ihrem
#                              Umbau)
# 6 Abdeckung der Exporte durch die Katalogfälle (exporte.py). Ende 1, wenn eine Sprache abweicht, ein Schritt
# scheitert, R vom Katalog abweicht oder core/sync.py --check abweicht. Läufe nie parallel im selben Arbeitsordner.
# Python 3.10 oder neuer, nur Standardbibliothek.
#
# Neue Zufallsprüfung mit abgelegter Referenz (Muster wie sim_fuzz): eine Zeile in FUZZ_REF (Name, Fallzahl quick/full,
# Startwert, Referenz), dann run.py --ref-erzeugen K <name>; Schritte, Protokolle fz_<name>_{new,r,py,jl}.txt und die
# Zusammenfassung folgen daraus. Andere Schritte: in main() mit plan.add(...), die Protokolle dann in ZUSAMMENFASSUNG
# eintragen.
import datetime
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.dirname(HERE))
from erzeugen import bereiche  # noqa: E402  (Generatoren tests/gleichlauf/erzeugen/<bereich>.R, seit 1.6.3 nur dort)

# Fallzahlen je Modus: Teilmenge der Kennungen, Engine-Läufe (engine_faelle, engine_stress), Zufallsprüfungen
MODUS = {
    "quick": dict(sub=20, ng=10, ns=20, date=500, rbase=200, tariff=200, ind=300, cop=300, vine=60),
    "full": dict(sub=1, ng=500, ns=1000, date=10000, rbase=5000, tariff=10000, ind=2000, cop=2000, vine=600),
}
# Referenz der Vorversion (seit 1.6.2 nur eine): Kennung -> (Fassung, Umgebungsvariable der Bibliothek, Standard).
# Die Bibliothek wird nur von --ref-erzeugen gelesen; der übliche Lauf liest die abgelegten Ausgaben unter REFDIR/K.
REFLIBS = {
    "166": ("1.6.6", "SIMLEV_FUZZ_REFLIB166", os.path.expanduser("~/rlib166")),
}
# Julia: Bau ohne Grenze; die Vergleiche mit --heap-size-hint=2G (JULIA_VGL). Der Vergleich liest seit 1.6.3 Fall für
# Fall, ein Prozess prüft aber alle FUZZ_REF-Familien; ohne Grenze wuchs er bei --full bis 4 GB und wurde neben R
# (eigen_fuzz full mit Rmpfr, 2 GB) bei 7 GB Speicher beendet.
JULIA = ["julia", "--project=julia"]
# Python-Kindprozesse: Werkzeuge isoliert (-I -B); was das Paket über PYTHONPATH lädt (Vergleiche, Bau), mit -B -s
PYI = [sys.executable, "-I", "-B"]
PYP = [sys.executable, "-B", "-s"]
# Seit 1.6.5 1200M (Plan 1.6.5 D: Speicher je Prozess unter 2 GB; im Finaltest 1.6.4 belegte der Julia-Vergleich mit 2G
# bei eigen_fuzz 2 924 MB) und GC.gc() nach jeder Datei (vergleich.jl)
JULIA_VGL = [*JULIA, "--heap-size-hint=1200M"]
# Erwartete Abweichungen gegen R (seit 1.7.0) für vergleich.py und vergleich.jl
ERWARTET = ["--erwartet", "tests/werkzeuge/gleichlauf/erwartet.tsv"]
REFDIR_VAR, REFDIR_STANDARD = "SIMLEV_GLEICHLAUF_REF", os.path.expanduser("~/gleichlauf_ref")
# Zufallsprüfungen mit abgelegter Referenz, in dieser Reihenfolge:
# (Name: tests/werkzeuge/gleichlauf/<name>_fuzz.R, Fälle quick, Fälle full, Startwert, Referenz aus REFLIBS)
FUZZ_REF = [
    ("sim", 300, 2000, 20261101, "166"),      # simulation() (seit 1.4.0)
    ("sched", 300, 2000, 20261102, "166"),    # Termine, Kalender, Flags der Vorbereitung im Kern (seit 1.4.0)
    ("metric", 300, 2000, 20261103, "166"),   # Kennzahlen, Auswertung im Kern (seit 1.4.0)
    # in 1.5.0 in den Kern verlagerte Teile (approx, Entnahme-Auswertung, HMM-EM, Zielplanung, CSCV)
    ("approx", 300, 2000, 20261104, "166"),
    ("wd", 300, 2000, 20261105, "166"),
    ("hmm", 300, 2000, 20261106, "166"),
    ("goal", 300, 2000, 20261107, "166"),
    ("pbo", 300, 2000, 20261108, "166"),
    ("nav", 300, 2000, 20261109, "166"),
    ("rolling", 300, 2000, 20261110, "166"),
    ("study", 300, 2000, 20261111, "166"),
    ("libm", 300, 2000, 20261112, "166"),     # in 1.5.2 schneller in Python (libm in C, Ränge, Dubletten, Trigger)
    # in 1.6.0 (K38a) in den Kern verlagert bzw. beschleunigt: Kalenderauffüllung (cal), Pfadaufbau im Bootstrap (boot),
    # t-Copula, optimize und qt/pt auf Threads (copula), Momentum-Scores (mom), Eigenzerlegung (eigen; seit 1.6.2
    # Householder + QL, dazu Genauigkeit gegen Rmpfr)
    ("cal", 300, 2000, 20261113, "166"),
    ("boot", 300, 2000, 20261114, "166"),
    ("copula", 300, 2000, 20261115, "166"),
    ("mom", 300, 2000, 20261116, "166"),
    ("eigen", 300, 2000, 20261117, "166"),
    # in 1.6.0 in den Kern verlagerte R-Nachbildungen (K38b; approx_fuzz.R erweitert um filter und regularize.values)
    ("clust", 300, 2000, 20261118, "166"),    # dist, hclust (core/slc_gnu_rbase_clust.cpp)
    ("vec", 300, 2000, 20261119, "166"),      # cut/.bincode, seq.int, median, sort (core/slc_gnu_rbase_vec.cpp)
    ("cor", 300, 2000, 20261120, "166"),      # cor/cov mit Rängen, cov2cor, scale (core/slc_gnu_rbase_cor.cpp)
    ("padj", 300, 2000, 20261121, "166"),     # p.adjust, ecdf (core/slc_gmo_rbase_models.cpp)
    ("fmt", 300, 2000, 20261122, "166"),      # sprintf, formatC, format, round/signif (core/slc_gfm_rbase_fmt.cpp)
    # seit 1.6.2: genauere Formeln (expm1/log1p, CAGR, Periodenaggregation, Copula-Dichte), Fehler in ulp gegen Rmpfr
    ("prec", 300, 2000, 20261123, "166"),
    # seit 1.6.5: Zufallsausdrücke der Regeltexte (RExpr) samt Warnungen; R rechnet mit Basisfunktionen
    ("rexpr", 300, 2000, 20261124, "166"),
    # seit 1.7.0: Kalender-, Füll- und Haltebausteine im Kern (core/slc_gka_kal.cpp)
    ("kal", 300, 2000, 20261125, "166"),
    # seit 1.7.0: Handelstag-Regeln an einer Stelle (trading_mask mit Zusatzregel, Mehrspaltenmaske, sl_kal_termin)
    ("handel", 300, 2000, 20261126, "166"),
    ("sig", 300, 2000, 20261127, "166"),      # seit 1.7.0: Signal-Bausteine im Kern (core/slc_ind_sig.cpp)
    # seit 1.7.0: R-Nachbildungen für Folgen, Einteilen und Datum (core/slc_gnu_rbase_vec.cpp, sl_kal_seq_month)
    ("folge", 300, 2000, 20261128, "166"),
    ("idx", 300, 2000, 20261129, "166"),      # seit 1.7.0: Indexreihen im Kern (core/slc_idx_idx.cpp, core/slc_kon_idx.cpp)
    ("aufb", 300, 2000, 20261130, "166"),     # seit 1.7.0: Datenaufbereitung im Kern (core/slc_gka_kal.cpp, core/slc_kon_kal.cpp)
    ("vol", 300, 2000, 20261131, "166"),      # seit 1.7.0: Volatilität der Signale und der Rotation (core/slk_ind_signal.h)
    ("copalt", 300, 2000, 20261132, "166"),   # seit 1.7.0: alte Copula-Familien und copula_fit ganz im Kern (core/slc_abh_cop.cpp)
    ("st", 300, 2000, 20261133, "166"),       # seit 1.7.0: Statistik-Helfer im Kern (Research-Köpfe, core/slc_gnu_num.h)
    ("bc", 300, 2000, 20261134, "166"),       # seit 1.7.0: Rückrechnung im Kern (core/slc_kon_backcast.cpp)
    ("stb", 300, 2000, 20261135, "166"),      # seit 1.7.0: Bootstrap-Schleifen der Statistik im Kern (core/slk_por_research.h)
    ("pf", 300, 2000, 20261136, "166"),       # seit 1.7.0: Portfolio-Schätzer und -Kennzahlen im Kern (core/slc_por_pf.cpp, Research-Köpfe)
    ("bst", 300, 2000, 20261137, "166"),      # seit 1.7.0: Hilfsrechnungen des Bootstraps im Kern (core/slc_boo_bst.cpp, core/slc_ueb_bst.cpp, Research-Köpfe)
    ("chk", 300, 2000, 20261138, "166"),      # seit 1.7.0: Auslöser und Datenprüfung im Kern (core/slc_kon_chk.cpp, core/slc_sim_chk.cpp)
    ("entp", 300, 2000, 20261139, "166"),     # seit 1.7.0: Entnahme, Tarif, Zielplanung und Regime im Kern (core/slc_ent_wd.cpp, Research-Köpfe)
    ("ana", 300, 2000, 20261140, "166"),      # seit 1.7.0: Signal-Analyse und Periodenrenditen im Kern (core/slc_ind_ana.cpp, core/slc_ueb_ana.cpp)
    ("dep", 300, 2000, 20261141, "166"),      # seit 1.7.0: Kennzahlen von Abhängigkeit und Szenarien im Kern (core/slc_abh_dep.cpp, core/slc_por_scen.cpp, core/slc_sze_scen.cpp, Research-Köpfe)
    ("depr", 300, 2000, 20261142, "166"),     # seit 1.7.0: Periodenrenditen und Abhängigkeitsanalyse im Kern (core/slc_gre_ret.cpp, core/slc_abh_dep.cpp)
    ("scen", 300, 2000, 20261143, "166"),     # seit 1.7.0: Anpassung, Ziehung und Ränder von scenario_copula im Kern (core/slc_abh_scen.cpp)
    ("ep", 300, 2000, 20261144, "166"),       # seit 1.7.0: Rechenteil von scenario_entropy_pooling im Kern (core/slc_por_scen.cpp)
    ("ps", 300, 2000, 20261145, "166"),       # seit 1.7.0: Parametersuche im Kern (core/slc_ueb_ps.cpp, Research-Köpfe)
    ("da", 300, 2000, 20261146, "166"),       # seit 1.7.0: Auswertung und Kennzahlen im Kern (core/slc_aus_da.cpp, core/slc_gnu_num.h, Research-Köpfe)
    ("dab", 300, 2000, 20261147, "166"),      # seit 1.7.0: Benchmark-Kennzahlen, Korrelationen und Aufbereitung der Reihen der Auswertung im Kern (core/slc_aus_da.cpp)
    ("tac", 300, 2000, 20261148, "166"),      # seit 1.7.0: Taktik im Kern (core/slc_tak_tac.cpp: Gewichte, Rotation, Volatilitätssteuerung, tactical_simulation)
    ("ret", 300, 2000, 20261149, "166"),      # seit 1.7.0: Periodenrenditen im Kern (core/slc_gre_ret.cpp: .period_gross, bootstrap_pooled, series_shift_return, .opt_returns, Fensterrenditen)
    ("wdp", 300, 2000, 20261150, "166"),      # seit 1.7.0: Entnahme-Kohorten und Entnahmepfade im Kern (core/slc_ent_wd.cpp)
    ("opt", 300, 2000, 20261151, "166"),      # seit 1.7.0: Portfoliogewichte und Effizienzgrenze im Kern (core/slk_por_research.h: opt_weights, frontier)
    ("wf", 300, 2000, 20261152, "166"),       # seit 1.7.0: Walk-Forward im Kern (core/slk_por_research.h: wf_windows, wf_series)
]
# Protokolle der Zusammenfassung (Schritt 7) mit Zeilen nach MUSTER; danach je FUZZ_REF fz_<name>_{r,py,jl}
ZUSAMMENFASSUNG = ["faelle_diff", "fz_date_py", "fz_date_jl", "fz_rbase_py", "fz_rbase_jl", "fz_tariff", "fz_ind_py",
                   "fz_ind_jl", "fz_cop_gen", "fz_cop_py", "fz_cop_jl", "fz_vine_py", "fz_vine_jl"]
MUSTER = re.compile(r"textgleich|gleich$|gleich \(|^Gesamt|^GESAMT|^sim_fuzz|^[a-z0-9_]+ +[0-9]+ +[0-9]+/[0-9]+|ulp")

status = 0
rep = None
_lock = threading.Lock()


def note(text):
    """Zeile auf die Konsole und in bericht.txt."""
    b = (text + "\n").encode("utf-8", "surrogateescape")
    with _lock:
        sys.stdout.buffer.write(b)
        sys.stdout.buffer.flush()
        with open(rep, "ab") as h:
            h.write(b)


def fail():
    global status
    with _lock:
        status = 1


# Speicher je Prozess (seit 1.6.5, Plan 1.6.5 D): höchster belegter Speicher (ru_maxrss über os.wait4) steht in der
# Ergebniszeile; über SPEICHER_MB (R-Erzeuger: SPEICHER_MB_R) folgt eine Zeile „SPEICHER“ im Bericht (kein Fehler)
SPEICHER_MB = 2048
SPEICHER_MB_R = 3072
# FUZZ_REF: Python und Julia vergleichen höchstens so viele Familien je Prozess (Speicher je Prozess)
FUZZ_GRUPPE = 6


def step(name, log, cmd, env=None, cwd=None, hinweis=False):
    """Schritt mit Protokoll log (stdout und stderr); Ergebniszeile mit Dauer und höchstem Speicher des Prozesses in den
    Bericht; False und status = 1 bei Fehler. hinweis (seit 1.7.0): Ende ungleich 0 nur als Zeile HINWEIS, kein Fehler."""
    t0 = time.time()
    mb = None
    with open(log, "wb") as h:
        try:
            p = subprocess.Popen(cmd, stdout=h, stderr=subprocess.STDOUT, cwd=cwd,
                                 env=None if env is None else {**os.environ, **env})
            _, st, ru = os.wait4(p.pid, 0)
            p.returncode = rc = os.waitstatus_to_exitcode(st)
            mb = ru.ru_maxrss / 1024.0   # Linux: KiB
        except OSError as e:   # Programm fehlt (Shell: Rückgabewert 127, Meldung im Protokoll)
            h.write(("run.py: %s: %s\n" % (cmd[0], e.strerror)).encode())
            rc = 127
    sp = "" if mb is None else ", %d MB" % round(mb)
    grenze = SPEICHER_MB_R if cmd and os.path.basename(cmd[0]) == "Rscript" else SPEICHER_MB
    if mb is not None and mb > grenze:
        note("SPEICHER %s: %d MB (Grenze %d MB je Prozess)" % (name, round(mb), grenze))
    if rc == 0:
        note("ok      %s (%d s%s)" % (name, int(time.time() - t0), sp))
        return True
    if hinweis:
        note("HINWEIS %s (%d s%s; Protokoll %s)" % (name, int(time.time() - t0), sp, log))
        return True
    note("FEHLER  %s (%d s%s; Protokoll %s)" % (name, int(time.time() - t0), sp, log))
    fail()
    return False


class Plan:
    """Schritte mit Voraussetzungen; höchstens `jobs` gleichzeitig. Bereite Schritte beginnen nach Rang (seit 1.6.3:
    Dauer im letzten Bericht, längste zuerst; ohne Angabe in der Reihenfolge des Eintrags). Schritte derselben Gruppe
    laufen nie gleichzeitig (seit 1.6.3, statt „allein“: Julia ein Prozess zur Zeit, daneben die übrigen Schritte).
    Ein Schritt, dessen Voraussetzung scheiterte, entfällt (wie `a and b` bis 1.6.1)."""

    def __init__(self, jobs, dauer=None):
        self.jobs, self.items, self.dauer = max(1, jobs), [], dauer or {}

    def add(self, fn, deps=(), after=(), gruppe=None, vorn=False):
        """fn() -> bool (Name für den Rang: fn.name); deps: Nummern früherer Schritte, die gelingen müssen; after:
        Schritte, die nur fertig sein müssen (auch gescheitert); gruppe: höchstens ein Schritt der Gruppe zugleich;
        vorn: ohne Dauer im letzten Bericht vor allen anderen (lange Schritte). Liefert die Nummer des Schritts."""
        rang = -self.dauer.get(getattr(fn, "name", None), float("inf") if vorn else 0)
        self.items.append((fn, tuple(d for d in deps if d is not None), tuple(d for d in after if d is not None), gruppe,
                           rang))
        return len(self.items) - 1

    def run(self):
        n = len(self.items)
        state = ["warten"] * n            # warten, läuft, ok, fehler, entfällt
        folge = sorted(range(n), key=lambda i: (self.items[i][4], i))
        cv = threading.Condition()

        def work(i):
            try:
                ok = bool(self.items[i][0]())
            except Exception as e:   # noqa: BLE001 - Fehler des Ablaufs selbst melden, nicht hängen bleiben
                note("FEHLER  Ablauf: %r" % (e,))
                fail()
                ok = False
            with cv:
                state[i] = "ok" if ok else "fehler"
                cv.notify_all()

        with cv:
            while True:
                for i in range(n):        # Schritte mit gescheiterter Voraussetzung entfallen
                    if state[i] == "warten" and any(state[d] in ("fehler", "entfällt") for d in self.items[i][1]):
                        state[i] = "entfällt"
                running = state.count("läuft")
                belegt = {self.items[i][3] for i in range(n) if state[i] == "läuft"}
                for i in folge:
                    if running >= self.jobs:
                        break
                    fn, deps, after, gruppe, _ = self.items[i]
                    if (state[i] == "warten" and (gruppe is None or gruppe not in belegt)
                            and all(state[d] == "ok" for d in deps)
                            and all(state[d] in ("ok", "fehler", "entfällt") for d in after)):
                        state[i] = "läuft"
                        running += 1
                        belegt.add(gruppe)
                        threading.Thread(target=work, args=(i,), daemon=True).start()
                if not running:
                    break
                cv.wait()


def dauer_alt(path):
    """Dauer je Schritt aus einem früheren bericht.txt (Zeilen „ok      <Name> (<n> s)“, „FEHLER  <Name> (<n> s; …)“)."""
    d = {}
    for z in lies_zeilen(path) if os.path.isfile(path) else []:
        m = re.match(r"(?:ok|FEHLER) +(.*) \((\d+) s[;),]", z)   # seit 1.6.5 auch mit „, <n> MB“
        if m:
            d[m.group(1)] = int(m.group(2))
    return d


def lies_zeilen(path):
    with open(path, encoding="utf-8", errors="surrogateescape", newline="") as h:
        z = h.read().split("\n")
    return z[:-1] if z and z[-1] == "" else z


def neu(*ordner):
    """Ordner leeren und neu anlegen (rm -rf; mkdir -p)."""
    for d in ordner:
        shutil.rmtree(d, ignore_errors=True)
        os.makedirs(d, exist_ok=True)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def refdir(k):
    return os.path.join(os.environ.get(REFDIR_VAR) or REFDIR_STANDARD, k)


def lies_manifest(k):
    p = os.path.join(refdir(k), "manifest.json")
    if not os.path.isfile(p):
        return None
    with open(p, encoding="utf-8") as h:
        return json.load(h)


def ref_pruefen(k, name, mode, faelle, seed):
    """Abgelegte Referenz der Zufallsprüfung `name` (Modus quick/full) prüfen: (Datei, None) oder (None, Meldung)."""
    hinweis = "tests/werkzeuge/gleichlauf/run.py --ref-erzeugen %s %s" % (k, name)
    m = lies_manifest(k)
    if m is None:
        return None, "Referenz %s fehlt (%s/manifest.json); erzeugen mit %s" % (k, refdir(k), hinweis)
    e = m.get("familien", {}).get(name, {}).get(mode)
    if e is None:
        return None, "Referenz %s ohne %s_fuzz (%s); erzeugen mit %s" % (k, name, mode, hinweis)
    if e.get("faelle") != faelle or e.get("startwert") != seed:
        return None, ("Referenz %s %s_fuzz (%s): %s Fälle, Startwert %s, erwartet %d und %d (FUZZ_REF geändert?); "
                      "neu mit %s --ersetzen" % (k, name, mode, e.get("faelle"), e.get("startwert"), faelle, seed, hinweis))
    f = os.path.join(refdir(k), e["datei"])
    if not os.path.isfile(f):
        return None, "Referenz %s %s_fuzz (%s): Datei %s fehlt; neu mit %s --ersetzen" % (k, name, mode, f, hinweis)
    if sha256(f) != e.get("sha256"):
        return None, "Referenz %s %s_fuzz (%s): Prüfsumme von %s falsch; neu mit %s --ersetzen" % (k, name, mode, f, hinweis)
    skript = os.path.join("tests", "werkzeuge", "gleichlauf", name + "_fuzz.R")
    if os.path.isfile(skript) and sha256(skript) != e.get("skript_sha256"):
        note("Hinweis %s_fuzz.R ist seit der Referenz %s geändert (Prüfsumme des Skripts); bei Abweichungen neu mit %s "
             "--ersetzen" % (name, k, hinweis))
    # seit 1.6.3 auch die Hilfsdateien des Skripts (ref_tools.R mit fuzz_case u. a.); ältere Manifeste haben sie nicht
    for h, v in sorted((e.get("hilfen_sha256") or {}).items()):
        if not os.path.isfile(h) or sha256(h) != v:
            note("Hinweis %s (von %s_fuzz.R geladen) ist seit der Referenz %s geändert (Prüfsumme); bei Abweichungen neu "
                 "mit %s --ersetzen" % (h, name, k, hinweis))
    return f, None


def hilfen(skript):
    """Dateien, die ein R-Skript mit source("…") lädt (Pfade ab der Repo-Wurzel), mit SHA-256."""
    with open(skript, encoding="utf-8") as h:
        pfade = re.findall(r'^\s*source\("([^"]+)"\)', h.read(), re.M)
    return {p: sha256(p) for p in sorted(set(pfade)) if os.path.isfile(p)}


def ref_erzeugen(k, namen, ersetzen, jobs, out):
    """--ref-erzeugen: Referenzausgaben der Kennung k mit der eingefrorenen R-Bibliothek (nur hier geschrieben)."""
    fassung, var, standard = REFLIBS[k]
    reflib = os.environ.get(var) or standard
    if not os.path.isdir(os.path.join(reflib, "SimLev")):
        note("FEHLER  Referenzbibliothek R %s fehlt (%s; %s)" % (fassung, reflib, var))
        return 1
    try:
        ver = subprocess.run(["Rscript", "-e", "cat(as.character(packageVersion('SimLev')), R.version.string, sep = '\\n')"],
                             env={**os.environ, "R_LIBS": reflib}, stdout=subprocess.PIPE, check=True).stdout.decode().split("\n")
    except (OSError, subprocess.CalledProcessError) as e:
        note("FEHLER  Rscript: %s" % e)
        return 1
    if ver[0] != fassung:
        note("FEHLER  %s enthält SimLev %s, erwartet %s (REFLIBS)" % (reflib, ver[0], fassung))
        return 1
    alle = [e for e in FUZZ_REF if e[4] == k]
    unbekannt = [x for x in namen if x not in [e[0] for e in alle]]
    if unbekannt:
        note("FEHLER  nicht in FUZZ_REF mit Referenz %s: %s" % (k, ", ".join(unbekannt)))
        return 1
    wahl = [e for e in alle if not namen or e[0] in namen]
    rd = refdir(k)
    os.makedirs(rd, exist_ok=True)
    m = lies_manifest(k) or {"kennung": k, "familien": {}}
    m.update(fassung=fassung, simlev=ver[0], r=ver[1], bibliothek=reflib)
    plan, ergebnis = Plan(jobs), {}
    note("Referenz %s erzeugen (SimLev %s, %s, %s) nach %s" % (k, ver[0], ver[1], reflib, rd))
    for name, k_quick, k_full, seed, _ in wahl:
        for mode, faelle in (("quick", k_quick), ("full", k_full)):
            if not ersetzen and mode in m["familien"].get(name, {}):
                note("bleibt  %s_fuzz %s (vorhanden; --ersetzen überschreibt)" % (name, mode))
                continue
            tmp = os.path.join(out, "ref_" + k, mode, name)

            def job(name=name, mode=mode, faelle=faelle, seed=seed, tmp=tmp):
                neu(tmp)
                if not step("Referenz %s_fuzz %s (%d) mit R %s" % (name, mode, faelle, fassung),
                            os.path.join(out, "ref_%s_%s_%s.txt" % (k, mode, name)),
                            ["Rscript", "tests/werkzeuge/gleichlauf/%s_fuzz.R" % name, str(faelle), str(seed)],
                            # Ablage wie bis 1.6.2 mit gzip -9 (Arbeitsdateien seit 1.6.3 mit Stufe 1)
                            env={"R_LIBS": reflib, "SIMLEV_FAELLE_DIR": tmp, "SIMLEV_GZIP_STUFE": "9"}):
                    return False
                os.makedirs(os.path.join(rd, mode), exist_ok=True)
                ziel = os.path.join(mode, name + "_fuzz.jsonl.gz")
                shutil.copyfile(os.path.join(tmp, name + "_fuzz.jsonl.gz"), os.path.join(rd, ziel))
                with _lock:
                    ergebnis[(name, mode)] = dict(
                        faelle=faelle, startwert=seed, datei=ziel, sha256=sha256(os.path.join(rd, ziel)),
                        skript_sha256=sha256("tests/werkzeuge/gleichlauf/%s_fuzz.R" % name),
                        hilfen_sha256=hilfen("tests/werkzeuge/gleichlauf/%s_fuzz.R" % name),
                        erzeugt=datetime.datetime.now().astimezone().isoformat(timespec="seconds"))
                return True
            plan.add(job)
    plan.run()
    for (name, mode), e in sorted(ergebnis.items()):
        m["familien"].setdefault(name, {})[mode] = e
    with open(os.path.join(rd, "manifest.json"), "w", encoding="utf-8") as h:
        json.dump(m, h, ensure_ascii=False, indent=1, sort_keys=True)
        h.write("\n")
    note("Referenz %s: %d Dateien neu, Manifest %s" % (k, len(ergebnis), os.path.join(rd, "manifest.json")))
    return status


def vergleich_ref(sprache, log, kopf, refs, protokoll, teil=""):
    """Schritt: ein Prozess (vergleich.py bzw. vergleich.jl) prüft alle Referenzen refs = [(Name, Fassung, Datei)], je
    Name mit eigenem Protokoll protokoll(Name); danach je Name eine Zeile ok/FEHLER wie bis 1.6.2 je Prozess."""
    def job():
        cmd = list(kopf)
        for name, _, gz in refs:
            cmd += ["--protokoll", protokoll(name), gz]
            if os.path.isfile(protokoll(name)):
                os.remove(protokoll(name))
        ok = step("%s FUZZ_REF%s (%d Referenzen)" % (sprache, teil, len(refs)), log, cmd)
        erg = {}
        for z in lies_zeilen(log) if os.path.isfile(log) else []:
            m = re.match(r"Datei (.*): (\d+)/(\d+) \((\d+) s\)$", z)
            if m:
                erg[m.group(1)] = (int(m.group(2)), int(m.group(3)), int(m.group(4)))
        for name, fassung, gz in refs:
            e = erg.get(gz)
            titel = "%s %s_fuzz gegen R %s" % (sprache, name, fassung)
            if e and e[0] == e[1] and e[1] > 0:
                note("ok      %s (%d s)" % (titel, e[2]))
            else:
                note("FEHLER  %s (%s; Protokoll %s)" % (titel, "%d s" % e[2] if e else "ohne Ergebnis", protokoll(name)))
                fail()
                ok = False
        return ok
    job.name = "%s FUZZ_REF%s (%d Referenzen)" % (sprache, teil, len(refs))
    return job


def main(argv):
    global rep
    os.environ["LC_ALL"] = "C.UTF-8"
    os.chdir(ROOT)
    mode, out, build, mods, erzeugen, ersetzen = "quick", os.path.join(HERE, "out"), True, [], None, False
    jobs = min(2, os.cpu_count() or 1)
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--quick":
            mode = "quick"
        elif a == "--full":
            mode = "full"
        elif a in ("--out", "--jobs", "--ref-erzeugen"):
            if i + 1 >= len(argv):
                print("run.py: %s ohne Wert" % a, file=sys.stderr)
                return 2
            v = argv[i + 1]
            i += 1
            if a == "--out":
                out = v
            elif a == "--jobs":
                if not v.isdigit() or int(v) < 1:
                    print("run.py: --jobs braucht eine Zahl >= 1", file=sys.stderr)
                    return 2
                jobs = int(v)
            else:
                if v not in REFLIBS:
                    print("run.py: --ref-erzeugen ohne Kennung aus REFLIBS (%s)" % ", ".join(REFLIBS), file=sys.stderr)
                    return 2
                erzeugen = v
        elif a == "--ersetzen":
            ersetzen = True
        elif a == "--no-build":
            build = False
        elif a == "--ref":
            print("run.py: --ref entfällt seit 1.6.2 (eine abgelegte Referenz, REFLIBS); Referenz erzeugen mit --ref-erzeugen",
                  file=sys.stderr)
            return 2
        elif a.startswith("-"):
            print("run.py: unbekannte Option " + a, file=sys.stderr)
            return 2
        else:
            mods.append(a)
        i += 1
    n = MODUS[mode]
    full = mode == "full"
    os.makedirs(out, exist_ok=True)
    out = os.path.abspath(out)
    rep = os.path.join(out, "bericht.txt")
    dauer = dauer_alt(rep)            # Rang der Schritte (seit 1.6.3): Dauer im letzten Lauf in diesem Ordner
    open(rep, "wb").close()
    o = lambda *p: os.path.join(out, *p)   # noqa: E731
    if erzeugen:
        return ref_erzeugen(erzeugen, mods, ersetzen, jobs, out)

    t_start = time.time()
    note("Gleichlauf %s (%s), Arbeitsordner %s, %d Schritte gleichzeitig" % (
        mode, datetime.datetime.now().astimezone().isoformat(timespec="seconds"), out, jobs))
    plan = Plan(jobs, dauer)
    add = plan.add

    def S(name, *a, **k):
        fn = lambda: step(name, *a, **k)   # noqa: E731
        fn.name = name
        return fn
    JL = "julia"                     # Gruppe: Julia läuft in einem Prozess zur Zeit (Speicher, Übersetzung)

    # 1. Bauen (die drei Sprachen unabhängig voneinander)
    b_r = b_py = b_jl = None
    if build:
        os.makedirs(o("rlib"), exist_ok=True)
        # --preclean: make kennt die Header-Abhaengigkeiten nicht
        b_r = add(S("R CMD INSTALL", o("r_install.txt"), ["R", "CMD", "INSTALL", "--preclean", "-l", o("rlib"), "r"]))
        b_py = add(S("Python build_ext --inplace", o("py_build.txt"),
                     PYP + ["setup.py", "build_ext", "--inplace", "--force"], cwd="python"))
        b_jl = add(S("Julia Pkg.build", o("jl_build.txt"), [*JULIA, "-e", "using Pkg; Pkg.build()"]), gruppe=JL)
    add(S("core/sync.py --check", o("core_sync.txt"), PYI + ["core/sync.py", "--check"]))
    # 6. Abdeckung der Exporte durch den Katalog (liest nur tests/<gruppe>/faelle; seit 1.6.3 im Plan, Bericht danach)
    def exporte():
        with open(o("exporte.txt"), "wb") as h:
            try:
                subprocess.run(PYI + ["tests/werkzeuge/gleichlauf/exporte.py"], stdout=h, stderr=subprocess.STDOUT)
            except OSError as e:
                h.write(("run.py: python3: %s\n" % e.strerror).encode())
        return True   # nur Bericht, wie bis 1.6.2
    add(exporte)

    # 2. Engine-Läufe (Engine-Format; alle Zufallsfälle werden verglichen, im Katalog liegt die Auswahl)
    os.environ["R_LIBS"] = o("rlib")
    engine = not mods
    if engine:
        mods = bereiche()
    for d in ("cases", "stress", "faelle"):
        shutil.rmtree(o(d), ignore_errors=True)
    os.makedirs(o("faelle", "alle"), exist_ok=True)
    gen, cmp = [], []                 # Schritte der Erzeugung, Dateien für Schritt 4
    if "engine" in mods:   # Zufallsprüfung der Engine, nichts abgelegt
        e1 = add(S("erzeugen Engine engine_faelle.R (%d)" % n["ng"], o("gen_engine_faelle.txt"),
                   ["Rscript", "tests/werkzeuge/zufall/engine_faelle.R", o("cases"), str(n["ng"]), "4711"]), [b_r])
        e2 = add(S("erzeugen Engine engine_stress.R (%d)" % n["ns"], o("gen_engine_stress.txt"),
                   ["Rscript", "tests/werkzeuge/zufall/engine_stress.R", o("stress"), str(n["ns"]), "90210"]), [b_r])
        gen.append(add(S("packen Engine-Zufallsfälle", o("zufall_packen.txt"),
                         PYI + ["tests/werkzeuge/zufall/packen.py", out, o("faelle", "alle", "zufall_engine.jsonl.gz")]),
                       [e1, e2]))
        cmp.append(o("faelle", "alle", "zufall_engine.jsonl.gz"))

    # 3. Bereiche erzeugen: Auswahl nach faelle/, alle Fälle nach faelle/alle/ (die Auswahl je Gruppe liest nur
    # faelle_diff.py, Schritt 4b; sonst schreibt der Generator sie nicht, SIMLEV_GEN_NUR_ALLE=1)
    nur_alle = {} if full and engine else {"SIMLEV_GEN_NUR_ALLE": "1"}
    for m in mods:
        if not os.path.isfile("tests/gleichlauf/erzeugen/%s.R" % m):
            note("FEHLER  Generator tests/gleichlauf/erzeugen/%s.R fehlt" % m)
            fail()
            continue
        gen.append(add(S("erzeugen " + m, o("gen_%s.txt" % m), ["Rscript", "tests/gleichlauf/erzeugen/%s.R" % m],
                         env={"SIMLEV_FAELLE_DIR": o("faelle"), "SIMLEV_GEN_SUBSET": str(n["sub"]), "SIMLEV_GEN_ALLE": "1",
                              **nur_alle}), [b_r]))
        cmp.append(o("faelle", "alle", m + ".jsonl.gz"))

    # 3b. Breitenprüfung (seit 1.4.2): die bisherigen Einzelfälle der Bereiche (tests/werkzeuge/breite/<bereich>.R;
    # gleiche Zufallsfolge wie bis 1.4.1), nur hier verglichen, nichts abgelegt
    for m in mods:
        if not os.path.isfile("tests/werkzeuge/breite/%s.R" % m):
            continue
        gen.append(add(S("erzeugen Breite " + m, o("gen_breite_%s.txt" % m), ["Rscript", "tests/werkzeuge/breite/%s.R" % m],
                         env={"SIMLEV_FAELLE_DIR": o("faelle", "alle"), "SIMLEV_GEN_SUBSET": str(n["sub"])}), [b_r]))
        cmp.append(o("faelle", "alle", "breite_" + m + ".jsonl.gz"))

    # 4. Python und Julia gegen alle neu erzeugten Fälle (nach allen Erzeugungen; gescheiterte fehlen in der Liste)
    def vergleich(sprache, log, cmd_kopf):
        def job():
            da = [p for p in cmp if os.path.isfile(p)]
            return step(sprache, log, cmd_kopf + da) if da else True
        job.name = sprache
        return job
    # (wartet auf alle Erzeugungen, auch gescheiterte: deren Datei fehlt dann in der Liste). Seit 1.6.3 liest der Vergleich
    # Fall für Fall (bis 1.6.2 alle Fälle zugleich, Julia rund 4 GB und deshalb allein)
    add(vergleich("Python vergleich.py", o("py_ref.txt"), PYP + ["tests/werkzeuge/gleichlauf/vergleich.py", *ERWARTET]),
        [b_py], gen)
    add(vergleich("Julia vergleich.jl", o("jl_ref.txt"), [*JULIA_VGL, "tests/werkzeuge/gleichlauf/vergleich.jl", *ERWARTET]),
        [b_jl], gen, gruppe=JL, vorn=True)

    # 4b. R neu gegen den Katalog tests/<gruppe>/faelle (Byte für Byte; sonst tests/werkzeuge/erzeugen.py). Nur mit --full
    # und allen Bereichen: In der Teilmenge (--quick) ziehen manche Generatoren ihre zufälligen Eingaben in anderer Folge.
    if full and engine:
        add(S("R neu gegen tests/<gruppe>/faelle (faelle_diff.py)", o("faelle_diff.txt"),
              PYI + ["tests/werkzeuge/gleichlauf/faelle_diff.py", o("faelle")]), [], gen)

    # 5. Zufallsprüfungen (seit 1.3.0): Datumskern, slc_rbase-Kerne, Tarifkern mit R als Orakel; FUZZ_REF gegen die
    # abgelegte Referenz
    if engine or full:
        fz = o("fuzz")
        neu(fz)
        os.makedirs(os.path.join(fz, "date"))
        os.makedirs(os.path.join(fz, "rbase"))
        f = lambda *p: os.path.join(fz, *p)   # noqa: E731
        g = add(S("erzeugen date_fuzz (%d)" % n["date"], o("fz_date_gen.txt"),
                  ["Rscript", "tests/werkzeuge/gleichlauf/date_fuzz.R", f("date"), str(n["date"])]), [b_r])
        add(S("Python date_fuzz", o("fz_date_py.txt"), PYP + ["tests/werkzeuge/gleichlauf/date_fuzz_cmp.py", f("date")]), [g, b_py])
        add(S("Julia date_fuzz", o("fz_date_jl.txt"), [*JULIA_VGL, "tests/werkzeuge/gleichlauf/date_fuzz_cmp.jl", f("date")]),
            [g, b_jl], gruppe=JL)
        g = add(S("erzeugen rbase_fuzz (%d je Kern)" % n["rbase"], o("fz_rbase_gen.txt"),
                  ["Rscript", "tests/werkzeuge/gleichlauf/rbase_fuzz.R", f("rbase"), str(n["rbase"])]), [b_r])
        add(S("Python rbase_fuzz", o("fz_rbase_py.txt"), PYP + ["tests/werkzeuge/gleichlauf/rbase_fuzz_cmp.py", f("rbase")]), [g, b_py])
        add(S("Julia rbase_fuzz", o("fz_rbase_jl.txt"), [*JULIA_VGL, "tests/werkzeuge/gleichlauf/rbase_fuzz_cmp.jl", f("rbase")]),
            [g, b_jl], gruppe=JL)
        add(S("R tariff_fuzz (%d je Teil)" % n["tariff"], o("fz_tariff.txt"),
              ["Rscript", "tests/werkzeuge/gleichlauf/tariff_fuzz.R", str(n["tariff"]), "20261101"]), [b_r])
        # seit 1.6.6: Zufallsfamilie ind der Indikatorbibliothek mit dem aktuellen R als Orakel (für die neuen
        # Funktionen gibt es keine Referenz der Vorversion); Python und Julia mit vergleich.py/vergleich.jl
        os.makedirs(os.path.join(fz, "ind"))
        g = add(S("erzeugen ind_fuzz (%d)" % n["ind"], o("fz_ind_gen.txt"),
                  ["Rscript", "tests/werkzeuge/gleichlauf/ind_fuzz.R", str(n["ind"]), "20261125"],
                  env={"SIMLEV_FAELLE_DIR": f("ind")}), [b_r])
        add(S("Python ind_fuzz", o("fz_ind_py.txt"),
              PYP + ["tests/werkzeuge/gleichlauf/vergleich.py", *ERWARTET, f("ind", "ind_fuzz.jsonl.gz")]), [g, b_py])
        add(S("Julia ind_fuzz", o("fz_ind_jl.txt"),
              [*JULIA_VGL, "tests/werkzeuge/gleichlauf/vergleich.jl", *ERWARTET, f("ind", "ind_fuzz.jsonl.gz")]), [g, b_jl], gruppe=JL)
        # seit 1.6.6: Zufallsfamilie cop der Copula-Familien im Kern (core/slc_abh_cop.cpp) und von copula_fit,
        # ebenso mit dem aktuellen R als Orakel
        os.makedirs(os.path.join(fz, "cop"))
        g = add(S("erzeugen cop_fuzz (%d)" % n["cop"], o("fz_cop_gen.txt"),
                  ["Rscript", "tests/werkzeuge/gleichlauf/cop_fuzz.R", str(n["cop"]), "20261126"],
                  env={"SIMLEV_FAELLE_DIR": f("cop")}), [b_r])
        add(S("Python cop_fuzz", o("fz_cop_py.txt"),
              PYP + ["tests/werkzeuge/gleichlauf/vergleich.py", *ERWARTET, f("cop", "cop_fuzz.jsonl.gz")]), [g, b_py])
        add(S("Julia cop_fuzz", o("fz_cop_jl.txt"),
              [*JULIA_VGL, "tests/werkzeuge/gleichlauf/vergleich.jl", *ERWARTET, f("cop", "cop_fuzz.jsonl.gz")]), [g, b_jl], gruppe=JL)
        # seit 1.6.6: Zufallsfamilie vine (Vine-Copulas im Kern, copula_vine_fit, scenario_copula neu),
        # ebenso mit dem aktuellen R als Orakel
        os.makedirs(os.path.join(fz, "vine"))
        g = add(S("erzeugen vine_fuzz (%d)" % n["vine"], o("fz_vine_gen.txt"),
                  ["Rscript", "tests/werkzeuge/gleichlauf/vine_fuzz.R", str(n["vine"]), "20261127"],
                  env={"SIMLEV_FAELLE_DIR": f("vine")}), [b_r])
        add(S("Python vine_fuzz", o("fz_vine_py.txt"),
              PYP + ["tests/werkzeuge/gleichlauf/vergleich.py", *ERWARTET, f("vine", "vine_fuzz.jsonl.gz")]), [g, b_py])
        add(S("Julia vine_fuzz", o("fz_vine_jl.txt"),
              [*JULIA_VGL, "tests/werkzeuge/gleichlauf/vergleich.jl", *ERWARTET, f("vine", "vine_fuzz.jsonl.gz")]), [g, b_jl], gruppe=JL)
        # Zufallsfälle der FUZZ_REF-Familien: R neu erzeugt, Python und Julia dagegen; fehlt die abgelegte Referenz der
        # Vorversion oder passt sie nicht, entfällt nur der Hinweis-Vergleich R neu gegen R der Vorversion.
        # Python und Julia je ein Prozess für alle Referenzen (seit 1.6.3; Protokolle weiter je Name)
        refs, gens = [], []
        for name, k_quick, k_full, seed, ref in FUZZ_REF:
            fassung = REFLIBS[ref][0]
            k = k_full if full else k_quick
            r_file = "tests/werkzeuge/gleichlauf/%s_fuzz.R" % name
            ref_gz, msg = ref_pruefen(ref, name, mode, k, seed)
            if ref_gz is None:
                # ohne abgelegte Referenz entfällt nur der Hinweis-Vergleich mit der Vorversion; R neu und die Vergleiche
                # Python/Julia gegen R neu laufen weiter
                note("HINWEIS %s_fuzz: %s; Vergleich mit R %s entfällt" % (name, msg, fassung))
            new_gz = f(name + "_new", name + "_fuzz.jsonl.gz")
            neu(f(name + "_new"))
            g = add(S("erzeugen %s_fuzz R neu (%d)" % (name, k), o("fz_%s_new.txt" % name),
                      ["Rscript", r_file, str(k), str(seed)], env={"SIMLEV_FAELLE_DIR": f(name + "_new")}), [b_r])
            # seit 1.7.0 nur Hinweis: Änderungen gegen die Vorversion prüft die Änderungsbilanz
            if ref_gz is not None:
                add(S("Vergleich %s_fuzz R neu gegen R %s" % (name, fassung), o("fz_%s_r.txt" % name),
                      PYI + ["tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py", ref_gz, new_gz], hinweis=True), [g])
            refs.append((name, "neu", new_gz))
            gens.append(g)
        # seit 1.7.0 Python und Julia gegen R neu (bis 1.6.6 gegen die abgelegte Referenz); je Prozess höchstens
        # FUZZ_GRUPPE Familien, damit der Speicher je Prozess begrenzt bleibt
        for i in range(0, len(refs), FUZZ_GRUPPE):
            r_, g_, t = refs[i:i + FUZZ_GRUPPE], gens[i:i + FUZZ_GRUPPE], i // FUZZ_GRUPPE + 1
            add(vergleich_ref("Python", o("fz_py_%d.txt" % t), PYP + ["tests/werkzeuge/gleichlauf/vergleich.py", *ERWARTET], r_,
                              lambda name: o("fz_%s_py.txt" % name), " Teil %d" % t), [b_py, *g_])
            add(vergleich_ref("Julia", o("fz_jl_%d.txt" % t), [*JULIA_VGL, "tests/werkzeuge/gleichlauf/vergleich.jl", *ERWARTET],
                              r_, lambda name: o("fz_%s_jl.txt" % name), " Teil %d" % t), [b_jl, *g_], gruppe=JL, vorn=True)
    plan.run()

    # 6. Abdeckung der Exporte durch den Katalog (ohne Fall nur export_dashboard, schreibt eine Datei)
    z = lies_zeilen(o("exporte.txt")) if os.path.isfile(o("exporte.txt")) else []
    note("        " + (z[0] if z else ""))

    # 7. Zusammenfassung: in den Bericht die Ergebniszeilen je Protokoll, auf die Konsole nur die Gesamtzeilen
    note("")
    gruppen = [(p, re.compile(r"bitgleich|^Gesamt"), re.compile(r"^Gesamt")) for p in ("py_ref", "jl_ref")]
    namen = ZUSAMMENFASSUNG + ["fz_%s_%s" % (name, s) for name, *_ in FUZZ_REF for s in ("r", "py", "jl")]
    gruppen += [(p, MUSTER, re.compile(r"^Gesamt|^GESAMT")) for p in namen]
    for p, muster, gesamt in gruppen:
        if not os.path.isfile(o(p + ".txt")):
            continue
        note("== " + p)
        z = lies_zeilen(o(p + ".txt"))
        with open(rep, "ab") as h:
            h.writelines((x + "\n").encode("utf-8", "surrogateescape") for x in z if muster.search(x))
        sys.stdout.buffer.writelines(("   " + x + "\n").encode("utf-8", "surrogateescape") for x in z if gesamt.search(x))
        sys.stdout.buffer.flush()
    note("Laufzeit %d s" % int(time.time() - t_start))
    note("Gleichlauf: ABWEICHUNG oder Fehler (siehe oben)" if status else "Gleichlauf: R, Python und Julia gleich")
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
