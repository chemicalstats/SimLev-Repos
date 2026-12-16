# Änderungsbilanz

Zeigt jede Änderung von Ergebnissen gegen den zuletzt abgenommenen Stand und prüft sie gegen eine vorher geschriebene
Erwartung (welche Funktionen, welche Felder, welche Größenordnung). Die Referenz rolliert: Nach jedem abgenommenen
Schritt wird sie neu eingefroren. Gerechnet wird mit dem Python-Paket des Repos, in dem das Werkzeug liegt
(`python/` mit an Ort und Stelle gebauter C-Erweiterung); R und Julia werden nicht gebraucht.

```
cd python && python3 setup.py build_ext --inplace --force && cd ..
tests/werkzeuge/bilanz/bilanz.py einfrieren NAME            # Abbild nach $SIMLEV_BILANZ_REF/NAME (Standard ~/bilanz_ref)
tests/werkzeuge/bilanz/bilanz.py liste                      # Referenzen mit Modus, Quellen, Fällen, Größe
tests/werkzeuge/bilanz/bilanz.py pruefen NAME --erwartung erwartung.tsv --out ORDNER   # Ende 1 bei VERSTOSS
```

- `abbild.py` rechnet die Fallmenge (Modus `quick`): alle Katalogfälle `tests/{gleichlauf,fehler,ausgabe}/faelle`
  (Szenario bzw. Tabellenzeile = ein Fall) und die Eingaben der Zufallsfamilien aus `FUZZ_REF` (abgelegte Referenz
  `$SIMLEV_GLEICHLAUF_REF/166/quick`, Standard `~/gleichlauf_ref/166/quick`; Modus `voll`: `full`). Nicht enthalten sind die Familien, die der
  Gleichlauf-Lauf frisch mit R erzeugt (date, rbase, tariff, ind, cop, vine, Engine-Zufallsfälle, Breite).
- Je Fall Blätter mit Pfad, Typ und Wert: Zahlen bitgenau (NA, NaN, −0, ±Inf), Text, Namen und Abmessungen, Druck,
  Konsolen- und Hinweisausgabe, Warnungen, Fehler; Texte ohne Repo-Pfad und Zeilennummern (auch Werkzeugfehler;
  `bilanz.py` vergleicht Texte nach derselben Regel mit den Repos beider Abbilder). Die Pfade folgen dem
  R-Ergebnis im Fall (wie `tests/lib/reftree.py`).
- Ein Prozess je Quelle, `--jobs 2` Quellen gleichzeitig. Zeitgrenze je Fall max(10 s, 4 × Dauer in der Referenz);
  Zeitgrenze, Speichergrenze (1900 MB) und Abbruch werden als Blatt `error` abgelegt, der Lauf geht weiter.
- Klassen je Blatt: `gleich` (bitgleich), `stellen` (|a−b| ≤ 1e-12·max(1,|a|,|b|)), `sichtbar` (darüber), `diskret`
  (ganzzahlig, logisch, Text, Auswahl, Fehlwertmuster, Fehler ↔ Ergebnis, neuer oder entfallener Fall).
- `pruefen` schreibt `bericht.txt` (je Bereich und je Bereich und Funktion: Fälle je Klasse, größte relative
  Abweichung), `abweichungen.tsv` (alle abweichenden Blätter), `verstoesse.tsv` und das neue Abbild (`abbild/`; mit
  `einfrieren NAME --aus ORDNER/abbild` als nächste Referenz übernehmbar). `--abbild` vergleicht ohne neuen Lauf.
- Erwartung: TSV mit Kopf `bereich funktion feld klasse max_rel` (Format im Kopf von `bilanz.py`). Ohne Erwartung muss
  alles `gleich` sein.

Laufzeit `quick` mit `--jobs 2`: rund 1,5 min für 18 234 Fälle aus 94 Quellen (42 Katalogdateien, 52 Zufallsfamilien);
eine Referenz belegt rund 75 MB. Laufzeitangaben in Hinweisen (`<Zahl> s`) stehen im Blatt `stderr` als `# s`.
