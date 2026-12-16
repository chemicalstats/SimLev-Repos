# register/ – Funktionsregister, Grenzen und Gleichstandsregeln

Zweck: eine Quelle je Export (Kernvertrag Regel 10), je fester Grenze oder Schwelle des Kerns (Regeln 7 und 9) und je
Auswahl (Regel 8). Erzeugt und geprüft mit `tests/werkzeuge/register/register.py`; die erzeugten Spalten nicht von
Hand ändern.

## funktionen.tsv

Eine Zeile je Exportname aus `r/NAMESPACE` (export, S3method), `simlev.__all__` und den Exporten des Julia-Moduls
`SimLev` (gleicher Name = gleiche Zeile).

- erzeugt: `name`, `sprachen`, `datei_r|py|jl` (Datei:Zeile der Definition), `args_r|py|jl` (Argumente mit
  Standardwerten wie im Quelltext; Python `*` vor Schlüsselwortargumenten, Julia `;`), `meldungen` (Schlüssel der
  Tabelle `eingabe` aus `core/meldungen.tsv`, die die Funktion oder ihre internen Hilfen an Prüf- und Meldungsfunktionen
  übergeben), `hilfe_r` (Rd-Datei mit `\alias`), `hilfe_py|jl` (Datei:Zeile mit Docstring), `n_kern`, `kern`
  (erreichte Kernfunktionen laut Kernkarte, alle Sprachen zusammen).
- von Hand: `quelle` (Spezifikation, Literatur), `massstab` (Sollwert oder Vergleich), `status` (`offen`, sonst frei),
  seit 1.7.1 `experimentell` (leer, sonst die experimentelle Funktion oder Option mit Grund und Verweis auf den
  Hilfeabschnitt „Experimentell“; der Hinweis erscheint je Sitzung einmal über `.sl_experimentell` in R,
  `simlev._ipr_pruefen._experimentell` in Python, `SimLev._experimentell` in Julia, Text `exp.hinweis` in
  `core/meldungen.tsv`, abschaltbar mit `SIMLEV_EXPERIMENTAL=0`). Beim Neuerzeugen bleiben sie je Name erhalten.

## grenzen.tsv

Feste Grenzen und Schwellen des Kerns (Kernvertrag Regeln 7 und 9): eine Zeile je benannter Konstante. Kennungen:
Modelle `M…` und Engine `E…` (Review Tabellen 09 und 11; mehrere Konstanten aus einer Review-Zeile mit Buchstaben,
z. B. `M045a`), übrige Kerndateien `X…`, Rundungen von Stückzahlen in der Engine `R…`.

- Konstantenzeile (`name` gesetzt): `name` ist der Bezeichner, der in `datei` als `#define`, `constexpr` oder
  `static const` definiert ist; erzeugt werden `zeile` und `ausdruck` (Definitionszeile ohne Kommentare), `wert`,
  `funktion` (Funktionen mit Fundstellen, durch Komma getrennt) und `fundstellen` (Zahl der Verwendungen in der Datei;
  Rümpfe von `#define`-Makros zählen mit, andere Präprozessorzeilen nicht).
  Die Schwellen stehen je Datei als Block oben (`/* Benannte Schwellen und Verfahrensparameter (register/grenzen.tsv)
  */` bis zur nächsten Leerzeile); jede Konstante eines Blocks braucht eine Zeile.
- Fundstellenzeile (`name` leer): Grenzen ohne eigene Konstante und Rundungen (`bereich` = `Rundung`); Schlüssel
  `datei` + `funktion` + `ausdruck` + `wert`, `register.py` führt `zeile` nach.
- `bereich`: Modell, Engine, Kern, Rundung. `benannt`: `ja` für Konstanten, sonst `nein`.
- von Hand: `quelle`, `begruendung` nur aus Belegen (Code-Kommentar, Hilfe, NEWS, Review, Entscheidungen), sonst
  `offen`.

## gleichstand.tsv

Gleichstandsregel je Auswahl im Kern (Kernvertrag Regel 8): bester Start, Extremwert mit Index, Pivot, Sortierung von
Indizes, Rang, nächster Nachbar, Schrittwahl, CVaR/CDaR, HRP-Reihenfolge, Rotation/Familie, Quantil. Spalten `id`,
`datei`, `funktion`, `zeile`, `art`, `auswahl`, `regel` (Regel heute, aus dem Code gelesen), `toleranz` (benannte
Konstante oder `keine`), `quelle`, `ausdruck` (Codezeile, Schlüssel mit `datei` + `funktion`; `register.py` führt
`zeile` nach). Sortierungen reiner Werte ohne Auswahl einer Stelle fehlen (gleiche Werte sind dort nicht zu
unterscheiden).

## ausnahmen.tsv

Geführte Ausnahmen von der Summenregel (Kernvertrag Regel 4): Spalten `id`, `datei`, `funktion`, `ausdruck`
(Anweisung bzw. `long double`), `nr` (gleicher Ausdruck in derselben Funktion), `art` (`gradient`, `hesse`,
`long_double`), `begruendung`. Geprüft mit

    python3 tests/werkzeuge/numerik/summen.py [--repo R] --check   # 0 = keine Summe außerhalb der Summenregel

Stellen, die keine Summe im Sinn von Regel 3 sind (Iterationsschritt, Bestand, ganze Zahlen, Zerlegungsschritt),
stehen in `tests/werkzeuge/numerik/summen_ausnahmen.tsv`.

## Schwellen im Code

    python3 tests/werkzeuge/register/schwellen.py [<repo>] --check   # 0 = keine unbenannte Zahlschwelle

Sucht in allen Kerndateien Zahlliterale in steuernden Vergleichen, Schrankenhelfern und Verfahrensparametern;
Ausnahmen mit Begründung in `tests/werkzeuge/register/schwellen_ausnahmen.tsv`.

## Werkzeug

    python3 tests/werkzeuge/register/register.py [<repo>]           # erzeugen bzw. nachführen
    python3 tests/werkzeuge/register/register.py [<repo>] --check   # 0 = Register passt zum Code

`--check` meldet Exporte ohne Zeile, Zeilen ohne Export, veraltete erzeugte Spalten, Konstanten ohne Zeile, Grenzen
und Gleichstandsregeln, die im Code nicht mehr stehen oder deren Zeile sich verschoben hat, und doppelte Kennungen. `--abweichungen DATEI` schreibt die Unterschiede der Signaturen
zwischen den Sprachen; `--register ORDNER` liest und schreibt die Register an anderer Stelle.

## Ordnungsregister (Werkzeuge in `tests/werkzeuge/ordnung/`)

| Datei | Inhalt | erzeugt von |
|---|---|---|
| `einheiten.tsv` | jede Definition (Rumpf, Konstante, Dateirest) mit Schlüssel Datei, qualifizierter Name, Signatur, laufende Nummer; Schicht; von Hand bzw. durch die Zuordnung: Bereich, Rang des Belegs (N Nutzer, A Natur, B Bereichslauf, C Rufer, R Regel nach Rufern, E keiner; F = Ablage: Bereich der Datei laut Bau-Tabelle, wo die Belege fehlen oder etwas anderes sagen; Z = Dateirest einer Datei ohne eindeutigen Bereich), Beleg, Bedarf des ersten Durchgangs | `register.py`, `zuordnen.py` |
| `kanten_kern.tsv` | Aufrufe im C/C++-Kern (Name und Signatur des Gerufenen); nicht im Repository (neu erzeugbar) | `register.py` |
| `kanten.tsv`, `kanten_grob.tsv`, `kanten_befunde.tsv` | aufgelöste Aufrufkarte aller Sprachen und grobe Karte (jeder gleichnamige Kandidat) für die Erreichbarkeit, beide nicht im Repository; Befunde (eine Ordnung je Datei, Schichtregel, Frost) | `karte_pruefen.py` |
| `kanten_erlaubt.tsv` | Vorschlag: Kanten zwischen Fachbereichen ohne innere Stufe, je Paar mit Beispiel | Auswertung von `kanten.tsv` |
| `natur.tsv` | Grundbausteine nach Fachgegenstand (Datei-, Funktions- oder Namensmuster → Bereich; Spalte `datei_muster` grenzt Funktions- und Namensmuster auf Dateien ein); Vorrang name vor funktion vor datei, genaue Datei vor Platzhalter, Widerspruch auf gleicher Stufe = offen | von Hand |
| `exporte.tsv` | Bereich je Export (Vorschlag aus der statischen Karte, vom Nutzer angenommen; Ausgabemethoden folgen der Ergebnisklasse) | von Hand |
| `gegenstuecke.tsv` | Gegenprobe zwischen den Sprachen: gleichnamige Hüllenrümpfe (R `.f` = Python/Julia `_f`) mit verschiedenem Bereich je Sprache | `zuordnen.py` |
| `gegenstuecke_nicht.tsv` | gleichnamige Rümpfe gleicher Modulwurzel, die keine Gegenstücke sind (andere Aufgabe), mit Grund | von Hand |
| `lauf.tsv` | Ausführungen je Rumpf und Sprache aus dem Gesamtlauf im Zählbau (-1 = nicht übersetzt) | `zaehllauf.py` (`laufzaehler.py`, `huellenzaehler.py`, `lauf_einheiten.py`) |
| `nie_aufgerufen.tsv` | Rümpfe ohne Ausführung mit Klasse (nie aufgerufen, registriert, ungeprüft, nicht übersetzt, Prüfzugang) | `zaehllauf.py` (`nie_aufgerufen.py`) |
| `faelle.tsv` | je Fall-Datei der Prüfplan-Fälle und des Prüfschalters (`tests/fehler/*pruefplan_faelle*`, `*pruefschalter*`) die Rümpfe, die ihr eigener Lauf in ihrer Sprache ausführt und das bloße Laden des Pakets nicht | `zaehllauf.py` |
| `pruefplan.csv` | Prüfplan je Einheit und Sprache: Klasse (erreicht, implizit, ungeprueft, pruefzugang, registriert, nie_aufgerufen, nicht_uebersetzt), Zeuge (Export mit kürzestem Weg), Kernfunktion, prüfende Testdateien, Fälle; Regeln im Kopf des Werkzeugs | `pruefplan.py` |
| `ueberstimmt.tsv` | Laufbelege, die einem höheren Rang widersprechen | `zuordnen.py` |
| `widerspruch.tsv` | Einheiten, deren Belege (Natur, Lauf, Rufer) einen anderen Bereich nennen als die Datei, in der sie liegen: Bereich der Datei, Bereich, Rang und Beleg aus den Belegen | `zuordnen.py --ablage` |
