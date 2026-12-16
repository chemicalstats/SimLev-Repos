# Werkzeuge für Ordnung, Abnahme und Einfrieren

Alle Werkzeuge: nur Standardbibliothek, Aufruf `python3 -I -B`, Ausgaben außerhalb des Repositorys (Arbeitsordner als
Argument), deterministisch. Messungen und Julia nur unter den Sperren `bench.lock` bzw. `julia.lock`.

| Werkzeug | Zweck |
|---|---|
| `laufzaehler.py` | Zählbau (`-O0 -g --coverage -fprofile-update=atomic`) in einer Kopie; gcov-Auswertung je Kernfunktion und Zeile für R, Python, Julia |
| `huellenzaehler.py`, `huellenzaehler.R` | Hüllenzähler für den Zählbau: ausgeführte Zeilen der Python-Hülle (`sys.monitoring`) bzw. Aufrufe je R-Funktion (`trace`), auch in Fork-Kindern (multiprocessing, mcparallel), die im Zählbau zusätzlich ihre Kernzähler über `sl_zaehl_sichern` schreiben; Zusammenführen für `lauf_einheiten.py` |
| `zaehllauf.py` | Voller Zähllauf mit einem Befehl in einer Kopie (Quelle `git archive HEAD` oder ein vorhandener Baum): Zählbau, Gesamtlauf je Sprache mit `SIMLEV_TEST_PARALLEL=2` unter den Hüllenzählern, je Fall-Datei ein eigener Lauf, Auswertung nach `lauf.tsv`, `nie_aufgerufen.tsv`, `faelle.tsv`; Stufen mit Marken (Wiederaufsetzen nach Abbruch); `--check` gegen `register/` |
| `pruefplan.py` | Prüfplan `register/pruefplan.csv` je Einheit und Sprache (Klasse, Zeuge, Kernfunktion, prüfende Tests, Fälle) aus Einheitenregister, Aufrufkarte, `lauf.tsv` und `faelle.tsv`; `--check` gegen den abgelegten Plan |
| `register.py` | Einheitenregister `einheiten.tsv` (Rümpfe, Konstanten, Dateireste; C/C++ über den clang-AST mit qualifizierten Namen) und Aufrufkanten des Kerns |
| `karte_pruefen.py` | Aufrufkarte aller Sprachen; Prüfungen: eine Ordnung je Datei (ein Paar Bereich/Schicht), Schichtregel H → B → K (Ziel im Wirtsrahmen IHO erlaubt), eingefroren ruft nicht eingefroren; mit `--stufen` die Stufenrichtung (nur lesend, Ausnahmen in `stufenrichtung_erlaubt.tsv`) |
| `fingerabdruck.py` | SHA-256 je Einheit ohne Kommentare (Python über `ast`); Vergleich zweier Stände |
| `einfrieren.py` | Frostregister je Bereich und Einheit; Prüfen, Ergänzen ohne Auftauen, Auftauen |
| `paketblatt.py` | Dateien, die ein Paket ändern darf (mit Kopien, roxygen-Ergebnissen, Register); Abbruch bei eingefrorenen Dateien |
| `verlagerung.py` | Fundstellen von `restliste.py` je Einheit nach der Positivliste der Hüllenstellen eingeordnet |
| `messen.py` | Zeit am Nutzeraufruf: Minimum aus 21 Werten je frischem Prozess, k Prozesse je Variante, Mann-Whitney mit Bestätigung; Elementarfunktionen gegen MPFR |
| `patch_archiv.py` | Patch-Archiv gegen den zuletzt gelieferten Stand mit Löschliste, Manifest und Prüfskript |
| `bau_tabelle.py` | Bau-Tabelle `core/dateien.tsv` aufnehmen; daraus `Makevars`, `Makevars.win` und Julia-Ladefolge erzeugen und prüfen |
| `huelle_zerlegen.py` | Zerlegeschritt einer Hüllendatei nach Bereich (Schrittart huelle_zerlegen): Einheiten mit Kommentar und roxygen in die Teile ihrer Bereiche, Kopfkommentar je Teil; Bau-Tabelle und `umbenennung.tsv` nachgeführt |
| `huelle_zerlegen_py.py` | Zerlegeschritt eines Python-Hüllenmoduls nach Bereich oder Umbenennung (Schrittart huelle_zerlegen) mit Nachführen aller Importe, Modulaliase, Zugriffsfunktionen, `_LAZY` und des eingebetteten Fallcodes (Modulaliase über mehrere Teile mit `namensraum` aus `tests/lib`); Bau-Tabelle, `fest.tsv` und `umbenennung.tsv` nachgeführt |
| `pruefzugang.py` | Prüfzugang abtrennen (Schrittart pruefzugang), R: Einheiten, die nur die Tests rufen, mit Kommentar und roxygen nach `r/R/pz_<ber>.R` in der Folge der Quellen; Bau-Tabelle (rolle `pruefzugang`), `fest.tsv` und `umbenennung.tsv` nachgeführt; Abbruch bei Dateicode im wandernden Abschnitt |
| `bindung_pruefen.py` | Aufrufstellen der Bindungen gegen die C-Deklarationen (sl_* aus `core/slc*.h`, simlev_c_* aus `core/cabi_*`): Julia-ccall (Symbol, Zahl und Typ je Position, Rückgabe; `SLib.<f>(…)` gegen die Bindungsfunktion), R (`b_*.cpp` gegen `init.cpp` und `.Call` in `r/R`; Argumentzahl der sl_*-Aufrufe), Python (Argumentzahl der sl_*-Aufrufe; `_ext.<f>(…)` gegen das Format von `PyArg_ParseTuple`); Ausnahmen in `bindung_pruefen_erlaubt.tsv`; `--check` Ende 1 bei Befunden |
| `verweise.py` | Keine Entwicklungsverweise im Repository (Paketkennungen, Entscheidungsnummern, Nutzerentscheidungen mit Datum, Pfade der Entwicklungsumgebung, Schrittarten, Sollwertpakete, Konzeptverweise) in verfolgten Textdateien, ohne git über `os.walk`; Ende 1 bei Funden |
| `py_aufloesung.py` | Namensauflösung aller Funktionen der Python-Hülle (Prüfung namensaufloesung für Python): Tabelle je Stand, Vergleich vorher/nachher (Befehle, Importgruppen, Einhüllung, aufgelöste Ziele) |
| `huelle_zerlegen_jl.py` | Zerlegeschritt einer Julia-Hüllendatei nach Bereich oder Umbenennung (Schrittarten huelle_zerlegen und ladefolge): Einträge in die Teile ihrer Bereiche, Modulrahmen für Moduldateien, Reihenfolge der Teile nach dem, was beim Laden gebraucht wird; include-Zeilen, Bau-Tabelle, `fest.tsv` und `umbenennung.tsv` nachgeführt |
| `jl_teile.jl` | Parser für `huelle_zerlegen_jl.py`: oberste Einträge einer Julia-Datei mit definierten, beim Laden ausgewerteten und allen Bezeichnern |
| `jl_bindungen.jl` | Bindungen und Methodensignaturen aller Module der Julia-Hülle (Prüfung namensaufloesung für Julia): Tabelle je Stand, bytegleich bei reinen Verschiebungen |
| `bindung_jl.py` | Schrittart jl_bindung: ccall-Stellen der Julia-Hülle in Bindungsfunktionen `julia/src/b_<ber>.jl` (Modul SLib, Name gleich dem C-Symbol) verlegen; Prüfung gegen einen Stand (Einsetzen der Bindungsfunktion ergibt den alten ccall-Text, keine ccall-Stelle mehr außerhalb der Bindungen) |
| `jl_ccall.jl` | Parser für `bindung_jl.py`: ccall-Stellen und Aufrufe `SLib.<f>(…)` mit Byte-Bereichen |
| `importe_frisch.py` | Jedes Modul des Python-Pakets einzeln in einem frischen Prozess importieren (Importzyklen zeigen sich nur beim ersten Laden); Teil der Prüfung gleichstand |
| `umbau_pruefen.py` | Pflichtprüfungen eines Umbauschritts je Schrittart (Paketblatt, Fingerabdrücke, Maschinencode, Symbole, Referenzfälle, Schnittstelle, Karte, Testdiff) |

## Zähllauf und Prüfplan

    python3 -I -B tests/werkzeuge/ordnung/zaehllauf.py (--git . | --baum <stand>) --arbeit <ordner> --aus <ordner> [--check]
    python3 -I -B tests/werkzeuge/ordnung/pruefplan.py --arbeit <ordner> [--check]

Der Zähllauf braucht R, Python und Julia mit den Testabhängigkeiten und dauert Stunden; ein zweiter Aufruf mit demselben
`--arbeit` setzt an der ersten offenen Stufe an. Nach dem Zähllauf `lauf.tsv`, `nie_aufgerufen.tsv` und `faelle.tsv` aus
`--aus` nach `register/` übernehmen, dann `pruefplan.py` ohne `--check` (die Aufrufkarte entsteht in `--arbeit`).

## Schrittarten und Prüfungen

Die Werkzeuge nennen Umbauschritte mit Schrittarten (Wert von `--schrittart` in `umbau_pruefen.py`). Ein Umbauschritt zerlegt, verschiebt, benennt um, lagert aus oder
ordnet um; er ändert nie den Inhalt einer Rechnung.

| Schrittart | Schritt |
|---|---|
| `datei_umbenennen` | Kerndatei umbenennen oder verschieben |
| `kopfkern_zerlegen` | Kopfkern in gleich eingebundene Teile zerlegen |
| `cpp_zerlegen` | `.cpp`-Datei des Kerns zerlegen |
| `verteilerzweig` | Verteilerzweig (Marke) zu eigener Funktion |
| `verteiler_aufloesen` | Rechenart des Verteilers als eigene Kernfunktion im Kopf ihres Zielbereichs mit eigener Bindung je Sprache; Aufrufstellen der Hüllen auf die Bindung umgestellt; Symbole gegen eine erwartete Liste (`--symbole-erwartet`), Fingerabdruck als Ersatz (Kern nur verlegt, Bindungen nur ergänzt) |
| `wirt_teilen` | Wirt der Bindung teilen (`b_*.cpp`, C-Hülle für Julia, `_ext_*.cpp`) |
| `huelle_zerlegen` | Hüllendatei zerlegen oder umbenennen |
| `jl_bindung` | `ccall`-Stellen der Julia-Hülle in Bindungsfunktionen `b_<ber>.jl` |
| `auslagern` | Nachweislich nie gerufene Einheit auslagern (Ablage außerhalb des Repositorys) |
| `kopfkern_umordnen` | Im Kopfkern umordnen |
| `bauumstellung` | Bau umstellen (Schalter, Bau-Tabelle) |
| `bindung_zusammenlegen` | Bindungsdateien zusammenlegen |
| `sammeldatei_umordnen` | Sammeldatei in Blöcke umordnen |
| `ladefolge` | Ladefolge einführen oder ändern (`Collate`, Folge der `include`) |
| `pruefzugang` | Prüfzugang abtrennen: Einheiten, die nur die Tests erreichen, nach `pz_<ber>` |
| `umschluesseln` | Register umschlüsseln, alte Dateinamen in Kommentaren ersetzen |

Die Prüfungen (dateiliste bis testdiff) und welche je Schrittart Pflicht ist, stehen im Kopf und in der Tabelle von
`umbau_pruefen.py`.

## Stufenrichtung

    python3 -I -B tests/werkzeuge/ordnung/karte_pruefen.py --repo . --register <ordner> --stufen --aus <kanten.tsv> \
        [--verstoesse <tsv>] [--paare <tsv>] [--erlaubt <tsv>] [--check]

Ein Bereich benutzt nur Bereiche derselben oder einer inneren Stufe. Die Stufen stehen allein in `zuordnen.py`
(`STUFE`, `FOLGE`, `INFRA`; Wirtsrahmen IHO, GKX −1, Grundlagen 0, GMO und GRX 0,5, Daten KON, IDX, IND 1, SIM 2,
AUS 3, Fachbereiche 4, Infrastruktur 5); `STRUKTUR.md` (Abschnitt „Ordnung“) erzeugt `tests/schnittstelle/make_struktur.py`
daraus. `<ordner>` enthält `einheiten.tsv` mit der Spalte `bereich` und `kanten_kern.tsv` aus demselben Stand
(`register.py erzeugen`); das Werkzeug schreibt dort nichts. Kanten: die Aufrufkarte (Kern, Bindungen, Hüllen,
Bezüge), `#include` (C/C++), `kontext` und `einbettung` (ein Kopf übersetzt nur hinter einer einbindenden Datei, die
ihm Namen mitbringt; der Wirtsrahmen IHO/GKX zählt nicht als Einbettung), Python-Importe, Julia `include`, `using`,
`import` (nicht `import ..SimLev` ohne Namensliste; die `include`-Zeilen eines Modulrahmens laden die Datei nur und
zählen nicht als Benutzung, Befund `laden`); jede Rechenart der Research-Köpfe hat eine eigene Bindung je
Sprache, ihre Kanten (Hülle -> Bindung -> Kernfunktion) sind gewöhnliche Aufrufkanten. `--aus` listet jede
Kante zwischen verschiedenen Bereichen mit Datei, Name, Bereich, Stufe und Schicht beider Enden, Art, Sprache,
Befund (`stufe`, `bereich_unbekannt`, `erlaubt`, `laden`, `ohne_bereich`, `mehrdeutig` bei mehreren gleichnamigen Kandidaten,
leer) und der Zahl der Kanten des Bereichspaars;
`--verstoesse` nur die Befunde `stufe` und `bereich_unbekannt`, `--paare` die Zählung je Bereichspaar.
`stufenrichtung_erlaubt.tsv` (von Hand; Spalten `quelle_bereich`, `ziel_bereich`, `muster`, `grund`; fnmatch, `muster`
gegen `<datei>:<name> -> <datei>:<name>`) enthält nur die von der Regel ausgenommene Infrastruktur IPR, IRN, IAU und ILS,
keine Ausnahmen für einzelne Verstöße. `--check`: Ende 1 bei Befunden.

## Bindungen gegen die C-Deklarationen

    python3 -I -B tests/werkzeuge/ordnung/bindung_pruefen.py --repo . [--check] [--aus <tsv>]

Vor und nach jeder Änderung an Parameterlisten des Kerns laufen lassen. Befunde stehen einzeln in der Ausgabe;
„nicht geprüft“ (Funktion als Wert, `*args`, `.Call(fun, …)`) nur in der TSV. R und Python: nur Argumentzahl.
