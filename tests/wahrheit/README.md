# Wahrheitsfälle

Sollwerte mit unabhängiger Quelle (Handrechnung, Gegenrechnung in höherer Genauigkeit, Referenzpaket, bekannte Wahrheit
einer Fallkonstruktion) als ausführbare Fälle. Ein Fall urteilt je Messgröße „erfuellt“ oder „verfehlt“; „verfehlt“ ist ein
Ergebnis für das Bereichspaket, kein Fehler des Laufs.

| Datei / Ordner | Inhalt |
|---|---|
| `quellen.tsv` | je Sollwert: Kennung, Bereich, Abschnitt (Verkauf, Handelstage, Mittel und Varianz, Fenster, Indikatorregeln, Vorbereiteter Lauf, Rückrechnung, GEL, Skalentest, Steuer), Sollwert, Schranke, Quelle, Fall, Sprachen |
| `faelle/` | die Fälle: `<fall>.R` (R), `<fall>.py` (Python, für Sprache C die Gegenrechnung aus `core/`); `gemein.R`, `gemein.py` (Aufruf, Urteil, Fingerabdruck), `daten.R`, `daten.py` (Kurse, in beiden Sprachen bitgleich erzeugt) |
| `soll/` | Bezüge der Fälle: `verkauf_laeufe_R.tsv`, `verkauf_laeufe_py.tsv` (Fingerabdrücke Stand 1.7.1), `gel_glibc.tsv` (feste glibc-2.39-Zahlen), `rueckrechnung_bester.tsv` (bester bekannter Schätzer je Fall) |
| `run.py` | führt die Fälle aus und prüft, dass jeder Sollwert in jeder genannten Sprache ein Urteil hat |
| `quellen/` | Gegenrechnungen, Erzeuger und Sollwert-Tabellen, aus denen die Fälle gebaut sind (siehe unten) |
| `rein/` | reine Fälle für den Bereichslauf (je Datei `<BEREICH>.py` nur Exporte dieses Bereichs; Bausteine anderer Bereiche baut `vorbereiten.py` in einem nicht gezählten Prozess), Läufer `lauf.py` |

Ausführen (aus der Repo-Wurzel, `LC_ALL=C.UTF-8`, rund 3,5 min):

```
python3 -I -B tests/wahrheit/run.py --r-lib <R-Bibliothek mit SimLev> --python <Ordner mit dem Paket simlev> --aus <Ordner außerhalb des Repositorys> [--nur <Kennung oder Präfix> ...]
```

Ergebnis: `<aus>/ergebnis.tsv` (id, sprache, groesse, ist, soll, urteil), `<aus>/laeufe.tsv` (Sekunden und Rückgabe je Fall),
Protokolle je Fall; die Gegenrechnungen werden nach `<aus>/bau` gebaut. Rückgabewert 0, wenn jeder ausgewählte Sollwert in
jeder genannten Sprache ein Urteil hat. Die Bezüge in `soll/` werden nur bei einer freigegebenen Ergebnisänderung neu
geschrieben (`Rscript faelle/verkauf_bitgleich.R <lib> <ergebnis.tsv> erzeugen`, entsprechend in Python).

Sprachen: Sollwerte des Kerns laufen in R oder Python (die Bindungen der dritten Sprache prüft der Gleichlauf),
Sollwerte mit eigener Hüllenrechnung (Simulation, vorbereiteter Lauf, Kennzahlen, Skalentest, Steuer) in R und Python,
Gegenrechnungen der Grundlagen (Mittel, Varianz, Elementarfunktionen) als C gegen `core/`. Der Tagespfad hat bis zum
Prototyp keinen Sollwert.

## Reine Fälle und Bereichslauf

Ein reiner Fall ruft Exporte genau eines Bereichs (`register/exporte.tsv`); `lauf.py` prüft das je Datei, lässt jeden
Bereich in einem eigenen Prozess gegen einen Zählbau laufen (`tests/werkzeuge/ordnung/laufzaehler.py bauen --sprache
Python`) und wertet die Ausführungen je Kernfunktion aus; mit `--zu` werden sie mit einem vorhandenen Bereichslauf
zusammengeführt (Eingabe für `zuordnen.py --bereichslauf`); `--bereiche` beschränkt den Lauf auf einzelne Bereiche
(Scheiben eines langen Laufs, danach mit `--zu` zusammenführen):

```
python3 -I -B tests/wahrheit/rein/lauf.py --kopie <Zählbau> --aus <Ordner außerhalb> [--zu <vorhandener Bereichslauf>] [--nur-pruefen] [--bereiche ABH,AUS,...]
```

Je Bereich mit Python-Exporten (außer IPR und IAU) gibt es eine Datei `<BEREICH>.py`. Ihre Fälle rufen jeden rechnenden
Export des Bereichs mindestens einmal, und zwar mit den Argumentformen, die im Kern andere Rechenwege wählen (jede
`method`, Verteilung, Copula-Familie, Kovarianzart, Regel, mit und ohne Steuer, Vektor- und Tabellenform mit jeder
Handelstagsregel usw.). Die Fälle rechnen nur, sie prüfen kein Ergebnis; Reihen, Pfadzahlen und Wiederholungen sind
klein gehalten, weil der Zählbau ohne Optimierung läuft. Ergebnisklassen (z. B. `SimLevResult`, `SimLevVine`) werden
nicht direkt gebaut; ihre Instanzen entstehen in den Fällen der erzeugenden Funktion, Druck und Zeichnung (`repr`,
`summary`, `plot` ohne Datei) laufen dort mit. Eingaben aus anderen Bereichen (Strategien, Bausteine der Simulation,
Bootstrap-Pfade, Studien, Simulationsergebnisse, Szenarien, Kalendertagstabellen mit `filled`, Steuerprofile) baut
`vorbereiten.py` in einem nicht gezählten Prozess; Hilfen für simulierte Daten mit Abhängigkeit bzw. GARCH-Schwankung
liegen in `gemein_rein.py` (`korr_daten`, `garch_daten`). Dateien schreiben die Fälle nur in den Ausgabeordner des Laufs.

## Quellen

`quellen/` enthält Gegenrechnungen, Erzeuger und Sollwert-Tabellen, aus denen die Wahrheitsfälle der Bereiche
gebaut werden. Jede Datei steht mit SHA-256 (erste 16 Stellen) und Aufruf in [`quellen/MANIFEST.tsv`](quellen/MANIFEST.tsv);
`quell_sha16` ist der Stand vor der Übernahme, `ziel_sha16` der Stand hier (feste Pfade durch Argumente ersetzt).

| Ordner | Inhalt |
|---|---|
| `gemein/` | `gen.R`: Kurse an n Handelstagen Mo–Fr für k Anlagen, gleiche Strategie je Anlage |
| `verkauf/` | Verkaufsrechnung mit trägen Lot-Vorsummen: Änderung (`sell_count_lazy.diff`, `patch_lazy.py`), Bitgleichheit, Kernzeit |
| `simulation/` | vorbereiteter Lauf mit fremden Kursen, Gewinn je Verkauf, Geldmarkt mit risikolosem Zins (Überschussrendite 0) |
| `handelstage/` | Handelstagsregeln gegen bekannte Wahrheit; Schwelle wiederholter Werktage; Erzeuger und Tabellen |
| `summe/` | Summe, Mittel, Varianz: Kernregel gegen kompensierte Wege, Wahrheit in `__float128` |
| `gleitend/` | gleitende Varianz, Korrelation, Steigung in O(n) gegen Zwei-Durchgang in `__float128` |
| `rueckrechnung/` | Zustandsraum-Schätzer (`llgls.c`), verteilter Nachlauf, Blockziehen der Reststreuung, Deflationierung |
| `laufzaehler/` | Laufzähler aus gcov (Kern je Sprache und je Bereich), Zählbau Julia und R |
| `elementar/` | eigene Elementarfunktionen und Mittelregel gegen glibc bzw. `__float128` |

Bauen der C/C++-Gegenrechnungen: `bash tests/wahrheit/quellen/bau.sh core <ausgabeordner>`. R-Skripte erhalten
Bibliothek, Ausgabeordner und Ort der gebauten `.so` als Argumente (siehe `MANIFEST.tsv`); Ausgaben nie in diesen Ordner.
Zeitmessungen nur unter der Messsperre (`flock` auf `bench.lock`). Mit `LC_ALL=C.UTF-8` erzeugen die Erzeuger die Tabellen hier
Byte für Byte neu.
