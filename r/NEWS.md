# SimLev (R) – Änderungen je Version

Die Python- und die Julia-Fassung sind seit ihrer Version 0.5.0
vollständige Ports dieser R-Fassung 0.5.0 (alle Exporte, alle
Erweiterungen) und bitgleich zu ihr; ihre Änderungen stehen in
[`python/NEWS.md`](../python/NEWS.md) und
[`julia/NEWS.md`](../julia/NEWS.md). Ihre Vorversionen 0.1.0 enthielten nur
die Engine und entsprachen dem früheren Stand des R-Pakets, der vor
den Korrekturen ebenfalls als 0.5.0 bezeichnet war; im Folgenden heißt er
„0.5.0 (Vorfassung vor den Korrekturen)“. Bis zu diesem Stand blieben die 105
Golden-Master-Fälle der Engine bitgleich; die aktuelle Fassung 0.5.0
korrigiert Rechenfehler der Engine, setzt die Besteuerung nach geltendem
Recht um, gibt alle Ausgaben auf Deutsch aus und erzeugt alle 105 Fälle
neu (siehe unten). Python 0.5.0 und Julia 0.5.0 sind zu allen Fällen
bitgleich (seit 0.10.0 90; die 15 Fälle des entfernten Fondsmodus entfielen).

## SimLev 1.8.9

### Hilfe berichtigt: Widersprüche und zu weit gehende Zusagen (76 Stellen)

- Widersprüche innerhalb der Hilfe beseitigt und Zusagen auf das zurückgenommen, was die Rechnung trägt, in R, Python und Julia. Beispiele: `bootstrap()` (eine Datumsspalte wird für `vol_unit = "days"`, den Kalender und Hebelprodukte ausgewertet; Formel für die Abweichung des Pfadmittels gilt nur ohne AR-Term), `simulation()` und `sim_blocks()` (das Lot-Feld `vp` ist die angesetzte Vorabpauschale, auch soweit sie wegen des Sparer-Pauschbetrags keine Steuer ausgelöst hat; Ablauf und Gebühren an Tagen mit Sparrate und Rebalancing einschließlich des Restkaufs; Kurs am Jahresanfang, wenn die Daten nach dem 1. Januar beginnen), `plot()` der Simulation (mittlerer Drawdown über die Tage unter dem Hoch), `indicator_persistence()` (Herkunft der Skalen), `indicator_turbulence()`, `signal_analysis()` (Zählung in Handelstagen), `copula_fit()` (Grenzen der Parameter), `withdrawal_rule()`, `tactical_glidepath()`, `tactical_target_volatility()`, `backcast_fit()`, `portfolio_optimize()` (Stichprobenkovarianz singulär ab T ≤ N). Keine Rechnung ist geändert; Ergebnisse unverändert.

### Hilfe beschreibt die Rechnung genauer (rund 80 Stellen); Kommentare berichtigt

- Die Hilfe sagt an rund 80 Stellen in R, Python und Julia jetzt, was gerechnet wird, wo sie bisher weniger oder anderes sagte. Beispiele: `result_heatmap()` (Jahresende „um weniger als“ die größte Lücke), `simulation()` und `result_analysis()` (Abzug des risikolosen Zinses, `martin_ratio` und `upi`, `cash_rate` auch auf negatives Geld, `n_years`), `bootstrap()` (Schätzverfahren je GARCH-Modell, MS-GARCH ohne Mittelwertabzug, Anlauf von `regime`, `tails`, Stufen und Untergrenze von `evt`, ESS-Formeln), `regime_hmm()`, `dependence_analysis()`, `tactical_target_volatility()` (Fenster und Periodenzahl), Stufentabellen der `index_*`-Bausteine (Hinweis und NA vor dem ersten Wert), `scenario_risk()`, `planning_goal()`, `planning_lumpsum_vs_dca()`, `portfolio_*`, `series_align()`, `signal_analysis()`. Keine Rechnung ist geändert; Ergebnisse unverändert.
- Quelltextkommentare, die eine falsche Kerndatei oder einen veralteten Stand nannten, sind berichtigt.

## SimLev 1.8.8

### Kern lehnt nicht endliche Längen, Tage und Indizes ab; weitere Tests

- Vier Kernfunktionen prüfen Werte, die sie in Ganzzahlen wandeln oder auf Gleichheit zählen, jetzt vor der Rechnung: die häufigste Pfadlänge im Bootstrap, die Starttermine von `planning_lumpsum_vs_dca()`, die Monatstabelle des Dashboards und die gepoolten Renditen. Nicht endliche Werte (NaN, unendlich, Tagesnummern über 1e15) führten dort bei direktem Aufruf des Kerns zu einer Endlosschleife bzw. zu einem Ganzzahlüberlauf; jetzt kommt ein interner Fehler. Über die öffentlichen Funktionen waren diese Werte nicht erreichbar; Ergebnisse unverändert.
- Neue Tests mit Sollwerten nach Handrechnung für die Entnahmerechnung (Annuitätenfaktor bei Renditen nahe null, abgezinstes Zielvermögen, Vorabpauschale am Pfadende, Tarifweg bei wertlosem Depot, Plausibilitätsprüfung von `withdrawal_perfect_rate()`) und für gewichtete Quantile (Gewichtssumme null, Länge des Ergebnisfelds).

## SimLev 1.8.7

### sensitivity_grid: fehlendes Element in einer Liste einfacher Werte als „NA“ in allen Sprachen

- Steht im Raster von `sensitivity_grid()` in einer Liste einfacher Werte ein fehlendes Element (z. B. `splits.thresh = list(c(20, 110), NA)`: zweiter Lauf ohne das Argument), zeigt die Spalte der Ergebnistabelle dafür in R, Python und Julia den Text „NA“. R tat das schon; Python zeigte „None“, Julia brach mit `MethodError` ab. Kennzahlen unverändert.
- `tax_tariff()`: Die Hilfe in Python und Julia zeigt jetzt wie in R das Beispiel mit einer eigenen Tarifdatei.

### sensitivity_grid: einzelner Baustein ohne Liste als Rasterpunkt; Bausteinspalte als Kurztext (Änderung der Ausgabe)

- Ein einzelner Baustein ohne Liste im Raster, z. B. `sensitivity_grid(d, st, list(tax = tax_profile()), cores = 1)`, gilt wie die Liste mit einem Element (`list(tax = list(tax_profile()))`): ein Rasterpunkt, ein Lauf mit diesem Baustein. Bis 1.7.0 zerlegte R ihn in seine Felder (ein Lauf je Feld mit Fehlzeilen „tax muss NULL oder ein Objekt aus tax_profile() sein“; mit `split_rule()` brach die Studie ab). Gleiche Regel für Bausteine auf den Pfaden `tax.income` und `tax.harvest`.
- **Änderung der Ausgabe:** Eine Spalte mit Bausteinen (Listen-, Tabellen- und Einzelform) ist jetzt ein Kurztext, in R, Python und Julia derselbe: Name des Erzeugers und in Klammern nur die Felder, deren Wert vom Standardbaustein (Erzeuger ohne Argumente) abweicht, als `feld=wert`, mit „, “ getrennt, in der Reihenfolge der Felder; Zahlen wie R `as.character()` (15 Stellen), Texte in doppelten Anführungszeichen, `TRUE`/`FALSE`, `NA`, ein Feld ohne Wert `NULL`, Vektoren `c(a, b)`, benannte Werte `c(name=wert)`, Datum als Text, Teilbausteine in derselben Form geschachtelt. `dca_plan()`, `split_rule()`, `income_rate()` und `income_tariff()` haben Pflichtargumente; ihr Standard ist der Baustein mit nur diesen Feldern, die deshalb immer im Text stehen. Ein fehlender Baustein ergibt "". Bis 1.7.0 schrieb R die Feldwerte ohne Namen mit „/“ verbunden. Beispiele vorher → nachher: `sim_costs(order_fee = 5)` „5/NULL“ → „sim_costs(order_fee=5)“; `tax_profile(church_tax = 9)` „26.375/9/1000/1000/NULL/FALSE/NULL/NULL“ → „tax_profile(church_tax=9)“; `tax_profile()` → „tax_profile()“; `split_rule(c(20, 110))` „c(20, 110)“ → „split_rule(thresh=c(20, 110))“; `dca_plan(100, 1)` „100/1/NULL/month/start/NULL/FALSE/FALSE“ → „dca_plan(value=100, span=1)“. Listen einfacher Werte (z. B. `splits.thresh`) bleiben „20/110“. Kennzahlen, Reihenfolge der Läufe, Meldungen und die übrigen Spalten sind unverändert.
- Prüfung: Einzelbaustein gleich Liste mit einem Element und Kurztexte aller fünf Bausteine (Standard, eine und zwei Abweichungen, fehlender Baustein; Listen- und Tabellenform), derselbe Sollwert wörtlich in `tests/methodik/test-entnahme-planung.R`, `tests/fehler/test_entnahme_planung.py` und `tests/fehler/entnahme_planung.jl`.

### sensitivity_grid: ganzer Baustein als Listenelement des Rasters

- `sensitivity_grid()` mit einer benannten Liste, deren Element eine Liste ganzer Bausteine ist (Hilfe: „ein ganzer Baustein als Listen-Spalte“), z. B. `sensitivity_grid(d, st, list(tax = list(tax_profile(), tax_profile(church_tax = 9))), cores = 1)` oder `list(costs = list(NULL, sim_costs(order_fee = 5)))`, rechnet wie der data.frame mit Listenspalte (`NULL` lässt den Baustein weg); in R war das schon so. In Python brach dieselbe Eingabe bis 1.7.0 mit einem `TypeError` ab (dort seit 1.7.1 behoben). Keine Änderung im R-Paket.
- Prüfung: Listenform gleich Tabellenform, `NULL`-Element und Ablehnung eines Bausteins der falschen Art („tax muss NULL oder ein Objekt aus tax_profile() sein“) in `tests/methodik/test-entnahme-planung.R` (ebenso `tests/fehler/test_entnahme_planung.py`, `tests/fehler/entnahme_planung.jl`).

### Intern

- Zehn Hüllenhilfen liegen jetzt im Bereich ihrer Gegenstücke (acht in R, zwei in Julia).
- Die Importe der Julia-Entnahme stehen in der Datei, die sie benutzt.
- Die Prüfung der Stufenrichtung liest Namenslisten von `import` und `using` über mehrere Zeilen.
- Zwei Dateien ohne Inhalt sind entfernt.

## SimLev 1.8.6

### Meldungen der Rechenarten nennen ihren Namen; Obergrenzen für die Zahl der Tests und die Achsenteilung

- Lehnt eine Rechenart des Kerns ihre Eingaben ab, lautet die Meldung „<Name der Rechenart>: Abmessungen passen nicht“ (bis dahin „research_vec: Abmessungen passen nicht (op N)“; eine Funktion dieses Namens gibt es nicht mehr). Die Meldung zeigt einen Fehler im Paket an, nicht in den Eingaben; in der Risikosteuerung der Taktik heißt sie „tac_risk_vol: Abmessungen passen nicht“.
- Der Kern begrenzt die Zahl der Tests in der p-Wert-Korrektur und im Sharpe-Haircut auf 10^8 (wie `sharpe_haircut()` für `n_tests` schon prüft), die Zahl der Beobachtungen im Haircut auf 2^53 und Markenzahl und Mindestzahl der Achsenteilung auf 2^31 − 1. Größere oder fehlende Werte sind ein interner Fehler; über die öffentlichen Funktionen waren sie nicht erreichbar. Keine Rechenänderung.

### Behobene Fehler

- Julia: Parallele Läufe von `planning_lumpsum_vs_dca()` teilen keine Variable mehr.

### Intern

- Alle Rechenarten, die bisher über einen gemeinsamen Verteiler liefen, liegen in den Köpfen ihrer Bereiche und haben eigene Bindungen mit benannten Argumenten in R, Python und Julia; die Hüllen rufen sie direkt.
- Der Verteiler, seine Zugänge und seine Rahmenmeldungen sind entfernt.
- Die Bindungen von Bootstrap und Portfolio liegen in eigenen Übersetzungseinheiten.
- Der Sammelkopf `slc.h` ist in Köpfe der Bereiche aufgeteilt (Kontext und Fehlwerte, Zufallsgenerator und Ziehungen, Normalverteilung und Spezialfunktionen, Fensterkerne); er bleibt als öffentlicher Sammelkopf mit unverändertem Inhalt bestehen und wird im Paket nicht mehr eingebunden.
- Die Werkzeuge für Kernkarte und Numerik arbeiten ohne Verteilerlogik; neue Tests decken Stichprobenmittel und Rangkorrelation ab.

## SimLev 1.8.5

### Geänderte Meldungen und Prüfungen

- Ergebnisse und öffentliche Schnittstelle unverändert, soweit unten nichts anderes steht.
- Achsenteilung: Ein Überlauf wird als Fehler des Kerns mit gleicher Meldung in allen Sprachen gemeldet. In Python kommt ValueError statt OverflowError, in Julia ein Fehler statt Marken mit Inf oder NaN.
- `qp_box_simplex` verlangt eine quadratische Matrix `Q`.
- Die Meldung zur Prüfung der Feldlagen nennt keine Datei mehr.

### Intern

- Die Ordnung der Bereiche, Schichten und Stufen ist beschrieben und wird über Aufrufe, Einbindungen und Importe geprüft; die Infrastrukturbereiche und die Laufsteuerung sind von der Stufenrichtung ausgenommen.
- Im Kern binden die Research-Köpfe ihre Voraussetzungen selbst ein; Regimeeinteilung und Übergangsmatrix liegen bei den Modellen, die Prüfung der Feldlagen bei der Engine.
- Argumentwahl, Zufallsstrom, Startwert, Threadzahl, Verteiler-Hüllen und Hüllenhelfer liegen in den Bereichen, zu denen sie gehören; dadurch geleerte Dateien entfallen.
- Die Fachmodule registrieren ihre Ausgabeklassen und -methoden selbst; die Testhilfe `tan` und eine ungenutzte Thread-Variante der MS-GARCH-Schätzung entfallen.
- Die geprüften Eingänge des Kerns, die bisher kein Test ausführte, haben Tests in Python und Julia.

## SimLev 1.8.4

### Datenlängen mit 64 Bit

- Ergebnisse gültiger Eingaben unverändert.
- Zahl der Beobachtungen, Tage, Pfade und Zeilen sowie die Abmessungen der allgemeinen Matrixfunktionen sind im Kern 64-Bit-Ganzzahlen (`int64_t`).
- Kleine Anzahlen und gespeicherte Indexfelder bleiben 32 Bit; vor jeder Umwandlung steht eine Bereichsprüfung mit Meldung.
- Die Engine führt die Zahl der Tage, alle Zähler über Tage und die Positionen der Lots in 64 Bit; gespeicherte Ereignisfelder und die Zahl der Anlagen bleiben 32 Bit.
- Die Eingangsprüfungen der Engine lehnen mehr als 2147483647 Tage oder Anlagen mit Meldung ab.

### Intern

- Die Matrixsichten der Wirtsrahmen führen die Zeilenzahl in 64 Bit.
- Das Abrunden der Jahrestage der Entnahme steht im Kern.

## SimLev 1.8.3

### Prüfungen im Kern

- Ergebnisse unverändert, soweit unten nichts anderes steht.
- Die Kernfunktionen nehmen je Feld dessen Länge und prüfen am Anfang, vor jeder Arbeit, Eingabelängen und den Platz der Ausgaben. Ein Fehlaufruf endet mit „interner Fehler: <Funktion>: <Feld> hat <ist> statt <soll> Werte“ statt mit Lesen oder Schreiben über das Feldende. Das gilt für lineare Algebra, Optimierung, Numerik, Grundfunktionen, Kalender, Renditen, Fensterkern, Zeitreihenmodelle, Konstruktion und Rückrechnung, Indexreihen, Indikatoren, Auswertung, Engine, Bootstrap, Abhängigkeit, Portfolio, Regime, Szenarien, Taktik, Entnahme, Planung und Überanpassung.
- Die Bereiche Taktik, Entnahme, Planung und Überanpassung prüfen auch die Bereiche ihrer Argumente selbst.
- Rückrechnung: Die Längen der Ziehungen und der Handelstage prüft jetzt der Kern; bisher sicherten sie nur die Hüllen.
- Julia: Die exportierten C-Funktionen der Engine prüfen Handle, Anlagenindex, Längen und Platz der Ausgabefelder. Ein Fehlaufruf liefert Code 5 mit Meldung statt eines Absturzes; die Ergebnis-Abfragen geben einen Status zurück.
- Bei ungleich langen `x` und `y` im Prüfzugang der rollierenden Kovarianz meldet der Kern in allen drei Sprachen denselben Fehler; Julia lieferte dort bisher fehlende Werte.
- Zahl und Reihenfolge der Zufallsziehungen im Bootstrap sind unverändert.

### Veränderte Copula-Objekte

- `scenario_copula(copula = …)`: Ein übergebenes Copula- oder Vine-Objekt wird beim Eintritt geprüft. Ein verändertes Objekt meldet in R, Python und Julia gleich: „scenario_copula: copula ist kein unverändertes Ergebnis von copula_fit() oder copula_vine_fit(): Feld '<name>' hat die Form <ist>, erwartet <soll>.“ (neuer Schlüssel `co2.copula_veraendert`).
- Unveränderte Objekte laufen wie bisher.

### Zu lange Felder

- Python und Julia lehnen jetzt zu lange Felder ab, die bisher durchgingen: `lo`, `hi`, `cvec`, `w0`, `mu` und `budget` der Portfoliofunktionen sowie `y` und `beta0` der Quantilregression.

### Intern

- Kernfunktionen ohne Fehlerweg sind in einen geprüften Eingang und eine innere Rechenfunktion geteilt, deren Rumpf und Parameterliste unverändert sind.
- R, Python und Julia übergeben an jeder Aufrufstelle die tatsächliche Länge des Felds; ein neues Werkzeug prüft jede Aufrufstelle der drei Bindungen gegen die C-Deklaration.
- Die Eingangsprüfungen der Engine stehen in eigenen Übersetzungseinheiten, getrennt von der Engine-Rechnung; die Engine-Köpfe sind unverändert.
- Umwandlungen aus Parameterfeldern prüfen den Bereich vor der Umwandlung; die Regel für die Schrittweite der Walk-Forward-Fenster steht im Kern.
- Die Zeitreihenmodelle prüfen am Eingang der Schätzung, nicht je Schritt des Optimierers und nicht in den Threads.

## SimLev 1.8.2

### Abbruch langer Rechnungen

- Ergebnisse unverändert, soweit unten nichts anderes steht.
- Benutzerabbruch (Strg-C) wirkt jetzt in langen Rechnungen: `portfolio_optimize()` mit `min_cdar` und `min_cvar` (je Löserschritt), Entnahmesimulation (je 16 Pfade), Indikatoren mit Fensterkern wie persistence, variance_ratio, turbulence, drawdown, correlation, regression, sharpe, wma und alma (je rund eine Million Rechenschritte), DCC (je Rasterpunkt und im inneren Optimierer), `regime_breaks()`, rollierende Volatilität des Regime-Bootstrap, Kerndichte, ESS-Zuteilung und Bestimmung der Jahrestage.
- Python: Die Abbruchabfrage nimmt die GIL selbst, wenn der Kern ohne GIL läuft.
- Ohne Abbruch sind alle Ergebnisse bitgleich.

### Schnellere Keltner-Bänder

- `indicator_bands(type = "keltner")`, Ausgabe `pctb`: Für andere Mittel als ema und wilder ist die Rechnung linear statt quadratisch in der Reihenlänge.
- sma, wma, alma, hma und median rechnen auf dem lokalen Fenster und bleiben bitgleich.
- dema, tema, tillson, tillson_gd und zlema rechnen in einem Durchgang mit doppelt genauen Zuständen. Dort kann sich `pctb` in den letzten Stellen ändern; der Abstand Kurs minus Mitte ist genauer als bisher.

### Intern

- Die Nachbildung der R-Mathematikfunktionen, die nur Tests dient, lehnt in Python und Julia Text wie R ab, auch ein leeres Textfeld und Text als `base` in `log(x, base)`; Python hat dort `tan()` wie R und Julia.
- Einbindewächter der Kernköpfe folgen dem Dateinamen.
- Unbenannte Schwellen und Verfahrensparameter im Kern sind benannte Konstanten.
- Tote Makros und Structs sind entfernt, Julia-Zeiger stehen innerhalb von `GC.@preserve`, eine Python-Moduldatei trägt einen zutreffenden Namen.
- Kommentare zu Gleitkomma, Summen, Rundungsmodus, Fundorten und Modulköpfen sind berichtigt.

## SimLev 1.8.1

### Behobene Fehler

- Ergebnisse unverändert, soweit unten nichts anderes steht.
- `portfolio_frontier()` ohne Datenzeilen mit `cov = "ewma"` beendete den Prozess (Division durch null). Jetzt kommt eine Meldung wie bei den anderen Schätzern.
- Simulation: Die Depotgebühr des angebrochenen letzten Jahres beginnt am letzten Tag auch ohne Geldzins einen neuen Tages-Batch. Bisher lief der Zwangsverkauf dafür in den Batch des letzten Einzeltags; Steuersumme und Endwert stimmten, `event_taxes` und das Geld je Anlage waren falsch verteilt. In solchen Fällen ändern sich diese Ausgaben.
- MS-GARCH: Startfamilie 2 stellt die Übergangsmatrix mit den sortierten Varianzen um. Das ändert Schätzungen bei K = 3 und kurzen Reihen.
- `tail_covar()` mit Bootstrap (B > 0): Scheitert in einer Ziehung die Regression einer Anlage, fehlt die Ziehung nur noch für diese Anlage. Bisher galten alle danach gelisteten Anlagen als fehlend, sodass `B_failed`, Standardfehler und Quantile von der Reihenfolge der Anlagen abhingen. Läufe ohne gescheiterte Ziehung sind bitgleich.
- `bootstrap_data()` ohne Datenzeilen brach in Python (IndexError) und Julia (BoundsError) ab. Jetzt gibt es wie in R den Hinweis mit „erster Pfadtag NA“ und ein Ergebnis mit 0 Zeilen.
- `series_shift_return()` in R mit doppelt genannter Spalte lieferte ein falsches Attribut `shift`. Die Spalte wird jetzt wie in Python und Julia einmal verschoben.
- Julia: Ein Splineobjekt mit unpassenden Längen wird abgelehnt. Bisher wurde über das Feldende gelesen, und `backcast()` lieferte mit verändertem Fit still ein anderes Ergebnis; R und Python meldeten schon einen Fehler.
- Python: `portfolio_returns()` mit einem Attribut `episodes`, das die Spalte `length` doppelt enthält, brach mit AttributeError ab. Jetzt gilt wie in R die erste Spalte.
- Julia: `scenario_copula()` mit einem veränderten Copula-Objekt (Matrix 3 x 2 statt 3 x 3) ließ den Kern über das Feldende lesen, bevor er die Matrix ablehnte. Jetzt wird vor dem Kernaufruf geprüft, dass die Vine-Matrix quadratisch ist und alle Kantenfelder die passende Länge haben; R und Python lehnten schon ab.
- Python: Die Textsortierung wird unter einer Sperre aufgebaut und erst danach als bereit gekennzeichnet. Beim gleichzeitigen Erstaufruf aus mehreren Threads verglichen bisher einzelne Threads nach Codepunkten.
- Python: Fehlende Werte erhalten ihr Bitmuster jetzt auch in Tupeln, die in einem Tupel, einer Liste oder einem Dict liegen; bisher blieben dort NaN mit anderem Bitmuster stehen. Das gilt auch für schreibbare float64-Eingabefelder.
- Auswertung: Die Warnung zum nicht positiven Wertindex nennt am ersten Tag den Startwert (bisher Lesen vor dem Feld).
- Kalender: kein Überlauf mehr bei sehr großem `lag`; bei Tagen mit Bruchteil wird nicht mehr über das Feld geschrieben. R rundet Datumswerte der Jahrestage wie Python und Julia auf ganze Tage ab.
- Ein von Hand verändertes Horizont-Objekt mit min = max = Inf beendete den Prozess. Nicht endliche Grenzen werden jetzt abgelehnt („interner Fehler: wd_draw_horizon“).
- Speicherlecks bei Benutzerabbruch in `series_align()`, `signal_analysis()` und der Kennzahlentabelle von `backcast()` sind geschlossen.
- Der Planer liest die Systemlast unabhängig von `LC_NUMERIC`.
- Bau unter Windows: `pthread_mutex_t` wird nur mit `SLC_THREADS` verwendet.

### Neue Obergrenzen

- `series_check(stale = ...)`: Werte ab 2^63 meldeten in R fälschlich „stehender Kurs“ (Python: OverflowError). `stale` ist jetzt in R, Python und Julia auf 100000000 begrenzt (Meldung obergrenze).
- `result_analysis(rolling_years = ...)`: Sehr große Werte endeten mit „interner Fehler: da_rolling: w“ oder „kein Speicher“. `rolling_years` ist jetzt in R, Python und Julia auf 100 Jahre begrenzt.
- `tactical_simulation(lag = ...)`: Werte über 2147483647 endeten in R mit „interner Fehler: tac_lag“. `lag` ist jetzt in R, Python und Julia auf 36600 Zeilen begrenzt.

### Intern

- Die Python-Bindung leert den Ergebnisspeicher der Kerne nach einem Fehler sofort und meldet Fehler beim Füllen von Dicts, Speichermangel beim Import und Längen mit Überlauf.
- Im Kern sind Überlaufschutze ergänzt; zwei Schreibzugriffe über das Feldende, die nur über interne Aufrufe erreichbar waren, sind verhindert.
- Unbenutzte Einbindungen, tote Importe, Typedefs und Makros sind entfernt.
- Das Abgleichswerkzeug für erzeugte Dateien und der Julia-Bau prüfen und melden Fehler genauer.
- Kommentare und Dokumentation sind auf den heutigen Stand gebracht, darunter die Aussagen zu kompensierten Summen (Neumaier), nach denen `cor` und `filter` in den letzten Stellen von R abweichen können.

## SimLev 1.8.0

Enthält alle seit 1.7.0 entwickelten Änderungen. Die Abschnitte dieser Version wurden während der Entwicklung
als 1.7.1 geführt; 1.7.1 ist nicht eigenständig erschienen. Angaben „seit 1.7.1“ in Hilfe und Notizen bezeichnen
diesen Entwicklungsstand und gelten ab 1.8.0.

### Neuordnung der Quelldateien

- Die Quelldateien des Kerns und der Pakete für R, Python und Julia sind nach Bereichen und Schichten geordnet
  und entsprechend umbenannt; die Übersicht steht in `STRUKTUR.md`.

### Hilfe vollständig aus den Quellkommentaren

- Nur Hilfe und NAMESPACE, keine Rechenänderung (alle Ergebnisse und Meldungen unverändert).
- Die von roxygen2 erzeugten Hilfeseiten und `NAMESPACE` entstehen wieder Byte für Byte aus den Kommentaren in `R/`; wo Seite und Kommentar auseinanderlagen, gilt der am Code geprüfte Stand. `NAMESPACE` hat dadurch nur eine andere Reihenfolge.
- `bootstrap_study()`: Die Hilfe nennt die Prüfungen, die wie bei `bootstrap()` gelten (Zahlenspalten ohne Faktoren, `n` höchstens 10^8, `path_length` höchstens 36 600, `ess_grid` nur Zahlen und Wahrheitswerte, mindestens 4 Renditen für `ess = TRUE` mit dem Standardgitter, `max_tries` und `params`).
- `sensitivity_leverage()`: Die Hilfe zu `data` nennt die Mindestzahl von einer Zeile und das Sortieren nicht sortierter Zeilen mit Hinweis (seit 1.7.0), zu `index` die Prüfung auf Zahlen größer 0 nach dem Auffüllen; `tactical_conditional_volatility()`: `window` ist eine ganze Zahl ab 2.
- `print()` von `SimLevWithdrawal`-Ergebnissen: Der Absatz zu den Änderungen seit 1.7.0 steht unter „Details“ statt vor der Beschreibung. Die Aufrufe von `signal_sma()` bis `signal_volatility()` sind in der Hilfe umbrochen.

### regime_hmm ohne Abbruch und ohne Zustand auf einer Periode, Standard max_iter 5000; dependence_dcc mit erweitertem Startraster; Hilfe mit gemessenen Grenzen

- `regime_hmm()`: Ein Zustand, der in einem Baum-Welch-Schritt weniger Gewicht als d + 1 Perioden trägt (d = Zahl der Spalten), wird in diesem Schritt nicht neu geschätzt (Mittelwert und Kovarianz bleiben; bis 1.7.0 fiel er auf eine einzelne Periode zusammen, Varianz gleich dem Ridge-Zuschlag). Eine Zeile der Übergangsmatrix ohne Gewicht bleibt wie vorher (bis 1.7.0 0/0 und Abbruch „Schätzung fehlgeschlagen“, wenn ein Ausreißer in der letzten Periode stand). Jede neu geschätzte Varianz eines Zustands ist mindestens 1/1000 der Varianz der Daten (bis 1.7.0 konnte ein Zustand auf wenige fast gleiche Renditen zusammenfallen). Standard `max_iter = 5000` (bis 1.7.0 300); `tol` und Starts unverändert.
- Folgen: Bei Reihen mit klaren Regimen (zwei Zustände, 500 bis 2 500 Perioden; zwei Spalten; drei Zustände mit drei Regimen) sind die Ergebnisse in der Nachmessung bitgleich. Bei Reihen ohne Regime oder mit schwachen Regimen ändern sich Ergebnisse, weil die Schätzung jetzt bis zur Abbruchschranke läuft (bis 1.7.0 endeten ohne Regime 15 bis 38 % der Läufe an der Grenze 300 mit Warnung) oder ein Zustand nicht mehr zusammenfällt. Nachmessung mit Daten und Seeds der Studie zu Regime und Korrelation (nur simulierte Daten): `converged` in allen Zellen 100 % (bis 1.7.0 ohne Regime 62 bis 86 %), BIC-Fehlalarm ohne Regime weiter 0 % (je 1 000 Läufe bei 250 bis 2 500 Perioden); der frühere Abbruch (t-Schocks, 250 Perioden) und die 51 zusammengefallenen Zustände der Studie treten nicht mehr auf; mit einem Ausreißer von 5, 6 oder 8 Standardabweichungen in der letzten Periode 0 Abbrüche (bis 1.7.0 8, 19 und 33 von 40); mit 4 bis 6 Standardabweichungen in der ersten Periode oder 6 in Periode 120 kein Zustand unter 1 % der größten Volatilität (bis 1.7.0 31, 36, 39 und 20 von 40), und der BIC meldet bei 4 und 5 in der ersten Periode und bei 6 in Periode 120 keine Regime mehr (bis 1.7.0 31, 36 und 20 von 40). Rechenzeit ohne Regime +30 bis +75 % (drei Zustände bis +90 %), mit Regimen unverändert.
- `dependence_dcc()`: Startraster um kleines a (0.003, 0.006) und b nahe 0 bis 0.4 (1e-6, 0.1, 0.2, 0.3, 0.4) erweitert. Vom besten Punkt des bisherigen Rasters und vom besten der neuen Punkte folgt je eine zweite Schätzung, wenn der Punkt besser ist als die Schätzung vom bisherigen Start; das beste Ergebnis zählt, die Likelihood ist nie kleiner als bis 1.7.0.
- Folgen: Bei a nahe 0 (Korrelation praktisch konstant) ändern sich `a`, `b`, `loglik`, `lr_stat`, `p_value` und der Pfad in rund 10 % der Fälle (Likelihood bis 2,7 höher); bei deutlicher Dynamik nicht. Nachmessung mit Daten und Seeds der Studie: Eine Suche auf einem feineren Raster mit b unter 0,5 findet ein um mehr als 0,001 besseres Maximum in 0 / 0,25 / 0 % der Läufe (konstante Korrelation mit normalen bzw. t-Schocks, schwache Dynamik a = 0,01; 1 250 Tage; bis 1.7.0 10,5 / 9,5 / 4,0 %); `a`, `b` bei a = 0,05 und 0,1 (500 bis 2 500 Tage) und bei a = 0,02 ab 2 500 Tagen in allen 1 600 Läufen gleich, bei a = 0,02 und 1 250 Tagen in 1 von 200 geändert (Likelihood +0,24); Fehlalarm des Tests bei 5 % mit normalen Schocks 1,3 bis 2,4 %, mit t-Schocks 4,7 / 6,9 / 8,5 % (500 / 1 250 / 2 500 Tage; bis 1.7.0 4,6 / 6,8 / 8,4 %). Rechenzeit der Schätzung etwa +50 bis +100 % (rund 0,013 auf 0,02 s bei zwei Reihen und 1 250 Tagen).
- Hilfe: `regime_hmm()` neuer Abschnitt „Grenzen“ (flache Likelihood ohne Regime; Ausreißer-Grenze: ein einzelner Ausreißer kippt den BIC bei Daten ohne Regime ab etwa 7 Standardabweichungen bei 250 Perioden, ab etwa 8 bei 1 250, in der ersten Periode eine Stufe früher; Phasen statt Regime bei dicken Rändern und GARCH; schwache Regime erst mit vielen Perioden), `converged` mit Messwerten; `dependence_dcc()` Raster, p-Wert vorsichtig mit Messwerten (Fehlalarm 1,3 bis 2,4 %, bei dicken Rändern 4,7 bis 8,5 %; schwache Dynamik bei 500 bis 5 000 Tagen in 7 bis 64 % erkannt) und Abhängigkeit von der Einheit ab der 5. bis 6. Stelle (bisher „etwa ab der 7.“).
- Prüfung: feste Tests zu Ausreißern in der letzten und ersten Periode (kein Abbruch, Varianz je Zustand mindestens 1/1000 der Datenvarianz, konvergiert) in `tests/methodik/test-regime-szenario-parameter.R`, `tests/fehler/test_regime_szenario_parameter.py`, `tests/fehler/regime_szenario_parameter.jl`; Raster der Tests von `dependence_dcc()` (`tests/methodik/test-abhaengigkeit.R`, Eigenschaft D-16) auf das neue Raster umgestellt.

### signal_analysis: Spread-Test bei Überlappung aus den Tagesrenditen (Fehlalarm nahe 5 %), Standardfehler NA bei Varianz 0, Quantilsgrenzen ohne Rundungsfehler

- `signal_analysis()` bei `step < horizon`: Die Varianz der Differenz oberster minus unterster Bereich kommt jetzt aus den Tagesrenditen der Zielreihe unter der Nullhypothese (Standardfehler 1B nach Hodrick 1992, übertragen auf die Differenz zweier Bereichsmittel): Mit einfachen Renditen ist die Differenz bis auf den Zinseszins Σ_j W_j r_j, W_j = Summe der Gewichte 1/n_oben bzw. −1/n_unten der Stichtage, deren Horizont den Tag j enthält; Varianz Σ_j W_j² (r_j − r̄)² über die Tage in einem Horizont. Bis 1.7.0 kam sie aus den überlappenden Vorwärtsrenditen (Hansen-Hodrick-Gewichte); bei 1250 Tagen stützte sie sich auf etwa 60 unabhängige Horizonte, war im Median um 5 bis 15 % zu klein und streute stark (Fehlalarm 6,3 bis 11,5 % statt 5 %). Feld `test` bleibt `"hansen_hodrick"`, Rückfall auf Bartlett (`"newey_west"`) nur noch, wenn die neue Varianz nicht positiv oder nicht endlich ist. Annahme: Tagesrenditen ohne Autokorrelation (bei +0,1 Fehlalarm 7,2 bis 8,0 %, bei −0,1 2,2 bis 3,1 %; Hilfe). t und `se` je Bereich und über alle Stichtage rechnen weiter mit Hansen-Hodrick-Gewichten.
- Folgen: Bei `step < horizon` ändern sich `spread["t"]` und `spread["p"]` (und damit der Druck); bei `step >= horizon` (Standard, Welch) ist nichts geändert. Nachmessung mit Daten und Seeds der Studie (nur simulierte Daten, 1250 Tage, `horizon = 21`, `step` 5 und 1; in Klammern bis 1.7.0): Fehlalarm bei Signalen unabhängig von den Renditen 4,8 bis 5,9 % (6,3 bis 9,5 %) bei normalen Renditen, 4,7 bis 6,3 % (6,6 bis 9,2 %) bei GARCH; bei Signalen aus vergangenen Renditen 5,7 bis 7,1 % (8,4 bis 11,5 %), Welch bei `step = horizon` auf denselben Daten 4,7 bis 5,9 %; `horizon = 63` 4,0 bis 8,4 % (bis 22,6 %). Überdeckung der wahren Differenz 93,3 bis 97,0 %, Trennschärfe 0,3 Punkte unter bis 3,3 Punkte über einem Test mit genau 5 % Fehlalarm. Der Kern rechnet die Varianz in O(Tage) (`core/slc_ana.cpp`, Regel `SL_ANA_TAGE`); ein unabhängiger Nachbau in R trifft t auf 3e-13.
- Standardfehler bei Varianz 0: Liegen bei `step < horizon` alle Stichtage eines Bereichs (oder alle Stichtage) innerhalb von `ceiling(horizon / step) - 1` Abständen, ist die Hansen-Hodrick-Varianz des Mittels genau 0, in double aber ein winziger Rundungsrest; bisher kamen daraus `se` um 1e-11 und riesige t-Werte. Jetzt gilt eine Varianz bis 1e-10 · Σ z² (relativ) als 0: `se` und `t` sind dann `NA`, mit einer Warnung in allen drei Sprachen („Standardfehler (se) und t sind in k Zeile(n) NA …: Alle Stichtage dort liegen innerhalb eines Horizonts …“). In der Studie 3 von 567 498 Aufrufen.
- Quantilsgrenzen: Die Wahrscheinlichkeiten der Bereichsgrenzen sind jetzt i / `bins` statt `seq(0, 1, length.out = bins + 1)`; dort war z. B. 3 · 0,2 = 0.6000000000000001, und ein affin umgerechnetes Signal (`3 * x + 7`) wurde mitunter anders eingeteilt als `x` (Studie: 112 von 260 Fällen bei `step = 5`, jetzt 0 von 900 Prüfungen). Folge: Fällt eine Quantilsgrenze genau auf einen Signalwert, liegt er jetzt im oberen Bereich; die Einteilung weicht dann von `quantile(x, seq(...))` mit `cut` ab (auch `signal2`).
- Hilfe: Abschnitte „Spread-Test bei Überlappung“ (Herleitung, Annahme, Messwerte) und „Grenzen der Differenz“ (Verschiebung der Differenz bei Signalen aus vergangenen Renditen, 0,2 bis 0,4 Streuungen, bei sehr trägen Bewertungssignalen 1,0 bis 1,3, betrifft auch Welch; Vorzeichenwechsel −x nicht spiegelbildlich bei Bindung an eine Quantilsgrenze); Abbruch „zu wenige Stichtage“ z. B. bei `horizon = step = 63` und 1250 Tagen; Quellen Hansen & Hodrick (1980) und Hodrick (1992).
- Prüfung: feste Tests (Spread aus Tagesrenditen gegen eine Schleife je Tag, se NA mit Warnung, Quantilsgrenzen 5/5/5/5/6 und 3x + 7) in `tests/methodik/test-regime-szenario-parameter.R`, `tests/fehler/test_regime_szenario_parameter.py`, `tests/fehler/regime_szenario_parameter.jl`; Eigenschaft O-17 rechnet den Spread nach der neuen Formel.

### SPA je Wiederholung studentisiert (Fehlalarm wieder nahe 5 %); DSR zählt standardmäßig alle Spalten, N_eff experimentell; Hilfe mit Messwerten zur Überanpassung

- `overfit_reality_check()`: `p_spa`, `p_spa_lower` und `p_spa_upper` studentisieren jetzt jede Bootstrap-Wiederholung mit ihrer eigenen Streuung je Kandidat (derselbe Kernschätzer zum stationären Bootstrap auf der gezogenen Reihe; ein Kandidat ohne Schwankung in der gezogenen Reihe zählt in dieser Wiederholung nicht) – **bewusste Abweichung von Hansen (2005)**, der die Streuung der Daten für alle Wiederholungen nimmt. Grund: Mit Blöcken über einer Periode ist diese Streuung verrauscht und im Mittel zu klein; die SPA lehnte ohne Vorteil zu oft ab (Simulationsstudie, normalverteilt, 50 Strategien: 10,5 % bei 250, 14,7 % bei 120 Perioden; die Simulation der Quelle nutzt Blocklänge 1). `p_rc`, `best` und `mean_excess` sind bitgleich wie bisher. Der Hilfesatz, arch ab 9.0 studentisiere zusätzlich jede Wiederholung, entfällt (nicht belegt).
- Folgen: SPA-p-Werte ändern sich bei gleichem Seed. Wiederholung mit Daten und Seeds der Studie (nur simulierte Daten, `B = 499`, Standardblock, Anteil `p_spa` < 0,05; in Klammern bis 1.7.0): normalverteilt, 50 Strategien, 250 Perioden 5,15 % (10,45 %; 4000 Läufe), 120 Perioden 5,83 % (14,65 %), 10 Strategien 5,83 % (7,90 %), 10 Strategien und 120 Perioden 6,20 % (10,15 %), mit 25 zusätzlichen schlechten Strategien 4,30 % (8,60 %; 2000), GARCH(1,1) mit t-Schocks 4,80 % (8,85 %; 2000), 200 Strategien 6,5 % (600). Trennschärfe bei einem Vorteil, den ein Test mit bekannter Verteilung ohne Vorteil in 80 % findet: 74,6 bis 79,0 % (81,2 bis 86,0 %; je 500), unter GARCH-t 76,4 % (82,2 %). Ein unabhängiger Nachbau auf denselben Datensätzen gibt dieselben p-Werte bis auf den Zufall des Bootstraps (Korrelation 0,995, gleiche Entscheidung in 98 bis 99 %). Rechenzeit etwa 2,2-fach (50 Strategien, 250 Perioden: `B = 499` 0,030 → 0,067 s, `B = 999` 0,059 → 0,144 s).
- `sharpe_deflated()`: Standard `effective = FALSE` – die Versuchsanzahl ist die Zahl der gültigen Spalten N (bis 1.7.0 die effektive Anzahl N_eff = ρ̄ + (1 − ρ̄) N). `effective = TRUE` bleibt wählbar und ist **experimentell** (Hinweis beim ersten Aufruf je Sitzung ohne `n_trials`, abschaltbar mit `SIMLEV_EXPERIMENTAL=0`; Hilfeabschnitt „Experimentell“, Spalte `experimentell` im Funktionsregister): N_eff zählt die Korrelation ein zweites Mal; `sr0` lag in der Studie bei Korrelation 0,5 beim 0,76- bis 0,92-Fachen des wahren erwarteten Maximums (mit N 0,955 bis 1,007). Folgen: ohne `effective` und ohne `n_trials` ändern sich bei korrelierten Spalten `n_trials`, `sr0` und `dsr` (größeres `sr0`, kleinere DSR); `n_eff` und `rho` werden weiter ausgewiesen. Keine andere Funktion ruft `sharpe_deflated()` auf; betroffen sind nur sie und der Druck ihres Ergebnisses („verwendet“). Nachgeprüft auf Daten der Studie (je 1000 ohne Können): `sr0`/wahr 0,962, 1,009 und 0,974 (normal mit 10 und 50 Strategien, GARCH-t mit 10; Korrelation 0,5).
- Hilfe nach der Studie zur Überanpassung (nur simulierte Daten, echte Märkte nicht geprüft): `overfit_pbo()` – der Einzelwert streut stark (ohne Können 0,12 bis 0,90), bei echtem Vorteil unter 0,05 nur in 9,5 bis 78 %; `sharpe_haircut()` – die abgeschlagene Sharpe Ratio ist eine Testgröße, kein Schätzer der wahren (mit Fehlerraten und Abschlägen); `overfit_reality_check()` – der nicht studentisierte Reality Check fand unter GARCH-t einen Vorteil nur in 53 bis 63 % (Test mit bekannter Verteilung rund 80 %), daher bei unruhigen Daten `p_spa`; `param_plateau()` mit `weighted = TRUE` – der Satz „Randpunkte werden nicht öfter bestes Plateau als innere“ ist berichtigt: etwas öfter (40,6 % am Rand bei 36 % Randpunkten, ungewichtet 70 %).
- Prüfung: feste Tests zu Standard und Hinweis von `sharpe_deflated()` in allen drei Sprachen (`tests/methodik/test-signale-taktik.R`, `tests/fehler/test_signale_taktik.py`, `tests/fehler/signale_taktik.jl`); die Streuung je Wiederholung rechnet der Kern in O(T) (`spa_kernel_var_lin` in `core/research_core_impl.h`), gegen die Lag-Summe der Daten (`spa_kernel_var`) in 1800 Fällen bis 8e-15 relativ zur Varianz.

### Sharpe-Tests: Ergebnis unabhängig von der Maßeinheit (QS-Bandbreite, Prewhitening); Hilfe mit gemessenen Grenzen

- `sharpe_test()` mit `kernel = "qs"` oder `prewhiten = TRUE`, und damit auch der studentisierte Bootstrap (`method = "bootstrap"`, Standard dort): Das Ergebnis hängt nicht mehr von der Maßeinheit der Renditen ab (Anteil, Prozent oder ein anderes Vielfaches, auch nur einer Reihe). Bisher gewichtete die automatische QS-Bandbreite nach Andrews (1991) die vier Momentreihen (x, y, x², y²) mit 1, wie das R-Paket PeerPerformance (`sharpeTesting`); die Reihen der Quadrate wachsen aber mit der vierten Potenz der Einheit. Je nach Einheit änderte sich z um bis zu 0,07 und p um bis zu 0,005 (Simulationsstudie). Jetzt geht jede Reihe mit dem Gewicht 1/s⁴ ein (s² Innovationsvarianz ihrer AR(1)-Näherung), also α(2) = Σ 4ρ²/(1 − ρ)⁸ / Σ (1 − ρ)⁻⁴ – **bewusste Abweichung von der Vorlage**. Das Prewhitening schätzt das VAR(1) auf je Moment normierten Momenten und prüft die Singularität dort; bisher brach es schon bei Streuungen um 1e-6 je Periode mit „Prewhitening nicht möglich“ ab, obwohl die Momente nicht singulär waren.
- Folgen: Ergebnisse mit `kernel = "qs"` oder `prewhiten = TRUE` (auch Bootstrap-p-Werte und Intervalle) ändern sich leicht. Mit Daten und Seeds der Studie (`kernel = "qs"` mit Prewhitening, je 10 000 Läufe, 120 und 250 Perioden): |Δz| bis 0,08, anders entschieden in höchstens 10 von 10 000 Läufen; Fehlalarm bei unabhängigen Renditen vorher 5,24 und 5,19 %, jetzt 5,25 und 5,24 %, bei AR(1) 5,85 und 5,32 gegen 5,83 und 5,33 %, bei GARCH 6,52 und 6,69 gegen 6,58 und 6,71 %. Bartlett ohne Prewhitening (Standard bei `method = "hac"`) und `studentize = FALSE` sind unverändert.
- Hilfe von `sharpe_test()`, `sharpe_probabilistic()` und `sharpe_min_track_record()` nach der Simulationsstudie (nur simulierte Daten, echte Märkte nicht geprüft): Der Satz „robust gegen … Heteroskedastie“ ist berichtigt – bei GARCH-Renditen mit einer Sharpe Ratio ab etwa 0,2 je Periode deckt das 95-%-Intervall von `method = "hac"` den wahren Unterschied nur in 80 bis 89 % der Fälle, mehr Daten helfen dort nicht; gemessene Fehlalarmraten ersetzen die alten Angaben (10 bis 11,5 % bzw. 5,7 bis 8 %). Vom nicht studentisierten Bootstrap (`studentize = FALSE`) wird abgeraten (in keiner Zelle bessere Überdeckung). PSR: Die Formel unterstellt unabhängige Renditen (bei AR(1) 0,2 in 8,6 bis 10,4 %, bei GARCH mit Sharpe Ratio 0,3 je Periode in 11 bis 19 % statt 5 % über 0,95). MinTRL: `needed_periods` ist die Länge mit etwa 50 % Chance; für 80 % braucht es das 1,9- bis 2,6-Fache.
- Prüfung: z, p, se und Intervall für (c·x, c·y) mit c = 2⁻³⁰, 2⁻⁶, 2⁶, 2²⁰ und für (2⁻⁶·x, y) gleich dem Ergebnis bei c = 1 (Soll relativ 1e-9, gemessen bitgleich; mit 0,01, 100, 1e-5 höchstens 7e-14), kein Abbruch bei 2⁻³⁰; feste Tests in allen drei Sprachen (`tests/methodik/test-signale-taktik.R`, `tests/fehler/test_signale_taktik.py`, `tests/fehler/signale_taktik.jl`).

### Bootstrap reset: jedes Segment, auch das erste, per Münzwurf gespiegelt; Drift der Pfade ohne Verzerrung

- `bootstrap(method = "reset")` und `bootstrap_study()`: An Tag 1 und mit Wahrscheinlichkeit `p_break` vor jedem weiteren Tag beginnt ein Segment; jedes Segment, auch das erste, wird mit Wahrscheinlichkeit 1/2 um das Spaltenmittel gespiegelt. Bisher begann jeder Pfad ungespiegelt und wechselte an jedem Bruch; Tag t war damit nur mit Wahrscheinlichkeit (1 − (1 − 2 `p_break`)^t)/2 gespiegelt, und die Drift der Pfade hing am Anfang der Daten (Simulationsstudie: je Datensatz bis etwa 2,8 Prozentpunkte p. a., bei starkem Datenanfang im Mittel bis 2,5; z-Werte bis 22). **Alle reset-Pfade ändern sich bei gleichem Seed** (anderer Zufallsverbrauch: an Tag 1 eine Ziehung, danach je Tag die Bruchprüfung und nur bei einem Bruch eine Ziehung für das neue Segment).
- Folgen: Jeder Tag ist mit 1/2 gespiegelt; sichtbar wechselt die Spiegelung je Tag mit Wahrscheinlichkeit `p_break`/2 (bisher `p_break`), die Autokorrelation der Renditen (Lag 1) sinkt auf das (1 − `p_break`)-Fache (bisher 1 − 2 `p_break`); die Summe der quadrierten Abweichungen vom Spaltenmittel bleibt in jedem Pfad die der Daten. Mit `p_break = 0` ist jeder Pfad die Daten oder ihr volles Spiegelbild (je etwa die Hälfte), mit `p_break = 1` wird jeder Tag einzeln gespiegelt.
- Wiederholung der Simulationsstudie mit denselben Datensätzen und Seeds (500 bis 5000 Tage, `p_break` 0,005 / 0,02 / 0,1, je 200 Datensätze × 500 Pfade, nur simulierte Daten): Anteil gespiegelter Tage überall 0,49–0,51 (bisher an Tag 1 gleich `p_break`), Mittel z² je Zelle 0,79–1,19, größtes |z| 3,9, kein Kriterium verfehlt; mittlere Abweichung der Pfaddrift vom Datenmittel je Zelle höchstens 0,06 Prozentpunkte p. a. Der Warnsatz zur Verzerrung in der Hilfe entfällt; sie nennt diese Größen und, bei wenigen Segmenten (500 Tage, `p_break` bis 0,02), einen um 4 bis 6 % kleineren Median des größten Rückgangs als beim Datenerzeuger.
- Prüfung: Sollwerte der Spiegelung (Anteil 1/2 an jedem Tag, Wechsel p/2 unabhängig vom Zustand, Mittel s_t s_t+1 = 1 − p, `p_break` = 0: Daten oder volles Spiegelbild mit Pfadmittel gleich Datenmittel) als feste Tests in allen drei Sprachen (`tests/methodik/test-bootstrap-modelle.R`, `tests/fehler/test_bootstrap_modelle.py`, `tests/fehler/bootstrap_modelle.jl`); Eigenschaft G-06 (Pfade behalten die Drift der Daten) gilt jetzt („heute“ statt „erwartet“). Neue benannte Konstante `RESET_P_SPIEGEL` = 0,5 in `core/slc_boot.cpp` (Register `register/grenzen.tsv`).

### Beschleunigung in indicator_roc (experimentell), Kennzeichnung „experimentell“

- `indicator_roc()` hat die neuen Argumente `accel`, `smooth` und `ma` (experimentell): `accel = k` gibt statt der Änderungsrate M ihre Beschleunigung A(t) = M(t) − M(t − k), in derselben Form (Vektor bzw. Tabelle mit Attribut `filled`). In Zeilen bzw. Handelstagen ist M(t − k) der Wert von M k Handelstage zuvor (erster Wert in Zeile n + k + 1 je Abschnitt); in Kalendermonaten stammen die Kurse von M(t − k) vom letzten Handelstag am oder vor dem Tag `skip` + k bzw. n + k Monate vor t. `smooth = s` glättet A über s Handelstage mit `ma = "sma"` (Standard), `"ema"` oder `"wilder"` (erster Wert in Zeile n + k + s); `smooth` gilt nur mit `accel`, `ma` nur mit `smooth` (neue Meldungen). Fehlende Werte, Tage ohne Handel und die Rolle `"stufe"` wie bei M. Eine Reihe ohne Schwankung (dieselbe Prüfung wie überall, Standardabweichung der Renditen höchstens 1e-10 je Periode, auch feste Wachstumsrate) hat bei `type = "return"`, `"log"` und `"sign"` die Beschleunigung genau 0 mit dem gemeinsamen Hinweis „ohne Schwankung“; `"diff"` rechnet weiter. Eine Rechenstelle im Kern (`core/indicator_mom.h`, `ind_roc_accel`, `ind_roc_kalender_accel`). Ohne `accel` sind Ergebnisse und Meldungen unverändert.
- Die Fassung der Quelle (Ardila-Alvarez, Forró und Sornette 2015, Gl. 1: `n = f, accel = f, unit = "months"`; der Faktor Gl. 3: `n = 12, skip = 6, accel = 6`) ist Beispiel und Prüffall. Die Hilfe nennt die Quelle nur für Definition und Anstoß, beschreibt das verstärkte Rauschen (bei k = n √2-mal so stark wie M) und zeigt Regeln mit `lag = 1`.
- Neu ist die Kennzeichnung „experimentell“: Der erste Aufruf einer experimentellen Funktion oder Option in einer Sitzung gibt einen Hinweis (hier `indicator_roc()` mit `accel`); die Umgebungsvariable `SIMLEV_EXPERIMENTAL=0` schaltet ihn ab, in R, Python und Julia gleich. Die Hilfe hat dazu einen Abschnitt „Experimentell“; das Funktionsregister `register/funktionen.tsv` führt die Liste in der neuen Spalte `experimentell` (Grund und Verweis). Grund bei `accel`: In einer Studie nur mit simulierten Kursreihen (echte Märkte nicht geprüft) erkannte die Beschleunigung eingebaute Phasen seltener als vorab gefordert und nicht besser als das Momentum allein; die Hilfe verspricht keinen Vorteil.
- Prüfung: Sollwerte aus Handrechnungen und der Fassung der Quelle (`tests/methodik/test-beschleunigung.R`, `tests/fehler/test_beschleunigung.py`, `tests/fehler/beschleunigung.jl`), Eigenschaft I-17 (ohne `accel` unverändert, A = M − M(t − k) Bit für Bit) und die Beschleunigung in den Skalierungs-, Abschneide- und Störungstests der Indikatoren, 20 neue Katalogfälle im Bereich indikatoren.

### Hilfekorrekturen: Bezugsgröße der Ordergebühr, Mindestzahl der Perioden, offene Annahmen, Entnahmeregeln, Literatur

- Nur Hilfe und Prüfkatalog, keine Rechenänderung (alle Ergebnisse und Meldungen unverändert).
- `sim_costs()`: Das Volumen für `percent` ist beim Kauf der Kaufbetrag nach Abzug der Gebühr (Startkauf von 2000 EUR mit fixed 1, percent 0,25: Gebühr 5,985 EUR, nicht 6 EUR), beim Verkauf der Verkaufsbetrag vor Abzug der Gebühr.
- `portfolio_optimize()`: Die Hilfe nennt die Mindestzahl der Renditeperioden (Anzahl der Anlagen + 5, bei Kursen nach der Umrechnung auf `frequency`), wie die Meldung „Zu wenige Beobachtungen für die Optimierung“.
- Offene Annahmen stehen in der Hilfe: `sharpe_deflated()` schätzt die Varianz der Sharpe Ratios mit dem Teiler Spaltenzahl − 1; `tactical_target_volatility()` rechnet mit einfachen Renditen bis einschließlich der Zeile; `indicator_roc()` mit `ma = "ema"` hat das Gewicht 2 / (`smooth` + 1); die Entnahmeregel `endowment` entnimmt im ersten Planjahr `rate` mal Depot.
- `withdrawal_rule()`: Die Lesart von `endowment`, `abw` und `clyatt` ist als SimLev-Festlegung gekennzeichnet. Die Hilfe nennt den abweichenden Wortlaut der zugänglichen Quelle (Yale Policy 2202: Marktwert zu Beginn des Vorjahres) und die nicht geprüften Volltexte (Swensen 2009; Waring & Siegel 2015; Clyatt 2005); bei `clyatt` entfällt „Keine Abweichung“.
- Literaturabschnitt neu bei `scenario_copula()`, `dependence_analysis()`, `backcast_fit()` und `signal_analysis()`, erweitert bei `bootstrap()` (gefilterte historische Simulation, GARCH, GJR-GARCH); nur Quellen, auf die der Hilfetext schon verweist.
- Prüfkatalog `tests/eigenschaften/KATALOG.md`: Zählung der Gruppe A (16 Eigenschaften, 13 heute, gesamt 213) und Text von G-18 an die Prüfung angepasst.

### MS-GARCH: Start der Pfade aus den Daten, Pfadmittel gleich dem Stichprobenmittel, Hinweis bei kaum getrennten Regimen

- `bootstrap()` und `bootstrap_study()` mit `method = "ms_garch"`, `"ms_ar_garch_m"` und `"tvtp_ms_garch"`: Die Pfade starten nicht mehr im stationären Zustand des Modells, sondern aus den Daten: Start-Regime aus der stationären Verteilung von P, jeder Varianzpfad h_k mit dem Mittel seines gefilterten Pfads der Schätzung, gewichtet mit den geglätteten Wahrscheinlichkeiten des Start-Regimes (Rückwärtsschritt nach Kim 1994; das Gegenstück zu E[h_k | s] auf den Daten). Bisher wurde der Start bei einer Schätzung am Rand (Persistenz nahe 1, etwa beta ≈ 1 und alpha ≈ 0) beliebig groß: In einer Simulationsstudie mit bekannter Wahrheit (nur simulierte Daten) hatten Pfade am ersten Tag bis 615 % Volatilität gegen 1 % der Daten, 150 von 13 200 Läufen brachen mit „Keine gültigen Pfade“ ab, 62 weitere lieferten still Pfade mit mehr als der doppelten Volatilität.
- Neue Warnung (gemeinsame Meldung): Hat ein Pfad im Mittel mehr als die doppelte Stichprobenvolatilität (mittlere Varianz des jeweiligen Regimes über dem 4-Fachen der Stichprobenvarianz; Prüfung im Kern), warnt SimLev einmal je Aufruf.
- `method = "ms_garch"`: Die Regimemittel mu_s werden mit den geglätteten Regimewahrscheinlichkeiten statt auf dem Viterbi-Pfad bestimmt und gemeinsam so verschoben, dass Summe pi_s mu_s mit der stationären Verteilung pi das Stichprobenmittel ist; damit ist das erwartete Pfadmittel das Stichprobenmittel (bisher Abweichung (pi_2 − Viterbi-Anteil_2)(mu_2 − mu_1), in der Studie das 1,5- bis 3-Fache des Stichprobenfehlers bei schwach getrennten und kurzen Regimen). `"ms_ar_garch_m"` und `"tvtp_ms_garch"` bestimmen ihre Mittel unverändert auf dem Viterbi-Pfad (mit AR- und GARCH-in-Mean-Termen ist das Pfadmittel nicht Summe pi_s mu_s).
- Neuer Hinweis „Regime kaum getrennt“ (gemeinsame Meldung), wenn das kleinste Verhältnis der Volatilitäten zweier Regime (Wurzel aus dem Verhältnis der Startvarianzen) unter 1,5 liegt; die Hilfe nennt die Grenzen aus der Studie (schwach getrennte Regime auch mit 10 000 Tagen nicht bestimmbar, kurze Regime von 5 Tagen schlecht).
- Ergebnisse aller drei Verfahren ändern sich (andere Pfade bei gleichem `seed`); `ms_garch` auch im Mittel der Pfade. Die Schätzung selbst (omega, alpha, beta, gamma, P) ist unverändert. Eine Rechenstelle im Kern (`sl_msgarch_smooth` in `core/slc_msgarch.cpp`, `sl_bst_ms_info`, `sl_boot_ms_garch`); Sollwerttests in `tests/methodik/test-bootstrap-modelle.R`, `tests/fehler/test_bootstrap_modelle.py`, `tests/fehler/bootstrap_modelle.jl`.

### MS-GARCH: gleiche Schätzung in R, Python und Julia auch bei Daten aus Textdateien geklärt

- Die Schätzung der MS-GARCH-Verfahren (`bootstrap()`/`bootstrap_study()` mit `method = "ms_garch"`, `"ms_ar_garch_m"`, `"tvtp_ms_garch"`) rechnet in R, Python und Julia bitgleich, wenn die Eingaben bitgleich sind. Eine beobachtete Abweichung (Log-Likelihood relativ 5e-15, Parameter bis 1e-8) kam aus dem Einlesen derselben CSV-Datei: Mit 15 Stellen geschriebene Kurse (wie `write.csv()`) liest R mit `read.csv()` bzw. `as.numeric()` in seltenen Fällen eine Einheit der letzten Stelle anders als Python mit `float()` oder pandas mit `float_precision = "round_trip"` und Julia mit `parse()`; die Schätzung reagiert bei flachem Optimum darauf. Pandas liest mit der Voreinstellung 17-stellige Zahlen oft eine Einheit anders. Ergebnisse ändern sich nicht.
- Neuer Gleichlauffall mit dieser Reihe (2500 Tage, zwei Regime, beide Lesarten der Kurse; Schätzung direkt und `bootstrap()` mit Kursen) in `tests/gleichlauf/erzeugen/bootstrap.R`.

### GARCH/GJR: Rand bei omega nahe 0, Startvarianz aus den Daten bei unplausiblem Langfrist-Niveau, gemeinsame Warnung, GJR-Persistenz über 1

- `bootstrap()` und `bootstrap_study()` mit `method = "garch"` bzw. `"gjr_garch"`: Die Schätzung gilt jetzt auch dann als Randlösung (konstante Schwankung, Weg "konstant" mit Hinweis), wenn omega höchstens 1e-6 × Stichprobenvarianz ist (bis 1.7.0 nur bei omega = 0; die Prüfung hängt damit nicht mehr von der Einheit der Renditen ab). Mit omega nahe 0 hat das Modell kein Langfrist-Niveau; die Pfade standen dann fast still (in einer Simulationsstudie Pfadvolatilität bis 1e-5 der Daten, ohne Warnung). Der Hinweis nennt beide Randfälle.
- Startvarianz der Pfade: omega / (1 − Persistenz) nur noch, wenn die Langfrist-Volatilität zwischen dem 0,5- und dem 2-Fachen der Stichprobenvolatilität liegt (und die Persistenz unter 0,9999), sonst die Stichprobenvarianz (bis 1.7.0 am ersten Tag bis 2,6-fache Volatilität der Daten). Die Pfade laufen danach zum geschätzten Niveau.
- Eine gemeinsame Warnung je Aufruf: ab Persistenz 0,99 (bis 1.7.0 ab 0,999), ab Persistenz 1 mit eigenem Text (bis 1.7.0 „nahe IGARCH“, auch bei 1,77) und bei Langfrist-Volatilität außerhalb des 0,5- bis 2-Fachen. Die Merker berechnet der Kern (`sl_garch11_estimate`, neue Ausgaben `warn` und `lv_ratio`, auch in der internen Schätzung aller drei Sprachen); neue Meldungen `m.garch_w_pers`, `m.garch_w_instat`, `m.garch_w_lang`, `m.prepare_method_info` ist jetzt der Rahmen der gemeinsamen Warnung.
- GJR: Persistenz, Startvarianz und Warnung rechnen weiter mit dem Anteil kappa der gezogenen Residuen (die Pfade ziehen sie), die Schätzung begrenzt weiter alpha + beta + gamma/2 < 1 unter der Normalverteilung; liegt die Persistenz der Pfade deshalb über 1, sagt der Warntext das.
- Hilfe: knockout bei einem extremen Tag in den Daten (Renditen unter −100 % werden neu gezogen, die übrigen Pfade sind eine Auslese), Grenzen aus der Simulationsstudie (Explosionen und Warnungen je Länge der Historie, Anteil „konstant“ ohne Schwankungscluster); `dependence_dcc()` nennt den Rand.
- Auch betroffen: die GARCH-Stufe von `dependence_dcc()` und `dependence_analysis()` (Rand relativ, sonst unverändert) und die gekoppelten Reihen über `cross` bei allen GARCH- und MS-GARCH-Verfahren (Rand und Startvarianz nach derselben Regel, keine eigene Warnung). Im Prüfkatalog änderte sich keine Zahl, nur der Hinweistext.
- Prüfung: Sollwerte mit vier Reihen aus einem Erzeuger mit bekannter Wahrheit (`tests/methodik/test-bootstrap-modelle.R`), Texte der Warnung in Python und Julia (`tests/fehler`), Katalogfall `bootstrap/garch_rand_warnung` (R = Python = Julia). Nachmessung der Studie: keiner der 111 Läufe mit fast stillstehenden Pfaden mehr unter dem 0,5-Fachen der Daten ohne Warnung außer vier Grenzfällen an der Bandgrenze, unbemerkte Explosionen auf gewöhnlichen Daten ab 1250 Tagen 1 von 6000 (vorher 6), Warnungen dort 1,5 % der Läufe.

### Copula: Frank-Umkehrung bei starker Abhängigkeit, Tawn-Namen bei 90/270 Grad wie VineCopula; GARCH: rohe Residuen wählbar

- Frank-Copula: Die Umkehrung der h-Funktion, mit der `scenario_copula()` und die Vine-Simulation ziehen, löschte bei starker positiver Abhängigkeit aus (ab theta ≈ 25, Kendalls tau 0,85): Fehler 3e-5 bei theta 30, 2e-3 bei 34, 0,38 bei 60, ein Teil der Ziehungen landete auf der Schranke 1 − 1e-10. Sie rechnet jetzt bei 1 + w < 1e-3 (nur theta > 6,9) im Logarithmus; Sollwerte mit 500 Bit relativ ≤ 2,3e-16, Rundlauf h(h⁻¹(p)) = p bis theta ±60 auf 4e-14. Wirkung: `scenario_copula(families = "frank")` auf Daten mit theta 55 (Schätzung 53,4) hat jetzt Kendalls tau 0,928 und Pearson 0,982 der Szenarien (Daten 0,928 und 0,980; bisher 0,898 und 0,897). Bis theta 6,9 und für negatives theta bitgleich; Dichte, h-Funktionen, Verteilung und Schätzung unverändert.
- Tawn-Copula, **Umbenennung**: Bei 90 und 270 Grad hießen die beiden Typen bisher umgekehrt wie in VineCopula und rvinecopulib (`tawn1_90` rechnete wie VineCopula 224, `tawn2_90` wie 124, ebenso 270 Grad). Jetzt gilt `tawn1`, `tawn1_180`, `tawn1_90`, `tawn1_270` = 104, 114, 124, 134 und `tawn2`, `tawn2_180`, `tawn2_90`, `tawn2_270` = 204, 214, 224, 234 (Dichte und h-Funktionen im Inneren gegen VineCopula 2.6.1 auf 3e-15, Log-Dichte gegen rvinecopulib 1.0.0.1.0 auf 1e-12). Die Rechnung bleibt: Was bis 1.7.0 `tawn1_90` hieß, heißt jetzt `tawn2_90` (und umgekehrt, ebenso 270 Grad), mit denselben Parametern, Szenarien und Gütewerten; **Ergebnisse älterer Versionen mit diesen Namen tragen jetzt den anderen Namen**, und eine ausdrücklich genannte Familie `tawn1_90` bzw. `tawn1_270` (`copula_fit()`, `copula_vine_fit()`, `scenario_copula()`) ist jetzt die andere Copula. Betroffen sind die Spalte `family` von `copula_fit()`, die Paare von `copula_vine_fit()` und `scenario_copula()` (Tabelle, Druck, Randhinweise) und `dependence_analysis()`. Im Kern wählt bei 90/270 Grad die Grundcopula des anderen Typs (`core/slc_cop.cpp`). Die Hilfe von `copula_fit()` nennt die Zuordnung.
- `bootstrap()` und `bootstrap_study()` mit `method = "garch"` bzw. `"gjr_garch"`: neuer Eintrag `garch_resid` in `params`, `"normalized"` (Standard, wie bisher bitgleich: standardisierte Residuen zentriert und auf Streuung 1 gebracht) oder `"raw"` (die rohen Residuen (r − mu) / sigma wie im Python-Paket arch, auch für die gekoppelten Reihen; kappa der GJR-Persistenz aus diesen Residuen). Mit `"raw"` kommt etwa mean(z) mal die mittlere Volatilität zur Drift hinzu: in acht simulierten Reihen −0,7 bis +2,7 Prozentpunkte p. a., das Pfadmittel lag dann in allen acht näher am Stichprobenmittel. Die Hilfe nennt beide Wege. Neuer Eintrag in `params` aller Bootstrap-Ergebnisse; Zwischendateien von `bootstrap_study()` aus 1.7.0 gelten damit als fremd. Im Kern: `sl_garch11_estimate` mit dem neuen Argument `raw`.
- Prüfung: Sollwerte der Frank-Umkehrung und Tawn je Typ und Drehung gegen VineCopula (`tests/methodik/test-abhaengigkeit.R`), rohe Residuen gegen (r − mu) / sigma auf 1e-12 (`tests/methodik/test-bootstrap-modelle.R`; Gegenprobe mit arch 9.0.0 auf acht Reihen: gleich bis 4e-16), neue Katalogfälle `cop/bi_frank_gross`, `cop/bi_frank_szen` und `bootstrap/garch_resid_raw` (R = Python = Julia).

### Neuer Copula-Standard: sechs Familien, Unabhängigkeit nach BIC, Familie nach AIC; Galambos und Tawn experimentell

- **Ergebnisänderung:** `copula_fit()`, `copula_vine_fit()`, `scenario_copula()` (mit `families`, `structure` oder `copula`) und `dependence_analysis()` (Spalte `copula` und Liste `copulas`) wählen ohne `families` (oder mit `families = "all"`) und ohne `criterion` anders als bis 1.7.0. Standardliste sind die sechs Familien der Vergleichspakete rvinecopulib und VineCopula (gaussian, t, clayton, gumbel, frank, joe; Drehungen nach dem Vorzeichen von Kendalls Tau), Auswahl mit dem neuen `criterion = "bic_aic"`: Hat keine Familie ein BIC unter 0 (das BIC der Unabhängigkeit), ist das Paar unabhängig, sonst gilt die Familie mit dem kleinsten AIC. Bis 1.7.0 galten 15 Namen (mit Galambos und Tawn) und das AIC.
- Neu ist das Ergebnis „unabhängig“ in `copula_fit()`: mit `"bic_aic"` steht dann vor den Familien die Zeile `independence` (`par1`, `par2` fehlend, `loglik`, `aic`, `bic`, `lambda_lower`, `lambda_upper` 0), wie in den Paaren von `copula_vine_fit()`; `scenario_copula()` mit zwei Reihen simuliert dann unabhängig, `dependence_analysis()` zeigt `independence`. In der Vine bleibt die Unabhängigkeit wie bisher Kandidat; neu ist nur, dass sie mit `"bic_aic"` nach dem BIC gewinnt.
- Grund: eine Studie nur mit simulierten Daten (echte Märkte sind nicht geprüft). Zielgröße auf frischen Prüfdaten (75 % Trefferquote der wahren Familie, 15 % „unabhängig“ bei unabhängigen Reihen, 10 % beste Annäherung bei Extremwert-Daten) 80,5 gegen 76,2 für das AIC allein mit denselben sechs Familien und 62,5 für den Standard bis 1.7.0. Fehlalarm bei unabhängigen Reihen 2 % bei 1 000 und 2 500 Werten, 8,3 % bei 250 Werten (vorab gesetzte Grenze 8 % knapp verfehlt; der Standard wurde dennoch übernommen). Die Hilfe nennt die Zahlen und die Abweichung von den Vergleichspaketen (dort AIC ohne Unabhängigkeit).
- Wie bis 1.7.0 oder wie die Vergleichspakete: `criterion = "aic"` gibt die Wahl von rvinecopulib und VineCopula mit denselben sechs Familien; mit den früheren Namen in `families` und `criterion = "aic"` die Wahl bis 1.7.0. Aufrufe mit einer eigenen Familienliste rechnen unverändert (ohne `criterion` dann `"aic"`).
- Galambos, `tawn1` und `tawn2` (alle Drehungen) sind experimentell: nur mit Namen in `families`, nicht in der Standardliste und nicht in `"all"`; der erste Aufruf je Sitzung und Funktion gibt den Hinweis „experimentell“ (abschaltbar mit `SIMLEV_EXPERIMENTAL=0`), Hilfeabschnitt „Experimentell“, Funktionsregister Spalte `experimentell`.
- Kern: Auswahl `SL_COP_BIC_AIC` in `sl_vine_fit` und die Entscheidung von `copula_fit` im Kern (`research_vec` op 58 Art 14), Gleichstandsregeln im Register. Druck: „Kriterium AIC, Unabhängigkeit nach BIC“ in Vine und Szenarien. Schnittstelle: neuer Standardwert von `criterion` (`tests/schnittstelle/CHANGES.md`).
- Prüfung: die neue Standardwahl ist auf 392 Datensätzen aus den frischen Prüfdaten der Studie (alle 181 Zellen) in allen Fällen dieselbe wie die des Studienskripts; Tests in R, Python und Julia (Unabhängigkeits-Zeile, Familienzeilen gleich `criterion = "aic"`, Vine und Szenarien, Hinweis „experimentell“).

### Hilfe: Trefferquoten der Copula-Wahl, Galambos und Tawn bei Extremwert-Daten, Grenzen von GARCH, Einlesen von Kursen; feste Vergleichsfälle mit rvinecopulib und VineCopula

- Nur Hilfe und Tests, keine Ergebnisänderung.
- `copula_fit()`: die gemessenen Trefferquoten der Paketwahl `criterion = "aic"` (im Abgleich mit 1 860 simulierten Datensätzen bei 250 / 1 000 / 2 500 Werten 53,5 / 80,5 / 90,8 %, gleich oft wie rvinecopulib und VineCopula) neben dem Hinweis, dass für den Standard die Zahlen der Studie gelten; im Abschnitt „Experimentell“ die Gumbel-Treffer mit und ohne Galambos und Tawn (42,8 gegen 72,8 %, um 180 Grad gedreht 50,0 gegen 80,6 %, in der Studie zum Standard 48,5 gegen 82,1 %) und wie knapp der Fehlgriff meist ist.
- `copula_vine_fit()`: Anteil schwach abhängiger Familien bei unabhängigen Reihen gemessen statt geschätzt (AIC mit neun Familien 40 bis 44 %, mit sechs rund 34 bis 37 %, im ersten Baum 61 bis 76 %); rvinecopulib und VineCopula liegen mit ihrem eigenen Standard bei 34 bis 36 bzw. 51 bis 54 % und wählen mit derselben Familienmenge wie SimLev (bis 1.7.0 hieß es, sie verhielten sich ebenso).
- `bootstrap()`, `bootstrap_study()` (Wege `"garch"`, `"gjr_garch"`): Urteil der Simulationsstudie „trägt eingeschränkt“ mit der Grenze Ausreißer (einzelner extremer Tag: mehr ungültige Versuche; dazu dicke Ränder: vereinzelt Explosionen ohne Warnung). `dependence_dcc()`: die GARCH-Stufe ist dieselbe Schätzung wie im Bootstrap, warnt aber nicht; Anteil der Schätzungen, bei denen der Bootstrap warnen würde, je Länge 250 bis 5 000 Tage.
- `series_align()` (Einstieg für eigene Daten): Hinweis zu Kursen mit 15 und mehr Stellen (R `read.csv()` und pandas mit Voreinstellung runden Dezimaltext nicht immer korrekt; gleiche Ergebnisse in den drei Sprachen mit 17 Stellen und `float_precision = "round_trip"`).
- Prüfung: 93 Paar- und 10 Vine-Fälle des Abgleichs als feste Tests in R, Python und Julia (`tests/methodik/test-copula-pakete.R`, `tests/fehler/test_copula_pakete.py`, `tests/fehler/copula_pakete.jl`; Daten und Sollwerte `tests/methodik/copula_pakete_*`): mit `criterion = "aic"` Familie bzw. Struktur und Familie je Kante wie die Pakete, Parameter relativ ≤ 2e-4, Log-Likelihood nicht mehr als 1e-3 unter einem Paket; dazu die Wahl bis 1.7.0 mit den 15 früheren Namen.

### Hilfe und Literatur: Quelle der effektiven Versuchsanzahl, Faustregel für q beim Varianzquotienten, Nachträge im Literaturverzeichnis

- Nur Hilfe und `LITERATUR.md`, keine Rechenänderung (alle Ergebnisse und Meldungen unverändert).
- `sharpe_deflated()`: Die effektive Versuchsanzahl N_eff = ρ̄ + (1 − ρ̄) N hieß bisher „Heuristik ohne Literaturquelle“. Sie steht bei Bailey & López de Prado (2014) in Anhang A.3 als Gleichung 9 (Interpolation zwischen einem Versuch bei mittlerer Korrelation 1 und N Versuchen bei mittlerer Korrelation 0, ohne Herleitung; gelesen in der Vorabfassung vom 31. Juli 2014). Die Hilfe nennt jetzt diese Stelle; `effective = TRUE` bleibt experimentell.
- `indicator_variance_ratio()`: Zahl zur Wahl von q aus Lo & MacKinlay (1989, Abschnitte 3.1 und 4.1): Weil der Quotient nicht unter 0 fällt, ist der Testwert unter Homoskedastie nach unten beschränkt (Schranke der Quelle −√(3 n / (2 q)), gilt ab q = 3; aus der Formel der Hilfe genau −√(3 q n / (2 (2q − 1)(q − 1)))); bei q = n/2 sind das nach der Quelle −1,73, am linken Rand wird dann zum 5-%-Niveau nie verworfen. Die Autoren rechnen deshalb nur mit q bis zur halben Stichprobe (Faustregel q ≤ n/2). Die Quelle steht jetzt im Literaturabschnitt der Hilfe.
- `backcast_fit()`, `signal_analysis()`: Literaturabschnitte mit vollständigen Titeln.
- `LITERATUR.md`: nachgetragen sind Quellen, die Hilfeseiten oder Hinweise nennen, das Verzeichnis aber nicht führte: Andrews (1991) und Andrews & Monahan (1992) (`sharpe_test()`), Wilson (1927) (`bootstrap_probability()`), Chow, Jacquier, Kritzman & Lowry (1999) (`indicator_turbulence()`), Lo & MacKinlay (1989), Hwang & Valls Pereira (2006) (Hinweis der GARCH-Verfahren bei kurzen Reihen); als sekundär gekennzeichnet Roscoe (1975) (`indicator_quantile()`) und Tinsley (2026) (`overfit_walk_forward()`). Beim Eintrag steht jeweils, was geprüft und was nicht eingesehen ist.

### RSI nach Ehlers und Keltner-%B ohne Auslöschung, Eigenzerlegung sehr kleiner Matrizen, Hilfe zu Grenzfällen der Portfolio-Optimierung

- `indicator_rsi(method = "ehlers")`: Die Abstände der Laguerre-Stufen werden direkt fortgeschrieben (mit e_t = x_t − L0_{t−1} = Δx_t + γ e_{t−1}: D_k(t) = γ D_k(t−1) + (1 + γ) ΔL_{k−1}) statt als Differenz fast gleicher Stufen gebildet; mathematisch gleich, ohne Auslöschung bei kleinem CU oder CD. Beispiel γ = 0,6, Kurs c + (0, 1, 1): RSI 3400/49 und 7500/101 für jede Höhe c (bis 1.7.0 bei c = 1e6 relativ 5e-11 daneben). Die Regel „Abstand relativ zur Stufe höchstens 1e-13 gilt als 0“ (Vorwert im flachen Abschnitt) bleibt. Folge: letzte Stellen (Katalog bis 2,8e-13, nach einem flachen Abschnitt bis 1,1e-12 relativ).
- `indicator_bands(type = "keltner")`: An Tagen ohne Kursänderung ist `pctb` = 0,5 + (x_t − Mitte) / (2 k ATR) mit x_t − Mitte = −MA(x − x_t) (Mittel der um den Kurs verschobenen Reihe, eine Rechnung je flachem Lauf). Bis 1.7.0 wurde %B in langen flachen Abschnitten, in denen die ATR abklingt, zu Rundungsrauschen (bis etwa 3e-5) oder fest 0,5. Beispiel n = atr_n = 2, k = 2, Kurs c (1, 2, 2, …): %B = 0,5 + (2/3)^(t−1) / 8 für jede Höhe c. Übrige Ausgaben und Tage mit Kursänderung unverändert.
- Symmetrische Eigenzerlegung im Kern: Matrizen mit größtem Betrag unter 2^-1024 (subnormal) werden je Wert mit `ldexp` skaliert (wie die Kreuzsummen seit 1.7.0); bisher war der Skalierungsfaktor unendlich und das Ergebnis NaN bzw. der Fehler „eigen: QL-Verfahren konvergiert nicht“. Die Eigenzerlegung nutzen die Kovarianzschätzer `cov = "ewma"`, `"denoise"`, `"gerber"`, `"gerber_a1"` und die quadratischen Programme der Portfolio-Funktionen (`portfolio_optimize()`, `portfolio_frontier()`, `portfolio_rolling()`, `portfolio_cpcv()`), außerdem `scenario_copula()` und `dependence_dcc()`. Folge: 9 von 300 Zufallsfällen der Kovarianzschätzer (Renditen um 1e-160, Kovarianz subnormal; bis 1.7.0 wie in R 1.6.6 der Fehler) geben jetzt eine Kovarianz; sonst bitgleich.
- `portfolio_optimize()`, Hilfe: Mit weniger Perioden als Anlagen und einer Mischung ohne Schwankung in den Daten haben `max_sharpe` und `max_diversification` kein endliches Optimum; das Ergebnis ist eine solche Mischung (Volatilität 0 bis auf Rundung, oft mit der Warnung „NaNs produced“). `min_cvar` und `min_cdar` geben bei mehreren gleich guten Lösungen (z. B. Geldmarkt mit festem Zins, der sich bis zu einem Anteil ohne Drawdown mit einer schwankenden Anlage mischen lässt) eine davon zurück; Rendite und Volatilität können sich zwischen diesen unterscheiden. Keine Ergebnisänderung.
- Prüfung: Sollwerte (Herleitung im Test) in `tests/methodik/test-konstante-verlaeufe.R` und `test-slc.R`, `tests/fehler/test_konstante_verlaeufe.py`, `tests/fehler/konstante_verlaeufe.jl`; Eigenschaft I-12 (Störungstest auf konstantem Kurs) gilt jetzt, der RSI nach Ehlers dort bis auf die Kondition der gerundeten skalierten Kurse (exakte Rechnung in Brüchen zeigt denselben Unterschied).

## SimLev 1.7.0

Version (R/Python/Julia) nach zwei Stufen der Überarbeitung. In Stufe 1 kam jede Rechnung einmal in den gemeinsamen C++-Kern; R, Python und Julia prüfen seitdem die Eingaben, geben die Meldungen aus und bauen die Ergebnisse. Stufe 2 berichtigt auf dieser Grundlage Kalender und Datenmodell, Engine und Steuer, Bootstrap, Entnahme, Planung und Studien (Punkte unten), und ein Prüfnetz aus Eigenschafts- und Mutationstests, Zufallsvergleichen der drei Sprachen und einer Änderungsbilanz gegen den jeweils vorigen Stand sichert jeden Schritt ab.

### 1.7.0 – Gleichlauf der Sprachen: später Zins als benannter Wert, Plateau ganzer Zahlen, lineare Füllung ganzer Zahlen, Kreuzsummen sehr kleiner Werte

- Fehlerbehebung (Julia, Python): `series_leverage()` und `sensitivity_leverage()` mit einem Zins als benanntem Vektor der Länge 1 (Julia `named(Datum => Zins)`, Python `pandas.Series` mit Datum als Index), dessen Datum nach dem Datenbeginn liegt, rechnen wie R erst ab diesem Datum (davor NA); bisher verlor der Wert seinen Namen und galt ab der ersten Zeile (Python mit `dict` war schon richtig).
- Fehlerbehebung (Python, Julia): `param_plateau()` (und damit `summary()` und `param_bootstrap(by = "plateau")`) mittelt eine ganzzahlige oder logische Kennzahl wie R nach der Regel für ganze Zahlen (genaue Summe durch Anzahl); bisher wich `plateau_mean` in der letzten Stelle ab (z. B. 134/3: 44,666666666666664 statt 44,66666666666667).
- Fehlerbehebung (R): `series_align(fill = "linear")` liefert für eine ganzzahlige Spalte ohne eigenen Wert im Kalender, die aus Werten davor und danach gefüllt wird, Kommazahlen; bisher wurden die Zwischenwerte auf ganze Zahlen abgeschnitten (13 statt 13 + 10/30).
- Fehlerbehebung (Kern): Kreuzsummen von Varianz, Kovarianz und Korrelation skalieren sehr kleine (subnormale) Abweichungen jetzt je Wert mit einer Zweierpotenz; bisher wurde der Faktor unendlich und das Ergebnis NaN (z. B. `var(c(0, 0, 0, 5e-324))` jetzt 0 wie R).
- Prüfnetz: Der Gleichlauf vergleicht Python und Julia in den Zufallsfamilien mit dem neuen R (nicht mehr mit R 1.6.6; der Vergleich von R mit 1.6.6 ist nur noch Hinweis, Änderungen prüft die Änderungsbilanz) und kennt erwartete Abweichungen gegen die Basisfunktionen von R je Familie mit Begründung (`tests/werkzeuge/gleichlauf/erwartet.tsv`: Summenregel und Produkte in double, ein Fehlwert, eigene Potenz).

### 1.7.0 – Verkaufsziel des Rebalancings bei sehr hohem Steuersatz

- Fehlerbehebung: Beim Rebalancing mit Steuer ist der Depotwert nach der Steuer der Umschichtung ein Fixpunkt V = TS − ΔX(V). Endet die Iteration nicht nach 100 Runden (sehr hoher Steuersatz über `tax_profile(rate = )`, bis 100 % erlaubt, und großer Gewinnanteil der verkauften Anlage), wird V mit Bruchteilen jetzt direkt gelöst (ΔX ist dann stückweise linear in V). Bisher galt der Wert nach 100 Runden: Er lag über dem Fixpunkt, die Steuer war zu niedrig und das Zielgewicht wurde verfehlt. Beispiel: Satz 100 %, die verkaufte Anlage hat sich verhundertfacht, Zielgewicht 95 %: Depotwert 168 067,23 EUR (V = (TS − k·H_A)/(1 − k·w)) statt 169 661,95 EUR, Gewicht 95,00 % statt 95,06 %. Bei Sätzen bis rund 60 % (auch mit Soli und Kirchensteuer) endet die Iteration weit früher; kein bisheriger Prüffall war betroffen, alle übrigen Läufe und Läufe mit ganzen Stücken bleiben bitgleich.

### 1.7.0 – Gemeinsame Steuerzahlung aus dem eigenen Geld, keine Datenreihen vor dem 01.01.0001

- Fehlerbehebung: Müssen mehrere Anlagen am selben Tag eine Steuer zahlen (Vorabpauschale, § 23-Steuer, Vorauszahlung) und mindestens zwei davon verkaufen, zahlt jede Anlage, deren eigenes Geld reicht, ihre Steuer daraus und verkauft nicht; nur ein Fehlbetrag geht an das freie Geld der übrigen und an den gemeinsamen Verkauf (wie in der Hilfe beschrieben). Bisher (seit dem gemeinsamen Planen der Zwangsverkäufe in dieser Version) wurde eine solche Anlage trotzdem zum Verkauf eingeplant, und ihr Geld zahlte die Steuer der anderen. Beispiel mit drei Fonds und ganzen Stücken: Statt des einzigen Stücks von A verkaufen B und C je ein Stück; die Steuer des Laufs beträgt 16,74 EUR (Vorabpauschale 11,54 EUR und die Verkäufe von B und C) statt 273,91 EUR. Kein bisheriger Prüffall war betroffen.
- Datenreihen mit Tagen vor dem 01.01.0001 (Datum, Datum-Uhrzeit oder Text wie "0000-12-31") lehnen `simulation()` und alle Funktionen, die eine Datumsspalte oder einen Datumsvektor lesen (z. B. `series_check()`), mit derselben Meldung wie einzelne Daten ab und nennen die erste solche Zeile („simulation: date: Zeile 2 muss ein einzelnes Datum sein …“). Bisher wurden sie angenommen; der Kalender kennt kein Jahr 0.

### 1.7.0 – Hilfe aus einer Quelle und geprüft, Hilfe berichtigt, Hinweise der Entnahme

- Hilfe: Eine Prüfung (`tests/werkzeuge/doku/hilfe.py`) liest das Funktionsregister und prüft für jede exportierte Funktion, dass sie in jeder ihrer Sprachen Hilfe hat, dass die Argumentliste der Hilfe der Signatur entspricht (R zusätzlich `tools::codoc`, `checkDocFiles`, `undoc`), dass die Signaturzeile der Julia-Hilfe zum Code passt und dass jedes Beispiel läuft (R 134 Hilfeseiten, Python 158 und Julia alle Beispiele). Die Julia-Signaturzeilen erzeugt sie mit `--write` aus dem Code. Die Argumentlisten und Beispiele der Indikatoren in Python und Julia erzeugt `core/gen_indikatoren.py` aus den R-Hilfeseiten (eine Quelle). Ergänzt: fehlende Argumente in Python und Julia (u. a. `tactical_target_volatility()`, die Signal-Bausteine mit `trading`, `data`, `column`, `overfit_pbo(n_splits, seed)`, `sharpe_deflated(expected_max)`, `sharpe_haircut(distribution)`), Hilfe der Julia-Funktionen `bootstrap_config()`, `momentum_score()`, `withdrawal_max_rate()` und `inherits()` (hing an der falschen Definition) sowie `nrow()`/`ncol()`, eine Seite für die Methoden der Ergebnisklassen (R `?"SimLev-methods"`) und eine eigene Seite für die Methoden der Sensitivitätstabellen (`?"SimLevSensitivity-methods"`, Prozentskala und Art der Grafik). Interne Kürzel der Entwicklung sind aus Hilfe und Kommentaren entfernt; Python und Julia nennen statt `set.seed()` ihren eigenen Zufallsgenerator.
- Berichtigt bzw. ergänzt: Datum als Faktor ist kein Eingabeformat (`simulation()`), Literatur (Singleton 185–187, Einleitung, interne Verweise), Python-arch-Vergleich (`overfit_reality_check()`), Laufzeit von `copulas` (`dependence_analysis()`), Lesart von `percentile` (`dependence_validate()`), Renditen und Wechsel ohne Kosten (`overfit_walk_forward()`), Sortierung der Zustände (`regime_hmm()`), `view_cor()`/`view_rank()` in `views` mit Beispielen, Filter gegen null statt Überrendite (`tactical_rotation(absolute = TRUE)`), `min_exposure` vor dem Polster, alle neun Regeln mit Warnung bei kleiner `rate` und Quellen aller Entnahmeregeln (`withdrawal_rule()`), Randfälle der PWR, `pwr`/SWR für jährliche Entnahme zu Jahresbeginn, Bausteine statt alter Argumente (Paketübersicht, `asset_config()`, `summary()`), `partial_exemption` in der Verkaufssteuerformel, Umschichtung zum Tageskurs (`tactical_simulation()`), Beispiel mit Steuer (`wrapper_config()`) und mit zwei Anlagen (`rebalance_trigger()`), Zeitpunkt der Auslöser (`rebalance_trigger()`, `event_col`, `event_weight`), Gebührenformel `min(max(fixed + percent · Volumen, min), max)`, Indikatoren (Lempérière-Signal, Start der Filter, Laufzeitliste, MAD, Ichimoku, ROC, SAR gegen TTR, Varianzquotient, ADX gegen TA-Lib, `np` mit `c = 2` in `bootstrap_block_length()`), `exponent = 2` als Hauptregel von Moreira & Muir, `tau` der Vine-Paare, `bootstrap_validate()` prüft die Verteilung nicht, Beispielsammlungen und Entwicklerdokumente.
- `withdrawal_rule(ratchet_threshold = 0)` ist ein Fehler (bisher angenommen, Hilfe sagte „> 0“).
- `withdrawal_perfect_rate()`: Hinweis bei negativer PWR (Zielvermögen nur mit Einzahlungen erreichbar) und bei Überlauf (PWR NA); Zahlen unverändert.
- Druck der Entnahme: Die Zeile SWR trägt bei `timing = "end"` oder unterjährigen Perioden den Zusatz „(jährlich, Jahresbeginn)“; `summary()` hat dafür die Felder `timing` und `frequency`.

### 1.7.0 – Zahltexte unabhängig von der Spracheinstellung, Grafik ab Python 3.10, wählbares Fenster im Dashboard, klarere Druckausgaben

- Spracheinstellung: Der gemeinsame Kern schreibt und liest Zahlen jetzt immer mit Dezimalpunkt (C-Spracheinstellung je Umwandlung, nur im laufenden Thread). Stellt ein Python- oder Julia-Programm die Zahlenschreibweise auf Deutsch (`locale.setlocale(locale.LC_NUMERIC, "de_DE.UTF-8")`), druckt SimLev nicht mehr „10026,97 EUR“, und `plot()` bricht nicht mehr mit „could not convert string to float: '7,5'“ ab; unter der C-Spracheinstellung bleibt alles gleich. R stellt die Zahlenschreibweise selbst fest ein und ist nicht betroffen.
- Python: Die Grafik verwendet `fma` aus dem C-Kern statt `math.fma`, das es erst ab Python 3.13 gibt; Grafiken laufen damit wie angegeben ab Python 3.10, unter 3.13 mit unveränderten Bildern.
- Dashboard (`plot(<Ergebnis>)`, `plot_dashboard()`, `export_dashboard()`): Das Fenster der rollierenden Renditen ist mit `rolling_window` wählbar (in Jahren, Zahl größer 0, Standard 1); es umfasst `round(365.25 * rolling_window)` Kalendertage, die erste Rendite steht rund ein Fenster nach dem Start (bisher fest bis zu 30 Zeilen, hochgerechnet aufs Jahr; die Achse reichte im Beispiel von −70 % bis +460 %). Ist der Zeitraum kürzer als das Fenster, zeigt das Feld „Zu wenige Daten“. Die Linien wechseln am Vorzeichenwechsel an der Nulllinie die Farbe (R zog bisher gerade Sehnen über die Abschnitte des anderen Vorzeichens); Linien mit Lücken bleiben auch über 1600 Punkte unterbrochen (Python, Julia). Ein fehlender Endwert erscheint als „NA“, ein unendlicher als „Inf Mio.“ (bisher brach die Grafik in jeder Sprache anders ab).
- `plot(planning_goal(...))`: Der Ausschnitt reicht von min(goal/20, start_value/2) bis max(3 · goal, 2 · start_value), bei `goal = 0` von start_value/20 bis 3 · start_value (bisher in R ein Fehler „need finite 'ylim' values“); der Startwert ist als gepunktete Linie markiert.
- Hebeltabellen (`sensitivity_leverage()`, `sensitivity_rebalancing()`): `print()` zeigt auch eigene Kennzahlen aus `metrics` (vier gültige Stellen) und rechnet den optimalen Hebel aus den vorhandenen Zeilen; `plot(metric = )` prüft den Namen und nennt die möglichen Kennzahlen; die gepunktete Linie steht nur bei Kennzahlen mit Richtung, beim größten Wert, wenn größer besser ist, beim kleinsten bei Risikokennzahlen, beschriftet mit „Maximum“ bzw. „Minimum“ (bisher immer beim größten Wert).
- Druck: `summary()` einer Bootstrap-Studie nennt die Pfadlänge in Zeilen mit dem Vorlauf („Pfadlänge: 830 Zeilen (davon 100 Vorlauf)“, neues Feld `burn_in`), zeigt mean, sd, lpm und hpm mit vier gültigen Stellen (bisher 0.001, 0.000, -0.000) und verbreitert die Spalte der Kennzahl im gepaarten Vergleich. `result_analysis()` nennt bei verschiedenen Zeiträumen je Reihe eine Zeile (bisher nur den Zeitraum der ersten Reihe); „Aktive Rendite p. a.“ heißt „CAGR-Differenz p. a.“, der mittlere Drawdown „Mittl. Drawdown je Phase“, der längste „Längster DD, Hoch bis Hoch“; `print(<Ergebnis>)` heißt „Mittl. DD je Tag“ und „… Tage unter dem Hoch“ (gleiche Namen hatten verschiedene Werte). Der Steuerteil erscheint, sobald mit `tax_profile()` gerechnet wurde, auch bei 0 EUR; `summary()` zeigt dann „Gezahlte Steuern“ (neues Feld `tax_profile`). `summary()` einer Strategie weist ab derselben Abweichung wie `simulation()` (1e-6) auf eine Summe ungleich 100 % hin und nennt die Summe (bisher erst ab 0,001); `print()` einer Strategie zeigt die Anteile mit einer Nachkommastelle, `print(asset_config())` die Teilfreistellung beim Steuerregime Investmentfonds (bisher bei `asset_class = "etf"`). `print()` eines Tarifs schreibt die Koeffizienten der Formel mit allen Stellen (z. B. 883,745; mitgelieferte Tarife unverändert).
- Tarifdatei: Die Kommentarzeile „# Geltung:“ erkennt nur Leerzeichen und Tabulator zwischen den Teilen (ein geschütztes Leerzeichen jetzt in allen Sprachen wie bisher in R keine Geltung). Python trennt die Zeilen nur an LF, CRLF und CR wie R und Julia (bisher auch an Seitenvorschub, U+2028 u. a.).
- Python: Die Summe der gezahlten Gebühren (`fees_paid`) gilt je Thread; gleichzeitige Läufe in Threads bekamen bisher teils das Ergebnis eines anderen Laufs. Julia: Der Hinweisschalter von `portfolio_rolling()` gilt je Task statt für das ganze Modul. Julia: `print(asset_config())` mit Wrapper schreibt kleine Anteile und Kosten ohne Exponenten („B 0.0005 %“ statt „B 5e-04 %“) wie R und Python.

### 1.7.0 – Unsortierte Daten überall sortiert, eine Regel für Datumsangaben, Abbruch bei unmöglichen Angaben, Argumente nach Stellung, trades in R, var(use) in Regeltexten

- Unsortierte Tabellen: Ist die Spalte `date` lesbar und ohne NA, aber nicht aufsteigend, sortieren jetzt alle Funktionen die Zeilen stabil mit dem Hinweis „Zeilen sind nicht nach 'date' sortiert …“ wie bisher `simulation()`, `portfolio_optimize()`, `regime_hmm()` und `dependence_analysis()`: Signale, Indikatoren, `series_trading_days()`, `momentum_score()`, die Taktik-Funktionen, `series_leverage()`, `sensitivity_leverage()`, `index_bond()`, `index_money_market()`, `index_currency_hedged()` und die Entnahmen mit Datumsprüfung (bisher Abbruch). Ergebnisse je Zeile (Signale, Indikatoren, `series_trading_days()`, `momentum_score()`, `series_leverage()`, `index_*()`) kommen in der Zeilenfolge der Eingabe zurück und passen so zur Tabelle des Aufrufs; Gewichte der Taktik stehen wie die Simulation in Datumsfolge. Ein NA im Datum bleibt ein Fehler. `series_check()` meldet eine Tabelle ohne Zeilen als Fund „keine Daten (0 Zeilen)“.
- Datumsangaben: Einzelne Datumsangaben (`start`, `end`, `base_date` …) folgen überall der Regel der Datumsspalten: JJJJ-MM-TT oder JJJJ/MM/TT, danach nur das Ende oder eine Uhrzeit. „2020-12-311“ (bisher 31.12.2020) und „05-01-2024“ (bisher Jahr 5) sind ein Fehler; der Start eines Assets als Liste ebenso. Datum-Uhrzeit gilt als Kalendertag der eigenen Zeitzone, in R jetzt auch dort, wo bisher ein Fehler kam; der Start von `dca_plan()` und `rebalance_plan()` mit Datum-Uhrzeit östlich von UTC lag in R einen Tag zu früh (01.03.2024 00:00 Berliner Zeit als 29.02.) und verschiebt Termine auf den richtigen Tag. `as.Date()` in Regeltexten liest `%z` und `%s` in UTC (bisher in der Systemzeitzone), in allen drei Sprachen.
- Unmögliches bricht ab, Unplausibles warnt: `spread` ab 200 (Prozent) ist ein Fehler (der Verkaufskurs wäre null oder negativ), über 20 eine Warnung, in `asset_config()` und bei Assets als Liste. `asset_config()` warnt bei Angaben ohne Wirkung (Signalspalten bei `trading = "bnh"`, `deliverable = TRUE` bei etf, certificate oder eigenem `tax_regime`). `withdrawal_cohorts(wrap = TRUE)` bricht ab, wenn eine Kohorte länger als die Daten ist; `withdrawal_simulation()` und `withdrawal_max_rate()` warnen, wenn `years` bzw. `periods` länger als die Pfade sind (gerechnet wird wie bisher mit der Pfadlänge). `plot(x, compare = )` prüft die Daten, nicht nur ihre Zahl.
- Schnittstelle: Python und Julia nehmen dieselben häufigen Argumente nach Stellung wie R, etwa `simulation(daten, strategie, 5000)`, `asset_config("etf")`, `rebalance_plan(1)`, `tax_profile(26.375)`, `withdrawal_rule("constant")`, `tax_tariff("datei.csv")`, `index_bond(d, "y10")`, `export_dashboard(res, "datei.svg")`; benannte Aufrufe und Ergebnisse bleiben gleich. R: `res$trades` liefert die Buchungsliste je Asset (Käufe, Verkäufe, Steuerbuchungen) aus dem gemeinsamen Kern wie in Python und Julia; die Felder des Ergebnisses (`names(res)`) bleiben unverändert. Die Julia-Hilfe erklärt, wie allgemeine Exportnamen (`nrow`, `NA` …) bei Namenskonflikten mit `SimLev.` angesprochen werden.
- Regeltexte in Python und Julia: `var(x, use = …)` wertet alle fünf Werte von `use` wie R aus (bisher still ignoriert: `use = "complete.obs"` gab NA statt des Werts ohne NA, `"all.obs"` keinen Fehler). Python: Byte-Texte (numpy-Typ „S“) brechen mit eigener Meldung ab statt still „b'…'“ zu werden.

### 1.7.0 – Regime, Szenarien, Signalanalyse und Parametersuche: Mindestdaten und Vergleich ohne Regime, Prüfung je Annahme, Hansen-Hodrick-Test, Gleichstand und gleichmäßige Ziehung

- `regime_hmm()`: Mindestens k · max(50, 5 · Spalten) Perioden (bisher 50 · k unabhängig von der Spaltenzahl), sonst Abbruch; einige bisher laufende Aufrufe mit vielen Spalten brechen ab. Kommen weniger als 10 Datenwerte (Perioden mal Spalten) auf einen Parameter, erscheint eine Warnung. Neue Felder `loglik_1` und `bic_1` (Modell mit einem Zustand, also ohne Regime); ist es nach BIC besser, kommt ein Hinweis, und `print()` zeigt den Vergleich. `converged` kommt aus dem Abbruch der Schleife und ist jetzt auch richtig, wenn die Schranke genau im letzten erlaubten Schritt erfüllt war. Die Hilfe von `regime_states()` verspricht nicht mehr „keine Zukunftsinformation“: die gefilterten Werte nutzen nur Daten bis zum Periodenende, die Parameter aber die ganze Schätzhistorie.
- `scenario_entropy_pooling()`: Jede Annahme wird an ihrer eigenen Größe geprüft (Abweichung über 1e-4 mal dem Größeren aus Zielwert und Streuung der Größe unter der Ausgangsverteilung; bisher eine Schwelle nach der größten Annahme, so dass eine unerfüllbare Annahme neben einer Annahme in großen Einheiten, in Dezimalrenditen oder als Wahrscheinlichkeit unter 1e-4 ohne Warnung blieb). Die Warnung nennt die Zahl der verfehlten Bedingungen; eine zweite Warnung kommt, wenn die Lösung fast alles Gewicht auf ein Szenario legt (`effective_n < 2`). Die Ergebnisse bleiben gleich. Die Hilfe nennt die Genauigkeit der Lösung (etwa 1e-8 bis 4e-8).
- `signal_analysis()`: Bei überlappenden Vorwärtsrenditen (`step < horizon`) rechnen t-Werte, Standardfehler und der Spread-Test mit Hansen-Hodrick-Gewichten (Gewicht 1 bis zur Überlappung, beim Spread mit der Kreuzkovarianz der beiden Bereiche; Rückfall auf Bartlett, wenn eine Varianz nicht positiv ist) statt mit Bartlett-Gewichten, die die Streuung unterschätzten (Fehlalarm in 12 bis 16 statt 5 % der Läufe). Ohne Überlappung bleibt der Welch-Test unverändert. Neue Spalte `se` der Bereiche (Fehlerbalken von `plot()` nach dem gerechneten Verfahren, bisher immer sd/√n) und neues Feld `test`; `print()` nennt den gerechneten Test statt immer „Welch-t“. Fallen Polynomterme wegen linearer Abhängigkeit aus, kommt eine Warnung, und `fit$model$degree` nennt den tatsächlichen Grad.
- Parametersuche: Bei gleichem Plateauwert gilt der Punkt mit dem besseren eigenen Wert als bestes Plateau (auch mit unendlichen Werten; bisher der mit der kleineren Nummer) – in `summary()`/`print()`, `param_bootstrap(by = "plateau")` und `overfit_walk_forward(select = "plateau")`. Ganzzahlige Dimensionen (`param_range(integer = TRUE)`) werden bei Zufallssuche und LHS gleichmäßig gezogen: jede ganze Zahl von `round(lower)` bis `round(upper)` gleich oft (mit `log = TRUE` log-gleichverteilt über volle Zellen); bisher kamen die Randwerte nur halb so oft vor, und ein LHS mit n Punkten über n Werte traf nicht jeden Wert. Bei gleichem Startwert entstehen daher andere Versuchspläne. `param_plateau()` behandelt `sd`, `lpm` und `taxes` als „kleiner ist besser“ (ungünstigster Wert der Nachbarschaft ist das Maximum) wie `summary()` einer Studie. Neues Argument `weighted` (Standard aus): gewichtetes Plateau, das Punkte mit weniger Nachbarn (am Rand) zum Gesamtmittel zieht, so dass Randpunkte unter Rauschen nicht öfter bestes Plateau werden; die Hilfe erklärt das Randverhalten. Bei Zufallssuche und LHS rechnet `param_plateau()` die Abstände je Punkt ohne die volle Abstandsmatrix (Speicher proportional zur Punktzahl statt zu ihrem Quadrat, dieselben Nachbarn). In Python ist `n` von `param_range(..., step = ...)` bei ungültigem `n` jetzt NA (`pd.NA`) wie in R und Julia (bisher `None`).
- `indicator_persistence(method = "hurst")`: Die Hilfe nennt die Streuung des Schätzers mit den Standards (etwa 0,09 bei unabhängigen Renditen, ein leichter Trend nicht unterscheidbar) und mit längeren Fenstern; die Standards bleiben.

### 1.7.0 – Abhängigkeit: Randabhängigkeit mit dem richtigen Teiler, p-Werte des Regimevergleichs, DCC mit Startraster und Test, Copula-Randhinweise, Intervalle für CoVaR

- `tail_dependence()` (und die Tail-Kennzahlen in `dependence_analysis()` und `dependence_validate()`): Der Teiler ist die Zahl der Ränge im Rand, k = floor(q (n + 1)), statt n q. Vollständige Abhängigkeit (y = x) ergibt jetzt genau 1 (bisher je nach n und q 0,68 bis 1,017), und Werte aus verschieden langen Reihen oder Regimen sind vergleichbar. Liegt kein Rang im Rand (q (n + 1) < 1), sind `lower` und `upper` `NA` (bisher 0). Die Werte ändern sich um den Faktor n q / k.
- `dependence_analysis()` mit `conditions` und Bootstrap: Der p-Wert des Regimevergleichs ist p = min(1, 2 (m + 1) / (n_boot + 1)) mit dem üblichen Zuschlag 1 (nie mehr genau 0; kleinster Wert 0,004 bei B = 499). Die neue Spalte `n_boot` in `differences` nennt die gültigen Wiederholungen (eine Ziehung zählt nicht, wenn ein Regime darin weniger als 10 Perioden hat). Sind weniger als die Hälfte gültig oder fehlt der Schätzwert, sind Intervall und p-Wert `NA`, im ersten Fall mit Warnung (bisher wurde trotzdem ein Ergebnis gedruckt). Die Hilfe nennt das Intervall eine Näherung.
- `dependence_dcc()`: Nach der Schätzung vom bisherigen Start wird die Likelihood auf einem kleinen Raster (a, b) ausgewertet; ist ein Rasterpunkt besser, folgt eine zweite Schätzung von dort, das bessere Ergebnis zählt. Die Ergebnisse ändern sich nur in diesen Fällen. Neue Felder `loglik_const` (Likelihood bei konstanter Korrelation), `lr_stat` und `p_value` (Likelihood-Quotienten-Test gegen konstante Korrelation, Näherung mit chi² und 2 Freiheitsgraden); `dependence_analysis()` druckt den Test unter der DCC-Zeile. Die Hilfe erklärt, dass b bei a nahe 0 nicht bestimmt ist.
- `tail_covar()`: Neue Argumente `B` (Standard 0), `block` und `seed`. Mit `B > 0` zeigt die Zusammenfassung Standardfehler und 90-%-Intervalle von `beta` und `delta_covar` aus einem stationären Block-Bootstrap (Spalten `beta_se`, `beta_lower`, `beta_upper`, `delta_covar_se`, `delta_covar_lower`, `delta_covar_upper`, `B_failed`). Ohne `B` bleibt alles wie bisher.
- `copula_fit()` und `copula_vine_fit()`: Der Hinweis „am Rand des Suchbereichs“ kommt jetzt auch für den zweiten Parameter (Freiheitsgrade der t-Copula an der Untergrenze 2, ψ der Tawn-Copula an 0,05). Die Hilfe nennt die Suchbereiche aller Parameter und erklärt die Auswahl nach AIC ohne Unabhängigkeitstest (wie in rvinecopulib und VineCopula; der Standard bleibt). In `copula_vine_fit()` gelten Log-Likelihood, AIC und BIC einer t-Kante mit gefundenem ν > 500 jetzt für die gezeigten Parameter (ρ, 500) wie in `copula_fit()` (bisher für ν = ∞, um 0,006 bis 0,07 höher); in seltenen Fällen ändert sich dadurch die gewählte Familie.
- `scenario_copula()` mit mehreren Stress-Anlagen: Sind die Bänder gemeinsam kaum erfüllbar, bricht die Ziehung ab, sobald die bisherige Trefferquote auch mit einem Zuschlag von rund fünf Standardabweichungen keine `n` Treffer bis zur Obergrenze von 5e7 Ziehungen erwarten lässt (bisher nach allen 5e7 Ziehungen, rund eine Minute). Erfüllbare Bänder bleiben gleich; die Fehlermeldung nennt die bis dahin gezogenen Zeilen.

### 1.7.0 – Entnahme und Planung: Basiszins vom Jahresanfang, hebeler am Ende, nominale Beträge, späte Entnahmen in der Zielplanung, Knock-out im Hebelvergleich

- `withdrawal_simulation()` mit Steuer: Die Vorabpauschale nimmt den Basiszins der ersten Periode des Planjahres (wie `simulation()` und § 18 Abs. 4 InvStG: Wert vom Jahresanfang; bisher der letzten Periode). Anders nur bei Basiszins-Reihen, die sich innerhalb eines Jahres ändern; feste Werte und Jahreswerte bleiben gleich.
- Entnahmeregel `hebeler`: Im letzten Planjahr entnimmt sie höchstens das Depot zu Jahresbeginn; die Glättung ließ die Entnahme dort bisher oft darüber steigen, und der Pfad galt kurz vor dem Ende als gescheitert. Die Erfolgsquoten von `hebeler` steigen deutlich; andere Regeln bleiben gleich.
- `withdrawal_simulation()`: `ce_spending` ist für gescheiterte Pfade `NA` mit Hinweis (bisher eine Zahl, die nur an der Untergrenze 1e-9 × `start_value` für Jahre ohne Konsum hing); die übrigen Pfade bleiben gleich. Die Hilfe nennt dazu, dass `terminal_real` mit Steuern das Depot vor der Steuer auf stille Reserven ist, dass `timing = "end"` den zu Periodenbeginn festgelegten Betrag zahlt und `sale_cost` auch ohne Steuer wirkt.
- `withdrawal_simulation()` ohne Inflation (`inflation = 0`, der Standard): Ein Hinweis sagt, dass alle Beträge nominal sind; Ausgabe und Grafik heißen „nominal (inflation = 0)“ statt „real, in Startkaufkraft“, das Ergebnis trägt `nominal`. Die Zahlen bleiben gleich.
- Ausgabe der Entnahme: Die Zeile „Entnahme Jahr 1“ (immer gleich „Konsum Jahr 1“) entfällt; die Konsumzeilen reichen über Jahr 1, 10, 20, … bis zum letzten Jahr (bisher stets 1, 10, 20, 30); mit `horizon` nennt die Kopfzeile die Laufzeit je Pfad. Ohne Perfect Withdrawal Rate (mit `horizon` bei Quartals- oder Monatsperioden) ist `swr` `NA` ohne Warnung und die Ausgabe sagt „nicht verfügbar“. `summary(probs = )` prüft `probs` in allen Sprachen; Python und Julia benennen Quantile wie R (`q02.5`, auch in den Grafikdaten). In R ersetzen `main`, `xlab` und `ylab` in `plot()` die Standardtitel (bisher ein Fehler). Rundungsreste eines verzehrten Depots (höchstens 1e-12 × `start_value`) stehen als 0 im Endvermögen.
- `withdrawal_max_rate()`: Eine Erfolgsquote, die die Zielquote bis auf die Rundung trifft, gilt als erreicht; lauter gleiche Pfadgewichte ergeben jetzt dieselbe Rate wie keine Gewichte (bisher wichen sie ab, wenn die Zielquote genau auf einen Anteil k/n der Pfade fiel).
- `planning_goal()`: Folgt einer Einzahlung später eine Entnahme (erst sparen, dann entnehmen), reicht das Vermögensraster bis 20 × max(Ziel, Start, Summe der Entnahmen), und über dem Raster gilt der Wert am oberen Rand; bisher galt ein Vermögen über 20 × max(Ziel, Start) als sicherer Erfolg (in Proben 100 % statt 0 bis 43 %). Reine Spar- und reine Entnahmepläne bleiben gleich. Ausgabe und Hilfe nennen `probability_se` „Simulationsfehler“; mit weniger als 100 Szenariozeilen warnt die Funktion, dass die Unsicherheit aus den Daten viel größer ist.
- `sensitivity_leverage()`: Ein Hebel mit Totalverlust (Knock-out) steht in der neuen Spalte `knockout`, hat `cagr` −1 (bisher etwa −99,85 % aus dem Rest 1e-8), gibt eine Warnung und kann nicht der optimale Hebel sein. Liegt der Sharpe-optimale Hebel am Rand des Rasters, kommt ein Hinweis; die Hilfe erklärt, warum das bei täglich zurückgesetztem Hebel der Regelfall ist.
- `planning_lumpsum_vs_dca()` mit `liquidate = TRUE` und Kosten (Näherung): Der Sparplan-Lauf liquidiert nicht mehr schon am Ende der Einstiegsphase; die Kosten der Liquidation zählen für das DCA-Depot nur noch einmal.
- `wrapper_config()`: Die Hilfe nennt die Herkunft der Standardkosten (Gebühren eines wikifolio-Zertifikats: 0,95 % p. a., Performancegebühr am unteren Ende der dort üblichen 5 bis 30 %) und rät, für Fonds ohne Performancegebühr `performance_fee = 0` zu setzen. Keine Änderung der Zahlen.

### 1.7.0 – Sharpe-Tests in entarteten Fällen, max_sharpe ohne Überrendite, Hinweis zu lag = 0, Zielvolatilität für das Depot, Rebalancing-Auslöser

- `sharpe_test()`: Proportionale Reihen (`y = c · x` mit `c > 0`, bis auf die Rundung) gelten wie identische: Differenz 0, `se = 0`, `z = 0`, `p_value = 1` mit einem Hinweis (bisher NaN in R und Julia, in Python ein Abbruch). Die Hilfe erklärt, dass der Standard `method = "hac"` bei unruhigen Renditen zu oft ablehnt (in Proben 10 bis 11,5 % statt 5 %), und empfiehlt dort den Bootstrap; der Standard bleibt.
- `sharpe_deflated()`: Mit nur einer Spalte und mehr als einem Versuch (`n_trials`) rechnet das erwartete Maximum mit dem Ersatzwert 1/(T − 1) je Periode für die Varianz der Sharpe Ratios, mit Warnung (bisher Varianz 0, also `sr0 = 0` und DSR = PSR ohne Meldung). Neues Argument `var_sr` (Varianz der Sharpe Ratios p. a. wie das Feld `var_sr` des Ergebnisses) für einen eigenen Wert.
- Julia: `sharpe_test(Any[1], Any[2])` meldet wie R (Liste) und Python (Objektfeld) „'x' muss ein SimLevResult oder ein data.frame(date, value) sein.“; ein `Vector{Any}` gilt nicht mehr als Renditereihe.
- `portfolio_optimize(method = "max_sharpe")`: Hat kein zulässiges Portfolio eine erwartete Rendite über `risk_free`, kommt mit einer Warnung das Minimum-Varianz-Portfolio (bisher still der beste Punkt einer Suche entlang der Effizienzgrenze, der nicht einmal die beste Sharpe Ratio hatte); rollierende Optimierungen laufen weiter.
- Signalbausteine (`signal_sma()`, `signal_ema()`, `signal_crossover()`, `signal_momentum()`, `signal_drawdown()`, `signal_volatility()`, `signal_threshold()`, `signal_cross()`): `lag = 0` (Standard) gibt einen Hinweis, dass zum Schlusskurs des Signaltags gehandelt wird (im Backtest ein Blick in die Zukunft), und empfiehlt `lag = 1`; die Zahlen bleiben gleich. Hilfe und README erklären den Vorgriff.
- `tactical_target_volatility()`: neues Argument `scope`; `"risky"` (Standard, wie bisher) lässt das Ziel für den Risikoteil gelten, `"portfolio"` für das Depot (Risikoteil je Zeile auf Summe 1, `exposure` = Risikoanteil des Depots). Ein fester Gewichtsvektor mit Anteil der sicheren Anlage gibt im Standard einen Hinweis (mit 40 % Geld erreicht das Depot sonst etwa 6 statt 10 %).
- `tactical_rotation()`: Termine, an denen eine Canary-Anlage keinen Score hat (sie zählt dort als nicht negativ), nennt eine Warnung mit ihrer Zahl und dem ersten Termin; eine Canary-Spalte ganz ohne Kurs ist ein Fehler. `tactical_simulation()`: Die Hilfe nennt, dass Startgewichte unter 1e-9 (auch 0) für den Start auf 1e-9 angehoben werden.
- `rebalance_trigger()`: Bei `"rel_leverage"` und `"vol_band"` löst nach einer Referenz 0 der erste Wert ungleich 0 aus (Wiedereinstieg nach Hebel 0, auch bei einer Reihe, die mit 0 beginnt; bisher ersetzte er die Referenz ohne Auslösen). `type = "combined"` mit `combine = "or"`: nach jedem Auslöser schreiben alle Teil-Auslöser ihre Referenz fort (gemeinsamer gehaltener Stand; bisher eigene Referenzen, zu viele Auslöser). `lev_col` und `vol_col` des äußeren Aufrufs gelten für Teil-Auslöser ohne eigene Angabe.

### 1.7.0 – Reihen ohne Schwankung: eine Regel, eine Prüfung; Signale bei Gleichstand; RSI in flachen Abschnitten

- Eine Reihe ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode: konstanter Kurs, ausgesetzter Kurs, Geldmarkt mit festem Zins, auch eine Reihe mit fester Wachstumsrate) wird überall mit derselben Prüfung im Kern erkannt und mit derselben Meldung samt Funktions- und Spaltennamen gemeldet. Wo ein Verfahren dafür nicht definiert ist, bricht es ab: `tactical_target_volatility()` und `tactical_conditional_volatility()` mit einer Risikoanlage ohne Schwankung (die sichere Anlage darf es sein; bisher „Zu kurze Historie für das Volatilitätsfenster.“ oder still Risikoanteil 0), `portfolio_cpcv()` (bisher Rohfehler zu `na.rm`), `dependence_analysis()` (bisher aus `copula_fit()` ohne Spalte), `tail_covar()` (bisher interner Regressorname), `scenario_copula()` (bisher „eigen: NA/NaN/Inf in der Matrix“), `regime_hmm()` (jetzt auch Geldmarkt mit festem Zins) und `signal_analysis()` mit einer Zielreihe ohne Schwankung (bisher Werte aus Rundungsrauschen bzw. eine irreführende Meldung zu `horizon`).
- `dependence_analysis()`: Fenster der rollierenden Korrelation, in denen eine der Reihen ohne Schwankung ist, ergeben NA statt 0, mit einem Hinweis zur Zahl solcher Fenster.
- `portfolio_optimize()`: `max_sharpe` und `max_diversification` brechen wie `inverse_vol`, `risk_parity` und `hrp` bei einer Anlage ohne Schwankung mit ihrem Namen ab (bisher ein beliebiges Gewicht, z. B. 97,7 % für den Geldmarkt); die übrigen Verfahren rechnen und geben einen Hinweis.
- Alle Sharpe-Funktionen erkennen „ohne Schwankung“ mit derselben Schwelle (Standardabweichung höchstens 1e-10 je Periode): `sharpe_test()`, `sharpe_probabilistic()` und `sharpe_min_track_record()` brechen jetzt auch bei einem Geldmarkt mit festem Zins ab (bisher nur bei Varianz genau 0; z. B. Sharpe Ratio 447,7 und p = 0,046 aus Rundungsrauschen).
- Signale (`signal_sma()`, `signal_ema()`, `signal_crossover()`, `signal_cross()`): Liegen Kurs und Mittel bzw. `x` und `y` relativ höchstens 1e-12 auseinander (Gleichstand, z. B. auf einem konstanten Kurs), gibt es weder ein Kauf- noch ein Verkaufssignal; der Zustand bleibt, auf einer von Beginn an konstanten Reihe also der Startzustand des Bausteins (`simulation()`: ohne Bestand, das Geld wartet auf das Kaufsignal; `signal_state()`: `initial`). Bisher entschied die Rundung: `signal_ema(rep(100, 2000), 200)` gab 1 Kauf- und 2000 Verkaufstage, mit Kurs 1 nur Kauftage, `signal_sma()` kaufte bei Gleichstand immer. Gleichheit mit einer festen Schwelle (`signal_momentum()`, `signal_threshold()`, `signal_drawdown()`, `signal_volatility()`) gilt wie bisher.
- `indicator_rsi()` (Wilder) übernimmt ohne Kursänderung den Vortageswert (mathematisch gleich; bisher Rundungsrauschen); auf einem flachen Abschnitt ist `indicator_stochastic(source = "rsi")` damit 50 wie in der Hilfe (bisher zufällig zwischen 0 und 100) und `indicator_connors_rsi()` stabil. Nach Ehlers (`method = "ehlers"`) gilt ein Stufenabstand im Rundungsrauschen als 0 (Vorwert statt Sprüngen auf 100 und 0); ohne Vorwert (Kurs seit Beginn ohne Bewegung) ist der RSI NA mit einem Hinweis.
- Studien: `param_search()` nennt in einem Hinweis die Punkte ohne Zielgröße (z. B. Sharpe Ratio auf einer Reihe ohne Schwankung, bisher still NA); `bootstrap_study()` nennt die Läufe ohne Sharpe Ratio; `param_bootstrap()` bricht ohne Suchpunkt mit Zielgröße mit dieser Ursache ab (bisher „bootstrap_study: strategies muss eine benannte, nicht leere Liste sein.“ bzw. mit `include` still nur die Zusatzstrategie).
- Die internen `calculate_skewness()` und `calculate_kurtosis()` nehmen die Rauschschwelle der Auswertung von `simulation()` und `result_analysis()`: eine Streuung im Rundungsrauschen ergibt NA statt einer Zahl aus Rauschen.

### 1.7.0 – Ernte nur, wenn sie sich lohnt, im Tages-Batch; Steuer auf Geldzinsen; Vergleich Einmalanlage/Sparplan

- Freibetrag ausschöpfen (`tax_profile(harvest = harvest_rule())`): Geerntet wird nur noch, wenn die Steuerersparnis (Steuersatz mal genutzter Sparer-Pauschbetrag) Spread und Ordergebühren von Verkauf und Rückkauf übersteigt; neu `harvest_rule(cost_check = TRUE)`, mit `FALSE` wie bisher. Beispiel: Zertifikat 10 000 EUR, Gewinn 769 EUR nach Gebühren, Ordergebühr 110 EUR: die Ernte spart 202,83 EUR und kostet 220 EUR, sie entfällt jetzt (bisher Endwert 10 659 statt 10 879 EUR).
- Mit Verlusttopf (`loss_pot = TRUE`) wird nur geerntet, wenn dabei Sparer-Pauschbetrag genutzt wird; den Topf allein zu verbrauchen spart keine Steuer (er verfällt nicht) und kostete bisher Spread und Gebühren.
- Die Ernte rechnet gegen die übrigen Verkäufe des Tages (Tages-Batch): Reicht der freie Pauschbetrag nicht für alle Anlagen, erhält jede den Anteil ihres erntbaren Gewinns (bisher die zuerst genannte Anlage alles). Am Tag der Liquidation wird mit Kostenprüfung nicht geerntet.
- Hat eine Anlage zwischen Erntetermin und 30.12. keinen Handelstag (z. B. `harvest_rule(day = "12-28")` und Börse bis Jahresende geschlossen), erntet sie an ihrem letzten Handelstag vor dem Termin; ein Hinweis nennt die Zahl solcher Tage. Bisher entfiel die Ernte des Jahres still. `harvest_days` nennt auch diese Tage.
- Zinsen aus `simulation(cash_rate = …)` sind mit `tax = tax_profile()` Kapitalertrag (§ 20 Abs. 1 Nr. 7 EStG): je Jahr zum 31.12. und am Ende des Laufs im Tages-Batch abgerechnet, mit Verlusttopf und Sparer-Pauschbetrag; jede Anlage zahlt die Steuer auf die Zinsen ihres Geldes. Negative Zinsen mindern den Kapitalertrag nicht. Ohne Steuer oder mit `cash_rate = 0` unverändert.
- `planning_lumpsum_vs_dca()`: Jeder Monatserste des Kalenders ist ein Starttermin; beide Läufe beginnen am ersten Handelstag ab dem Ersten (bisher nur Monatserste, die eine Datenzeile sind: auf Börsentagsdaten nie im Januar oder Mai, mit Zeilen ohne Kurs am Ersten ein Abbruch). Mit `sim_args = list(liquidate = TRUE)` ohne Steuern, Ordergebühr und Spread wird das DCA-Depot exakt fortgeschrieben (bisher die Näherung, Abweichung bis 0,9 %). Neu `cash_rate = 0`: Zins auf den noch nicht gezahlten Betrag des Sparplans, mit der letzten Rate angelegt.

### 1.7.0 – Termine je Anlage an ihrem eigenen Handelstag, Geldzins

- Handelt eine Anlage an einem Tag nicht, an dem andere Anlagen handeln (kein Kurs: `NA` in ihrer Spalte oder aufgefüllt laut Attribut `filled` ihrer Spalte, z. B. verschiedene Börsenkalender), kauft und verkauft `simulation()` sie dort nicht mehr zum fortgeschriebenen Kurs, sondern an ihrem nächsten eigenen Handelstag; ihr Anteil wartet bis dahin als Geld. Das gilt für die Sparrate (mit der Sparplangebühr), Signale, das Rebalancing (auch zum Ereignis und beim Start einer Anlage) und die Ernte des Sparer-Pauschbetrags (im selben Jahr vor dem 31.12.). Beim Rebalancing verkauft eine solche Anlage das am Termin geplante Verkaufsziel an ihrem nächsten Handelstag; die Käufer erhalten bis dahin den Erlös der übrigen anteilig. Ein Hinweis nennt die Zahl der Tage mit solchen Terminen. Beispiel: Fällt die Sparrate auf einen Tag, an dem nur eine Börse offen ist, kaufte der Sparplan die andere Anlage bisher zum letzten Kurs, jetzt am nächsten Tag zum ersten echten Kurs. Es ändern sich nur Läufe mit verschiedenen Handelstagen je Anlage; Steuerzahlungen, Depotgebühr, Splits und die Liquidation bleiben am Termin.
- Neu `simulation(cash_rate = 0)` (auch in `sim_args` der Studien): Zins auf Geld im Depot in Prozent p. a., je Kalendertag mit dem Faktor (1 + `cash_rate`/100)^(1/365,25), z. B. für Geld einer Signalstrategie ohne Position oder Geld, das auf den Handelstag seiner Anlage wartet. Mit Steuer ist er Kapitalertrag (siehe oben). Standard 0: unverändert kein Zins.
- Hilfe von `sensitivity_rebalancing()`: Termine an Tagen ohne Handel entfallen nicht, sie gelten wie in `simulation()` am nächsten Handelstag.

### 1.7.0 – Rebalancing mit Steuer genau, Verkäufe am selben Tag gemeinsam besteuert, Doppelsignale, Drawdown-Grundlage

- Rebalancing mit Steuer trifft die Zielgewichte genau: Nach dem Rebalancing hat jede Anlage ihr Zielgewicht am Depotwert nach der Steuer dieser Umschichtung (Fixpunkt, iterativ bestimmt). Bisher verkaufte jede Anlage so viel, dass ihr Erlös nach Steuer dem Umschichtungsbetrag entsprach; die Steuer trug allein die verkaufte Anlage, das Zielgewicht wurde meist um wenige Hundertstel, nach starken Gewinnen um bis zu rund einen Prozentpunkt verfehlt. Alle Läufe mit Steuer und Rebalancing (auch dem erzwungenen Rebalancing beim Start einer späten Anlage) ändern sich leicht; ohne Steuer bitgleich. Liegt die Abweichung an einem Termin knapp am Band, kann dadurch eine Umschichtung hinzukommen oder entfallen und die Steuer deutlich anders ausfallen (Beispiel 60/40 im README: 2.000 statt bisher 3.111 EUR).
- Verkäufe am selben Tag im Fonds- und Kapitalertrags-Regime werden als Tages-Batch besteuert: Gewinne und Verluste der Verkäufe eines Tages werden saldiert, dann gelten Verlusttopf, Sparer-Pauschbetrag und Steuer einmal für den Tag; die Steuer tragen die Verkäufe mit Gewinn anteilig. Steuer und Endwert hängen nicht mehr von der Reihenfolge der Anlagen in `strategy` ab (bisher gingen Pauschbetrag und Verlusttopf an die zuerst verkaufte Anlage). Müssen mehrere Anlagen am selben Tag für eine Steuerzahlung verkaufen (Vorabpauschale, § 23-Steuer), werden die Zwangsverkäufe gemeinsam bemessen. Mit einem Verkauf am Tag bitgleich; es ändern sich Läufe mit mehreren Verkäufen an einem Tag (z. B. `liquidate = TRUE` mit mehreren Anlagen).
- Steuererstattungen (Verlustverrechnung am Jahresende, Günstigerprüfung) gehen nur an Anlagen, die schon gestartet sind; bisher lag der Anteil noch nicht gestarteter Anlagen bis zu ihrem Start ungenutzt als Geld.
- Sind Kauf- und Verkaufssignal einer Anlage am selben Tag beide wahr, gilt wie bei `signal_state()` keines (der Zustand bleibt), auch am Rebalancing-Tag; ein Hinweis nennt die Zahl solcher Tage und den ersten. Bisher kaufte die Simulation an einem solchen Tag ohne Bestand und verkaufte mit Bestand, an jedem solchen Tag mit Spread und Gebühr.
- Neu `dca_plan(drawdown = c("twr_index", "worth"))`: Grundlage der Drawdowns mit Sparplan (Standard zeitgewichteter Wertindex wie bisher mit Einzahlungen, oder Depotwert mit Einzahlungen; die Rendite zu Calmar, Martin und Serenity folgt: `ttwror` bzw. `cagr`). Ohne Sparplan gilt der Depotwert. Die Grundlage hängt damit von der Einstellung ab, nicht mehr vom ersten Zufluss in den Daten: Bisher änderten sich die Drawdowns der Tage vor der ersten Rate, wenn spätere Daten hinzukamen, und Sparpläne ohne Zufluss nach dem ersten Tag rechneten auf dem Depotwert (dort jetzt Unterschiede in den letzten Stellen).
- Hinweis, wenn `tax_profile()` ohne `base_rate` einen Investmentfonds besteuert: Ohne Basiszins fehlt die Vorabpauschale, bis zum Verkauf erscheinen Depotwert zu hoch und Steuern zu niedrig.
- Setzt eine Studie (`sim_args`, Raster, Suchraum) die Kirchensteuer über den Pfad `tax.church_tax` auf ein Steuerprofil mit eigenem `rate`, gilt jetzt derselbe Fehler wie beim direkten Aufruf; bisher wurde der eigene Satz still durch den Satz nach § 32d Abs. 1 EStG ersetzt.

### 1.7.0 – Rückrechnung auf Handelstagen, hybrides Ziel, Reststreuung; Löser, Regression, Kerndichte, Stichprobe

- `backcast_fit()` und `backcast()` rechnen nur auf den Handelszeilen, an denen der Index oder das Produkt handelt (Attribut `filled` der Spalte, sonst Regel `auto` der Indikatoren; Zeilen ohne Kurs zählen nicht). Fortgeschriebene Kurse zählen nicht mehr als Beobachtung, Kosten, Zins und drag laufen über die Kalendertage seit der letzten Handelszeile, `lag` und `rate_lag` zählen Handelszeilen. Handelstagstabelle, Kalendertabelle mit oder ohne `filled` und Rohtabelle geben jetzt dieselben Parameter und Werte (bisher wich z. B. drag mit `objective = "return"` auf einer Kalendertabelle mit `filled` um das Doppelte ab). Zeilen ohne Handel tragen im Ergebnis von `backcast()` den Vorwert (Rendite 0, `source = "filled"` nach dem Verkettungstag). Ergebnisse auf Handelstagstabellen ohne Zeilen ohne Kurs bleiben bitgleich.
- `model = "linear"`: Der Achsenabschnitt gilt je Kalendertag (r = a T + b x, bisher je Zeile); alle Ergebnisse dieses Modells ändern sich leicht, `regression$coef[1]` hat die Einheit „je Kalendertag“. Bei beiden Regressionsmodellen gibt es einen Hinweis, wenn das R² der Tagesrenditen unter 0,9 liegt: Die Rückrechnung setzt den bedingten Erwartungswert ein und schwankt um den Faktor sqrt(R²) zu wenig.
- `objective = "hybrid"`: Rendite- und Niveaufehler zählen in Einheiten der Wirkung von drag (Prozent p. a.); `hybrid_weight` wirkt damit wie ein Anteil zwischen den beiden reinen Lösungen. Bisher überwog der Niveaufehler um ein Vielfaches, die Lösung lag mit dem Standard 0,5 fast bei `"level"`. Alle Ergebnisse mit `"hybrid"` ändern sich; `loss_value` hat dort die Einheit Prozent p. a.
- `fit = "spread"` wird auch für 0 < `leverage` < 1 nicht geschätzt (m(L) = 0), mit Warnung; bisher lief die Schätzung an den Rand und galt im Druck als „gefittet“.
- Neu `backcast(residuals = "resample", seed = )`: Zu den Modellrenditen der Rückrechnung kommen zufällig gezogene Residuen des Fits (Produkt- minus Modellrendite im Fit-Fenster); die Schwankung entspricht dann der des Produkts. Ohne Angabe (`"none"`) wie bisher.
- Kein Rückwärtsfüllen mehr bei `ter`, `rate` und `fx` der Rückrechnung, `rate` von `series_leverage()` und `sensitivity_leverage()` sowie `risk_free` von `result_analysis()`: Eine Spalte oder Tabelle, die nach dem ersten Datum beginnt, gilt erst ab dort (Hinweis); davor sind Rückrechnung bzw. Hebelreihe NA, die Hebelreihe startet in der ersten Zeile mit Zins, die Läufe von `sensitivity_leverage()` beginnen dort, und Kennzahlen mit Zins sind für eine früher beginnende Reihe NA. Bisher galt davor still bzw. mit Hinweis der erste Wert. Der Hinweis zu einer später beginnenden Spalte nennt das Datum statt einer Zeilenzahl.
- Gleichungslöser für symmetrisch positiv definite Matrizen (u. a. Optimierung, Szenarien): zusätzlich zur bisherigen Prüfung lehnt er Matrizen mit geschätzter reziproker Kondition (1-Norm) unter 2^-52 als „numerisch singulär“ ab, wie `solve()` in R; bisher wurden Matrizen mit Kondition 3e15 bis 1e16 angenommen (Fehler der Lösung bis 87 %). Übliche Daten bitgleich.
- Regression im Kern: Spalten mit Norm unter etwa 1e-154 geben richtige Koeffizienten (bisher NaN bei vollem Rang). Kerndichte: direkte Summe bis n · ngrid = 1e8 (bisher 1e7, darüber Binning mit Fehlern bis 7,5 % am Rand). Rollierende Volatilität: ein fehlender Wert im Fenster gibt einen fehlenden Wert (bisher 0); die Regimeeinteilung meldet ihn als Fehler (bisher im höchsten Regime).
- Gewichtete Stichprobe ohne Zurücklegen im Kern über einen Fenwick-Baum: je Ziehung O(log n) statt O(n) (n = 100 000, 20 000 Ziehungen: 0,01 s statt 2,3 s). In den Prüffällen bitgleich; selten kann sich eine Ziehung im letzten Bit der Summen unterscheiden.

### 1.7.0 – Eigene Umsetzung aller Elementarfunktionen des Kerns

- Der Kern rechnet auch `log1p`, `expm1`, `pow`, `sin`, `cos`, `tan`, `atan`, `asin`, `tanh`, `log10`, `log2` und `hypot` mit eigenen Umsetzungen in double (Tabellenverfahren nach Tang 1990 und 1992, Bereichsreduktion nach Cody und Waite 1980 und Payne und Hanek 1983, exakte Produkte und Summen nach Dekker 1971; ohne fma und ohne long double) statt mit der C-Bibliothek des Systems. Damit sind alle Elementarfunktionen des Kerns auf jeder Maschine mit IEEE-Arithmetik bitgleich, unabhängig von der C-Bibliothek. Auf festen Mengen von je rund 10^5 Punkten (und den achtfachen Mengen) liegt der größte Fehler unter 0,62 Einheiten der letzten Stelle, 99,86 % bis 100 % der Ergebnisse sind korrekt gerundet (die C-Bibliothek des Systems: bis 2,1 Einheiten bei `tanh`, 1,6 bei `log10`); die Laufzeit liegt zwischen der 0,5- und 1,7-fachen der C-Bibliothek. `pow(x, -1)` ist `1/x`, `pow(x, 2)` ist `x*x` und `pow(x, 0.5)` ist `sqrt(x)`, jeweils korrekt gerundet; damit skaliert das Sicherheitsäquivalent `ce_spending` von `withdrawal_simulation()` bei Risikoaversion 2 genau mit Zweierpotenzen.
- Ergebnisse mit diesen Funktionen ändern sich höchstens in den letzten Stellen; Schätzungen mit Optimierer oder Iteration (Copula-, Vine-, Backcast-Schätzungen, `dependence_analysis()`, `scenario_copula()`, entropy pooling, `portfolio_optimize()` an entarteten Fällen) verschieben sich um Bruchteile ihrer Toleranz, in Einzelfällen ändert sich die Reihenfolge gleichwertiger Copula-Familien (Tawn 1 und Tawn 2, Joe und Joe 180 bei komonotonen Daten) oder die Basis der Eigenvektoren zu mehrfachen Eigenwerten.
- R's Operator `^` wird in den R-Ausdrücken und der Grafik von Python und Julia weiter mit der C-Bibliothek nachgebaut (wie R selbst), die Rechnungen des Kerns mit `^` laufen über die eigene Umsetzung.
- `tests/werkzeuge/numerik/`: `elem_abnahme.py` prüft alle 14 Funktionen (Sollwerte mit 200 Bit aus Rmpfr in `elem_soll/`, je höchstens rund 1 MB; `--gross` mit achtfacher Punktmenge und Sollwerten zur Laufzeit; Monotonie, Sonderwerte nach C99 Anhang F, Gesetze wie `pow(x, -1) = 1/x` und Symmetrien), `pruefsumme.py` vergleicht alle Funktionen zwischen Rechnern.

### 1.7.0 – Eigene Exponential- und Logarithmusfunktion, Elementarfunktionen an einer Stelle

- Der Kern rechnet `exp` und `log` mit einer eigenen Umsetzung in double (tabellengestützt nach Tang 1989 und 1990, ohne fma und ohne long double) statt mit der C-Bibliothek des Systems. Damit sind diese Ergebnisse auf jeder Maschine mit IEEE-Arithmetik bitgleich, unabhängig von der C-Bibliothek (Linux, macOS, Windows; x86-64 und ARM64). Auf einer festen Menge von je gut 10^6 Punkten liegt der größte Fehler unter 0,51 Einheiten der letzten Stelle, 99,97 % (exp) bzw. 99,999 % (log) der Ergebnisse sind korrekt gerundet; die Laufzeit gleicht der der C-Bibliothek. Ergebnisse mit `exp` oder `log` ändern sich höchstens in den letzten Stellen; Schätzungen mit Optimierer oder Iteration (Copula-, MS-GARCH-, HMM-, DCC- und Backcast-Schätzungen, entropy pooling, Portfolio-Grenze) verschieben sich um Bruchteile ihrer Toleranz, in Einzelfällen ändert sich die Reihenfolge gleichwertiger Copula-Familien (Tawn 1 und Tawn 2).
- Alle Elementarfunktionen des Kerns laufen über eine Stelle; die übrigen (`log1p`, `expm1`, `pow`, `sin`, `cos`, `tan`, `atan`, `asin`, `tanh`, `log10`, `log2`, `hypot`) geben dort vorerst an die C-Bibliothek weiter. `lgamma` im Hurst-Exponenten (`indicator_persistence`) und in der t-Verteilung des Sharpe-Abschlags rechnet mit der eigenen Umsetzung des Kerns wie überall sonst. Nachbauten von R-Grundfunktionen, deren Ergebnis R selbst mit der C-Bibliothek rechnet (Ausgabe und Lesen von Zahlen, R-Ausdrücke in Python und Julia), bleiben bei der C-Bibliothek, damit R, Python und Julia gleich bleiben.
- Neue Prüfwerkzeuge in `tests/werkzeuge/numerik/`: `elem.py --check` (keine Elementarfunktion außerhalb der einen Stelle), `elem_abnahme.py` (Genauigkeit gegen Sollwerte mit 200 Bit aus Rmpfr, `elem_soll/`), `pruefsumme.py` (Prüfsummen der Ergebnisbits je Maschine zum Vergleich zwischen Rechnern).

### 1.7.0 – Bootstrap-Modelle: MS-GARCH, GARCH-Rückfall, reset, Kopplung, evt, Standardverfahren, Studien

- `bootstrap(method = "ms_garch")`, `"ms_ar_garch_m"` und `"tvtp_ms_garch"` simulieren das geschätzte Modell (Haas, Mittnik, Paolella 2004): alle Varianzpfade der Regime laufen parallel mit demselben Schock, die Pfade starten im stationären Zustand, und die Langfrist-Varianz je Regime folgt aus der stationären Verteilung der Regimekette (bisher ein einziger Varianzpfad mit Glättung beim Regimewechsel und die Formel mit einem Regime; in Proben bis 271 % zu unruhig). Alle Pfade dieser Verfahren ändern sich; frühere Ergebnisse sind nicht vergleichbar. Die Hilfe beschreibt Gleichungen und das zweistufige Vorgehen.
- GARCH-Schätzung (`method = "garch"`, `"gjr_garch"`, gekoppelte Reihen aller Modellverfahren, `dependence_dcc()`): Landet sie am Rand (omega = 0 oder keine Reaktion auf Schocks), rechnet SimLev mit konstanter Schwankung (Stichprobenvarianz) und gibt einen Hinweis. Bisher brach der Bootstrap dann mit „omega muss > 0 sein“ ab oder eine gekoppelte Reihe hatte keine eigene Streuung; auf einer konstanten Reihe kam der Rohfehler „argument is of length zero“. Übliche Schätzungen bleiben bitgleich.
- `method = "gjr_garch"`: Persistenz, Startvarianz und Warnschwelle rechnen mit dem Anteil der Verlusttage an den gezogenen Residuen (kappa = mean(z^2 1(z < 0))) statt 1/2; bei schiefen Renditen starteten die Pfade bisher zu ruhig. Die Schätzung selbst bleibt.
- Die Warnung bei sehr hoher GARCH-Persistenz nennt die Folge für lange Pfade (deutlich unruhiger als die Historie). Neuer Eintrag `params$garch_drift` für garch und gjr_garch: `"model"` (Standard, wie bisher der Modellwert) oder `"sample"` (Stichprobenmittel); keine Zahl ändert sich ohne Angabe.
- `method = "reset"` spiegelt um das Spaltenmittel (Bruttorendite v wird 2 mu - v statt 2 - v): die Pfade behalten die mittlere Rendite der Daten (bisher gingen etwa 9 % p. a. auf rund -1 % zurück). Eine Bruttorendite ab 2 oder ein Spiegelbild <= 0 ist ein Fehler mit Zeile und Spalte (bisher still verworfene Pfade). Bekannte Einschränkung: Die Pfade treffen die mittlere Rendite der Daten nicht ohne Verzerrung; die Abweichung der Drift hängt am Anfang der Daten (in Messungen je Datensatz bis etwa 8 Standardfehler der Pfadmittel).
- `bootstrap_config(cross = )` hat den Standard `"joint"` (bisher `"ratio"`): eigenständige Anlagen behalten Schwankung und Zusammenhang; `"ratio"` bleibt für abgeleitete Reihen (derselbe Index in anderer Währung). `cross` gilt jetzt auch für `method = "evt"`, und mit mehreren Indizes ist dort der historische Randtag der Tag mit der Überschreitung, die der gezogenen am nächsten liegt (bisher zufällig). Ergebnisse mit mehreren Indizes ändern sich bei garch, gjr_garch, den MS-GARCH-Verfahren und evt.
- `method = "evt"`: Mit weniger als 5 Werten jenseits der Schwelle (z. B. 60 Monatsrenditen bei `tail_prob = 0.05`) bricht SimLev mit einem Rat ab (größeres `tail_prob` oder `method = "raw"`); bisher sehr breite Ersatzränder mit einer technischen Warnung. Sind alle Werte jenseits der Schwelle gleich, bricht die Schätzung des Rands mit „nicht bestimmbar“ ab (bisher still eine Grenzlösung). Die Hilfe nennt die Stufen 30/20/5.
- `bootstrap()` ohne `method` zieht Blöcke (`"stationary"`, Blocklänge automatisch) wie `bootstrap_study()`; bisher einzelne Tage (`"raw"`), sodass ruhige und unruhige Phasen verloren gingen. Ergebnisse aller Aufrufe ohne `method` ändern sich. Die Hilfe beschreibt `"tails"` (in der Verteilung wie `"raw"`) und die ESS-Gewichte genauer. `dependence_validate(max_paths = )` wählt die Pfade gleichmäßig über alle Pfade (bisher die ersten, bei ESS nur kurze Blöcke).
- `summary()` einer Studie: sd, lpm und taxes gelten als „kleiner ist besser“ (bisher größer); Kennzahlen ohne feste Richtung (z. B. skewness, eigene Kennzahlen) zeigen neutral den Anteil mit größerem Wert (Spalte `direction`, Stern im Druck). `bootstrap_probability()` und der gepaarte Vergleich geben zusätzlich das Wilson-Intervall 95 % aus (`lower`/`upper` bzw. `p_lower`/`p_upper`), auch bei 0 % oder 100 %. Zwischendateien von `chunk_dir` tragen die Kenndaten des Laufs; Dateien eines Laufs mit anderen Einstellungen und ältere Dateien ohne Kenndaten brechen mit einer Meldung ab (bisher still eingelesen).

### 1.7.0 – Taktik auf Handelstagen, Episoden, Länderziel, Anleihe, Prüfbericht

- Taktik auf Handelstagen in jeder Tabellenform: `tactical_simulation()` zählt `lag` in Handelstagen (eine Zeile zählt, wenn mindestens eine Anlage der Gewichte handelt, wie in `simulation()`; bisher nur mit Attribut `filled`, sonst Zeilen, also in Kalendertabellen auch Samstag und Sonntag). Zielgewichte gelten ab einem Handelstag, Pflegetermine liegen am letzten Handelstag der Periode, Sparplantage am nächsten Handelstag. Beispiel: ein Wechsel am Freitag mit `lag = 2` gilt am Dienstag (bisher Sonntag, gehandelt am Montag). `tactical_rotation()`, `tactical_target_volatility()`, `tactical_conditional_volatility()` und `tactical_glidepath()` legen ihre Termine auf den letzten Handelstag der Periode (bisher die letzte Zeile, oft ein Wochenende; bei der Rotation mit anderem Rückblick). Kalendertabelle, Tabelle mit NA am Wochenende und Handelstagstabelle ergeben dasselbe Ergebnis. Beginnt `data` vor dem ersten Datum der Gewichte, warnt `tactical_simulation()` (dort gilt wie bisher das erste Zielgewicht).
- `tactical_rules()`: Eine Sammelfunktion im Regeltext (z. B. `mean(A)`) ist ein Wert für alle Zeilen, auch wenn ihre Spalte genau einen Handelstag hat (bisher galt sie dann erst ab diesem Tag, davor NA).
- `signal_volatility()`: Fehlende Renditen (Kurs fehlt oder ist nicht endlich) ergeben kein Signal, mit Warnung, die sie zählt (bisher zählte ein fehlender Kurs als Rendite 0).
- Signalspalten mit Rolle `"ereignis"` (`series_roles()`): Ein Signal an einem Tag ohne Handel gilt am nächsten Handelstag (ohne diese Rolle wirkt es an einem solchen Tag nicht).
- Tabellen aus `regime_subset()`: Bei Kurs-Eingabe entfallen Renditen über eine Nahtstelle zwischen zwei Episoden, mit Hinweis (`bootstrap()` mit `input = "prices"`, `dependence_analysis()`, Szenarien, Portfolio-Optimierung, `portfolio_returns()`, `bootstrap_pooled()`; bisher eine Rendite aus zwei weit auseinanderliegenden Kursen).
- `bootstrap_pooled(target = )`: Die Verschiebung auf die Zielrendite nutzt die Ziehungsgewichte der Länder (Mittel je Land, gewichtet mit `country_weights`), damit die gezogenen Pfade das Ziel im Mittel treffen (bisher das Mittel aller Zeilen; bei ungleich langen Historien verfehlt). Ohne `target` unverändert.
- `index_bond()`: Der Kupon wächst geometrisch; bei konstanter Rendite wächst der Index mit genau dieser Rendite p. a., unabhängig von der Zeilendichte (bisher linear je Zeile, bei Tageszeilen und 5 % rund 5,127 % p. a.). Duration und Konvexität unverändert.
- `series_check()`: Kalenderlücken nennen die Tage in `info` (`value` NA; bisher in `value`). Neue Fundart „Wert nicht endlich“ für ±Inf (bisher kein Fund bzw. ein Scheinsprung von −100 % am Folgetag, −Inf als „Wert <= 0“); Sprünge nur zwischen endlichen Werten. `summary$start` und `summary$end` sind immer Datumswerte (bisher Tageszahlen, wenn die erste Spalte keine Werte hatte).
- Kalendertabellen in `simulation()`: Spalten mit Attributen, die beim Auffüllen ohnehin verloren gehen, und Tabellen mit Rollen nehmen den schnellen Weg (bisher langsam über `merge()`; Ergebnis unverändert).

### 1.7.0 – Pfade im Kalender der Daten, Perioden je Jahr, keine Renditen über Lücken

- Bootstrap- und Entnahmepfade ohne `dates` liegen jetzt auf Handelstagen: Eine Pfadzeile ist ein Handelstag im Kalender der Daten (`bootstrap_data()`, `bootstrap_study()`, `withdrawal_paths()`): ab `start` der erste Tag mit dem Wochentag des ersten Datentags, danach die Abstände der Tage in `data$date` der Reihe nach (bei längeren Pfaden wieder von vorn); ohne Datumsspalte Montag bis Freitag; mit Hinweis. Bisher galt jede Pfadzeile als Kalendertag, und Jahresrenditen aus Handelstagsdaten waren rund 40 % zu hoch (mittlere CAGR 12,4 statt 8,7 %). `bootstrap()` merkt sich dafür die Tage der Daten (`calendar`). Hebelprodukte im Bootstrap rechnen Zins, TER und Spread ohne Angabe von `days` über die Kalendertage der gezogenen Zeile (ohne Datum 7/5 Tage je Zeile; bisher 1 Tag je Zeile, ein 2x-Produkt war rund 1,1 Prozentpunkte p. a. zu gut). `index_total_return(yield = , dates = NULL)` zählt eine Zeile als Handelstag (7/5 Kalendertage; bisher kam die Dividendenrendite auf Handelstagen nur zu 72 % an). Liegen Pfadzeilen weiter auseinander als `frequency` bzw. `keep_returns`, brechen `withdrawal_paths()` und `bootstrap_study()` ab (bisher still zusammengelegt). Mit `dates` bleibt alles wie bisher.
- SimLev-eigene Reihen tragen die Handelstage ihrer Quelle: `series_leverage()` rechnet nur an Handelstagen des Index (Tage ohne Handel: Vorwert; Zins und Kosten über die Kalendertage seit dem letzten Handelstag), `sensitivity_leverage()` übergibt diese Handelstage als `filled` an `simulation()`, Pfadtabellen aus `bootstrap_data()` und `bootstrap_study()` gelten Zeile für Zeile als Handelstage. Ein Knock-out ändert damit den Kalender nicht mehr (`avg_drawdown` u. a. wieder mit der Zeit nach dem Knock-out).
- Perioden je Jahr (`ppy`) nach einer Regel aus den Daten: Die Zielvolatilität (`tactical_target_volatility()`, `tactical_conditional_volatility()`) zählt die Handelstage der Risikoanlagen statt der Tage mit Bewegung des gehaltenen Portfolios (bisher verfehlte eine Taktik, die zeitweise ganz in der sicheren Anlage lag, das Ziel, z. B. 14,5 statt 10 %). Benchmark-Kennzahlen in `result_analysis()` (Alpha, Tracking Error, Information Ratio, M², Treynor) annualisieren mit den gemeinsamen Renditen von Reihe und Benchmark (bisher mit `ppy` der Reihe; bei verschiedenen Kalendern bis Faktor 1,4 zu groß). Vektoren ohne Datum und ohne `ppy` nutzen einen gemeinsamen Standard 252 mit Hinweis: `signal_volatility(x)` bisher 365,25, Indikatoren mit `ppy` bisher ein Fehler. Die Hilfe nennt, dass `ppy` aus der ganzen Stichprobe frühere Werte ändert, wenn Daten angehängt werden (dann `ppy` fest angeben).
- Lückenregel: keine Rendite über eine Periode ohne eigenen Kurs, nie rückwärts füllen. Periodenrenditen in `dependence_analysis()`, `tail_regression()`, `tail_covar()`, `regime_hmm()`, den Szenarien, der Portfolio-Optimierung, `portfolio_returns()` und `bootstrap_pooled()` entfallen in und aus Perioden ohne eigenen Kurs (auch nach dem Ende einer Spalte), mit Hinweis je Spalte (bisher eine Nullrendite und danach eine doppelte, bzw. Jahresrenditen von genau 1 nach dem Ende). Angebrochene Randperioden bleiben, mit Hinweis. `result_analysis()`: rollierende Benchmark-Kennzahlen nach dem Ende des Benchmarks NA (bisher eingefroren), Tageskorrelationen nur von echtem zu echtem Tag. `series_align()` füllt je Spalte nur in ihrer Laufzeit, nutzt den letzten Wert vor dem Zeitraum und interpoliert über das Datum (bisher über Zeilen). `series_align_macro(transform = "yoy")` bezieht Tages- und Wochenreihen auf das Datum ein Jahr zuvor (bisher 252 bzw. 52 Zeilen). `series_splice()` wendet die Lückenregel auf alle Quellen an und meldet eine Vorgeschichte, die NA bleibt. `series_convert_currency()`, `index_bond()`, `index_money_market()` und `index_currency_hedged()` setzen vor dem ersten Datum einer Kurs- oder Zinstabelle (und vor dem ersten Wert einer Spalte) keinen Wert mehr ein: Ergebnis dort NA, die Indexreihen beginnen mit der ersten vollständigen Zeile, Hinweis statt Warnung. `withdrawal_cohorts()` beginnt mit dem ersten Kurs (bisher Kohorten vor dem ersten Kurs mit erfundenen Renditen).

### 1.7.0 – Stufenreihen in Kalendertagen, Verzug von Makroreihen, Kalendertabellen und Signalspalten in simulation()

- Rolle "stufe" wirkt: Für eine Spalte mit der Rolle "stufe" (`series_roles(d, c(zins = "stufe"))`, z. B. ein Leitzins) zählen Fenster und `lag` in Indikatoren, Signalen und `series_trading_days()` Kalendertage. Der Wert gilt an jedem Kalendertag bis zum nächsten, auch zwischen den Zeilen einer Handelstagstabelle und in Zeilen ohne Wert; gerechnet wird auf allen Kalendertagen, das Ergebnis gilt an den Zeilen. Eine Kalendertabelle und die Tabelle nur der Handelstage geben damit dasselbe Ergebnis. Beispiel: Zins 2 % bis Januar, 3,5 % ab Donnerstag 1. Februar, `signal_threshold(buy = 3, sell = 1.5, lag = 3)` kauft ab Sonntag 4. Februar (Handelstagstabelle: Montag 5. Februar); bisher zählte `lag` Wertänderungen und das Signal kam Monate später. Neues Argument `lag_column` der Signale: `lag` zählt dann die Handelstage einer Anlage (z. B. ein Zinssignal, das drei Handelstage des Aktienindex später wirkt). Ohne Rolle bleibt alles wie bisher. In R trägt eine Tabelle mit Rollen die Klasse `SimLevRoles`; die Rollen bleiben jetzt (wie in pandas) bei einer Spaltenauswahl (`d[, j]`, `d[j]`) und `subset()` erhalten; `merge()` verliert sie in allen Sprachen.
- Makroreihen: `series_align_macro()` lässt einen Wert ohne Angabe von `lag` jetzt erst einen Kalendermonat nach seinem Datum gelten, mit Hinweis (bisher `lag = 0`, ein Blick in die Zukunft: der Januarwert galt ab dem 1. Januar). Neues Argument `release`: Spalte von `macro` mit dem Veröffentlichungsdatum je Wert; dann gilt an jedem Tag der zuletzt veröffentlichte Wert. Aufrufe ohne `lag` ändern ihr Ergebnis; mit `lag = 0` bleibt das bisherige Verhalten.
- Kalendertabellen ohne `filled` in `simulation()`: Ohne (passendes) Attribut `filled` gilt jetzt die Regel der Indikatoren (`trading_days = "auto"`): Hat `data` Sonntagszeilen, ist ein Tag, an dem kein Asset der Strategie einen neuen Kurs hat (Kurs wie am Vortag oder `NA`), kein Handelstag (Wochenende, Feiertag), mit Hinweis auf `series_align()`. Bisher handelte die Simulation dort auch samstags und sonntags, und die Kennzahlen (Schwankung, Sharpe, Drawdowns) enthielten diese Tage. Echte Tage ohne Kursänderung aller Assets zählen dann ebenfalls nicht. Das Hilfebeispiel nutzt jetzt Handelstage; die Hilfe nennt, dass `average_drawdown` und `ulcer_index` nur über Handelstage rechnen.
- Signal- und Ereignisspalten in `simulation()`: `NA` in einer Signalspalte (`signal_buy`, `signal_sell`) oder in `rebalance_plan(event_col)` heißt kein Signal, mit Hinweis auf Spalte, Zahl und erstes Datum (bisher in Kalendertabellen ein Abbruch mit dem rohen Text „missing value where TRUE/FALSE needed“). Spalten mit 0/1 wirken wie `TRUE`/`FALSE`: nie fortgeschrieben, nie rückwärts gefüllt, an aufgefüllten Tagen `FALSE` (bisher wurde ein 0/1-Signal über Lücken fortgeschrieben, am Anfang sogar der erste Wert rückwärts eingesetzt, und ein Ereignis am Freitag galt am Wochenende weiter). Ein Ereignis an einem Tag ohne Handel wird am nächsten Handelstag ausgeführt (bisher am Monatsende am vorigen Handelstag).

### 1.7.0 – Zeilen ohne Kurs sind keine Handelstage, Rolle je Spalte

- Zeilen ohne Kurs: Hat eine Kursspalte einer Tabelle an einem Tag keinen Wert (`NA`, etwa der eigene Feiertag einer Börse in einer Tabelle über mehrere Börsenkalender), ist dieser Tag für die Spalte kein Handelstag: Indikatoren, Signale (`indicator_*`, `signal_*` mit `data`/`columns` bzw. `column`) und `series_trading_days()` rechnen über die Handelstage der Spalte wie bei sauberen Daten, an der Zeile steht der Vorwert, die Korrelation nutzt die gemeinsamen Handelstage. Das gilt für `trading_days = "auto"`, `"filled"` und `"all"`. Ein Hinweis nennt Spalte und Zahl dieser Zeilen nach dem ersten Kurs. Bisher zählte der Tag als Handelstag: Gleitende Fenster wurden um die Lücke herum leer, rekursive Indikatoren (RSI, MACD, EMA) liefen erst nach einem neuen Anlauf weiter. Beispiel: `indicator_ma()` mit `n = 2` auf den Kursen 1, 2, `NA`, 4, 5, 6 gibt NA, 1.5, 1.5, 3, 4.5, 5.5 statt NA, 1.5, NA, NA, 4.5, 5.5. Unverändert: Vektoren (`NA` beendet dort einen Abschnitt), `Inf` in einer Tabelle und Tabellen ohne fehlende Kurse.
- Rolle je Spalte: `series_roles()` liest und setzt die Rolle der Spalten einer Tabelle, `series_align()` hat dafür das Argument `roles`; Rollen sind "kurs" (handelbarer Kurs), "stufe" (Wert, der an jedem Kalendertag gilt, z. B. Leitzins, Preisindex) und "ereignis" (Kauf- oder Verkaufssignal), etwa `series_roles(d, c(zins = "stufe"))`. Die Rolle steht im Attribut `roles` der Tabelle und ändert bisher kein Ergebnis. Ohne Angabe bleibt alles wie bisher; sieht eine Spalte wie eine Stufenreihe aus (Hinweis auf eine ruhige Reihe, mehr als 5 % der Werktage ohne Änderung), nennt der Hinweis jetzt `series_roles()`; für eine Spalte mit Rolle entfällt dieser Hinweis. In R bleibt das Attribut bei einer Zeilenauswahl erhalten und geht bei einer Spaltenauswahl, `subset()` und `merge()` verloren.

### 1.7.0 – Kindprozesse, nutzbare Prozessoren, Abbruch im Kern

- Kindprozesse ziehen ohne Startwert verschiedene Zufallszahlen: Wird der Prozess geteilt (Fork, z. B. `parallel::mclapply()` in R, `multiprocessing` mit der Startart `fork` oder `os.fork()` in Python), erkennt SimLev das Kind an der Prozessnummer und setzt dort vor dem ersten Zug einen eigenen Zufallszustand, wenn der Zustand vom Laden des Pakets oder aus `simlev_seed()` ohne Argument stammt. Bisher zogen alle Kinder dieselben Zahlen. Nach `simlev_seed(s)` im Elternprozess bleiben alle Kinder wie bisher gleich und wiederholbar; die Hilfe zu `simlev_seed()` zeigt den Weg zu verschiedenen und wiederholbaren Kindern (`seed = Basis + i`). Serielle Läufe ändern sich nicht.
- Höchstzahl der Prozessoren für `cores` und die Kern-Threads: unter Linux zählt SimLev nur die dem Prozess erlaubten Prozessoren (Affinität, z. B. `taskset`, Slurm, Docker `--cpuset-cpus`) und höchstens das aufgerundete CPU-Kontingent der cgroup (z. B. Docker `--cpus`). Bisher zählten alle eingeschalteten Prozessoren des Rechners, was in Containern und auf Rechenclustern zu mehr Threads als Kernen führen konnte. Ergebnisse ändern sich nicht (sie hängen nicht von `cores` ab), nur Laufzeit und die Zahl im Hinweis bei zu großem `cores`.
- Ein abgelaufenes Zeitlimit (`setTimeLimit()`) während einer Kernrechnung ist jetzt ein Fehler („reached elapsed time limit“) statt eines Benutzerabbruchs, auch in langen Kernen wie `overfit_pbo()`, `planning_goal()`, `regime_hmm()`, `sharpe_test()` und den Kernen der C-Bibliothek; Strg-C bleibt eine Unterbrechung.
- Keine Zahl ändert sich.

### 1.7.0 – Eigene Meldungen und gesammelte Warnungen der Studien

- Unbekannte Auswahlwerte melden Funktion, Argument und alle erlaubten Werte („asset_config: asset_class muss einer von "etf", "etn", … sein.“) statt des rohen „'arg' should be one of …“, in R, Python und Julia gleich: `asset_config()`, `dca_plan()`, `rebalance_plan()`, `backcast_fit()`, `backcast()`, `index_bond()`, `dependence_analysis()`, `tail_regression()`, `tail_covar()`, `portfolio_optimize()`, `portfolio_frontier()`, `portfolio_rolling()`, `portfolio_risk_contributions()`, `portfolio_cpcv()`, `regime_hmm()`, `regime_states()`, `scenario_entropy_pooling()`, `scenario_copula()`, `copula_vine_fit()`, `signal_crossover()`, `signal_combine()` und die `plot()`-Methoden von `result_analysis()` und `dependence_analysis()`. Gültige Angaben (auch eindeutige Abkürzungen) wirken wie bisher.
- Fehler beim Zerlegen oder Auswerten eines Ausdrucks als Text nennen Funktion, Regelnummer und Ausdruck: „tactical_rules: Regel 2, Ausdruck 'Z > 1': object 'Z' not found“; ebenso `view_prob()` und `regime_subset()` (ohne Regelnummer).
- Rohtexte der Basissprache durch Paketmeldungen ersetzt: `simulation()` meldet einen fehlenden Wert in einer Bedingung der Tagesengine, eine Rebalancing-Prüfung ohne bestimmbare Abweichung, Drawdowns ohne Werte und die Warnungen der Zinsfußsuche (geldgewichtete Rendite, auch in `result_analysis()`) mit eigenen Texten; `result_analysis()` meldet eine geldgewichtete Rendite ohne Zahlungen mit fehlendem Start-, Laufzeit- oder Endwert mit eigener Meldung.
- Studien über `simulation()` (`param_search()`, `sensitivity_grid()`, `sensitivity_rebalancing()`, `sensitivity_leverage()`, `planning_lumpsum_vs_dca()`) verwerfen Warnungen und Hinweise der inneren Läufe nicht mehr: nach der Studie erscheint jeder Text einmal, bei mehreren Läufen mit der Anzahl („… (12-mal)“), und die Warnungen stehen im Attribut `warnings` (Tabelle mit `warning` und `count`; fehlt ohne Warnung). Beispiel: `sim_args = list(risk_free = 0.02)` zeigt jetzt den Hinweis auf die Prozent-Konvention.
- Texte: die Soli-Zeile des `details`-Drucks zeigt „5.5% Soli“ (bisher „5.5%% Soli“); die Meldung zur Summe der Gewichte nennt die Summe mit genug Stellen („1.000002“ statt „1.0000“); ohne Grenzsteuersatz nennen beide Warnungen zu § 23 EStG den verwendeten Satz 42 % und das Argument `tax_profile(income = income_rate(marginal_rate))`; „kein interner Zinsfuß gefunden“ sagt dazu, dass es keinen geben kann oder zwei so dicht beieinander liegen, dass die Suche sie nicht trennt.
- Keine Zahl ändert sich.

### 1.7.0 – Summenregel auch für Gesamtwert, Lose, Periodenrenditen und Taktik-Mischung

- Weitere Summen des Kerns rechnen nach der Summenregel (Neumaier in `double`, Indexreihenfolge; bis 1.6.6 einfache Summen): der Gesamtwert über die Anlagen je Tag in `simulation()` (Anteile), Einstandswert und Vorabpauschale über die Lose (FIFO, Steuer beim Verkauf), der Depotwert als Bemessung der Depotgebühr, die Summe der Log-Renditen je Periode (Wochen- und Monatsrenditen in `overfit_pbo()`, `sharpe_deflated()`, `sharpe_haircut()`), die Langfristkovarianz über die Verzögerungen (Newey-West in `signal_analysis()`) und die gewichtete Mischung in `tactical_blend()`.
- Ergebnisse ändern sich höchstens in den letzten Stellen (bei zwei Summanden nicht); sichtbar nur bei Rundungsresten nahe 0 (Geldbestand nach Umschichtung, Verlusttopf) und bei Kennzahlen mit Mittel nahe 0.
- Prüfnetz: die Kernkarte erkennt die R-Routinen auch hinter der Auslass-Hülle und führt nicht exportierte Python- und Julia-Funktionen (`py_intern`, `jl_intern`); `register/numerik.tsv` hat die Spalte `py_intern`, und `tests/werkzeuge/numerik/tor.py` ordnet damit auch Fälle zu, die interne Funktionen direkt rufen (etwa `simlev._lib.eigen_sym` oder die rollierenden Renditen des Dashboards). Die Eigenschaft zur relativen Eigenwert-Untergrenze zieht Testdaten neu, bis ihre Voraussetzung erfüllt ist.

### 1.7.0 – Fehlende Werte: ein Zustand

- Ein Gleitkommawert ist eine Zahl oder fehlend; SimLev unterscheidet nicht mehr zwischen NA und NaN. Der Kern rechnet nach IEEE (ein fehlender Operand ergibt fehlend); die Hilfen der Regel „NA vor NaN“ (`simlev_add`, `simlev_sub`, `simlev_mul`, `simlev_div`) und des linken NaN-Operanden (`slc_lnan`, `slc_quiet`) entfallen.
- Ergebnisse: R zeigt jeden fehlenden Wert als `NA` (auch dort, wo bis 1.6.6 `NaN` stand); Python liefert `nan` in float64-Feldern, Julia `NaN` in Float64-Feldern (`missing` nur für nicht numerische Werte). Die eigene NA-Konstante mit dem Bitmuster von R entfällt in Python und Julia: `simlev.NA` und `SimLev.NA` sind Namen für `nan`/`NaN`, `isna_strict()` gilt für jeden fehlenden Wert.
- An der Grenze zur Sprache setzt der Kern jedes fehlende double in einem Durchgang auf ein Bitmuster (stilles NaN mit unterem Wort 1954): in R für alle Ergebnisse der C-Routinen, in Python für alle Funktionen der C-Erweiterung.
- Eingaben: R `NA` und `NaN`, Python `nan`, `None`, `pd.NA`, Julia `NaN`, `missing`, `SimLev.NA` gelten gleich als fehlend.
- Drucke schreiben in allen drei Sprachen `NA` für jeden fehlenden Wert (bis 1.6.6 teils `NaN`, etwa in Zusammenfassungen von `bootstrap_study()`, `signal_analysis()`, `overfit_pbo()`, `result_heatmap()`).
- `is.nan()` unterscheidet für Ergebnisse von SimLev nicht mehr zwischen NA und NaN (für jeden fehlenden Wert `FALSE`); fehlende Werte erkennt `is.na()`. Ebenso in den Regeltexten von `tactical_rules()`. `unique`/`match` und Gruppen der Interpolation behandeln fehlende Werte als einen Wert.
- `simulation()`: die Meldung zur zeitgewichteten Rendite kommt, wenn sie fehlt, obwohl alle Wachstumsfaktoren vorliegen (negativer Wertindex); fehlt ein Faktor, bleibt sie still fehlend (bis 1.6.6 über NaN gegen NA).
- Prüfnetz: Vergleiche setzen „beide fehlend“ gleich; der Schalter `SIMLEV_LAX_NA` entfällt. Neue Prüfung `tests/werkzeuge/numerik/fehlwert.py --check` (keine Fehlwert-Hilfe und kein Bitmuster im Inneren des Kerns).

### 1.7.0 – Eine Summenregel, Produkte in double

- Alle Summen, Mittel, Varianzen, Kovarianzen und Kumulationen des Kerns rechnen kompensiert nach Neumaier in `double` (eine Regel, `core/slc_la_internal.h`), in Indexreihenfolge; ist die Summe nicht endlich, gilt die einfache Summe. Bis 1.6.6 rechneten `sum`, `mean`, `var`, `cumsum`, `rowSums`/`colSums`, `cov`/`cor` und mehrere Research-Rechnungen wie R in `long double`, DCC, Bootstrap, Hamilton-Filter und viele weitere Kerne mit einfacher Summe. `long double` bleibt nur beim Lesen und Formatieren von Zahlen (Ergebnisse wie R).
- Mittel mit Korrekturschritt: m0 = Summe / n (bei nicht endlicher Summe Σ(x / n)), dann m0 + Σ(x − m0) / n; konstante Reihen ergeben genau ihren Wert, Mittel aus Werten nahe 1e308 bleiben endlich. Gilt für `mean`, `colMeans`/`rowMeans`, `var`, die Mittel in `cov`/`cor` (auch paarweise), GARCH, MS-GARCH, GPD, Kerndichte und den Wild-Bootstrap; gleitende Mittel, Mittel ganzer Zahlen und die rollierende Volatilität ohne Korrekturschritt.
- Kreuzsummen von `var`, `cov` und `cor` skalieren sehr kleine und sehr große Abweichungen mit Zweierpotenzen (genau), damit Produkte nicht vorzeitig unter- oder überlaufen.
- `prod`, `cumprod` und laufende Produkte in `double` in fester Reihenfolge (bis 1.6.6 `long double`).
- Ergebnisse ändern sich meist nur in den letzten Stellen; sichtbar bei Auslöschung und bei Schätzungen mit Optimierer (Konvergenzpunkt innerhalb der Abbruchtoleranz).
- Relative Nullschwellen statt Prüfung auf genau 0: Gesamtrisiko in `portfolio_risk_contributions()`, `portfolio_optimize()` und Risikoübersichten (|Risiko| <= 1e-12 × Summe der Beträge der Summanden; bei kollinearen Anlagen weiter der Fehler „Gesamtrisiko … ist 0“ statt Anteilen um 1e15) und Pivot der Momentmatrix beim Prewhitening von `sharpe_test()` (singuläre Matrix: Fehler statt Ergebnis aus Rundungsresten).
- Quantilsregression und Randregression (`tail_regression()`, `tail_covar()`): bei gleichen Residuen wählt die Startecke die frühere Beobachtung (stabile Sortierung; bis 1.6.6 nicht festgelegt).
- Neue Prüfung `tests/werkzeuge/numerik/summen.py --check`: keine Summe außerhalb der Summenregel; geführte Ausnahmen (Gradienten, Hesse-Matrizen, Lesen und Formatieren von Zahlen) in `register/ausnahmen.tsv`.

### 1.7.0 – Prüffälle vor dem Kernumzug, R-Bausteine

- Die Grundfunktionen mit R-Regeln für Sortieren und Rang, Quantile, `findInterval`, `.bincode`, `seq_len` und Median (`core/slc_rbase_sort.cpp`, `core/slc_rbase_vec.cpp`) werden jetzt auch im R-Paket übersetzt, damit Kerne, die R, Python und Julia gemeinsam rufen, sie nutzen können. R ruft sie noch nicht; Ergebnisse unverändert.
- Prüfkatalog (`tests/`): 53 neue Tests mit 209 Teilen bzw. Zeilen zu Grenzfällen von Kalender- und Signalhilfen, Datenaufbereitung, Indexreihen, Taktik, Planung, Szenarien, Entnahme, Tarif, Tests und Sharpe-Korrekturen, Abhängigkeit, Regimen, Optimierung, Bootstrap-Hilfen, Rückrechnung und Auswertung, erzeugt mit dem Stand 1.6.6 als Nachweis für den Umzug dieser Rechnungen in den gemeinsamen Kern; R, Python und Julia rechnen sie gleich. Ergebnisse unverändert.

### 1.7.0 – Kalenderbausteine im gemeinsamen Kern

- Periodenenden je Woche, Monat, Quartal und Jahr, Monatsaddition mit Begrenzung auf das Monatsende, Jahrestage ab einem Startdatum, Stufenwerte zum Stichtag, Halten von Entscheidungszeilen, Abgleich von Tagen und das Füllen fehlender Werte (LOCF, linear, Stineman) rechnet jetzt ein gemeinsamer Kern (`core/slc_kal.cpp`) für R, Python und Julia (bis 1.6.6 je Sprache eine eigene Fassung). Betroffen sind unter anderem `tactical_*()`, `momentum_score()`, `withdrawal_*()`, `series_align()`, `series_align_macro()`, `backcast()`, `sharpe_test()`, `result_analysis()` und `portfolio_rolling()`. Ergebnisse und Meldungen bleiben gleich, mit drei Ausnahmen, an denen R jetzt wie Python und Julia rechnet:
  - Periodenenden einer leeren Datumsreihe sind leer (bis 1.6.6 die Zeile 1).
  - Monatsaddition mit einem fehlenden Datum oder Monatsabstand an erster Stelle liefert dort NA (bis 1.6.6 der Fehler „character string is not in a standard unambiguous format“); Ergebnisse vor dem Jahr 0 oder nach dem Jahr 9999 werden berechnet (bis 1.6.6 NA bzw. derselbe Fehler).
  - `momentum_score()` rechnet für alle Daten im Kern (bis 1.6.6 außerhalb der Jahre 1000 bis 9000 eine eigene Rechnung, die jenseits des Jahres 9999 NA bzw. einen Fehler lieferte).
- Neu im Kern, noch ohne Wirkung: Füllen einer Spalte je Rolle (Kurs, Stufe, Ereignis), Perioden je Jahr, Zeitfenster in Zeilen oder Kalendertagen und Tage der Pfade, als je eine Stelle für spätere Korrekturen.
- Schneller, vor allem in R: Monatsaddition für 100 000 Tage 751 ms → 5 ms, Monatsenden für 20 000 Tage 3,0 ms → 0,3 ms, Füllen von 1 Mio. Werten mit LOCF 23 ms → 9 ms; `tactical_rotation()` auf 20 000 Tagen 36 ms → 34 ms.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/kal_fuzz.R` (Kalender-, Füll- und Haltebausteine gegen den Stand 1.6.6).

### 1.7.0 – Handelstage an einer Stelle im Kern

- Was ein Handelstag ist, entscheidet jetzt an einer Stelle der gemeinsame Kern der Indikatoren (`trading_mask` in `core/indicator_core_impl.h`), auch für die Zusatzregeln, die bis 1.6.6 daneben in R, Python und Julia standen: gemeinsame Handelstage mit Kurs mehrerer Anlagen (Funktionen mit `frequency = "day"`, u. a. `dependence_analysis()`, `portfolio_optimize()`, `portfolio_rolling()`, Regime- und Szenariofunktionen, und Regeltexte in `tactical_rules()`), Handelstage mit Kurs in `momentum_score(unit = "days")` und `signal_analysis()`, Handelstage mit positivem Kurs für `tactical_rotation(weighting = "inverse_vol")` und die Zeilen ohne aufgefüllte Anlage für `tactical_simulation(lag = )`. Die Ausführungszeile nach `lag` Handelstagen rechnet `core/slc_kal.cpp` (`sl_kal_termin`). Ergebnisse und Meldungen unverändert.
- Neu im Kern, noch ohne Wirkung: Ausführungszeilen je Anlage (für Termine an Tagen, an denen eine Anlage nicht handelt) und die Handelstage mehrerer Spalten mit wählbarer Erkennung, als je eine Stelle für spätere Korrekturen.
- Schneller: gemeinsame Handelstage dreier Anlagen auf 20 000 Kalendertagen in R 0,88 ms → 0,47 ms (Julia 10,9 ms → 1,2 ms); die übrigen Funktionen gleich schnell.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/handel_fuzz.R` (Handelstag-Regeln gegen den Stand 1.6.6).

### 1.7.0 – Signale im gemeinsamen Kern

- Kauf- und Verkaufsbedingungen der Signal-Bausteine (`signal_sma()`, `signal_ema()`, `signal_crossover()`, `signal_momentum()`, `signal_drawdown()`, `signal_threshold()`, `signal_cross()` und die Vergleiche von `signal_volatility()`), die Verzögerung um `lag` Handelstage mit dem Fortschreiben auf die übrigen Zeilen, `signal_state()` und `signal_combine()` rechnet jetzt einmal der gemeinsame Kern (`core/slc_sig.cpp`); R, Python und Julia prüfen die Eingaben, bilden Handelstage und gleitende Mittel und bauen das Ergebnis. Ergebnisse und Meldungen bleiben gleich, außer:
  - `signal_combine()` und `signal_state()` verknüpfen Zeitreihen (`ts`) mit verschiedenen Zeiten zeilenweise wie Python und Julia (bis 1.6.6 richtete R sie nach der Zeit aus; `signal_combine()` lieferte dann ein längeres Ergebnis als die Eingaben).
- Neu im Kern, noch ohne Wirkung: Toleranz für eine spätere Regel zum Gleichstand in Signalen und das Lesen von Kauf-/Verkaufsspalten als Ereignisspalte, als je eine Stelle für spätere Korrekturen.
- Laufzeit in R auf 20 000 Werten: `signal_cross()` 1,08 ms → 0,10 ms, `signal_momentum()` 0,70 ms → 0,09 ms, `signal_state()` 1,12 ms → 0,17 ms, `signal_sma()` mit Tabelle 1,75 ms → 0,95 ms; `signal_combine()` dreier Signale 0,30 ms → 0,45 ms.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/sig_fuzz.R` (Signal-Bausteine gegen den Stand 1.6.6).

### 1.7.0 – Folgen, Einteilen und Datum im gemeinsamen Kern

- Die Nachbildungen von R-Grundfunktionen, die bis 1.6.6 nur in Python und Julia standen (`from:to`, `seq(length.out = )`, `seq(by = )`, `cut(x, k)` mit einer Intervallzahl, das zweite Element von `seq.Date()` mit Monaten und Jahren und die Umrechnung zwischen Tag und Jahr/Monat/Tag), rechnet dort jetzt der gemeinsame Kern (`core/slc_rbase_vec.cpp`, `core/slc_kal.cpp`). R rechnet weiter mit seinen Grundfunktionen; die Kerne werden mit übersetzt, R ruft sie nicht. Ergebnisse in R unverändert.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/folge_fuzz.R` (Python und Julia gegen R 1.6.6); neue Prüffälle zu Rastern von `param_range()` mit überlaufender Spanne, zu `planning_lumpsum_vs_dca()` mit Daten bis zum 28.02. eines Schaltjahres und zum Startwert von `regime_hmm()` bei konstanter Schwankung (`tests/gleichlauf/faelle/forschung.jsonl.gz`, `modelle.jsonl.gz`).

### 1.7.0 – Indexreihen im gemeinsamen Kern

- Anleihe-Index (`index_bond()` mit Kurs, Duration und Konvexität), Geldmarkt-Index (`index_money_market()`), währungsgesicherte Reihe (`index_currency_hedged()`), Total-Return-Index (`index_total_return()`) und gehebelte Reihe (`series_leverage()`, auch in `sensitivity_leverage()`) rechnet jetzt einmal der gemeinsame Kern (`core/slc_idx.cpp`); R, Python und Julia prüfen die Eingaben, lösen die Zinsangaben auf und setzen die Meldungen. Fehlende Werte füllt weiter die gemeinsame Füllstelle. Ergebnisse und Meldungen unverändert.
- Neu im Kern, noch ohne Wirkung: der Kuponertrag des Anleihe-Index steht an einer Stelle, für eine spätere Korrektur.
- Laufzeit in R auf 20 000 Tagen: `index_bond()` 3,4 ms → 1,4 ms (mit `method = "duration"` 3,9 ms → 1,1 ms), `index_money_market()` 1,5 ms → 0,3 ms, `index_currency_hedged()` 2,4 ms → 1,1 ms, `index_total_return()` 2,0 ms → 1,1 ms, `series_leverage()` 2,4 ms → 1,2 ms.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/idx_fuzz.R` (Indexreihen gegen den Stand 1.6.6); neue Prüffälle zu Meldungen bei Renditen von −100 % je Kuponperiode, zur Reihenfolge der Kursprüfung vor Zins- und Datumsprüfung und zu `series_leverage()` mit Hebel 0 und negativem Hebel (`tests/fehler/faelle/daten.jsonl.gz`, `tests/gleichlauf/faelle/daten.jsonl.gz`).

### 1.7.0 – Datenaufbereitung im gemeinsamen Kern

- Den Kalender und das Ausrichten je Spalte in `series_align()` (Abgleich der Daten, Füllen innerhalb der Laufzeit, lange Lücken nach `max_gap`, Attribut `filled`), die Umrechnung und Zuordnung in `series_align_macro()` (Perioden je Jahr, Vorjahr und Vorperiode, Verfügbarkeit nach `lag`), das Verketten in `series_splice()` und die Umrechnung je Zeile in `series_deflate()` und `series_convert_currency()` rechnet jetzt einmal der gemeinsame Kern (`core/slc_kal.cpp`); R, Python und Julia prüfen die Eingaben, lesen die Quellen ein und setzen Hinweise und Meldungen. Ergebnisse und Meldungen unverändert; auch der Speichertyp ganzzahliger Spalten bleibt wie bisher.
- Neu im Kern, noch ohne Wirkung: die Spaltenrolle beim Ausrichten, eine Verfügbarkeit je Wert der Makroreihe und die Lückenregel des Verkettens stehen an je einer Stelle; Preisindex und Zinsen als Spalte werden mit der Rolle „Stufe“ gefüllt (gleiches Ergebnis), als je eine Stelle für spätere Korrekturen.
- Laufzeit auf 20 000 Kalendertagen (drei Quellen): `series_align()` 13,5 ms → 9,3 ms (mit `calendar = "union"` 18,1 ms → 8,9 ms, mit `fill = "linear"` 14,5 ms → 12,4 ms), `series_splice()` 56 ms → 12 ms, `series_align_macro()` (700 Monatswerte, `lag` in Monaten) 1,6 ms → 0,9 ms; `series_deflate()` und `series_convert_currency()` gleich schnell.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/aufb_fuzz.R` (Datenaufbereitung gegen den Stand 1.6.6); neue Prüffälle zu ganzzahligen Spalten, zum Kalender `union`/`intersect` mit `start`/`end` und zum Umrechnen mit NA und NaN (`tests/gleichlauf/faelle/daten.jsonl.gz`).

### 1.7.0 – Volatilität der Signale und der Rotation im gemeinsamen Kern

- Die Volatilität von `signal_volatility()` (Log-Renditen auf den Handelstagen, rollierende Varianz, Hochrechnung mit `ppy`) samt Vergleich mit der Schwelle und die Schwankung der Anlagen in `tactical_rotation(weighting = "inverse_vol")` rechnet jetzt einmal der gemeinsame Kern (`core/indicator_signal.h`); die Log-Renditen der Handelstage stehen dort an einer Stelle. R, Python und Julia prüfen die Eingaben, bestimmen die Handelstage und `ppy` mit den bisherigen Hinweisen und setzen die Warnung „NaNs produced“ bei negativem Kurs wie bisher. Ergebnisse und Meldungen unverändert.
- `ppy` aus den Handelstagen (Indikatoren mit `ppy = NULL`, `signal_volatility()` mit Tabelle) rechnet die eine Funktion für Perioden je Jahr im Kern; der Standard 365,25 der Vektorform steht im Kern. Gleiches Ergebnis, als je eine Stelle für spätere Korrekturen.
- Laufzeit in R auf 20 000 Werten: `signal_volatility()` 1,40 ms → 1,12 ms (Tabelle mit `filled` 2,36 ms → 2,02 ms), Schwankung je Anlage 1,60 ms → 0,83 ms, `tactical_rotation(weighting = "inverse_vol")` mit drei Anlagen 45,2 ms → 44,0 ms
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/vol_fuzz.R` (`signal_volatility()`, Schwankung der Rotation und `tactical_rotation()` mit `inverse_vol` gegen den Stand 1.6.6).

### 1.7.0 – Copula-Anpassung ganz im gemeinsamen Kern

- `copula_fit()` passt jetzt alle Familien im gemeinsamen Kern an (`core/slc_cop.cpp`), auch Gauß, t, Clayton, Gumbel und Frank mit ihren Rotationen, die bis 1.6.6 jede Sprache selbst schätzte (Brent-Suchen, Profil-Likelihood der t-Copula samt Rückfallweg, Neubewertung bei mehr als 500 Freiheitsgraden, Tail-Koeffizienten, AIC und BIC). Die Sprache prüft die Eingaben, bildet die Ränge und gibt den Randhinweis wie bisher. Ergebnisse und Meldungen unverändert; das gilt auch für `dependence_analysis(copulas = TRUE)`.
- Die internen Hilfen `.cop_ll` und `.cop_lambda` rufen den Kern (Summe der Log-Dichte bzw. Tail-Koeffizienten). Nur bei direktem Aufruf ändert sich etwas: Punkte unter 1e-10 oder über 1 − 1e-10 begrenzt der Kern wie in den übrigen Copula-Auswertungen, Parameter außerhalb des Bereichs ergeben −1e10 (Log-Dichte) bzw. einen Fehler (Tail-Koeffizienten), unbekannte Rotationen die Meldung „Unbekannte Copula-Familie“. Pseudo-Beobachtungen von `copula_fit()` liegen nie außerhalb.
- Laufzeit in R bei 2 500 Paaren: Gauß, Clayton, Gumbel (180°) und Frank zusammen 18,0 ms → 13,6 ms, Standardliste mit 15 Familien 258,5 ms → 226,5 ms.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/copalt_fuzz.R` (`copula_fit()` je alter Familie und Rotation, die beiden Hilfen, gegen den Stand 1.6.6).

### 1.7.0 – Statistik-Helfer und Renditeformeln im gemeinsamen Kern

- Die Statistik-Helfer rechnen jetzt im gemeinsamen Kern (`core/research_core_impl.h`, Einstieg `research_vec`): Newey-West-Kovarianz und Langfristkovarianz der Tests, PSR und Mindestlänge (`sharpe_probabilistic()`, `sharpe_min_track_record()`), die Kennzahlen je Spalte der Überanpassungsfunktionen (dieselbe Kennzahlfunktion wie `overfit_pbo()`), Spalten ohne Schwankung, mittlere Korrelation, p-Anpassung, Rang mit Toleranz und die ganze Rechnung von `sharpe_deflated()` und `sharpe_haircut()`. Die Sprache prüft die Eingaben und baut die Ergebnisse wie bisher; Ergebnisse, Warnungen und Meldungen der öffentlichen Funktionen bleiben unverändert.
- Die Renditeformeln (CAGR, `(1 + x)^e - 1`, Periodenrendite, `log(1 - r^2)`) und der Vergleich mit Toleranz stehen an einer Stelle im Kern (`core/slc_num.h`); die Sprachen und die Auswertung von `simulation()` sowie die Copula-Kerne rufen dieselbe Fassung.
- Nur bei direktem Aufruf interner Hilfen ändert sich etwas: Vektoren mit ungleicher Länge an den Renditeformeln ergeben keine Längenwarnung mehr, eine Laufzeit als Vektor bei der annualisierten Periodenrendite einen internen Fehler statt des Basisfehlers; der Rang mit Toleranz rechnet bei unendlichen Kennzahlen in allen drei Sprachen wie R (NA), die Newey-West-Kovarianz bricht bei einer Verzögerung ab der Zahl der Zeilen in allen drei Sprachen mit „subscript out of bounds“ ab.
- Laufzeit in R (ms je Aufruf): `sharpe_deflated()` mit 20 Reihen zu 2 000 Tagen 4,6 → 3,0, `sharpe_probabilistic()` mit 5 000 Werten 0,40 → 0,31, `sharpe_min_track_record()` 0,53 → 0,32; einzelne Aufrufe der Renditeformeln kosten je Aufruf einen Kernübergang.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/st_fuzz.R` (die Helfer gegen den Stand 1.6.6) und ein Katalogfall mit negativem Nenner der PSR.

### 1.7.0 – Rückrechnung im gemeinsamen Kern

- `backcast_fit()` und `backcast()` rechnen jetzt im gemeinsamen Kern (`core/slc_backcast.cpp`): Vorbereitung (Kalendertage, Indexrendite, TER linear und geometrisch, Finanzierung), Lag-Suche, Fit-Fenster, Regressionspaare, Modellrenditen, Gitter, Brent-Suche und BFGS, Kennzahlen des Gitters, Diagnosen und die Verkettung. Die Sprache prüft die Eingaben, setzt die Meldungen und baut die Ergebnisse wie bisher.
- Geändert (Ergebnisse): Alle Suchwege von `backcast_fit()` nutzen jetzt dieselbe Zielfunktion im Kern (kompensierte Summen); bis 1.6.6 rechneten Gitter, Brent-Suche, Fit ohne Parameter und mae, median oder max mit mehreren Parametern mit der Zielfunktion der Sprache (long double). Zielwerte ändern sich dadurch in den letzten Stellen, die geschätzten Parameter bis zur Toleranz der Suche: Brent (Standard) in den Prüffällen um höchstens 3e-7 Prozentpunkte, mae, median und max mit mehreren Parametern bis etwa 1e-3 relativ (in Einzelfällen mehr), weil diese Verluste nicht glatt sind. Der gewählte Gitterpunkt, Fits mit mehreren Parametern und rmse, mse oder hybrid sowie `backcast()` mit festen Parametern bleiben unverändert.
- Laufzeit in R (ms je Aufruf, 3 000 Kalendertage): `backcast_fit()` 7 → 3, mit `method = "grid"` 329 → 50, mit zwei Parametern und mae 37 → 5, `backcast(fit, fill = "model")` 2 → 1.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/bc_fuzz.R` (Vorbereitung, Diagnosen, Kennzahlen und Verkettung bitgleich gegen den Stand 1.6.6, Zielfunktion und Fits mit den neuen letzten Stellen) und ein Katalogfall zu den Kernstellen.

### 1.7.0 – Bootstrap der Sharpe-Tests, des Reality Checks und der Quantilsregression im gemeinsamen Kern

- `sharpe_test()`, `overfit_reality_check()` und der Bootstrap von `tail_regression()` rechnen jetzt im gemeinsamen Kern (`core/research_core_impl.h`) samt ihrer Schleifen über die Wiederholungen: Prüfung der Schwankung, Sharpe Ratios, Delta-Methode mit HAC-Kovarianz, Standard-Blocklänge, studentisierter und stationärer Bootstrap mit Auswertung; Reality Check und SPA-Test; Skalierung der Treiber, Startwerte, Quantilsregression je Stichprobe, Standardfehler und Intervalle. Auch die Skalierung der Quantilsregression liegt im Kern. Gezogen wird wie bisher je Wiederholung genau einmal aus dem Hauptstrom; die Sprache prüft die Eingaben, setzt die Meldungen und baut die Ergebnisse. Ergebnisse, Warnungen und Meldungen gültiger Aufrufe bleiben unverändert.
- Die Perioden je Jahr von `sharpe_test()` bei Kurstabellen kommen aus derselben Kernfunktion wie bei den übrigen Funktionen (gleiche Werte).
- Laufzeit in R (ms je Aufruf, Mittel aus zwei Durchgängen): `sharpe_test()` mit 1 000 Renditen 0,48 → 0,26, Bootstrap mit B = 2 000 studentisiert 40 → 12, nicht studentisiert 156 → 23; `overfit_reality_check()` mit 100 Reihen zu 500 Perioden und B = 999 101 → 73; `tail_regression()` mit B = 199 194 → 165.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/stb_fuzz.R` (die drei Funktionen, die Quantilsregression und ihre Skalierung gegen den Stand 1.6.6) und Katalogfälle zur Skalierung und zum Bootstrap mit gebrochener Blocklänge.

### 1.7.0 – Portfolio-Schätzer und -Kennzahlen im gemeinsamen Kern

- `portfolio_optimize()`, `portfolio_frontier()`, `portfolio_rolling()`, `portfolio_risk_contributions()` und `portfolio_cpcv()` rechnen ihre Kovarianzschätzer (sample, ledoit_wolf, ewma, denoise, gerber, gerber_a1), Risikoparität, Hierarchical Risk Parity und die Masken der CPCV-Aufteilungen jetzt im gemeinsamen Kern (`core/slc_pf.cpp`), die Kennzahlen (CVaR, CDaR, Kennzahlen eines Portfolios, Risikobeiträge, Kennzahlen je Aufteilung und Zusammenfassung je Verfahren) über `research_vec`. Die Sprache prüft die Eingaben, setzt Namen und Meldungen und baut die Ergebnisse. Ergebnisse, Warnungen und Meldungen gültiger Aufrufe bleiben unverändert.
- Laufzeit in R (ms je Aufruf): Ledoit-Wolf-Kovarianz mit 1 000 Perioden und 20 Anlagen 8,5 → 1,4; `portfolio_cpcv()` mit 520 Perioden und den Standardverfahren 131 → 84; `portfolio_rolling()` (Wochen, Ledoit-Wolf) 26 → 15.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/pf_fuzz.R` (Schätzer, Risikoparität, HRP, Kennzahlen, Risikobeiträge, CPCV gegen den Stand 1.6.6) und Katalogfälle zu den Kennzahlen eines Portfolios und zu Meldungen der Randfälle.

### 1.7.0 – Hilfsrechnungen des Bootstraps im gemeinsamen Kern

- `bootstrap()` und `bootstrap_study()` rechnen ihre Hilfsrechnungen jetzt im gemeinsamen Kern (`core/slc_bst.cpp`): die Zuteilung der Pfade auf die ESS-Kombinationen, die Randschätzung des Verfahrens evt, Ränder und Kern von evt und tails, die Regime des Verfahrens regime und die Vorbereitung der drei MS-GARCH-Verfahren nach der Schätzung (Regimemittel, AR-M, Langfrist-Varianz, zeitvariable Übergänge, Residuen, stationäre Verteilung). `bootstrap_block_length()`, die gewichteten Quantile und Mittel von `summary()` einer Studie und von `withdrawal_simulation()`, `bootstrap_probability()` und der gepaarte Vergleich mit dem Benchmark rechnen über `research_vec`; die Richtung der Kennzahlen im gepaarten Vergleich kommt aus dem Kern. Die Sprache prüft die Eingaben, setzt Namen und Meldungen und baut die Ergebnisse. Ergebnisse, Warnungen und Meldungen gültiger Aufrufe bleiben unverändert.
- Laufzeit in R (ms je Aufruf): `bootstrap_block_length()` mit 5 000 × 5 Werten 23 → 5; Randschätzung mit 5 000 Werten 0,46 → 0,17; ESS-Zuteilung des Verfahrens regime 3,6 → 2,0; Vorbereitung eines MS-GARCH-Verfahrens mit 600 Tagen 178 → 119; `summary()` einer Studie mit 3 × 2 000 Pfaden 22 → 20.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/bst_fuzz.R` (Blocklänge, gewichtete Quantile, Zusammenfassung und Wahrscheinlichkeiten von Studien, Randschätzung, ESS, MS-GARCH-Vorbereitung, evt/tails/regime gegen den Stand 1.6.6) und Katalogfälle zur MS-GARCH-Vorbereitung, zu evt auf kurzer Reihe, zur Blocklänge mit fehlenden Werten und zur ESS je Verfahren.

### 1.7.0 – Auslöser und Datenprüfung im gemeinsamen Kern

- `rebalance_trigger()` und `series_check()` rechnen jetzt im gemeinsamen Kern (`core/slc_chk.cpp`): der Vergleich mit der gehaltenen Referenz für alle Teile eines Auslösers in einem Durchgang (auch verschachtelte `combined`-Auslöser und `combine = "and"`) sowie die Funde der Datenprüfung (Datum, Werte <= 0, Sprünge mit Spike und Split, stehende Kurse) und ihre Zusammenfassung. Die Sprache prüft die Eingaben in der bisherigen Reihenfolge, setzt die Texte der Funde und baut die Ergebnisse. Ergebnisse, Warnungen und Meldungen gültiger Aufrufe bleiben unverändert.
- Laufzeit in R (ms je Aufruf, 100 000 Zeilen): `rebalance_trigger("abs_leverage")` 59 → 2,4; `combined` mit drei Teilen 151 → 4,6, mit `combine = "and"` 477 → 4,8; `series_check()` mit 20 000 Zeilen × 5 Spalten 16 → 10, mit 20 000 Zeilen voller Spikes 322 → 8.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/chk_fuzz.R` (einfache und kombinierte Auslöser mit ihren Meldungen, Datenprüfung mit Spikes, Splits, stehenden Kursen, unendlichen Werten, Datumsfehlern und `filled` gegen den Stand 1.6.6) und Katalogfälle zu verschachtelten Auslösern, zur Reihenfolge der Meldungen der Teil-Auslöser und zu Randfällen der Datenprüfung.

### 1.7.0 – Entnahme, Tarif, Zielplanung und Regime im gemeinsamen Kern

- `planning_goal()`, `regime_hmm()`, `regime_states()`, die Lots und der Horizont von `withdrawal_simulation()`, die Tarifhilfen von `tax_tariff()` und `tax_tariff_compare()`, die Steuersätze der Simulation, `result_index()` alter Form, die Renditen von `plot_dashboard()` und die Zusammenfassung von `planning_lumpsum_vs_dca()` rechnen jetzt im gemeinsamen Kern: Raster, Rangfolge und Vorwärtssimulation der Zielplanung (`core/research_core_impl.h`, eine Ziehung je Periode aus dem Hauptstrom), Startwerte des HMM, ridge und Fenster, Ordnung der Zustände und Kennzahlen, die Auswahl je Tag von `regime_states()`, die Ziehung des Entnahmehorizonts (`core/slc_wd.cpp`), gehaltene Lots und die Verteilung eines Geldrests (`withdrawal_core_impl.h`), Tarifzone, Grenzsteuersatz und Beispieltabelle (`tariff_core_impl.h`). Der Start der MS-GARCH-Schätzung teilt die Perioden über dieselben Bausteine für Median, Rang und `cut` ein. Die Sprache prüft die Eingaben, zieht die Zufallsstarts des HMM, setzt Namen und Meldungen und baut die Ergebnisse. Ergebnisse, Warnungen und Meldungen gültiger Aufrufe bleiben unverändert.
- Die internen Tarifhilfen (Einkommensteuer, Soli, Grenzsteuersatz, Tarifzone) rechnen mit einem Vektor je Wert und geben bei fehlenden Werten 0 (bisher in R NA mit Warnung „no non-missing arguments to max“ bzw. beim Soli der Fehler „missing value where TRUE/FALSE needed“), die Einkommensteuer bei `Inf` 0 (bisher NaN). Über die öffentlichen Funktionen ist das nicht erreichbar, sie prüfen auf endliche Werte >= 0.
- Laufzeit in R (ms je Aufruf, Median aus drei Durchgängen): `planning_goal()` mit 30 Perioden, 301 Rasterpunkten und 5 000 Pfaden 843 → 795; `regime_hmm()` mit zwei Spalten und drei Zuständen 322 → 378 (Streuung der Durchgänge 311–408); `regime_states()` auf 100 000 Tage 4,4 → 3,0; Horizont normal (100 000 Pfade) 6,8 → 3,2, dreieckig 11,2 → 2,2; Lots 0,70 → 0,25; `tax_tariff_compare()` mit 1 000 Einkommen 71 → 1; Zusammenfassung mit 10 000 Werten 0,75 → 0,45. Einzelaufrufe der internen Tarifhilfen und der Steuersätze sind durch den Kernaufruf langsamer (Grenzsteuersatz 12 → 19 µs, Steuersätze 2,8 → 6,9 µs je Aufruf).
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/entp_fuzz.R` (Lots, Horizont, Tarifhilfen mit nicht endlichen Werten, `regime_states()` und HMM-Startwerte, Zusammenfassung und Steuersätze gegen den Stand 1.6.6); `tariff_fuzz.R` prüft gegen den Tarifcode von 1.6.6 in `tests/werkzeuge/gleichlauf/tariff_ref.R`; Katalogfälle zu Lots mit Geldrest, Steuersätzen je Zweig, Tarifzone und Soli an den Rändern (mit dem Vergleich 2000 gegen 2026), Zusammenfassung mit Gleichstand, Randfällen der Regime und der Zielplanung.

### 1.7.0 – Signal-Analyse und Periodenrenditen im gemeinsamen Kern

- `signal_analysis()` rechnet die Vorwärtsrenditen, die Kennzahlen je Bereich und über alle Stichtage (mit der Annualisierung über die Perioden je Jahr der Handelstage), den Spread mit Welch-Test bzw. bei überlappenden Stichtagen mit Newey-West-Fehlern, die Mittel je Zeitabschnitt und je Bereich beider Signale und die Polynom-Glättung jetzt im gemeinsamen Kern (`core/slc_ana.cpp`), ebenso die Wochen- und Monatsrenditen der Überanpassungs- und Sharpe-Tests (`overfit_reality_check()`, `overfit_pbo()`, `sharpe_deflated()`, `sharpe_haircut()`, `overfit_walk_forward()`); deren Perioden je Jahr kommen aus der gemeinsamen Kalenderfunktion. Die Sprache prüft die Eingaben, bildet Bereichsgrenzen und Beschriftungen, setzt Namen und Meldungen und baut die Ergebnisse. Ergebnisse, Warnungen und Meldungen gültiger Aufrufe bleiben unverändert.
- Laufzeit in R (ms je Aufruf, Median aus drei Durchgängen): `signal_analysis()` mit 20 000 Tagen 6,9 → 3,8, mit `step = 5`, zweitem Signal, drei Abschnitten und Grad 3 15,1 → 7,5; Wochenrenditen aus 2 500 Tagen × 20 Spalten 1,9 → 1,5, Monatsrenditen 1,8 → 1,3.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/ana_fuzz.R` (`signal_analysis()` mit Bereichen aus einem Wert und ohne Schwankung, leeren Randbereichen, Signalen aus −0 und 0, Kurs 0, doppelten Tagen und `filled`, die Periodenrenditen und die Polynom-Glättung gegen den Stand 1.6.6) und Katalogfälle zu diesen Rändern, zum ausfallenden Polynomkoeffizienten und zu Periodenrenditen mit −1, unendlichen Werten, doppelten Tagen und einer Periode.

### 1.7.0 – Abhängigkeits- und Szenariokennzahlen im gemeinsamen Kern

- `tail_dependence()`, die Regimegrenzen, die Korrelationen und Kennzahlen je Paar und Regime, die rollierende Korrelation, die Blocklänge und die Bootstrap-Schleife der Regimevergleiche (mit Intervallen und p-Werten) von `dependence_analysis()`, die Blocksummen, Kennzahlen, Pfadauswahl und Auswertung von `dependence_validate()`, die DCC-Schätzung ab den standardisierten Residuen in `dependence_dcc()`, die Quantilsregressionen und CoVaR-Reihen von `tail_covar()` sowie `scenario_risk()` und `scenario_crisis()` rechnen jetzt im gemeinsamen Kern (`core/slc_dep.cpp`, `core/slc_scen.cpp`, `core/research_core_impl.h`). Die Sprache prüft die Eingaben, bereitet die Renditen auf, schätzt die Copulas und die GARCH-Stufe, setzt Beschriftungen, Namen und Meldungen und baut die Ergebnisse. Ergebnisse, Warnungen und Meldungen gültiger Aufrufe bleiben unverändert.
- Laufzeit in R (ms je Aufruf, Median aus drei Durchgängen): `dependence_analysis()` mit drei Anlagen, 600 Wochen und einem Zustand, `B = 499`, ohne Copulas und DCC 674 → 123, mit Standardwerten 978 → 755; `dependence_validate()` mit 200 Pfaden 454 → 162; `tail_dependence()` mit 10 000 Werten 11,9 → 6,4; `scenario_crisis()` 20 Jahre × 5 Anlagen 7,2 → 4,6; `scenario_risk()` mit 100 000 Szenarien 17,1 → 23,5.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/dep_fuzz.R` (Tail-Abhängigkeit mit Bindungen und konstanten Reihen, Regimegrenzen und -korrelationen, `dependence_analysis()` mit Fenstern ohne Schwankung, seltenen und leeren Regimen und Bootstrap, `dependence_validate()`, `scenario_risk()`, `scenario_crisis()`, `tail_covar()`, `dependence_dcc()` gegen den Stand 1.6.6) und Katalogfälle zu diesen Rändern.

### 1.7.0 – Periodenrenditen und Abhängigkeitsanalyse im gemeinsamen Kern

- Die Periodenrenditen der Abhängigkeits-, Regime- und Optimierungsfunktionen (`dependence_analysis()`, `tail_regression()`, `tail_covar()`, `regime_hmm()`, `scenario_copula()` und `portfolio_optimize()` mit Kursdaten: Periodenenden, Fortschreiben, Log-Renditen und verzögerte Zustände) rechnen jetzt im gemeinsamen Kern (`core/slc_ret.cpp`); in `dependence_analysis()` dazu die Perioden je Jahr (gemeinsame Kalenderfunktion), das Standardfenster der rollierenden Korrelation, die drei Korrelationsmatrizen, die Tail-Kennzahlen je Paar und Quantil und die Schätzwerte der Regimedifferenzen (`core/slc_dep.cpp`). Die Sprache prüft die Eingaben, sortiert, prüft die Kurse, bestimmt die Handelstage, schätzt Copulas und DCC und baut die Ergebnisse. Ergebnisse, Warnungen und Meldungen gültiger Aufrufe bleiben unverändert.
- Laufzeit in R (ms je Aufruf, Median aus sechs Durchgängen): Periodenrenditen aus 5 000 Tagen × 5 Anlagen, Wochen 2,0 → 1,7, Tage mit `filled` 2,4 → 1,8; `dependence_analysis()` mit drei Anlagen und 600 Wochen ohne Zustand, Copulas und DCC 8,4 → 8,3, mit einem Zustand und `B = 199` 65,8 → 59,5; `tail_covar()` 8,1 → 5,6.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/depr_fuzz.R` (Periodenrenditen mit Tages-, Wochen- und Monatsperioden, Lücken, führenden NA, unsortierten Zeilen, `filled`, unzulässigen Kursen und leeren Tabellen; `dependence_analysis()` mit Monatsdaten, Kurslücken, bis zu fünf Anlagen, einer Anlage ohne Schwankung und bis zu vier Quantilen, gegen den Stand 1.6.6) und Katalogfälle zu diesen Rändern.

### 1.7.0 – Copula-Szenarien im gemeinsamen Kern

- Die Rechnung von `scenario_copula()` liegt jetzt im gemeinsamen Kern (`core/slc_scen.cpp`): im bisherigen Weg die Pseudo-Beobachtungen, die Korrelation aus Kendalls Tau mit Eigenwertkorrektur, die Freiheitsgrade der t-Copula, die Ziehung ohne, mit einem und mit mehreren Stressbändern (Verwerfung) samt bedingter Ziehung der übrigen Anlagen, die empirischen Ränder und die Zusammenfassung; im Weg mit `families`, `structure` oder `copula` die Ränder und die Zusammenfassung. Die Sprache prüft die Eingaben und Bänder, gibt die Hinweise, setzt den Startwert und baut das Ergebnis. Ergebnisse, Warnungen und Meldungen gültiger Aufrufe bleiben unverändert. Der bisherige Ersatzweg für die Freiheitsgrade (eigene Likelihood in der Sprache, wenn der Kern eine nicht endliche Auswertung oder eine Warnung meldete) entfällt; er wurde in keinem bekannten Fall ausgelöst.
- Laufzeit in R (ms je Aufruf, Median aus drei abwechselnden Durchgängen; drei Anlagen, 520 Wochen): t-Copula ohne Stress, 10 000 Szenarien 103 → 94, mit zwei Stressbändern 267 → 238; Gauß-Copula mit einem Band 12,6 → 7,2; Vine-Weg mit `families = "all"`, 2 000 Szenarien 230 → 220.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/scen_fuzz.R` (`scenario_copula()` mit t- und Gauß-Copula ohne, mit einem und mit mehreren Bändern mit und ohne übrige Anlagen, einer bis fünf Anlagen, Kurs- und Renditetabellen mit Bindungen und −0, Eigenwertkorrektur, Bändern am Rand, einer Anlage ohne Schwankung, Vine-Weg; gegen den Stand 1.6.6) und Katalogfälle zu diesen Rändern.

### 1.7.0 – Entropy Pooling im gemeinsamen Kern

- Die Rechnung von `scenario_entropy_pooling()` liegt jetzt im gemeinsamen Kern (`core/slc_scen.cpp`): die Normierung des Priors, Mittel und Streuungen, die Zeilen der Annahmen `view_mean()`, `view_vol()`, `view_cor()` und `view_rank()`, die duale Aufgabe samt Optimierer (projizierter BFGS ohne Rückfrage an die Sprache), die Prüfung der Erfüllung, die Zusammenfassung, die Korrelation nachher und die effektive Szenarioanzahl. Die Sprache prüft die Eingaben, erweitert die Annahmen, wertet `view_prob()` aus (Ausdruck oder Funktion) und Annahmen auf weiteren Spalten der Tabelle, gibt die Warnungen aus und baut das Ergebnis. Ergebnisse, Warnungen und Meldungen gültiger Aufrufe bleiben unverändert.
- Laufzeit in R (ms je Aufruf, Median aus drei abwechselnden Durchgängen): 10 000 Szenarien mit drei Annahmen 11,0 → 6,1; 1 000 Szenarien mit `view_cor()` und `view_rank()` 4,0 → 2,4; Kursdaten, 2 000 Tage, Wochen 2,0 → 1,8.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/ep_fuzz.R` (fertige Tabellen und Kursdaten, eine bis vier Anlagen, Zustände und weitere Spalten, alle Arten von Annahmen mit `=`, `<=`, `>=`, erfüllbar und unerfüllbar, Prior zufällig, mit Nullen und ganzzahlig, Spalten ohne Schwankung, sehr kleine Maßstäbe; gegen den Stand 1.6.6) und Katalogfälle zu diesen Rändern.

### 1.7.0 – Parametersuche im gemeinsamen Kern

- Die Rechnungen der Parametersuche liegen jetzt im gemeinsamen Kern (`core/slc_ps.cpp`, Plateau in `research_vec`): Rasterwerte einer Dimension (`seq`, Log-Raster, `round`, `unique`), die Abbildung gleichverteilter Zahlen auf Werte, die Zufallszahlen des Versuchsplans (Latin Hypercube bzw. Zufallssuche aus demselben Strom in derselben Reihenfolge), die Nachbarschaften im Raster und im rangskalierten Raum sowie Mittel, ungünstigster Wert und Zahl gültiger Nachbarn von `param_plateau()`; die Reihenfolge nach dem Plateau für `summary()` und `param_bootstrap(by = "plateau")` kommt ebenfalls aus dem Kern, die Richtung „kleiner ist besser“ der Kennzahlen aus derselben Tabelle wie bei `summary()` einer Bootstrap-Studie. Die Sprache prüft die Eingaben, baut Raster und Tabellen, wertet die Nebenbedingung aus und setzt die Meldungen. Ergebnisse, Warnungen und Meldungen bleiben unverändert.
- Laufzeit in R (ms je Aufruf, Median aus drei Durchgängen): `param_plateau()` Raster 20 × 20 × 5 53 → 4 (radius 2: 115 → 11), Zufallssuche mit 2 000 Punkten 490 → 60, `summary()` des Rasters 39 → 5; Versuchsplan lhs mit 10 000 Punkten 13 → 16, Zufallssuche mit Nebenbedingung 338 → 292.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/ps_fuzz.R` (Rasterwerte mit Schritt, Anzahl, Log und ganzen Zahlen, Abbildung an den Rändern, Versuchspläne mit verwerfender Nebenbedingung, Raster mit ein bis vier Dimensionen, fehlenden Stufen und doppelten Zeilen, Zufallssuche mit Bindungen, Text- und logischen Parametern, Plateaus mit NA, Inf und ±0; gegen den Stand 1.6.6) und Katalogfälle zu diesen Rändern.

### 1.7.0 – Auswertung im gemeinsamen Kern, Kennzahlen an einer Stelle

- Die Rechnungen von `result_analysis()` liegen jetzt im gemeinsamen Kern (`core/slc_da.cpp`): Zins je ausgewerteter Rendite, Monats- und Jahreswerte, Drawdown-Episoden, die Kennzahlen je Reihe samt VaR und CVaR und die rollierenden Kennzahlen mit dem Benchmark am oder vor dem Monatsende. Die Sprache bereitet die Reihen auf, deflationiert, rechnet die geldgewichtete Rendite und die Benchmark-Kennzahlen und baut Tabellen und Ergebnis. `calculate_skewness()` und `calculate_kurtosis()` rechnen ebenfalls im Kern; ihre Ergebnisse bleiben unverändert.
- Kennzahlen, die `simulation()` und `result_analysis()` beide ausweisen, stehen an einer Stelle (`core/slc_num.h`): Schwelle für Streuung im Rundungsrauschen, Sharpe- und Sortino-Quotient, Downside-Abweichung, Ulcer Index, Drawdown, Phasen unter dem Hoch, Schiefe und Kurtosis; das CDaR der Serenity Ratio rechnet dieselbe Funktion wie CVaR und CDaR der Portfolio-Kennzahlen. `simulation()` rechnet bitgleich wie bisher.
- Geändert (Ergebnisse, `result_analysis()`): Wo die beiden Auswertungen bisher verschieden rechneten, gilt jetzt die Formel von `simulation()`. Der Drawdown ist (Hoch − Wert) / Hoch statt 1 − Wert / Hoch; das ändert die letzten Stellen von `max_drawdown`, `avg_drawdown`, `ulcer_index`, `upi`, `calmar`, `recovery_factor` und `required_to_recover`, der Tiefen in `drawdowns` und von `max_drawdown` in `rolling` (höchstens 7e-12 relativ; z. B. Rückgang von 120 auf 99: −0,17500000000000004 → −0,175). Schiefe und Kurtosis sind bei einer Reihe, deren Streuung im Rundungsrauschen liegt (z. B. gleichmäßig steigender Kurs), jetzt NA wie in `simulation()`; bisher kam eine Zahl aus dem Rauschen.
- Laufzeit in R (ms je Aufruf, Median aus drei Durchgängen, 20 Jahre Tageswerte): `result_analysis()` einer Reihe 16 → 7, dreier Reihen mit Benchmark und Inflation 94 → 45, eines Ergebnisses von `simulation()` 12 → 7; `calculate_skewness()` auf 10 000 Werten 0,23 → 0,11.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/da_fuzz.R` (Zins mit und ohne Deflator, Monats- und Jahreswerte, Drawdown-Episoden mit offenen und gleich tiefen Phasen, Kennzahlen mit aufgefüllten Tagen, konstanten und gleichmäßig steigenden Reihen, rollierend mit spät beginnendem, früh endendem und konstantem Benchmark, Schiefe und Kurtosis mit NA, Inf und Überlauf; gegen den Stand 1.6.6 mit den ausgewiesenen Abweichungen) und Katalogfälle zu diesen Rändern.

### 1.7.0 – Benchmark-Kennzahlen und Korrelationen der Auswertung im gemeinsamen Kern

- Auch die übrigen Rechnungen von `result_analysis()` liegen jetzt im gemeinsamen Kern (`core/slc_da.cpp`): die Benchmark-Kennzahlen auf den gemeinsamen Tagen (Alpha, Beta, Korrelationen, Capture, Tracking Error, Information Ratio, M², Treynor), die gemeinsamen Tage aller Reihen mit den Korrelationen der Tages- und Monatsrenditen und die Zeilenauswahl beim Aufbereiten einer Reihe (nach Datum sortieren, je Datum der letzte vorhandene Wert, fehlende Werte am Rand weg). Die Perioden je Jahr bestimmt die gemeinsame Kernfunktion für alle Annualisierungen; die aufgefüllten Tage einer Tabelle kommen aus der gemeinsamen Regel für Handelstage. Die Sprache prüft die Eingaben, deflationiert, rechnet die geldgewichtete Rendite und baut Tabellen, Meldungen und Ergebnis. Ergebnisse, Warnungen und Meldungen bleiben unverändert.
- Laufzeit in R (ms je Aufruf, Median aus drei Durchgängen, 20 Jahre Tageswerte): `result_analysis()` dreier Reihen mit verschiedenen Kalendern, Benchmark, Zinsreihe und Inflation 24 → 14, dreier Reihen mit eigenem Benchmark und Inflation 40 → 24; Benchmark-Kennzahlen einer Reihe 3,1 → 0,8; Aufbereiten einer unsortierten Reihe mit doppelten Daten 8,4 → 1,1.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/dab_fuzz.R` (Benchmark-Kennzahlen mit verschiedenen Kalendern, aufgefüllten Tagen, konstantem, nur steigendem oder fallendem Benchmark, wenigen gemeinsamen Tagen und Deflator; Korrelationen mit 20 bis 130 gemeinsamen Tagen über Monatsgrenzen; Aufbereiten mit unsortierten und doppelten Zeilen; gegen den Stand 1.6.6) und Katalogfälle zu diesen Rändern.

### 1.7.0 – Taktik im gemeinsamen Kern

- Die Rechnungen der Taktik liegen jetzt im gemeinsamen Kern (`core/slc_tac.cpp`): die Zielgewichte (nicht endliche und negative Werte 0, Normieren je Zeile), die Regelauswahl von `tactical_rules()`, Termine, Auswahl und Gewichte von `tactical_rotation()`, das Risiko des Portfolios und das Exposure von `tactical_target_volatility()` und `tactical_conditional_volatility()` (mit Referenzmedian, Drawdown-Polster, Schwellen je Monatsende und Zustand), `tactical_blend()`, `tactical_glidepath()` sowie Gewichte, Wechsel und Termine von `tactical_simulation()`. Kurse schreibt die gemeinsame Füllregel fort, die Perioden je Jahr bestimmt die gemeinsame Kernfunktion, die Ausführungszeilen kommen aus der gemeinsamen Terminregel. Die Sprache prüft die Eingaben, berechnet Momentum-Scores und die Schwankung der Rotation und baut Meldungen und Ergebnis. Ergebnisse, Warnungen und Meldungen bleiben unverändert.
- Laufzeit in R (ms je Aufruf, Median aus drei Durchgängen, 20 Jahre Kalendertage mit drei Anlagen): `tactical_rotation()` 17,6 → 6,9 (mit inverser Schwankung 18,2 → 7,6), `tactical_target_volatility()` 9,7 → 6,4, `tactical_conditional_volatility()` 45,2 → 13,0, `tactical_glidepath()` 1,8 → 0,8, `tactical_simulation()` 23,5 → 20,5.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/tac_fuzz.R` (Zielgewichte mit fehlenden, unendlichen und negativen Werten, Regeln, Rotation mit sicherer Anlage, Kanarien und Gleichstand, Ziel- und bedingte Volatilität mit allen Optionen, Mischung, Glidepath, `tactical_simulation()` mit Verzögerung, aufgefüllten Tagen, Pflege, Toleranz und Sparplan; gegen den Stand 1.6.6) und Katalogfälle zu diesen Rändern.

### 1.7.0 – Periodenrenditen im gemeinsamen Kern

- Renditen aus Kursen entstehen jetzt an einer Stelle im gemeinsamen Kern (`core/slc_ret.cpp`): die Periodenrenditen von `portfolio_returns()` und `bootstrap_pooled()` (Kalenderperioden, Prüfung der Periodenkurse, Perioden über Lücken, Renditeannahme `target`, Auswahl und Mischung der Länderperioden), `series_shift_return()`, die einfachen Periodenrenditen von `portfolio_optimize()` und den verwandten Funktionen auf Kursdaten (mit der Regel der angebrochenen letzten Periode), die Fensterrenditen und der Fensteranfang bei `periods` von `portfolio_rolling()` sowie die Kursquotienten von `bootstrap_config(input = "prices")`. Auch die übrigen Kerne (Indexreihen, Signal-Analyse, Auswertung, Rückrechnung, Datenprüfung, Krisenszenarien, Taktik, Volatilität der Signale und die Indikatoren Änderungsrate, rollierende Sharpe Ratio, ConnorsRSI, Volatilität und Persistenz) bilden ihre Kursrenditen über diese Stelle. Die Perioden je Jahr von `series_shift_return()`, `regime_hmm()` und der Optimierung bestimmt die gemeinsame Kernfunktion. Die Sprache prüft die Eingaben, holt die Handelstage und baut Meldungen und Ergebnis. Ergebnisse, Warnungen und Meldungen bleiben unverändert.
- Laufzeit in R (ms je Aufruf, Median aus drei Durchgängen, 20 Jahre Kalendertage mit drei Anlagen): `portfolio_returns()` 0,55 → 0,50, `bootstrap_pooled()` 13,0 → 10,2, `series_shift_return()` 0,90 → 0,75, `portfolio_optimize()` auf Wochen 1,95 → 1,55, `portfolio_rolling()` 63,3 → 57,7 (Tage mit `periods` 31,7 → 21,3).
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/ret_fuzz.R` (Kalenderperioden mit Lücken, fehlenden und unzulässigen Kursen, Kandidaten mit negativen Gewichten, Länder-Bootstrap mit Ziel, Gewichten und Ländergewichten, Verschiebung von Renditen und Kursen, Periodenrenditen der Optimierung, rollierende Optimierung mit Fenstern und Perioden auf Tagen mit aufgefüllten Tagen; gegen den Stand 1.6.6).

### 1.7.0 – Entnahme-Kohorten und Entnahmepfade im gemeinsamen Kern

- Die Rechnungen von `withdrawal_cohorts()` und `withdrawal_paths()` liegen jetzt im gemeinsamen Kern (`core/slc_wd.cpp`): das Monatsraster der Kohorten (Monatsenden, Fortschreiben, Prüfung von Monatslücke, Kurs- und Indexniveau und Monatsfaktor der Rate, Preisindex aus Rate p. a. oder Zahl, Monatsquotienten), die Kohorten (Starts, `wrap`, Produkt je Periode, CAPE und Basiszins zu Periodenbeginn) und die Periodenwerte der Pfade (Quotienten an den Periodenenden, Inflation als Rate p. a., als Niveau oder als Zahl, CAPE). Die Quotienten bildet die gemeinsame Renditefunktion; die Tage der Pfadzeilen ohne `dates` bildet eine gemeinsame Kalenderfunktion, auch für `bootstrap_data()` und `bootstrap_study()`. Die Sprache prüft die Eingaben, setzt die Meldungen und baut das Ergebnis. Ergebnisse, Warnungen und Meldungen bleiben unverändert, außer:
  - `withdrawal_cohorts()` mit `cape` oder `base_rate`, `periods = 1` und `frequency = "month"` (Kohorten von einem Monat) brach mit dem Rohfehler „incorrect number of dimensions“ ab; jetzt sind `cape` und `base_rate` Matrizen 1 × Kohorten wie in Python und Julia.
- Laufzeit in R (ms je Aufruf, Median aus drei Durchgängen): `withdrawal_cohorts()` auf 30 Jahren Tagesdaten mit Rate 4,7 → 2,2, auf 50 Jahren Monatsdaten mit CAPE 12,7 → 0,9; `withdrawal_paths()` auf 200 Bootstrap-Pfaden mit Rate 64,4 → 27,4, mit Preisindex 8,6 → 7,5, aus 20 Ergebnissen 7,4 → 7,3.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/wdp_fuzz.R` (Kohorten aus Tages-, Werktags-, Wochen-, Monats- und Jahresdaten mit Lücken, unzulässigen Niveaus, Inflation als Zahl, Preisindex oder Rate, `years`/`periods`, `step`, `wrap`, CAPE und Basiszins; Pfade aus `bootstrap()`, Ergebnislisten und Studien mit `dates`, `start`, Inflation und CAPE; gegen den Stand 1.6.6).

### 1.7.0 – Portfoliogewichte und Effizienzgrenze im gemeinsamen Kern

- `portfolio_optimize()` (und damit `portfolio_rolling()` und `portfolio_cpcv()`) rechnet die Gewichte aller Verfahren jetzt in einem Aufruf des gemeinsamen Kerns (`core/research_core_impl.h`): gleiche Gewichte, inverse Volatilität, die quadratischen Programme, die Suche entlang der Effizienzgrenze für `max_sharpe` und `max_diversification` (Raster, Randverlängerung, goldener Schnitt), Risikoparität mit Budgets, HRP, `min_cvar` und `min_cdar`. `portfolio_frontier()` rechnet Raster, Programme, Rendite, Volatilität, Sharpe Ratio und doppelte Punkte im Kern, ebenso der Punkt „Max. Sharpe“ und der Hinweis bei gleicher Sharpe Ratio von `print()` und `plot()` sowie der Standard-`block` von `resample`. Die Sprache prüft die Eingaben, schätzt die Kovarianz, gibt die Warnungen und Meldungen an der bisherigen Stelle aus und baut die Ergebnisse. Ergebnisse, Warnungen und Meldungen bleiben unverändert.
- Der Rückfall von `min_cdar` (nur wenn das lineare Programm nicht abschließt) bewertet die Iterate mit derselben CDaR-Formel wie die Kennzahl `cdar`; in den Prüffällen tritt der Rückfall nicht auf.
- Laufzeit in R (ms je Aufruf, Median aus drei Durchgängen; 520 Wochen, 10 Anlagen): `portfolio_optimize(method = "max_sharpe")` mit Suche entlang der Effizienzgrenze 3,4 → 1,2, mit dem quadratischen Programm 0,95 → 0,95, `min_variance` 0,95 → 0,95, `min_cvar` 3,0 → 3,3; `portfolio_frontier(n = 40)` 2,2 → 2,2; `resample = 50` 9,0 → 7,3; `portfolio_rolling()` (Wochen, `min_variance`) 13,3 → 10,7.
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/opt_fuzz.R` (alle Verfahren mit Grenzen, `mu`, risikofreiem Zins, singulärer Kovarianz, erzwungener Suche mit Randverlängerung, Effizienzgrenze mit `print()`, `resample`; gegen den Stand 1.6.6) und Katalogfälle zur Suche ohne Überrendite, zur Randverlängerung, zu Budgets mit Nullen, zu einer Anlage, zu `resample` und zur Effizienzgrenze ohne bzw. mit gleicher Sharpe Ratio.

### 1.7.0 – Walk-Forward und Blocksummen der PBO im gemeinsamen Kern

- `overfit_walk_forward()` rechnet Fenster, Kennzahlen, Plateau-Auswahl, Rang, Walk-Forward-Korrelation, Testtage ohne Überlappung, Wachstumsreihen und Zusammenfassung jetzt im gemeinsamen Kern (`core/research_core_impl.h`); `overfit_pbo()` bildet dort auch die Blocksummen. Die Sprache prüft die Eingaben, bestimmt die Nachbarn, gibt die Meldungen an der bisherigen Stelle aus und baut die Tabellen. Ergebnisse und Meldungen bleiben unverändert, mit einer Ausnahme:
  - Haben im Trainingsfenster alle Punkte die Kennzahl +Inf bzw. −Inf (nur mit extrem großen Renditen, etwa um 1e308), bricht `overfit_walk_forward()` jetzt wie in Python und Julia mit „im Trainingsfenster ab … hat kein Punkt eine Kennzahl“ ab; bisher rechnete R mit einem nicht bestimmten Punkt weiter und gab Fenster und Reihen voller NA zurück.
- Laufzeit in R (ms je Aufruf, Median aus drei Durchgängen; 2 520 Tage, 24 Punkte, `train = 3`, `test = 1`): `overfit_walk_forward()` 10,2 → 6,0, mit `select = "plateau"` 13,3 → 5,0, mit `metric = "geometric"` und `correlation = "kendall"` 12,9 → 4,9, verankert mit `train = 2`, `test = 0.5` 24,9 → 6,7; `overfit_pbo()` (2 000 Tage, 50 Punkte) mit `S = 8` 10,3 → 4,9, mit `S = 16` unverändert (Streuung 57–83).
- Prüfung: neue Zufallsprüfung `tests/werkzeuge/gleichlauf/wf_fuzz.R` (Raster und Zufallssuche, Plateau, Fenster mit Lücken und Überlappung, Kennzahlen ohne Schwankung, Überrendite unter −1, Ränder; gegen den Stand 1.6.6) und Katalogfälle zu beiden Warnungen, zum Abbruch ohne Kennzahl, zum Plateau bei Zufallssuche, zu `step > test` und zu zwei Punkten.

### 1.7.0 – Dashboard-Rechnungen im gemeinsamen Kern

- Die Zahlen des Dashboards (`plot()` eines Simulationsergebnisses in R, `plot_dashboard()` in Python und Julia, `export_dashboard()`) rechnet jetzt der gemeinsame Kern (`core/research_core_impl.h`) für R, Python und Julia: Zahlungen je Tag über die Anlagen, Gesamtrendite, Volatilität p. a., maximaler Drawdown und Startkapital der Kennzahlen, rollierende Renditen, Monatsrenditen, rollierende Korrelation, Verteilung der Tagesrenditen (Prozent, Klassen wie `hist()`, Mittel, Standardabweichung, Normalverteilung über 100 Stützstellen wie `seq()`), Einheit und Stellen der Beträge sowie Werte und Wertung des Strategievergleichs. Die Sprache prüft, wählt Panels, zeichnet und formatiert. Ergebnisse, Meldungen, Warnungen und Grafiken bleiben gleich, mit zwei Ausnahmen in Python:
  - Die Monatsmatrix der internen Hilfe hat für Monate ohne Wert jetzt NA wie R und Julia (bis 1.6.6 NaN); `data["monthly"]` enthält wie bisher nur Monate mit Wert.
  - Bei fehlenden Werten in den Zahlungen entfällt die numpy-Warnung „invalid value encountered in add“; bei direkten Aufrufen der internen Hilfen entfallen numpy-Warnungen bei unendlichen Beträgen und bei einem Depotwert von null (im Dashboard waren sie schon unterdrückt).
- Laufzeit (ms je Aufruf, Median aus drei Durchgängen; 1 096 Tage, Dashboard voll mit Vergleich): R 22,1 → 22,3, Python 11,8 → 12,3, Julia 19,3 → 16,3; die Tagesrenditen allein in Python 0,022 → 0,040 (ein Kernaufruf mehr).
- Prüfkatalog: neuer Fall `dashboard_daten` (Tagesrenditen mit Zahlungen mehrerer Anlagen, alter Form, Zahlung der Länge 1 und fehlender Zahlung; Kennzahlentexte, Vergleichszeilen, rollierende Renditen, Monatsrenditen, rollierende Korrelation, Beträge), mit dem Stand davor erzeugt.

### 1.7.0 – Übrige Bootstrap-Rechnungen im gemeinsamen Kern

- Die übrigen Zahlen des Bootstraps rechnet jetzt der gemeinsame Kern (`core/research_core_impl.h`, Renditequotienten über `core/slc_ret.cpp`) für R, Python und Julia: die automatische Blocklänge (`L` bzw. `block_length = "auto"`: Logarithmus, Politis-White ohne Umformung und mit Betrag, Maximum über die Reihen, Runden, mindestens 1), die Gewichte der Pfade in `bootstrap()` und `bootstrap_validate()`, Versuche, Erfolge und Knockout-Rate von `bootstrap()`, die häufigste Pfadlänge in `bootstrap_validate()` (bei Gleichstand die kürzere), Drawdown-Quantile und Zahl der Käufe und Verkäufe in `bootstrap_study_metrics()`, das Niveau einer Zusatzreihe mit `aux_type = "rate"` und die Periodenrenditen in `bootstrap_study()` sowie das Verhältnis zur Referenzreihe bei `cross = "ratio"`. Die Sprache prüft, wählt Zeilen und Spalten nach Namen und Masken, meldet und baut die Ergebnisse. Ergebnisse, Meldungen, Warnungen und Drucke bleiben unverändert.
- Laufzeit (ms je Aufruf, Median aus drei Durchgängen, zwei Wiederholungen mit Streuung bis etwa 30 %): `bootstrap_study_metrics()` in R 0,110 → 0,036, die automatische Blocklänge in Python 0,52 → 0,11; `bootstrap()`, `bootstrap_validate()` und `bootstrap_study()` im Rahmen der Streuung unverändert.
- Prüfkatalog: neuer Fall `bootstrap_restrechnungen` (Studie mit Zusatzreihen als Rate, Niveau und ohne Angabe samt Monatsrenditen nach einer Einschwingzeit; `bootstrap_validate()` auf Pfaden zweier Längen mit ESS-Gewichten; Versuchszahlen), mit dem Stand davor erzeugt.

### 1.7.0 – Übrige Entnahme-Rechnungen im gemeinsamen Kern

- Die übrigen Zahlen der Entnahmephase rechnet jetzt der gemeinsame Kern (`core/research_core_impl.h`) für R, Python und Julia: der Standard von `exp_return` in `withdrawal_rule()`, in `withdrawal_simulation()` die Anschaffungskosten aus den offenen Lots bzw. den Einzahlungen der Ansparphase, die Übernahme gleicher Teilfreistellung und gleicher Spreads, der Rest des Sparer-Pauschbetrags im ersten Planjahr, die Inflation je Periode, das Einkommen je Planjahr, das Erschöpfungsjahr und der Erfolg bis zum Horizont, Kirchensteuer und Abgeltungsteuersatz des Tarifwegs, der Bisektionsschritt von `withdrawal_max_rate()`, in `summary()` die Pfade je Planjahr und die sichere Rate historischer Rechnungen, die Kennzahlen beim Drucken eines Horizonts und die realen Jahresrenditen für `withdrawal_perfect_rate()`. Die Sprache prüft, meldet und baut die Ergebnisse. Ergebnisse, Meldungen, Warnungen und Drucke bleiben sonst unverändert.
- `withdrawal_perfect_rate()` mit einem `withdrawal_paths`-Objekt, dessen Renditen und Inflation verschiedene Form haben (Zeilen und Spalten wie `NROW`/`NCOL`), meldet in allen Sprachen „Inflation (… x …) passt nicht zu den Renditen (… x …)“ (bis 1.6.6 rechnete R mit Wiederverwendung der kürzeren Reihe, Python und Julia mit Ausdehnung der Achsen oder brachen mit einem Fehler von numpy bzw. Julia ab). Python rechnet eine Matrix mit einer Spalte und einen Vektor gleicher Länge wie R und Julia als einen Pfad (bis 1.6.6 je Zeile ein gleicher Wert).
- Julia: Einkommen (`income`) mit Planjahren ab 2^63 bricht nicht mehr mit `InexactError` ab, sondern wirkt wie in R und Python nach dem Pfadende nicht.
- Laufzeit (ms je Aufruf, Median aus drei Durchgängen; paralleler Lauf, Streuung bis etwa 40 %): im Rahmen der Streuung unverändert; `withdrawal_perfect_rate()` auf einem Pfadobjekt in R 0,025 → 0,030 (Aufruf des Kerns).
- Prüfkatalog: neuer Fall `entnahme_restrechnungen` (Einkommen mit mehreren Einträgen, auch ohne Ende, nach dem Pfadende und ab 2^63; `exp_return` aus `stock_share`; sichere Rate einer historischen Rechnung ohne PWR mit der Warnung von `min`), mit dem Stand davor erzeugt.

### 1.7.0 – Abhängigkeit, Regime und Vine: übrige Rechnungen im gemeinsamen Kern

- Die übrigen Zahlen und Auswahlen von `dependence`, `regimes` und `vine` rechnet jetzt der gemeinsame Kern (`core/research_core_impl.h`) für R, Python und Julia: Pseudo-Beobachtungen (Ränge / (n + 1)), die Standardfamilien von `copula_fit()` nach dem Vorzeichen von tau und die Reihenfolge nach AIC bzw. BIC, die Regime-Einteilung wie `cut()`, die Zeilen je Regime und die Familienwahl je Regime in `dependence_analysis()`, die Skala von `quantile_regression()`, die automatische Blocklänge von `tail_regression()`, die Log-Renditen in `dependence_validate()`, die Läufe von `regime_subset()`, in `regime_hmm()` die Wahl des besten Starts, der Viterbi-Pfad samt Logarithmus von Übergangsmatrix und Startverteilung und die Rangklassen ohne endliche Schwankung, Log-Likelihood, Parameterzahl, AIC und BIC von `copula_vine_fit()` sowie `min()`/`max()` wie R in den Python- und Julia-Hilfen. Die Sprache prüft, meldet und baut die Ergebnisse. Ergebnisse, Meldungen, Warnungen und Drucke bleiben sonst unverändert.
- Viterbi-Pfad mit fehlenden Werten (NA/NaN in den Log-Wahrscheinlichkeiten): in allen Sprachen die Meldung „Viterbi-Pfad nicht bestimmbar: fehlende Werte (NA/NaN) in den Log-Wahrscheinlichkeiten des Modells.“ (bis 1.6.6 je Sprache ein eigener Weg: ein Pfad, wenn nur die letzte Periode fehlte, sonst „replacement has length zero“).
- Laufzeit (ms je Aufruf, Median aus drei Durchgängen; paralleler Lauf, Streuung bis etwa 40 %): im Rahmen der Streuung unverändert; Julia `quantile_regression()` 0,12 → 0,20 (Aufruf des Kerns), `dependence_validate()` 3,3 → 0,8.
- Prüfkatalog: neue Fälle `dependence_restrechnungen` (automatische Blocklänge, negative Abhängigkeit, Copulas je Regime, Läufe mit `min_run`, Pseudo-Beobachtungen mit Bindungen) und `hmm_start_ohne_schwankung`, mit dem Stand davor erzeugt.

### 1.7.0 – Auswertung, Datenaufbereitung und gemeinsame Hilfen: übrige Rechnungen im gemeinsamen Kern

- Die übrigen Zahlen und Auswahlen von `result_analysis()`, der Datenaufbereitung und der gemeinsamen Hilfen rechnet jetzt der gemeinsame Kern (`core/research_core_impl.h`) für R, Python und Julia: das Deflationieren (Faktor aus der Inflation bzw. dem Preisindex; Wert, Depotwert und Zahlungen in Kaufkraft des Startdatums), die Vorbereitung der geldgewichteten Rendite (MWRR), die Zahl der Käufe und Verkäufe, die Saisonalität und die Drawdown-Linie der Grafik, in `series_align()` der Zeitraum, in `series_deflate()` die erste Zeile mit Preisindex und die Bezugszeile, beim Preisindex als Tabelle oder benannter Vektor die Zeilen vor seinem ersten Datum, der Anteil der Zahlen als Text in den Eingabeprüfungen sowie `which.min()`/`which.max()` der Python- und Julia-Hilfen. Die Sprache prüft, meldet und baut die Ergebnisse. Ergebnisse, Meldungen, Warnungen und Drucke bleiben unverändert.
- Julia: Monate ohne Werte in `seasonality` von `result_analysis()` sind jetzt NaN mit denselben Bits wie in R und Python (bis 1.6.6 NaN ohne Vorzeichenbit; gedruckt gleich).
- Laufzeit (ms je Aufruf, Median aus drei Durchgängen; paralleler Lauf, Streuung bis etwa 40 %): im Rahmen der Streuung unverändert; Julia `result_analysis()` 1,8 → 2,1 (Aufrufe des Kerns).
- Prüfkatalog: neue Fälle `deflation_restrechnungen` (Preisindex als Tabelle mit spätem Beginn, Bezugsdatum, benannter Vektor, Bezugsdatum nach dem Ende, `series_align()` mit gemeinsamem Zeitraum und start/end) und `tiefenanalyse_restrechnungen` (Preisindex als Tabelle für Simulationen mit Sparplan, Inflation 0), mit dem Stand davor erzeugt.

### 1.7.0 – Optimierung und statistische Tests: übrige Rechnungen im gemeinsamen Kern

- Die übrigen Zahlen und Auswahlen von `optimize` und `analysis_tests` rechnet jetzt der gemeinsame Kern (`core/research_core_impl.h`, `research_vec` op 60) für R, Python und Julia: die Periodenrenditen von `sharpe_test()`, `sharpe_min_track_record()` und der internen Hilfe `.ret_from()` (Quotient minus 1), die Bereiche von `signal_analysis()` (Grenzen aus wenigen Werten bzw. aus Quantilen, Zuordnung wie `cut()`) und seine Zeitabschnitte, `ppy` von `sharpe_min_track_record()` aus den Daten, Jahresenden, Matrix und Zusammenfassung von `result_heatmap()`, das Mittel des Resamplings von `portfolio_optimize()`, in `portfolio_rolling()` die Termine und Fensteranfänge bei `window`, die gleichen Gewichte gescheiterter Termine und der Umschlag sowie die Gruppen von `portfolio_cpcv()`. R rechnet `portfolio_frontier()` wie Python und Julia im Kern. Die Sprache prüft, meldet und baut die Ergebnisse (Beschriftungen der Bereiche wie `cut()`). Ergebnisse, Meldungen, Warnungen und Drucke bleiben unverändert.
- Julia: `result_heatmap()` gibt für eine Haltedauer ohne Wert als Anteil negativer Renditen jetzt dasselbe NaN wie R (bis 1.6.6 ein NaN mit anderem Vorzeichenbit; der Wert bleibt NaN).
- Laufzeit (ms je Aufruf, Median aus drei Durchgängen; paralleler Lauf, Streuung bis etwa 30 %): `result_heatmap()` in R und Python etwa 70 % kürzer (R 4,8 → 1,3), `portfolio_frontier()` in R 1,7 → 0,7, `sharpe_min_track_record()` in R 0,52 → 0,29; Julia `portfolio_rolling()` etwa 20 % länger (zwei Kernaufrufe je Lauf); sonst im Rahmen der Streuung.
- Prüfkatalog: neue Fälle `heatmap_jahresenden` (Monatsdaten, Monatsdaten mit Lücke und Inflation, Jahresdaten zum 1.1. und zum 31.12., unendliche Signalwerte in `signal_analysis()`), `signal_analysis_grenzen` (Meldung von `cut()` bei doppelten Grenzen) und `resampling_und_fenster` (Resampling mit `block`, Effizienzgrenze mit Ledoit-Wolf, Grenzen und `risk_free`, rollierend jährlich mit Umschlag), mit dem Stand davor erzeugt.

### 1.7.0 – Overfitting, Parametersuche und Sensitivität: übrige Rechnungen im gemeinsamen Kern

- Die übrigen Zahlen und Auswahlen von `overfit_pbo()`, `sharpe_deflated()`, `param_bootstrap()`, `param_search()` mit `summary()`, `sensitivity_leverage()` und `planning_lumpsum_vs_dca()` rechnet jetzt der gemeinsame Kern (`core/research_core_impl.h`) für R, Python und Julia: die Spalten der Renditematrix mit endlichem Wert und die Renditen über `risk_free`, PBO und Verlustanteil mit der Zahl der Aufteilungen ohne Kennzahl, das Ordnen der gezogenen Aufteilungen (`n_splits`), im Druck Standardfehler, Median der Logits und Anteil „OOS vor Median“, die Klassen des Logit-Histogramms der Grafik (Python, Julia), `n_eff` bei negativer mittlerer Korrelation, die Reihenfolge nach der Zielgröße, die Renditen je Punkt der Suche, Monatsbetrag, Stückzahlprüfung, Endwert des Sparplans und Vorsprung der Einmalanlage, Hebelreihen mit Werten <= 0 (als 1e-8) und der optimale Hebel mit Gleichstand. Die Sprache prüft, meldet und baut die Ergebnisse. Ergebnisse, Meldungen, Warnungen und Drucke bleiben unverändert.
- Laufzeit (ms je Aufruf, Median aus drei Durchgängen; paralleler Lauf, Streuung bis etwa 25 %): im Rahmen der Streuung unverändert.
- Prüfkatalog: neue Fälle `pbo_dsr_restrechnungen` (`overfit_pbo()` mit `n_splits` und Druck, `sharpe_deflated()` mit negativer mittlerer Korrelation) und `hebel_restrechnungen` (`sensitivity_leverage()` mit Knock-out der Hebelreihe und Druck), mit dem Stand davor erzeugt.

### 1.7.0 – Signale, Taktik, Planung und Steuertarif: übrige Rechnungen im gemeinsamen Kern

- Die übrigen Zahlen und Auswahlen von `signals`, `tactical`, `planning` und `tax_tariff` rechnet jetzt der gemeinsame Kern (`core/research_core_impl.h`, `research_vec` op 62) für R, Python und Julia: die EMA der Signale (`signal_ema()`, `signal_crossover(type = "ema")`, auch mit unendlichen Kursen, und die interne Hilfe `.ema`), Werktage und Bedingungen der Hinweise zu Handelstagen (ruhige Reihe, Wochenendmuster), in R das Fortschreiben der Teilausdrücke von Regeltexten in `tactical_rules()` auf alle Zeilen, die gleichen Anteile von `tactical_blend()` ohne `shares`, Blocklänge `L`, Pfadlänge und Ländergewichte von `bootstrap_pooled()` sowie die Spalte `tax_diff` von `tax_tariff_compare()`. `series_shift_return()` ordnet die Zeilen im Kern (wie `order()`), Python übernimmt die Zahl der Wechsel von `tactical_simulation()` aus dem Kern. Die Sprache prüft, meldet, druckt und zeichnet. Ergebnisse, Meldungen, Warnungen und Drucke bleiben unverändert.
- Laufzeit (ms je Aufruf, Median aus drei Läufen; Streuung bis etwa 15 %): `signal_ema()` in R 0,23 → 0,17 und mit unendlichen Kursen 0,24 → 0,13, in Python 0,093 → 0,079; `signal_sma()` mit Tabelle in R 0,40 → 0,35 und in Python 0,42 → 0,35; sonst im Rahmen der Streuung.
- Prüfkatalog: neue Fälle `ema_unendlich` (`signal_ema()` und `signal_crossover()` mit unendlichen Kursen, EMA-Kerne mit NA, NaN, Inf und -Inf) und `mischung_gleiche_anteile` (`tactical_blend()` ohne `shares`, mit Druck), mit dem Stand davor erzeugt.

### 1.7.0 – Rückrechnung, Szenarien und Bindungshüllen: übrige Rechnungen im gemeinsamen Kern

- Die übrigen Zahlen und Auswahlen von `backcast_fit()`, `backcast()`, `scenario_entropy_pooling()`, `scenario_copula()` und `scenario_crisis()` sowie der internen Hüllen für Ränge, Rangkorrelation, Standardabweichung, kleinste Quadrate und Kerndichte rechnet jetzt der gemeinsame Kern (`core/research_core_impl.h`) für R, Python und Julia: Index mal Wechselkurs und Produktkurse <= 0 als fehlend, `r_squared`, `drag_per_day` und Auflegungstag, Renditen in Prozent der Szenarien, die Abweichung im Quadrat und der Zielwert von `view_vol()` auf einer weiteren Spalte der Szenario-Tabelle, die gleichen Gewichte und die Korrelation aus Kendalls tau der Copula-Szenarien, Ränge je Spalte und das Spiegeln der paarweisen Rangkorrelation, die Residuen der kleinsten Quadrate und der Bereich der Kerndichte. Die Sprache prüft, meldet und baut die Ergebnisse. Ergebnisse, Meldungen, Warnungen und Drucke bleiben unverändert.
- Geändert: `view_vol()` auf einer Spalte ohne Zahlen (Text, Faktor) lehnt `scenario_entropy_pooling()` jetzt in allen drei Sprachen mit der Meldung „View '<Spalte>' passt nicht zu den Szenarien.“ ab (bis dahin je Sprache ein anderer Fehler: R „non-numeric argument to binary operator“, Python „could not convert string to float“, Julia bzw. bei Faktoren in R „PBFGS: Zielfunktion am Startwert nicht endlich“).
- Laufzeit (ms je Aufruf, Median aus drei Durchgängen; paralleler Lauf, Streuung bis etwa 25 %): im Rahmen der Streuung unverändert; die Hülle der kleinsten Quadrate braucht je Aufruf einen Kernaufruf mehr (rund 5 Mikrosekunden).
- Prüfkatalog: neue Fälle `szen_ep_vol_extra` und `szen_ep_vol_text` (`view_vol()` auf einer weiteren Zahlen- bzw. Textspalte, Bereich copula) und `bc_produkt_nichtpositiv` (`backcast()` mit Produktkursen <= 0 und Wechselkurs als Zahl, Bereich slc), mit dem Stand davor erzeugt.

### 1.7.0 – Engine-Schicht: übrige Rechnungen im gemeinsamen Kern

- Die übrigen Zahlen und Auswahlen der Engine-Schicht rechnet jetzt der gemeinsame Kern (`core/research_core_impl.h`, `research_vec` op 64) für R, Python und Julia: im Steuerbericht von `simulation()` die Teilfreistellung der offenen Lots (`partial_exemption`), `sparer_pauschbetrag_tax_saved` sowie in `next_year` `sparer_pauschbetrag_used` und `private_sale_net`; in `summary()` eines Ergebnisses `n_years`, `start_capital`, `total_return_twr` (und damit `total_return`) und `return_on_invested`; in Python und Julia die Auswahl der offenen Lots am letzten Tag (in R schon aus dem Kern). Julia füllt fehlende Kurse in der Eingabeprüfung von `simulation()` über den Füllbaustein des Kerns wie R. Die Sprache prüft, wandelt um, ruft auf und zeigt an. Ergebnisse, Meldungen, Warnungen und Drucke bleiben unverändert.
- Laufzeit (ms je Aufruf, Median aus drei Läufen): `summary()` in R 0,041 → 0,049, in Python 0,0070 → 0,0076, in Julia 0,0064 → 0,0128 (ein Kernaufruf statt weniger Rechenschritte); `simulation()` im Rahmen der Streuung (R +7 %, Python −2 %, Julia +6 %).

### 1.7.0 – Achsenteilung, Indikatoren und übrige Hilfen: letzte Rechnungen im gemeinsamen Kern

- Die letzten Zahlen und Auswahlen der Sprachschichten außerhalb der Engine rechnet jetzt der gemeinsame Kern (`core/research_core_impl.h`) für R, Python und Julia: die Wochenendtage für ein ergänztes Attribut `filled` und die Bedingungen der Hinweise zu Werktagen mit unverändertem Kurs und zum Wochenrhythmus der Indikatoren (wie bei den Signalen), die Korrelationen von `regime_hmm()` (über den Kern wie `stats::cov2cor`, mit dessen Warnung) und die Prüfung der Zahlungsreihen des Dashboards. Die Quotienten minus 1 von `sharpe_test()` und den Renditen der statistischen Tests nutzen die schon vorhandene Kernrechnung der Analyse. Die Sprache prüft, meldet und baut die Ergebnisse. Ergebnisse, Meldungen, Warnungen und Drucke bleiben unverändert.
- Geändert (nur bei von Hand veränderten Ergebnissen bzw. Pfadobjekten): Zahlungsreihen der Anlagen im `report`, die sich nicht zusammenfassen lassen (ungleich lang und nicht Länge 1), lehnt das Dashboard in allen Sprachen mit der Meldung „plot.SimLevResult: die Zahlungsreihen (flows) der Anlagen im report haben unpassende Längen (…)“ ab (bis dahin in R Wiederverwendung der kürzeren Reihe, teils mit Warnung „longer object length is not a multiple …“). `withdrawal_perfect_rate()` behandelt Randformen eines `withdrawal_paths`-Objekts in allen Sprachen gleich: zwei Vektoren mit Perioden gelten als ein Pfad, Tabellen wie Matrizen (ein Jahr: ein Wert je Spalte), Felder mit mehr als zwei Dimensionen mit der Meldung „real_returns muss eine Matrix …“ (bis dahin in R Rohfehler bei Vektoren mit Perioden und bei Feldern, ein Gesamtwert bei Tabellen mit einem Jahr).
- Behoben: fehlt `cagr` im Vergleichsergebnis (`compare`), steht in der Vergleichstabelle des Dashboards „NA“ in der Zeile CAGR (bis dahin Abbruch „research_vec: Abmessungen passen nicht (op 55)“, in 1.6.6 verschobene Zeilen).
- Laufzeit (ms je Aufruf, Median aus drei Durchgängen; paralleler Lauf, Streuung bis etwa 25 %): im Rahmen der Streuung unverändert.
- Prüfkatalog: neuer Fall `heatmap_leer` (Bereich statistik) und Zeilen `pwr_rand_vektor`, `pwr_rand_tabelle`, `pwr_rand_feld` im Fall `withdrawal_perfect_rate` (Bereich entnahme, fehler), mit dem Stand davor erzeugt.

### 1.7.0 – Benannte Schwellen und Gleichstandsregeln im Kern

- Jede Zahlschwelle eines steuernden Vergleichs im gemeinsamen Kern (Toleranzen, Unter- und Obergrenzen, Iterationsgrenzen, Schrittweiten und Toleranzen der Optimierer) ist jetzt eine benannte Konstante oben in ihrer Kerndatei, mit gleichem Wert, darunter die Mindestgebühr 0,005 EUR (`ZAHL_MIN`). `register/grenzen.tsv` führt eine Zeile je Konstante (Wert, Fundstellen, Quelle, Begründung), `register/gleichstand.tsv` die Gleichstandsregel jeder Auswahl im Kern (bester Start, Extremwert, Pivot, Sortierung, Rang, nächster Nachbar, Schrittwahl, CVaR/CDaR, HRP-Reihenfolge, Familie und Rotation); `tests/werkzeuge/register/schwellen.py --check` findet unbenannte Schwellen. Maschinencode und Ergebnisse unverändert, außer im folgenden Punkt.
- Geändert: Die Kovarianzschätzer `cov = "ewma"`, `"denoise"` und `"gerber_a1"` von `portfolio_optimize()` (ebenso in `portfolio_frontier()`, `portfolio_rolling()`, `portfolio_cpcv()` und `portfolio_risk_contributions()`) heben Eigenwerte unter 1e-12 mal dem größten Eigenwert auf diesen Wert an (bis dahin absolut auf 1e-12; ist der größte Eigenwert nicht positiv, gilt weiter 1e-12); `"gerber"` hebt an, wenn ein Eigenwert unter dieser Grenze liegt. Die Untergrenze hängt damit nicht mehr von der Einheit der Renditen ab. In den Prüffällen ändern sich 86 von 18 255 Fällen, meist in den letzten Stellen, bei fast singulären Kovarianzen sichtbar.
- Prüfkatalog: Bereich optimierung (Fälle `kerne_und_hilfen`, `schaetzer_raender`) neu erzeugt.

## SimLev 1.6.6

Version (R/Python/Julia). Neu sind die Indikatorbibliothek (33 Funktionen `indicator_*` mit Rechnung auf Handelstagen), Signale und Regeltexte auf Handelstagen, Steuertarife je Veranlagungsjahr 2000 bis 2026, die Copula-Familien Joe, Galambos und Tawn und die Vine-Copula. Berichtigt sind der Rebalancing-Rest der Engine an seiner Ursache, die Optimierer (lineare und quadratische Programme exakt), Schätzungen (GARCH, MS-GARCH, SPA-Test, Gerber-Kovarianz, Copula-Ränder) und die Stellen, an denen aufgefüllte Kalendertage Ergebnisse verzerrten. Julia kompiliert alle exportierten Wege vor; die übrigen an Anwender gerichteten Texte kommen aus der gemeinsamen Meldungstabelle. Gültige Eingaben rechnen bitgleich zu 1.6.5, außer bei den Punkten unter „Berichtigt“ und „Geändert (Ergebnisse)“. Ergebnisse ändern sich vor allem bei Läufen mit Rebalancing (letzte Stellen, mit Ordergebühr sichtbar) und mit Steuer- oder Depotgebührzahlung durch Verkauf, bei Daten mit aufgefüllten Kalendertagen oder verschiedenen Kalendern der Anlagen (Funktionen mit `frequency = "day"`, `tactical_rotation(weighting = "inverse_vol")`, Ulcer Index und verwandte Kennzahlen, `signal_analysis()`, Teilausdrücke über mehrere Zeilen in Regeltexten), bei `copula_fit()` mit der Standardliste und `dependence_analysis(copulas = TRUE)`, bei `portfolio_optimize()` mit `min_cvar`, `min_cdar`, `max_sharpe`, `max_diversification`, `min_variance` und `cov = "gerber"`, bei den SPA-p-Werten von `overfit_reality_check()` und in Ausreißerfällen des GARCH- und MS-GARCH-Bootstraps. Öffentliche Schnittstelle (`tests/schnittstelle/CHANGES.md`): neue Funktionen `indicator_*` (33), `series_trading_days()`, `signal_threshold()`, `signal_cross()`, `copula_vine_fit()` und `tax_tariff_compare()`; neue Argumente `trading`, `data` und `column` in `signal_sma`, `signal_ema`, `signal_crossover`, `signal_momentum`, `signal_drawdown`, `signal_volatility` (dort `ppy` jetzt Standard `NULL`, bei Vektoren weiter 365.25), `momentum_score(weights, unit)`, `portfolio_rolling(periods)`, `tax_tariff(year)`, `print()` von `tax_tariff()` mit `income`, `copula_fit(criterion)` mit neuen Familien und `"all"`, `scenario_copula(families, structure, truncation, criterion, independence, copula)`; Auswahlwert `cov = "gerber_a1"`.

Gleichheit der drei Sprachen: Stufenmodell wie in 1.6.5 (bitgleich; Toleranz relativ 1e-12 nur für `summary()` von `simulation()` und `sharpe_probabilistic()`, Regeln in `tests/lib/toleranz.tsv` unverändert; Druck zeichengleich). Alle Punkte gelten in R, Python und Julia gleich, wo nicht eine Sprache genannt ist; die drei Sprachen rechnen auch in den geänderten Fällen Bit für Bit gleich, auch alle neuen Funktionen.

Gewollte Abweichungen von R und R-Paketen („Richtig vor R“):

- Syntaxfehler in Regeltexten (`tactical_rules()`, `dependence_analysis(condition = )`, Sichten von `scenario_entropy_pooling()`): eine einheitliche Kurzform des Kontexts für jede Textlänge in allen drei Sprachen statt des Kontexts des R-Zerlegers (Einzelheiten unter „Geändert (Meldungen)“). Die Meldung `invalid \u{xxxx} sequence` steht ohne Zeilenangabe; R 4.3.3 nennt dort eine zufällige Zahl („(line -1303417146)“).
- Indikatoren: Renditen und Quotienten nahe 0 (ROC, PPO, TRIX, Abstand, Volatilität) werden als (a − b)/b bzw. log1p((a − b)/b) gerechnet, der CCI zentriert um den aktuellen Kurs. Exakte Nachrechnung einzelner Zeilen mit Brüchen bzw. 60 Stellen: SimLev liegt bei CCI und Volatilität bis 3,7e-16 relativ am wahren Wert, TTR und TA-Lib bis 7,8e-7 (CCI auf Kursniveau 10⁴) bzw. 1,2e-8 (Volatilität kleiner Renditen); beim MACD mit SMA nahe 0 SimLev 1,4e-12, TTR und TA-Lib bis 2,7e-10. `indicator_variance_ratio()` wie Python `arch`, aber mit Renditen über `log1p` genauer bei hohem Kursniveau; `indicator_persistence(method = "hurst")` mit E(R/S) für alle Teillängen über `lgamma` (`pracma::hurstexp` nähert ab d > 340 und springt dort um 0,22 %).

Berichtigt (Engine, Kennzahlen):

- Verkaufsstückzahl für einen Zielbetrag genau: Die Stückzahl wird geschlossen je Abschnitt zurückgerechnet (Lot-Grenzen der FIFO-Lots, Mindest- und Höchstgebühr, Stelle, an der der Gewinn den Verlusttopf bzw. Pauschbetrag erreicht), mit Spread, Ordergebühr und Steuer auf den Gewinn (Teilfreistellung, Vorabpauschale, Verlusttopf) wie beim Verkauf selbst. Das gilt im Rebalancing und bei den Verkäufen für Steuer- und Depotgebührzahlungen. Bis 1.6.5 suchte eine Bisektion die Stückzahl und brach bei 1e-6 Stück ab; es blieb ein Rest bis etwa 5e-7 Stück mal Kurs (bei 10 000 EUR Depot und Kursen um 100–300 EUR bis 8e-5 EUR), der am Jahresende als „Handelssignal: Kauf 0.00x“ oder bei hohen Kursen und großen Depots sofort als Rückkauf im verkauften Asset angelegt wurde; die Ergebnisse hingen dadurch vom Depotwert ab. Jetzt trifft der Erlös das Ziel bis auf Rundung (Nachbau mit genauer Bruchrechnung, 20 000 Zufallsfälle mit Steuer, Spread, Mindestgebühr, Teilverkauf, Kursen von 1e-60 bis 1e60: höchstens 5,5e-14 des Ziels, 3,4e-16 des Bestandswerts; bis 1.6.5 in 14 658 Fällen über 1e-12). Bleibt nur ein Bestandsrest in Rundungsgröße (höchstens 1e-12 des Bestands), wird der ganze Bestand verkauft.
- Ulcer Index, Martin Ratio, Serenity Ratio und mittlerer Drawdown in `simulation()$statistics` sowie Ulcer Index und UPI in `result_analysis()`: Sie rechnen nur über Tage ohne aufgefüllten Wert, wie die Renditen. Die Startzeile zählt mit, der Teiler bleibt die Zahl dieser Zeilen. Bisher zählte ein Rückgang am Freitag über das Wochenende dreifach. Beispiel (900 Kalendertage, 70/30): Ulcer Index 0,117909 → 0,117940. Ohne aufgefüllte Tage bitgleich. Ändert den Kern `core/evaluate_core_impl.h`.

Berichtigt (Schätzung und Optimierung):

- `portfolio_optimize(method = "min_cvar")` und `method = "min_cdar"` lösen das lineare Programm von Rockafellar & Uryasev (2000) bzw. Chekhlov, Uryasev & Zabarankin (2005) exakt: Simplex-Verfahren mit verallgemeinerten oberen Schranken (Dantzig & Van Slyke 1967) auf dem dualen Programm mit N + 1 Kopplungszeilen, bei CDaR mit Spaltenerzeugung über die Hochpunkte; Ergebnis mit Selbstprüfung (starke Dualität). Bis 1.6.5 lagen die geglättete Lösung (FISTA) bzw. der Subgradient bis rund 0,3 % über dem Optimum, Gewichte bis rund 4 Prozentpunkte daneben, und bei 10 und mehr Anlagen kam die Warnung „Schrittgrenze (2000 Schritte)“. Jetzt gegen highs/scipy-HiGHS in rund 450 Zufallsfällen (1 bis 25 Anlagen, 1 bis 400 Perioden, α 0,01 bis 1, Bindungen, feste Grenzen) bis 2e-13 relativ am Optimum; die Warnung entfällt, wo das Programm löst (Rückfall auf den bisherigen Weg nur, wenn es nicht zum Abschluss kommt). Beispiel (10 Anlagen, 260 Wochen, `upper = 0.4`): Gewicht von A1 0,01992 → 0,02127, CVaR 0,008240 → 0,008020. `cvar_coarse` wirkt nur noch im Rückfall. Gilt auch für `portfolio_rolling`, `portfolio_cpcv` und `resample`.
- `portfolio_optimize(method = "max_sharpe")` und `method = "max_diversification"` lösen ein einziges quadratisches Programm und liefern das exakte Optimum (Cornuéjols & Tütüncü 2007, Abschnitt 8.2): mit y = κ w (κ > 0) wird y'Σy minimiert unter (μ − r_f)'y = 1 und lower_i · Σ_j y_j ≤ y_i ≤ upper_i · Σ_j y_j; die Gewichte sind w = y / Σ_j y_j (`max_diversification`: Volatilitäten σ statt μ − r_f). Bis 1.6.5 suchte SimLev die beste Sharpe Ratio entlang der Effizienzgrenze (rund 55 Teilprobleme); die Gewichte lagen meist um 1e-8 neben dem Optimum und ändern sich daher in der 7.–8. Stelle (Beispiel 10 Anlagen, 260 Wochen: Gewicht A2 0,0692283839 → 0,0692284565). In Einzelfällen blieb die Suche an einer Grenze hängen bzw. endete wegen der Ungenauigkeit von FISTA an einer Ecke: `portfolio_rolling(method = "max_diversification", upper = 0.7)` mit zwei Anlagen (Zufallsfall) 0,7/0,3 → 0,69298/0,30702, Verhältnis 1,32881 → 1,32895; `portfolio_rolling(method = "max_sharpe")` (Zufallsfall) Ecke (1, 0, 0) statt (0,9919, 0, 0,0081), Sharpe Ratio 5,16278 → 5,16469; bei sehr kleinen Renditen (alle Renditen mal 1e-5) die Ecke A10 = 1 ohne Hinweis (Sharpe Ratio 1,595 statt 3,246), jetzt dasselbe Portfolio wie ohne Skalierung. Gegen quadprog mit derselben Transformation in 600 Zufallsfällen (2 bis 40 Anlagen, Ober- und Untergrenzen, feste Anlagen, knappe Überrendite; 508 mit Lösung von quadprog) bis 7e-15; die Sharpe Ratio (in 200 Bit nachgerechnet) ist nie schlechter als mit der Suche außer in der Rundung der Gewichte (höchstens 1,1e-15 relativ), bis 1,4e-5 relativ besser. Gewichte an einer Grenze liegen genau auf ihr. Gilt auch für `resample`, `portfolio_rolling` und `portfolio_cpcv`. Hat kein zulässiges Portfolio eine erwartete Rendite über `risk_free` (dann ist das Programm nicht lösbar) oder ist die Kovarianz nicht positiv definit, sucht SimLev wie bisher entlang der Effizienzgrenze, samt Hinweis, wenn das beste Portfolio am Rand des Suchbereichs liegt; sonst entfällt dieser Hinweis. Ergebnisse dort bitgleich.
- Quadratische Programme (`min_variance`, `mean_variance`, `portfolio_frontier` und die Suche von `max_sharpe`/`max_diversification` im Rückfall) mit dem dualen Verfahren der aktiven Menge nach Goldfarb & Idnani (1983) wie R quadprog, im Kern; bei nicht positiv definiter Kovarianz (z. B. mehr Anlagen als Perioden) FISTA wie bisher. `min_variance` jetzt exakt (gegen quadprog ≤ 4e-16, bis 1.6.5 bis 7e-11 daneben).
- GARCH(1,1) und GJR-GARCH(1,1) (`bootstrap(method = "garch"/"gjr_garch")`, GARCH-Stufe von `dependence_dcc()`): zusätzliche Startpunkte. sGARCH rechnet außer vom besten Startpunkt je einen Lauf vom besten Punkt der beiden übrigen Startfamilien (Varianz-Targeting innen, ARCH-Punkte, Momentenschätzer), GJR zwei weitere ARCH-artige Starts; ein Zusatzlauf zählt nur, wenn er die negative Log-Likelihood um mehr als 1e-10 relativ senkt. Gewöhnliche Daten bleiben bitgleich (109 von 112 Probeanpassungen, geändert nur die Ausreißerfälle; Bootstrap-Zufallsfamilie 298 von 300 Fällen); bei S&P-500-Renditen mit einem Tag −40 % jetzt ω = 0,784, α = 0,99989 statt der Randlösung ω = α = 0, β = 0,99989 (NLL 3232,58 → 3157,53), GJR 2986,14 → 2982,00, bei −30 % 2903,63 → 2902,68. In einem Zufallsfall erzeugte die Randlösung (ω = 0) keine gültigen Pfade („omega muss > 0 sein“); jetzt gelingt der Bootstrap.
- MS-GARCH (`bootstrap(method = "ms_garch"/"ms_ar_garch_m"/"tvtp_ms_garch")`): Untergrenze 0,5 der Bleibewahrscheinlichkeit je Regime. Hat die beste Lösung ein Regime mit P(bleiben) < 0,5 (ein Zustand, der im Mittel keine zwei Perioden hält, ist ein Sprungzustand, kein Regime), wird von denselben Starts mit P = 0,5 I + 0,5 P̃ neu geschätzt; sonst bitgleich. Bei drei Regimen zusätzlich zwei Starts aus der Lösung mit zwei Regimen (je ein Regime geteilt), die nur bei einer um mehr als 1e-10 relativ besseren Likelihood zählen. Beispiel SMI (MSGARCH-Daten), K = 2, sGARCH: P(bleiben) 0,982/1,1e-17 → 0,985/0,500, Log-Likelihood −3393,79 → −3395,88; K = 3: 0,959/0,991/1,9e-12 → 0,975/0,983/0,500. Betroffen sind Reihen, deren Likelihood einen Sprungzustand bevorzugt; das gebundene Regime liegt dann auf 0,5.

Berichtigt (Copulas):

- Log-Dichte von Clayton und Gumbel: wo die bisherige Formel nicht endlich ist (Clayton ab θ ≈ 31 nahe 0, Gumbel ab θ ≈ 35 nahe 1), wird ganz im Logarithmus gerechnet (Clayton θ = 60 an (1e-10, 1e-10): 25,7389 statt −Inf). Gilt in `copula_fit()` (dort erst ab rund 137 000 Paaren erreichbar) und in der Vine-Copula; bitgleich, wo die Formel endlich ist; bis 1.6.5 wurde die Log-Likelihood dann −1e10.
- `copula_fit()`, t-Zeile: liegt das Maximum bei ν > 500 (auch ν = ∞), gelten `loglik`, `aic` und `bic` jetzt für die gezeigten Parameter (ρ, 500); bis 1.6.5 für das gefundene ν, die Zeile war dadurch zu gut (Beispiel: Gauß-Daten, n = 500, ρ = −0,535: `loglik` 82,0257 = Gauß-Zeile → 81,9773). Wirkt auch in `dependence_analysis(copulas = TRUE)`.

Geändert (Ergebnisse):

- Ordergebühr im Rebalancing-Verkauf eingerechnet: Verkauft wird so viel, dass nach Gebühr und Steuer der Zielbetrag in den Rebalancing-Topf geht; der Käufer erreicht sein Ziel (bis 1.6.5 bekam er um die Gebühr weniger). Läufe mit Ordergebühr ändern sich sichtbar, z. B. 60/40, vierteljährlich, 0,25 % mit 5 EUR Mindestgebühr, 10 000 EUR: am 1.4.2015 „Verkauf 1.41x A … 143.15 EUR in den Topf“ statt „Verkauf 1.36x A … 138.15 EUR“. Deckt der Zielbetrag die Ordergebühr nicht (Gebühr auf das Volumen des Ziels mindestens so groß wie das Ziel, auch bei Mindest- oder fester Gebühr), entfällt der Verkauf wie bis 1.6.5; der Käufer erreicht sein Ziel dann nicht. Beispiel 60/40, monatlich, 2 000 EUR, 0,25 % mit 5 EUR Mindestgebühr: 53 Rebalancing-Verkäufe (ohne diese Regel 59, bis 1.6.5 54), z. B. am 1.12.2015 kein Verkauf (ohne die Regel „Verkauf 0.12x B zu 15.35 EUR“ für 1,91 EUR Ziel bei 5 EUR Gebühr).
- Grenzen relativ zum Depotwert (1e-12 · Depotwert) jetzt auch beim Startkauf mit Gebühr (bis 1.6.5 fest 0,005 EUR), beim Restkauf nach dem Rebalancing (bis 1.6.5 0,005 EUR) und als Untergrenze der Rebalancing-Verkäufe (bis 1.6.5 jeder Betrag über 0 mit mindestens 1e-6 Stück). Die Restverteilung des Rebalancing-Topfs nach Zielgewichten ab 0,01 EUR entfällt (Zeilen „Restverteilung …“ in `details`); der Rest des Topfs geht immer an den letzten Käufer (bis 1.6.5 verfiel ein Rest bis 0,01 EUR). Folge: gleiche Ergebnisse bei jedem Depotwert; `buys` ohne die winzigen Käufe aus dem Rest (Probe 60/40, vierteljährlich, 10 000 EUR: 21 statt 24 Käufe, keine „Kauf 0.00x“ mehr); ein Startkapital unter 0,005 EUR an einem Sparplantag mit Gebühren wird jetzt wie jedes andere getrennt mit der Ordergebühr angelegt (bis 1.6.5 zusammen mit der Sparrate zur Sparplangebühr).
- Läufe mit Rebalancing und Bruchstücken ändern sich dadurch in den letzten Stellen, Läufe mit Ordergebühr sichtbar; Läufe mit Steuer- oder Depotgebührzahlung durch Verkauf in den letzten Stellen (die Gebühr der Zahlung ist genau statt in drei Näherungen eingerechnet, ihre Wirkung auf die Steuer mit). Unverändert: die Cent-Grenzen der Zahlungen, der Tarif und die Stückrundung; mit ganzen Stücken bleibt der Rest aus der Rundung als Geld.
- Handelstage statt Zeilen, gemeinsame Regel: Handelstag einer Kursspalte ist eine Zeile, die im Attribut `filled` (aus `series_align()`) nicht als aufgefüllt markiert ist; ohne `filled` zählen bei Kalendertagsdaten (Daten mit Sonntagszeilen) Wochenendtage und Werktage mit unverändertem Kurs nicht, ohne Sonntagszeilen alle Zeilen; fehlende Kurse zählen nie. Steht eine Spalte nicht in einem vorhandenen `filled` (z. B. eine Spalte aus `series_align_macro()` neben Kursen aus `series_align()`), zählen bei Kalendertagsdaten alle Werktage, Samstage und Sonntage nicht. Werden die Zeilen nach `date` sortiert, wird `filled` mitsortiert. Die Regel gilt für die Indikatoren, die Signale mit `trading` oder `data`, `series_trading_days()` und die folgenden Punkte.
- Tagesrenditen mehrerer Anlagen: `dependence_analysis`, `tail_covar`, `tail_regression`, `portfolio_optimize`, `portfolio_frontier`, `portfolio_risk_contributions`, `portfolio_cpcv`, `portfolio_rolling`, `regime_hmm` und `scenario_entropy_pooling` rechnen mit `frequency = "day"` nur über gemeinsame Handelstage (eine Zeile zählt, wenn sie für jede Anlage ein Handelstag ist); die Rendite reicht bis zum vorigen gemeinsamen Handelstag, `ppy` folgt diesen Tagen. Bisher blieben bei verschiedenen Kalendern Nullrenditen an den Feiertagen einer Anlage. Probe (zwei Anlagen, je 60 verschiedene Feiertage, Kalendertagsdaten): Pearson-Korrelation der Tagesrenditen alt 0,5550, neu 0,6043 (wie mit `calendar = "intersect"`); `regime_hmm(k = 2)`: Korrelation im Zustand 2 alt −0,314, neu 0,504, `ppy` alt 261,1, neu 237,0. Gleicher Kalender aller Anlagen: unverändert. `"week"`/`"month"` unverändert.
- `tactical_rotation(weighting = "inverse_vol")`: `vol_window` zählt Handelstage je Anlage. Die Schwankung ist die Wurzel des Mittels der quadrierten Log-Renditen der letzten `vol_window` Handelstage der Anlage; die Rendite eines Handelstags reicht bis zum vorigen Handelstag der Anlage (gerechnet im Kern der Indikatorbibliothek). Termine erst, wenn jede gewählte Anlage ein volles Fenster hat. Bis 1.6.5 waren es `vol_window` Zeilen mit Nullrenditen an aufgefüllten Tagen und Termine ab Zeile `vol_window`: Bei Kalendertagsdaten war die Schwankung um rund 18 % zu klein (Probe mit zwei Anlagen und verschiedenen Feiertagen: alt/neu im Mittel 0,82, einzeln 0,58 bis 0,94), die Gewichte verschoben sich entsprechend (Monatsende 31.01.2018: alt 0,4078 / 0,5922, neu 0,3700 / 0,6300; neu gleich wie mit denselben Daten nur an Handelstagen jeder Anlage), mit `every = "week"` und `lookbacks = 1` lag der erste Termin am 05.03.2017 statt am 09.04.2017. Handelstagsdaten ohne aufgefüllte Tage: gleiche Gewichte; nur ein Termin in Zeile `vol_window` (bisher mit `vol_window - 1` echten Renditen) entfällt, und ab 4 096 Zeilen können sich die letzten Stellen ändern (Neuaufbau der Fenstersumme an anderen Stellen).
- `tactical_rules()` mit Regeltext: Vergleiche und elementweise Rechnungen gelten wie bis 1.6.5 Zeile für Zeile. Teilausdrücke, die über mehrere Zeilen rechnen (cumsum, cummax, cummin, cumprod, diff, mean, median, sd, var, quantile, min, max, sum, any, all, length, c, rev, which, head, tail, rep, Indizes wie `A[-length(A)]`, eigene Funktionen), laufen auf den gemeinsamen Handelstagen der Zahlenspalten, die in ihnen stehen; ihr Ergebnis gilt bis zum nächsten dieser Tage fort, vor dem ersten ist es NA. `A[-length(A)]` heißt damit „voriger Handelstag“, eine eigene Funktion sieht nur die Handelstage ihrer Spalten (wer zeilenweise rechnen will, schreibt die Rechnung in den Text). Probe `c(FALSE, diff(A) > 0)` auf Kalendertagsdaten: Summe der Regime alt 618, neu 896 (Wochenenden zählen nicht mehr als „nicht gestiegen“). Ausdrücke ohne solche Teilausdrücke bleiben bitgleich; Regeln als Funktion oder Signal unverändert.
- `signal_analysis`: `horizon` und `step` zählen Handelstage der Zielreihe, die Annualisierung folgt diesen Tagen (Probe `horizon = 21`: 57 statt 84 Stichtage, Mittel 0,62 % statt 0,48 %).
- `series_check(stale)`: aufgefüllte Tage (Attribut `filled`) zählen nicht mit (Probe `stale_max` alt 5, neu 1).
- Signale mit `trading` oder `data` (neu, siehe „Neu“) rechnen auf Handelstagen; Aufrufe mit Vektoren rechnen wie bisher. Beispiel SMA 200 auf Kalendertagsdaten (Probe, A halten bei Signal am Vortag): alt `signal_sma(d$A, 200)` (200 Kalenderzeilen, etwa 143 Handelstage), neu `signal_sma(data = d, column = "A", n = 200)`: Zustand an 130 von 1 245 Handelstagen anders, Endwert alt 1,0022, neu 0,7925.
- `copula_fit()`: Standardliste (`families = NULL`) um Joe, Galambos, `tawn1` und `tawn2` mit den zum Vorzeichen von Kendalls τ passenden Rotationen erweitert: 15 statt 7 Zeilen. Die bisherigen sieben Zeilen sind Bit für Bit gleich (Parameter, Log-Likelihood, AIC, BIC, Tail), es kommen nur Zeilen hinzu; die beste Familie (erste Zeile) kann wechseln. Beispiel: 500 normalverteilte Paare mit ρ = −0,5 – bis 1.6.5 `gaussian` (Log-Likelihood 82,026), jetzt `galambos_90` (82,250). Zufallsfamilie `copula` (105 Anpassungen): beste Familie in 38 Fällen gewechselt, alle 735 bisherigen Zeilen gleich.
- `dependence_analysis(copulas = TRUE)`: folgt der Standardliste; Spalten `copula`, `copula_lambda_lower`, `copula_lambda_upper` und die Tabellen in `copulas` können sich ändern (Katalog `modelle`: ein Paar `galambos_270` statt `gaussian`); die Anpassungen je Regime (feste Liste) bleiben gleich. Laufzeit je Paar höher (siehe „Langsamer“).
- `cov = "gerber"` rechnet die Form, die Gerber et al. (2022) verwenden (Gleichung A-3): (n_c − n_d) / (T − n_NN) mit n_NN = Perioden, in denen beide Renditen innerhalb der Schwelle liegen; positiv semidefinit, die Eigenwertkorrektur greift nur noch als Sicherung. Die bisherige Form (n_c − n_d) / (n_c + n_d) (Gleichung A-1, mit Eigenwertkorrektur) heißt jetzt `cov = "gerber_a1"` (bitgleich zum bisherigen `"gerber"`). Wirkt in `portfolio_optimize`, `portfolio_frontier`, `portfolio_risk_contributions`, `portfolio_rolling`, `portfolio_cpcv`. Beispiel (25 Anlagen, 120 Perioden): Korrelationen bis 0,44 anders, `min_variance`-Gewicht von B1 0,3125 → 0,1700. Gegen eine Rechnung von Hand nach A-3 (wie riskfolio-lib `gerber_cov_stat1`, Teiler T − 1) relativ 0.
- `overfit_reality_check()`: SPA-Studentisierung mit fest geschätzter Streuung: ω_k aus dem Kernschätzer, der zum stationären Bootstrap passt (Gewichte (1 − i/T) ρ^i + (i/T) ρ^(T−i), ρ = 1 − 1/block; Politis & Romano 1994), gleich für die Statistik der Daten und alle Wiederholungen (Hansen 2005; Kern wie Python arch, dort relativ ≤ 3e-15). Bis 1.6.5 kam ω aus der Standardabweichung derselben B Bootstrap-Mittel. Die SPA-p-Werte ändern sich und streuen über Startwerte nur noch halb so stark (K = 20, T = 520, B = 999, 20 Startwerte: Standardabweichung 0,036 → 0,017; arch 0,016); der Reality Check bleibt gleich. arch 9.0.0 studentisiert zusätzlich jede Wiederholung mit ihrer eigenen Streuung (Mittel 0,429 statt 0,394); mit fester Streuung ergibt arch 0,389 (sd 0,016).
- `quantile_regression()` (auch `tail_covar()`, `tail_regression()`): zuerst direkt die Austauschschritte (Simplex nach Barrodale & Roberts 1974 wie quantreg "br") ab der Ecke an der KQ-Lösung mit um das τ-Quantil der Residuen verschobener Konstante; mit Optimalitätsnachweis ist diese Ecke das Ergebnis, sonst wie bisher (MM-Stufen, Politur, Austausch). Ergebnis gleich (DJIA AA auf AXP und BA, n = 5 521: bitgleich; 300 Zufallsfälle: nirgends schlechter, keine andere Lösung über 1e-9), in Fällen mit mehreren gleichwertigen Ecken teils in der letzten Stelle anders. Die Warnung „Optimalität nicht nachgewiesen“ trat in den 400 entarteten Suchfällen des Katalogs nicht mehr auf. `tol` und `maxit` wirken nur im Rückfall.

Geändert (Ausgabe und Meldungen):

- `simulation(details = TRUE)`: Die Zeilen „<Betrag> EUR von <Asset> in den Rebalancing-Topf“ und „Rebalancing: <Betrag> EUR aus dem Rebalancing-Topf an <Asset>“ stehen erst ab einem halben Cent, wie die übrigen Cent-Grenzen. Bisher erschien bei einem Rundungsrest knapp unter 0 „-0.00 EUR von B in den Rebalancing-Topf“ und bei einem Verkäufer ohne Verkauf bzw. einem Käufer ohne Kauf „0.00 EUR …“. Ergebnisse bitgleich; im Katalog entfallen 7 solche Zeilen (Bereich `engine`). Die Zeilen „Restverteilung … aus dem Rebalancing-Topf“ entfallen mit der Restverteilung.
- `print()` von `tax_tariff()` zeigt die Formeln der Zonen wie in § 32a Abs. 1 EStG (z. B. „12 349 bis 17 799 EUR (914,51 · y + 1 400) · y“, „mit y = (x - 12 348) / 10 000“), bei DM-Tarifen Kurs und Stufe, Grundfreibetrag, Spitzensteuersatz, den Soli in Worten und Beispielwerte (ESt, Soli, Durchschnitts- und Grenzsteuersatz für 20 000, 50 000 und 100 000 EUR; eigene Werte mit `print(x, income = …)`, `NULL` = keine). Bisher eine Tabelle der Rohwerte (ab, bezug, teiler, a, b, c).
- Tarifdatei: Meldung bei ungültigem `art`: „… erlaubt sind "zone", "soli", "waehrung" und "rundung".“ (bisher nur "zone" und "soli"). Sprungprüfung bei Tabellenstufen: Warnung erst, wenn der Sprung an der Zonengrenze eine Stufe zum Grenzsteuersatz plus 1 übersteigt; bei einer Tarifwährung nennt die Meldung die Währung.
- Syntaxfehler in Regeltexten (`tactical_rules()`, `dependence_analysis(condition = )`, Sichten von `scenario_entropy_pooling()`): einheitliche Kurzform des Kontexts für jede Textlänge in allen drei Sprachen. Sie zeigt die Fehlerzeile bis zur Fehlerstelle (höchstens die letzten 80 Zeichen, Tabulator als Leerzeichen) und `^` dahinter. Eine Zeile hinter dem Text ist leer. Bisher zeigten Texte bis 256 Bytes den Kontext des R-Zerlegers (zwei Zeilen). Python und Julia bildeten ihn nach, wichen aber bei genau 256 Bytes, bei einem Text mit Zeilenende am Schluss und bei einem Umlaut an Byte 192 ab. R schnitt dort mitten im UTF-8-Zeichen. Beispiel `"x +\ny ) z"`: bisher `<text>:2:3: unexpected ')'\n1: x +\n2: y )\n     ^`, jetzt `<text>:2:3: unexpected ')'\n2: y )\n      ^`. Meldung `invalid \u{xxxx} sequence` ohne Zeilenangabe in allen drei Sprachen (Python und Julia nannten „(line 1)“ bzw. „(line 2)“). Python und Julia melden `'=>' is disabled` wie R erst nach dem rechten Ausdruck; ein Syntaxfehler darin kommt zuerst (`"x => (y"`: `<text>:2:0: unexpected end of input`).
- `tactical_rules()`: Rechnet der ganze Ausdruck über mehrere Zeilen und passt die Länge seines Ergebnisses nicht, nennt die Meldung die Zahl der gemeinsamen Handelstage („… die Spalten im Ausdruck haben <n> gemeinsame Handelstage (der Ausdruck wird nur auf ihnen ausgewertet).“).
- `tactical_rotation(weighting = "inverse_vol")`: Entfallen Termine nach dem ersten, weil eine gewählte Anlage kein volles Fenster hat (z. B. eine Anlage mit stehendem Kurs auf Kalendertagsdaten), gibt es einen Hinweis: „Hinweis: tactical_rotation: 11 Termine nach dem ersten entfallen, weil eine gewählte Anlage kein volles Fenster von 63 Handelstagsrenditen hat (zuerst am 2019-12-31: 'G'); dort gelten die Gewichte des vorigen Termins.“ Bleibt kein Termin, kommt statt „Zu kurze Historie für den Rückblick.“ eine eigene Meldung, die die Anlage nennt. Gewichte unverändert.
- Studien (`param_search()`, `bootstrap_study()`): Gleiche Hinweise der einzelnen Punkte bzw. Pfade erscheinen nach der Rechnung einmal mit Anzahl, z. B. „Hinweis: signal_sma: x sieht nach Kalendertagsdaten aus (…). (3-mal)“. Bisher kam jeder Hinweis je Punkt. Ergebnisse unverändert.
- Neue Hinweise, Ergebnisse unverändert: (1) Signale und Indikatoren mit einem Vektor, der nach Kalendertagsdaten aussieht („x sieht nach Kalendertagsdaten aus …“; Wochenendmuster ab 4 Wochen und 80 % der Wochen). (2) `signal_volatility()` mit einem Vektor ohne `trading` und ohne `ppy`, der kein Wochenendmuster zeigt: „ppy = 365.25 angenommen; für Handelstagsdaten ppy angeben“. (3) Indikatoren und Signale mit Tabelle, wenn mehr als 5 % der Werktage ohne Kursunterschied als Nicht-Handelstage zählen: „… 505 von 522 Werktagen ohne Kursunterschied zählen nicht als Handelstage; das sind mehr als Feiertage (rund 3 %). Ruhige Reihe (Zins, Geldmarkt, gerundeter Kurs)? …“. (4) Indikatoren mit einer Spalte, die nicht im Attribut `filled` steht: „Hinweis: indicator_ma: Spalte 'Z' steht nicht im Attribut filled von data; ihre 256 Wochenendzeilen zählen nicht als Handelstage, alle Werktage zählen.“ (5) `scenario_copula()` (bisheriger Weg mit `family = "t"`), wenn die Freiheitsgrade im letzten Promille des Suchbereichs an der Obergrenze 100 liegen: „scenario_copula: die Freiheitsgrade der t-Copula liegen am Rand des Suchbereichs (99.9999, Obergrenze 100); die Abhängigkeit ist dort von der Gauß-Copula kaum zu unterscheiden (family = "gaussian").“ Szenarien bitgleich.
- `copula_fit()`: Meldung bei unbekannter Familie nennt die neuen Namen und `"all"`. Beispiel: `copula_fit(x, y, c("t", "gaussian_90", "joe", "gumbel_45"))` meldete bis 1.6.5 „unbekannte Familie 'gaussian_90', 'joe', 'gumbel_45'; erlaubt sind gaussian, t, frank sowie clayton und gumbel …“, jetzt „unbekannte Familie 'gaussian_90', 'gumbel_45'; erlaubt sind gaussian, t, frank sowie clayton, gumbel, joe, galambos, tawn1 und tawn2 mit optionaler Rotation _90, _180 oder _270 (oder families = "all").“. Neu: `"all"` mit weiteren Namen ist ein Fehler, ungültiges `criterion`: „copula_fit: criterion muss einer von "aic", "bic" sein.“
- Meldungen aus der Tabelle: die übrigen an Anwender gerichteten Fehler- und Warnungstexte kommen aus `core/meldungen.tsv` (Tabelle `eingabe`): Texte mit Zahlformaten (`%d`, `%.2f`, `%g`, `%e`), zusammengesetzte Texte (R `stop()`/`warning()` mit `sprintf()`/`paste0()`), die Python-`_stop`-Texte, die Eingabeprüfung von `simulation()`, die Texte der Regelausdrücke in Python und Julia (Zuweisung, `var(x, y)`, Ergebnis kein Vektor, `data` keine Tabelle), die Meldung zum Sortieren, die Warnung „Obergrenze(n) > 1“ von `portfolio_optimize()` in R und Julia und die Textbausteine von `tax_tariff` (Einheitenhinweis, Semikolon-Hinweis, Namen der Soli-Sätze). Wortlaut unverändert (Fehlerkatalog ohne Änderung grün). Julia `chk_msg` setzt auch Zahlformate wie `%d`, `%.2f` und `%g` ein (über `r_sprintf`, wie `sprintf` in R). Inventar deutscher Texte außerhalb der Tabelle (`tests/werkzeuge/meldungen_inventar.py`): R 72 → 9, Python 203 → 45, Julia 112 → 78 (1.6.5 → 1.6.6); der Rest sind Schutzprüfungen der Rechenbibliothek (slc), die R-Nachbildung (RExpr, Formate, Kollation), Bau- und Umgebungsmeldungen.

Neu (Indikatorbibliothek):

- Gemeinsame Regeln aller `indicator_*`: Rechnung nur auf Handelstagen, Fenster in Handelstagen, an den übrigen Zeilen der Vorwert. Eingabe als Vektor `x` (alle Zeilen zählen; Hinweis bei Wochenendmuster; Maske über `trading`) oder als Tabelle (`data` bzw. erstes Argument, Pflicht `columns`) mit `trading_days = "auto"` (Handelstage nach der gemeinsamen Regel oben, je Stufe ein Hinweis), `"filled"` oder `"all"`; Ausgabe als Tabelle mit `date`, einer Spalte je Kursspalte und dem Attribut `filled` (Verkettung). Jeder nicht endliche Wert beendet einen Abschnitt (NA, danach neu anlaufen); Ausgaben endlich oder NA; nur NA im Ergebnis mit Hinweis (nur wenn kein Abschnitt den Anlauf erreicht). Gleitende Summen: ein Fenster nur aus Nullen ergibt genau 0, nach einem Überlauf rechnet die Summe ab dem ersten endlichen Fenster wieder; Wilder-Mittel (RSI, ADX) bleiben auch nach langer Zeit ohne Kursänderung stabil. Methodenabhängige Argumente haben den Standard `NULL`, der Wert je Methode steht in der Hilfe (Standardtabelle mit Herkunft): der Wert des Erfinders, fehlt er, der Standard von TTR, sonst von TA-Lib, sonst eine eigene Festlegung oder Pflicht. Ein gesetztes Argument, das nicht zur Methode passt, ist ein Fehler. Kurse > 0 bzw. ≥ 0, wo die Formel es verlangt. `series_trading_days(data, column)` liefert die Handelstage einer Kursspalte.
- Bausteine und Glättung: `indicator_ma()` mit `method = "sma"`, `"ema"` (Gewicht 2/(n + 1) oder freies `lambda` nach RiskMetrics, Start `"sma"` oder `"first"`), `"wilder"` (Gewicht 1/n, Bit für Bit gleich `method = "ema", lambda = 1 − 1/n`), `"wma"`, `"alma"` (`offset`, `sigma`), `"dema"`, `"tema"`, `"tillson_gd"` (`v`), `"tillson"` (T3 in Tillsons Koeffizientenform mit sechs EMAs, n = 5, v = 0,7), `"hma"`, `"zlema"` (`zlema_form = "integer_lag"` Standard oder `"fractional_lag"` wie TTR) und `"median"`; Standard n = 10 (TTR). `indicator_rolling()` mit `stat = "mean"`, `"max"`, `"var"` (zwei Durchgänge je Fenster, `sample = TRUE` wie TTR), `"sum"`, `"min"`, `"range"`, `"sd"`, `"zscore"` (n und `sample` Pflicht) und `"wilder_sum"`, `cumulative = TRUE` für `"sum"`, `"mean"`, `"min"`, `"max"` (bei Überlauf NA). `indicator_quantile()`: gleitender Median (wie R `median`), Quantil Art 7 (wie R `quantile`), MAD (wie R `mad`) und Perzentilrang mit `ties = "half"`/`"below"` und `current = "include"`/`"exclude"` (Connors); kleine Fenster über ein sortiertes Fenster, große über einen Fenwick-Baum über die Ränge (O(log m) je Schritt), beide Bit für Bit gleich. `indicator_correlation()`: Pearson bzw. Kovarianz gegen eine Vergleichsreihe `y` (Handelstage bei Tabellen: Schnitt von Kursspalte und `y`). `indicator_regression()`: gleitende Regression gegen die Zeit oder gegen `y` mit `output = "value"`, `"forecast"`, `"angle"`, `"t"`, `"slope"`, `"intercept"`, `"r2"`, `"cor"` (Ehlers' CTI) und `"clenow"` (`expm1(ppy · b) · R²` auf log x, n = 90 eigene Festlegung); `log = TRUE`; `"t"` bei einer Reststreuung im Rundungsrauschen NA.
- Trend, Regime, Drawdown: `indicator_sar()` (Parabolic SAR nach Wilder auf Schlusskursen, 0,02/0,02/0,2, Start nach TA-Lib/MetaStock, Umkehr auch bei Gleichheit, Faktor korrekt gerundet), `indicator_ichimoku()` (9/26/52, kausal, ohne Vorverschiebung und ohne Chikou), `indicator_aroon()` (n = 20 wie TTR; bei Gleichstand zählt die jüngste Zeile), `indicator_adx()` (+DI, −DI, DX und ADX nach Wilder auf Schlusskursen, n = 14), `indicator_efficiency()` (`"dreiss"` Choppiness, `"kaufman"` Efficiency Ratio, `"white"` VHF über n + 1 Kurse), `indicator_drawdown()` (`"depth"`, `"duration"`, `"max"`, `"ulcer"`, `"vix_fix"`; `window` für das Hoch, Kurs 0 erlaubt), `indicator_sharpe()` (rollierende Sharpe- bzw. Sortino-Quote, `rf` Pflicht, Formeln wie `result_analysis()`, Fenster ohne Schwankung NA mit Hinweis).
- Momentum, Volatilität, Bänder, Stopps: `indicator_distance()` (Abstand zum gleitenden Mittel als Anteil, Verhältnis oder in Schwankungseinheiten nach Lempérière u. a. 2014), `indicator_macd()` (MACD/APO und PPO, 12/26/9), `indicator_trix()` (als Anteil, 20/9), `indicator_roc()` (Rendite, Log-Rendite, Differenz oder Vorzeichen, `skip`, Rückblick in Handelstagen oder Kalendermonaten), `indicator_rsi()` (Wilder, Cutler, Chande, Ehlers-Laguerre; ohne Kursänderung 50 bzw. 0 wie TA-Lib), `indicator_stochastic()` (%K/%D 14/3/3, Williams %R, StochRSI), `indicator_connors_rsi()` (3/2/100), `indicator_tsi()` (25/13), `indicator_cci()` (20, c = 0,015), `indicator_schaff()` (23/50/10, f = 0,5), `indicator_volatility()` (`"close"`, `"ewma"` λ = 0,94, `"chaikin"`; `output = "percentile"` je Lauf endlicher Werte), `indicator_atr()` (TR, ATR, NATR), `indicator_bands()` (Bollinger, Keltner, Donchian, Hüllkurven mit `lag`), `indicator_stop()` (Chandelier Exit und Supertrend; Umkehr bei Gleichheit nur mit ATR > 0).
- Ehlers-Filter und adaptive Mittel: `indicator_adaptive_ma()` (`"kama"`, `"frama"`, `"mama"` mit `mama`/`fama`, `"ehlers"` Instantaneous Trendline; Ausgabe nach 32 bzw. 63 Zeilen wie TA-Lib), `indicator_filter()` (`"supersmoother"`, `"butterworth"` 2 oder 3 Pole, `"gauss"` 1 bis 4 Pole, `"highpass"`, `"bandpass"`, `"laguerre"`, `"roofing"`, `"decycler"`, `"ultimate"`, `"kalman"` mit `q` Pflicht; Koeffizienten in numerisch stabiler Form, ein konstanter Kurs bleibt Bit für Bit konstant), `indicator_trend_mode()` (Hilbert-Trendmodus nach TA-Lib `HT_TRENDMODE`), `indicator_cog()` (Center of Gravity, n = 10).
- Persistenz, Varianzquotient, Turbulenz: `indicator_persistence()` (rollierender Skalenexponent über n = 504 Log-Renditen: `"hurst"` R/S nach Hurst mit der Korrektur von Anis und Lloyd und dem Faktor von Peters, `"peng"` DFA nach Pengs `dfa.c`; Blöcke ohne Schwankung NA mit Hinweis), `indicator_variance_ratio()` (Lo und MacKinlay, n = 252, q = 2, `output = "ratio"`, `"z"` oder `"z_homo"`), `indicator_turbulence()` (Kritzman und Li über n = 2520 Log-Renditen vor dem Tag, mehrere Kursspalten auf gemeinsamen Handelstagen, `per_asset = TRUE` nach Kinlaw und Turkington; fast kollineare Spalten über die QR-Zerlegung genau, gegen 300 Bit bei 1 − cor = 2e-14 relativ 9e-9).
- Signale: `signal_threshold()` (Pegel-Signal mit Kauf- und Verkaufsschwelle, Richtung aus `buy < sell` bzw. `buy > sell`) und `signal_cross()` (Pegel `x` gegen `y` mit Band relativ zu |y|; für y ≥ 0 dieselbe Rechnung wie `signal_crossover()`; mit Tabelle gilt der Vergleich Zeile für Zeile, auch gegen eine Spalte `y`, die sich selten ändert, `lag` zählt Handelstage von `column`; `signal_cross(x, y = indicator_ma(x, n))` ist auf endlichen Werten gleich `signal_sma(x, n)`). `signal_sma`, `signal_ema`, `signal_crossover`, `signal_momentum`, `signal_drawdown` und `signal_volatility` nehmen `trading` (Handelstage zu einem Vektor, z. B. aus `series_trading_days`) oder `data` mit `column` (Tabelle, auch als erstes Argument: `signal_sma(d, 20, column = "a")`); dann zählen Fenster, `lag` und Renditen in Handelstagen, an den übrigen Zeilen gilt das Signal des vorigen Handelstags; mit `data` kommt `ppy` von `signal_volatility` aus den Handelstagen (mit `trading` Pflicht). Ergebnis an den Handelstagen gleich wie mit der Handelstagsreihe. `momentum_score()`: `weights` (Gewichte je Rückblick) und `unit = "days"` (Rückblicke in Handelstagen je Anlage, 1 bis 36525); ohne die neuen Argumente bitgleich.

Neu (übrige):

- Steuertarife je Veranlagungsjahr: `steuertarif_2000.csv` bis `steuertarif_2026.csv` (`inst/extdata/`), mit Fundstellen (BGBl., Fassungsvergleich) und Hinweisen im Kopf; 2000 und 2001 in DM wie im Gesetz, 2000 bis 2003 mit Tabellenstufen und Horner-Zwischenrundung; rückwirkend geänderte Jahre (2009, 2013, 2015, 2022, 2024) in der endgültigen Fassung, der frühere Stand im Kopf; § 32c EStG (2007) nicht abgebildet; 2001 bis 2003 ohne unabhängigen Vergleich mit veröffentlichten Beträgen (Hinweis in den Dateien). Die 42 Vergleichswerte der Recherche (amtliche Grundtabelle 2000, lohn-info.de, finanz.de) stimmen. `steuertarif.csv` bleibt als Kopie der neuesten Datei.
- `tax_tariff(file = NULL, year = NULL)`: wählt die mitgelieferte Datei eines Veranlagungsjahres (2000 bis 2026); `file` und `year` schließen sich aus („tax_tariff: file und year schließen sich aus; …“). Ohne beides gilt wie bisher der neueste Tarif (ab VZ 2026, Zonen und Soli unverändert; Pfad jetzt `steuertarif_2026.csv`).
- Tarifdatei: neue Zeilen `waehrung,<Kurs>,,,,,` (Tarifwährung, Einheiten je EUR, z. B. 1.95583 für DM) und `rundung,<Stufe>,<Zuschlag>,,<Stellen>,,` (Tabellenstufen nach § 32a Abs. 2, 3 EStG bis 2003), je höchstens eine, mit Prüfung (Kurs > 0, Stufe ganz >= 1, Zuschlag ganz von 0 bis Stufe - 1, Stellen leer oder 0 bis 6, Zonengrenzen Vielfache der Stufe) und eigenen Meldungen. Rechnung: zvE in EUR mal Kurs, auf volle Einheiten und auf die Stufe abgerundet, plus Zuschlag; Zwischenergebnisse a·u und (a·u + b)·u auf die Stellen gekürzt; ESt und Soli in der Tarifwährung abgerundet und in EUR ungerundet zurückgerechnet; Kirchensteuer und Günstigerprüfung mit der ESt in EUR. Im Kern `core/tariff_core_impl.h` (vier weitere Parameter, nur bei diesen Zeilen), damit in `simulation()` und `withdrawal_simulation()`. Dateien ohne die Zeilen gelten unverändert (Kataloge `engine` und `entnahme` unverändert); SimLev bis 1.6.5 lehnt Dateien mit ihnen ab.
- `tax_tariff_compare(x, y, income = c(20000, 50000, 100000))`: zwei Tarife (Jahr, Dateipfad oder Objekt aus `tax_tariff()`) gegenüberstellen: Grundfreibetrag, Spitzensteuersatz, Soli-Freigrenze und für `income` ESt, Soli, Differenz, Durchschnitts- und Grenzsteuersatz (Klasse `SimLevTaxTariffCompare`, Tabelle `table`).
- `portfolio_rolling(periods = )`: Fensterlänge als Zahl der Perioden von `frequency` (ganze Zahl >= 2, z. B. 26 Wochen oder 18 Monate) statt in ganzen Jahren. Das Fenster umfasst die letzten `periods` Renditen bis zum Termin (vom `periods`-ten Periodenende vor dem Termin an; Periodenende = letzte Zeile einer ISO-Woche bzw. eines Monats, bei `"day"` jeder gemeinsame Handelstag); Entscheidungstermine erst, wenn so viele Perioden vorliegen. Schließt `window` aus (`window` dann nur mit dem Standard 3, sonst Fehler „portfolio_rolling: window und periods schließen einander aus; …“). Standard `periods = NULL`: bitgleich wie bisher.
- `copula_fit()`: neue Familien `joe` (Joe 2014, θ ≥ 1), `galambos` (Galambos 1975, δ > 0), `tawn1` und `tawn2` (asymmetrisches logistisches Modell nach Tawn 1988 mit θ ≥ 1 und ψ ∈ [0, 1]: bei `tawn1` nimmt die erste Reihe nur zum Anteil ψ an gemeinsamen Extremen teil, bei `tawn2` die zweite; ψ = 1 ist Gumbel), je mit Rotation `_90`, `_180`, `_270`. Spalten wie bisher: `par1` = θ bzw. δ, `par2` = ψ bei Tawn (sonst `NA`); Tail-Koeffizienten Joe λ_U = 2 − 2^(1/θ), Galambos 2^(−1/δ), Tawn ψ + 1 − (ψ^θ + 1)^(1/θ) (bei `_180` als λ_L). Schätzung: Joe in log(θ − 1) und Galambos in log δ mit Brent wie die übrigen Familien (Suchbereich bis 61 bzw. 60), Tawn mit projiziertem BFGS in (log(θ − 1), ψ) mit ψ ≥ 0,05 (darunter passt sich die Tawn-Copula bei schwacher Abhängigkeit an einzelne Randbeobachtungen an und gewann unecht den AIC-Vergleich) und zwei Starts aus der Gumbel-Copula derselben Rotation; Randhinweis auch für diese Familien. `criterion = c("aic", "bic")` (neues letztes Argument): Sortierung nach AIC (Standard, wie bisher) oder BIC. `families = "all"` (allein) steht für die Standardliste.
- `copula_vine_fit(x, assets = NULL, families = NULL, structure = c("rvine", "cvine", "dvine"), truncation = NULL, criterion = c("aic", "bic"), independence = NULL, order = NULL, frequency = c("week", "day", "month"))`: reguläre Vine-Copula (Paar-Copula-Konstruktion nach Aas et al. 2009) an zwei und mehr Reihen (Kurse mit `date` oder fertige Renditetabelle wie `scenario_copula()`; Pseudo-Beobachtungen Rang / (n + 1), mindestens 20 Zeilen). Baumwahl: R-Vine (Standard) nach Dißmann et al. (2013) als maximaler Spannbaum über |Kendalls τ| je Baum (Kruskal), C-Vine mit der Wurzel größter Summe |τ| (Czado, Schepsmeier & Min 2012) oder vorgegebener Wurzelfolge, D-Vine mit dem Pfad größter Summe |τ| (exakt nach Held & Karp bis 15 Reihen, darüber genähert mit Hinweis) oder vorgegebenem Pfad (`order`). Schätzung sequentiell Baum für Baum; je Paar wählt das Kriterium (AIC Standard, BIC wählbar) unter den Familien von `copula_fit()` und der Unabhängigkeits-Copula, die immer Kandidat ist. Ein Familienname ohne Rotation steht hier für alle zum Vorzeichen von τ des Paars passenden Drehungen, `"_0"`/`"_90"`/`"_180"`/`"_270"` für genau diese (in `copula_fit()` gelten Namen weiter wörtlich). Optional Kürzung (`truncation`, Brechmann, Czado & Aas 2012) und Unabhängigkeitstest je Paar (`independence`, Genest & Favre 2007); Standard ohne beides. Gleichstände in fester Reihenfolge, Ergebnis unabhängig von der Zahl der Threads. Ergebnis Klasse `SimLevVine` mit R-Vine-Matrix, Ziehreihenfolge, Tabelle `pairs` je Paar (Baum, Reihen, Bedingung, Familie, Parameter, τ, Log-Likelihood, AIC, BIC, Tail-Koeffizienten) und Gesamtwerten; `print` (Kopf und Baum 1) und `summary` (alle Bäume). Laufzeiten für 10 Reihen in der Hilfe (siehe „Intern, Bau, Doku und Tests“); 10⁴ Szenarien aus einer angepassten Vine mit 10 Reihen 0,24 s (einzelne Messung während der Entwicklung; rvinecopulib 1,6 s, VineCopula 2,1 s).
- `scenario_copula(…, families = NULL, structure = NULL, truncation = NULL, criterion = c("aic", "bic"), independence = NULL, copula = NULL)` (neue letzte Argumente): mit `families`, `structure` oder `copula` Szenarien aus einer Paar-Copula (zwei Reihen) bzw. Vine-Copula (ab drei Reihen, Standard R-Vine), Simulation über die inverse Rosenblatt-Transformation; `copula = <copula_vine_fit()-Ergebnis>` verwendet eine fertige Anpassung (für mehrere Stress-Fälle). `stress` mit Vine: die Stress-Reihe mit dem schmalsten Band steht vorn in der Ziehreihenfolge und wird gleichverteilt im Band gezogen (keine Verwerfung, genau `n` Ziehungen), weitere Stress-Reihen so früh wie möglich, verworfen wird, sobald eine ihr Band verfehlt; das Modell hängt nicht von `stress` ab. Ohne die neuen Angaben rechnet die Funktion Bit für Bit wie bis 1.6.5. `copula` im Ergebnis: `family` = Struktur bzw. Name der Paar-Copula, `correlation` = sin(πτ/2), `df` = `NA`, dazu `vine` bzw. bei zwei Reihen `pair` und `criterion`; `print` zeigt z. B. „Copula: R-Vine, 6 Reihen, 15 Paare (6 frank, 4 independence, …), Kriterium AIC“.
- Neue Meldungen der neuen Funktionen und Argumente (Tabelle `eingabe`): Indikatoren (u. a. Faktoren des SAR, schnell < langsam, `skip` < `n`, Kalendermonate nur mit Tabelle, KAMA `fast` ≤ `slow`, FRAMA mit geradem `n`, Bandpass `bandwidth` < `period` / 8, q < n, n größer als die Zahl der Spalten; ganzzahlige Argumente mit oberer Grenze melden den ganzen Bereich), Signale (Schwellen verschieden, Gewichte), Tarifdateien (`waehrung`, `rundung`), Vine-Copula (unbekannte Familie bzw. `"all"` mit weiteren Namen, `truncation`, `independence`, `order`, weniger als zwei Reihen, weniger als 20 Zeilen, konstante Reihe; in `scenario_copula()` `family` zusammen mit den neuen Angaben, `copula` kein `SimLevVine`, `assets` passen nicht zu `copula`; Hinweise: Parameter am Rand des Suchbereichs, genäherter D-Vine-Pfad, Trefferquote bei mehreren Stress-Reihen, nicht ausiterierte Umkehrung der h-Funktion). Beispiel: `copula_vine_fit(d, structure = "dvine", order = c("a", "b", "c"))` bei vier Reihen: „copula_vine_fit: order muss jede der 4 Reihen genau einmal nennen (a, b, c, e).“

Schneller (Ergebnisse bitgleich, soweit nicht oben genannt):

- Messungen der Pakete (Median, vorher → nachher; die Maschine war dabei teils durch einen zweiten Lauf belastet):
  - Optimierung (R, 25 Anlagen, 120 Wochen, Last 2): `min_variance` 2 → 1 ms, `portfolio_frontier` (40 Punkte) 17 → 4 ms, `min_cvar` 61 → 2 ms (1 000 Wochen 363 → 9 ms), `min_cdar` 35 → 4 ms (1 000 Wochen 201 → 45 ms), `max_sharpe` mit dem neuen QP-Verfahren 14 → 4 ms, `max_diversification` 19 → 4 ms, `resample = 200` mit `max_sharpe` (10 Anlagen) 1,02 → 0,40 s. Als ein exaktes Programm danach (Last rund 1): `max_sharpe` 5,22 → 1,08 ms, `max_diversification` 4,68 → 0,98 ms, `resample = 200` mit `max_sharpe` (10 Anlagen, 260 Wochen) 0,332 → 0,021 s, mit `max_diversification` 0,398 → 0,029 s, `portfolio_rolling(method = "max_sharpe")` (10 Anlagen, 8 Jahre täglich, Fenster 3 Jahre, monatlich) 0,133 → 0,043 s, mit `max_diversification` 0,133 → 0,026 s. Das Programm allein (25 Anlagen) braucht 35 µs (quadprog mit derselben Transformation 60 µs).
  - `quantile_regression()` n = 5 521, p = 3: τ = 0,05 0,152 → 0,004 s, τ = 0,5 0,099 → 0,006 s (quantreg br 0,013 bzw. 0,018 s, fn 0,021 s); n = 110 420: 2,71 → 0,18 s.
  - Kendalls Tau-b nur noch einmal im Kern (`kendall_tau_core` ruft `slc_kendall_tau_b`): 200 000 Werte 89 → 82 ms, Bit für Bit gleich.
  - Indikatoren (Wege neu in 1.6.6, gegenüber ihrem ersten Stand): gleitende Ordnungsstatistiken über ein sortiertes Fenster bei kleinen Fenstern (Median und Quantil bis n = 512, MAD bis 2048, Perzentilrang bis 64), R, 200 000 Zeilen: Median n = 5 33 → 6 ms, n = 50 30 → 12 ms, n = 500 29 → 23 ms; Quantil n = 20 29 → 12 ms; MAD n = 20 70 → 21 ms, n = 2000 118 → 59 ms; Perzentilrang n = 20 20 → 15 ms; Python Median n = 5 24,9 → 6,5 ms, Julia 51,8 → 8,2 ms, MAD n = 2000 Julia 265 → 67 ms. Hüllen ohne Mehrfachkopien großer Reihen: R `indicator_ma(x, n = 20)` mit 1e6 Zeilen 43 → 12 ms; Python 16,9 → 15,8 ms, Speicherspitze 24 → 16 MB; Julia 20,6 → 16,5 ms, 24 → 16 MB je Aufruf. Hurst und DFA rechnen je Zeile nur die Blöcke bzw. Boxen, die dort enden (R, 10⁵ Zeilen, n = 504: Hurst 1,34 → 0,43 s, DFA 6,51 → 1,00 s; 10⁶ Zeilen 3,8 s bzw. 9,5 s); die Turbulenz mit kompensierten gleitenden Summen und Cholesky, 10⁵ Zeilen mit fünf Spalten 7,32 → 0,12 s (10⁶: 0,77 s). Julia: Datumsprüfung der Tabellenwege in einer Funktion mit festem Typ (100 000 Zeilen: `signal_sma(data = , column = )` 32,5 → 11,7 ms, `indicator_ma` mit Tabelle 42,2 → 14,3 ms, `momentum_score(unit = "days")` 47,5 → 23,9 ms); `trading` als Wahrheitswerte mit festem Typ ohne Prüfung je Wert (`signal_sma(x; trading = …)` 10,5 → 5,0 ms); Rückgabetyp der `indicator_*` fest `Union{Vector{Float64},RFrame}` (Schleife über 1e6 Werte nach `indicator_ma` 191 → 17 ms). Python: `chk_col_nofactor` prüft nur die eine Spalte (300 Zeilen: `signal_sma(data = , column = )` 0,44 → 0,32 ms, `indicator_ma` mit Tabelle 0,78 → 0,63 ms). Studien: der Kalendertagshinweis kostete je Signalaufruf knapp das Doppelte (133 statt 70 µs bei 2 000 Zeilen) und kommt jetzt einmal mit Anzahl.
  - Julia, erster Aufruf: Vorkompilier-Anweisungen für die in 1.6.5 neuen Wege (`Printf.format` der Blocklängen-Meldung bei `"auto"`, Base-Methoden des Studienkerns, `collect` einer Renditematrix in `withdrawal_simulation()`); die Phasen 1 und 2 von `simulation()` sind eine eigene Funktion statt einer Closure, die je Kombination der Argumenttypen neu übersetzt wurde. Danach deckt die Vorkompilier-Arbeitslast alle exportierten Funktionen ab (neue Datei `precompile_alle.jl`), mit den üblichen Eingangsformen (Tabelle mit `date`, Vektor `Float64` und `Int`, Matrix bzw. `NamedMat`, `RList`), jeder Auswahl mit eigenem Weg (Methoden der Indikatoren und Filter, `trading_days`, Signale mit `trading` und mit `data` + `column`, Bootstrap-Verfahren, Entnahmeregeln und Horizonte, Optimierer und Kovarianzen, Steuertarife aller Jahre und `tax_tariff_compare`) und mit der Ausgabe, wie sie beim Anwender entsteht (`print`/`println`, `display` im Skript, Anzeige im REPL, `r_summary`, `r_plot`; Standardausgabe Terminal und Datei); die Druck-, summary- und plot-Methoden der Untermodule werden dafür beim Vorkompilieren registriert (bis 1.6.5 fehlten die Druckfunktionen der Ergebnisse darum ganz im Cache), was nur über Laufzeit-Dispatch erreicht wird, steht in `precompile_statements.jl`, die Vine-Copulas und die neuen Copula-Familien laufen als eigener Schritt mit. Erster Aufruf im Terminal, frischer Prozess, Median aus 3 Prozessen, Summe über 204 Fälle (je Export ein Fall), gegenüber dem Stand vor der vollständigen Arbeitslast: Aufruf 210 → 22,5 s, `print` 66 → 3,4 s, `display` 89 → 5,4 s; erster Aufruf mit `display` über 1 s bisher in 117 der 204 Fälle, jetzt in keinem. Beispiele: `simulation()` 1,83 → 0,32 s, `bootstrap_study()` 2,45 → 0,51 s, `param_search()` 3,08 → 0,70 s; erster `print` einer Studie 3,60 → 0,03 s; `scenario_copula` nur mit `structure` 2,26 → 0,68 s.
- Laufzeit gegenüber 1.6.5 (`tests/werkzeuge/bench/run.py` auf der ruhigen Entwicklungsmaschine, je Lauf ein frischer Prozess, ein Faden; fünf Runden mit 1.6.5 und 1.6.6 abwechselnd, je Aufgabe Median der Rundenmediane aus je 3 Läufen; genannt nur Unterschiede, deren Rundenspannen sich nicht überlappen): `portfolio_optimize(method = "min_cvar")` mit 4 Anlagen (T6) R 93 → 5 ms (−95 %), Python 91,7 → 6,5 ms (−93 %), Julia 87,8 → 3,5 ms (−96 %); `max_sharpe` mit `resample = 200` (T6r) R 373 → 23 ms (−94 %), Python 404 → 51,2 ms (−87 %), Julia 92,0 → 19,5 ms (−79 %); `max_sharpe` (T6s) Python 6,2 → 3,8 ms (−39 %), Julia 1,7 → 1,3 ms (−24 %), R 4 → 4 ms; `quantile_regression()` mit n = 5 000, τ = 0,05 (T11) R 10 → 3 ms (−70 %), Python 9,1 → 2,5 ms (−73 %), Julia 10,6 → 4,4 ms (−58 %). Julia, erster Aufruf im frischen Prozess: `bootstrap()` (T1) 92 → 50 ms, mit `"auto"` (T1a) 121 → 42 ms, `bootstrap_study()` mit Steuer und Rebalancing (T3s) 442 → 268 ms, `withdrawal_simulation()` (T4) 61 → 44 ms, mit Steuern (T4s) 71 → 21 ms, mit Tarifweg (T4t) 295 → 174 ms, `withdrawal_max_rate()` (T4m) 1,01 s → 216 ms, `dependence_analysis()` (T5) 44 → 25 ms, `min_cvar` (T6) 186 → 42 ms, `bootstrap_pooled()` (T9) 1,66 s → 677 ms, `signal_combine()` (T10) 312 → 11,8 ms, `quantile_regression()` (T11) 583 → 96 ms, `scenario_copula()` (T16) 234 → 113 ms. Neue Funktionen (nur 1.6.6): `indicator_ma(x, n = 20)` mit 10^6 Zeilen (T13) R 13 ms, Python 7,9 ms, Julia 15,1 ms; gleitender Median `indicator_quantile(n = 20)` mit 200 000 Zeilen (T14) R 13 ms, Python 11,8 ms, Julia 13,0 ms; `copula_vine_fit()` mit 4 Anlagen, Wochenrenditen aus 20 Jahren, Standardliste (T15) R 501 ms, Python 476 ms, Julia 475 ms. Alle übrigen Aufgaben innerhalb der Streuung.

Langsamer:

- `signal_sma()` mit einem Vektor von 10^6 Zeilen (T12, über den Indikatorkern): R 18 → 31 ms (+72 %), Python 9,8 → 14,1 ms (+44 %); Julia innerhalb der Streuung (45,9 → 42,5 ms). Ursache nicht untersucht.
- Julia: `using SimLev` 820 → 1 010 ms (+24 %, Messung gegen 1.6.5) durch die vollständige Vorkompilier-Arbeitslast; das Vorkompilieren (einmal je Installation und Update) dauert etwa 4 min länger (Messung während der Entwicklung 337–370 → 591–668 s), der Cache wächst von 132–135 auf 197–203 MB.
- `copula_fit()` mit der Standardliste (15 statt 7 Familien) je Paar (R, Median aus 7 Läufen, zwei Runden): n = 500 0,055 → 0,079 s (+43 %), n = 2 500 0,223 → 0,378 s (+69 %; Python 0,33 s). Die t-Copula bleibt der größte Posten; Tawn kostet je Familie und Rotation rund 70 ms bei n = 2 500. Damit auch `dependence_analysis(copulas = TRUE)`.

Entfallen:

- Meldungstabelle: 31 Schlüssel ohne Aufrufer (u. a. `a.m_num_5` bis `_8`, `a.m_tax_tariff`, `a.m_tax_tariff_read_6`, `_7`, `c.m_copula_fit_2`, `c.m_plot_method`) und die Detailcodes 222/223 („Restverteilung … aus dem Rebalancing-Topf“) samt Druckzweigen. Doppelte Vorlagen zusammengeführt: R nutzt die vollen Vorlagen `b1.m_frac_4`, `a.m_is_private`, `m.tax_rates_2` wie Python und Julia. Texte unverändert.
- Tote Engine-Hülle entfernt (R `.sim_engine_run`, Python `_sim_engine_run`, Julia `_sim_engine_run!`; seit dem Studienkern ohne Aufrufer), dazu ungenutzte Hilfen und Importe in Python (`_of_near_eq`, `_p_adjust`, `_ps_same`, `_rsum`, `_apply_sd`) und Julia (`_of_near_eq`, `_pmax`, `_eigvals_sym`). Die Lot-Tabelle von `sell_count` entsteht je Aufruf (die Wiederverwendung für die drei Gebührennäherungen entfällt mit ihnen). Ergebnisse, Meldungen und Schnittstelle unverändert.
- Dateien: `r/man/figures/` entfällt; Logo, `README-ansparphase.png` und die Dashboard-Bilder von Python und Julia liegen jetzt in `assets/` (gelöscht bzw. verschoben: `r/man/figures/logo.png`, `r/man/figures/README-ansparphase.png`, `python/examples/dashboard-python.png`, `julia/examples/dashboard-julia.png`).

Intern, Bau, Doku und Tests:

- Kern: Indikatorbibliothek `core/indicator_core_impl.h` mit den Familien `indicator_roll.h`, `indicator_rec.h`, `indicator_stat.h` (Ordnungsstruktur, Momente), `indicator_trend.h`, `indicator_state.h`, `indicator_mom.h`, `indicator_vol.h`, `indicator_ehlers.h` und `indicator_persist.h`; Beschreibungstabelle `core/indikatoren.tsv` mit Generator `core/gen_indikatoren.py` (Kennzahlen, Parameterplätze, Standards und Bereiche je Methode in `core/indicator_ids.h`, Spezifikationen der drei Sprachen, Standardtabellen der Hilfe, Prüfung der Signaturen; `core/sync.py --check` prüft alles). Hüllen `r/src/indicator_core.cpp`, `python/src/_ext_indicator.cpp`, C-ABI `simlev_c_ind_mask`/`simlev_c_indicator` für Julia; Sprachdateien `indicators*.R/.py/.jl`. Der Indikatorkern prüft Tagesnummern und ganzzahlige Parameter selbst. SMA und EMA der Signale (`signal_sma`, `signal_ema`, `signal_crossover`) rechnen über den Indikatorkern (bitgleich belegt an 400 Zufallsreihen mit NA, NaN, ±Inf und gerundeten Kursen; mit unendlichen Kursen rechnet die EMA wie bisher). `momentum_score()`: `sl_mom_score_w` und `sl_mom_score_td` in `core/slc_prep.cpp`.
- Kern: Copulas `core/slc_cop.h`, `core/slc_cop.cpp` (alle zehn Familien mit Rotationen: Log-Dichte, Verteilung, h-Funktionen und ihre Umkehrung, Kendalls τ und zurück mit adaptiver Gauß-Legendre-Quadratur, Tail-Koeffizienten, Anpassung, Auswahl nach AIC/BIC, Unabhängigkeitstest nach Genest und Favre 2007; stabile Auswertung im Logarithmus, auch der h-Funktionen und Verteilungen am Rand (Clayton bei starker Abhängigkeit, Frank ohne Auslöschung), h-Funktionen auf [0, 1] begrenzt, gegen 400 bzw. 2000 Stellen höchstens 5e-15 relativ; die fünf alten Familien rechnen in `copula_fit` weiter auf dem bisherigen Weg) und Vine `core/slc_vine.h`, `core/slc_vine.cpp` (Baumwahl, sequentielle Schätzung mit den Aufgaben Kante × Familie dynamisch auf Threads, R-Vine-Matrix, Ziehreihenfolge mit Stress, blockweise Simulation); Hüllen `r/src/cop_r.cpp`, `python/src/_ext_slc_cop.cpp`, `julia/src/slib_cop.jl`, Sprachdateien `vine.R/.py/.jl`. Kendalls Tau-b nur einmal im Kern.
- Kern: `core/research_core_impl.h` mit Goldfarb-Idnani als Vorlage `qp_gi_core` (Box-Simplex und Nebenbedingungen der Transformation), `qp_max_ratio`, `BkLp` (revidiertes Simplex-Verfahren mit beschränkten Variablen und GUB-Mengen) für `min_cvar_core`/`min_cdar_core`, `quantile_reg_core` mit direktem Austausch, Kernvarianz der SPA; `core/slc_garch.cpp` (Startfamilien), `core/slc_msgarch.cpp` (Untergrenze, Zusatzstarts); `core/engine_core_impl.h` (Verkaufsstückzahl geschlossen, Grenzen relativ zum Depotwert); `core/tariff_core_impl.h` (Tarifwährung, Tabellenstufen); `core/evaluate_core_impl.h` (Kennzahlen über Tage ohne aufgefüllten Wert). Öffentliche Kernfunktionen sonst unverändert.
- Python und Julia, RExpr: `parse_r`/`eval_r` mit `kurz` (Kurzform des Kontexts für die Bedingungstexte von SimLev); ohne `kurz` bleibt der Kontext wie R (Tests gegen R `parse()`).
- Julia: `precompile_vine.jl` läuft als Schritt `vine` der Arbeitslast; `tests/werkzeuge/precompile_check.jl` prüft die ganze Arbeitslast und meldet Untermodule mit `__init__`, die beim Vorkompilieren nicht registriert würden; `SIMLEV_SKIP_PRECOMPILE_EXT=1` schaltet die Erweiterungen ab. Die Vorlage des Studienkerns hält den Ausgabestrom als `Ref{IO}`.
- Doku: Haupt-README mit Abschnitt „Abläufe auf einen Blick“ (Flussdiagramm der Abläufe und ihrer Funktionen in Gruppen) und Ausblick auf 1.6.6. Beispielcode in README, Unter-READMEs, Vignette und Tutorials mit englischen selbst definierten Namen, in R, Python und Julia gleich (z. B. `anspar` → `savings_phase`, `zeige` → `show_values`, `entnahme` → `withdraw`, `klassisch` → `classic`, `steuer` → `taxes`); Kommentare und Text bleiben deutsch, ebenso die Spaltennamen der Beispieldaten (`AKTIEN` usw.). Ausgaben (`tests/werkzeuge/doku/beispiele.py --write`), die Abbildung des Haupt-README (`bilder.py`) und die Dashboard-Bilder der Python- und Julia-Tutorials (aus den Schnellstart-Skripten) sind neu erzeugt; die Zahlen im Text folgen ihnen und ändern sich durch die Berichtigungen von 1.6.6. Julia: README und DEVELOPING nennen für das Vorkompilieren auf zwei Kernen rund 10 min, DEVELOPING die Messung von 1.6.6 (Vorkompilieren 591–668 s, Cache 197–203 MB, `using SimLev` 1,25–1,48 s); `examples/schnellstart.jl` schreibt `quickstart_dashboard.svg`.
- Hilfe: berichtigt bei `signal_*` (Fenster zählen Handelstage, mit einem Vektor alle Zeilen bzw. die Handelstage aus `trading`; `indicator_ma` „Unterschied zu `signal_*`“), `sharpe_haircut()` (Standard t-Verteilung mit T − 1 Freiheitsgraden seit 1.6.5) und `sharpe_deflated()` (Standard exakter Erwartungswert des Maximums, `sr0` annualisiert). Ergänzt: `result_analysis()` (Formeln von VaR, CVaR und der Benchmark-Kennzahlen), `scenario_risk()` und `portfolio_optimize()` (CVaR nach Rockafellar & Uryasev, Verfahren der quadratischen und linearen Programme, `"gerber"`/`"gerber_a1"`, `cvar_coarse`, `max_sharpe`/`max_diversification` mit Transformation und Rückfall), `portfolio_optimize(cov = "ledoit_wolf")` (Faktor T/(T − 1)), `bootstrap_block_length()` (Lagfenster m̂ wie in Pattons Code), `bootstrap`/`bootstrap_study` (Zusatzstarts GARCH/GJR, Untergrenze MS-GARCH), `quantile_regression` (Ablauf, `tol`/`maxit`), `overfit_reality_check` (Studentisierung), `sharpe_probabilistic()`/`sharpe_min_track_record()` (Schätzer von Schiefe und Wölbung), Indikatoren (Laufzeit der Kerne, die je Fenster neu rechnen; Schwellen der Hinweise; `indicator_aroon` Standard 20 wie TTR, verbreitet genannt 25; `indicator_quantile` Standards aus TA-Lib, Rechenart nicht; `indicator_sar` wechselt auf flachen Abschnitten in jeder Zeile die Richtung; Grundkosten von rund 30 µs je Aufruf in Julia), `copula_fit()` (Suchgrenze 60), `copula_vine_fit()` (Mindestzahl 20 Zeilen, Laufzeiten für 10 Reihen: 500 Zeilen 3,8 s mit einem Thread, 2,0 s mit zwei; 2 500 Zeilen 17,4 s bzw. 8,6 s; nur Gauß, t, Clayton, Gumbel, Frank 12,0 s bzw. 6,6 s; Median aus drei Läufen, zwei Kerne, R), `tactical_rotation`/`portfolio_optimize` mit `inverse_vol` (beide Rechenweisen), `signal_*` (Herkunft der Standardwerte 200, 50/200, 250, 20/10, 20/25), `simulation(tax_tariff = NULL)` (neueste Datei `steuertarif_<VZ>.csv`). Hilfeseiten aller Indikatoren mit Standardtabelle und Herkunft. R: `tools::checkRd` ist auf allen Hilfeseiten ohne Befund (`\encoding{UTF-8}` auf den 39 Seiten mit Umlauten); die roxygen-Kommentare der geänderten Absätze sind von Hand mitgezogen, `roxygenise()` wurde nicht ausgeführt (es würde wegen älterer, nur in den Rd-Seiten ergänzter Absätze 57 Seiten ändern); ein `%` im Rd-Text von `portfolio_optimize` maskiert (der Rest der Zeile fehlte in der Hilfe).
- Keine Verweise auf die Entwicklung: Kommentare, Hilfe, Docstrings, NEWS, `LITERATUR.md`, `DEVELOPING.md`, die Beschreibung der Schnittstellenänderungen, die mitgelieferten Tarifdateien und die Testbeschreibungen nennen keine Nummern von Entwicklungsentscheidungen und keine Paket-, Runden- oder Befundkennungen; wo der Verweis die Begründung trug, steht sie im Text. In den Standardtabellen der Indikatoren heißt ein von SimLev festgelegter Standard „eigene Festlegung“. Rechnung, Ergebnisse, Meldungen und Schnittstelle dadurch unverändert (Tokenvergleich des Codes).
- Orakel (nur Entwicklung): Indikatoren gegen TTR 0.24.4.1, TA-Lib 0.8.3, pracma und Basis-R (`tests/werkzeuge/indikatoren/`, Toleranzen und Ausnahmeliste); Copulas gegen pyvinecopulib 1.0.1, evd 2.3-7.1 und `copula::galambosCopula`; Vine gegen VineCopula 2.6.1 und rvinecopulib 1.0.0.1.0 (in allen Proben dieselbe Struktur, Log-Likelihood höchstens 1,3e-4 unter VineCopula bzw. 6e-6 unter rvinecopulib, teils darüber; Simulation gegen `RVineSim`: τ der Stichproben höchstens 0,006 verschieden, Ränder KS ≤ 0,004; Zuordnung der Tawn-Typen: SimLev `tawn1`/`tawn1_180` = VineCopula 104/114, `tawn2`/`tawn2_180` = 204/214, `tawn1_90`/`_270` = 224/234, `tawn2_90`/`_270` = 124/134); Optimierer gegen highs/scipy-HiGHS und quadprog, SPA gegen Python arch.
- Tests: neue Bereiche `indikatoren`, `indikatoren_i3b`, `indikatoren_i3c`, `tarif`, `copula` und `vine`; neue Zufallsfamilien `ind`, `cop` und `vine` im Gleichlauf-Lauf (aktuelles R als Orakel); Referenzkatalog der berührten Bereiche mit R neu erzeugt (u. a. `engine`, `statistik`, `optimierung`, `modelle`, `bootstrap`, `planung`), neue Fälle u. a. zu `portfolio_rolling(periods)`, Regeltexten mit ruhiger Spalte, Syntaxfehlern, Rotation mit Hinweis und ohne Termin, `signal_cross`, Hinweisen; `qreg_warn` ist wieder ein echter Warnfall. Bei Fehlerfällen vergleichen Python (`tests/lib/reftree.py`) und Julia (`tests/lib/faelle.jl`) auch die Warnungen vor dem Abbruch. `tariff_fuzz.R` mit den Tarifen 2000, 2001, 2002 und 2013. Schnittstelle neu eingefroren.
- Messbasis `tests/werkzeuge/bench`: `T1` und `T3` rechnen wieder mit fester Blocklänge `L = 20` (wie bis 1.6.4 der Standard; seit 1.6.5 maßen sie `"auto"`, auf den Bench-Daten L = 2), der Weg `"auto"` ist eine eigene Aufgabe `T1a` bzw. `T3a`; Werte `T1`/`T3` aus Messungen mit 1.6.5 entsprechen `T1a`/`T3a`. Neue Aufgaben `T6s`/`T6r` (`max_sharpe`, auch mit `resample = 200`), `T11` (`quantile_regression`), `T12` (`signal_sma` auf 10^6 Zeilen), `T13` (`indicator_ma`), `T14` (gleitender Median), `T15` (`copula_vine_fit`) und `T16` (`scenario_copula`), Zeile „Daten3:“ mit den Prüfsummen ihrer Eingaben; `T13` bis `T15` entfallen in Ständen vor 1.6.6.
- Referenzablage: Die Zufallsprüfungen (`FUZZ_REF`) vergleichen gegen die neue Ablage von R 1.6.6 (`tests/werkzeuge/gleichlauf/run.py --ref-erzeugen 166` mit einer Bibliothek von R 1.6.6); 1.6.6 hat keinen eigenen Finaltest.

## SimLev 1.6.5

Version (R/Python/Julia). Erweiterungen bestehender Funktionen (neue Argumente, Ausgaben und Hinweise), Berichtigungen aus der Code- und der Mathematikprüfung nach 1.6.4 und aus der Prüfrunde von 1.6.5, ein gemeinsamer Studienkern, Meldungen aus der gemeinsamen Tabelle und ein sauberer Abbruch mit Strg-C. Gültige Eingaben rechnen bitgleich zu 1.6.4, außer bei den Punkten unter „Geändert (Ergebnisse)“ und „Berichtigt“. Ergebnisse ändern sich vor allem bei den Kennzahlen mit Kaufkosten am Starttag (auch in `result_analysis()`), bei Steuerzahlungen aus freiem Geld, beim GARCH- und MS-GARCH-Bootstrap, bei Bootstrap-Verfahren ohne angegebene Blocklänge (jetzt `"auto"`), bei `sharpe_test(method = "bootstrap")`, `sharpe_haircut()`, `sharpe_deflated()`, der Zielvolatilität, `serenity` und `martin_ratio`, bei Kennzahlen ohne Schwankung (NA statt riesiger Werte) und in einzelnen Analysen (Abhängigkeit, Optimierung, Szenarien, Rückrechnung). Öffentliche Schnittstelle (`tests/schnittstelle/CHANGES.md`): neue Argumente `sim_costs(custody_fee)`, `rebalance_trigger(combine)`, `periods` in `withdrawal_simulation()`, `withdrawal_cohorts()` und `bootstrap_pooled()`, `portfolio_optimize(cvar_coarse)`, `tactical_target_volatility(risk, estimator, alpha, lpm_order, lambda, exponent, min_exposure, risk_floor, reference, cushion, cushion_window)`, `overfit_walk_forward(correlation)`, `sharpe_deflated(expected_max)`, `sharpe_haircut(distribution)`, `tactical_rotation(vol_window)`, `overfit_pbo(n_splits, seed)`, `sharpe_test(studentize, kernel, prewhiten)`; neue Ansichten `view_cor()` und `view_rank()` für `scenario_entropy_pooling()`; in `params` von `bootstrap()` die Standardwerte `L`/`block_length = "auto"` und der Eintrag `vol_unit`; eine feste Zahl in `cores` ist der Höchstwert der automatischen Wahl.

Gleichheit der drei Sprachen: Stufenmodell wie in 1.6.4 (bitgleich; Toleranz relativ 1e-12 nur für `summary()` von `simulation()` und `sharpe_probabilistic()`, `tests/lib/toleranz.tsv` unverändert; Druck zeichengleich). Alle Punkte gelten in R, Python und Julia gleich, wo nicht eine Sprache genannt ist; die drei Sprachen rechnen auch in den geänderten Fällen Bit für Bit gleich.

Gewollte Abweichung von R („Richtig vor R“):

- pbeta, pt und qt des Kerns bei kleinem Formparameter (ein Parameter ≤ 1e-3, bei pt/qt df ≤ 2e-3): das kleine Ende entsteht direkt aus der Potenzreihe (DLMF 8.17.7) mit einem ohne Auslöschung gebildeten ln Γ-Verhältnis. Rasterprobe (7 708 geänderte Werte gegen eine Rechnung mit 420 Stellen): größter relativer Fehler 4,5e-15; R 4.3.3 rechnet dort nur die erste Ordnung und liegt bis 1,0e-13 daneben (1.6.4 bis zum Faktor 1e286). Einzelheiten unter „Berichtigt (Kern)“.

Berichtigt (Engine, Kosten, Steuer, Kennzahlen):

- Startkosten zählen: `cagr`, `ttwror`, `twr_index` (erste Stufe W_1 / (start_value + Rate am Starttag)), Drawdowns, alle Renditekennzahlen und `summary()$total_return_twr` beziehen sich auf `start_value` plus Rate am Starttag. Beispiel (fallender Kurs, 545 Tage): `cagr` alt −0.068418 bei Spread 0,2 % und 2 % gleich, neu −0.069044 bzw. −0.074632. `result_analysis()` für ein Ergebnis von `simulation()` rechnet ebenso: Gesamtrendite, CAGR, MWRR, Calmar, UPI und Recovery Factor beziehen sich auf den Startbetrag brutto (`invested[1]`) bzw. den Indexstand 100 vor den Kosten statt auf den Depotwert am Starttag; mit Benchmark folgt `active_return`. Beispiel Spread 2 %, Ordergebühr 100 EUR, Start 10 000 EUR, ohne Einzahlungen: `cagr` 0,155268 → 0,147039 (wie `ttwror`), `mwrr` 0,155268 → 0,147039 (wie `simulation()$cagr`), `total_return` 0,497585 → 0,467929 (wie `summary()$total_return_twr`). Mit Einzahlungen war `mwrr` schon so berechnet; ohne Kaufkosten am Starttag und für Kurs- bzw. Indextabellen bitgleich; `start_value` der Kennzahlen und die Perioden- und Drawdown-Tabellen von `result_analysis()` bleiben beim Depotwert am Starttag. Hilfe zu `total_return_twr` und `result_analysis()` angeglichen.
- Steuern zuerst aus Guthaben: an Zahltagen geht die Sparrate vor der Steuer ein; reicht das Geld des Assets nicht, zahlt das freie Geld der anderen Assets („Zahlung … EUR aus dem Geldbestand von B“), erst dann wird verkauft. Beispiel: Vorabpauschale 32,87 EUR, B hält 10 000 EUR: alt Verkauf 0,37 Stück A mit Mindestgebühr 10 EUR, neu Zahlung aus B.
- `harvest_rule(loss_pot = FALSE)` erntet nicht mehr in Jahren mit Verlusttopf; der Verlusttopf bleibt erhalten (Beispiel 1000 EUR statt 3.5e-8).
- Nach vollständigem Verkauf bleibt kein Rest-Lot von 1e-15 Stück; keine Zeile „Teilzahlung … 0.00 EUR“ mehr in `details`.
- Kauf aus Restgeld per Kaufsignal erst ab 1e-12 des Depotwerts statt bei jedem Betrag über 0: keine Käufe aus reinen Rundungsresten mehr (z. B. 3e-16 Anteile), gleich für kleine und große Depots. Die festen Grenzen beim Startkauf und im Rebalancing (0,005/0,01 EUR) bleiben; deren Ursache, die Reste des Rebalancing-Verkaufs, wird in 1.6.6 behoben.
- Sharpe, Variationskoeffizient, Schiefe und Wölbung: eine Streuung im Rundungsrauschen (höchstens 16 √N ε (1 + max|x|)) gilt als 0; z. B. Festzins-Geldmarkt `sharpe` NA (`zero_volatility`) statt 2.2e13. Die Hilfe zu `zero_volatility` in `undefined_metrics` nennt auch `serenity`.
- `martin_ratio` = (CAGR − risikoloser Zins) / Ulcer Index (bis 1.6.4 ohne Abzug).
- `serenity` ist die Serenity Ratio nach KeyQuant: (CAGR bzw. TTWROR − risikoloser Zins) / (Ulcer Index · Pitfall), Pitfall = CDaR(95 %) / Volatilität p. a.; das Niveau 95 % und die jährliche Rechnung sind eigene Festlegung (Quelle AlternativeSoft, LITERATUR.md). Bis 1.6.4 CAGR / (Ulcer Index · Max Drawdown); Beispiel (fallender Kurs): −7.1022 → −0.0762, mit risk_free = 2: −0.0985. Ohne Schwankung NA (`zero_volatility`).
- `risk_free` als Spalte: fehlende Werte und Zinsen ≤ −100 sind ein Fehler, ebenso eine Zahl ≤ −100.
- `rebalance_trigger()`: Abweichung genau auf der Schwelle löst nicht aus (kleine Toleranz); Referenz 0 wird durch den ersten Wert ≠ 0 ersetzt statt den Auslöser zu sperren; R meldet eine benannte Liste wie Python/Julia.
- `details`: Die Depotgebühr hat einen eigenen Anlass: Verkäufe für sie stehen unter „Depotgebühr:“ (nicht „Steuerereignis:“), die Zahlung aus dem Geld lautet „Zahlung … EUR aus dem Geldbestand von B“. Eine nicht gedeckte Depotgebühr erscheint in der Warnung als offene Gebühr; bei negativem Endwert nennt die Warnung „nicht gedeckte Steuer- oder Gebührenschuld“.
- `index_bond()`: Rentenbarwert über `log1p`/`expm1` ohne Auslöschung bei sehr kleinen Renditen (letzte Bits).
- `series_check()`: Wochen- und Monatsdaten ohne falsche Kalenderlücken, Python ohne numpy-Warnungen, `print(max_issues)` geprüft.
- `tax_tariff()`: Datei mit BOM und Kommentar, nur CR als Zeilenende, NUL-Byte, Felder in Anführungszeichen in allen Sprachen gleich.
- Python: Randfälle von Schiefe und Wölbung (sd nicht endlich) wie R und Julia; Zahl aus Text wie R; benannte Zahlen als `dict` mit `None`; `SimLevWrapperNav` mit Ausgabe und Kopie. Python und Julia: der Merkspeicher des Wrappers erkennt eine geänderte Wrapper-Konfiguration am Inhalt (vorher drei gleiche `cagr` in `param_search`). Julia: der tiefe Vergleich für die Vorlagen des Studienkerns und den Merkspeicher der Fonds-Wrapper hielt verschiedene Symbole (und andere Werte ohne Felder) für gleich; kein Nutzerweg bekannt.

Berichtigt (Bootstrap, Entnahme, Planung):

- GARCH-Bootstrap, erster Tag (Kern): Der erste simulierte Tag hat die unbedingte Varianz (bzw. je Regime) statt einer um den Anteil alpha zu kleinen. Probe 400 Pfade: mittleres eps² am Tag 1 6,05e-5 → 6,56e-5 (Faktor 1,083 = 1 / (1 − alpha)). Betrifft `garch`, `gjr_garch`, die MS-GARCH-Verfahren und die Kopplung weiterer Reihen.
- GARCH-Filter: Nach der ML-Schätzung startet der Filter für Varianzen und Residuen mit derselben Varianz wie die Likelihood (Stichprobenvarianz) statt mit omega / (1 − Persistenz); die Parameter bleiben gleich, die ersten rund 50 Residuen ändern sich leicht. Das wirkt auch auf die erste Stufe von `dependence_dcc()`/`dependence_analysis(dcc = TRUE)`.
- Drift von `ms_ar_garch_m` und `tvtp_ms_garch`: Der Achsenabschnitt je Regime wird nach `phi` und `lambda` (samt ihren Grenzen) neu bestimmt, sodass der bedingte Mittelwert im Regime dem Datenmittel entspricht. Pfadprobe (3000 Tage, 200 Pfade zu 2500 Tagen): Abweichung des Pfadmittels vom Datenmittel +1,14 % bzw. +1,25 % p. a. → −0,34 % bzw. −0,23 % p. a. (im Rahmen des Zufallsfehlers).
- MS-GARCH mit einem Regime unter 10 Tagen: Nur Regime ab 10 Tagen werden auf Mittel 0 und Streuung 1 gebracht; ein kleineres Regime zieht aus allen Tagen, ohne dass alle Residuen erneut normiert werden (bis 1.6.4 hob das die Normierung der anderen Regime auf). Probe (800 Tage, drei Regime mit 601/198/1 Tagen): Residuen der Regime 1 und 2 vorher Mittel −0,018, Streuung 0,866, jetzt 0 und 1. Ohne kleines Regime bitgleich.
- Stationäre Verteilung der Regime (Kern): Start-Regime der MS-GARCH-Pfade, Start des Filters und Verfahren `regime` rechnen die stationäre Verteilung direkt (LU-Zerlegung) statt mit höchstens 1000 bzw. 2000 Potenzschritten. Beispiel Verweilwahrscheinlichkeiten 0,9999/0,999: 0,909 statt 0,773. Übergangsmatrix mit einem Regime ohne Übergang: Gleichverteilung statt NaN.
- ESS-Gittersuche (P04-R13): Die Pfadzahl ist genau `n` (Rest nach größtem Bruchteil; bis 1.6.4 z. B. 199 statt 200); Kombinationen ohne Pfad entfallen mit Hinweis; beim Verfahren `regime` rechnet die ESS mit der Verweildauer der geschätzten Übergangsmatrix der jeweiligen Kombination; Gitterwerte NA/NaN/0 ergeben eine Meldung statt eines Rohfehlers.
- `evt`: Der Momentenschätzer rechnet `scale` aus dem begrenzten `shape`, das Randmittel bleibt das Datenmittel. GPD-Ziehung ohne Sprung an |shape| < 1e-10; `tails` gibt die Wahrscheinlichkeit eines leeren linken Rands der Mitte.
- Rollierende Volatilität (`regime`) mit dem korrigierten Zwei-Durchgangs-Verfahren (Chan, Golub, LeVeque 1983); Ergebnisse in den letzten Stellen anders.
- Blocklänge nach Politis-White: Eingaben mit NaN ergeben wie eine Reihe ohne Schwankung die Blocklänge 1 (bis 1.6.4 R Rohfehler „missing value where TRUE/FALSE needed“, Julia NaN, Python 1).
- `series_shift_return`: Standard-`ppy` bei Renditen (n − 1) / Spanne (10 Jahresrenditen mit Ziel 4 %: 3,59 % → 4,0009 %); Werte ≤ 0, Renditen, die wie einfache Renditen aussehen, und weniger als zwei Werte ergeben eine Meldung; bei Kursen mit Lücken zählt die Spanne vom ersten bis zum letzten vorhandenen Kurs (Probe 2,80 % → 4,0006 %).
- `portfolio_returns`, `bootstrap_pooled`: Eine ganz fehlende Periode ergibt keine Rendite über die Lücke mehr (Hinweis mit Datum); Kurse ≤ 0 oder unendlich am Periodenende sind ein Fehler mit Spalte und Datum.
- `withdrawal_perfect_rate`: Totalverlust im letzten Jahr ergibt ohne `legacy` die endliche PWR (bisher NaN), mit `legacy > 0` NA mit Hinweis (bisher −Inf).
- `.wd_lots`: Fehlbeträge über das wertgrößte Asset hinaus werden bei den nächsten Assets ausgeglichen; Summe der Lots = Startwert, Gruppen lückenlos. `result_index` mit einem Tag und mehreren Assets: eine Zahlung je Tag.
- `planning_lumpsum_vs_dca`: Ein Start zählt, wenn sein Fenster am letzten Datentag endet (genau `horizon` Jahre Daten reichen); ein Vorsprung mit |advantage| ≤ 1e-12 · max(1, |Werte|) ist ein Gleichstand und zählt weder als vorn (`win_rate`, MLSA) noch als hinten (MLSD); Beträge unter 1 in der Anzeige mit allen Stellen. Druck einer Teilmenge (R `x[1:3, ]`, Julia `rows(x, 1:3)`): Kennzahlen aus den vorhandenen Zeilen.
- `planning_goal`: Rasterpunkte relativ näher als 1e-12 an Ziel oder Startwert entfallen (Probe: 237 Warnungen „collapsing to unique 'x' values“ → 0); Beträge ab 2^31 in der Anzeige nicht mehr „NA“.
- `withdrawal_horizon`: Die Anzeige mit `seed = NULL` verbraucht den Zufallszustand nicht mehr.
- `bootstrap_study`: eigene Kennzahlen werden nach Namen zugeordnet; Quantilspalten heißen ohne Rundung (`q02.5`, `q97.5`), doppelte `probs` einmal; die Grafik übergeht Strategien mit weniger als zwei Werten mit Hinweis; verwaiste Zwischendateien in `chunk_dir` werden mit Hinweis entfernt.
- Python: Fehlender Startwert einer Niveau-Reihe heißt „NA“ wie in R und Julia; Bedingung als Funktion in `bootstrap_probability` liest Text und nullbare Spalten wie R `as.logical`; `object`-Spalten mit Zahlen gelten als numerisch. Julia: Wahrheitswert-Matrix gilt in `bootstrap()` als nicht numerisch, Zahlenmatrix mit `missing` als numerisch; `withdrawal_paths` nimmt ein Tupel von Ergebnissen; `r_summary(x, probs)` liest Argumente ohne Namen; Zahlung 0 bei +0 und −0 einmal.
- Python, Julia: Grafik der Entnahme mit Achsenwerten und Einheit wie R.

Berichtigt (Analysen, Optimierung, Szenarien, Grafik):

- Eine einzige Anlage in `inverse_vol`/`risk_parity`: Gewicht 1; Kovarianz mit Überlauf: Meldung.
- `copula_fit()`: Hinweis, wenn ein Schätzwert am Rand des Suchbereichs liegt (Clayton/Gumbel oben, Frank ±60; Gauß- und t-Copula bei 1 − |ρ| ≤ 1e-12, also nahezu vollständiger Abhängigkeit, wo die Log-Likelihood ein Rundungsergebnis ist und ohne Hinweis den AIC-Vergleich gewann); Werte unverändert.
- Regime-Beschriftung mit genügend Stellen; Zustandsspalte ganz NA erlaubt; Grafiken: Paarnamen mit „ ~ “ (L-2), Legenden ohne DCC/KI, Farben ab der 6./7. Reihe, Datumsachsen unter zwei Jahren und unter 548 Tagen, Betragsformat mit Übertrag.
- Python: `backcast`-Druck zeigt NA, `view_*` mit Feld als Wert, Datumsprüfung in `regime_states`; `portfolio_rolling()` und `portfolio_cpcv()` nehmen `cvar_coarse` an wie R (bis dahin „unbekanntes Argument 'cvar_coarse'“; ebenso Julia). Julia: Hexfarben streng, `breaks` als Paare, erstes Extremum bei −0/+0, Vektor von Paaren als benannter Vektor in der Rückrechnung.
- Hilfe: `portfolio_optimize` (Ledoit-Wolf, Gerber, Denoise), `dependence_dcc` (Einheit), Copula- und QR-Formeln, Ränder von `tail_dependence`.

Berichtigt (Forschung, Tests, Taktik, Signale, Sensitivität):

- `sharpe_haircut()`: kein Auffüllen von `n_tests` mehr (Holm und BY über die echten p-Werte, BY-Faktor im Kern; gleiche Werte, bis 10^8 ohne Speicherbedarf); bei |t| ab etwa 38 Rechnung im Log-Maßstab statt `Inf`/`-Inf`.
- `overfit_walk_forward(metric = "geometric", risk_free > 0)`: Warnung zur Überrendite unter −1 statt „NaNs produced“.
- `tactical_rules()` und die übrigen Regeltexte: Syntaxfehler in einem Text über 256 Bytes zeigen in allen Sprachen nur die Fehlerzeile bis zur Fehlerstelle (höchstens 80 Zeichen) mit `^` dahinter; die Kurzform gilt, sobald der ganze Text länger als 256 Bytes ist, auch bei frühem Fehler (bis 1.6.4 R um ein Zeichen anders, Schnitt mitten in Umlauten, Warnung „input string 1 is invalid“).
- Python und Julia: komplexe Zahlen in Regeltexten (`1i`, `NA_complex_`) werden erst nach dem Zerlegen des ganzen Textes abgelehnt wie in R: ein Syntaxfehler hinter einer komplexen Konstante (`1i 2`, `H + 3i )`, `(1i`, `1e3i H`, `1i + * 2`) meldet wie R den Syntaxfehler statt „RExpr: komplexe Zahlen werden nicht unterstützt“. In R unverändert.
- `tactical_glidepath()` mit einer Anlage und `plot()` einer Gewichtsreihe mit einer Spalte (nur R); R `plot()` einer Signal-Analyse mit einem Bereich aus einer Beobachtung; R `print()` von Zielgewichten ohne Spalte `date` oder ohne Zeilen: Tabellendruck wie Python.
- Druck des Parameterraums: Grenzen und Rasterwerte einzeln ohne Exponentenschreibweise (bis 1.6.4 z. B. „1.23457e+06“, „1.0e+00, 2.5e+00“).
- Julia `signal_analysis()`: −0.0 und 0.0 sind ein Signalwert; Julia `sharpe_test`/`sharpe_min_track_record` nehmen `Vector{Any}` aus Zahlen an; Python/Julia `plot()` einer Heatmap ohne Wertänderung; Julia `sensitivity_grid()` nimmt ein Tupel von Paaren wieder an (Beispiel der Hilfe).
- Hilfe in Python und Julia: Formeln von `sharpe_probabilistic` und `sharpe_min_track_record` lesbar.

Berichtigt (Kern, R-Nachbildungen in Python und Julia, Regelausdrücke):

- pbeta, pt, qt bei kleinem Formparameter (siehe „Richtig vor R“): Beispiel `pbeta(1e-290, 1e-300, 0.5, lower.tail = FALSE)`: 1.6.4 2,557e-299 (mit Meldung), jetzt 6,691e-298; `pbeta(1e-20, 5e-17, 3, lower.tail = FALSE)`: 1.6.4 0, jetzt 2,228e-15. Die Meldung „Kettenbruch nicht konvergiert“ erscheint nur noch, wenn das gelieferte Ende betroffen ist.
- Interne Normaldichte (R `.sl_dnorm`, Python `_lib.dnorm`, Julia `SLib.dnorm`) mit `log = TRUE` für große |x| wie R `dnorm`: Schwelle `2 * sqrt(DBL_MAX)` wie R statt 1e150; für 1e150 < |x| ≤ 1,9e154 −x²/2 statt −Inf, darüber −Inf, nie NaN. Kein Paketweg nutzt `log = TRUE`.
- Zufallszahlen: `sl_unif01` liefert nie genau 1 (für eine von 2^53 Ausgaben ergab sich 1, `rnorm` dann NaN); alle übrigen Ziehungen bitgleich.
- Strg-C: R bricht in den Kernen mit einer echten Unterbrechung ab (Bedingung `interrupt` statt des Fehlers „Benutzerabbruch“, den `tryCatch(error = )` verschluckte); die t-Copula (`copula_fit`, `scenario_copula`) bricht in allen drei Sprachen schon während der Schätzung ab (R rechnete bis 1.6.4 auf dem langsamen Weg weiter, Python und Julia erst nach dem Kern). Probe `copula_fit(families = "t")` mit 400 000 Paaren, Strg-C nach 1 s: R 28,5 s → 1,4 s, Python 15,4 s → 1,4 s, Julia 1,5 s.
- Regelausdrücke (Python, Julia; R über den gemeinsamen Umfang): `Inf:Inf` mit der Meldung von R „negative length vectors are not allowed“; `mean(x, trim = )` nimmt nur eine Zahl an, `trim = NA` mit Werten ist der Fehler von R; `(function(z) z)(2)`, `(\(z) z)(2)`, `base::sum(1, 2)` und `stats::sd(x)` mit derselben Meldung wie ohne Aufruf statt „attempt to apply non-function“; `trunc(<Datum>, "years")` vor dem Jahr 0 in Python einen Tag daneben; Zahl der Länge 1 `+`/`*` Vektor mit NA/NaN im Vektor: die NA/NaN-Art wie R.
- Python `from_python` (Regelausdrücke): Datumsspalte mit Zeitzone ergibt den Ortstag (1.6.4 der UTC-Tag samt numpy-Warnung), `np.timedelta64` gilt wie andere Zeitspannen als „keine Daten“ statt Rohfehler; Wahrheitswerte neben Zahlen werden wie in R `c()` zu Zahlen (Python und Julia). Julia `from_julia`: `nothing` im Vektor wie `missing`, `[:a, :b]` als Text.
- `r_deparse` (Python, Julia): leere Vektoren nach Typ (`character(0)`, `integer(0)`, `logical(0)`); Julia benannte Vektoren als `c(a = 1)` und Datum nur aus NA als `structure(NA_real_, class = "Date")`.
- `r_format` (Python, Julia): `width` auch bei Wahrheitswerten und reinen NA-Vektoren; mit `big_mark` erst die Breite, dann die Tausenderzeichen wie R; Python misst Text nach Anzeigebreite.
- `cut` (Python, Julia): `breaks = Inf` mit Warnung und Meldung von R; weniger als zwei Grenzen wie R (eine Stufe „(,]“); Julia liefert die Codes immer als Vektor. `.bincode` (Kern) trifft mit genau einer Grenze und `include.lowest` diese wie R.
- Interne Hilfen: `paste(…, NULL)` hängt wie R den Trenner an; `_r_as_int1` liest Text wie R `as.integer` (Hex, nur ASCII-Ziffern, Warnungen wie R); `optim` (intern) mit gebrochenem `maxit` in Julia und leerer Schranke in Python/Julia wie R.
- Python: `pd.NaT` als einzelnes Datum mit der Meldung statt Rohfehler; `RList.format` mit Schlüsseln, die kein Text sind. Julia: Text mit ungültigem UTF-8 druckt wie R `\xHH` statt `InvalidCharError`; `attrs(1)` nennt das Argument `x`.
- Julia `NamedMat`: `m["zeile", "spalte"]` (bis 1.6.4 immer MethodError), Namenvektoren `m[:, ["x", "z"]]`, Zuweisung nach Namen; Zahl der Namen wird geprüft, ein fehlender Name meldet „kein Element mit dem Namen …“ statt `KeyError`. Teilmatrizen bleiben gewöhnliche Matrizen.
- Julia `RVector`/`RFrame`: so viele Namen wie Werte (Meldung statt späterem `BoundsError`); doppelte Spaltennamen in `RFrame` bleiben erlaubt, die Funktionen melden sie wie in R.
- Julia C-Hülle: die Ergebnisfelder eines Kerns werden nach dem Kopieren freigegeben (bis 1.6.4 bis zum nächsten Kernaufruf belegt, z. B. 93 MB nach `wd_simulate` mit 60 000 Pfaden). Python: Länge des Puffers vor dessen Freigabe gelesen.

Geändert (Ergebnisse):

- Blocklänge `"auto"` als Standard: `params$L` (`stationary`) und `params$block_length` (`block`, `circular`) von `bootstrap()` und `bootstrap_study()` sind ohne Angabe `"auto"` statt 20: Politis-White wie `bootstrap_block_length()`, Höchstwert über die Reihen und ihre Beträge; der gewählte Wert erscheint als Meldung. Mit angegebener Zahl unverändert. Beispiel (1500 Tagesrenditen): `L` 74, `block_length` 84.
- `sharpe_test(method = "bootstrap")`: standardmäßig studentisierter zirkulärer Block-Bootstrap nach Ledoit & Wolf (2008; siehe „Neu“). Probe S07, Wochenrenditen, T = 228, B = 499: p 0,0962 → 0,124, Standardfehler p. a. 0,635 → 0,664, Intervall [−0,28; 2,18] → [−0,31; 2,39]. Bei Tabellen und Ergebnissen werden erst die gemeinsamen Perioden-Enddaten bestimmt, dann die Renditen zwischen ihnen gebildet, mit Hinweis bei übersprungenen Perioden; `method = "hac"`: Schwankung über die Abweichungen vom Mittel (letzte Stellen).
- `sharpe_haircut()`: p-Wert und Rückrechnung mit der t-Verteilung mit T − 1 Freiheitsgraden (Harvey & Liu 2015, Gl. 3); bei kurzen Reihen größerer Abschlag (z. B. T = 36, SR 1 p. a. monatlich, 10 Tests: Abschlag Bonferroni 0,878 → 0,942). Mit dem Standard braucht ein Vektor `n_obs >= 2`. `distribution = "normal"` rechnet wie bisher.
- `sharpe_deflated()`: erwartetes Maximum ohne Können exakt (Gauß-Legendre-Quadratur im Kern) statt der Näherung von Bailey & López de Prado; nie negativ, für N = 1 genau 0. `sr0` und `dsr` ändern sich um wenige Prozent von `sr0`; `expected_max = "bailey"` rechnet die bisherige Näherung.
- `tactical_target_volatility()`, `tactical_conditional_volatility()`: Die Schwankung jeder Zeile wird mit den Gewichten dieser Zeile über die letzten `window` Bewegungstage geschätzt (bis 1.6.4 aus dem früher gehaltenen Portfolio; nach einem Wechsel der Anlagen ein Fenster lang falsch) und mit dem Teiler n − 1 (bis 1.6.4 n; Risikoanteile beim Standardfenster 63 um 0,8 % kleiner). Rechnung im Kern. Attribut `volatility` entsprechend.
- `overfit_walk_forward()`: Kennzahlen ohne Schwankung (Standardabweichung bzw. Abwärtsschwankung ≤ 1e-10 je Tag) sind NA mit Warnung statt ≈ 1e146 und werden nicht gewählt; `oos_rank`, `efficiency` und Mittel über die Werte mit Kennzahl. Auswahl und `oos_rank` mit Toleranz: Werte bis auf 1e-12 relativ gleich zählen als Gleichstand (erster Punkt bzw. mittlerer Rang).
- `overfit_pbo()`: Sharpe bzw. Sortino einer Hälfte ohne Schwankung ist NA (bis 1.6.4 ≈ 1e146, der Punkt wurde immer gewählt); PBO und Verlustanteil über die Aufteilungen mit Kennzahl, Warnung mit deren Zahl. `"geometric"`: eine Hälfte mit Totalverlust (Rendite ≤ −1) hat die Kennzahl −1 (bis 1.6.4 alle Aufteilungen NA). Auswahl und Rang mit Toleranz wie beim Walk-Forward.
- `overfit_reality_check()`: Perioden mit NA/NaN in einer Vergleichsreihe (Vektor) entfallen für alle Strategien (bis 1.6.4 R NA, Python p = 0, Julia Rohfehler); `benchmark = <Nummer>` zählt die Spalten der Eingabe bzw. die id.
- `signal_analysis()`: bei `step < horizon` (überlappende Vorwärtsrenditen) t je Bereich, t aller Stichtage und Spread mit Newey-West-Standardfehlern (Bartlett, Lag ⌈horizon/step⌉ − 1), p-Wert des Spreads aus der Normalverteilung. Mit dem Standard `step = horizon` unverändert.
- `signal_ema()`, `signal_crossover(type = "ema")`: führende NA werden übersprungen, Warnung bei NA.
- `param_bootstrap(map = …)`: die Angabe ersetzt gleiche Aliase der Suche (in R gewann bis 1.6.4 still die Suche).
- `param_plateau()` / `summary(param_search)`: Punkte ohne eigenen Wert haben kein Plateau (`plateau_mean`, `plateau_min` NA); ein fehlgeschlagener Punkt kann nicht mehr „Bestes Plateau“ sein, `param_bootstrap(by = "plateau")` wählt ihn nicht mehr. Bei einer Zufalls-/LHS-Suche mit genau einem Punkt eine Zeile mit `neighbours = 1` (bis 1.6.4 p Zeilen bzw. Rohfehler in `summary`, Python und Julia).
- `sensitivity_leverage()`: liegen mehrere Hebel mit dem besten Wert gleichauf (relativ 1e-12, z. B. Sharpe ohne Finanzierungskosten), ist `optimal` NA mit Hinweis und Druckzeile (bis 1.6.4 entschied Rundungsrauschen). Alle Spalten von `data` gehen mit an `simulation()` (Signal- und Ereignisspalten einer eigenen Strategie).
- Kernquantil wie R (`quantile(type = 7)`) für Bandbreiten der Kerndichte, CDaR in `min_cdar` und Kennzahlen.
- `portfolio_optimize(method = "hrp")`: Abstand der Cluster nach López de Prado (2016) – euklidischer Abstand der Spalten der Korrelationsabstandsmatrix.
- `risk_budget` mit Budget 0: Gewicht 0, Risikoparität über die übrigen Anlagen.
- `max_sharpe`/`max_diversification`: Suchbereich der Risikoaversion wird verlängert, wenn das Optimum am Rand liegt (Gewichte sonst in den letzten Stellen gleich).
- `portfolio_optimize()`, `portfolio_frontier()`, `portfolio_risk_contributions()`, `portfolio_cpcv()` mit Kursdaten: eine angebrochene letzte Periode (Abstand der letzten beiden Periodenenden kürzer als die Hälfte des mittleren Abstands, z. B. Daten bis Montag bei Wochenrenditen) fällt aus den Perioden je Jahr, Mittelwert und Kovarianz. Daten bis zum Periodenende rechnen bitgleich; `portfolio_rolling()` rechnet seine Fenster wie bisher.
- `copula_fit()`: Gauß-Copula ohne Schranke |r| ≤ 0,995, Frank-Copula numerisch stabil; die Likelihood ist dabei gleich oder höher.
- `tail_dependence()`: Ränder gespiegelt über Ränge, Teiler n·q.
- `quantile_regression()`/`tail_regression()`: Regressoren werden vor der Rechnung zentriert und skaliert.
- `scenario_risk()`: Quantil mit Toleranz wie `quantile(type = 1)`.
- `scenario_entropy_pooling()` mit `view_cor()`: Mittel und Standardabweichung beider Spalten werden als Gleichungen festgehalten (Mittel m, zweites Moment um m gleich s², Werte wie in der Korrelationsbedingung), damit die Korrelation nach der Umgewichtung die Annahme trifft. Eigene Annahmen gehen vor: kein festes Mittel für eine Spalte mit `view_mean()` oder `view_rank()`, keine feste Streuung für eine Spalte mit `view_vol()`. Probe (2000 Szenarien, A und B unabhängig): `view_cor("A", "B", 0.8)` allein ergab vorher die Korrelation 0,5623 (sd A 2,07 → 2,51), jetzt 0,8000 bei unveränderten Mitteln und Streuungen; mit korrelierten Spalten (1500 Szenarien) ergab `view_cor(…, 0.9, ">=")` 0,76, jetzt 0,90.
- `backcast()`: `value` an Produkttagen gleich dem Produktkurs; Index später als das Produkt verankert richtig. `backcast_fit(fit = c("drag", "spread"))`: Warnung, geschätzt wird nur `drag` (beide sind bei festem Hebel kollinear).
- `result_heatmap()`: Haltedauer in Kalenderjahren (fehlendes Jahr = leere Zellen); grobe Daten (Monatsdaten am Monatsersten) mit Dezemberwert als Jahresende, erstes Jahr entfällt; fallen alle Zeilen auf den 1.1. (Jahresdaten zum Jahresanfang), gilt jeder Wert als Jahresende des Vorjahres, die Rendite 1.1.2010 → 1.1.2011 steht in der Zeile 2010.
- `result_analysis()`: bei doppeltem Datum gilt der letzte nicht fehlende Wert; Kaufkosten am Starttag siehe „Berichtigt“.
- Feste Zahl in `cores` ist der Höchstwert der automatischen Wahl: `bootstrap()`, `bootstrap_study()`, `param_search()`, `sensitivity_*()`, `planning_lumpsum_vs_dca()` messen und planen mit einer festen Zahl wie mit `"auto"`, nehmen aber höchstens so viele Prozesse; bis 1.6.4 startete eine feste Zahl immer so viele Prozesse ohne Messung (kleine Rechnungen wurden dadurch langsamer). Die Ergebnisse hängen weiter nicht von `cores` ab.
- Hinweis zum Auffüllen fehlender Kalendertage nur noch bei einer Lücke über 5 Kalendertage (mehr als Wochenende und Feiertage), mit der größten Lücke.

Neue Ablehnungen und Meldungen (Ergebnisse gültiger Eingaben unverändert):

- Meldungen aus der Tabelle: die an Anwender gerichteten Fehler- und Warnungstexte der Paketdateien, die bisher direkt im Code standen, kommen aus `core/meldungen.tsv` (Schlüssel mit Paketpräfix, z. B. `a.*`, `b1.*`, `b2b.*`, `c.*`, `e.*`; Wortlaut gleich); interne Fehler bleiben im Code und tragen den Funktionsnamen, englische Texte der R-Nachbildungen bleiben. Julia: Texte der Tabelle mit Prozentzeichen (`%%`) erscheinen wie in R und Python mit „%“. Meldungen zu Zahlen als Text und zu unlesbaren Datumswerten ohne R-Befehle, in allen Sprachen gleich.
- Fehlt die Spalte `date`, sagt die Meldung, dass das Datum eine eigene Spalte sein muss. Datumstext streng: „2024-01-011“ und „05-01-2024“ sind Fehler (`asset_config(start)`, Bausteine, `.to_date`). Einzelnes Datum vor dem 01.01.0001 überall abgelehnt (Python kennt kein Jahr 0).
- Engine und Bausteine: `simulation()` mit Ereignisspalte (`event_col`) nur aus Signalen TRUE/FALSE bzw. 0/1, Hinweis, wenn `event_weight` an Ereignistagen nicht verwendbar ist; Python: vier Eingabefehler mit Meldung statt `UnboundLocalError`; `taxable_income` als Python-`Series` mit `RangeIndex` und Tabelle mit fehlendem Jahr mit einer Meldung in allen Sprachen. `strategy_from_weights()`: fremde oder doppelte Namen je Asset sind ein Fehler; Summenmeldung mit 8 Stellen und „Inf“ in Python; Julia nimmt einen einzelnen benannten Wert an. `sim_args()` lehnt einen Nicht-Baustein ab; doppelte Tage in `dca_plan`/`rebalance_plan` ohne Füll-Leerzeichen, R nennt sie ohne „L“ (z. B. `days = 1` statt `1L`); Warnung bei `income_rate(soli_rate = 0.055)` und `funds_costs(performance_fee = 0.05)`; Geldbeträge im Druck ohne Exponentenschreibweise; `wrapper_config`-Meldungen. `chk_as_num` (Tarifdatei von `tax_tariff`) mit strenger Zahlengrammatik: „1400e“, „0x1p3“, „Infinity“ sind ein Fehler (R und Julia lasen sie bis 1.6.4); `chk_msg` verbindet Werte mit Länge ≠ 1 mit „, “ (R gab leere bzw. aneinandergehängte Meldungen).
- Daten und Indizes: `index_total_return()` verlangt Kurse > 0; `series_align()` mit leerer Quelle meldet das; `series_splice()` prüft Zeilen und Werte; `index_bond()`, `index_money_market()`, `index_currency_hedged()` prüfen das Datum, `series_deflate()` Preisindex > 0 und `suffix`; Stufentabellen in `index_money_market()`, `index_bond()` (`yield`), `index_currency_hedged()` (`domestic_rate`, `foreign_rate`) und `series_convert_currency()`, die erst nach dem ersten Datentag beginnen, warnen. `index_money_market()`: fehlende Werte in der Zinsreihe und ein Tagesfaktor ≤ 0 sind ein Fehler (bis 1.6.4 als Spalte still mit dem Vorwert gefüllt bzw. negativer Index). Preisindex, der mehr als 92 Tage vor dem letzten Datum der Reihe endet (`series_deflate()`, `result_analysis(inflation = …)`): Warnung „Der Preisindex endet am …; danach gilt sein letzter Stand“ (bis 1.6.4 still ohne weitere Inflation). `split_rule()`: benannte Schwellen auch in Python (`dict`) und Julia (`NamedTuple`) wie in R. Python: `portfolio_template("60_40")` positionsweise wie R.
- Bootstrap: unbekannte Namen in `params` und `ess_grid` sind ein Fehler; `vol_window` höchstens so lang wie die Historie, `n_regimes` höchstens ein Regime je 10 Renditen; unbekannte oder abgekürzte Felder in `letfs` sind ein Fehler; eine Pfadspalte `date` in `bootstrap_data` ist ein Fehler; `bootstrap_probability`/`bootstrap_validate` ohne Rohfehler. `bootstrap()` bricht vorab ab, wenn die Pfade mehr Arbeitsspeicher brauchen als frei ist; Hinweis bei Pfaden über das Fünffache der Historie und bei GARCH-Schätzung auf weniger als 500 Renditen. `bootstrap_study`: andere Kennzahlnamen in einem Pfad und ungültige `probs` mit Meldung. Python: leere `indices` mit Meldung; `simlev.bootstrap.summary`/`plot` ohne passendes Objekt mit Meldung.
- Entnahme und Planung: `withdrawal_cohorts`: Kurs- und Preisindexwerte ≤ 0 oder unendlich sind ein Fehler mit Spalte und erstem Datum. `withdrawal_max_rate`: Hinweis, wenn schon `upper` die Zielquote erreicht (Ergebnis ist die Suchgrenze), mit Zusatz für Regeln, die nicht scheitern können. `withdrawal_rule`: die Warnung „wirkt wie ein Anteil“ gilt für alle Regeln mit `rate` und für `cape_a`; `smoothing` und `floor95` schon bei Werten ≤ 1; Anzeige der Grenzen und des Alters ohne Exponent und ohne Rundung. `withdrawal_horizon`: nicht genutzte Argumente ergeben eine Warnung statt einer Prüfung; `normal` mit Mittel außerhalb `[min, max]` einen Hinweis. `planning_lumpsum_vs_dca()`: `months` höchstens 12 × `horizon` (bis 1.6.4 drei verschiedene Rohfehler). Kern: `wd_tariff_compact` mit negativer Jahreszahl ergibt eine Meldung statt einer Division durch null. Julia: `missing` in Rendite- oder Inflationsmatrix von `withdrawal_simulation` ergibt die Meldung statt eines Rohfehlers.
- Analysen, Optimierung, Szenarien: Fehlermeldungen statt Rohfehler bzw. stiller Fehlschläge in `scenario_crisis()` mit Anlage namens `portfolio`, `start` …; `tail_covar()` mit zu wenigen Perioden; `backcast()` mit leerer Stufentabelle oder Spalte ohne Wert, Tabelle ohne `date`, fehlendem `index` in R; `dependence_analysis()` mit Konstante und Zustandsvariablen, `breaks` mit NaN; `scenario_*` mit Matrix ohne Spaltennamen oder nicht endlichen Werten; `view_*(op = )` ohne Teilnamen; `plot(<SimLevAnalysis>, series = 1.5 / NaN)`; `export_dashboard()` in einen fehlenden Ordner bzw. bei Fehler der Grafik. Hinweise: `cov = "ledoit_wolf"` bei Varianzen, die sich um mehr als das 100-Fache unterscheiden; Stressband von `scenario_copula()` unter 1/T bzw. über 1 − 1/T; `view_vol(…, 0)`; Krise nur teilweise in den Daten; Rückrechnung: Zinsspalte beginnt spät, Produkt endet vor dem Datenende, Stufentabelle beginnt nach dem ersten Datentag; `result_analysis()`: Zeilen ohne Datum entfernt, Sharpe Ratio ohne Schwankung nicht definiert; Druck der Effizienzlinie bei flacher Kurve. `backcast_fit()`: Warnung, wenn ein Schätzwert an der Grenze von `bounds` bzw. am Rand von `grid` liegt oder die Suche nicht konvergiert; `regime_hmm()`: Warnung bei erreichter Iterationsgrenze. Python: `summary()` mit Katalogmeldung. Julia: `NamedTuple`/`Dict` nicht als Tabelle.
- Forschung, Tests, Taktik, Signale: `overfit_pbo`, `overfit_walk_forward`, `sharpe_deflated`, `sharpe_haircut`, `overfit_reality_check`: Renditen unter −1 und `dates` mit nur einem Tag sind Fehler mit Meldung; `overfit_pbo` ohne zwei gültige Paare ohne Rohmeldung von `lm`. `sharpe_test(method = "bootstrap")`: Stichproben mit Varianz 0 ergeben eine klare Meldung statt eines Rohfehlers, `block` höchstens die Zahl der Renditepaare, mit `studentize = TRUE` höchstens ein Viertel der Renditepaare (mindestens 4 Blöcke für die Block-Kovarianz Ψ*, sonst ist sie singulär; bis dahin lieferten größere Blöcke ohne Meldung unbrauchbare p-Werte und Intervalle, Probe T = 120, `block = 60`: Intervall der Differenz p. a. [−45,5; 47,1]): „sharpe_test: block darf mit studentize = TRUE höchstens 30 sein (ein Viertel der 120 Renditepaare, abgerundet): …“; der Standard `max(2, round(T^(1/3)))` ist nie betroffen. `overfit_reality_check()`: Inf in der Vergleichsreihe und weniger als drei Perioden sind Fehler; Meldung zur Spalte mit Funktionsnamen; Druck „1 Strategie“. `param_bootstrap(include = …)`: ein Name `p<id>` eines Suchpunkts ist ein Fehler (Python/Julia ersetzten den Suchpunkt still); Namen ohne Exponentenschreibweise. `tactical_rules()`: ein Regeltext mit mehreren Ausdrücken ist ein Fehler (bis 1.6.4 galt still der letzte), das Ergebnis eines Ausdrucks oder einer Funktion muss logisch oder 0/1 sein, Längenmeldung mit Regel und beiden Längen. `tactical_target_volatility()`, `tactical_conditional_volatility()`: `window` höchstens 2147483647 (Julia `InexactError`); Julia: Paar mit Wahrheitswert als Gewicht mit derselben Meldung wie R/Python. `signal_volatility()`: `n >= 2`, Kurse > 0. `sharpe_probabilistic()`: eine Matrix wird in allen Sprachen abgelehnt. Python `signal_combine` lehnt eine Tabelle ab.
- Parametersuche und Sensitivität: `param_search()`: `burn_in` ≥ Zahl der Datenzeilen ist vorab ein Fehler (bis 1.6.4 nach der Rechnung „alle Punkte fehlgeschlagen“ mit je Sprache anderer Meldung); Hinweis, wenn der Zufalls-/LHS-Plan weniger als `n` zulässige Punkte hat; ein falscher Name in `objective` wird nach dem ersten Punkt gemeldet statt nach allen. `param_space()`: doppelte Dimensionsnamen und Datumswerte sind in allen Sprachen ein Fehler; `param_range(step = …)` höchstens 1e6 Rasterpunkte, `n` neben `step` ohne Rohfehler. `sensitivity_rebalancing()`: `frequencies` vorab geprüft (Einheit month/quarter/year, Abstand ganze Zahl bis zur Grenze von `rebalance_plan()`); einzelne fehlgeschlagene Läufe mit Warnung (Anzahl und Meldungen), alle fehlgeschlagen ein Fehler. `sensitivity_leverage()`: alle Läufe fehlgeschlagen = Fehler mit den Meldungen, einzelne = Warnung; eigene Strategie ohne Asset `LEV` und eine Spalte `LEV` in `data` sind Fehler (bis 1.6.4 still eine leere Tabelle). `series_leverage()` / `sensitivity_leverage()`: Datum ohne NA und aufsteigend, Index nach dem Auffüllen endlich und > 0 (Fehler mit Zeile), Zinsreihe ohne Lücke (Fehler mit Datum; bis 1.6.4 still NA, 0 oder je Sprache verschieden). Python `simlev.param_search.summary()` ohne passendes Objekt: Meldung `e5.methode` statt `TypeError`.
- Julia `Dict`, wo die Reihenfolge das Ergebnis bestimmt (in 1.6.5 Warnung, später Fehler): Warnung `c.dict_reihenfolge` bei einem `Dict` mit mehreren Einträgen für `strategies`, `datasets`, `candidates`, eine Liste von Reihen, `grid`, `frequencies` bzw. `space`.

Neu:

- `sim_costs(custody_fee = )`: jährliche Depotgebühr, fest (Zahl in EUR) oder `list(fixed, percent, min, max)` mit `percent` in Prozent p. a. des Depotwerts am 31.12.; im ersten und in einem angebrochenen letzten Jahr (am letzten Tag) anteilig nach Kalendertagen. Gezahlt wird aus Geld, dann durch Verkauf wie eine Steuer; zählt in `fees_paid`; `details` zeigt die Zeilen mit dem Präfix „Depotgebühr:“.
- `rebalance_trigger(type = "combined", combine = "and")`: UND-Verknüpfung der Teilauslöser (Standard `"or"` wie bisher).
- `index_bond()`: Attribut `convexity` (Konvexität je Tag, Jahre²; Python auch `x.convexity`).
- Laufzeit in Perioden: neues letztes Argument `periods` in `withdrawal_simulation()` (die ersten `periods` Zeilen, z. B. 10 Quartale; auch für `withdrawal_max_rate()` und die Kohorten eines `SimLevResult`), `withdrawal_cohorts()` und `bootstrap_pooled()` (Länge in Perioden der `frequency`, z. B. 30 Monate). `years` und `periods` zusammen sind ein Fehler. `portfolio_returns()` hat kein Längenargument, `withdrawal_horizon()` bleibt bei ganzen Planjahren (Lebensdauer; der Kern wertet den Horizont an Jahresgrenzen aus).
- Regimefenster in Kalendertagen: `params$vol_unit = "days"` (Standard `"rows"` wie bisher) misst `vol_window` beim Verfahren `regime` in Kalendertagen über die Spalte `date`; Lücken wie Wochenenden zählen mit.
- `sharpe_test(studentize = TRUE, kernel = NULL, prewhiten = NULL)`: `method = "bootstrap"` rechnet standardmäßig den studentisierten zirkulären Block-Bootstrap nach Ledoit & Wolf (2008, Abschnitt 3.2.2, Gl. 7–9): je Stichprobe Blöcke fester Länge `block` mit gleichverteiltem Start, Standardfehler der Stichprobe aus der Block-Kovarianz Ψ* = l⁻¹ Σ ζⱼζⱼ′ (l = ⌊T/b⌋), d*ₘ = |Δ*ₘ − Δ| / s(Δ*ₘ), p = (#{d*ₘ ≥ d} + 1)/(B + 1), Intervall Δ ± q₀.₉₅(d*) s(Δ); `studentize = FALSE` = stationärer Bootstrap wie bis 1.6.4 (bitgleich). HAC mit `kernel = "qs"` (Quadratic Spectral, Bandbreite 1.3221 (α̂(2) T)^(1/5) nach Andrews 1991 aus AR(1)-Näherungen) und `prewhiten = TRUE` (VAR(1) nach Andrews & Monahan 1992), dann Schätzer von Ledoit & Wolf (Abschnitt 3.1) mit Faktor T/(T − 4); Standard bei `method = "hac"` (weiter der Standard von `method`) Bartlett ohne Prewhitening (bitgleich), beim studentisierten Bootstrap QS mit Prewhitening. Neue Kerne `research_vec` op 8 und 9.
- `tactical_target_volatility()`: Risikomaße `risk = "sd"` (Standard), `"downside"`, `"lpm"` (`lpm_order`), `"var"`, `"es"` (EWMA-gefiltert, `alpha`); Schätzer `estimator = "window"` (Standard) oder `"ewma"` (`lambda`, Start mit 21 Bewegungstagen); Potenzregel `exponent`; `min_exposure`, `risk_floor` (Boden der Risikoschätzung relativ zur Referenz); `reference = "median"` (expandierender Median der eigenen Risikowerte ab 63 Werten); Drawdown-Polster am Index des Risikoportfolios `cushion`, `cushion_window`; `ppy = "rolling"` (gleitende Annualisierung mit den Bewegungstagen der letzten 365,25 Tage). lit1 S1–S5, S7, 196. Standardwerte wie bisher.
- `overfit_walk_forward(correlation = "spearman")`: Walk-Forward-Korrelation je Fenster (Tinsley 2026) zwischen In-Sample- und Out-of-Sample-Kennzahl aller Punkte, Spalten `wfc`, `oos_positive`, `is_pos_oos_neg` in `windows`, `mean_wfc` und `median_wfc` in `summary`, eine Zeile im Druck; `"kendall"`, `"pearson"` wählbar.
- `sharpe_deflated(expected_max = "exact")` (siehe „Geändert“; `"bailey"` rechnet die bisherige Näherung). Die effektive Versuchsanzahl N_eff ist in der Hilfe als Heuristik ohne Quelle gekennzeichnet (Versuchszahl über Cluster auf 1.7.0 verschoben).
- `sharpe_haircut(distribution = "t")` (siehe „Geändert“; `"normal"` rechnet wie bisher).
- `tactical_rotation(vol_window = 63)`: Fenster der Schwankung für `weighting = "inverse_vol"`.
- `overfit_pbo(n_splits, seed)`: Zufallsauswahl von `n_splits` Aufteilungen ohne Zurücklegen (SimLev-Zufallsstrom); Näherung ohne Literaturquelle, Standardfehler etwa sqrt(p (1 − p) / n_splits), im Druck genannt; Standard alle Aufteilungen wie bisher.
- `param_plateau()`: Spalte `valid` (Nachbarn mit Wert); `print()` für `param_range()` (eine Zeile wie im Parameterraum). `sensitivity_leverage()`: Attribut `failed` (Hebel und Meldung fehlgeschlagener Läufe).
- `view_cor(var1, var2, value, op)` und `view_rank(vars)`: Ansichten auf die Korrelation zweier Variablen und auf die Rangfolge der Mittelwerte (`vars[1] >= vars[2] >= …`) für `scenario_entropy_pooling()`. Das Ergebnis enthält die Ansichten wie übergeben in `views0`.
- `portfolio_optimize(cvar_coarse = TRUE)`: mit `FALSE` rechnet `min_cvar` nur die feine Glättungsstufe (je nach Daten bis rund 40 % schneller, gemessen 3–41 %; Gewichte in der 5.–6. Nachkommastelle anders), auch über `portfolio_rolling()` und `portfolio_cpcv()`. Erreicht die letzte Stufe die Schrittgrenze (2000), kommt immer eine Warnung.
- `portfolio_rolling()`: Attribut `turnover` (Umschlag je Termin, Summe der absoluten Gewichtsänderungen, erster Termin gegen gleiche Gewichte). `scenario_crisis(rebalance = TRUE)`: Spalte `days_to_recover_rebalanced` (Erholungsdauer des umgeschichteten Portfolios).
- `regime_hmm()`: Felder `iterations`, `converged`, `n_failed`, Druckzeile „Schritte“. `backcast_fit()`: Feld `convergence`.
- `print()` und `summary()` von `SimLevResult`: bei einer Auswertung über weniger als ein Jahr (unter 365 Tagen) eine Zeile unter den Kennzahlen „Hinweis: Auswertung über N Tage (unter einem Jahr); annualisierte Kennzahlen (CAGR, Sharpe, Sortino, Calmar und weitere) sind hochgerechnet.“; keine Meldung in `simulation()`, kein neues Feld.
- Regelausdrücke: `rev`, `which`, `seq_len`, `cumprod`, `cummax`, `cummin`, `diff`, `head`, `tail` in Python und Julia wie R 4.3.3 (Typen, Namen, Datum/difftime, Warnungen, Fehler); in R über den gemeinsamen Umfang der Regeltexte.
- Julia: `RFrame(nt)` und `RFrame(; date = d, A = a)`; `print(x)`/`println(x)`/`string(x)` zeigen bei Bausteinen und Ergebnissen die Druckausgabe; `inherits(<RFrame>, "data.frame")` ist wahr wie in R. Python: `print()` gibt es für alle Ergebnisse (`RList`); `summary(x, …)` übergeht unbekannte Schlüsselwörter wie R und die Hilfe.
- Kern: `sl_ctx_set_interrupt` (Abbruchhaken für Hosts ohne Kenntnis des Kontexts); pt/qt stehen in allen drei Sprachen bitgleich über den Kern bereit (`.sl_pt`/`.sl_qt`, `_lib.pt`/`qt`, `SLib._pt`/`_qt`).
- Doku: Hilfe zu `tax_profile()` mit Abschnitt „Rechtsstand“ – heutiges Recht für alle simulierten Jahre (M3); `average_drawdown` (mittlere Tiefe an Tagen unter dem Hoch), `avg_recovery_time` (mittlere Dauer abgeschlossener Phasen) (M9); Aktien- und Mischfonds „mehr als 50 %“ bzw. „mindestens 25 %“; Formeln in Python und Julia lesbar. LITERATUR.md: Abschnitt „Kennzahlen der Simulation“ (Sharpe 1966/1994, Sortino und Price 1994, Martin und McCann 1989; M10).

Schneller (Ergebnisse bitgleich, soweit nicht oben genannt):

- Messungen der Pakete (Median, vorher → nachher; die Maschine war dabei teils durch einen zweiten Lauf belastet):
  - Studienkern (siehe „Intern“; 1 Kern, 1 600 Pfade × 2 520 Tage mit Steuer und vierteljährlichem Rebalancing): `bootstrap_study()` R 5,4 → 3,0 s (−45 %), Python 6,0 → 4,4 s (−26 %), Julia 2,6 → 2,2 s (−17 %); `sensitivity_leverage()` R −26 %; `param_search()` mit Signalen R −13 %. `sensitivity_grid()`, `sensitivity_rebalancing()` und `planning_lumpsum_vs_dca()` ändern je Punkt die Argumente bzw. das Zeitfenster und rechnen weiter vollständig (unverändert schnell).
  - `bootstrap_pooled()`: die Ziehung der Länderblöcke (Land, Blocklänge, Startzeile) läuft im Kern statt je Zug im Interpreter, dieselben Züge in derselben Reihenfolge; 20 000 Pfade × 30 Jahre monatlich: R 2,07 → 0,49 s (−76 %), Python 1,46 → 0,36 s (−75 %), Julia 2,63 → 0,61 s (−77 %).
  - `withdrawal_max_rate`: Suchschritte ab dem zweiten rechnen nur die Erfolge je Pfad. 10 000 Pfade, Median aus 7: R 0,595 → 0,422 s (−29 %), Python 0,828 → 0,522 s (−37 %).
  - R `bootstrap()`: die je Lauf festen Angaben des Pfadaufbaus einmal je Lauf wie in Python und Julia. 2520 Zeilen, ein Index, zwei Hebelprodukte, eine Zusatzreihe, n = 2000, Median aus 9 (zwei Läufe): 0,743/0,711 → 0,486/0,472 s (−34 %).
  - Julia `withdrawal_simulation` ohne Kopien der Matrizen (40 × 10 000, Median aus 7: 0,124 → 0,094 s, −24 %); Vorwärtssimulation von `planning_goal` in einer typisierten Funktion (im ganzen Aufruf 500 × 4, n_sim = 2000 nicht messbar: 3,107 → 3,152 s, die Rechnung wird dort von der Optimierung bestimmt).
  - Python `signal_combine` vektorisiert: drei Signale, 1 Mio. Zeilen 2,77 → 0,048 s (−98 %); mit NA in einem object-Feld 3,13 → 1,01 s. Julia ohne Elementschleife über `Union`-Vektoren.
  - Python `plot()` einer Parametersuche: Stufen in einem Durchgang: ein Parameter, 2000 Punkte 2,41 → 0,46 s; Raster 40 × 60 0,29 → 0,13 s. Python/Julia: doppelte Rasterstufen und Planzeilen über Mengen statt quadratisch: Python 20 000 Stufen 4,26 → 0,016 s. `planning_lumpsum_vs_dca()`: R füllt die Kursspalten einmal, Julia liest Berichtsspalten ohne Kopie.
  - Python-Regelausdrücke (teilweise): Vergleiche, `&`/`|`, Grundrechenarten und `ifelse` rechnen ab 32 Werten über numpy-Felder, Umwandlung nach außen als Feld; bitgleich (NaN-Regel über Masken). 10^6 Zeilen: `cagr > 0.05` 0,641 → 0,138 s (−78 %), `cagr > 0.05 & max_drawdown <= 0.3` 1,200 → 0,324 s (−73 %), `ifelse(sharpe > 0.5, cagr, 0) > 0.02 | abs(max_drawdown - 0.3) < 0.1` 3,478 → 0,786 s (−77 %). Julia `ifelse` mit Zahlen typstabil. Python `chk_numvec` nimmt Zahlenfelder ohne Elementschleife an; `pmax`/`pmin` mit Einzelwert ohne `np.resize`.
  - Ohne eigene Zahlen: R `series_check()`; `tax_tariff()` merkt den Tarif ohne `system.file()` je Aufruf; Julia `wrapper_nav()`, `index_money_market()`, `index_currency_hedged()`, `index_bond()` typisiert. `portfolio_optimize(cvar_coarse = FALSE)` siehe „Neu“.
- Laufzeit gegenüber 1.6.4 (`tests/werkzeuge/bench/run.py` auf der ruhigen Entwicklungsmaschine, je Lauf ein frischer Prozess, ein Faden; fünf Runden mit 1.6.4 und 1.6.5 abwechselnd, je Aufgabe Median der Rundenmediane aus je 3 Läufen; genannt nur Unterschiede, deren Rundenspannen sich nicht überlappen): `bootstrap_study()` mit zwei Anlagen, Steuer und Rebalancing, 200 Pfade (T3s) R 605 → 354 ms (−41 %), Python 624 → 450 ms (−28 %); `bootstrap_study()` mit einer Anlage, 50 Pfade (T3) R 141 → 93 ms (−34 %); `withdrawal_max_rate()` mit 2 000 Pfaden × 30 Jahren (T4m) R 85 → 46 ms (−46 %), Python 88,9 → 54,5 ms (−39 %), Julia 107 → 58,3 ms (−46 %, Spannen überlappen); `bootstrap_pooled()` mit 2 000 Pfaden × 15 Jahren monatlich (T9) R 96 → 22 ms (−77 %), Python 54,7 → 15,8 ms (−71 %), Julia 88,0 → 23,4 ms (−73 %); `signal_combine()` dreier Signale mit 10^6 Zeilen (T10) Python 1,97 s → 33,6 ms (−98 %), Julia 424 → 6,4 ms (−98 %), Julia erster Aufruf 1,01 s → 351 ms. Alle übrigen Aufgaben (Laden, `simulation()` über 30 Jahre, GARCH-Bootstrap, Entnahme mit und ohne Steuern, `dependence_analysis()`, `min_cvar`, `hrp`, MS-GARCH-Fit) liegen innerhalb der Streuung (z. B. `simulation()` 30 Jahre R 6,0 → 7,0 ms, Python 4,0 → 4,2 ms; MS-GARCH-Fit R 320 → 343 ms, Python 279 → 287 ms, Julia 306 → 293 ms).

Langsamer:

- `bootstrap()` stationär ohne angegebene Blocklänge (T1, 200 Pfade × 2 520 Tage): R 22 → 42 ms, Python 11,5 → 26,4 ms, Julia 13,4 → 34,6 ms, weil der Standard jetzt `L = "auto"` ist (Politis-White je Lauf, andere Blocklänge). Mit fester Blocklänge `L = 20` (Nachmessung, vier Runden): R 21 → 17,5 ms, Python 12,4 → 14,1 ms (Streuung), Julia 15,2 → 9,9 ms.
- Julia, erster Aufruf nach dem Laden: `bootstrap()` stationär (T1) 93 → 206 ms, `bootstrap_study()` (T3) 196 → 377 ms, mit Steuer und Rebalancing (T3s) 297 → 456 ms (Ursache nicht untersucht); die folgenden Aufrufe sind nicht langsamer.
- `portfolio_optimize(method = "min_cvar")` mit Tagesdaten bis Dienstag (T6): in der Hauptmessung innerhalb der Streuung (R 74 → 84 ms, Python 70,9 → 84,4 ms, Julia 70,0 → 91,0 ms), in der Nachmessung R +25 %, Julia +35 %. Ursache ist die geänderte Eingabe: die angebrochene letzte Woche fällt weg (1 044 → 1 043 Wochen), die Optimierung nimmt dadurch einen anderen Weg; mit Daten bis zum Periodenende sind die Gewichte bitgleich und die Zeiten gleich (R 82 → 90 ms bzw. 71 → 71 ms).

Entfallen:

- Meldungstabelle: fünf Texte standen unter zwei Schlüsseln; die Aufrufer nutzen jetzt `a.m_sim_check_inputs`, `a.m_sim_check_inputs_2`, `a.m_sim_check_inputs_3`, `a.m_cpi_level` und `a.m_idx_rate`, die Schlüssel `b2b.m_param_search_2`, `b2b.m_e2_check_strategy`, `b2b.m_e2_check_strategy_2`, `c.m_resolve_series_2` und `c.m_resolve_series_3` entfallen (Texte unverändert).
- Dateien wurden nicht gelöscht oder verschoben; neu sind `r/R/sim_prepared.R`, `python/simlev/_sim_prepared.py`, `julia/src/sim_prepared.jl` (Studienkern), `tests/werkzeuge/meldungen_inventar.py` und `tests/werkzeuge/gleichlauf/rexpr_fuzz.R`.

Intern, Bau, Doku und Tests:

- Studienkern: Innerhalb einer Studie merkt sich `simulation()` ab dem zweiten Aufruf mit derselben Strategie und denselben Argumenten den vorbereiteten Lauf (Prüfung, Daten, Kalender, Bausteine, Eingabe der Tagesengine) und tauscht je Pfad bzw. Punkt nur die Kurs- und Signalspalten; Tagesengine und Auswertung rechnen dann in einem Kernaufruf (`sim_run_prepared`, gleicher Kern aus R, Python und Julia). Genutzt wird das, wo sich je Lauf nur Kurse oder Signale ändern: `bootstrap_study()` (Pfade), `param_search()` mit Signal-Bausteinen, `sensitivity_leverage()` (Hebelreihen). Läufe, deren Vorbereitung Meldungen oder Warnungen ergibt, Fonds-Wrapper, `details = TRUE` und auffällige Kurse oder Signale rechnen wie bisher vollständig. Bitgleich zum Stand davor (Gleichlauf aller Studienfamilien).
- R, Hilfe: der roxygen-Block von `quantile_regression()` stand vor den internen Hilfen `.qr_scale`/`.qr_unscale` (eine Neuerzeugung hätte `.qr_scale` exportiert und `quantile_regression` verloren); 17 seit 1.6.5 neue Argumente standen nur in den Rd-Dateien (`tactical_target_volatility`: risk, estimator, alpha, lpm_order, lambda, exponent, min_exposure, risk_floor, reference, cushion, cushion_window und `ppy = "rolling"`; `sharpe_test`: studentize, kernel, prewhiten; `overfit_walk_forward`: correlation; `sharpe_deflated`: expected_max; `sharpe_haircut`: distribution; `tactical_rotation`: vol_window) und stehen jetzt in den roxygen-Quellen. Die Rd-Dateien dieser Funktionen und von `views`, `copula_fit` entstehen unverändert aus roxygen2 7.3.1 (dabei nur Zeilenumbrüche, Reihenfolge der Argumente und in `sharpe_deflated` der Satz „Seit 1.6.4 genau ein Datum je Zeile …“ zu `dates` aus `overfit_pbo` neu).
- Prüfwerkzeuge: `tests/werkzeuge/meldungen_inventar.py` (alle Fehler- und Warnungstexte außerhalb von `core/meldungen.tsv` mit Funktionsnamen); Gleichlauf: Zufallsprüfung der Regelausdrücke `rexpr_fuzz.R` mit Warnungen und `(-Inf)^y` um 2^64, Laufzeit je Fall und je Modul in `vergleich.py`/`vergleich.jl`, höchster Speicher je Prozess im Bericht, Julia-Vergleich mit `--heap-size-hint=1200M` und Speicherfreigabe je Datei.
- Messbasis `tests/werkzeuge/bench/`: neue Aufgaben `T3s` (`bootstrap_study()` mit zwei Anlagen, Steuer und vierteljährlichem Rebalancing, Blocklänge fest 20), `T4m` (`withdrawal_max_rate()`), `T9` (`bootstrap_pooled()`, zwei Länder, 2 000 Pfade × 15 Jahre monatlich) und `T10` (`signal_combine()` dreier Signale mit 10^6 Zeilen), Zeile „Daten2:“ mit den Prüfsummen ihrer Eingaben.
- Tests: Referenzkatalog der berührten Bereiche je Paket mit R neu erzeugt (u. a. bootstrap, daten, engine, entnahme, forschung, statistik, wrapper, modelle, planung, r_grundfunktionen, optimierung, slc), neue Fälle zu Depotgebühr, `combine = "and"`, `convexity`, großen |x| in `dnorm` und kurzen Zeiträumen; Test `test-entnahme.R` erwartet die gewollte Warnung „… ohne Schwankung …“ von `overfit_walk_forward()`. 1.6.5 hat keinen eigenen Finaltest und keine neue Referenzablage; die Zufallsprüfungen vergleichen weiter gegen die Ablage von R 1.6.4.

## SimLev 1.6.4

Patch (R/Python/Julia). Einheitliche Eingabeprüfung in allen öffentlichen Funktionen mit Meldungen aus einer gemeinsamen Tabelle, Berichtigungen falscher Ergebnisse und der Parallelität, R-Nachbildungen in Python und Julia näher an R 4.3.3, schneller in allen drei Sprachen, Standard `cores = "auto"`. Für gültige Eingaben bleiben Ergebnisse, Ausgaben, Meldungen und Warnungen bitgleich zu 1.6.3, außer bei den Punkten unter „Berichtigt“ und „Geändert“. Ergebnisse ändern sich dort vor allem bei Signalspalten aus 0/1, bei `index_bond()` mit Duration, bei Schiefe und Wölbung (letzte Bits), an Grenzwerten von pt, pbeta und der Zufallszahlen, in der Entnahme mit genau einer Periode bzw. einem unterjährigen Planjahr, beim Restgeld nach der Ansparphase, in Grafiken und bei `rep()` in Regeltexten (Python, Julia). Öffentliche Schnittstelle: neuer Standard `cores = "auto"` und neues Argument `sharpe_deflated(rho_method)` (`tests/schnittstelle/CHANGES.md`); im summary-Objekt der Entnahme das neue Element `depletion_median`.

Gleichheit der drei Sprachen (Stufenmodell, seit 1.6.4):

- Auf einem Rechner liefern R, Python und Julia **bitgleich**: Engine, Zufallszahlen und alles, was Verzweigungen, Auswahl oder Optimierung steuert, dazu Meldungen und Warnungen; streng NA ≠ NaN und +0 ≠ −0.
- **Mit Toleranz** relativ 1e-12 (NA und NaN getrennt, ±0 gleich) dürfen nur reine Auswertungen abweichen, deren Ergebnis in keine weitere Rechnung eingeht. Freigegeben sind nur `summary()` von `simulation()` und `sharpe_probabilistic()` (Liste `tests/lib/toleranz.tsv`). Die Rechnung des Pakets ist dadurch nicht geändert; die Vergleiche der Tests kennen die Stufe.
- **Gedruckte Ausgaben** (print, summary, Tabellen) bleiben in jeder Stufe zeichengleich.
- Zwischen Plattformen dürfen die letzten Bits abweichen; belegt wird die Gleichheit durch die Tests auf der Entwicklungsmaschine (Linux x86-64, glibc).
- R rechnet cov, cor, var, sd, optimize, approx, filter, dist und hclust (intern) jetzt über die SimLev-Kerne statt über R's eigenen C- bzw. Fortran-Code. R's Code ist ohne `-ffp-contract=off` übersetzt und darf auf ARM Multiplikation und Addition zusammenziehen, die Kerne nicht; damit rechnen R, Python und Julia diese Wege mit demselben Code. Auf x86-64 sind Ergebnisse, Warnungen und Fehlermeldungen bitgleich zu 1.6.3, außer bei Kendall (unten).

Gewollte Abweichungen von R („Richtig vor R“: rechnet R nachweislich falsch oder liefert NaN, wo der Grenzwert feststeht, gilt mit Beleg der richtige Wert in allen drei Sprachen):

- pbeta des Kerns, wo R selbst NaN mit „NaNs produced“ gibt (Überlauf in toms708, z. B. `pbeta(0.2, 1e-100, 1e300)`): der Grenzwert 0 bzw. 1. `pbeta(1e-100, 1e100, 1e200)`: 0 (lower) bzw. 1 (upper), mathematisch richtig; R gibt 0,5. Bekannte Grenze: Liegt das gesuchte Ende in solchen Fällen unter etwa 1e-13, wird es als Komplement berechnet und ist nur absolut genau (Fehler bis 1,2e-13, z. B. `pbeta(1e-300, 1e-320, 1e-100, lower.tail = FALSE)` 1,1e-13 statt 1e-220); vorher NaN.
- Kendall-Korrelation einer Matrix mit einer NA-Spalte (`cor(x, method = "kendall")`, `use = "everything"`; in SimLev über dependence_analysis() und scenario_copula(), wenn die Daten NA enthalten): R las dort ein nicht gesetztes Hilfsfeld; je nach Speicherinhalt kam NA mit oder ohne Ruhe-Bit und manchmal die Warnung „the standard deviation is zero“. Jetzt in allen drei Sprachen reproduzierbar ein stilles NA ohne Warnung.
- Bekannt und unverändert (R-Nachbildungen in Python und Julia): `max`/`min` aus Datum und Text ergeben Text, R ein Datum mit Text als Speicher; Datumswerte sind immer double, R speichert `as.Date(5L)` als integer (107); Zeitdifferenzen nur in Tagen (105). Python-Regeltexte halten Vektoren als Listen (rund 40 Byte je Wert für `:` und berechnete Zahlen); `1:1e8` an der Längengrenze braucht hochgerechnet etwa 3,7 GiB und endet unter einer Speichergrenze von 2 GiB mit MemoryError, Julia braucht 9 Byte je Wert; der Umbau auf kompakte Felder folgt in 1.6.5.

Berichtigt (Ergebnisse):

- simulation() mit Signalspalten aus 0/1 (integer oder double, z. B. aus `read.csv`): An Umschichtungstagen (Ein- und Ausstieg der Signal-Assets) und bei der Kaufregel „kaufen nur ohne gleichzeitiges Verkaufssignal“ zählte nur ein logisches TRUE, eine 1 wurde übergangen; mit denselben Signalen als 0/1 kam ein anderes Ergebnis heraus als mit TRUE/FALSE (Beispiel 952,02 statt 982,91 EUR). Jetzt wirkt 1 überall wie TRUE (im gemeinsamen Kern); logische Signale bitgleich.
- index_bond(), Attribut `duration` und Verfahren `method = "duration"`: Duration (beim Verfahren „duration“ auch die Konvexität) geschlossen, D = −expm1(−n·log1p(i))/(i·m) (bei i = 0 die Laufzeit), Konvexität mit Reihe nahe i = 0, statt über zentrale Differenzen (h = 1e-4, relativer Fehler der Duration bis 2e-6 bei 30 Jahren); jetzt höchstens 7,4e-15 relativ (Probe gegen Rmpfr). Indexwerte von `method = "duration"` ändern sich in den hinteren Stellen; das Standardverfahren bleibt bitgleich.
- simulation(): Kurse außerhalb von 1e-100 bis 1e100 werden mit Meldung abgelehnt (bisher wurde ein Asset still wertlos oder das Depot endete bei −Inf); wird während der Rechnung eine Stückzahl oder ein Depotwert unendlich, bricht simulation() mit eigener Meldung ab. Kaufbeträge unter etwa 1e-208 EUR je Kurs, bei denen die Stückzahl still zu 0 unterlief, brechen ab mit „simulation: ein Kaufbetrag ist im Verhältnis zum Kurs zu klein für den Zahlbereich (die Stückzahl wäre 0); Kurse und Beträge in einer passenden Einheit angeben.“; Ganzstückkäufe mit Betrag unter dem Kurs bleiben ohne Kauf und ohne Meldung.
- withdrawal_paths() mit genau einer Periode (z. B. Pfade von gut einem Jahr): Pfade und Perioden waren vertauscht (aus n Pfaden wurde ein Pfad über n Perioden); jetzt Perioden × Pfade, in R mit den Spaltennamen. Gilt für Pfade aus bootstrap() (auch `cape`) und Listen von Ergebnissen aus simulation().
- withdrawal_perfect_rate() und die Spalte `pwr` von withdrawal_simulation() bei genau einem unterjährigen Planjahr (Quartals- oder Monatsdaten): bisher ein falscher Wert für alle Pfade (z. B. 32,5 statt 100), jetzt die PWR je Pfad.
- Zusammenfassung der Entnahme (summary(), print()): „Median im Jahr …“ ist jetzt immer der gewichtete Median (0,5-Quantil) der Erschöpfungsjahre, bisher das mittlere Element von `probs` (bei eigenen `probs` falsch, in R mit `probs = c(0.1, 0.9)` ein Fehler). Neues Element `depletion_median` am Ende des summary-Objekts.
- withdrawal_simulation(start_value = <Ergebnis>): Ein negativer Geldbestand am Ende der Ansparphase (Rundungsrest oder ungedeckte Steuer) wird nicht mehr als Anteil mit negativem Wert geführt (konnte die Steuer beim Verkauf mindern), sondern vom ältesten Lot des wertgrößten Assets abgezogen, Anschaffungskosten und Vorabpauschale anteilig; reicht er nicht, die nächsten Lots desselben Assets.
- Entnahmeregeln `vpw`, `abw` und `hebeler` mit erwarteter Rendite nahe 0: Annuität ohne Auslöschung, für |r| < 0,01 % bisher bis in die 5. Stelle ungenau, für 0 < |r| < 1e-10 Prozent bisher als 1/n mit bis zu 5e-10 relativem Fehler, jetzt höchstens 2,2e-16. Für 0, −0 und übliche Renditen bitgleich.
- result_analysis() mit Daten vor dem Jahr 1000 oder ab 10000: Die Monatstabelle liest das Jahr ganz. Bisher brach Jahr 950 in R und Python ab und Jahr 10000 erschien als 1000; Julia rechnete Jahre ≥ 0 schon richtig, jetzt auch Jahre < 0.
- result_analysis() mit einem Benchmark ohne Schwankung (`risk_free = 0`): bisher brachen R und Python ab, Julia lieferte `treynor` NaN; jetzt rechnet die Funktion, `beta` und `alpha` NaN, `treynor` NA. Python mit konstanter Strategiereihe und `risk_free = 0`: bisher ZeroDivisionError, jetzt wie R und Julia (`m2` NaN); Sortino, Up- und Down-Capture gegen einen Nenner 0 geschützt. R: die Warnung „the standard deviation is zero“ kommt bei konstanten Reihen einmal statt doppelt, wie in Python und Julia.
- sensitivity_leverage(): Das Attribut `optimal` hat immer `cagr` und `sharpe` (NA ohne Wert); bisher fehlte `cagr`, wenn eigene `metrics` kein `cagr` lieferten oder alle `cagr` NA waren, und der Druck zeigte den Sharpe-Hebel als CAGR.
- sharpe_haircut(): `n_tests` kleiner als die Zahl der Sharpe Ratios wurde still durch diese Zahl ersetzt (das Attribut nannte den angegebenen Wert); jetzt Meldung „sharpe_haircut: n_tests muss mindestens so groß sein wie die Zahl der Sharpe Ratios bzw. der ausgewerteten Spalten von x.“
- tactical_rotation(weighting = "inverse_vol"): Jeder Termin vor Zeile 63 brach mit „Zeilen ohne positive Gewichte“ ab, mit Wochen- und Monatskursen auch mit den Standardrückblicken; jetzt beginnen die Termine ab Zeile 63, wenn das Fenster der Schwankung voll ist. Rechnende Fälle unverändert (das wählbare Fenster folgt in 1.6.5).
- withdrawal_max_rate(tol) unter dem Abstand benachbarter Zahlen (z. B. `tol = 1e-16`) und backcast_fit(bounds) mit unendlicher Breite ließen die Suche endlos laufen; jetzt endet die Bisektion, sobald die Mitte keine neue Zahl mehr ist, bzw. kommt die bestehende Meldung zu `bounds`. Für bisher endende Suchen unverändert.
- Ausgleichsrechnung des Kerns (`backcast_fit(model = "linear")`, Abhängigkeit, Forschung, Bootstrap) mit Werten ab etwa 1e154: bisher still falsche Koeffizienten, jetzt richtig; übliche Werte unverändert.
- Verteilungen und Zufallszahlen des Kerns an Grenzwerten wie R: `rnorm` mit unendlichem Mittelwert (±Inf statt NaN) und `sd = 0` (Mittelwert mit Vorzeichen der Null), `rgamma` mit shape oder scale 0 bzw. Inf, `rchisq` mit df = 0 (der Zufallsstrom bleibt); `pnorm`, `qnorm`, `dnorm` prüfen die Randfälle in R's Reihenfolge (64 Randfälle bisher anders); `pt`/`qt` für df > 1e20 über die Normalverteilung (bisher ab etwa 1e80 still falsch, bei 1e300 NaN), `qt(0)`/`qt(1)` ±Inf auch bei ungültigem df; `pt(1e300, df = 1e-300)` 0,5 und allgemein `pt` mit df unter etwa 4e-16 der Wert statt NaN mit Warnung „pt: Kettenbruch nicht konvergiert“; `pbeta` mit Parametern 0 oder Inf die Grenzwerte, `pbeta(0.5, 1e-300, 1e300)` 1 statt NaN mit Warnung. `qt` und alle bisher endlichen Werte von `pt`/`pbeta` bitgleich.
- t-Verteilung auf mehreren Threads (Kern; R `.sl_pt`/`.sl_qt`, t-Copula in allen drei Sprachen): Auf Rechnern mit mehr als 64 logischen Prozessoren kam ab 33 280 Werten eine falsche Warnung „Kettenbruch nicht konvergiert“, ab 69 Threads las der Kern hinter seinem Arbeitsfeld, und die t-Copula fiel immer auf den langsamen Weg zurück; jetzt Merker je Aufruf ohne feste Thread-Grenze, Werte unverändert.
- Grafik: Dashboard-Verteilungsbild mit der Normalverteilungskurve auf der Klassenbreite der Balken (bisher bis zum Faktor 1,8 daneben). Python und Julia wie R: Histogramm zählt Werte auf Klassengrenzen wie `hist()` (Toleranz 1e-7 der Klassenbreite); Monats-Heatmap mit rechts geschlossenen Klassen und R's Farben (bisher jede ganze Prozentzahl eine Stufe höher, 0 % grün statt rot); Farbverläufe wie `colorRampPalette()` (abgeschnitten, Großbuchstaben); `plot(<SimLevParamSearch>)` in 64 Stufen über den Wertebereich; Bootstrap-Studie mit „&“ oder „<“ im Strategienamen ergibt gültiges SVG. Python: Dashboard-Kennzahlen „NA%“ statt „NaN%“, Achsenteilungen mit Logarithmen wie Julia; Julia: Linienverdichtung behandelt −0 und +0 gleich.
- plot(<SimLevWithdrawal>, probs = <ein Wert>) brach in R ab („incorrect number of dimensions“), jetzt eine Linie wie in Python und Julia; leere `probs` ergeben „plot: probs muss mindestens einen Wert enthalten.“
- format(<Tabelle>) (Python, Julia): Textspalten (auch Faktoren) werden ohne `justify` nicht mehr aufgefüllt, wie R's `format.data.frame` (alt `"x " "yy"`, neu `"x" "yy"`).
- Python: summary(<SimLevBootstrapStudy>, metrics = "cagr") mit einem einzelnen Namen lieferte eine leere Tabelle; sharpe_haircut() mit genau einer Sharpe Ratio brach mit IndexError ab; scenario_entropy_pooling() mit Nullen im Prior brach mit „math domain error“ ab; portfolio_rolling() mit einem Kurs < 0 oder −Inf gab zwei zusätzliche Warnungen „NaNs produced“; Zahlen in Tarifdateien wurden in seltenen Fällen im letzten Bit anders gelesen (jetzt R_strtod). Jetzt jeweils wie R und Julia.
- Julia: signal_ema() und signal_crossover(type = "ema") mit n = Länge − 1 (bisher MethodError); tactical_simulation() erkennt die gefüllten Tage aus series_align() (bisher nie; mit `lag ≥ 1` lagen Wechsel auch auf LOCF-Tagen); dependence_analysis(conditions) mit −0 und 0 als einem Wert (bisher andere Regimegrenzen); regime_states() mit einem getypten Datumsvektor nur aus fehlenden Werten (NA je Zeile); scenario_entropy_pooling() und scenario_copula() mit einer Matrix ohne die verlangte Anlage („Spalte(n) '…' fehlen in data.“ statt KeyError). Jetzt jeweils wie R und Python.
- R: `simulation(details = TRUE)` mit Sparplan druckt Assetnamen mit „%“ richtig (bisher „too few arguments“, „invalid format“ oder „A%“ statt „A%%“); series_check() zählt zwei gleiche unendliche Werte hintereinander wie Python und Julia (bisher `stale_max` NA).

Berichtigt (Parallelität, `cores ≥ 2` und `"auto"`):

- Eine feste Zahl `cores ≥ 2` in bootstrap(), bootstrap_study(), param_search(), param_bootstrap(), sensitivity_grid(), sensitivity_rebalancing(), sensitivity_leverage() und planning_lumpsum_vs_dca() verteilt über denselben Weg wie `"auto"`, nur ohne Vorabmessung. Fehler, Warnungen und Ausgaben der Einheiten erscheinen wie mit `cores = 1` in Einheitenreihenfolge; Ergebnisse gültiger Eingaben bitgleich.
  - R bisher über `mclapply`: Ein Fehler kam als `try-error` mit der Warnung „k function calls resulted in an error“ zurück und führte zu Folgefehlern („subscript out of bounds“ u. a.) oder still fehlenden Zeilen (sensitivity_rebalancing(), sensitivity_leverage(), bootstrap_study() mit „k Chunks mit Fehler“); ein abgestürztes Kind lieferte `NULL` mit still fehlenden Zeilen; Ausgaben erschienen ungeordnet, Warnungen gingen verloren. Jetzt wird der erste Fehler in Einheitenreihenfolge ausgelöst wie mit `cores = 1`. R unter Windows (PSOCK-Cluster) unverändert.
  - Python und Julia: Warnungen der Einheiten gingen verloren (Python ohne `fork` auch bei nacheinander gerechneten Einheiten, Julia auch mit einem Thread); jetzt wie mit `cores = 1`.
  - Endet ein Hilfsprozess ohne Ergebnis, melden R und Python gleich „par_lapply: Ein Hilfsprozess endete ohne Ergebnis.“, Python in Einheitenreihenfolge (ein früherer Fehler kommt zuerst). In R entfällt die Warnung „k parallel job(s) did not deliver a result“ beim Aufräumen nach einem Fehler.
  - Der Hinweis zu `SIMLEV_THREADS` erscheint an derselben Stelle wie mit `cores = 1` (bisher vor den Einheiten).
- R, Python unter Linux: Kindprozesse enden mit dem Elternprozess, auch nach einem harten Ende (SIGKILL, Speicherwächter, Neustart eines Jupyter-Kerns; Kernhilfe `sl_child_guard`, `PR_SET_PDEATHSIG`); bisher lebten sie dauerhaft weiter (je rund 60 MB). In Python schließt jedes Kind die geerbten Verbindungsenden seiner Geschwister. Unter macOS und Windows wie bisher.
- Julia, mehrere Threads:
  - bootstrap_study() und param_bootstrap() mit fester Zahl `cores ≥ 2`: Alle Aufgaben teilten eine Variable für das Simulationsergebnis; Kennzahlen und Renditen (`keep_returns`) einzelner Pfade konnten zu einem anderen Pfad oder einer anderen Strategie gehören (die gezogenen Pfade waren richtig). Jetzt bitgleich zu `cores = 1`.
  - `r_sprintf` und alles, was darüber formatiert, auf Thread ≥ 2: Die Formatierpuffer stammten aus dem Vorkompilieren und hatten nur einen Platz; es kam ein BoundsError, planning_lumpsum_vs_dca(…, cores = 2) brach ab, bootstrap_study() verlor still Ergebniszeilen, eigener Code mit `Threads.@spawn simulation(…)` war ebenso betroffen. Jetzt werden die Puffer beim Laden neu aufgesetzt und unter einer Sperre ergänzt.
  - planning_lumpsum_vs_dca(): der gemeinsame Zwischenspeicher der Kurse wird nur unter einer Sperre beschrieben (bisher Wettlauf, in Proben nicht beobachtet).
  - Ausgaben der Einheiten gingen verloren oder landeten bei der falschen Einheit, die Thread-Grenze je Aufgabe konnte überschrieben werden (Ergebnisse nicht betroffen).
  - Strg-C während paralleler Einheiten (REPL): Nach dem Abbruch beginnen keine neuen Einheiten mehr (Probe 0,92 s, 5 von 16 Einheiten; bisher 2,40 s, alle 16).

Berichtigt (R-Nachbildungen in Python und Julia, wie R 4.3.3; R selbst unverändert):

- Regeltexte (RExpr: tactical_rules(), regime_subset(), view_prob(), scenario_entropy_pooling(), bootstrap_probability()):
  - `c()` mit Namen wie R (Namen setzen sich zusammen, `[`/`[[` über Namen, Operatoren und Funktionen führen sie wie R); bisher wurden Namen verworfen und `x["b"]` war still NA.
  - `as.Date` mit `origin`, `format`, `tryFormats`, `optional` (Übertragung von R's `strptime`; `%z`/`%s` in der Systemzeitzone; bisher fielen die Angaben still weg); `as.Date(<Text>)`: das erste nicht fehlende Element bestimmt die Vorlage, „2020-01“ ist ein Fehler (bisher in Julia der 1. Januar).
  - Datumswerte als double mit Bruchteilen, NaN und ±Inf (bisher ganze Tage, Bruchteile still abgerundet); Datum − Datum eine Zeitdifferenz in Tagen; `is.finite(<Datum>)` TRUE für endliche Daten (bisher immer FALSE, eine solche Regel wählte still keine Zeile); Math-Gruppe, `round`/`trunc`, `%in%`, `min`/`max`/`sum`, `var`/`sd`, `pmin`/`pmax`, `quantile` mit Datum wie R; `Datum + "2"` ein Fehler. Jahre außerhalb 1000–9999 ohne Auffüllen („53-06-19“, bisher in Julia abgeschnitten). Nach außen bleiben Datumswerte Kalendertage.
  - `rep()` ganz wie R (ändert auch gültige Fälle): `rep(NULL, …)` ist NULL (mit length.out > 0 die Warnung „'x' is NULL so the result will be NULL“), leeres `x` gibt `x` ohne Prüfung von `times`, aufgefüllte Namen `""`, `each = 0` mit `length.out` ein Fehler, „first element used of 'length.out' argument“, Warnungen bei benanntem `x` einmal; `rep(times = Inf)` „invalid 'times' argument“.
  - `ifelse` wertet `yes` nur bei einem TRUE und `no` nur bei einem FALSE aus (bisher immer beide; `ifelse(x >= 0, sqrt(x), -sqrt(-x))` warnte bei nur positiven x); `numeric()` & Co. mit der Länge wie R's `asVecSize`; `var(x, NULL)` wie `var(x)`; Mathefunktionen mit NULL, Text als `digits` bzw. `base` ein Fehler wie R; `^` mit zwei NaN wie R (`NA^NaN` NaN); `log(x, base)` mit NA-Basis ohne „NaNs produced“; `(-Inf)^y` mit y > 2^64 mit R's Warnung „probable complete loss of accuracy in modulus“; `a = b <- 3`, doppelte Formale, `NULL$x`, `NULL[...]`, `!character(0)`, `cumsum(NULL)` wie R; Namen mit Ziffern und Zahlzeichen anderer Schriften nach der Zeichentabelle von glibc 2.39.
  - Meldungen geben Text und Ausdrücke wie R's deparse wieder (Steuerzeichen als `\001`); `||` prüft den Typ; ein einzelnes Surrogat ergibt „unpaired surrogate Unicode point …“.
  - Spalten mit Listen oder komplexen Zahlen: „RExpr: Spalte '<name>' hat einen Typ, den Regeltexte nicht unterstützen (nur Zahlen, Wahrheitswerte, Text und Datum)“; bisher rechneten Python und Julia still mit einer gleichnamigen Größe der Umgebung. Bei doppelten Spaltennamen gilt die erste Spalte. Python: komplexe Spalten nicht mehr still in ihren Realteil umgewandelt.
- Zahlen und Text: `sum`, `prod`, `mean`, `cumsum`, `cumprod`, `cummax`, `var`, `exp`, `log`, `^` mit Text mit R's Meldungen (bisher rechnete Julia mit Zeichencodes, `"ab"^2` ergab 9409 9604, Python wandelte Ziffern-Text still um); RLibm (exp, log, log1p, expm1, log2, log10, sin, cos, tan, tanh, atan) mit R's Warnung „NaNs produced“ einmal je Aufruf, `pow` und `pmin`/`pmax` mit R's Recycling-Warnungen, `pmin`/`pmax` in der Form des ersten Arguments; Bitmuster von NaN und NA wie R (Python `log(-1)` R_NaN, Julia `sqrt(-4)` das NaN der Hardware, NA bleibt in `exp`, `floor`, `sqrt` Bit für Bit; Kern `exp`/`expm1(NA)` NA); Vorzeichen der Null (Python `floor`/`ceiling`/`trunc` behalten −0, Julia `sign(-0)` +0); `median` und `quantile` mit Text, Faktor und Datum wie R bzw. mit eigener Meldung; `rank(ties_method)`, `cor`/`cov(method)` mit Teilnamen wie `match.arg`; `paste(sep, collapse)` nur Text; `var`/`cov`/`cor` mit NULL wie R; `diag(n)` (Python `diag(3)` die 3×3-Einheitsmatrix); Python `pow`, `rank`, `order`, `sort` lesen Matrizen spaltenweise; Python `log(x, 1)` ±Inf bzw. NaN statt ZeroDivisionError.
- Formatieren und Druck: `format()` mit Breite über 999 Zeichen höchstens 999 wie R (bisher fehlte die Zahl ganz oder teilweise); `sprintf("%1$e %1$d")` wie R (bisher Fehler); `format(<Tabelle>, …)` wendet `width`, `nsmall`, `big_mark` usw. je Spalte an (bisher still verworfen); `round`/`signif` mit `digits < 0` auf ganzen Zahlen und mit R's Meldungen; `nchar(NA)` NA für „chars“ und „bytes“ (bisher 2), `nchar(type)` mit Teilnamen; `formatC`, `format`, `print`-Hilfen und `set_options(digits)` prüfen `width`, `digits`, `nsmall`, `justify`, `trim` wie R; druckbare Zeichen nach einer festen Tabelle aus glibc 2.39 (C.UTF-8; bisher nach der Unicode-Fassung der Sprache, Julia zeigte rund 10 000 neuere Zeichen roh); Matrixdruck mit Umlauten im Zeilentitel nach Bytes aufgefüllt; Datumstext ±Inf als „Inf“/„-Inf“; `r_format`/`r_deparse`: Datum als `structure(19753, class = "Date")`, gemischte Vektoren wie `c()`; Julia: leere `RList` druckt `list()`.
- Weitere: `sort_partial`, `order(decreasing)`, `hclust` mit NA/NaN/Inf, `p_adjust` mit `n = Inf`, `approx`/`approxfun` (Prüfreihenfolge, Texte, keine überzählige Warnung „collapsing to unique 'x' values“), `cut` mit NA in `breaks` und in `labels`, `quantile(type)`, `filter`, `seq`/`approx` mit `length.out`, `all.equal` (Abweichung wie R, `tolerance` geprüft), Julia `tabulate(nbins)`, `rle` und `as.numeric(<Text>)` (nur ASCII), Python Nullable-Spalten und `diff`, `hclust("ward")`-Hinweis auf stderr, Pickeln von `dist`- und `scale`-Objekten, ein mehrdeutiger Teilanfang in der internen Hilfe `match.arg` („'arg' should be one of …“): jeweils wie R. Bisher je nach Fall Hängen, Absturz, fremder Speicher, ein Ergebnis oder ein technischer Fehler.

Geändert (Standardwert, neue Option):

- `cores = "auto"` ist der Standard von bootstrap(), bootstrap_study(), param_search(), sensitivity_grid(), sensitivity_rebalancing(), sensitivity_leverage() und planning_lumpsum_vs_dca() (bis 1.6.3 `1`); param_bootstrap() übernimmt ihn über `...`.
  - SimLev rechnet die ersten Einheiten nacheinander, misst ihre Rechenzeit und wählt mit einem gemeinsamen Planer im Kern (`core/slc_prep.cpp`) die Zahl der Läufe und der Kern-Threads je Lauf. Er berücksichtigt die freien Prozessoren, den freien Speicher, die Rechenzeit je Einheit, die Ergebnisgröße und die Startkosten je Sprache; kleine Rechnungen bleiben bei einem Lauf. Unter Linux zählen Prozesse mit niedrigerer Priorität (größerem `nice`) nicht als belegter Prozessor, gleich oder höher priorisierte voll.
  - Höchstens so viele Läufe wie freie Prozessoren (Julia höchstens `Threads.nthreads()`) und wie der freie Speicher trägt; Kern-Threads je Lauf: freie Prozessoren / Läufe, mindestens 1, höchstens `SIMLEV_THREADS`. Nacheinander unter Windows (R), ohne `fork` (Python unter Windows und macOS), in Julia ohne `-t` und auf einem Prozessor.
  - Ergebnisse bitgleich zu `cores = 1`; Ausgaben, Meldungen, Warnungen und Fehler der Einheiten in Einheitenreihenfolge. Kopfzeile von bootstrap_study(): „… auto Kern(e)“. Julia verteilt auch die Studien (bootstrap_study(), param_search(), sensitivity_*(), planning_lumpsum_vs_dca()) auf Aufgaben; Ausgaben, die eigene Funktionen des Anwenders (etwa `metrics`) direkt mit `println`/`print` schreiben, erscheinen dort bei mehreren Aufgaben in der Reihenfolge, in der die Einheiten fertig werden.
  - Eine feste Zahl rechnet wie bisher; mehr als die Zahl der Prozessoren wird mit „Hinweis: <funktion>: cores auf <P> begrenzt (Zahl der Prozessoren).“ begrenzt. Doku: Eine feste Zahl lohnt sich bei rechenintensiven Teilrechnungen, sonst `"auto"`.
  - Ungültiges `cores`: „<funktion>: cores muss "auto" oder eine ganze Zahl ≥ 1 sein.“
- bootstrap_study(progress = TRUE) meldet „Chunk k/n fertig“ bei jedem `cores`, in Einheitenreihenfolge (bisher nur bei `cores = 1` und `"auto"`).
- Kern-Threads (`SIMLEV_THREADS`, qt/pt, t-Copula): höchstens die Zahl der Prozessoren (bisher ohne Einstellung höchstens 8, mit Einstellung bis 64), mehr mit „Hinweis: SIMLEV_THREADS auf <P> begrenzt (Zahl der Prozessoren).“ einmal je Sitzung; in parallelen Läufen je Einheit höchstens Prozessoren / Einheiten. `SIMLEV_THREADS` gilt nur aus ASCII-Ziffern („2.7“, „0x10“, „+3“ als nicht gesetzt; bisher las R „2.7“ als 2).
- Neu: `sharpe_deflated(rho_method = c("cor", "linear"))`: `"linear"` rechnet die mittlere paarweise Korrelation in O(T N) statt über die volle Korrelationsmatrix; das Ergebnis weicht in den letzten Stellen ab und ist in den drei Sprachen gleich. Bei N = 1 200, T = 1 500: R 1,40 → 0,165 s, Python 1,24 → 0,085 s, Julia 1,43 → 0,096 s. Standard `"cor"` wie bisher.
- Regeltexte (tactical_rules(), view_prob() in scenario_entropy_pooling(), regime_subset()) gelten in R, Python und Julia im gemeinsamen Umfang: Spalten, Variablen und eigene Funktionen des Aufrufers, Operatoren, `if` und die Funktionen der Regeltexte. R lehnt andere Funktionen (z. B. `cumprod`, `stats::sd`, `Sys.time()`, `rank`) jetzt mit denselben Meldungen ab wie Python und Julia; Julia sucht nicht mehr in `Base` oder in geladenen Paketen (bisher z. B. `minimum`, `clamp`, rohe MethodErrors bei `isodd`). Eine Funktion von `data` bzw. der Szenario-Tabelle ist jetzt auch in R erlaubt (`when`, `condition`, `expr`). Komplexe Zahlen sind ein Fehler („RExpr: komplexe Zahlen werden nicht unterstützt“). Mehr als 200 verschachtelte Ebenen ergeben überall „RExpr: Ausdruck ist zu tief verschachtelt (höchstens 200 Ebenen)“ (bisher Stapelüberlauf je Sprache verschieden, Julia konnte abbrechen); Vektoren mit mehr als 1e8 Werten „RExpr: Ergebnis wäre zu lang (höchstens 100000000 Elemente)“ (bisher belegten Python und Julia den Speicher); in Python und Julia mehr als 50 offene Klammern „contextstack overflow“ wie R.
- regime_subset(condition): Vektor bzw. Ergebnis des Ausdrucks wird in allen Sprachen wie R mit `as.logical` gelesen (Zahlen ≠ 0 wahr, „TRUE“/„FALSE“, „T“/„F“, „true“/„false“, NA = FALSE); anderer Text, Faktor, Datum, Liste und Matrix sind ein Fehler (bisher in Python jeder nicht leere Text wahr); ein leerer Ausdruck ist ein Fehler.

Neue Ablehnungen und Meldungen (Eingabeprüfung):

- Grundsätze, in allen drei Sprachen gleich: Eingaben werden vor der Rechnung geprüft (vorhanden, Typ, Wertebereich); Meldungen im Stil „<funktion>: <argument> muss …“ aus der Tabelle `eingabe` in `core/meldungen.tsv` (erzeugt mit `core/gen_meldungen.py`), zeichengleich in R, Python und Julia, über einheitliche Prüfhilfen `chk_*` (R `R/pruefen.R`, Python `simlev/_pruefen.py`, Julia `src/pruefen.jl`; intern). Für gültige Eingaben ändert sich nichts. Wo R eine unsinnige Eingabe still annahm, geht die Prüfung vor, auch in R. Bisher liefen solche Eingaben je Sprache verschieden still durch, rechneten falsch oder brachen mit Rohfehlern (R-Meldungen wie „the condition has length > 1“, Python TypeError/KeyError, Julia MethodError/BoundsError) ab.
  - Meldungen nennen den Eingabewert nicht mehr (bisher „, nicht …“, „= …“, „(ist: …)“, „(erhalten: …)“, „(Klasse …)“, z. B. „asset_config: share muss eine einzelne Zahl sein, nicht "0.5".“ → „asset_config: share muss eine einzelne Zahl sein.“). Namen von Assets und Spalten, Zeilennummern, Daten als Ort in `data` und Grenzen bleiben. Prozentangaben zwischen 1 und 100 für Anteile (`share`, `success`): „…; Prozentangaben durch 100 teilen.“.
  - Alle Meldungen von Eingabeprüfungen beginnen mit dem Funktionsnamen (bisher u. a. „start_value muss ein Geldbetrag > 0 sein.“, „LETF 1: expense muss >= 0 sein“, „order_fee/dca_fee: …“; jetzt z. B. „planning_goal: start_value muss …“, „bootstrap_config: letfs[[1]]$expense muss >= 0 sein.“, „sim_costs: order_fee$fixed muss eine einzelne endliche Zahl sein.“). Auswahlargumente melden „<funktion>: <argument> muss einer von "…", "…" sein.“ statt R's „'arg' should be one of …“; gültige Werte und eindeutige Präfixe bleiben. `seed`: „<funktion>: seed muss eine ganze Zahl mit |seed| < 2^53 sein.“; wie in R gilt auch `42.0` als ganze Zahl.
  - Python und Julia: Vektoren der Länge 1 gelten wie in R als Einzelwerte. Python: sehr große Ganzzahlen (≥ 2^1024) ergeben die Meldung wie R `1e400` statt OverflowError; ganze Zahlen erscheinen in Meldungen ohne Exponent („100000“ statt „1e+05“).
  - `data` nur als Tabelle: R data.frame, Python nur `pandas.DataFrame`, Julia nur `RFrame` (bisher auch `dict`, `NamedTuple`, `Dict`, Paar-Vektoren), z. B. „simulation: data muss eine Tabelle mit Spalte 'date' und je Asset einer Kursspalte sein (R: data.frame, Python: pandas.DataFrame, Julia: RFrame; andere Formen vorher umwandeln, z. B. as.data.frame(x), pandas.DataFrame(x) bzw. RFrame(pairs(x)...)).“ Funktionen, die simulation() intern mit selbst umgewandelten Daten aufrufen, sind nicht betroffen.
  - Faktoren (R) bzw. Kategorien (Python, Julia `RFactor`) werden weder als Argument noch als Spalte angenommen, auch nicht als Datumsspalte (bisher still in Text bzw. Datum umgewandelt oder mit den Codes gerechnet): „<funktion>: <argument> darf kein Faktor (Kategorie) sein.“ bzw. „… Spalte '<name>' darf kein Faktor (Kategorie) sein.“. Eine Spalte nur aus NA gilt als Zahlenspalte.
  - Wahrheitswerte nur TRUE/FALSE (`deliverable`, `fractions`, `liquidate`, `details`, `skip`, `ess`, `progress`, `verbose`, `wrap`, `anchored`, `effective`, `intercept`, …); NULL ist ein Fehler (bisher bei `liquidate`/`details` FALSE; bisher galten je Sprache `isTRUE`, `bool()` oder `== true`, Python las Text „FALSE“ als wahr). Signale nur TRUE/FALSE oder 0/1, NA erlaubt (bisher jede Zahl ≠ 0, in Python und Julia Text als wahr).
  - Ganze Zahlen ohne Abschneiden (`n`, `B`, `max_tries`, `window`, `lag`, `span`, `lookbacks`, `top`, `k`, `horizon`, `years` u. a.; bisher 2,5 still zu 2 oder aufgerundet). Gemeinsame Obergrenzen: Laufzeiten höchstens 100 Jahre (36 600 Tage, 1 200 Monate), Anzahlen höchstens 10^8, Raster höchstens 10^6, Meldung „<funktion>: <argument> darf höchstens <grenze> sein.“ `years` nur ganze Jahre, auch bei Quartals- und Monatsdaten (gebrochene Jahre als künftige Funktion vorgemerkt).
  - Unbekannte und doppelte Argumente in `...` und doppelte Namen in `sim_args`: „<funktion>: unbekanntes Argument '<name>'.“ bzw. „… doppeltes Argument '<name>'.“ (bisher R „unused argument“ bzw. still das erste, Julia still das letzte). Felder von Listen-Assets: „unbekanntes Feld '<feld>' in Asset '<asset>'“, mehrfach, unbenannt (bisher Tippfehler wie `sprad` still ohne Spread).
  - Datumsangaben nur als Datum, Datum-Uhrzeit oder Text „JJJJ-MM-TT“ der Länge 1 (keine Zahl als Tage seit 1970); Datumsspalten aufsteigend ohne NA, wo die Rechnung das braucht; Datum-Wert-Tabellen (cpi, risk_free, ter, rate, fx, yield) mit fehlendem Datum: „<arg>: Datum fehlt in Zeile n.“ (bisher brach R ab, Python und Julia übergingen die Zeile).
- Engine und Konfiguration: asset_config() (`spread` endlich, `deliverable`, `start`, `tax_regime`, `signal_buy`/`signal_sell` als einzelner Name); Listen-Assets wie asset_config() geprüft (bisher liefen negative Spreads mit Geld aus dem Nichts, Teilfreistellung über 100 % und negative Anteile still durch); create_strategy(), strategy_validate(), strategy_add_asset() (ein vorhandener Name überschreibt nicht mehr still: „Ein Asset mit diesem Namen ist schon in der Strategie; zum Ändern strategy_update_asset() verwenden.“), strategy_update_asset() (unbekannte Angaben bisher nur eine Warnung), strategy_remove_asset(), strategy_from_weights(); simulation(): `start_value` endlich, `risk_free` als einzelne Zahl oder Name einer Zahlenspalte, Spalte `.filled` in `data` (schaltete den Handel still ab), Basiszinsspalte ohne NA und numerisch (NA bisher still 0), Signalspalten, Julia doppelter Asset-Name; Bausteine dca_plan(), rebalance_plan() (`span` eine ganze Zahl von 1 bis 2147483647, `event_weight` benannt, `days`), sim_costs() und `order_fee` (einzelne Zahlen, `max` auch Inf, keine doppelten Felder), harvest_rule(day) (nur ASCII-Ziffern, Monat 01–12, Tag 01–31; „harvest_rule: day im Format 'MM-TT' (Monat 01 bis 12, Tag 01 bis 31) und vor dem 31.12. angeben (z. B. '12-15').“), income_tariff(), income() (`start` ein ganzes Planjahr ≥ 1), tax_tariff() (UTF-8-BOM übergangen, Ordner, nicht UTF-8, fehlendes Anführungszeichen, doppelte Pflichtspalte, fremde Ziffern und Unicode-Leerraum mit Meldung), wrapper_config(), wrapper_nav(), rebalance_trigger() (`type`, `threshold`, Spaltennamen, vorhandene `out_col` nicht mehr still überschrieben, Teil-Trigger nur mit erlaubten Feldern), index_bond(), index_money_market(), index_currency_hedged() (`yield` je Kuponperiode > −100 %, Zinsspalten numerisch, `local` in der Länge von `data`, 0 Datenzeilen ein Fehler), result_analysis(), format_result() und format_summary() (Julia).
- Bootstrap und Studien: bootstrap() und bootstrap_study() (`n`, `method`, `ess`, `ess_grid` nur Zahlen und Wahrheitswerte, `max_tries`, `params` einschließlich `n_regimes`, `vol_window`, `tail_prob`, `both_tails`, höchstens 64 MS-GARCH-Regime, Prüfung vor der Vorberechnung, Text- und Faktorspalten, ESS mit weniger als 4 Renditen; `burn_in`, `chunk_size`, `chunk_dir` (bisher `""` ins Wurzelverzeichnis), doppelte Strategienamen, Strategien wie in simulation() vor dem Ziehen geprüft, eigene Kennzahlen mit eindeutigen Namen, `benchmark`, `sim_args`, `metrics`, `start`, `map`); Zwischendateien in `chunk_dir` werden atomar geschrieben, eine beschädigte bricht mit „Zwischendatei von Chunk <k> in chunk_dir ist unvollständig oder beschädigt …“ ab; bootstrap_config() (`indices`, `aux`, `letfs` als Liste von Listen, `rate_basis`, `ter_basis`, `days` > 0, `spread` ≥ 0, `regime_index`); bootstrap_data() (`i`; eine einzelne Pfadmatrix bzw. Tabelle wird wie dokumentiert angenommen), bootstrap_validate(), bootstrap_probability() (mindestens eine Bedingung), bootstrap_study_metrics(), bootstrap_block_length(), bootstrap_pooled() (`n`, `years`, `L` höchstens 100 Jahre, `country_weights` nach Namen zugeordnet statt nach Position, `target`, fehlende Spalten, unsortiertes Datum); sensitivity_grid(), sensitivity_rebalancing(), sensitivity_leverage(), series_leverage() (eine fehlende Indexspalte ergab in R still eine Reihe nur aus Kosten), planning_lumpsum_vs_dca(), param_range() (NaN/Inf, `n` höchstens 10^6), param_space(), param_search(), param_plateau(), param_bootstrap() (`ids`, `top`, `map`, `include`). Eigene Kennzahlen aus `metrics` in den Sensitivitäten und param_search() werden wie in bootstrap_study() geprüft (unbenannt, leer, doppelt oder gleich einer festen Spalte; bisher je Sprache verschiedene Tabellen).
- Entnahme und Planung: withdrawal_rule() (`type`, `rate` 0–100, `cpr_years` und `ratchet_gap` höchstens 100), withdrawal_horizon() (ganze Jahre von 1 bis 100), withdrawal_cohorts() (Spalten numerisch, `cape`/`base_rate`/`inflation` vorhanden und ohne NA, `wrap`), withdrawal_paths() (`start`, `cape` als Pfadspalte), withdrawal_simulation() (Renditen ohne NA und endlich, Inflation > 0 und endlich, `horizon`, `years`, `income`, Felder mit mehr als zwei Dimensionen), withdrawal_max_rate(), withdrawal_perfect_rate(), series_shift_return(), portfolio_returns() (`candidates`, Gewichte endlich mit Summe > 0), planning_goal() (`n_grid`, `n_sim` ganze Zahlen), result_index() (`base` > 0).
- Forschung und Statistik: overfit_pbo() (`S` eine gerade ganze Zahl von 2 bis 24; S = 26 brauchte rund 1,7 GB, S = 28 über 6 GB: „overfit_pbo: S darf höchstens 24 sein (choose(24, 12) = 2704156 Aufteilungen der CSCV; größere S brauchen zu viel Speicher).“), overfit_pbo(), sharpe_deflated(), sharpe_haircut() und overfit_reality_check() mit Renditematrix (`dates` je Zeile ein Datum, aufsteigend, ohne NA; keine unendlichen Renditen; logische Spalten nicht als Renditen; bisher rechnete R mit unsortierten Daten still mit verschobenen Perioden), sharpe_probabilistic(), sharpe_deflated() (`id`; bisher in Python 0 und negative von hinten gezählt), sharpe_haircut() (`n_tests` bis 10^8), sharpe_test(), sharpe_min_track_record(), overfit_walk_forward() (`step = 0` lief bisher endlos), signal_analysis(), result_heatmap().
- Taktik und Signale: signal_sma(), signal_ema(), signal_crossover(), signal_momentum(), signal_drawdown() (bisher schaute `window ≤ 0` in R in künftige Kurse), signal_volatility(), signal_combine(), signal_state(), momentum_score() und tactical_rotation() (`lookbacks` ganze Zahlen von 1 bis 1200 Monaten; bisher rechneten negative Rückblicke still mit künftigen Kursen), tactical_rules() (je Regel nur `when` und `weights`; Tippfehler wie `weight` bisher still ohne Gewicht), tactical_target_volatility(), tactical_conditional_volatility(), tactical_glidepath(), tactical_blend(), tactical_simulation().
- Abhängigkeit, Regime, Optimierung, Backcast, Szenarien: copula_fit(), tail_dependence(), dependence_dcc(), dependence_analysis() (Zustandsspalte gleichen Namens überschrieb bisher still die Rendite), quantile_regression(), tail_regression(), tail_covar(), dependence_validate(), regime_hmm(), regime_states(), portfolio_optimize(), portfolio_frontier(), portfolio_risk_contributions() (Gesamtrisiko 0 und Ledoit-Wolf mit d² = 0 mit eigener Meldung), portfolio_cpcv(), portfolio_rolling(), backcast_fit() (unendliche Kosten ergaben bisher ein Ergebnis an der Suchgrenze; `lag = "auto"` ohne bestimmbare Korrelation: „backcast_fit: lag = "auto": keine Korrelation bestimmbar (mindestens 30 gemeinsame Renditen mit Schwankung nötig); lag angeben.“), backcast() (mit Fit sind Modellangaben in `...` ein Fehler, bisher still ignoriert), view_mean(), view_prob(), view_vol(), scenario_entropy_pooling(), scenario_copula(), scenario_risk(), scenario_crisis() (Summe der Gewichte ≤ 0: „scenario_crisis: Summe der Gewichte muss positiv sein.“), plot() einer Abhängigkeitsanalyse.
- Datenaufbereitung, Grafik, Hilfen: series_align(), series_check() (`columns` ohne doppelte Werte), series_align_macro() (`lag` ≥ 0, `name` keine vorhandene Spalte), series_convert_currency(), index_total_return(), series_deflate(), series_splice() (genau eine Wertspalte je Quelle), portfolio_template(); export_dashboard() (`x` aus simulation() vor dem Öffnen der Datei geprüft, bisher schrieb R eine fremde Grafik; `width`/`height` 3 bis 100 Zoll, plot_dashboard() in Python und Julia 300 bis 10000 Pixel), plot(<SimLevResult>) (unbekannte benannte Argumente ein Fehler, bisher in R ignoriert, in Python und Julia eine Warnung; Farbnummern als Text nur aus ASCII-Ziffern; Farben ±Inf bzw. ≥ 2^31 transparent wie in R), plot(<SimLevParamSearch>) ohne endliche Kennzahl, interner Optimierer (`maxit` ab 2^31, Zielfunktion ohne Wert). Python: Tageszahlen ±Inf oder |x| ≥ 2^63 werden auf jeder Plattform NaT. Python und Julia: `summary()`/`plot()` ohne Methode „summary: keine Methode für dieses Objekt.“; Julia `nrow`, `ncol`, `rows`, `inherits`, `attrs`, `isna_strict` mit Meldungen statt MethodError.
- Python: signal_state() und Signalbedingungen in tactical_rules() nehmen pandas-Felder mit fehlenden Werten an (`pd.array([True, pd.NA], dtype="boolean")`, `Int64`) wie R `c(TRUE, NA)`. Python und Julia: ein Textvektor nur aus NA gilt wie in R nicht als Signal.

Schneller (Messungen der Pakete, Median, vorher → nachher; die Maschine war dabei meist durch einen zweiten Agenten belastet, Werte unter etwa 3 ms schwanken um ±15 %; Ergebnisse bitgleich, soweit nicht oben genannt):

- simulation() und Auswertung: Schiefe und Wölbung in einer Schleife über d·d statt pow (`calculate_skewness()` + `calculate_kurtosis()`, 30 Jahre Tagesrenditen) R 0,886 → 0,427 ms, Python 0,705 → 0,226 ms, Julia 0,845 → 0,298 ms; die Werte ändern sich in den letzten Bits (in 2 103 Zufallsfällen bis 6e-14 relativ, bei |Schiefe| < 1e-4 einmal 2,4e-12; gegen den exakten Wert gleich genau wie pow), gedruckte Ausgaben unverändert. Tagesengine (30 Jahre, 4 Assets, Sparplan, Rebalancing) R ohne Steuer 1,47 → 1,20 ms, Gebühr und Vorabpauschale 2,37 → 2,00 ms; Kennzahlen R 2,21 → 1,96 ms; interne Rendite mit Einzahlungen je Aufruf R 206 → 122 µs, Python 205 → 114 µs, Julia 207 → 124 µs; `risk_free = 2` über 30 Jahre R 5,98 → 5,68 ms, Python 5,42 → 4,62 ms, Julia 4,96 → 3,69 ms; Prüfung der Kursspalten in R 1,96 → 1,15 ms; Julia mit Basiszinsspalte 16,4 → 6,4 ms; Python (30 Jahre, 4 Assets, mit Steuer) 11,2 → 9,5 ms, kleine Läufe (365 Tage) 1,559 → 1,195 ms. Einkommensteuer im Tarifweg: 1 Mio. Jahresabschlüsse mit Günstigerprüfung 815 → 562 ms.
- index_bond() (30 Jahre Tagesdaten): Standardverfahren R 2,51 → 1,42 ms, Python 1,71 → 1,22 ms; `method = "duration"` R 3,70 → 1,78 ms, Python 2,30 → 1,44 ms, Julia 10,7 → 8,4 ms.
- bootstrap() (1 000 Pfade × 2 520 Zeilen): R stationary 362 → 299 ms, Julia 234 → 200 ms; bootstrap_block_length() bzw. `L = "auto"`, n = 50 000: R 217 → 110 ms, Python 35,8 → 19,4 ms, Julia 47,5 → 33,9 ms. R bootstrap_study() mit 21 334 Warnungseinträgen: Zusammenfassung 2 609 → 61 ms (wuchs bisher quadratisch). Aufteilung von 100 000 Pfaden in Chunks: Python 113 → 3,2 ms, Julia 74 → 14 ms.
- Entnahme: withdrawal_cohorts() (85 Jahre Monatsdaten, 660 Kohorten) Python `"quarter"` 285 → 13,1 ms, `"year"` 89,3 → 13,9 ms, Julia 18,7 → 10,0 ms; Python Ausgabe eines Anlagehorizonts 14,8 → 1,3 ms; gewichtete Quantile in summary() (Python, N = 50 000) 5,4 → 1,9 ms.
- dependence_validate() (150 Pfade): R 0,452 → 0,170 s, Python 0,339 → 0,149 s, Julia 95,3 → 74,7 ms. Python regime_states() 56,4 → 0,8 ms, regime_subset() 55,8 → 1,8 ms.
- backcast_fit(method = "grid"), n = 8 000, 1 201 Punkte: structural R 1,771 → 0,717 s, Python 0,849 → 0,318 s, Julia 0,937 → 0,441 s; linear R 1,907 → 0,882 s, Python 0,860 → 0,320 s, Julia 7,83 → 0,44 s; spline Python 1,555 → 0,347 s, Julia 1,725 → 0,486 s. Julia `model = "linear"` (Brent) 89,8 → 14,2 ms.
- Optimierung (N = 60): portfolio_risk_contributions() mit Ledoit-Wolf R 0,229 → 0,115 s, Python 0,107 → 0,055 s; Python portfolio_optimize() mit Ledoit-Wolf 0,106 → 0,060 s; Julia `max_sharpe` 81,2 → 53,0 ms; `min_cvar` (T = 1 260, N = 30) Julia 0,796 → 0,453 s. portfolio_rolling() in R (6 Anlagen, 20 Jahre): Quartal/Woche 0,165 → 0,047 s, Monat mit risk_parity 0,627 → 0,248 s.
- Forschung: param_plateau() und print/summary einer Rastersuche (P = 9 261) R 2,164 → 0,157 s, Python 3,011 → 0,110 s, Julia 0,296 → 0,016 s; Python overfit_reality_check() (K = 25) 0,126 → 0,045 s; overfit_pbo() wöchentlich mit Datum Python 70,7 → 49,3 ms, Julia 71,4 → 40,6 ms; Julia param_bootstrap() hält die Studienergebnisse nicht mehr global fest (12 × 16 MB: 183 MiB → 0 MiB nach GC).
- Analyse und Taktik: Python result_analysis() (3 Reihen, 60 Jahre) 0,265 → 0,090 s, Julia 66,9 → 54,4 ms; R tactical_rules() (60 Jahre, 5 Regeln) 94 → 22 ms; series_splice() R 134 → 52 ms, Python 43,4 → 22,7 ms.
- Grafik: plot(<SimLevWeights>) (45 Jahre, 5 Spalten) Python 0,878 → 0,085 s, Julia 0,390 → 0,039 s; R plot(<SimLevResult>) (PDF) 0,275 → 0,140 s; Python plot_dashboard() 61,9 → 22,8 ms.
- Regeltexte (Python, Julia): Julia `%in%` über Mengen (`sum(s %in% t)` mit 40 000 Texten 6,78 s → 0,0057 s); Julia Spalten erst beim Zugriff umgewandelt (`eval_r` mit 200 Spalten 14 749 → 177 µs); `rep()` Julia `rep(1, 1e7)` 6,81 s → 70 ms, Python `rep(1:2, each = 5e6)` 541 → 82 ms; Python Datumsergebnis mit 100 000 Tagen 24,0 → 5,9 ms; Python `pmin`/`pmax` mit 3 Argumenten 2,99 → 0,27 ms. Speicher: Zwischenspeicher der Regeltexte höchstens 1 000 Einträge (nach 20 000 verschiedenen Regeltexten Python 3,3 statt 66,0 MiB, Julia 2,7 statt 54,1 MiB); Python `rep()` und Konstruktoren mit 8 statt 16 Byte je Wert.
- Quantile mit vielen Wahrscheinlichkeiten (n = 20 000, 5 000 probs; Python, Julia) 14,2–23,7 → 1,5–1,6 ms; Python `r_format` mit 1 000 Werten 3,40 → 1,08 ms; Python Backcast mit `accrual = "geometric"` (Vorbereitung) 18,5 → 2,1 ms.
- R über die Kerne (je Aufruf): sd (n = 250) 9,0 → 6,8 µs, var 10,4 → 7,6 µs, `cor(x, y, kendall)` (n = 200) 114 → 62 µs, filter (n = 2 500) 71,7 → 45,3 µs, hclust (N = 30) 39,0 → 29,4 µs; dist (Kern, alle drei Sprachen, eine Schleife je Methode) R 60 × 400 euklidisch 1 253 → 713 µs.
- `cores = "auto"` (P = 2, ohne Fremdlast) gegen `cores = 1`: R bootstrap_study() mit 400 Pfaden 1,06 → 0,78 s, sensitivity_grid() mit 24 Punkten R 0,85 → 0,55 s, Python 0,87 → 0,62 s; mit niedriger priorisierter Last daneben (R, 24 Einheiten zu 40 ms) 0,969 → 0,542 s; Julia (`-t 2`) sensitivity_rebalancing() mit 12 Einheiten 0,522 → 0,347 s, bootstrap_study() mit 8 Chunks 0,340 → 0,224 s. Python bei vielen leichten Einheiten (`bootstrap(n = 2000)`) 0,161 → 0,138 s. Kleine Rechnungen bleiben bei einem Lauf.
- Julia: erste Aufrufe nach dem Laden (die Vorkompilier-Arbeitslast übergibt die Daten als `RFrame`; bis dahin brachen 13 von 21 Schritten still ab): dependence_analysis() 4,58 → 0,35 s, regime_hmm() 2,77 → 0,08 s, bootstrap() 0,98 → 0,08 s, tactical_rotation() 1,77 → 0,31 s, portfolio_optimize() 0,90 → 0,24 s.
- Laufzeit gegenüber 1.6.3 (`tests/werkzeuge/bench/run.py` auf der ruhigen Entwicklungsmaschine, je Lauf ein frischer Prozess, ein Faden; fünf Runden mit 1.6.3 und 1.6.4 abwechselnd, je Aufgabe Median der Rundenmediane aus je 3 Läufen): deutlich schneller simulation() über 30 Jahre mit Steuer, Sparplan und Rebalancing (S30) Python 8,2 → 5,4 ms (−34 %), Julia 9,4 → 3,7 ms (−61 %), erster Aufruf in Julia 251 → 122 ms (−51 %); erster Aufruf von dependence_analysis() in Julia (T5) 360 → 61 ms (−83 %). Python withdrawal_simulation() mit 2 000 Pfaden × 30 Jahren (T4) 8,3 → 8,1 ms, mit Steuern (T4s) 9,1 → 8,7 ms, innerhalb der Streuung (1.6.4 nach Behebung einer vor der Veröffentlichung gefundenen Verlangsamung der neuen NA-Prüfung eigens gemessen: fünf frische Prozesse, Median der Rundenmediane, Spannen 7,7–9,7 ms bzw. 8,7–11,8 ms). Die übrigen Aufgaben (bootstrap() stationär und GARCH, bootstrap_study(), Entnahme mit Tarifweg, dependence_analysis(), portfolio_optimize() mit min_cvar und hrp, MS-GARCH-Schätzung) liegen in allen drei Sprachen innerhalb der Streuung der Runden (Mediane −29 % bis +25 %, die Spannen der Runden überlappen; Nachmessungen mit sechs Prozessen je Fassung zeigten bei R T2, T4t, T7 und Python T1, T2 keine Änderung). Laden: R 11 → 13 ms, Python 274 → 256 ms, Julia 0,74 → 0,79 s (innerhalb der Streuung).

Langsamer:

- R optimize (intern) über den Kern: zunächst 17,6 → 29,2 µs je Aufruf mit einer billigen Zielfunktion (gut 10 µs Verwaltung je Aufruf); danach mit der Schleife der Zielfunktionsaufrufe in C 22,6 → 16,2 µs (spätere, eigene Messung; gegen 1.6.3 nicht eigens gemessen). R approx (intern) 28,4 → 30,6 µs bzw. 111 → 125 µs; R dist zunächst 657 → 737 µs (danach schneller, siehe oben). Bei den Likelihoods in SimLev fällt das nicht ins Gewicht.
- Julia: Vorkompilieren beim Bau 208 → 293 s, Speicherspitze 2,53 → 2,97 GB (rund 3 GB freier Arbeitsspeicher nötig); erster Aufruf von simulation() 0,084 → 0,094 s und rebalance_trigger() 0,069 → 0,117 s.

Entfallen (ohne Aufrufer bzw. Leser; Ergebnisse unverändert):

- Kern: der Zustandswert `S_CPI1` der Entnahme (immer 1), der Schalter „nur Wert ohne Gradient“ des DCC, der seit 1.1.0 unerreichbare sGARCH-Zweig der GJR-Zielfunktion, `TariffCore::diff`, die Einsprünge `simlev_c_engine_open_lots_n`/`simlev_c_engine_open_lots` der C-Schnittstelle (R nutzt die kompakte Lot-Ausgabe weiter) und `refund_due` aus `simlev_c_engine_counts`; der interne Einstieg `hmm_forward_backward` samt R-Hülle `.hmm_forward_backward`, Python `simlev._ext.hmm_forward_backward` und Julia `DependenceCore.hmm_forward_backward` (`hmm_em` ruft `hmm_fb_raw` weiter direkt).
- R: `.show_arg_s`, immer wahre Bedingungen in sharpe_test() und plot.SimLevResult(), die unerreichbare Behandlung von `try-error`-Chunks in bootstrap_study().
- Python: interne Felder ohne Leser der Simulation (Klasse, Lieferbarkeit, Tagesindex je Asset, `kapest_rate`, `due_info`, `refund_due`), der Zweig `compact` der Engine-Hülle, `_sim_blocks._show`, `_vec_of`, `_cls`, `config._cls_all`, `config._r_class`, `_fmt_any`, `_fmt_nan`, `_wshow`, `_rshow`, `bootstrap._show`, `data_prep._fmt_num`, `deep_analysis._r_class`, die Zweige für `dict` und eindimensionale Felder in `_scen_frame`, ungenutzte Hilfen im Regelausdruck und im Zahlformat, ungenutzte Importe.
- Julia: interne Felder ohne Leser (`kapest_rate`, `due_info`, `refund_due`, `Cfg.tax_rate`), RLibm `atanh`, `asin`, `acos`, `sinh`, `cosh`, `lgamma_c`, `atan2`, `RParallel._add!`, `_blk_show`, `_blk_vec`, `_cls_all`, `_blk_cls`, `_r_class1`, `_check_taxable_income`, `_fmt_any`, `_fmt_nan`, `_wshow`, `_rshow`, `_show`, `_showable`, `_fr_class`, `_r_class`, `_fmt_vec`, ungenutzte Importe; die Übergangsformen der Zeichenfunktionen („nur SVG-Text“, Daten `nothing`; der exportierte Konstruktor `SimLevPlot(svg)` bleibt).
- Python und Julia: die unerreichbaren Zweige für `start = Inf`/`end = -Inf` in withdrawal_simulation(income), die Textfehler und das Recyceln ungleicher Längen in signal_state(), die nie genutzten Parameter `file` interner Grafikhilfen.
- Zusammengelegt (je eine Fassung): Mittelwert und Varianz von GARCH, MS-GARCH, GPD und Kerndichte (`slc_mean`, `slc_var_m`), die NaN-Regeln (`slc_quiet`, `slc_lnan`), die Rechnung je Element von pt/qt für einen und mehrere Threads, die Gewichte der Erstattung der Tagesengine; R Periodenenden (`.period_ends`) für bootstrap_pooled(), portfolio_returns() und die Entnahme, Hilfen der C-Hüllen in `huelle_r.h`; Python `print()` der Ergebnisklassen (vorher zwölf gleiche Methoden), var() über denselben Kernweg wie cov(); Python und Julia Zahl als Text über den Kern `sl_r_as_character_real` wie R's `as.character`; doppelte kleine Hilfen in Python und Julia.
- Repository: die Logo-Varianten `r/man/figures/simlev-blue.png` und `simlev-green.png` liegen jetzt in `assets/`.

Intern, Bau, Doku und Tests:

- Kern: Längenprüfungen der Hüllen (R `.Call`, Python-Erweiterung, Julia `ccall`) für Projektion, QP, CVaR/CDaR, Quantilsregression, Kendall, rollierende Kovarianz, MS-GARCH, Optimierer, Viterbi, Kerndichte, Brent; Bereichsprüfungen ohne Ganzzahlüberlauf (Momentum-Rückblick, Spaltensummen mit Zeilenauswahl, Tage außerhalb ±1e9, Periodenzahl der Entnahme in 64 Bit); Fehler statt still falscher Werte oder endloser Suche bei nicht endlichen Angaben in Bootstrap-Kernen, Brent-Suche, t-Copula, Quantilsregression, HMM, Zielplanung, MS-GARCH ohne Speicher; formatC mit großer Breite schreibt den ganzen Text (bisher ab Breite 8 705 fremder Speicher, ab etwa 100 000 Absturz in Python und Julia); Teilsortierung, hclust, p.adjust und cov2cor ohne Zugriff außerhalb der Felder; R-Hülle allokiert unter `R_UnwindProtect`, Python-Hülle prüft jede neue Zahl. Über die öffentlichen Funktionen kommen solche Werte nicht an bzw. die Hüllen melden sie vorher.
- Python, Bau: Das Datenverzeichnis `simlev.data` (Tarifdatei, Anlageklassen, R-Farben) steht als Paket in `pyproject.toml`; setuptools warnt beim Bau nicht mehr, dass `simlev.data` in `packages` fehlt. Inhalt von Wheel und sdist unverändert.
- Julia, Doku: README, `examples/schnellstart.jl` und `examples/tutorial.md` legen die Daten als `RFrame` an und nennen nur noch `RFrame` als Eingabe (eine NamedTuple-, Dict- oder DataFrame-Tabelle lehnt simulation() seit 1.6.4 ab). Python- und Julia-README: `result.trades` enthält je Asset `buys`, `sells` und `taxes` (bisher als „alle Buchungen (Lots, …)“ beschrieben). Neues Werkzeug `tests/werkzeuge/precompile_check.jl` führt die Vorkompilier-Arbeitslast mit sichtbaren Fehlern aus.
- Doku: Rd-Seiten, Python- und Julia-Docstrings nennen die neuen Grenzen und den Standard `cores = "auto"`; veraltete Verweise in `r/.Rbuildignore`, `julia/.gitignore`, `STRUKTUR.md`, den DEVELOPING-Dateien und `tests/schnittstelle/README.md` berichtigt.
- Tests (Ordner tests des Repositorys):
  - Die Vergleiche der Referenzfälle in Python (`tests/lib/reftree.py`) und Julia (`tests/lib/faelle.jl`, damit auch `tests/werkzeuge/gleichlauf/vergleich.{py,jl}`) kennen das Stufenmodell; Toleranz nur für die Teile in `tests/lib/toleranz.tsv`, Text, Druck, Konsole und Warnungen zeichengleich, alles andere bitgleich (Schalter `SIMLEV_LAX_NA`, `SIMLEV_STRICT_ZERO` unverändert).
  - Katalog `tests/{gleichlauf,fehler,ausgabe}/faelle` mit R 1.6.4 neu erzeugt; Fälle, die seit 1.6.4 ungültig sind, neu gefasst, der bisherige Aufruf jeweils als eigene Fehlerzeile; Tabellenzeilen kennen `nur = "py" | "jl"`; neue Fälle zu ungültigem `cores`, zu `rep()`, `var` mit NULL und den Regeltexten; `tests/schnittstelle/api.json` neu geschrieben (nur Zeilennummern). Die Python- und Julia-Tests mit alten R-Meldungen sind damit grün.
  - Die Zufallsprüfungen vergleichen gegen abgelegte Ausgaben von R 1.6.4 (`tests/werkzeuge/gleichlauf/run.py --ref-erzeugen 164` mit einer Bibliothek von R 1.6.4). Erzeugt in 14 min 18 s, größter Prozess 2,71 GB; die vollen Dateien sind inhaltlich gleich den Ausgaben von R neu im Finaltest, gegen die Python und Julia in allen 23 Familien bitgleich waren. `tests/werkzeuge/bench/bench.jl` übergibt die Daten als `RFrame` (die NamedTuple-Tabellen lehnt 1.6.4 ab; bis dahin brach die Julia-Messung bei S30 ab).
  - Berichtigt: `tests/lib/reftree.py` mit `np.datetime64("NaT", "D")` (unter numpy 2.5 bisher 540 DeprecationWarnings); Julia-Übersetzungen zweier Breitenfälle in `tests/werkzeuge/breite/`.

## SimLev 1.6.3

Patch (R/Python/Julia). Schneller und schlanker in allen drei Sprachen und im gemeinsamen Kern, in Julia mit kürzerer Ladezeit. Ergebnisse, Ausgaben, Meldungen und Warnungen sind bitgleich zu 1.6.2, außer bei den Punkten „Berichtigt:“ unten. Die öffentliche Schnittstelle bleibt gleich; in Python entfällt nur die nie erreichte Klasse `planning.WithdrawalPathsPB`.

- Berichtigt: bootstrap_config() prüft die Felder der Hebelprodukte (`letfs`) auf Typ und Länge, in allen drei Sprachen mit derselben Meldung.
  - `leverage`, `expense`, `spread`, `rate_basis`, `ter_basis`: einzelne endliche Zahl („LETF i: <feld> muss eine einzelne endliche Zahl sein“).
  - `finance`, `days`: einzelne endliche Zahl oder Name einer Zusatzreihe aus `aux` („LETF i: <feld> muss eine einzelne endliche Zahl oder der Name einer Zusatzreihe aus aux sein“).
  - `base`, `name`: einzelner Text, nicht NA („LETF i: base muss ein einzelner Name (Text) sein“ bzw. „LETF i: name muss …“).
  - Bisher gingen Vektoren, Text, logische Werte, NA, unendliche Werte und in R ein Faktor als `base` still durch; bootstrap() und bootstrap_study() rechneten sie über einen Rückfall in der Sprache. In R griff `base = factor("eu")` dabei über den Faktorcode auf eine falsche Spalte zu, ohne Meldung; Python und Julia nahmen andere Eingaben an als R. Jetzt: Fehler beim Erstellen der Konfiguration. Für gültige Eingaben ändert sich nichts.
- bootstrap(), bootstrap_study(): Der Pfad entsteht immer im Kern; der Rückfall in der Sprache entfällt (R `.letf_returns`, Python und Julia `_letf_returns`, mit den Spaltenhilfen).
- Berichtigt: bootstrap_study(chunk_dir): Die Chunk-Dateien tragen eine Sprachkennung.
  - Namen: R `chunk_<Nr>_seed<Seed>[_<keep_returns>][_keep<k>]_r.rds` (saveRDS), Python `…_py.pkl` (pickle), Julia `…_jl.bin` (eigenes Binärformat, siehe „Nur Julia:“).
  - Bisher hießen die Dateien in allen drei Sprachen `….rds`, mit drei verschiedenen Formaten; ein gemeinsames Verzeichnis ließ eine Sprache an den Dateien einer anderen scheitern.
  - Jetzt bricht die Studie vor der Rechnung ab, wenn zu einem Chunk nur eine Datei einer anderen Sprache oder der Form bis 1.6.2 vorliegt, in allen drei Sprachen mit derselben Meldung: „chunk_dir: '<Datei>' stammt von einer anderen Sprache oder einer älteren Fassung von SimLev (bis 1.6.2) und wird nicht gelesen; je Sprache ein eigenes Verzeichnis verwenden.“ Chunk-Verzeichnisse aus 1.6.2 werden nicht mehr gelesen; der Lauf muss neu beginnen.
- Kern (`core/`), bitgleich:
  - simulation() und alles, was darauf aufbaut: Vorbereitung und Auswertung schlanker (Kalenderdatum je Tag fortgezählt, Termine bei lückenlosen Tagen über den Index, Zeilensummen ohne Kopie, Mittel und Varianz der Tagesrenditen einmal statt dreimal, Kursreihen erst beim ersten Split kopiert). Instruktionen im Kern (callgrind, simulation() über 30 Jahre mit 4 Anlagen bzw. bootstrap_study() mit 20 Pfaden): Vorbereitung −56 % bzw. −39 %, Auswertung −10 % bzw. −12 %, Kern insgesamt −18 % bzw. −15 %.
  - copula_fit(), dependence_analysis() mit t-Copula, scenario_copula(): eine Profil-Likelihood weniger je Fit (der Wert am Ergebnis der Brent-Suche wird gemerkt).
  - Neue interne Einsprünge, die die Sprachen nutzen: gleitendes Maximum (`roll_max_core`, für signal_drawdown(window)), kompakte Ausgabe der offenen Lots der Tagesengine, Spaltensummen über einen Zeilenindex (`sl_r_colsums_idx`, für overfit_reality_check()), Bootstrap-Pfad aus Quelle und Zeilenindex (`sl_boot_path_src`, Python und Julia).
- tax_tariff() ohne eigene Datei (und damit simulation() mit income_tariff()) liest die mitgelieferte Tarifdatei je Sitzung einmal, in allen drei Sprachen gleich: Schlüssel sind Pfad, Größe und Änderungszeit; gemerkt nur ohne Warnung; jeder Aufruf erhält eine eigene Kopie.
- Studien mit Fonds-Wrappern (sensitivity_grid(), sensitivity_rebalancing(), param_search(), bootstrap_study()): Der Anteilswert eines Wrappers wird bei gleichen Daten, Wrapper und Splits einmal je Studie gerechnet, wenn die innere Rechnung ohne Meldung und ohne Warnung blieb; sonst wie bisher je Lauf.
- In allen drei Sprachen schneller über dieselben Wege: signal_drawdown(window) mit dem gleitenden Maximum des Kerns (O(n) statt O(n · window)); overfit_reality_check() mit Spaltenmitteln ohne Zeilenkopie; withdrawal_max_rate() bereitet die Renditequelle nur im ersten Suchschritt auf; backcast_fit(method = "grid") rechnet die Modellrenditen je Gitterpunkt einmal und nur im Fit-Fenster; portfolio_optimize(), portfolio_rolling() und portfolio_risk_contributions() mit Ledoit-Wolf ohne Zeilenschleife; tactical_conditional_volatility() mit beiden Quantilen in einem Aufruf; param_plateau() und die Nachbarschaften des Rasters ohne Schleife je Punktpaar.
- Laufzeit gegenüber 1.6.2 (Median; 1.6.2 und 1.6.3 abwechselnd, je Lauf ein frischer Prozess, ein Faden; 10 Läufe je Aufgabe und Fassung in R und Python, 20 in Julia; aufgenommen nur Änderungen über der Streuung und ab 10 %):
  - bootstrap_study() mit drei Strategien (eine mit signal_drawdown(window), eine mit Einkommensteuertarif), 250 Pfade: R 7,84 → 2,70 s (−66 %), Python 4,67 → 3,06 s (−35 %), Julia 2,05 → 1,33 s (−35 %); in R mit `burn_in = 252` und 100 Pfaden 3,13 → 1,08 s (−65 %).
  - signal_drawdown(window = 252) mit 30 000 Werten: R 92,5 → 1,5 ms (−98 %), Python 53,8 → 0,7 ms (−99 %), Julia 21,4 → 0,9 ms (−96 %).
  - overfit_reality_check() mit 100 Strategien: R 0,55 → 0,22 s (−60 %), Python 1,25 → 0,63 s (−50 %), Julia 0,38 → 0,20 s (−46 %).
  - param_plateau() mit Ausgabe und Grafik, 400 Punkte: R 406 → 28 ms (−93 %), Python 116 → 75 ms (−35 %), Julia 57 → 4 ms (−93 %).
  - portfolio_rolling(cov = "ledoit_wolf"), 20 Anlagen: R 2,34 → 1,53 s (−35 %), Python 1,06 → 0,73 s (−32 %), Julia 0,66 → 0,31 s (−52 %); mit 5 Anlagen R 1,49 → 0,71 s (−52 %), Python 0,79 → 0,24 s (−70 %), Julia 0,14 → 0,08 s (−47 %).
  - portfolio_optimize(cov = "ledoit_wolf"), 20 Anlagen: R 38 → 20 ms (−49 %), Python 37 → 23 ms (−39 %), Julia 15 → 6 ms (−59 %); portfolio_risk_contributions() Python 130 → 66 ms (−49 %), Julia 134 → 49 ms (−64 %).
  - sensitivity_grid() mit Fonds-Wrapper, 32 Läufe: R 0,84 → 0,58 s (−31 %), Python 0,48 → 0,30 s (−38 %), Julia 0,77 → 0,30 s (−62 %).
  - withdrawal_max_rate() auf einer Studie mit 4 000 Pfaden: R 0,54 → 0,36 s (−34 %), Python 0,39 → 0,30 s (−23 %), Julia 0,78 → 0,44 s (−43 %).
  - withdrawal_paths() mit Inflationsreihe und withdrawal_simulation(), 1 000 Pfade: R 0,63 → 0,49 s (−23 %), Python 1,82 → 0,34 s (−81 %), Julia 0,47 → 0,29 s (−39 %).
  - backcast_fit(method = "grid"), rund 5 200 Tage: R 0,96 → 0,74 s (−24 %), Python 0,47 → 0,37 s (−21 %), Julia 0,38 → 0,35 s (−10 %).
  - tactical_conditional_volatility(), 40 Jahre: R 146 → 104 ms (−29 %), Python 75 → 63 ms (−16 %), Julia 62 → 54 ms (−14 %).
  - scenario_entropy_pooling(), 10 000 Tage: Python 9,9 → 6,8 ms (−31 %), Julia 19,2 → 12,9 ms (−33 %).
  - Nur R: simulation() mit Einkommensteuertarif (10 Jahre) 19 → 6 ms (−68 %); withdrawal_cohorts(frequency = "quarter") 131 → 12 ms (−91 %); signal_combine() mit 3 Signalen und 30 000 Werten 58 → 4 ms (−93 %).
  - Nur Python: tactical_rules() mit 3 Textregeln und 20 Spalten 138 → 24 ms (−83 %); bootstrap_probability() mit 4 Bedingungen 48 → 14 ms (−70 %), mit `path %in% (1:1000)` 119 → 5 ms (−95 %); bootstrap() mit 4 000 Pfaden 0,77 → 0,57 s (−26 %), mit `cores = 2` und 1 000 Pfaden 0,53 → 0,33 s (−38 %); overfit_pbo() 114 → 89 ms (−22 %); simulation() mit Steuern 13,8 → 11,2 ms (−19 %); plot(overfit_walk_forward()) mit 60 Jahren 0,43 → 0,31 s (−29 %); 100 Aufrufe von tax_tariff() 37 → 3 ms (−92 %).
  - Nur Julia: summary(bootstrap_study()) mit 1 000 Pfaden 262 → 2,8 ms (−99 %); bootstrap_study(chunk_dir) beim Laden von 1 000 Pfaden 0,90 → 0,03 s (−97 %); bootstrap() mit 4 000 Pfaden 0,95 → 0,47 s (−50 %), mit 2 Threads und 1 000 Pfaden 0,29 → 0,15 s (−48 %); withdrawal_simulation(frequency = "month") mit 10 000 Pfaden 0,60 → 0,45 s (−25 %); simulation() mit Steuern 8,3 → 7,5 ms (−11 %).
  - Langsamer: Python overfit_reality_check() mit 25 Strategien 0,12 → 0,17 s (+33 bis +38 %, in einer Nachmessung bestätigt; mit 50 und 100 Strategien schneller, siehe oben). Julia `using SimLev` 0,64 → 0,80 s (+26 %, Speicher nach dem Laden +3 MB); dafür der erste Aufruf in einem frischen Prozess über 33 Aufgaben zusammen 77 → 55 s (−29 %), z. B. tactical_conditional_volatility() 2,16 → 0,52 s, withdrawal_paths() 2,75 → 0,88 s; langsamer nur simulation() mit Tarif 0,54 → 0,65 s (+20 %).
  - Unverändert im Rahmen der Streuung: u. a. simulation() mit Steuern in R, param_search(), scenario_copula(), dependence_analysis(), regime_hmm(), result_analysis(), Grafiken.
- Tests (Ordner tests des Repositorys): Prüffälle, Urteile und Meldungen sind unverändert, außer den neuen Fällen unten.
  - Neue Fälle im Katalog zu den Berichtigungen: LETF-Prüfung, fremde und alte Chunk-Dateien, zweiter Lauf mit `chunk_dir`, Text-Logik in signal_state() und tactical_rules(), `cummax` mit NaN vor NA, Median bei ±0, Anzeigebreite, Lücken in der Tiefenanalyse und in Krisenszenarien, match.arg in Julia. Katalog 1.6.2 gegen 1.6.3: 13 von 343 Tests neu oder geändert, die übrigen 330 Byte für Byte gleich.
  - Die Zufallsprüfungen vergleichen gegen abgelegte Ausgaben von R 1.6.3 (`tests/werkzeuge/gleichlauf/run.py --ref-erzeugen 163`); das Manifest enthält seit 1.6.3 auch die Prüfsummen der mit `source()` geladenen Hilfsdateien.
  - `tests/run.py` führt die Sprachen gleichzeitig aus (`--jobs N`, Standard 2; `--jobs 1` nacheinander wie bisher); die Ausgabe erscheint je Sprache als Block in der Reihenfolge R, Python, Julia. Ebenso `tests/schnittstelle/run.py` (drei Auszüge zu zweit) und `tests/werkzeuge/doku/beispiele.py`.
  - R-Generatoren: Jeder Zufallsfall wird einmal ausgewertet (Warnungen und Fehler aus derselben Auswertung); die 22 Kopien von `fuzz_case` liegen einmal in `ref_tools.R`. Der Genauigkeitsteil mit Rmpfr von `eigen_fuzz.R` und `prec_fuzz.R` läuft nur ab 1 000 Fällen (`--full`) oder mit `SIMLEV_FUZZ_GENAU=1`. Arbeitsdateien mit gzip-Stufe 1 (`SIMLEV_GZIP_STUFE`), Katalog und Ablage weiter mit Stufe 9. 427 Breitenfälle entfallen, die wörtlich im Katalog stehen.
  - Gleichlauf (`run.py`): `vergleich.py` und `vergleich.jl` lesen die Fälle einzeln; je Sprache prüft ein Prozess alle Zufallsreferenzen (Protokolle weiter je Familie, `--protokoll`); Julia immer nur in einem Prozess zur Zeit (Vergleiche weiter mit `--heap-size-hint=2G`), die übrigen Schritte daneben; bereite Schritte beginnen nach ihrer letzten Dauer (längste zuerst). `sim_fuzz_cmp.py` liest beide Dateien im Gleichschritt, `packen.py` packt Fall für Fall. Ohne `faelle_diff` setzt `run.py` `SIMLEV_GEN_NUR_ALLE=1`. `vergleich.jl` ohne Pfad prüft wieder den Katalog; bis 1.6.2 brach es mit `UndefVarError` ab.
  - Zeiten gegenüber 1.6.2: voller Gleichlauf 30 statt 60 min; kurzer Gleichlauf (`--quick`) mit einem Schritt zur Zeit 11 bis 12 statt 15 bis 18 min; Julia, alle Engine-Zufallsfälle (`--full`) 47 statt 227 s bei 0,57 statt 3,48 GB Speicher; Packen der vollen Fälle 13,5 statt 73,6 s; Referenz erzeugen 14 statt rund 30 min.
  - Entfallen: ungenutzte Hilfen in `tests/lib/_helpers.py` (7 Funktionen), `fmt_args` in `tests/schnittstelle/compare_api.py`, die doppelt geführte Generatorliste (nur `erzeugen.py`), Hex- und NA-Hilfen (nur `reftree.py`), `SHARED_TARGETS` in `core/sync.py`.

Nur R:

- simulation(): Die Tagesengine gibt je Anlage nur noch die Zahl der Käufe und Verkäufe und (mit `tax_mode = "person"`) die offenen Lots als Spalten zurück; die Einzelobjekte je Lot, Verkauf und Steuerbuchung entfallen. Die Jahreszeilen des Tarifwegs (`tax_report$tariff_years`) entstehen Spalte für Spalte statt mit data.frame() je Jahr und rbind().
- Weitere Wege: Zuordnung des Wrapper-Anteilswerts zu den Datentagen über die Tageszahl statt über Text; portfolio_optimize() rechnet die Kovarianz einmal für Optimierung und Kennzahlen (ein zweites Mal nur, wenn ihre Rechnung warnte); result_analysis() ohne doppelte Kennzahlen der ersten Reihe; withdrawal_cohorts() mit `frequency = "quarter"`/`"month"` mit Periodenprodukten im Kern (wie prod()); signal_combine() mit logischen Signalen elementweise; bootstrap_study() mit `burn_in` schneidet den Ausschnitt einmal je Pfad für Strategien ohne `signal`/`map`.
- Entfallen (ohne Aufrufer bzw. Leser): das nie übergebene interne Argument `spread` samt Warnung, das cfg-Feld `tax_rate`, Zustandsfelder ohne Leser in `sim_mem`, `.SIM_MEM_LAYOUT`/`.sim_check_layout`, die C-Einsprünge `C_sl_pt`/`C_sl_qt`, unbenutzte Hilfen des R-Hosts in `src/simlev_capi.h` und der Import `methods::hasArg` (NAMESPACE und DESCRIPTION; die Exporte bleiben).
- Zusammengelegt: Kontext-, Rückmelde- und Prüfhilfen der fünf slc-Hüllen in `src/huelle_r.h`; eine Spaltenliste der Tarif-Jahreszeilen; `.show_arg_s` und `.fill_na(, "locf")` statt dreier Kopien.
- Doku: `man/SimLev-package.Rd` nennt die Vignette (`vignette("getting-started")`) statt des entfallenen `inst/tutorial`; Kommentare in `src/Makevars`, `R/simulation.R`, `R/sim_prepare.R`; `.Rbuildignore` ohne die Regel für ein nicht vorhandenes Bild.

Nur Python und Julia:

- Berichtigt: Anzeigebreite von Zeichen wie R 4.3.3 unter C.UTF-8 (`nchar(type = "width")` in Bedingungen und Ausdrücken in R-Syntax, `fmt.nchar`, Spaltenbreiten im Druck). Eine Tabelle aus R gilt für alle Codepunkte, in Python und Julia dieselbe.
  - Bisher kam die Breite aus dem Unicode-Stand der Sprache. Python-RExpr zählte 159 Format- und Steuerzeichen (Cf) mit 1, R mit 0; beide `fmt.nchar` zählten die Hangul-Jamo U+1160–U+11FF und die Steuerzeichen U+0001–U+001F, U+007F–U+009F mit 1, R mit 0; Julia zählte 56 170 nicht vergebene Codepunkte (fast alle in U+2xxxx und U+3xxxx) mit 1 (R 2), Julia-RExpr U+2028 mit 0 (R 1). Über alle Codepunkte wichen Python-fmt in 466, Python-RExpr in 616, Julia-fmt in 57 063 und Julia-RExpr in 57 464 Codepunkten von R ab. Jetzt: 0 Abweichungen.
- Berichtigt: signal_state() und tactical_rules() mit Text als Logik wie R. Text in `sell` ergibt „invalid argument type“, Text in `buy` (auch nur NA als Text) „operations are possible only for numeric, logical or complex types“; ein Textvektor als `when` ist eine Folge von Ausdrücken in R-Syntax, es gilt der letzte. Bisher wertete Python Text mit `bool()` aus („FALSE“ wurde wahr), Julia jeden Text als wahr; ein Textvektor als `when` galt als logischer Vektor.
- scenario_copula() mit empirischen Rändern und das Auffüllen `"linear"` im Backcast: Die Nachbildung von approx bildet Gruppen und Gruppenmittel in O(m) statt O(m²) (approx mit 40 000 verschiedenen x: 1,30 → 0,005 s).
- bootstrap(), bootstrap_study(): Pfade aus gezogenen Zeilen liest der Kern direkt aus der Renditematrix (`sl_boot_path_src`).

Nur Python:

- Berichtigt: signal_drawdown() mit `window`: Enthält ein Fenster −0 und +0 und ist sein Hoch genau 0, ist das Hoch wie in R der zuerst auftretende Wert. Bisher bestimmte `np.max` das Vorzeichen (abhängig von der SIMD-Reduktion), und das Signal konnte von R abweichen, z. B. `signal_drawdown([-0.0, 0.0, -1.0], window = 3)`: bisher Verkauf in Zeile 3, jetzt wie R Kauf (Kurs / Hoch = −1/−0 = +Inf, Abstand −Inf). Nur bei Kursen ≤ 0 möglich; positive Kurse sind unverändert. In einer Probe mit 6 000 Fällen wich die alte Fassung in 303 von R ab, die neue in keinem.
- Berichtigt: Median bei ±0 in der Mitte wie R (`_r.rnum.r_median` über den Kern `sl_r_median` statt `np.sort`); bisher z. B. median(c(1, 0, −0)) = −0 statt 0. An den Aufrufstellen zeigte das kein Ergebnis.
- Schneller: withdrawal_simulation() und withdrawal_paths() mit Inflationsreihe (`inflation_type = "rate_pa"`) rechnen die Potenz je Periode im Kern statt je Element, ebenso die Zusatzreihen in bootstrap_study(), die deflationierten Werte in result_analysis(), EWMA-Kovarianz und rollierende Renditen im Dashboard; simulation() liest Spalten von `data` ohne Indexer und logische Spalten ohne Schleife je Element; bootstrap_study() kopiert die Pfaddaten je Strategie nur mit Signalfunktion oder `map`; die Dicts von `SimLevResult.trades` entstehen erst beim Zugriff; bootstrap() mit `cores = 2` gibt die Pfade in Blöcken an die Kindprozesse; Bedingungen in R-Syntax (tactical_rules(), bootstrap_probability() u. a.) wandeln Spalten erst beim ersten Zugriff um, `%in%` über eine Menge; plot() von overfit_walk_forward(), overfit_pbo(), param_search() und param_plateau(), print_matrix, scenario_entropy_pooling().
- Entfallen: `planning.WithdrawalPathsPB` und die Rückfälle in `_paths_class()` und `_wd_ppy()` (nie erreicht; bootstrap_pooled() liefert wie bisher `withdrawal.WithdrawalPaths`, Ausgabe unverändert; damit entfällt `print.withdrawal_paths` aus der eingefrorenen Schnittstelle). Tote Konstanten, Funktionen und Zweige der Analyseschicht und von `_r`/`_lib` (u. a. `_lib.version`, `_r.libm.atanh/asin/acos/sinh/cosh/lgamma_c`, `_r.stats.coef/fitted/residuals/optimise`, `_r.env.SWITCHES`), der nie gesetzte Parameter `spread` von `engine._simulation_flat` samt unerreichbarer Warnung, das Feld `tax_rate` der Eingangsprüfung, tote Teile der C-Hülle.
- Zusammengelegt (je eine Fassung): `_Missing`, `message`, `_fmt1`, `unique`, `match` für Tage, `_is_strategy`, `_colmeans`, `_rank_avg`, `_fill_locf`, `_is_num`, `RError`, `_bits`, die Sperrlogik des Zufallszustands, die Hilfen der slc-Hüllen (`src/_ext_slc_hull.h`).
- Bau: `setup.py` nimmt alle `src/core/*_core_impl.h` in `depends` auf; bisher fehlte `wrapper_core_impl.h`, und `build_ext --inplace` baute nach einer Änderung nur dieser Datei nicht neu.
- Doku berichtigt: `DEVELOPING.md`, Kommentare in `src/_ext_common.h`, `_r/stats.py`, `_r/env.py`.

Nur Julia:

- Erster Aufruf in einem frischen Prozess kürzer: Die großen Einstiege mit Schlüsselwörtern (withdrawal_simulation(), withdrawal_paths(), bootstrap_config(), planning_goal(), result_analysis(), overfit_pbo(), bootstrap_study(), param_search(), sensitivity_grid()) werden einmal für alle Typen der Schlüsselwörter übersetzt (`@nospecialize`) statt je Typkombination; je neue Form der Argumente 0,1–0,2 s statt 0,4–0,8 s. Die Arbeitslast beim Vorkompilieren deckt zusätzlich die Grafiken von Analyse, Signalanalyse, Parametersuche, Walk-forward und Rotation ab, die Entnahme über Pfade, die Taktik, overfit_reality_check(), sharpe_deflated(), backcast_fit(), Ledoit-Wolf, Entropy-Pooling und `cores = 2` über Threads. Erste Aufrufe: overfit_walk_forward() mit Grafik 5,0 → 1,4 s, tactical_conditional_volatility() 1,9 → 0,4 s, tactical_rules() 1,2 → 0,4 s, Entnahme über Pfade 2,3 → 0,6 s, overfit_pbo() 0,54 → 0,21 s, bootstrap(cores = 2) 1,04 → 0,64 s; 30 Messfälle zusammen 50,0 → 34,6 s. Kosten: Laden 0,61 → 0,76 s, Speicher nach dem Laden 349 → 361 MB, Vorkompilier-Cache 111 → 122 MB; `Pkg.build()` 287 → 275 s, weil der C++-Teil gleichzeitig übersetzt (Vorkompilieren 232 → 253 s).
- Schneller: summary() einer Studie gruppiert die Pfade über eine Tabelle; withdrawal_simulation() und withdrawal_max_rate() lesen eine Pfadspalte ohne Kopie der ganzen Matrix; simulation() mit mehreren Strategien ohne Signal kopiert die Daten nicht mehr; scenario_entropy_pooling(); Ausgabe mit `cores ≥ 2` ohne Kopie je Schreibvorgang.
- chunk_dir: eigenes Binärformat (Kopf `SLVCHNK`, Fassung 1, Werte mit ihren rohen Bits, bitgleich) statt Julia-Quelltext, der mit `Meta.parse` und `Core.eval` gelesen wurde. Gelesen wird kein Code mehr.
- Drawdown der Tiefenanalyse (result_analysis(), rollierende Kennzahlen, Grafikdaten) und scenario_crisis(): `cummax` über den Kern `sl_r_cummax` wie R und Python statt zweier eigener Schleifen mit anderen NA/NaN-Regeln (z. B. ergab c(1, NaN, 0,5, NA, 0,4) bisher NaN statt NA ab dem NA). In den Fällen ändert sich kein Ergebnis.
- Eine Fassung von `match.arg` (`_match_arg` aus util.jl; `match_arg` in config.jl entfällt, wie in NEWS 1.6.1 angekündigt). Berichtigt im Randfall: Ein Vektor mit Symbolen, z. B. `asset_config([:etc])`, wird wie Text angenommen (bisher „'arg' must be NULL or a character vector“); ein nicht textförmiger Vektor, dessen `string()` der ganzen Auswahl gleicht, ergibt wie in R den Fehler statt der ersten Wahl.
- Der tote Abbruchweg der C-ABI-Hülle entfällt (Export `simlev_c_interrupt`, Rückgabecode 2, `CAbi.INTERRUPT`); ein `ccall` lässt sich wie bisher nicht unterbrechen, Strg-C wirkt erst nach der Rückkehr des Kerns.
- Entfallen (ohne Leser oder Aufrufer): Zustandsfelder der Engine aus der Zeit vor 1.4.0 (`Market.asset_day`, `Trades.fifo_front`, `AssetInfo.class`, `AssetInfo.deliverable`, `VPPending`, `Totals.vp_pending`, `p23_due`, `private_sale_net_ytd_by`), der ungeprüfte Parameter `spread` von `_simulation_flat`, `REnv.SWITCHES`, Nachbildungen und Hilfen ohne Aufrufer (`is_leap`, `c_ldexp`, `c_frexp`, `c_sqrt` bis `c_acosh`, `c_pow`, `c_fmod`, `c_hypot`, `r_pow_vec`, `r_mod1`, `optimise`, `SLib.version`, `RLinalg.ismat`, `RBase.cummax`, `RBase.cummin`, `RFmt.NA_REAL`, `r_format_digits`, `rsprintf`, `_flex`), ungelesene Parameter interner Funktionen und ungelesene Ausgaben der C-Hülle, `Logging` als Abhängigkeit in `Project.toml`.
- Zusammengelegt: `_isna`, `_pmax`/`_pmin` (eine Fassung nach der R-Regel), `_sprintf`, `_ldsum`, Spaltensummen und -mittel, `_unique`/`_setdiff`, Tarifspalten, Regimenamen, die Liste der Kennzahlen, bei denen kleiner besser ist.
- Doku: Kopf von `src/r/base.jl`; Abbruch in `DEVELOPING.md`, `src/cabi.jl`, `core/simlev_cabi.cpp` (der Kommentar dort behauptete, kein Kern rufe die Prüfung auf; `hmm_em`, `goal_dp` und `pbo_cscv` tun es).

## SimLev 1.6.2

Patch (R/Python/Julia). Genauere Formeln für Renditen und Kennzahlen und eine schnellere, orthogonalere Eigenzerlegung. **Ergebnisse ändern sich in den letzten Stellen** (relativ meist unter 1e-14, in Einzelwerten nahe 0 auch mehr, siehe unten) in den unten genannten Funktionen, in R, Python und Julia gleich; alle drei Sprachen bleiben bitgleich zueinander. Alles andere ist bitgleich zu 1.6.1.

Ergebnisänderungen (Grund: Auslöschung bzw. Rundung der bisherigen Formeln):

- simulation() und alles, was darauf aufbaut (Studien, Bootstrap, Parametersuche, Sensitivität, Wrapper): `cagr` und `ttwror` als expm1(log(q) / Jahre) statt q^(1/Jahre) − 1 (Kern `core/evaluate_core_impl.h`); damit auch `calmar`, `serenity`, `martin_ratio`. Bisher Median 8, höchstens rund 10³ ulp Fehler, jetzt höchstens etwa 1 ulp (bei kurzen Zeiträumen mehr, durch die Kondition von q^(1/T) bedingt). Änderung in den Referenzfällen höchstens 24 ulp (3,7e-15 relativ).
- backcast_fit(), backcast(): Diagnose (`tracking_error`, `tracking_difference`, `max_abs_deviation`, `deviation`, `correlation`) mit expm1 statt exp(x) − 1 und 1 − exp(x); `tracking_difference` als expm1(a) − expm1(b). Mit `accrual = "geometric"` die TER-Kosten als expm1(log1p(TER) · T/Basis) statt (1 + TER)^(T/Basis) − 1 (ändert auch die Anpassung). Abweichungen nahe 0 sind jetzt richtig statt 0 bzw. ±1e-16-Rauschen (bisher Einzelwerte mit bis zu 10⁵ ulp, bei 1 − exp(·) bis 10⁷ ulp).
- overfit_pbo(), sharpe_deflated(), sharpe_haircut(), overfit_reality_check() mit `frequency = "week"`/`"month"`: Periodenrenditen als expm1(rowsum(log1p(R))) statt exp(…) − 1 (bisher Median 11, höchstens 2·10⁴ ulp).
- overfit_walk_forward(): `cagr_*` als expm1(Σ log1p(r) / Jahre), `oos_return`, `oos_average` als expm1(Σ log1p(r)) statt prod(1 + r)^(1/Jahre) − 1 bzw. prod(1 + r) − 1 (bei Renditen < −1 oder NA wie bisher).
- result_analysis() und die übrigen Auswertungen aus deep_analysis (CAGR, internen Zinsfuß ohne Zuflüsse, rollierende CAGR und Überschussrendite, Capture-Ratios über das geometrische Mittel), result_heatmap() (annualisierte Renditen), signal_analysis() (`annualized`): wie CAGR oben.
- copula_fit(), dependence_analysis() mit Copulas, scenario_copula() über den Fit: log(1 − r²) der Gauß- und t-Copula als log1p(−r²) für r² < 1/2, sonst log((1 − r)(1 + r)), und 1 − r² als (1 − r)(1 + r) (höchstens 1,4 ulp; bisher bis 10⁶ ulp für r → 1 und bis 10¹⁵ ulp relativ für kleine r). Der Optimierer kann dadurch an einer anderen Stelle enden (Parameter in den Referenzfällen bis 2,3e-5 relativ, meist im flachen Profil von nu).
- Symmetrische Eigenzerlegung (`core/slc_linalg.cpp`, intern; portfolio_optimize() mit min_variance, max_diversification, risk_parity, Kovarianzen ewma/denoise, Schrittweite von qp_simplex, scenario_copula(), dependence_dcc()): Householder-Tridiagonalisierung und implizites QL/QR statt zyklischem Jacobi. Gemessen gegen eine Rechnung in 113 Bit (n = 5 bis 500): orthogonaler (n = 500: 1e-14 statt 5,5e-13), Residuum und Eigenwertfehler bezogen auf ‖A‖ ab n = 20 kleiner, darunter bis zum Faktor 2 größer (≤ 1,6e-15); bei n = 500 etwa 12-mal so schnell (mit Vektoren 0,13 statt 1,55 s). Reihenfolge (absteigend) und Vorzeichen (betragsgrößte Komponente positiv) wie bisher. Behoben: Jacobi brach bei vielfachen Eigenwerten und n ≥ 100 mit „konvergiert nicht (60 Durchläufe)“ ab (z. B. drei 50-fache Eigenwerte, wie sie das Entrauschen erzeugt). Gewichte und Kennzahlen ändern sich in den letzten Stellen (Referenzfälle bis 1,2e-10 relativ über die Abbruchschranke von qp_simplex); bei mehrfachen Eigenwerten können die Vektoren eine andere Basis desselben Eigenraums sein.

Weitere Stellen mit denselben Mustern bleiben unverändert: Grafiken des Dashboards (rollierende CAGR, Monatsrenditen; Anzeige mit einer Nachkommastelle), Anleihekurs (Datenaufbereitung), Zins- und Inflationsfaktoren (1 + x)^t ohne „− 1“ (keine Auslöschung).

- Laufzeit gegenüber 1.6.1 (große Fälle, abwechselnd, 2 Runden): portfolio_optimize() mit 500 Anlagen −27 % (R), −35 % (Python), −29 % (Julia), portfolio_rolling() mit 50 Anlagen −14 % (R, Julia); Backcast und PBO unverändert.
- Tests (Ordner tests des Repositorys): Referenzen nur noch auf ausdrücklichen Befehl, einmal je Versionsschritt. Die Zufallsprüfungen vergleichen gegen abgelegte Ausgaben von R 1.6.2 (`tests/werkzeuge/gleichlauf/run.py --ref-erzeugen 162`, mit Version, Startwerten, Fallzahl und Prüfsumme; fehlt die Ablage oder passt sie nicht, bricht der Lauf mit Meldung ab); nur noch eine Vorversion (bis 1.6.1 R 1.3.0 bis 1.5.2). Der Katalog `tests/*/faelle` entsteht nur über `tests/werkzeuge/erzeugen.py`. Der Gleichlauf führt unabhängige Schritte gleichzeitig aus (`--jobs`, Standard 2); voller Lauf 60 statt 118 min. Neue Zufallsprüfung `prec_fuzz` (expm1, log1p, CAGR, Periodenaggregation, Copula-Dichte; Fehler in ulp gegen Rmpfr); `eigen_fuzz` prüft zusätzlich Residuum, Orthogonalität und Eigenwerte gegen Rmpfr.

## SimLev 1.6.1

Patch (R/Python/Julia). Weniger Code in Python und Julia, schnellerer Wirtscode und kürzere erste Aufrufe in Julia; Ergebnisse, Ausgaben, Warnungen und Fehler bleiben bitgleich zu 1.6.0 (geprüft gegen R 1.5.2), außer den unten als „Berichtigt“ genannten Meldungen von match.arg in Randfällen.

- simulation(): Assets ohne Signalspalte (Kaufen und Halten) bekommen keine Spalte aus FALSE je Tag mehr; der Kern der Tagesengine liest für sie FALSE an jedem Tag (leerer Zeiger, `core/engine_core_impl.h`, `core/prepare_core_impl.h`). R übergibt weiter seine Vektoren.
- t-Copula (dependence_analysis() mit `copulas = TRUE`, scenario_copula()): Auf einer ruhigen Maschine nachgemessen, mit zwei Threads gegen einen (`SIMLEV_THREADS=1`) in allen drei Sprachen −26 bis −46 %; die Voreinstellung (Zahl der Prozessoren, höchstens 8) bleibt.
- Laufzeit gegenüber 1.6.0 (große Fälle, alt und neu abwechselnd, 2 Runden): Python simulation() −14 bis −46 %, sensitivity_grid() −67 %, tactical_rules() −93 %, bootstrap_study() −42 %, wrapper_nav() −62 %; Julia tactical_rules() −63 %, tactical_simulation() −38 bis −46 %, portfolio_optimize("hrp") −25 %, portfolio_rolling() −28 %; R simulation() mit 200/500 Anlagen −14 bis −17 %.
- Tests (Ordner tests des Repositorys): Referenzfälle können für eine Sprache allein gelten (`ref_case(..., nur = "py" | "jl")`), wenn die Nachbildung der anderen Sprache ohne Aufrufer entfallen ist. Entfallen sind die Fälle der gestrichenen Nachbildungen in beiden Sprachen (cat, print.factor, toString, prettyNum, encodeString, weighted.mean, complete.cases, cumprod über `simlev._r.base`); `opt_scipen` prüft cat() nicht mehr.

Nur R:

- `src/Makevars`, `Makevars.win`: Die Gleitkomma-Schalter (`-ffp-contract=off -fno-fast-math`) stehen wie bis 1.5.2 in einer eigenen Variablen mit einer Regel je Datei; R CMD check meldete sie in 1.6.0 in `PKG_CXXFLAGS` als WARNING (nicht portabel). Gleicher Maschinencode (alle 33 Objekte verglichen).
- withdrawal_simulation() mit Tarifweg: die Jahreszeilen (`tax_report$tariff_years`) entstehen als Liste mit einem Aufbau statt Spalte für Spalte (`.wd_tariff_years`).
- simulation(): Die Tage je Asset entstehen einmal je Lauf statt je Asset, die offenen Lots je Asset (`open_lots`) ohne data.frame() je Asset; 500 Anlagen mit Steuer −10 %.

Nur Python und Julia:

- Nachbildungen von R-Funktionen ohne Aufrufer im Paket entfallen (bisher nur von Referenzfällen genutzt), siehe die Listen unter „Nur Python“ und „Nur Julia“. Die Umgebungsschalter `SIMLEV_LAX_NA`, `SIMLEV_STRICT_ZERO` und `SIMLEV_COLLATE` bleiben (dokumentiert, von den Tests gelesen), ebenso `set_options` (vom Zufallstest des Datumsformats genutzt).
- Bau: Sprünge nicht über 32-Byte-Grenzen (`-Wa,-mbranches-within-32B-boundaries`, nur wenn der Assembler es kennt; `python/setup.py`, `julia/deps/build.jl`). Ohne den Schalter schwankte die Laufzeit einzelner Kerne je nach Lage im Code um bis zu 30 % (Intel-JCC-Erratum; z. B. `qp_box_simplex` in portfolio_rolling() bei gleichem Objektcode +28 %). Nur Auffüllung, gleiche Befehle. Nachgeprüft danach: alle Fälle und Zufallsfälle des Gleichlaufs in Python (50.318/50.318), Datums- und Grundfunktionsprüfungen in Python und Julia, Julia-Build; der Julia-Vergleich aller Fälle und tests/run.py für Python und Julia sind nach dem Schalter nicht erneut gelaufen.
- Eine Fassung von `match.arg` je Sprache (bis 1.6.0 in Python zwei, in Julia drei): Prüfungen und Meldungen wie R 4.3.3. Berichtigt (bisher nur in Randfällen anders als R): ein leerer Vektor als Wahl meldet „'arg' should be one of …“ statt „'arg' must be of length 1“, ein Vektor mit Nicht-Text „'arg' must be NULL or a character vector“, bei einer einzigen Wahl lautet die Meldung „'arg' should be “…”“, doppelte und leere Wahlen erscheinen nicht in der Meldung.
- Eine Fassung von `which.max`/`which.min` je Sprache (bis 1.6.0 vier bis fünf Kopien mit verschiedenen Rückgaben bei leerer Eingabe; die Aufrufer behalten ihr Verhalten).

Nur Python:

- Entfallen (ohne Aufrufer): `_r.base.colSums`/`colMeans`/`rowSums`/`rowMeans`/`cumprod`/`cummax`/`cummin` (das Paket nutzt `_r.rnum`), `_r.fmt.prettyNum`, `encode_string`, `paste0`, `to_string`, `print_factor`, `print_list`, `print_default`, `cat_str`, `r_cat`, `_r.stats` `weighted_mean`, `complete_cases`, `rle`, `tabulate`, `findInterval`, `ecdf`, `ave`, `aggregate`, `approxfun`, `_r.libm.apply2`/`atan2`, `_r.rnum.r_mod1`/`r_cummin`, `_collate.collate_reset`; die C-Hüllen `slc_qt`/`slc_pt` (seit 1.6.0 über die Thread-Fassungen) und `slc_r_scientific`/`slc_r_scientific_vec`.
- Schnellere Wege: Signale (`signal_*`, `_sig_out`), tactical_rules() und signal_state() wandeln bool- und float64-Felder ohne Schleife je Wert um; bootstrap_study() baut Pfadtabelle, Ergebniszeilen und Tabelle je Strategie mit einem Aufbau.
- Doppelte Hilfen zusammengelegt (`_lib_models` nutzt die Matrixhilfen aus `_lib_linalg`, `tactical` die Kalenderrechnung aus `data_prep`, eine Fassung von `_days`/`_dates`, ein Aufruf von `_callable_module` für bootstrap und param_search, eine Prüfung doppelter Namen in `data_prep`).

Nur Julia:

- Entfallen (ohne Aufrufer): `RFmt.r_factor`, `encode_string`, `to_string`, `prettyNum`, `format_date`, `print_factor`, `format_data_frame`, `cat_str`, `r_cat`, `RBase.r_diff`, `r_range`, `RLinalg.outer`, `RStats.dist_as_matrix`, `complete_cases`, `weighted_mean`, `collate_key` und Reste aus 1.6.0 (`_rb_scientific`, `_cpow`, `_as_float`, `_DBL_DIG`, `_MAX10E`, `_DOUBLE_LINE`). `RFactor` bleibt als Typ (Eingaben der Druckausgabe), ebenso die `IndexStyle`-Methoden von `RFactor` und `RVector` (ruft Base selbst auf).
- Typstabilität: signal_state(), tactical_rules(), `_fill_na` (Backcast, Tactical) und die Renditen von dependence_analysis()/portfolio_optimize() (`_dep_returns`, `_opt_returns`) laufen hinter Funktionsgrenzen mit festen Typen; portfolio_optimize(method = "hrp") mit 200 Anlagen −25 bis −47 %, portfolio_rolling() −28 %.
- Erster Aufruf in einem frischen Prozess: Die Arbeitslast beim Vorkompilieren deckt zusätzlich dependence_analysis() mit Copulas, scenario_copula() (t und Gauß), result_analysis() eines Ergebnisses von simulation(), portfolio_optimize() und tactical_rotation() mit `RFrame` ab: erster Aufruf scenario_copula() 2,4 → 0,4 s, result_analysis() 0,9 → 0,2 s, dependence_analysis() mit Copulas 0,8 → 0,5 s, tactical_rotation() 0,75 → 0,21 s, portfolio_optimize() 0,33 → 0,20 s; Ladezeit (0,6 s) und Pkg.build() mit Vorkompilieren (262 s) unverändert.

## SimLev 1.6.0

Minor-Update (R/Python/Julia). Der Kern ist einheitlich C++, die Rechenschritte, die bei großen Strategien und Daten die meiste Zeit kosten, rechnet er in allen drei Sprachen mit demselben Code, ebenso die bis 1.5.2 in Python und Julia je für sich nachgebildeten Grundfunktionen von R. Ergebnisse, Ausgaben, Warnungen und Fehler bleiben bitgleich zu 1.5.2, außer den unten als „Berichtigt“ genannten Abweichungen der Ports von R.

- Kern einheitlich in C++: Die Bibliothek slc (`core/slc_*.c`, bis 1.5.2 C99) ist jetzt C++ (`core/slc_*.cpp`), ebenso die Hüllen (`r/src/init.cpp`, `r/src/slc_r*.cpp`, `python/src/_ext_slc*.cpp`). Alle drei Builds übersetzen nur noch C++ mit denselben Schaltern (`-std=gnu++17 -O2 -ffp-contract=off -fno-fast-math`, MS-GARCH-Starts mit Threads außer unter Windows); zum Bauen genügt ein C++-Compiler. Die öffentliche Schnittstelle (`slc.h`, `slc_*.h`) und die C-ABI-Hülle behalten die C-Bindung (`extern "C"`); die exportierten Symbole und die `ccall`s von Julia sind unverändert. Alle Funktionen der Bibliothek tragen die Angabe, dass sie nie werfen (`SL_NOTHROW`); ohne sie war der MS-GARCH-Fit in Julia 7 % langsamer als mit der C-Fassung.
- Meldungstabellen aus einer Quelle: Die Code→Text-Tabellen der Tagesengine (Warnungen, Abbrüche, `details`-Ausgaben, Anlässe der Käufe und Verkäufe, Bezeichnungen der Steuerzahlungen) und der Auswertung von simulation() (Ursachen nicht definierter Kennzahlen, Warnungen einschließlich derer von `uniroot`) stehen in `core/meldungen.tsv`; `core/gen_meldungen.py` (nur Standardbibliothek) erzeugt daraus `r/R/meldungen.R`, `python/simlev/_meldungen.py` und `julia/src/meldungen.jl`, `core/sync.py --check` prüft, dass sie aktuell sind. Die Texte sind wortgleich zu 1.5.2.
- simulation() mit Handelstagsdaten (Lücken im Kalender): Das Auffüllen auf Kalendertage (letzter Wert für Zahlen, Signale FALSE, Spalte `.filled`) rechnet der Kern (`core/slc_prep.cpp`); bis 1.5.2 R über `merge()` mit Datumstext je Tag, Python und Julia über Schleifen je Tag. Das gilt für alle Studien über simulation() (param_search(), sensitivity_grid(), bootstrap_study(), overfit_walk_forward() …). Spalten mit Attributen oder Faktoren und nicht ganzzahlige Datumswerte laufen in R wie bisher über `merge()`.
- bootstrap() und bootstrap_study(): Jeder Pfad (Kurse, Hebelprodukte mit Knockout, Zusatzreihen und ihre Niveau-Variante `aux_level`) entsteht in einem Aufruf des Kerns (`core/slc_bootpath.cpp`) statt spaltenweise in der Sprache.
- t-Copula (copula_fit(), dependence_analysis() mit `copulas = TRUE`, scenario_copula() mit `family = "t"`): Die Profil-Likelihood über nu rechnet ganz im Kern (`core/slc_tcop.cpp`), mit dem Brent-Verfahren wie `stats::optimize` (`core/slc_opt_fmin.cpp`). Nur wenn eine Auswertung nicht endlich ist oder qt warnt, rechnet die Sprache wie bisher (gleiche Meldungen).
- qt und pt der Bibliothek slc rechnen elementweise auf mehreren Threads; das Ergebnis hängt nicht von der Zahl der Threads ab. Neue Umgebungsvariable `SIMLEV_THREADS` (ganze Zahl ab 1; ohne sie die Zahl der Prozessoren, höchstens 8; unter Windows ohne Threads).
- Symmetrische Eigenzerlegung (portfolio_optimize(), portfolio_rolling(), scenario_copula() u. a.): Das zyklische Jacobi-Verfahren dreht je Schritt zwei zusammenhängende Spalten und trägt die Zeilen blockweise nach (gleiche Drehfolge, gleiche Rechnung je Element); bei 500 Anlagen etwa 2,4-mal so schnell.
- momentum_score() und tactical_rotation(): Rückblickzeilen (ganzzahlige Kalenderrechnung), letzter Wert, Renditen und Scores rechnet der Kern.
- Laufzeit gegenüber 1.5.2 (Median, alt und neu abwechselnd, große Fälle): R param_search() mit Werktagsdaten −85 %, simulation() mit Werktagsdaten −36 bis −65 %, sensitivity_grid() −54 %; tactical_rotation() R −66 bis −75 %, Python −34 bis −40 %, Julia −92 bis −94 %; bootstrap() −20 bis −38 %; dependence_analysis() mit Copulas und scenario_copula() R und Julia −35 bis −46 %, Python −2 bis −7 %; portfolio_optimize() mit 500 Anlagen −29 bis −34 %. Keine andere gemessene Aufgabe messbar langsamer.
- Tests (Ordner tests des Repositorys): `tests/werkzeuge/gleichlauf/run.py` kennt die Referenz R 1.5.2 (`REFLIBS` „152“, `SIMLEV_FUZZ_REFLIB152`) und die Option `--ref KENNUNG`, mit der alle Zufallsprüfungen gegen eine Referenz laufen. Neue Zufallsprüfungen mit 1.5.2 als Referenz: cal_fuzz (simulation() mit lückenhaften Kalendern), boot_fuzz (bootstrap() mit Hebelprodukten, Zusatzreihen, Knockouts, allen Verfahren), copula_fuzz (copula_fit, scenario_copula, dependence_analysis, optimize, qt/pt mit Threads), mom_fuzz (momentum_score, tactical_rotation), eigen_fuzz (Eigenzerlegung, portfolio_optimize), clust_fuzz (dist, hclust), vec_fuzz (cut, .bincode, seq.int, median, sort), cor_fuzz (cor/cov mit allen use und Verfahren, cov2cor, scale), padj_fuzz (p.adjust, ecdf) und fmt_fuzz (sprintf, formatC, format, as.character, round, signif); approx_fuzz prüft zusätzlich filter() und regularize.values(). Abgedeckt sind NA, NaN, ±Inf, ±0, Bindungen, leere Eingaben, Nicht-ASCII und alle Methoden bzw. Optionen.

Nur R:

- Das Paket enthält keine C-Quellen mehr (`src/` nur C++, `CXX_STD = CXX17`). Die C++-Kerne bekommen dieselben Gleitkomma-Schalter wie in Python und Julia (`-ffp-contract=off -fno-fast-math`); auf x86-64 ohne FMA ändert das am Ergebnis nichts.
- `.sl_qt`/`.sl_pt` rufen die Kerne mit Threads (neue .Call-Hüllen in `src/prep_r.cpp`). Die Grundfunktionen von R rechnet R weiter selbst; die neuen Kerne `core/slc_rbase_*.cpp` gehen nur in Python und Julia.

Nur Python und Julia:

- Grundfunktionen von R im Kern: dist/hclust (Lance-Williams nach hclust.f), cut/.bincode, seq.int(length.out), median, cor/cov mit Rängen (kendall, spearman, alle use, paarweise), cov2cor, scale, regularize.values (approx, approxfun), filter (Faltung, rekursiv), p.adjust, ecdf, round/signif, formatReal/encodeReal, as.character für Zahlen, formatC und sprintf rechnet der gemeinsame C++-Kern (`core/slc_rbase2.h`, `core/slc_rbase_{clust,vec,cor,smooth,models,fmt}.cpp`); die Sprachen behalten dünne Hüllen. sprintf gibt es je Sprache nur noch einmal: Der schnelle Weg der Engine-Texte ruft denselben Kern wie die Vektorform, jede Umwandlung formatiert wie R über snprintf der C-Bibliothek. Die Nachbildung von `stats::optimize` rechnet Brent im Kern.
- Laufzeit (zusätzlich zu oben): portfolio_optimize(method = "hrp") mit 200 Anlagen in Python −27 %, print/summary in Python −50 %; withdrawal_simulation() mit 10.000 Pfaden in Julia −36 %, Dashboard in Julia −22 %.
- Berichtigt (momentum_score(), tactical_rotation()): Nicht aufsteigend sortierte Daten brechen wie in R mit „'vec' must be sorted non-decreasingly and not contain NAs“ ab (bisher ohne Fehler mit falschen Rückblicken).
- Berichtigt (dist, hclust): Eine mehrdeutige oder leere Abkürzung der Methode meldet wie R „invalid distance method“ bzw. „invalid clustering method …“ (bisher „ambiguous …“ bzw. bei dist "" die euklidische Distanz).
- Berichtigt (cut mit einer Anzahl von Intervallen): Enthält x ±Inf oder nur NA, bricht cut wie R ab („'from' must be a finite number“ bzw. „'to' must be a finite number“, bei nur NA mit den Warnungen von range(), bei nur +Inf bzw. nur −Inf „missing value where TRUE/FALSE needed“; bisher Grenzen aus nicht endlichen Werten).
- Berichtigt (filter, method = "recursive"): init als Vektor bzw. als Matrix mit einer Spalte bei mehreren Reihen bricht wie R ab („dims [product …] do not match the length of object […]“ bzw. „subscript out of bounds“; bisher für alle Reihen wiederholt).
- Berichtigt (round, signif): Ist x oder digits NA, ist das Ergebnis wie in R NA, sonst bei NaN NaN (bisher z. B. signif(NaN, NA) = NaN statt NA).
- Berichtigt (sprintf der Engine-Texte, r_sprintf): Breiten bei %s zählen wie in R Bytes (bisher Zeichen, z. B. sprintf("[%5s]", "äö") = "[ äö]" statt "[   äö]"); NaN in %d bricht wie in R ab. Die Pakete rufen r_sprintf nicht mit solchen Eingaben auf.

Nur Python:

- Berichtigt (r_sprintf): Wahrheitswerte in %x/%o brechen wie in R ab (bisher eine Zahl); in `simlev._r.fmt.sprintf` bricht ein Wahrheitswert als Argument von * wie in R ab („argument for '*' conversion specification must be a number“).
- bootstrap(): kein DataFrame-Aufbau mehr aus Teilblöcken je Pfad; der Rahmen entsteht ohne Kopie aus dem Ergebnis des Kerns.
- Schneller: sprintf in der Vektorform drei- bis zwanzigmal, formatC drei-, signif dreißigmal; Engine-Texte (r_sprintf) 1,0–1,7 µs statt 1,4–2,3 µs, mit %s von Zahlen 1,4 statt 11 µs. Die Erweiterung `simlev._ext` wird nur aus C++-Quellen gebaut (`MANIFEST.in`); `simlev/_r/_optim.py` entfällt.

Nur Julia:

- Berichtigt (r_sprintf): %x/%X mit den Flags + oder Leerzeichen schreiben wie glibc und R kein Vorzeichen (bisher "+ff"); %#s und NA mit %#G wie R ohne Anführungszeichen.
- momentum_score(): ohne die typinstabile Hilfe `_fill_na` (bei 200 Anlagen deutlich kürzer). bootstrap() kopiert die Zusatzreihen nicht mehr je Pfad (weniger Spitzenspeicher).
- Intern: die eigene snprintf-Anbindung (`_c_sprintf`, `_LIBC`) entfällt; r_sprintf 0,4–0,5 µs statt 0,55–0,8 µs je Aufruf, sprintf und formatC über 200 Werte 40 % bzw. 80 % schneller. `src/r/_optim.jl` entfällt.
- `deps/build.jl` übersetzt alle Quellen von `libslc` mit dem C++-Compiler (`ENV["SIMLEV_CXX"]`; `SIMLEV_CC` entfällt, beim Bau eine Warnung, falls gesetzt). `SIMLEV_THREADS` steht in `REnv.SWITCHES` und in `DEVELOPING.md`.

## SimLev 1.5.2

Patch-Update (R/Python/Julia). Funde der Codeprüfung: schnellere Schleifen in Python, Julia und R, weniger doppelter und toter Code in Python und Julia; die Werkzeuge des Repositorys sind auf Python umgestellt. Ergebnisse, Ausgaben, Warnungen und Fehler bleiben bitgleich zu 1.5.1, außer der unten als „Berichtigt“ genannten Abweichung der Ports von R.

- Laufzeit gegenüber 1.5.1 (Median, alt und neu abwechselnd, ein Kern, 21 bis 150 Läufe je Aufgabe): Python backcast_fit() −57 %, rebalance_trigger() −81 %, scenario_entropy_pooling() −46 bis −72 %, simulation() −11 bis −34 %, overfit_pbo() −12 bis −32 %, dependence_analysis() −26 %, series_align() −25 %; Julia overfit_walk_forward() −75 %, simulation() mit Signalspalten −16 bis −27 %; R bootstrap() −23 %. Keine andere Aufgabe messbar langsamer.
- Werkzeuge: Die Shell-Skripte sind durch Python-Skripte ersetzt (Python 3.10 oder neuer, nur Standardbibliothek; gleiche Optionen, Ausgaben, Protokolle und Rückgabewerte): `tests/run.py` (bisher `tests/run.sh`), `tests/schnittstelle/run.py`, `tests/werkzeuge/gleichlauf/run.py`, `tests/werkzeuge/bench/run.py`, `tests/werkzeuge/erzeugen.py`; die Doku-Beispiele prüft `tests/werkzeuge/doku/beispiele.py` ohne Dateiangabe selbst (bisher `beispiele.sh`). Das Repository braucht damit keine Bash mehr; R, Python und Julia bleiben dort, wo sie die Pakete ausführen (Generatoren, Testläufer, Vergleiche).
- Tests (Ordner tests des Repositorys): neue Zufallsprüfung libm_fuzz im Gleichlauf mit 1.5.1 als Referenz (libm elementweise mit NA, NaN, ±Inf, ±0 und subnormalen Zahlen, Pseudo-Beobachtungen, rebalance_trigger(), doppelte Tage in series_align() und simulation(), scenario_entropy_pooling()). Der Referenzfall dependence/kendall_und_copulas setzt das NA in die letzte Spalte: R 4.3.3 liest in stats::cor(method = "kendall") mit NA einen nicht gesetzten Wert (cov_na_1 in stats/src/cov.c) und warnte deshalb zufällig „the standard deviation is zero“. Die Referenzfälle der entfallenen uniroot-Nachbildung und von .ldmvn entfallen.

Nur R:

- bootstrap() und die Studien darüber: Die Pfade aus den Renditen (.build_path) entstehen in einer Spaltenschleife statt mit apply() (gleiche Werte und Namen).
- Intern: unbenutzte Argumente entfernt (.sim_build_state, .sim_build_calendar, .resolve_auto, .get_base_params, .ess_design, .wd_tariff_years); .ldmvn entfällt (ohne Aufrufer seit 1.5.0, regime_hmm rechnet im Kern).

Nur Python und Julia:

- Berichtigt (signif() der Engine-Textausgabe, r_signif): Nicht ganzzahlige digits werden wie in R mit C-round() gerundet (bisher Runden auf gerade, z. B. signif(x, 2.5) mit 2 statt 3 Stellen). Die Pakete rufen r_signif nur mit ganzzahligen Stellen auf; über die öffentliche Schnittstelle nicht erreichbar.
- Eine Formatierungsschicht: Runden (round, signif) und formatReal/encodeReal der Engine-Textausgabe (rformat) rechnen die Funktionen der R-Formatierung (fmt bzw. RFmt; bisher eine zweite Nachbildung). Die skalare sprintf()-Fassung der Engine bleibt (schneller; nicht in allen Randfällen gleich der vollen Fassung).
- Entfallen (ohne Aufrufer): die Nachbildung von stats::uniroot mit R_zeroin2 (XIRR rechnet seit 1.4.0 der Kern), isSymmetric, _row_means, _max_col_first, _ldmvn und weitere Hilfen; unbenutzte Argumente wie in R.

Nur Python:

- libm elementweise (exp, log, log1p, expm1, log2, log10, ^) rechnet für Felder eine C-Schleife mit denselben glibc-Funktionen (core/slc_rbase.c, sl_r_math1 und sl_r_pow_rec) statt math.* je Element in Python; Skalare wie bisher.
- scenario_entropy_pooling(): R-min/max ohne Python-Schleife, das duale Problem wird je Punkt einmal ausgewertet (Ziel und Gradient teilen sich das Ergebnis). Ein Aufruf mit unerfüllbarer Annahme (400 Zeilen, Optimierer bis an die Grenze) braucht 5,5 statt 26,8 s CPU (R 7 s).
- simulation(): doppelte Tage ohne Python-Schleife (die Daten sind dort sortiert); series_align() und weitere: duplicated() für Zahlen ohne Schleife; rebalance_trigger() ohne float()/np.isnan je Tag; Pseudo-Beobachtungen der Copulas über den Rang-Kern (sl_r_rank).
- Gemeinsame interne Hilfen in simlev/_util.py (match.arg in zwei Fassungen, cov2cor, späte Importe u. a.) statt Weiterleitungen und Kopien je Modul.

Nur Julia:

- overfit_walk_forward(): Fenstergrenzen vor der Suche gebunden (bisher dynamischer Feldzugriff je Tag).
- simulation() mit Signalspalten: Umwandlung der Signale hinter einer Funktionsgrenze (je Spaltentyp übersetzt).

## SimLev 1.5.1

Patch-Update (R/Python/Julia). Technische Korrekturen nach der Messung der Laufzeiten: Datumsrechnung, Fensterrenditen, NAV der Fonds-Wrapper im gemeinsamen Kern, Prüf-Cache der Studien. Ergebnisse, Ausgaben, Warnungen und Fehler bleiben bitgleich zu 1.5.0; Python und Julia sind in den unten genannten Fällen jetzt wie R.

- wrapper_nav() und Wrapper-Assets in simulation(): Die Tagesschleife des Anteilswerts (Verwaltungsgebühr je Kalendertag, Performancegebühr über der High Water Mark, Festschreibung am Jahresende) rechnet der gemeinsame Kern (core/wrapper_core_impl.h). Innere Rechnung, Auswahl der NAV-Tage und Meldungen bleiben in der Sprache.
- Studien über simulation() (bootstrap_study(), param_search(), sensitivity_grid(), sensitivity_rebalancing(), sensitivity_leverage(), planning_lumpsum_vs_dca()): Prüf-Cache je Studie. Prüfungen und Umwandlungen, die ohne Meldung durchgingen und sich zwischen den Läufen nicht ändern (Datumsspalte, eindeutige Tage; in R auch die Prüfung der Strategie und der Kalendertage), rechnet simulation() nur einmal je Studie. Meldungen, Warnungen und Fehler entstehen weiter je Lauf in gleichem Inhalt, gleicher Reihenfolge und Anzahl.
- Tests (Ordner tests des Repositorys): drei neue Zufallsprüfungen im Gleichlauf mit 1.5.0 als Referenz (nav_fuzz: wrapper_nav; rolling_fuzz: portfolio_rolling, result_analysis, Periodenrenditen; study_fuzz: Studien mit allen Meldungen in Reihenfolge; quick je 300, full je 2.000 Fälle); pbo_fuzz prüft auch ±Inf und S ≥ 34.
- R: Datumsrechnung ohne POSIXlt je Tag. result_analysis() (Monats- und Jahresschlüssel, Fensterlängen der rollierenden Kennzahlen), portfolio_rolling() und die Periodenrenditen von dependence_analysis(), portfolio_optimize() und weiteren Funktionen mit Kursdaten (ISO-Woche, Monat), die Entscheidungstermine der taktischen Funktionen und wrapper_nav() (Jahr je Tag, Abgleich der Tage) rechnen Jahr, Monat und Woche ganzzahlig aus der Tageszahl statt über format() bzw. match() auf Texten; format() nur noch für die wenigen ausgegebenen Schlüssel.
- Laufzeit gegenüber 1.5.0 (Median, alt und neu abwechselnd, ein Kern, 42 bis 168 Läufe je Aufgabe): wrapper_nav() R −78 %, Python −47 %, Julia −40 %; result_analysis() R −49 %, Julia −34 % (Python unverändert); portfolio_rolling() R −14 %, Python −88 % (263 → 32 ms); backcast_fit() Julia −89 % (47 → 5 ms); Studien: param_search() R −7 %, Python −8 bis −14 %, Julia −31 bis −51 %; bootstrap_study() Python −19 %, Julia −20 % (R unverändert); sensitivity_grid() Python −13 %, Julia −20 %; planning_lumpsum_vs_dca() R −7 %, Python −18 %, Julia −27 %. Übrige Aufgaben unverändert (innerhalb der Messstreuung).

Nur Python und Julia:

- Berichtigt (overfit_pbo(), wie R): Spalten, deren Standardabweichung wegen ±Inf nicht definiert ist (NaN), gelten nicht als „ohne Schwankung“ (bisher ausgeschlossen, mit Folgefehler „Mindestens zwei Punkte nötig.“ bzw. „alle Spalten ohne Schwankung“); log1p() warnt bei Renditen unter −1 und −Inf mit „NaNs produced“; ohne ein gültiges Paar von In- und Out-of-Sample-Kennzahl meldet die Regression wie R „lm: Längen von x und y passen nicht“ (bisher „lm: 0 (nicht-NA) Fälle“ bzw. kein Fehler).
- Berichtigt (overfit_pbo()): Bei S ≥ 34 (mehr als 2^31 − 1 Aufteilungen) bricht die Funktion wie R sofort mit der Warnung „NAs introduced by coercion to integer range“ und dem Fehler „invalid 'ncol' value (too large or NA)“ ab, statt alle Kombinationen aufzubauen (Python lief bisher aus dem Speicher); die Aufteilungen liegen als ganzzahlige Matrix vor (wie R), ohne Zwischenliste.
- Berichtigt (result_analysis()): Hat das Fenster der rollierenden Kennzahlen eine Benchmark ohne Schwankung, ist beta wie in R Inf bzw. NaN (Python brach bisher mit ZeroDivisionError ab); liegen die gemeinsamen Tage in genau zwei Kalendermonaten, meldet die Funktion wie R den Fehler von cor() („supply both 'x' and 'y' or a matrix-like 'x'“).

Nur Python:

- portfolio_rolling(): Kurse, Prüfung, Periodenwechsel und Fortschreiben werden einmal je Aufruf aufbereitet statt je Fenster über pandas; die Renditen je Fenster entstehen daraus mit numpy (gleiche Zahlen, Meldungen und Fehler je Fenster wie bisher).
- Studien: Die Umwandlung der Datumsspalte (pandas → Tage) und die Prüfung auf doppelte Tage entfallen ab dem zweiten Lauf einer Studie (Prüf-Cache), in planning_lumpsum_vs_dca() auch für die Zeitfenster der Daten.
- Paket: Lizenzangabe nach PEP 639 (license = "GPL-3.0-only" als SPDX-Ausdruck, license-files = LICENSE.md und COPYRIGHTS.md in [project]; die Lizenz-Klassifikation entfällt); der Bau braucht setuptools ≥ 77.0.3 (pip baut mit Build-Isolation). Das Wheel enthält LICENSE.md und COPYRIGHTS.md unter dist-info/licenses.

Nur Julia:

- backcast_fit(): Die Modellrenditen je Parametersatz (_bc_model_returns) rechnen typstabil in eigenen Schleifen (bisher dynamische Aufrufe je Tag, 5,6-mal langsamer als R).
- result_index() (und damit param_search() und andere Studien): Die Zahlungen je Tag werden ohne neuen Vektor je Tag summiert.

## SimLev 1.5.0

Minor-Update (R/Python/Julia). Rechenintensive Teile laufen jetzt im gemeinsamen C/C++-Kern (core/) statt in jeder Sprache für sich. Ergebnisse, Ausgaben, Warnungen und Fehler bleiben bitgleich zu 1.4.3; Python und Julia sind in den unten genannten Fällen jetzt wie R.

- withdrawal_simulation(), withdrawal_max_rate(), withdrawal_perfect_rate(): Die Kennzahlen je Pfad (mittlere, kleinste und sicherheitsäquivalente Entnahme, Drawdown der Entnahmen, Summe; auch bis zum Horizont), die Perfect Withdrawal Rate mit ihren Prüfungen, die realen Jahresrenditen aus Perioden und die Jahreszeilen des Tarifwegs rechnet der Kern (core/withdrawal_core_impl.h). Meldungen und ihre Aufrufe bleiben unverändert.
- regime_hmm(): Der Baum-Welch-EM (E- und M-Schritt, Log-Dichten, Abbruchtest) läuft im Kern (core/research_core_impl.h); Startwerte und Zufall bleiben in der Sprache.
- planning_goal(): Die Rückwärtsrekursion über das Vermögensgitter (Wertfunktion, Interpolation auf der Probit-Skala, Politik je Periode) läuft im Kern; Gitter und Vorwärtssimulation bleiben in der Sprache.
- overfit_pbo(): Die Aufteilungen der CSCV (In- und Out-of-Sample-Kennzahlen, bester Punkt, Rang, Logit, Median) laufen im Kern.
- Laufzeit gegenüber 1.4.3 (Median über 21 Läufe, alt und neu abwechselnd, ein Kern): regime_hmm (k = 2, Wochendaten) R −76 %, Python −72 %, Julia −79 %; overfit_pbo (S = 16) R −86 %, Python −64 %, Julia −50 %; planning_goal (n_grid 101, n_sim 1.000) R −43 %, Python −96 % (5,4 s → 0,23 s), Julia −49 %; withdrawal_simulation (2.000 Pfade, 30 Jahre) R −88 %, Python −81 %, Julia −37 %, mit Einkommensteuertarif R −55 %, Python −30 %, Julia −17 %; withdrawal_max_rate R −75 %, Python −80 %, Julia −21 %. Übrige Aufgaben unverändert (innerhalb der Messstreuung).
- Tests (Ordner tests des Repositorys): fünf neue Zufallsprüfungen im Gleichlauf mit 1.4.3 als Referenz (approx_fuzz, wd_fuzz, hmm_fuzz, goal_fuzz, pbo_fuzz; quick je 300, full je 2.000 Fälle).

Nur Python und Julia:

- approx() und approxfun() (und damit planning_goal(), Szenarien, backcast_fit()) interpolieren im Kern (core/slc_rbase.c, wie R's approx.c); in Python fällt die langsame Schleife weg.
- Berichtigt: approx(x, y, n = …) ohne xout meldet bei nicht endlichen Grenzen wie R „'from' must be a finite number“ bzw. „'to' …“ (bisher kein Fehler), und bei ganzzahligen Grenzen und Schrittweite liefert es wie R 0 statt −0.

Nur Python:

- Berichtigt: regime_hmm() gibt bei einer Übergangswahrscheinlichkeit 1 (erwartete Dauer unendlich) wie R keine Warnung „divide by zero“ mehr aus.

## SimLev 1.4.3

Patch-Update (R/Python/Julia). Ergebnisse und Meldungen bleiben unverändert, die Druckausgabe ändert sich nur durch zwei Korrekturen (unten); dazu ergänzt 1.4.3 Dateien, die in 1.4.2 fehlten, und ersetzt die Beispieldaten.

- Vollständigkeit: Julia: src/result.jl (Ergebnisobjekt SimLevResult mit print und summary) fehlte in 1.4.2, obwohl SimLev.jl die Datei einbindet; das Paket ließ sich daher nicht laden. R: die Hilfeseiten momentum_score.Rd und result_analysis.Rd fehlten in 1.4.2 und sind ergänzt.
- Beispieldaten: anlageklassen.csv neu erzeugt (in allen drei Paketen, mit Erzeugerskript). Rendite, Volatilität und Korrelation sind jetzt runde, hypothetische Annahmen zur Konstruktion eines Beispieldatensatzes (Rendite/Volatilität p. a.: Aktien 9 %/16 %, Anleihen 5 %/6 %, Rohstoffe 7 %/16 %, Managed Futures 8 %/10 %), kein Abbild realer Märkte; in 1.4.2 folgten sie Abrams, Bhaduri und Flores (2012), der Abschnitt „Beispieldaten“ in LITERATUR.md entfällt. Fallstudie im README, Tutorials und Abbildungen mit den neuen Daten neu gerechnet.
- Druckausgabe berichtigt (Zahlen unverändert): Im Druck von withdrawal_simulation() (summary) stehen fehlende Werte („–“) wieder rechtsbündig in ihrer Spalte; die Breite wurde mit sprintf("%10s") in Bytes statt Zeichen bemessen, und der Gedankenstrich hat in UTF-8 drei Bytes, die Zeile war daher je Spalte um zwei Zeichen zu kurz (R, Python und Julia). Julia: display() hängt an Ergebnisobjekte, deren Druck schon mit einem Zeilenumbruch endet (z. B. Optimierung, Parametersuche, sharpe_deflated, overfit_pbo), keine Leerzeile mehr an; die Ausgabe gleicht damit der von R und Python.
- Dokumentation: Versionsnamen statt Commit-Verweisen; der frühere Stand des R-Pakets heißt „0.5.0 (Vorfassung vor den Korrekturen)“ (erklärt in der Einleitung von r/NEWS.md).
- Tests: Der Abgleich der Beispielausgaben (tests/werkzeuge/doku/beispiele.py) vergleicht auch Leerzeilen; die Entnahme-Fälle in gleichlauf und fehler sind an den berichtigten Druck angepasst.

## SimLev 1.4.2

Patch-Update (R/Python/Julia). Ergebnisse, Ausgaben und Meldungen bleiben unverändert; neu sind Dokumentation, Hilfe, Beispieldaten und die Gliederung der Tests.

- Dokumentation: Das Haupt-README ist eine Fallstudie (Aktien, Anleihen, Rohstoffe und Managed Futures für einen deutschen Privatanleger, Ansparphase und Entnahme) mit Code in R, Python und Julia und echten, in allen drei Sprachen gleichen Ausgaben, dazu ein Haftungsausschluss. Je Sprache ein Tutorial mit denselben Kapiteln (R: Vignette, Python und Julia: examples/tutorial.md); das frühere R-Tutorial inst/tutorial geht darin auf. Kurze Sprach-READMEs, DEVELOPING je Sprache, Zuordnung der Funktionen in STRUKTUR.md und Quellen in LITERATUR.md; der Ordner docs entfällt, die Bilder liegen bei den Paketen. Alle drei Sprachen sind gleichrangig beschrieben: Die Rechenkerne liegen als gemeinsamer C/C++-Code in core/, die Sprachpakete bilden die Schnittstelle darum.
- Beispieldaten: anlageklassen.csv (synthetische Tageskurse für Aktien, Anleihen, Rohstoffe und Managed Futures 2005–2024; Rendite, Volatilität und Korrelation nach Abrams, Bhaduri und Flores 2012) mit Erzeugerskript, in allen drei Paketen.
- Hilfe: Alle 116 Exporte haben in R, Python und Julia Beschreibung, Argumente, Rückgabe und ein lauffähiges Beispiel; Python- und Julia-Docstrings inhaltlich gleich der R-Hilfe. Berichtigt: withdrawal_simulation ohne das nicht vorhandene Argument sparer_pauschbetrag, die alten Einzelargumente galten bis 0.8.0, DCC-Schätzung mit BFGS (Nelder-Mead nur als Rückfall).
- Quelltext: Kommentare überarbeitet, ohne interne Arbeitsstände; Maschinencode der C/C++-Kerne unverändert.
- Tests (Ordner tests des Repositorys, nicht Teil der Pakete): nach Zweck gegliedert in methodik (Steuerrecht, Tarif, Engine, Entnahme, Kennzahlen, C-Bibliothek; Erwartung aus Gesetz, Handrechnung, Formel bzw. Testvektoren), gleichlauf (alle drei Sprachen rechnen bitgleich), fehler, ausgabe, schnittstelle und werkzeuge, mit einem Einstieg je Sprache und tests/run.sh. Aus 1.364 Referenzfällen werden 347 Tests: Szenarien, die mehrere Ergebnisse zugleich prüfen (in sechs Bereichen als Aufrufketten), und Tabellen „Eingabe → Meldung“ bzw. „Eingabe → Wert“; 5,2 statt 6,5 MB, Zeilenabdeckung in R, C/C++, Python und Julia unverändert, alle bisher geprüften Meldungen bleiben geprüft. Die methodik-Tests stehen als Tabellen mit Quelle je Zeile; die erwarteten Werte sind unverändert.

## SimLev 1.4.1

Patch-Update (R/Python/Julia). Ergebnisse und Meldungstexte bleiben gleich; in R ändert sich nur die Kopfzeile der Meldungen aus dem Kern (unten).

- R: Abbrüche und Warnungen aus dem Kern von simulation(), die bis 1.4.0 als Aufruf (conditionCall) einen festen Ausdruck der früheren Phasen trugen (Aufrufe von .perform_trade_buy, .perform_trade_sell und .perform_asset_split, if-Bedingungen mit NA, max() ohne Werte, stats::uniroot im internen Zinsfuß), nennen jetzt den Aufruf von simulation() wie die Eingabeprüfungen; bei der Ausgabe ändert sich nur die Kopfzeile (z. B. „Fehler in simulation(d, s, splits = split_rule(…))“ statt „Fehler in .perform_asset_split(…)“), der Meldungstext bleibt wortgleich. Warnungen des internen Zinsfußes außerhalb von simulation() (MWRR in result_analysis) tragen keinen Aufruf mehr. Python und Julia sind nicht betroffen (sie bilden keine R-Aufrufe nach).
- Tests: Alle Tests liegen in einem eigenen Ordner tests des Repositorys mit einem Katalog (README): Referenzfälle aus R, eine Datei je Bereich (12 statt 4.449 Dateien, 6,5 statt 43 MB), ihre Generatoren, die Suiten für R, Python und Julia, der Gleichlauf, die eingefrorene Schnittstelle und die Laufzeitmessung. Die Ordner golden und tools sowie die Testordner der drei Pakete entfallen; die Pakete brauchen zum Bauen und Prüfen keine Tests. Den Abgleich der C-Kopien macht jetzt core/sync.py. Von 4.479 Referenzfällen (4.395 Modul- und 84 Engine-Fälle) bleiben 1.364: die je Fall gemessene kleine Fallmenge, die in R (mit C/C++), Python und Julia dieselben Codezeilen erreicht wie alle Fälle zusammen (Zeilenabdeckung erhalten), dazu je exportierter Funktion ein Fall. Die Generatoren erzeugen weiter alle Fälle (bis auf einen: die Warnung von cor(…, use = "everything", method = "kendall") mit NA ist in R 4.3.3 nicht reproduzierbar); der Gleichlauf vergleicht Python und Julia mit allen. Die Eingabeprüfungen von asset_config(), create_strategy(), strategy_validate(), strategy_update_asset(), tax_profile() und simulation() (Listen-Strategie, risk_free- und Basiszins-Spalte) sind Referenzfälle im Bereich wrapper und werden in allen drei Sprachen gegen R geprüft.

## SimLev 1.4.0

Minor-Update (R/Python/Julia). Ergebnisse, Ausgaben, Warnungen und Fehler bleiben bitgleich zu 1.3.0 (R); Python und Julia sind in den unten genannten Fällen jetzt wie R.

- simulation(): Die Engine ist ein gemeinsamer C++-Kern für R, Python und Julia (core/engine_core_impl.h, core/prepare_core_impl.h, core/evaluate_core_impl.h). Er umfasst die Tagesschleife (Kauf, Verkauf, Sparplan, Rebalancing, Liquidation), die Steuerphasen (Jahreswechsel, Vorabpauschale, § 23, Günstigerprüfung und Tarif, Verkäufe zum Ausschöpfen des Freibetrags, Steuerzahlung, Splits), die Vorbereitung (Termine wie seq.Date, Flags, Anfangszustand) und die Auswertung (Renditen, XIRR, Risikokennzahlen). Warnungen, Fehler und details-Ausgaben gibt der Kern als Codes aus; die Texte setzen die Sprachen wortgleich und in derselben Reihenfolge wie bisher. In den Sprachen bleiben Eingabeprüfung, Datenaufbereitung, Ergebnisobjekte, print, summary und plot sowie die Kennzahl-Helfer calculate_*.
- Laufzeit gegenüber 1.3.0 (tools/bench, Median über 6 Runden, alt und neu abwechselnd): S30 (eine Simulation über 30 Jahre mit Sparplan, Rebalancing und Steuer) R −94 %, Python −79 %, Julia −39 %; T3 (bootstrap_study mit Simulation je Pfad) R −64 %, Python −30 %, Julia −23 %. Aufgaben ohne simulation() unverändert im Rahmen der Messstreuung.
- Python und Julia (Abweichungen von R behoben): NA in einer Signalspalte bricht nicht mehr ab, sondern wirkt wie in R (kein Handelstag; an einem Jahreswechsel Abbruch wie R mit „missing value where TRUE/FALSE needed“), auch bei Signalen ohne Bestand bzw. ohne Geld. risk_free als logische oder Text-Spalte wird wie as.numeric gelesen, mit der Warnung „NAs introduced by coercion“. Ein Terminplan mit Spanne 0 oder negativ bzw. mit Start nach dem letzten Tag meldet den Fehler wie R statt in eine Endlosschleife zu laufen. NA in Bedingungen der Auswertung bricht wie in R ab, statt weiterzurechnen.
- Julia: Erster Aufruf jeder Hauptfunktion in einem frischen Prozess höchstens etwa 1 s (vorher bis 6 s); dafür Vorkompilieren etwa 240 s und Cache etwa 118 MB. Die Feldgrößen der flachen Felder zwischen Julia und der C-Hülle werden beim Vorkompilieren abgeglichen.
- Gleichlauf: Zufallsprüfungen über simulation() (sim_fuzz), Terminpläne (sched_fuzz) und Kennzahlen (metric_fuzz) mit Referenz aus R 1.3.0 in tools/gleichlauf/run.sh.

## SimLev 1.3.0

Minor-Update (R/Python/Julia).

- withdrawal_simulation: Tarifweg mit tax_profile(income = income_tariff(...)). Veranlagung je Planjahr und Pfad mit Einkommensteuer, Solidaritätszuschlag, Kirchensteuer, Günstigerprüfung und Kirchensteuer-Saldo des Vorjahres, gerechnet wie in simulation() (gemeinsamer Kern core/tariff_core_impl.h, bitgleich zu den R-Funktionen von simulation()). Der Saldo eines Jahres wird mit der ersten Entnahme des Folgejahres gezahlt bzw. mindert sie; eine Erstattung über die Entnahme hinaus fließt ins Depot. Am Pfadende und am Horizont wird sofort abgerechnet. Das zu versteuernde Einkommen gilt nominal wie angegeben (eine Zahl für alle Planjahre oder ein Vektor der Länge Planjahre; nach Kalenderjahren benannt nur mit einem SimLevResult als start_value). Das Argument income (z. B. Rente) zählt nicht dazu; den steuerpflichtigen Teil rechnen Nutzer selbst in taxable_income ein. Kirchensteuer und Günstigerprüfung werden wie bisher ausdrücklich in tax_profile() angegeben, nichts wird aus der Ansparphase übernommen. Neues Ergebnisfeld tariff_years (nur mit Tarifweg). Ohne Tarifweg bleiben alle Ergebnisse gleich.
- income_tariff() nimmt einen Vektor ohne Namen an; simulation() meldet einen solchen Vektor jetzt beim Lauf statt beim Aufruf von income_tariff().
- Python und Julia: Datumsformat mit allen strftime-Schaltern, Breiten und E/O-Formen wie R unter Linux (glibc); %OS beachtet digits.secs der internen Optionen; leeres Format und Ergebnisse über 2048 Bytes wie in R.
- Python und Julia: Zahlenlesen wie as.numeric (mehr als 17 Ziffern, Überlauf knapp über DBL_MAX, Hex-Zahlen mit sehr kleinem Exponenten, "-nan", "0x ") und %% bzw. %/% einschließlich NaN-Vorzeichen jetzt wie R; Python rechnet ohne numpy.longdouble über den gemeinsamen Kern core/slc_rbase_num.c.
- Dokumentation: Quelle zu regime_hmm berichtigt (Nystrup u. a. 2015, Journal of Portfolio Management 42(1)), Rabiner (1989) und Schwarz (1978) ergänzt; Quellen und Abweichungen für die Entnahmeregeln clyatt, endowment, sensible, hebeler, cape, one_over_n und abw.
- Herkunft und Rechte: einheitlicher Herkunftsblock in den Dateiköpfen; die gemeinsamen Kerne core/slc_rbase* sind als Nachbildung von R-Quellen ausgewiesen; COPYRIGHTS in allen drei Paketen gleich gegliedert (u. a. Singleton-Quicksort, Brent, hclust, Kalenderalgorithmen nach Hinnant); das Python-Wheel enthält COPYRIGHTS.md.
- Gleichlauf: Zufallsprüfungen für NA/NaN in den Engine-Kernen, Datum, R-Grundfunktionen und Tarif laufen in tools/gleichlauf/run.sh mit; R und Python werden dort stets vollständig neu gebaut.

## SimLev 1.2.0

Minor-Update (R/Python/Julia).

- sGARCH-Schätzung in einem einzigen Lauf: Trust-Region-Newton mit exakter Hesse-Matrix (Likelihood, Gradient und Hesse-Matrix in einem Durchlauf) auf den natürlichen Parametern mit den Schranken omega, alpha, beta >= 0 und alpha + beta < 1; der Startpunkt wird ohne Optimierung aus 12 Kandidaten (Variance Targeting und Momentenschätzer) nach der Likelihood gewählt. Ein Fit kann den Rand alpha = 0 so wieder verlassen. Auf 160 Prüfreihen stets der beste bekannte Wert (1.1.0: 38-mal darunter), auf 720 neuen simulierten Reihen 18-mal darunter (1.1.0: 213-mal); im Mittel schneller als 1.1.0. sGARCH-abhängige Ergebnisse (GARCH-Bootstrap, DCC) ändern sich. Die Persistenz am Rand ist jetzt genau 1 - 2^-50, die IGARCH-Warnung kann daher häufiger erscheinen.
- MS-GARCH: Likelihood und Gradient in einem Durchlauf, eigene Fassung für 2 und 3 Regime; etwa 1,6- bis 1,8-mal schneller bei gleichen Ergebnissen. Die Starts laufen mit cores > 1 parallel (POSIX-Threads, unter Windows nacheinander); das Ergebnis hängt nicht von der Thread-Zahl ab.
- Eine Bibliothek für alle Sprachen: Julia rechnet die Kerne von Engine, Steuer, FIFO, Entnahme und Research über dieselben C++-Kerne wie R und Python (C-Schnittstelle core/simlev_cabi.cpp); die eigenen Julia-Nachbauten entfallen. Julia braucht dafür einen C++-Compiler.
- Python und Julia rechnen die Nachbildungen der R-Grundfunktionen (Summen, Kumulationen, Sortierung, Rang, Quantile, tabulate, findInterval, cov/cor) über einen gemeinsamen C-Kern (core/slc_rbase*); Python bis zu 3-mal, Julia bis zu 1,5-mal schneller in den betroffenen Aufgaben. Kleine Randfälle (x^NA, findInterval mit einem Stützpunkt, Kendall mit Inf) verhalten sich jetzt wie in R.
- Engine-, Steuer- und FIFO-Kerne: Treffen NA und NaN in einer Rechenoperation zusammen, gilt die dokumentierte Regel „NA vor NaN“, unabhängig von Compiler und Operandenreihenfolge. R, Python und Julia rechnen damit auch in solchen Randfällen bitgleich; in R ändern sich nur NA/NaN-Randfälle, Ergebnisse mit gewöhnlichen Zahlen bleiben gleich.
- Python und Julia formatieren Datumswerte (strftime-Formate einschließlich %OSn) und lesen as.Date im Format %Y-%m-%d über einen gemeinsamen C-Kern (core/slc_rbase_date.c); die eigenen Nachbildungen entfallen. Python ist in den Aufgaben T5–T7 um etwa 50–80 % schneller.
- Julia rechnet Summen, Mittel und Kumulationen in erweiterter Genauigkeit sowie das Zahlenlesen wie R_strtod, %%, %/% und scientific() über die C-Kerne core/slc_rbase* (neu: core/slc_rbase_num.c); die eigene long-double-Nachbildung (ld80.jl) entfällt.

## SimLev 1.1.0

Minor-Update (R/Python/Julia).

- GARCH-Schätzung: analytischer Gradient für sGARCH und GJR-GARCH (f und g in einem Durchlauf, ganz im C-Kern); GJR-Fit etwa 13-mal, sGARCH-Fit etwa 8- bis 11-mal schneller bei gleicher oder besserer Likelihood. GARCH-abhängige Ergebnisse (GARCH-Bootstrap, DCC) ändern sich in den letzten Stellen.
- GPD-, DCC- und Backcast-Schätzung mit analytischem Gradienten: GPD-Fit etwa 2,5-mal, backcast_fit (rmse, mse, hybrid; Zielfunktion jetzt ganz im C-Kern) etwa 5- bis 7-mal schneller, bei gleicher oder besserer Güte. DCC mit BFGS statt Nelder-Mead: schneller und häufig mit besserer Likelihood, in Einzelfällen (2–6 %) aber in einem anderen lokalen Optimum mit geringerer Likelihood als 1.0.0. Die abhängigen Ergebnisse (EVT, dependence_dcc, backcast_fit) ändern sich.
- Genauigkeit: Steuerkern und Kendall-Tau ohne long double (kompensierte Summen bzw. exakte Ganzzahlrechnung), damit plattformunabhängig und korrekt gerundet; keine Ergebnisänderung.
- Entnahme: withdrawal_simulation rechnet mit Kirchensteuer und Günstigerprüfung über income_rate() (gemeinsamer Steuersatz-Baustein mit simulation()); income_tariff() ergibt dort einen Fehler mit Verweis auf income_rate(). Angaben der Ansparphase werden nicht übernommen, sondern in tax_profile() angegeben.
- keep_paths: TRUE behält alle Pfade, eine Zahl k die ersten k (bootstrap_study, withdrawal_simulation); ungültige Werte ergeben einen Fehler. Vermögensfächer mit Titelzusatz „(erste k von n Pfaden)“; Chunk-Dateien tragen bei k > 0 den Zusatz _keep<k>. Geändert: bootstrap_study(keep_paths = TRUE) behielt bisher still einen Pfad.
- keep_returns: param_search(keep_returns = c("day", "none")); TRUE/FALSE ergeben einen Fehler mit Hinweis auf die neuen Werte.

## SimLev 1.0.0

Major-Update (R/Python/Julia). Einzelheiten stehen im Abschnitt 0.5.0, der während der Entwicklung bis 1.0.0 fortgeschrieben wurde.

- Rechenkern: eigene C-Bibliothek für alle drei Sprachen (Julia per ccall): Zufallsgenerator, Verteilungen, lineare Algebra, Optimierer, GARCH/GJR-, GPD-, DCC- und MS-GARCH-Schätzung, Stineman-Interpolation, Glättungsspline, Kerndichte; geschrieben nach Fachliteratur.
- Unabhängigkeit: kein Code aus evd, imputeTS, stinepack, rugarch, Rsolnp, truncnorm oder numDeriv mehr; die Pakete stehen nur noch im Literaturverzeichnis.
- Zufall: eigener Generator mit simlev_seed() und seed-Argument; set.seed steuert SimLev nicht mehr; Ergebnisse unabhängig von cores und in R, Python und Julia gleich. Zufallsergebnisse ändern sich gegenüber 0.10.0.
- Schätzer: GJR-GARCH mit gamma < 0 unter alpha + gamma >= 0 und Stationarität (im Vergleich mit rugarch 51 von 51 Fällen gleichwertig oder besser); MS-GARCH mit analytischem Gradienten; t-Copula über ein Profil in nu mit Gauss-Grenzfall; qnorm mit eigenen Startnäherungen, rnorm und rgamma schneller als in R.
- Geändert: GARCH-Label "ml", dependence_dcc deterministisch; set_seed und rng_kind in Python und Julia entfallen; C-Bibliothek in Python und Julia Pflicht.
- Doku: Literaturabschnitt mit 112 geprüften Quellen, COPYRIGHTS und NEWS neu; Schnittstelle neu eingefroren.

## SimLev 0.10.0

Minor-Update (R/Python/Julia). Einzelheiten stehen im Abschnitt 0.5.0, der während der Entwicklung bis 1.0.0 fortgeschrieben wurde.

- Wrapper: wrapper_config() und asset_config(wrapper = ) bilden einen Zertifikat- bzw. Fonds-Wrapper als eigene Kursreihe ab (wrapper_nav()); innere Assets mit eigenem Umschichten und Orderkosten, tägliche Verwaltungs- und Performancegebühr mit High-Water-Mark; außen gelten Spread, Gebühren und Steuern wie bei jedem Asset.
- Geändert: asset_config() hat den Standard-Spread 0; der alte Fondsmodus simulation(funds = ) entfällt.
- Strategien: strategy_from_weights() und portfolio_template() nehmen Wrapper je Asset.
- Qualität: NaN-Randfälle der reinen Python- und Julia-Kerne an R angeglichen; Messskript überschreibt keine Ergebnisse.

## SimLev 0.9.1

Patch-Update (R/Python/Julia). Einzelheiten stehen im Abschnitt 0.5.0, der während der Entwicklung bis 1.0.0 fortgeschrieben wurde.

- Python: C-Erweiterung mit denselben Kernen wie R (Engine, FIFO, Steuer, Research, Entnahme, Abhängigkeit, Bootstrap, MS-GARCH-Filter), Zufallszahlen bitgleich zu R; reines Python bleibt als Rückfall.
- R: Parallelität gebündelt (wenige Forks statt einer je Einheit), z. B. bootstrap mit 2 Kernen 2,2 s -> 0,2 s.
- Ergebnisse in allen drei Sprachen unverändert.

## SimLev 0.9.0

Minor-Update (R/Python/Julia). Einzelheiten stehen im Abschnitt 0.5.0, der während der Entwicklung bis 1.0.0 fortgeschrieben wurde.

- Namen: einheitliche Benennung der Funktionen und Argumente in allen drei Sprachen (Tabelle alt -> neu im Abschnitt 0.5.0).
- Simulation: simulation() mit Bausteinen sim_costs, dca_plan, rebalance_plan, split_rule, tax_profile und funds_costs; Pfadnotation wie "dca.value" für Raster und Suchräume.
- Aufrufer: Bootstrap-Studien, Parametersuche, Sensitivitäten und Planung gehen über simulation(); Optionen nur noch als Schlüsselwort.
- Schnittstelle: Stand der drei Sprachen eingefroren und automatisch abgeglichen.

## SimLev 0.8.0

Minor-Update (R/Python/Julia). Einzelheiten stehen im Abschnitt 0.5.0, der während der Entwicklung bis 1.0.0 fortgeschrieben wurde.

- Prüfwerkzeuge: Abgleich der Schnittstelle der drei Sprachen (tools/api_snapshot), Referenzfälle in kompaktem Format mit gemeinsamen Eingaben, Laufzeitmessung (tools/bench).
- Verschlankung: entfernt sind interaktive Grafiken, create_config, migrate_strategy, as_list sowie scipy und TTR; Engine in Teilmodule aufgeteilt, Schichtentest, Schalter SIMLEV_* an einer Stelle.
- Parallelität: cores in Python (Fork-Prozesse) und Julia (Threads) mit denselben Ergebnissen wie R.

## SimLev 0.7.0

Minor-Update (R/Python/Julia). Einzelheiten stehen im Abschnitt 0.5.0, der während der Entwicklung bis 1.0.0 fortgeschrieben wurde.

- MS-GARCH: Maximum-Likelihood-Schätzung nach Haas, Mittnik und Paolella (2004) für 2–3 Regime mit sGARCH/gjrGARCH; Startwerte aus HMM-EM und Rangeinteilung, Raster und BFGS.
- Bootstrap: Verfahren ms_garch nutzt die eigene Schätzung; das R-Paket „MSGARCH“ wird nicht mehr gebraucht.
- Prüfung: im Vergleich mit MSGARCH 20 von 20 Fällen gleichwertig; R, Python und Julia bitgleich.

## SimLev 0.6.0

Minor-Update (Python/Julia). Einzelheiten stehen im Abschnitt 0.5.0, der während der Entwicklung bis 1.0.0 fortgeschrieben wurde.

- Grafik: Python zeichnet wie Julia eigenes SVG statt matplotlib; Dashboard, Analyse-, Abhängigkeits- und Überanpassungsgrafiken in einem Grafikmodul je Sprache.
- Datenobjekt: Grafiken liefern SimLevPlot mit svg, data, source und kind, damit eigene Darstellungen aus den Daten möglich sind.
- Optionen der Grafikfunktionen nur noch als Schlüsselwort.

## SimLev 0.5.1

Patch-Update (R/Python/Julia). Einzelheiten stehen im Abschnitt 0.5.0, der während der Entwicklung bis 1.0.0 fortgeschrieben wurde.

- Abhängigkeiten: evd (GPD-Anpassung), imputeTS/stinepack (Interpolation), rugarch mit Rsolnp und truncnorm (GARCH-Schätzung) als interne Teile eingebaut; R braucht zur Laufzeit nur Basis-R.
- Ableitungen: eigene Richardson-Extrapolation für Hesse- und Jacobi-Matrix statt numDeriv.
- C/C++-Kerne: Anbindung über R's C-Schnittstelle statt Rcpp, Fehlertexte unverändert.
- Ports: Python und Julia bilden die eingebauten Teile bitgleich nach; kleinere Korrekturen in Simulation und linearer Algebra.

## SimLev 0.5.0

Diese Fassung fasst den zunächst als 0.5.0 veröffentlichten Stand,
0.5.0 (Vorfassung vor den Korrekturen), Grundlage der Python- und Julia-Fassung 0.1.0, und alle danach
vorgenommenen Korrekturen und Erweiterungen zusammen; eine eigene
Zwischenversion dafür gibt es nicht. Neue Funktionen sind unten aufgeführt, darunter
`read_tax_tariff()` (Einkommensteuertarif aus einer austauschbaren Datei).
Neue Argumente: `order_fee`, `dca_fee`, `church_tax`, `harvest_mode`,
`harvest_day`, `harvest_loss_pot`, `taxable_income` und `tax_tariff` von
`simulation()`, `aux_type` von `bootstrap_config()` und `inflation_type` von
`withdrawal_cohorts()`. Entfernt wurde das Argument `horizon` von
`withdrawal_rule()` (es hatte keine Wirkung, siehe unten), ebenso die
interaktiven Grafiken und einige Aliasse (siehe „Bereinigung der
Schnittstelle“ unten). Neu sind einige
Ergebniselemente (z. B. `fees_paid`, `harvest_days`, `twr_index`,
`invested`, `external_flows`, `undefined_metrics`, `open_lots`,
`tax_report$open_tax_debt`, `tax_report$tariff_years` und
`tax_report$next_year` in `simulation()`, `adopted` in
`withdrawal_simulation()`, `failed_dates`, `B_failed`, `probability_dp`,
`full_years`, `initial`) sowie klare Fehlermeldungen und Warnungen bei
ungültigen Eingaben. Alle Meldungen und Ausgaben sind deutsch.

### SimLev eigenständig (1.0.0)

SimLev nutzt keine Funktionen aus
fremden Paketen mehr. Zufall und Numerik rechnet eine eigene C-Bibliothek
(kanonisch in `core/`, Kopien in `src/`, `python/src/core/`,
`julia/deps/core/`), die R, Python und Julia gemeinsam nutzen. Die Pakete
evd, imputeTS, stinepack, rugarch, Rsolnp, truncnorm, MSGARCH und numDeriv
erscheinen nur noch als Literatur bzw. Prüforakel (Abschnitt „Literatur“
[`LITERATUR.md`](../LITERATUR.md)); `inst/COPYRIGHTS` und das Feld `Copyright:` in
`DESCRIPTION` nennen keine fremden Autoren mehr. Die Quellen jedes Kerns
stehen im Kopf seiner Datei und im Abschnitt „Literatur“.

**Was ersetzt wurde:**

| Bereich | bisher | jetzt (C-Bibliothek von SimLev) |
|---|---|---|
| Zufall | R's Zufallszahlen (`set.seed()`, Mersenne-Twister, L'Ecuyer-CMRG je Pfad, `sample.int`, `rnorm`, `rgeom`, `rchisq`) | xoshiro256** mit SplitMix64-Seeding, unabhängige Ströme über Sprünge um 2^128, eigene Ziehungen (Inversion, Lemire, Marsaglia-Tsang); neu `simlev_seed()` |
| Verteilungen | `pnorm`, `qnorm`, `dnorm`, `pt`, `qt`, `lgamma`, `plogis`, `qlogis` aus R | eigene Kerne (Reihen, Kettenbrüche, Asymptotik nach DLMF) |
| lineare Algebra | `chol`, `solve`, `backsolve`, `determinant`, `eigen`, `%*%`, `crossprod`, `tcrossprod`, `qr`, `lm`, `lm.fit`, `poly`, `glm` | Cholesky, SPD-Löser, Jacobi-Eigenwerte, Householder-QR mit Pivotisierung, Logit-IRLS, Matrixprodukt mit fester Summationsfolge |
| Optimierer | `optim` (Nelder-Mead, BFGS, L-BFGS-B) | BFGS, projizierter BFGS, Nelder-Mead |
| GARCH/GJR (`bootstrap()` `"garch"`, `"gjr_garch"`, Kopplung, `dependence_dcc()`, `dependence_analysis()`) | `ugarchfit` aus rugarch mit Rsolnp (`solnp`, `gosolnp`), truncnorm und eigener Richardson-Hesse-Matrix | eigene Maximum-Likelihood-Schätzung |
| GPD (`"evt"`) | `fpot` aus evd | eigene Maximum-Likelihood-Schätzung |
| DCC | `optim` (Nelder-Mead) und eigener Filter | ganz in C |
| MS-GARCH (`"ms_garch"`, `"ms_ar_garch_m"`, `"tvtp_ms_garch"`) | eigene Schätzung mit `optim`, 2 Starts | ganz in C, 12 Starts |
| Stineman (`fill = "stine"`, `index_fill = "stine"`) | `na_interpolation` aus imputeTS mit `stinterp` aus stinepack | eigener Kern |
| Glättungsspline (`backcast_fit(model = "spline")`) | `smooth.spline` | Reinsch-Spline mit Knoten an allen Stützstellen, Glättung per GCV |
| Kerndichte (nur Grafik) | `density` | eigene Gauß-Kerndichte, Bandbreite nach Silverman |
| Welch-Test (`signal_analysis()`) | `t.test` | eigener Welch-Test |
| Bootstrap-Kerne | C++ mit R's Zufallszahlen | C mit dem Zufall von SimLev |

Weiter genutzt werden Grundfunktionen von R wie `quantile`, `sort`, `order`,
`cor`, `approx`, `filter`, `optimize`, `uniroot`, `hclust`, `p.adjust`,
`format` und `sprintf`; Python und Julia bilden sie nach (siehe
`python/COPYRIGHTS.md`, `julia/COPYRIGHTS.md`).

**Was sich für Nutzer ändert, mit Umstellungshinweisen:**

- **Zufall und `seed`:** `set.seed()`, `RNGkind()` und `.Random.seed` wirken
  auf SimLev nicht mehr; SimLev liest, setzt und löscht `.Random.seed` nie.
  Den Zustand setzt `simlev_seed(k)`; zufällige Funktionen nehmen weiter
  `seed`. Mit `seed = NULL` zieht ein Aufruf genau einmal einen Startwert k
  aus dem Zustand von SimLev und rechnet wie mit `seed = k`
  (`bootstrap()`/`bootstrap_study()` legen k unter `$seed` ab); mit
  `seed = k` bleibt der Zustand unberührt. Ergebnisse hängen nicht von
  `cores` oder `chunk_size` ab und sind in R, Python und Julia bitgleich.
  Zufällige Ergebnisse ändern sich gegenüber früher (anderer Generator,
  gleiche Verteilung); mit einem alten Seed gespeicherte Ergebnisse lassen
  sich nicht exakt wiederholen. `withdrawal_max_rate()` löst
  `horizon$seed = NULL` einmal auf und nutzt in allen Suchschritten dieselben
  Laufzeiten. Umstellung: `set.seed(1); bootstrap(…)` wird zu
  `bootstrap(…, seed = 1)` oder `simlev_seed(1); bootstrap(…)`. Eigene
  Eingabedaten dürfen weiter mit `set.seed()` und `rnorm()` erzeugt werden.
- **GARCH-Label `"ml"`:** Die GARCH-Stufe meldet ihren Weg als `"ml"` statt
  `"rugarch"` bzw. `"optim"` (Rückfälle `"momente"` und `"konstant"`; Spalte
  `method` von `dependence_dcc()`, Meldungen von `bootstrap()`). Code, der
  auf `"rugarch"` prüft, muss auf `"ml"` umgestellt werden. Die
  Schätzwerte ändern sich; die Log-Likelihood ist in den Referenzreihen gleich
  oder höher als mit rugarch (Ausnahme GJR mit negativem Leverage, unten).
  Die rugarch-Meldung zu weniger als 100 Datenpunkten entfällt; neu ist die
  Warnung „GARCH: ML-Schätzung fehlgeschlagen, verwende Moment-Schätzer“.
- **`dependence_dcc()` deterministisch:** Der seltene Rückfall auf gosolnp,
  der den Zufallszustand aus der Uhrzeit setzte, entfällt. Wiederholte Aufrufe
  liefern dieselben Zahlen, unabhängig von der Uhrzeit.
- **GJR mit γ ≥ 0:** Die Parametrisierung erzwingt γ ≥ 0. Bei negativem
  Leverage-Effekt schätzt SimLev γ = 0, wo rugarch ein kleines negatives γ
  zuließ (α + γ ≥ 0); in 19 von 51 GJR-Prüffällen lag rugarch dort besser,
  um bis zu 1,6·10⁻³ relativ in der Log-Likelihood. Umstellung: Bei Daten mit
  negativem Leverage `"garch"` statt `"gjr_garch"` verwenden.
- **Spline und Kerndichte:** `backcast_fit(model = "spline")` nutzt einen
  Reinsch-Glättungsspline mit Knoten an allen Stützstellen statt
  `smooth.spline()` (das bei vielen Punkten Knoten auswählt);
  `regression$fit` ist ein Splineobjekt von SimLev. In den Referenzfällen
  weichen die Renditen um bis zu 3·10⁻³ relativ ab, die Kennzahlen um bis zu
  1,6 %; der Zielwert des Fits ist gleich oder kleiner. Die Kerndichte in
  `plot()` von Bootstrap-Studien summiert direkt statt über FFT; gegen
  `density()` lag der Unterschied bei bis zu 4,2·10⁻³ des Maximums (nur
  Grafik).
- **Fehler bei Randfällen:** Die Kerne prüfen ihre Eingaben strenger als R:
  NA, NaN oder Inf in der rechten Seite eines linearen Gleichungssystems
  (Risikoparität, Copula-Szenarien) ergibt den Fehler „solve: NA/NaN/Inf in
  der rechten Seite“ statt NA im Ergebnis; nicht endliche Werte in einer
  Stineman-Interpolation (`fill = "stine"`) ergeben „stinterp: NA/NaN/Inf
  in y“ statt Inf/NaN; eine 0×0-Matrix ergibt ein leeres Ergebnis statt eines
  Fehlers. Die Meldung zu einer nicht positiv definiten Matrix ist deutsch
  („chol: Matrix nicht positiv definit (führende Minore der Ordnung k)“).
- **Welch-Test mit NA:** Sind in `signal_analysis()` beide verglichenen
  Bereiche konstant, sind t und p `NA`, statt dass `t.test()` mit „data are
  essentially constant“ abbricht. `signal_analysis()$fit$model` ist kein
  `lm`-Objekt mehr (Koeffizienten `(Intercept)`, `z`, `z^2`, …, Basis
  `c(center, scale)`); angepasste Werte und R² sind gleich.
- **Schranken bei BFGS und Nelder-Mead:** Die interne Optimierer-Hülle
  `.sl_optim()` bricht mit einem Fehler ab, wenn Schranken mit BFGS oder
  Nelder-Mead übergeben werden (`optim()` warnte und wechselte das
  Verfahren). Kein exportierter Aufruf ist betroffen; wer `.sl_optim()`
  direkt nutzt, wählt `"L-BFGS-B"` bzw. `"PBFGS"`.
- **Warnung zur IGARCH-Nähe:** Auf Daten ohne Volatilitätsbündelung liegt die
  ML-Schätzung oft am Rand β → 1; dann erscheint häufiger die Warnung
  „GARCH: Persistenz 1.0000 (nahe IGARCH)“ (ab Persistenz 0,999). Die
  Simulation läuft weiter; der Filter startet dann mit der
  Stichprobenvarianz.
- **Weitere kleine Änderungen:** `sharpe_haircut()` rechnet die
  Rücktransformation über das obere Ende der Normalverteilung (sichtbar nur
  bei p < 10⁻⁸); die IRLS-Warnung lautet „glm: Algorithmus konvergiert nicht“
  statt „glm.fit: algorithm did not converge“. Alle übrigen Ergebnisse
  ändern sich nur im Rahmen der Rechengenauigkeit.

**Laufzeit** (`tools/bench`, Median in Sekunden, ein Kern, vor und nach dem
Einbau der eigenen Kerne (1.0.0), beide mit dem eigenen Zufall):

| Aufgabe | R vorher | R jetzt | Python vorher | Python jetzt | Julia vorher | Julia jetzt |
|---|---|---|---|---|---|---|
| S30 `simulation`, 30 Jahre | 0,228 | 0,223 | 0,120 | 0,079 | 0,023 | 0,019 |
| T1 `bootstrap` stationär | 0,039 | 0,040 | 0,031 | 0,039 | 0,023 | 0,014 |
| T2 `bootstrap` GARCH | 0,390 | 0,028 | 0,253 | 0,040 | 0,163 | 0,021 |
| T3 `bootstrap_study` | 0,477 | 0,570 | 0,537 | 0,528 | 0,094 | 0,099 |
| T4 `withdrawal_simulation` | 0,060 | 0,110 | 0,111 | 0,111 | 0,073 | 0,052 |
| T5 `dependence_analysis` mit DCC | 0,393 | 0,051 | 0,515 | 0,114 | 0,076 | 0,031 |
| T6 `min_cvar` | 0,084 | 0,083 | 0,157 | 0,120 | 0,085 | 0,083 |
| T7 `hrp` | 0,005 | 0,007 | 0,045 | 0,044 | 0,004 | 0,004 |
| T8 MS-GARCH-Schätzung | 0,938 | 1,293 | 0,518 | 1,271 | 0,265 | 1,325 |

GARCH und DCC sind 6- bis 14-mal schneller. Die MS-GARCH-Schätzung ist in
allen drei Sprachen gleich teuer (etwa 1,3 s), weil sie jetzt im selben
C-Kern zwölf statt zwei Starts rechnet. T3 und T4 schwanken in R; zwei
Wiederholungen ergaben keinen gesicherten Unterschied.

**Entfernt:** `R/vendor_*.R` und `src/vendor_*` (evd, imputeTS, stinepack,
rugarch, Rsolnp, truncnorm), `R/richardson.R`, die früheren Bootstrap-, DCC-
und MS-GARCH-Kerne (`src/bootstrap_core.cpp`, `src/dependence_core.cpp`,
`src/ms_garch.c`) und die nicht mehr genutzten Hüllen (`.imputets_locf`,
`.dcc_filter`, `.ms_garch_filter`, `.boot_*`, `.ms_garch_unpack/pack/stat`).
Die geteilten Kerne der Engine, FIFO, Steuer, Research und Entnahme liegen
kanonisch in `core/`; ihr Maschinencode in R ist unverändert. Die
Schnittstelle ist mit `simlev_seed()` neu festgeschrieben
(`tools/api_snapshot/CHANGES.md`).

**Tests:** Die testthat-Suite und die gespeicherten Referenzfälle beschreiben
den Stand davor und sind bis zum Neuaufbau ausgesetzt (`SIMLEV_LEGACY_TESTS=1`
führt sie aus). Bis dahin prüft die Gleichlaufprüfung
`tools/gleichlauf/run.sh`: Der vollständige Lauf vom 27.10.2026 ergab 4.260
von 4.260 Modul-Fällen und 1.182 von 1.182 Engine-Fällen in Python und Julia
bitgleich zu R.

### Eigene numerische Kerne (1.0.0)

- **Verteilungen, lineare Algebra, Optimierer und Modelle aus der C-Bibliothek von SimLev statt R's stats bzw. der übernommenen Pakete:** `pnorm`/`qnorm`/`dnorm`/`pt`/`qt`/`lgamma`/`plogis`/`qlogis`, `chol`/`solve`/`backsolve`/`determinant`/`eigen`, `%*%`/`crossprod`/`tcrossprod` (internes `%m%`, je Element aufsteigend summiert), `qr`/`lm`/`lm.fit`/`poly`/`glm`, `t.test` (eigener Welch-Test), `density` (eigene Gauß-Kerndichte, nur Grafik) und `optim` (BFGS, projizierter BFGS, Nelder-Mead) rechnen in SimLev selbst. **Geänderte Ergebnisse:** Die GARCH-Stufe von `bootstrap()` (`"garch"`, `"gjr_garch"`, Kopplung) und `dependence_dcc()`/`dependence_analysis()` schätzt per eigener ML (GJR mit γ ≥ 0) statt mit rugarch und meldet den Weg `"ml"` statt `"rugarch"`/`"optim"` (Warnung „GARCH: ML-Schätzung fehlgeschlagen, verwende Moment-Schätzer“); `dependence_dcc()` ist deterministisch (kein gosolnp-Rückfall mit Uhrzeit-Seed mehr); der GPD-Fit (`"evt"`) nutzt eine eigene ML statt evd; MS-GARCH läuft ganz in C mit zwölf Starts; `backcast_fit(model = "spline")` nutzt einen Reinsch-Glättungsspline mit Knoten an allen Stützstellen (`regression$fit` ist ein SimLev-Splineobjekt), `"stine"` eine eigene Stineman-Interpolation; `signal_analysis()$fit$model` ist kein `lm`-Objekt mehr (Koeffizienten, angepasste Werte, Grad, Basis; angepasste Werte und R² unverändert); `sharpe_haircut()` rechnet die Rücktransformation über das obere Normalende. Alle übrigen Ergebnisse ändern sich nur im Rahmen der Rechengenauigkeit; R, Python und Julia bleiben bitgleich. Zusammenfassung oben („SimLev eigenständig“).

### Eigener Zufall (1.0.0)

- **Zufall von SimLev statt R's Zufallszahlen:** Alle zufälligen Funktionen (`bootstrap()`, `bootstrap_study()`, `param_bootstrap()`, `param_search()`, `sharpe_test()`, `overfit_reality_check()`, `dependence_analysis()`, `tail_regression()`, `portfolio_optimize()`, `portfolio_rolling()`, `bootstrap_pooled()`, `planning_goal()`, `scenario_copula()`, `regime_hmm()`, `withdrawal_horizon()`/`withdrawal_simulation()`/`withdrawal_max_rate()`) ziehen aus dem Zufallszustand von SimLev (xoshiro256**, neu `simlev_seed()`); `seed = NULL` zieht genau einmal einen Startwert daraus, `set.seed()` wirkt nicht mehr. Zufällige Ergebnisse ändern sich daher (gleiche Verteilung), sind aber in R, Python und Julia bitgleich und unabhängig von `cores`; `withdrawal_max_rate()` nutzt bei `horizon$seed = NULL` in allen Suchschritten dieselben Laufzeiten. Zusammenfassung oben („SimLev eigenständig“).

### Restpunkte Fonds-Wrapper (0.10.0)

- **Auswahl aus `wrapper_nav()`:** Neue Methode `[.SimLevWrapperNav`: Jede Auswahl von Zeilen oder Spalten (`x[i, ]`, `x[j]`, `x[]`, über `[` auch `head()`, `tail()`, `subset()`) liefert einen gewöhnlichen `data.frame` ohne Klasse `SimLevWrapperNav` und ohne die Attribute `inner` und `wrapper` (bisher behielt eine Zeilenauswahl Klasse und Attribute, eine Spaltenauswahl die Klasse), weil das innere Ergebnis nicht mehr zum Ausschnitt passt. Python und Julia ebenso. Das ganze Objekt bleibt unverändert nutzbar, auch in `withdrawal_simulation(x = …)`.
- **`withdrawal_simulation()`:** Eine Tabelle mit Spalte `date` (z. B. ein Ausschnitt aus `wrapper_nav()`) als `x` ergibt jetzt einen klaren Fehler mit Hinweis auf `withdrawal_cohorts(x, price = …)` (bisher „x muss eine numerische Matrix …“, in Python ohne Fehler mit unsinnigen Zahlen).
- **`strategy_from_weights()`/`portfolio_template()` mit `wrapper`:** Ein `SimLevWrapperConfig` gilt für alle Assets, eine benannte Liste solcher Objekte je Asset (Assets ohne Eintrag ohne Wrapper; in `portfolio_template()` gelten die Namen nach `map`). Unbekannte Namen, andere Elemente, eine Liste ohne Namen und `wrapper` mit `trading = "signal"` (Meldung nennt das Asset) sind ein Fehler. Bisher wurde ein `SimLevWrapperConfig` als benannte Liste je Asset zerlegt (R: Fehler von `asset_config()`, Python und Julia: Wrapper stillschweigend weggelassen).
- Neue Referenzfälle: `wrapper` 9 (jetzt 81), `data_prep` 15 (jetzt 175); alle bisherigen Fälle byte-gleich.

### Fonds-Wrapper (0.10.0)

Neu: `wrapper_config()`, `wrapper_nav()` und das Argument `asset_config(wrapper = )`. Ein Fonds-Wrapper (Zertifikat oder Fonds über eine innere Strategie) ist **ein** Asset der Strategie; `simulation()` rechnet vor der Engine seinen Anteilswert aus den inneren Spalten von `data` und handelt und besteuert ihn wie ein Einzelpapier. Alle bisherigen Referenzfälle rechnen unverändert; neu ist das Modul `golden/modules/wrapper` (72 Fälle; Python und Julia bitgleich seit Teil D).

- **`wrapper_config(strategy, rebalance, costs = funds_costs(), order_fee, volume)`:** innere Strategie (Signale erlaubt, keine verschachtelten Wrapper), inneres Umschichten, Kosten, Ordergebühr der inneren Käufe und Verkäufe (Format wie `sim_costs()`) und Fondsvolumen in EUR (Pflicht bei festen Beträgen `fixed`, `min`, `max`; die innere Rechnung startet dann mit diesem Volumen, sonst mit 100). Innere Spreads gelten wie angegeben; Werte > 0 ergeben einen Hinweis.
- **Anteilswert (`wrapper_nav()`):** innere Bruttorechnung ohne Steuern mit `fractions = TRUE`; Verwaltungsgebühr täglich je Kalendertag (`fee / 100 · Δd / 365` bzw. `/ 366` im Schaltjahr); Performancegebühr täglich gegen die High-Water-Mark abgegrenzt und am letzten Datentag jedes Kalenderjahres festgeschrieben (ESMA-Leitlinien zu Performancegebühren für OGAW; bei Zertifikaten gelten die Emissionsbedingungen). Ergebnis `SimLevWrapperNav` mit `date`, `nav`, `gross`, `fee`, `perf_fee` (abgegrenzt), `perf_paid` (festgeschrieben) und `hwm`, inneres Ergebnis als Attribut `inner`; Druck mit Zeitraum, Kosten und Endwert. Auch als Renditequelle `withdrawal_simulation(x = wrapper_nav(...))`.
- **`asset_config(wrapper = )`:** Der Asset-Name ist dann keine Kursspalte (gleichnamige Spalte in `data`: Fehler), nur `trading = "bnh"` (keine Signale auf den Anteilswert). Steuer nach `asset_class`/`tax_regime` (Zertifikat = Kapitalforderung; `tax_regime = "investment_fund"` mit Teilfreistellung und Vorabpauschale), Spread, Order- und Sparplangebühren, Kirchensteuer, `harvest` und `open_lots` wie bei jedem Asset. `print()` zeigt eine Zeile zum Wrapper; `strategy_update_asset()` (auch `wrapper =` hinzufügen bzw. mit `NULL` entfernen), `strategy_add_asset()` und `strategy_validate()` (prüft die inneren Spalten) gehen damit.
- **`simulation()`:** `splits` gelten für die inneren Spalten, der Anteilswert splittet nicht. Beginnt der Anteilswert später, gilt der bestehende Weg für später startende Assets. Mit `details = TRUE` kommt `result$wrappers` (je Wrapper-Asset der `SimLevWrapperNav`) dazu; ohne `details` bleibt das Ergebnis unverändert. Meldungen, Warnungen und Fehler der inneren Rechnung tragen das Präfix „Wrapper '<Name>' (innere Rechnung)“.
- **Aufrufer:** `bootstrap_study()`, `param_search()` (der `builder` kann den Wrapper bauen), `param_bootstrap()`, `sensitivity_*()` und `overfit_*()` gehen über `simulation()` und rechnen den Anteilswert je Pfad bzw. Lauf neu; Bootstrap zieht die inneren Spalten. `planning_lumpsum_vs_dca()` nimmt als Kurs des Wrappers den Anteilswert im Fenster. `tactical_simulation()`, `strategy_from_weights()` und `portfolio_template()` bauen ihre Strategien selbst aus Spalten bzw. Gewichten (ohne Wrapper).
- **`print(funds_costs())`** zeigt die Überschrift „Fondskosten (funds_costs)“ statt „Fondsmodus“ (Referenzfälle `engine/pr18`, `pr19`; Python und Julia gleich angepasst).

### Standard-Spread 0 und alter Fondsmodus entfernt (0.10.0)

Die Schnittstelle ist neu eingefroren (`tools/api_snapshot/CHANGES.md`).

- **Standard-Spread jetzt 0:** `asset_config(spread = 0)` statt `0.1`; wer Spreads abbilden will, gibt sie an. Ausdrücklich gesetzte Werte bleiben. Ohne Angabe rechnen damit `asset_config()`, Listen an `create_strategy()`, `strategy_from_weights()`, `portfolio_template()`, die `asset_args` von `tactical_simulation()` und die Standardstrategie von `sensitivity_leverage()` ohne Spread (bisher 0,1 %). Die Referenzfälle bleiben gleich: Ihre Generatoren schreiben `spread = 0.1` jetzt aus.
- **Alter Fondsmodus entfernt:** `simulation()` hat kein Argument `funds` mehr; `simulation(..., funds = funds_costs())` ergibt den üblichen Fehler für ein unbekanntes Argument (`unused argument (funds = funds_costs())`), ohne Sonderbehandlung. Entfallen sind der Engine-Weg `tax_mode = "funds"` (Fondskosten am 31.12. und anteilig am letzten Tag mit Teilverkauf, Performancegebühr gegen den Höchststand des Depots, Steuer auf den Gesamtgewinn bei Liquidation) sowie der Baustein `funds` in `sim_args`, Rastern und Suchräumen (Pfade `"funds.*"`); die flachen Namen `funds_fee` und `bonus_fee` sind jetzt unbekannte Argumente. Die geteilten C/C++-Kerne enthielten keinen Fondscode.
- **Umstellung:** Nachfolger ist der Fonds-Wrapper `wrapper_config()` (siehe oben) mit `funds_costs()` als Kostenbaustein: Der Wrapper wird als eigene Kursreihe (Anteilswert) gerechnet und außen wie ein Einzelpapier gehandelt und besteuert. Unterschiede zum alten Modus: Die Fondskosten werden täglich vom Anteilswert abgezogen (bisher am 31.12. aus der Summe der Tageswerte bzw. anteilig am letzten Tag), und die Performancegebühr bemisst sich am Höchststand je Anteil (bisher am Höchststand des Depots, der mit jeder Einzahlung stieg). `funds_costs()` bleibt mit Prüfung und Druckausgabe exportiert; `simulation()` nimmt es nicht an.
- **Referenzfälle:** Entfernt sind die 39 Referenzfälle des Fondsmodus: 13 in `golden/cases` (`f07_funds_liq`, `f08_funds_1231`, `f28_details_split_funds`, `r018`, `r035`, `r052`, `r086`, `r171`, `r222`, `r358`, `r443`, `r460`, `r477`), 2 in `golden/extra` (`x02_30y_funds_split_int`, `x16_funds_fee_high`) und 24 im Modul `engine` (`bk01`, `bk18`, `bk19`, `ch12`, `fee05`, `fu01`–`fu11`, `fu14`, `fu16`, `gp05`, `hv15`, `zz02`, `zz08`, `zz13`, `zz20`); Engine-Fälle jetzt 90 (55 + 35), Modul-Fälle 4.659. Alle übrigen Fälle rechnen unverändert (Nachweis und Liste in `golden/README.md`, im Repository bis 1.4.0); acht Fehlerfälle in `bootstrap`, `param_search` und `sensitivity` nennen `funds` nicht mehr in der Liste der Bausteine.

### Eingefrorene Schnittstelle (0.9.0)

Die Schnittstelle 0.5.0 ist in `tools/api_snapshot/frozen/r.json` festgehalten und wird von `tests/testthat/test-api-frozen.R` und `tools/api_snapshot/run.sh --check` geprüft; Änderungen nur über `run.sh --freeze` mit Eintrag in `tools/api_snapshot/CHANGES.md`.

### Umbenennungen (0.9.0)

Mechanisch umbenannt mit `tools/rename.py` nach `tools/rename_map.tsv`; die Rechnung ist unverändert (Nachweis über die Referenzfälle). Die alten Namen gibt es nicht mehr.

| Art | gilt für | alt | neu |
|---|---|---|---|
| Funktion | – | `align_series` | `series_align` |
| Funktion | – | `align_macro` | `series_align_macro` |
| Funktion | – | `check_series` | `series_check` |
| Funktion | – | `splice_series` | `series_splice` |
| Funktion | – | `leveraged_series` | `series_leverage` |
| Funktion | – | `convert_currency` | `series_convert_currency` |
| Funktion | – | `deflate` | `series_deflate` |
| Funktion | – | `set_expected_return` | `series_shift_return` |
| Funktion | – | `total_return_index` | `index_total_return` |
| Funktion | – | `money_market_index` | `index_money_market` |
| Funktion | – | `currency_hedged_index` | `index_currency_hedged` |
| Funktion | – | `bond_index_from_yields` | `index_bond` |
| Funktion | – | `add_asset` | `strategy_add_asset` |
| Funktion | – | `remove_asset` | `strategy_remove_asset` |
| Funktion | – | `update_asset` | `strategy_update_asset` |
| Funktion | – | `validate_strategy` | `strategy_validate` |
| Funktion | – | `compute_rebal_trigger` | `rebalance_trigger` |
| Funktion | – | `block_length` | `bootstrap_block_length` |
| Funktion | – | `pooled_bootstrap` | `bootstrap_pooled` |
| Funktion | – | `validate_bootstrap` | `bootstrap_validate` |
| Funktion | – | `study_metrics` | `bootstrap_study_metrics` |
| Funktion | – | `validate_dependence` | `dependence_validate` |
| Funktion | – | `dcc_fit` | `dependence_dcc` |
| Funktion | – | `fit_copula` | `copula_fit` |
| Funktion | – | `covar_analysis` | `tail_covar` |
| Funktion | – | `quantile_reg` | `quantile_regression` |
| Funktion | – | `copula_scenarios` | `scenario_copula` |
| Funktion | – | `crisis_replay` | `scenario_crisis` |
| Funktion | – | `entropy_pooling` | `scenario_entropy_pooling` |
| Funktion | – | `efficient_frontier` | `portfolio_frontier` |
| Funktion | – | `risk_contributions` | `portfolio_risk_contributions` |
| Funktion | – | `rolling_optimization` | `portfolio_rolling` |
| Funktion | – | `cpcv_portfolio` | `portfolio_cpcv` |
| Funktion | – | `probabilistic_sharpe` | `sharpe_probabilistic` |
| Funktion | – | `deflated_sharpe` | `sharpe_deflated` |
| Funktion | – | `min_track_record` | `sharpe_min_track_record` |
| Funktion | – | `pbo` | `overfit_pbo` |
| Funktion | – | `reality_check` | `overfit_reality_check` |
| Funktion | – | `walk_forward` | `overfit_walk_forward` |
| Funktion | – | `plateau` | `param_plateau` |
| Funktion | – | `target_volatility` | `tactical_target_volatility` |
| Funktion | – | `conditional_volatility` | `tactical_conditional_volatility` |
| Funktion | – | `glidepath` | `tactical_glidepath` |
| Funktion | – | `blend_weights` | `tactical_blend` |
| Funktion | – | `leverage_sensitivity` | `sensitivity_leverage` |
| Funktion | – | `rebalancing_sensitivity` | `sensitivity_rebalancing` |
| Funktion | – | `horizon_model` | `withdrawal_horizon` |
| Funktion | – | `perfect_withdrawal_rate` | `withdrawal_perfect_rate` |
| Funktion | – | `goal_optimize` | `planning_goal` |
| Funktion | – | `lumpsum_vs_dca` | `planning_lumpsum_vs_dca` |
| Funktion | – | `return_heatmap` | `result_heatmap` |
| Funktion | – | `deep_analysis` | `result_analysis` |
| Funktion | – | `read_tax_tariff` | `tax_tariff` |
| Argument | `asset_config` | `action_type` | `trading` |
| Argument | `asset_config`, `withdrawal_simulation` | `asset_bonus` | `partial_exemption` |
| Argument | `asset_config` | `asset_share` | `share` |
| Argument | `asset_config` | `asset_spread` | `spread` |
| Argument | `asset_config` | `asset_start` | `start` |
| Argument | `bootstrap_data`, `bootstrap_study`, `withdrawal_paths` | `start_date` | `start` |
| Argument | `portfolio_rolling` | `x` | `data` |
| Argumente | `withdrawal_simulation` | `tax_mode`, `tax_rate`, `sparer_pauschbetrag` | `tax = tax_profile(rate, sparer_pauschbetrag)` |

Interne Helfer der Engine (nicht exportiert) folgen dem Namensschema: in R mit Punkt, in Python und Julia mit `_`: `apply_spread`, `calculate_buy_signal`, `calculate_fifo_price`, `calculate_fifo_vorabpauschale`, `calculate_flat_rate`, `calculate_fund_fees`, `calculate_paragraph_20_tax`, `calculate_private_sale_tax`, `calculate_sell_count`, `calculate_sell_signal`, `calculate_split_flags`, `calculate_vorabpauschale_tax`, `forward_asset_split`, `handle_year_change`, `perform_asset_split`, `perform_gain_harvest`, `perform_trade_buy`, `perform_trade_sell`, `reverse_asset_split`, `update_fifo_front`.

### Aufrufer von `simulation()`, Argumentordnung (0.9.0)

- **Fondsmodus mit eigenen Steuern** (Korrektur der Bausteine; seit 0.10.0 samt Fondsmodus entfernt, siehe oben): `simulation(funds = funds_costs(...), tax = tax_profile(...))` ist wieder erlaubt; der Fondsmodus steht für einen eigenen Wrapper (etwa ein Zertifikat) mit eigenen Kosten und eigener Steuer. Aus `tax_profile()` wirken dort wie früher mit `tax_mode = "funds"` der Satz `rate` bzw. die Kirchensteuer `church_tax` (Satz nach § 32d Abs. 1 EStG) für die Steuer auf den Gesamtgewinn bei Liquidation; `harvest` und `income_tariff()` wirken nicht (Warnung), die übrigen Angaben still nicht. Ohne `tax` gilt wie bisher 26,375 %. Referenzfall `ch12` rechnet wieder wie in 0.8.0.
- **`sim_args` mit Bausteinen** in `bootstrap_study()`, `param_search()`, `param_bootstrap()`, `sensitivity_grid()`, `sensitivity_leverage()`, `sensitivity_rebalancing()`, `planning_lumpsum_vs_dca()` und den Zusatzargumenten von `tactical_simulation()`: Argumente von `simulation()`, z. B. `sim_args = list(start_value = 1000, tax = tax_profile(), dca = dca_plan(100, 1))`. Die Aufrufer gehen über `simulation()`. Alte flache Namen sind ein Fehler, der den Baustein nennt: `sensitivity_grid: dca_value gibt es nicht mehr; bitte dca = dca_plan(value = …) (Pfad "dca.value").`; unbekannte Namen ebenso (`unbekanntes Argument … für simulation()`).
- **Pfade zu Bausteinparametern** in Rastern (`sensitivity_grid(grid = )`), Suchräumen (`param_space()` ohne `builder`), den `args` einer Spezifikation und in `sim_args`: `"dca.value"`, `"rebalance.thresh"`, `"tax.rate"`, `"tax.church_tax"`, für Teilbausteine `"tax.income.marginal_rate"`, `"tax.harvest.day"`. Ein Pfad baut den Baustein für jeden Lauf neu, Grundwerte aus dem Baustein in `sim_args` (ohne ihn die Standardwerte des Konstruktors). Ergebnisspalten heißen wie der Pfad (bisher wie das flache Argument, z. B. `balance_unit` → `rebalance.unit`). Unbekannte Pfade nennen die möglichen Bausteine und Parameter. `sensitivity_rebalancing()` setzt Frequenz, Versatz und Band über diese Pfade, die übrigen Angaben eines `rebalance_plan()` aus `sim_args` bleiben erhalten.
- **`withdrawal_simulation(tax = tax_profile())`** statt `tax_mode`, `tax_rate`, `sparer_pauschbetrag`: ausgewertet werden `rate` und `sparer_pauschbetrag`; was die Entnahmephase nicht abbildet (`church_tax`, `private_sale_threshold`, `base_rate`, `guenstigerpruefung`, `income`, `harvest`), ist ein Fehler. `partial_exemption`, `vorabpauschale`, `cost_basis`, `loss_carryforward`, `sale_cost` und der Basiszins `base_rate` (auch als Matrix) bleiben eigene Argumente; das Ergebniselement `tax_mode` bleibt (`"person"`/`"none"`).
- **`seed`, `cores`, `progress` am Ende** (Reihenfolge `…, max_tries, chunk_size, seed, cores, progress`): `bootstrap()`, `bootstrap_study()`, `param_search()` (`keep_returns` vor `seed`, `cores`), `sensitivity_grid()` (`keep_results` vor `cores`), `sharpe_test()` (`ppy` vor `seed`).
- **`portfolio_rolling(data, …)`** statt `x` (das erste Argument ist nur eine Tabelle mit Datumsspalte).

### Bausteine für `simulation()` (0.9.0)

`simulation()` nimmt die Einstellungen jetzt als Bausteine:

`simulation(data, strategy, start_value = 10000, costs = sim_costs(), dca = NULL, rebalance = NULL, splits = NULL, tax = NULL, risk_free = 0, fractions = TRUE, liquidate = FALSE, details = FALSE)`

`NULL` heißt aus. Die flachen Argumente bis 0.8.0 gibt es nicht mehr (keine Aliasse); die Engine rechnet unverändert, alle Referenzfälle sind nach der Übersetzung bitgleich (Nachweis mit `golden/tools/blocks_from_flat.py`). Jeder Baustein prüft seine Argumente selbst und hat eine Druckausgabe.

| bisher (flach) | jetzt |
|---|---|
| `order_fee`, `dca_fee` | `costs = sim_costs(order_fee, dca_fee)` |
| `dca_mode = TRUE`, `dca_value`, `dca_span`, `dca_days`, `dca_unit`, `dca_anchor`, `dca_start`, `dca_skip`, `balance_dca` | `dca = dca_plan(value, span, days, unit, anchor, start, skip, fill_deficits)` |
| `balance_mode = TRUE`, `balance_span`, `balance_days`, `balance_unit`, `balance_anchor`, `balance_start`, `balance_skip`, `balance_thresh`, `balance_thresh_type`, `event_col`, `event_mode`, `event_weight` | `rebalance = rebalance_plan(span, days, unit, anchor, start, skip, thresh, thresh_type, event_col, event_mode, event_weight)` |
| nur Ereignisse (`balance_mode = FALSE` mit `event_col`, `event_mode = "replace"`) | `rebalance_plan(event_col = , event_mode = "replace", skip = TRUE)` |
| `split_mode = TRUE`, `split_thresh` | `splits = split_rule(thresh)` |
| `tax_mode = "person"`, `tax_rate`, `church_tax`, `sparer_pauschbetrag`, `use_sparer_pauschbetrag = FALSE`, `private_sale_threshold`, `base_rate`, `base_rate_flex` mit `base_rate_data`, `use_guenstigerpruefung` | `tax = tax_profile(rate, church_tax, sparer_pauschbetrag, private_sale_threshold, base_rate, guenstigerpruefung, income, harvest)`; `sparer_pauschbetrag = 0` heißt ohne Pauschbetrag, `base_rate` ist eine Zahl oder ein Spaltenname |
| `marginal_tax_rate`, `include_soli_on_income_tax`, `soli_rate_income_tax` | `income = income_rate(marginal_rate, soli_rate)` (`soli_rate = 0` heißt ohne Soli) |
| `taxable_income`, `tax_tariff` | `income = income_tariff(taxable_income, tariff)` |
| `harvest_mode = TRUE`, `harvest_day`, `harvest_loss_pot` | `harvest = harvest_rule(day, loss_pot)` |
| `tax_mode = "funds"`, `funds_fee`, `bonus_fee` | `funds = funds_costs(fee, performance_fee)`, seit 0.10.0 entfernt (siehe oben) |
| `spread` (ohne Wirkung, nur Warnung) | entfällt; der Spread gilt je Asset (`asset_config(spread = )`) |

Neue Regeln: `tax_profile()` mit `rate` und `church_tax` > 0 ist ein Fehler (mit Kirchensteuer gilt der Satz nach § 32d Abs. 1 EStG); `income` nimmt entweder `income_rate()` oder `income_tariff()`. Freibetrag-Ausschöpfung ohne persönliche Besteuerung lässt sich nicht mehr angeben (bisher wirkungslos); die Warnungen zu wirkungslosen flachen Argumenten entfallen. Fehlermeldungen der Prüfungen nennen den Baustein (z. B. `dca_plan: 'value' muss …`, `tax_profile: church_tax …`). Mit `sparer_pauschbetrag = 0` steht in `tax_report$sparer_pauschbetrag_annual` 0 (bisher der angegebene Betrag neben `use_sparer_pauschbetrag = FALSE`).

Weitere Änderungen: `plot(<SimLevWeights>, main = "Zielgewichte")` hat den Titel als Argument (R wie die Ports).


### Neue Funktionen

* Szenarien: `entropy_pooling()` mit `view_mean()`, `view_prob()`,
  `view_vol()`; `copula_scenarios()` (t- oder Gauß-Copula, bedingter
  Stress); `scenario_risk()`; `crisis_replay()`.
* Optimierung: Verfahren `"min_cdar"` in `portfolio_optimize()`;
  Kovarianzschätzer `"ewma"`, `"denoise"`, `"gerber"`; `cpcv_portfolio()`
  (kombinatorische Kreuzvalidierung mit Purge und Embargo).
* Überanpassung: `sharpe_haircut()` (Harvey & Liu 2015).
* Planung: `set_expected_return()`, `pooled_bootstrap()` (Länder-Bootstrap),
  `horizon_model()` (Laufzeit nur nach Nutzervorgaben),
  `withdrawal_simulation(horizon = )`, `portfolio_returns()`,
  `goal_optimize()` (dynamische Programmierung).
* Prüfungen: `signal_analysis()`, `sharpe_test()`, `reality_check()`
  (White, Hansen SPA), `min_track_record()`, `regime_hmm()`,
  `regime_states()`, `return_heatmap()`; `deep_analysis(inflation = )`.
* Taktik: `conditional_volatility()` (bedingte Volatilitätssteuerung nach
  Bongaerts, Kang & van Dijk 2020).
* Steuern: `read_tax_tariff()` liest den Einkommensteuertarif (§ 32a EStG)
  und den Solidaritätszuschlag aus einer austauschbaren Datei (siehe
  „Einkommensteuertarif …“ unten).

### Engine: neue Optionen (`simulation()`, alle standardmäßig aus)

* `order_fee`, `dca_fee`: Ordergebühren fest, prozentual, mit Mindest- und
  Höchstbetrag; eigene Gebühr für Sparplankäufe. Gebühren erhöhen die
  Anschaffungskosten bzw. mindern den Veräußerungserlös.
* `church_tax`: Kirchensteuer; Abgeltungsteuersatz nach § 32d Abs. 1 EStG.
* `harvest_mode`, `harvest_day`, `harvest_loss_pot`: Gewinne einmal im Jahr
  bis zum freien Sparer-Pauschbetrag (und Verlusttopf) realisieren und
  sofort wieder anlegen.
* Ergebnis enthält `fees_paid` und `harvest_days`.
* `taxable_income`, `tax_tariff`: § 23-Steuer und Günstigerprüfung nach dem
  Einkommensteuertarif (siehe unten).

### Geschwindigkeit

Rechenintensive Teile laufen jetzt in C++ (`src/research_core.cpp`); einige
R-Schleifen sind vektorisiert. Gemessen auf 30 Jahren synthetischer
Tagesdaten, 0.5.0 (Vorfassung vor den Korrekturen) gegen die aktuelle Fassung:

| Funktion | 0.5.0 (Vorfassung vor den Korrekturen) | aktuell |
|---|---|---|
| `cpcv_portfolio()` (3 Verfahren, 15 Aufteilungen) | 39,2 s | 0,11 s |
| `tail_regression()` (5 Quantile, B = 100) | 14,9 s | 1,2 s |
| `portfolio_optimize(method = "max_sharpe")` | 2,56 s | 0,01 s |
| `portfolio_optimize(method = "max_diversification")` | 2,00 s | 0,01 s |
| `portfolio_optimize(method = "min_cvar")` | 2,91 s | 0,12 s |
| `portfolio_optimize(method = "min_cdar")` | 3,22 s | 0,09 s |
| `momentum_score()` | 2,40 s | 0,25 s |
| `dcc_fit()` | 1,66 s | 0,01 s |
| `regime_hmm()` | 1,40 s | 0,23 s |

Der Code des Tutorials in der Form von 0.5.0 (Vorfassung vor den Korrekturen) lief in 55 statt 115 Sekunden
(Wanduhrzeit einschließlich der Simulations- und Bootstrap-Läufe).

* Optimierer: exakte Projektion auf den Simplex mit Grenzen (Knickpunkt-
  Verfahren statt Bisektion) sowie FISTA, minimaler CVaR und minimaler CDaR
  vollständig in C++.
* Quantilsregression (`quantile_reg()`, `tail_regression()`) in C++.
* Kendalls Tau mit O(n log n) (Knight 1966) für `fit_copula()`,
  `dependence_analysis()`, `validate_dependence()` und
  `copula_scenarios()`; Ergebnis gleich `stats::cor(method = "kendall")`.
* Vorwärts-Rückwärts-Schritt des Hidden-Markov-Modells und GARCH(1,1)-Filter
  (DCC, Bootstrap-Verfahren mit GARCH) in C++.
* `momentum_score()`, Drawdown-Episoden in `deep_analysis()` und
  `pooled_bootstrap()` vektorisiert.

### Genauigkeit

* `quantile_reg()` liefert die exakte Lösung des linearen Programms: Die
  MM-Näherung wird auf eine Ecke poliert, bei Bedarf mit Austauschschritten
  verbessert, und die Optimalität wird über die Subgradientenbedingung
  (Zulässigkeits-LP) nachgewiesen. Gegen `quantreg::rq` (Verfahren "br")
  stimmten in 610 Zufallsfällen alle Zielwerte überein (relative Abweichung
  höchstens 10⁻¹⁴); vorher war die MM-Näherung in rund 3 % der Fälle nicht
  optimal.
* Rollierende Varianzen und Kovarianzen (`target_volatility()`,
  `conditional_volatility()`, `signal_volatility()`, rollierende
  Korrelation in `dependence_analysis()`) werden in zwei Durchgängen
  berechnet statt als E[x²] − E[x]². Für eine Reihe mit Mittel 10⁻⁴ und
  Streuung 10⁻⁷ sinkt der relative Fehler von 6·10⁻¹⁰ auf 8·10⁻¹⁶.
* Rollierende Mittelwerte (Signale) mit kompensierter Summe; ein fehlender
  Wert macht nur die Fenster ungültig, die ihn enthalten, statt alle
  folgenden.
* `expm1()` statt `exp(x) - 1` in `backcast_fit()`, der Kennzahl
  `"geometric"` von `pbo()` und `walk_forward()` sowie in
  `set_expected_return()`.
* Die Auslagerung nach C++ selbst ändert Ergebnisse um höchstens 5·10⁻¹⁰
  (Optimierer, Drawdowns, DCC: höchstens 3·10⁻¹²). Größere Unterschiede
  gehen auf die Fehlerkorrekturen unten zurück.

### Fehlerkorrekturen aus dem Stresstest (Red Team / Blue Team)

Vier Prüfteams haben alle exportierten Funktionen mit Randfällen und
feindlichen Eingaben angegriffen; die Befunde wurden korrigiert, mit je
einem Test abgesichert (`tests/testthat/test-blue-*.R`) und in einer zweiten
Runde von unabhängigen Prüfern nachgeprüft.

**Engine `simulation()`** – betroffen waren in dieser ersten Runde 34 der
105 Golden-Master-Fälle; sie wurden neu erzeugt. Eine unabhängige
Nachrechnung von 18 dieser Fälle bestätigt die neuen Werte; 27 typische
gültige Konfigurationen (Kaufen und Halten, Sparplan, Rebalancing, Steuern,
Gebühren, Signale) waren nach dieser Runde bitgleich zu 0.5.0 (Vorfassung vor den Korrekturen). Die
Änderungen im nächsten Abschnitt betreffen viele weitere Fälle.

* Fondsmodus (`tax_mode = "funds"`): Die Fondskosten wurden bei voll
  investiertem Depot nie belastet; ein Rumpfjahr trug die volle
  Jahresgebühr; die Steuer bei Liquidation fehlte, wenn der letzte Tag ein
  31.12. war; Sparplan-Einzahlungen wurden als Gewinn versteuert und trugen
  Performancegebühr. Fehlendes Bargeld für Kosten wird jetzt per
  Teilverkauf beschafft.
* Splits mit `fractions = FALSE` schrieben Bruchstücke doppelt gut; ein
  Split im laufenden Jahr setzte die Vorabpauschale auf 0.
* Später startende Assets (`asset_start`) verschoben die Zielgewichte
  dauerhaft. (Die zunächst eingeführte Warnung „kein Erstkauf“ ohne
  `balance_mode` ist durch die Aktivierungsumschichtung ersetzt, siehe
  „Steuerrecht, Fondskosten und Kennzahlen“.)
* Zwei Sparplantermine am selben Handelstag zählten nur einmal; mit
  `dca_anchor = "end"` wanderten nicht existierende Tage (29.–31.) in den
  Vormonat statt wie dokumentiert zu entfallen.
* Ordergebühren: `dca_fee` galt auch für Rebalancing-Trades am Sparplantag
  und für die Anlage des Startkapitals am ersten Tag; der Zwangsverkauf zur
  Vorabpauschale deckte die Gebühr nicht.
* Daten: unsortierte Daten werden sortiert (vorher falscher Zeitraum),
  doppelte Daten sind ein Fehler, fehlende Kurse werden per LOCF gefüllt
  (vorher Depotwert 0), Kurse ≤ 0 sind ein Fehler, führende fehlende Kurse
  wirken wie `asset_start`. Das Attribut `filled` aus `align_series()` wird
  beachtet (vorher Handel an aufgefüllten Wochenendtagen).
* Klare Fehlermeldungen bzw. Warnungen statt kryptischer Abbrüche (Datum als
  Text, tibble, fehlende Spalten, Prozent statt Anteil bei `tax_rate`,
  `asset_bonus`, `church_tax`, unbekannte Felder in `order_fee`, ungeeignete
  `split_thresh`, `spread` ohne Wirkung u. a.).
* Dashboard (`plot()`): Sharpe, Volatilität, rollierende und monatliche
  Renditen stimmen jetzt mit `x$statistics` überein (zuflussbereinigt).
* Neu erzeugte Golden-Fälle nach Ursache:

  | Ursache | Fälle |
  |---|---|
  | Fondsmodus (Kosten, Rumpfjahr, Steuer bei Liquidation, Einzahlungen) | f07, f08, r035, r052, r086, r171, r222, r358, r443, x16 |
  | Fondsmodus und Split mit ganzen Anteilen | f28, x02 |
  | Fondsmodus und später startende Assets | r018, r460, r477 |
  | Split mit ganzen Anteilen | f11, y0082 |
  | später startende Assets (Zielgewichte) | f14, f32, x17 (vier Fälle „start“), x18, x19, y0731, y0886 |
  | später startende Assets und Sparplan-Anker „end“ | x17 (vier Fälle „end“) |
  | fehlende Kurse (LOCF statt Depotwert 0) | x22 |
  | unsortierte Daten | x23 |
  | doppelte Daten (jetzt Fehler) | x24 |

* `update_asset()` leitet das Steuerregime neu ab; `R/rebal_trigger_cookbook.R`
  lief beim Laden des Pakets und liegt jetzt unter
  `inst/examples/rebal_trigger_cookbook.R`.

**Auswertung und Daten**

* `deep_analysis()`: risikoloser Zins je Kalenderabstand aufgezinst (vorher
  bei Handelstagen nur ~69 % abgezogen), reale Kennzahlen gegen den realen
  Zins, Jahrestabelle über die Kalenderjahre (vorher Werte falschen Jahren
  zugeordnet), rollierendes Beta bei später startendem Benchmark, führende
  fehlende Werte, Sortierung und Duplikate, Attribut `filled`.
* Datumsangaben: POSIXct wird überall im eigenen Zeitzonen-Kalendertag
  gelesen (vorher UTC, ein Tag früher); Text nur als JJJJ-MM-TT bzw.
  JJJJ/MM/TT; Zahlen als Text oder Faktor (z. B. Dezimalkomma) sind ein
  Fehler statt still falsch.
* `align_series()`, `align_macro()` (Vorjahreswert per Datum),
  `splice_series()` (Proxy in echten Lücken), `return_heatmap()`
  (Rumpfjahr), `signal_analysis()` (diskrete Signale), `momentum_score()`
  (Monatsende statt Überlauf, z. B. 31.03. − 1 Monat = 29.02.),
  `tactical_simulation()` (`lag` in echten Handelstagen), `backcast()`,
  `check_series()`, `strategy_from_weights()`.

**Statistik und Optimierung**

* `reality_check()` mit einem Kandidaten (p-Wert war falsch, SPA NA),
  `scenario_risk()` (CVaR nach Rockafellar-Uryasev statt Näherung),
  `walk_forward()` (Überlappungen und Lücken), `copula_scenarios()` (mehrere
  Stress-Anlagen gemeinsam bedingt gezogen), `efficient_frontier()`
  (Grenzen geprüft), `deflated_sharpe()`/`sharpe_haircut()`/`pbo()`
  (Auslöschung bei Spalten ohne Schwankung), `cpcv_portfolio()` (ppy aus
  den Daten, Purge/Embargo bei 0), `regime_hmm()` (loglik passt zu den
  gelieferten Parametern), `risk_contributions()`, `dcc_fit()` (perfekt
  korrelierte Reihen), Kursdaten werden sortiert und auf Kurse ≤ 0 geprüft.
* Unbenannte Grenzvektoren der Länge N werden in `portfolio_optimize()`
  positionsweise angewendet (vorher still ignoriert).

**Bootstrap, Entnahme, Planung**

* Inflation aus einem Preisindex-Niveau (`keep_aux`, `inflation_type =
  "level"`) sprang an Blockgrenzen; jetzt aus den gezogenen Zeilenverhältnissen.
* `goal_optimize()`: Zielwahrscheinlichkeit nicht mehr überschätzt
  (stufentreue Interpolation, Abgleich mit der Simulation).
* `withdrawal_cohorts()` prüft den Monatskalender, `horizon_model()` zieht
  bei einem einzigen Wert korrekt, `income` mit Start nach dem Pfadende
  wirkt nicht mehr, Matrix-Eingaben werden in Dimension geprüft (vorher
  Speicherzugriff außerhalb), `bootstrap_probability()` findet Variablen der
  aufrufenden Umgebung, `summary()` von Studien wertet Drawdown-Quantile mit
  der richtigen Richtung, `plateau()` ebenso.
* Zufallszahlen: Mit `seed` bleibt das Ergebnis reproduzierbar und der
  Zufallszustand der Sitzung unverändert; mit `seed = NULL` läuft der
  Zufallsstrom jetzt weiter (vorher lieferten wiederholte Aufrufe dasselbe).

### Steuerrecht, Fondskosten und Kennzahlen

Die Steuerlogik der Engine wurde gegen den Gesetzestext geprüft und
angepasst; jede Änderung ist mit einer Handrechnung als Test abgesichert
(`tests/testthat/test-tax-law.R`, `test-engine-rest.R`) und von
unabhängigen Prüfern nachgerechnet. Insgesamt sind seit 0.5.0 (Vorfassung vor den Korrekturen)
alle 105 Golden-Master-Fälle neu erzeugt (einschließlich der Runden
unten). Nur bei `f18` und `f19` entsprechen alle Zahlenfelder noch denen
von 0.5.0 (Vorfassung vor den Korrekturen); geprüft mit der Python-Fassung.

**Besteuerung**

* Vorabpauschale (§ 18 InvStG): Basisertrag und Deckel (Wertzuwachs im
  Kalenderjahr) beziehen sich für jedes Lot auf den Kurs zu Jahresbeginn,
  auch bei Kauf im laufenden Jahr; die Zwölftelung (je voller Monat vor dem
  Erwerbsmonat) wird nach dem Deckel angewendet. Ein zeitvariabler
  Basiszins (`base_rate_flex`) wird vom ersten Handelstag des Jahres
  genommen (vorher 31.12.); fehlende Basiszins-Werte gelten in beiden
  Datenformen (Kalender- oder Handelstage) als 0.
* Die Vorabpauschale gilt am ersten Handelstag des Folgejahres als
  zugeflossen und wird dort mit den Töpfen (Sparer-Pauschbetrag,
  Verlusttopf) des Folgejahres abgerechnet, vor den Trades des Tages; hat
  das Folgejahr keinen Handelstag, am 1.1., endet die Simulation vorher, am
  letzten Tag.
* Verluste nach Nutzung des Sparer-Pauschbetrags: zuerst Erstattung bereits
  gezahlter Steuer, dann Freigabe des Pauschbetrags, der Rest geht in den
  Verlusttopf. Eine Erstattung nach Nutzung eines Verlustvortrags wurde
  falsch berechnet. Die Erstattung aus dem letzten Jahresabschluss fehlte im
  Endwert.
* Private Veräußerungsgeschäfte (§ 23 EStG): Die Freigrenze wird vor dem
  Verlustvortrag geprüft, ein Saldo von genau 1000 EUR ist
  steuerpflichtig; die Steuer wurde bisher nur ausgewiesen, jetzt wird sie
  vom Depot bezahlt (am Abrechnungstag der Vorabpauschale, sonst am letzten
  Tag; aus Cash, sonst per Zwangsverkauf). Kauf am 29.02.: Fristende am
  28.02. des Folgejahres (§ 188 Abs. 3 BGB), Verkauf ab 01.03. steuerfrei.
* Kirchensteuer (`church_tax`) wirkt jetzt auch auf die Einkommensteuer
  (§ 23-Steuer, persönlicher Satz der Günstigerprüfung); der
  Sonderausgabenabzug der Kirchensteuer ist auf diesem Weg (mit
  `marginal_tax_rate`) nicht abgebildet, mit `taxable_income` schon (siehe
  unten). Die
  Günstigerprüfung (§ 32d Abs. 6 EStG) vergleicht die Belastung
  einschließlich Zuschlagsteuern (vorher starre Schwelle 25 %, die mit
  Kirchensteuer mehr Steuer ergeben konnte).
* Zwangsverkäufe für Steuerzahlungen runden bei `fractions = FALSE` auf
  ganze Stück auf und verkaufen bei Restfehlbetrag nach; negatives Cash
  wird nicht mehr still auf 0 gesetzt (offener Rest mit Warnung).
* Die Verkaufsmenge beim Umschichten schätzt die Steuer mit freiem
  Sparer-Pauschbetrag, Verlusttopf, § 19-Anrechnung der Vorabpauschale und
  dem Satz der Günstigerprüfung und berücksichtigt das bereits beim Asset
  liegende Cash; vorher wurde zu viel verkauft und am selben Tag
  zurückgekauft (doppelter Spread, ungewollte Gewinnrealisierung).

**Fondsmodus (`tax_mode = "funds"`)**

* `funds_fee` wird linear belastet (`funds_fee` / Tage des Jahres je Tag):
  ein volles Kalenderjahr kostet genau `funds_fee` Prozent.
* Die High-Watermark der Performancegebühr wird nach Abzug der Gebühren
  fortgeschrieben.
* Der Teilverkauf zur Deckung der Fondskosten trägt keine Ordergebühr und
  keinen Spread.

**Später startende Assets**

* Am Starttag eines Assets (`asset_start` oder erster Kurs) wird auch ohne
  `balance_mode` auf die Zielgewichte umgeschichtet, damit das Asset Mittel
  erhält (vorher kein Erstkauf). `asset_start` nach dem letzten Datentag ist
  ein Fehler (vorher still Tag 1).

**Kennzahlen mit Sparplan**

* `cagr` ist mit Einzahlungen die geldgewichtete Rendite (interner
  Zinsfuß/XIRR aus Startwert, datierten Einzahlungen und Endwert,
  Kalendertage / 365,25); vorher war es die Wachstumsrate des Depotwerts
  einschließlich Einzahlungen (z. B. 82 % bei 4 % TTWROR). Bei
  Beinahe-Totalverlust wird die Nullstelle gefunden.
* Drawdowns werden mit Einzahlungen auf dem zeitgewichteten Wertindex
  `twr_index` gemessen; Calmar, Serenity und Martin verwenden dann die
  TTWROR. An Tagen mit Einzahlung wird zum Zeitpunkt der Zahlung bewertet
  (Vortagesbestand zum Schlusskurs vor der Zahlung): ohne Kosten folgt der
  Index exakt dem Kurs, Kaufkosten der Einzahlung belasten das Kapital nach
  der Zahlung (vorher z. B. −23 % Tagesrendite bei 1 EUR Vorbestand).
* Neue Ergebniselemente `twr_index`, `invested` (Startwert plus
  Einzahlungen, brutto vor Kaufkosten) und `external_flows`. `print()`,
  `summary()` und Dashboard beschriften die CAGR mit
  Sparplan als geldgewichtet, den Drawdown als zeitgewichtet; ebenso die
  Ausgaben von `bootstrap_study()`, `sensitivity_grid()`,
  `rebalancing_sensitivity()`, `leverage_sensitivity()` und
  `param_search()`.
* Negativer Endwert (nicht gedeckte Steuerschuld): `cagr` und `ttwror` sind
  NA mit Warnung statt NaN, Drawdowns höchstens 100 %.
* `result_index()`, `deep_analysis()` (`mwrr` mit derselben XIRR-Rechnung
  wie die Engine) und `withdrawal_simulation(start_value = <Ergebnis>)`
  folgen diesen Konventionen; hält das Ansparergebnis nur noch Cash (z. B.
  `liquidate = TRUE`), gilt `cost_basis = 100` (vorher doppelte
  Besteuerung in der Entnahmephase).
* `dca_value` und `dca_span` werden geprüft (klare Meldung statt
  R-interner Fehler).

**Entnahme und Bootstrap**

* `withdrawal_rule()`: Das Argument `horizon` ist entfernt. Es hatte keine
  Wirkung; die Restjahre der Regeln ergeben sich aus der Zahl der Planjahre
  von `withdrawal_simulation()`.
* `bootstrap_config()`: neues Argument `aux_type` kennzeichnet je
  Zusatzreihe, ob sie ein Niveau (`"level"`, z. B. Preisindex; wird über
  die gezogenen Zeilenverhältnisse fortgeschrieben) oder eine Rate
  (`"rate"`, Werte der gezogenen Zeilen unverändert) ist. Ohne Angabe
  verhalten sich Konfigurationen wie bisher (Präzisierung siehe unten).

### Einkommensteuertarif, nicht definierte Kennzahlen, Anschaffungskosten

**Einkommensteuertarif (`taxable_income`, `tax_tariff`)**

* Der Einkommensteuertarif nach § 32a Abs. 1 EStG (Fassung ab VZ 2026,
  Grundtarif, Einzelveranlagung, kein Splitting) und der
  Solidaritätszuschlag nach §§ 3, 4 SolZG (Freigrenze 20 350 EUR,
  Milderungszone 11,9 %) stehen in der austauschbaren Datei
  `inst/extdata/steuertarif.csv`. Die neue Funktion `read_tax_tariff()`
  liest und prüft sie (Komma als Trennzeichen, Pflichtspalten, aufsteigende
  Zonen, Grenzsteuersatz jeder Zone zwischen 0 und 1, T(x) ≤ x; Sprung an
  einer Zonengrenze über 1 EUR: Warnung). Ein künftiger Tarif wird durch
  eine eigene Datei übernommen (`tax_tariff = "<Datei>"`).
* Neues Argument `taxable_income` von `simulation()`: zu versteuerndes
  Einkommen ohne die Kapitalerträge und § 23-Gewinne der Simulation, in EUR
  je Kalenderjahr (Zahl für alle Jahre, nach Jahren benannter Vektor oder
  `data.frame(year, taxable_income)`; ein fehlendes Simulationsjahr ist ein
  Fehler). Wirkt nur mit `tax_mode = "person"`. Dann gilt:
  * § 23-Steuer exakt nach Tarif als ESt-, Soli- und Kirchensteuer-Zuwachs
    auf das vorgegebene zvE.
  * Günstigerprüfung (§ 32d Abs. 6 Satz 1 EStG): unterjährig wird wie bei
    einer Bank die Abgeltungsteuer einbehalten; im Jahresabschluss wird die
    Gesamtbelastung mit und ohne tarifliche Besteuerung der per Saldo
    besteuerten Kapitalerträge (einschließlich Zuschlagsteuern) verglichen
    und die Differenz im Folgejahr erstattet bzw. nachgezahlt.
  * Kirchensteuer als Sonderausgabe nach dem Zahlungsjahr-Prinzip (§ 11,
    § 10 Abs. 1 Nr. 4, § 10 Abs. 4b Satz 2 und 3 EStG, siehe den
    nächsten Abschnitt).
  * `marginal_tax_rate`, `include_soli_on_income_tax` und
    `soli_rate_income_tax` wirken auf diesem Weg nicht (Warnung, wenn
    angegeben). Neues Element `tax_report$tariff_years` mit einer Zeile je
    Jahr.
  * Vereinfachungen (siehe `?simulation`, Abschnitt
    „Einkommensteuertarif“): ein Tarif für alle Simulationsjahre,
    Kirchensteuer ungerundet und ohne Kinderfreibeträge (§ 51a EStG),
    keine Vorauszahlungen, kein Verlustrücktrag.
* Ohne `taxable_income` rechnet die Engine unverändert (Weg über
  `marginal_tax_rate`). Python 0.5.0 und Julia 0.5.0 rechnen beides
  bitgleich nach.

**Nicht definierte Kennzahlen**

* Neues Ergebniselement `undefined_metrics` (`metric`, `reason`, `detail`):
  eine Zeile je Kennzahl, die `NA` ist, mit Ursache (z. B.
  `negative_end_value`, `too_short`, `zero_volatility`). `print()` und
  `summary()` zeigen „nicht definiert (Ursache)“ statt `NA`. Der Endwert
  bleibt unverändert (auch negativ). Bei einem Einzeltag sind `cagr`,
  `ttwror`, `buys` und `sells` `NA` (mit Warnung).
* Neues Element `tax_report$open_tax_debt`: am Ende offene, nicht gedeckte
  Steuerschuld in EUR (sonst 0).
* Ein Fließkommarest unter 1e-9 EUR der gezahlten Steuern nach vollständiger
  Erstattung im Jahresabschluss wird 0.
* `summary()` liefert `total_return_twr` (zeitgewichtete Gesamtrendite),
  `return_on_invested` ((Endwert − Eingezahlt) / Eingezahlt) und
  `total_return` als Alias für `total_return_twr`; mit Einzahlungen zeigt
  die Ausgabe beide Werte.
* Warnung, wenn `funds_fee` oder `bonus_fee` ohne `tax_mode = "funds"`
  angegeben werden (vorher still ohne Wirkung).

**Anschaffungskosten in der Entnahmephase**

* Neues Element `open_lots` (nur `tax_mode = "person"`): die am letzten Tag
  gehaltenen Lots je Asset (Kaufdatum, Stück, Anschaffungskurs,
  anzurechnende Vorabpauschale) mit Steuerregime, Teilfreistellung und Cash.
* `withdrawal_simulation(start_value = <Ergebnis>)` verwendet die offenen
  Lots (FIFO und Übernahme weiterer Werte siehe nächsten Abschnitt). Ohne
  `open_lots` gilt die bisherige Näherung, bei `tax_mode = "person"` jetzt
  mit Warnung. Ein Startvermögen ≤ 0 (auch ein Endwert ≤ 0 des
  Ergebnisses) ist ein Fehler.

**Zusatzreihen (`aux_type`)**

* `aux_type = "rate"` bedeutet immer Prozent pro Jahr (2 = 2 % p. a.) und
  gilt bei ausdrücklicher Angabe einheitlich in `keep_aux`,
  `withdrawal_paths()`, `withdrawal_simulation()` und `withdrawal_cohorts()`;
  `bootstrap_data()` setzt dafür das Attribut `aux_type`. Neues Argument
  `inflation_type` von `withdrawal_cohorts()` (`"level"`, `"rate_pa"`).
  Widersprechende Angaben sind ein Fehler. Ohne Angabe in `aux_type` bleibt
  das bisherige Verhalten (als Inflation die Niveau-Variante).

**Golden-Master-Fälle dieser Runde**

* Neu erzeugt: `f18`, `f19`, `f31`, `x06`, `x07`, `x08`, `x22`, `x23` (nur
  die Druckausgabe „nicht definiert“ statt NA) sowie `r324` und
  `x03_30y_details` (gezahlte Steuern 2,27e-13 bzw. 2,84e-14 EUR → 0;
  Druckausgabe ohne leeren Steuerblock). Die neuen Felder `open_tax_debt`
  und `tariff_years` gehören bewusst nicht zum Golden-Format.

### Kirchensteuer nach dem Zahlungsjahr, FIFO in der Entnahmephase

**Kirchensteuer als Sonderausgabe (Tarifweg mit `taxable_income`)**

* Die Kirchensteuer ist Sonderausgabe im Jahr ihrer Zahlung (§ 11, § 10
  Abs. 1 Nr. 4 EStG). Je Jahr gibt es einen saldierten
  Kirchensteuer-Bescheid; Nachzahlung oder Erstattung daraus wird am
  Abrechnungstag im Folgejahr gebucht. Erstattungen werden mit den im
  Erstattungsjahr gezahlten Kirchensteuern verrechnet, ein Überhang wird
  dem Einkommen hinzugerechnet (§ 10 Abs. 4b Satz 2 und 3 EStG).
* Ist die Günstigerprüfung günstiger, mindert die im Jahr auf die
  Kapitalerträge einbehaltene Kirchensteuer das zvE des Zuflussjahres. Die
  Kirchensteuer als Zuschlag zur Kapitalertragsteuer ist sonst nicht
  abziehbar (§ 10 Abs. 1 Nr. 4, 2. Halbsatz); dass der Abzug bei
  tariflicher Besteuerung erhalten bleibt, folgt der Darstellung der
  Rechtslage in der Fachliteratur (Haufe), nicht einem Urteil.
* Die Kirchensteuer auf die § 23-Einkommensteuer wirkt erst im
  Zahlungsjahr (Folgejahr). Das Jahr nach dem letzten Simulationsjahr wird
  nicht veranlagt (Ausnahme: nachlaufende Vorabpauschale).
* `tax_report$tariff_years`: neue Spalten `church_tax_paid_deductible`,
  `church_tax_refunded`, `church_tax_net_deduction`, `deduction_effect`,
  `church_tax_withheld_k`, `burden_without_gp`, `burden_with_gp` und
  `settlement`; `church_tax_deduction` und
  `church_tax_deductible_next_year` sind durch `church_tax_net_deduction`
  bzw. `church_tax_settlement_next_year` ersetzt; `refund` enthält die
  saldierte Erstattung des Jahres.
* Neues Element `tax_report$next_year` (nur `tax_mode = "person"`): der
  Steuerzustand des Jahres nach dem letzten Datentag (verbrauchter
  Sparer-Pauschbetrag, Verlusttöpfe; mit `taxable_income` der letzte
  Kirchensteuer-Bescheid) für eine Fortsetzung.

**Entnahmephase nach einer Ansparphase
(`withdrawal_simulation(start_value = <Ergebnis>)`)**

* Mit `open_lots` und `tax_mode = "person"` übernimmt die Entnahmephase
  die einzelnen Lots und verkauft je Asset die ältesten zuerst (FIFO, mit
  Anrechnung der Vorabpauschale wie in der Engine); ohne Lots bzw. mit
  ausdrücklichem `cost_basis` wie bisher mit Durchschnittskosten.
* Nicht ausdrücklich angegebene Werte werden aus dem Ergebnis übernommen:
  `asset_bonus`, `loss_carryforward` (allgemeiner Verlusttopf aus
  `next_year`), `sale_cost` (halber Spread), der im ersten Planjahr schon
  verbrauchte Sparer-Pauschbetrag und `vorabpauschale = FALSE`, wenn keine
  Fonds gehalten werden. Ein Hinweis nennt die übernommenen Werte; das
  Ergebnis führt sie unter `adopted`. Ausdrückliche Angaben haben Vorrang.
* Warnungen bei Ordergebühren der Ansparphase, uneinheitlicher
  Teilfreistellung oder uneinheitlichem Spread und bei § 23-Assets. Als
  gehalten gilt ein Asset mit Endwert > 1e-12 × Depotwert. Grenzen
  (u. a. keine unterjährige Verlusterstattung, fester Satz `tax_rate`
  ohne Kirchensteuer und Tarif) stehen in `?withdrawal_simulation`.
* `open_lots` enthält je Asset zusätzlich `asset_spread` und `order_fee`.

**Druckausgabe**

* `print()` richtet die Zeile „Martin Ratio“ wie die übrigen Kennzahlen
  aus. Deshalb sind 101 Golden-Master-Fälle neu erzeugt (alle Zahlenfelder
  unverändert); unverändert in dieser Runde sind `x21_err_missing_col`,
  `x24_dup_dates`, `y0722` und `y0871`.

### Korrekturen in Engine, Entnahme, Statistik und Grafik; deutsche Ausgaben

**Engine `simulation()`**

* Vorabpauschale mit dem ersten Kurs des Jahres; Aufteilung der
  Vorabpauschale unabhängig von der Reihenfolge der Lots.
* Rebalancing zum Tageskurs; keine Doppelorders bei der Aktivierung
  später startender Assets und am ersten Tag mit `balance_mode`
  (vorher kaufte der Handelsblock und das Rebalancing schichtete
  danach Reste um).
* Sortino Ratio: Downside-Abweichung über alle Beobachtungen,
  `sqrt(mean(pmin(Überschussrendite, 0)^2))` (Sortino/Price, wie
  `deep_analysis()`); vorher nur über die negativen Tage.
* Ein Signal-Asset mit offener Position investiert neues Geld.
* Liquidationstag ohne weiteren Handel, Simulationsende am 31.12.,
  Splits ohne Bestand, wachsende Lot-Liste.
* Prüfung von Listen-Strategien und der Steuerargumente mit klaren
  Warnungen. Warnschwellen für Anteil statt Prozent so, dass
  realistische kleine Prozentwerte nicht warnen: `base_rate` und
  `risk_free` unter 0,05, `balance_thresh` unter 0,2, `marginal_tax_rate`
  unter 1.
* `summary()` druckt über eine eigene print-Methode
  (`print.summary.SimLevResult`); Hilfeseite `asset_config`.

**Entnahme und Planung**

* `withdrawal_simulation()`: Vorabpauschale der Entnahmephase im Folgejahr;
  am Pfadende wie `simulation()` (Steuer mit den Töpfen des
  Folgejahres, Zwangsverkauf im ablaufenden Jahr); bei einem
  Horizont H auf längeren Pfaden Endvermögen und Steuern wie auf Pfaden mit
  H Jahren; planmäßig vollständige Entnahme der Verzehrregeln
  (`one_over_n`, `abw`, `hebeler`, `vpw`) gilt auch mit Steuern nicht als
  Fehlschlag.
* `lumpsum_vs_dca()` exakt bei konstanten Stückzahlen;
  `goal_optimize()` meldet die simulierte Erfolgsquote;
  Monatsarithmetik auf das Monatsende begrenzt; weitere Prüfungen in
  `withdrawal_max_rate()`, `withdrawal_simulation()`, `withdrawal_rule()`
  u. a..

**Statistik und Grafik**

* `regime_hmm()` schneller und bitgleich; Prüfungen in
  `portfolio_optimize()`, `upper = Inf` bedeutet keine Obergrenze
  (vorher Warnung und Abbruch); gewichtete Quantile nach Typ 7;
  Dokumentation von `seed`.
* `walk_forward()`: Fenster vom Startdatum aus lückenlos und ohne
  Überlappung.
* `bootstrap_study()` meldet Fehler und Warnungen der Einzelläufe.
* `plot()`: `panels` und `colors`; R-Farbnamen werden akzeptiert,
  Farbwerte geprüft, Transparenz über `adjustcolor()`; Layout,
  Achsen, Ränder und Farblogik überarbeitet (u. a. `style = "custom"` mit 3,
  5 oder 7 Panels ohne Warnung).

**Deutsche Ausgaben**

* Alle Meldungen und Ausgaben sind deutsch, z. B. `print(result)`: „SimLev
  Simulationsergebnisse“, „Wertentwicklung“, „Endwert“, „Risiko“;
  `summary()`: „SimLev Zusammenfassung“; das Dashboard ebenso.

**Golden-Master-Fälle**

* Korrekturen oben: 94 Fälle neu erzeugt (Sortino in allen, Rebalancing, Signale,
  Aktivierung, VP-Aufteilung, Splits, Jahresanfangskurs).
* Nachprüfung und Übersetzung: 101 Fälle neu erzeugt (deutsche
  Druckausgabe); davon 19 mit geänderten Zahlen durch die Korrektur der Doppelorders am ersten Tag mit `balance_mode` (`f06`, `f10`,
  `f11`, `f12`, `f27`, `f33`, `r018`, `r137`, `r290`, `r341`, `r358`,
  `r375`, `r426`, `r460`, `r477`, `x04`, `x05`, `x10`, `y0731`).

### Strukturumbau der Engine

* `simulation()` ist in interne Phasen aufgeteilt (Dateien `sim_validate.R`,
  `sim_prepare.R`, `sim_actions.R`, `sim_loop.R`, `sim_evaluate.R`):
  Eingabeprüfung, Datenvorbereitung und `sim_mem`, Termine und Flags,
  Zahlungshelfer, Tagesschleife mit Tagesschritten (Aktivierung, Split,
  Sparplan, Handel, Rebalancing, Gewinnrealisierung, Vorabpauschale,
  Fondskosten, Liquidation), Abschluss des letzten Jahres und Auswertung.
  Signatur, Ergebnisse, Warnungen (Text, Reihenfolge, Aufruf), Meldungen,
  Fehler und `details`-Ausgabe sind unverändert; bitgleich nachgewiesen
  gegen den Stand vor dem Umbau (1 182 Konfigurationen mit allen 105
  Golden-Fällen, zusätzlich 5 000 Zufallskonfigurationen, je `identical()`
  des Ergebnisobjekts).
* Toter Code entfernt: `get_tax_regime()`, `calculate_bisection_search()`
  (mit seinen Tests), der Beispielblock in `compute_rebal_trigger.R` und
  ungenutzte lokale Variablen.
* Feldfolge von `sim_mem` (Positionszugriff der C++-Kerne) zentral in
  `.SIM_MEM_LAYOUT` festgelegt und vor dem ersten C++-Aufruf geprüft;
  Reihenfolge und In-place-Semantik in den C++-Dateien kommentiert.
* Korrektur: Mit `details = TRUE` und `taxable_income` brach
  `simulation()` ab („object 'tax_due' not found“), sobald ein § 23-Gewinn
  die Freigrenze erreichte. Die Steuer (ESt + Soli + KiSt des
  § 23-Zuwachses) wird im Tarifweg nun in der Jahresveranlagung
  ausgegeben; die Zahlen waren nicht betroffen.

### Meldungen, Zahlenformat und Dashboard

* Entnahme: Die Vorabpauschale am Pfadende wird mit den Steuertöpfen
  (Verlusttopf, Sparer-Pauschbetrag) nach dem Verkauf des Pfadendes
  berechnet.
* Engine, `details`: Im Tarifweg heißt die Zahlung aus der
  Jahresveranlagung „Veranlagung <Jahr>: Nachzahlung … (davon § 23 …,
  Kirchensteuer-Sonderausgaben …, ggf. Günstigerprüfung …)“ mit der
  Aufteilung auf die Assets, statt „§ 23 EStG: Steuer“ (auch bei Fonds ohne
  § 23-Gewinn). Nur Text, Zahlen unverändert.
* Zahlenformat, Singular/Plural: Beträge in Meldungen ohne
  englisches Tausenderkomma (`%.2f`), „1 Tag“/„n Tage“, „1 Tagesrendite“,
  ohne Wert nur „–“ (statt „– Tage“); ebenso „Kursspalte … fehlt“ und
  „Simulationsjahr“ im Singular.
* Startkapital: `summary()` zeigt „Startkapital“ (Argument
  `start_value`, neues Feld `start_capital` = `invested[1]` minus Einzahlung
  des Starttags) getrennt vom „Depotwert Starttag“ (Feld `start_value`,
  nach Kaufkosten, mit Sparrate des Starttags); das Dashboard verwendet für
  „Startkapital“ dieselbe Definition.
* Dashboard: Das Korrelationspanel zeigt die rollierende
  Korrelation zu `compare`; Panels, die ohne Vergleich bzw. Daten nicht
  gezeichnet werden können, entfallen mit Warnung statt eines leeren Felds.
* Prozent-Konvention: Die Warnung „wird als … % gelesen“ gilt auch
  für `risk_free` als Spaltenname und die Basiszins-Spalte
  (`base_rate_data`): maßgeblich ist der Median der Werte ohne `NA` und 0
  (Schwellen wie bei den Zahlen).
* Ausgaben: Alle Meldungen und Ausgaben verwenden echte Umlaute und
  ß (als `\u`-Escapes; der R-Code bleibt ASCII). Zahlen mit Dezimalpunkt;
  Tausendertrennung nur in Tabellen und Druckausgaben, dort mit Leerzeichen
  (z. B. „20 350“), nie mit Punkt oder Komma (`print()` der Zielplanung,
  `deep_analysis()`, Lump Sum vs. DCA, Achse des Backcast-Plots); Meldungen
  ohne Tausendertrennung.
* Golden-Master-Fälle: Zahlen unverändert; die Druckausgabe von 17 Fällen
  ändert sich durch das Zahlenformat in Meldungen (`f18`, `f19`, `f31`, `r001`, `r035`, `r256`,
  `r290`, `r477`, `x04`–`x08`, `x15`, `x16`, `x22`, `x23`).

### Portabilität und Dokumentation

* Zeichenketten in `simulation.R` enthalten nur noch ASCII (Umlaute als
  `\u`-Escapes). Die Ausgabe ist unverändert; die Warnung von
  `R CMD check` und die Übersetzungswarnungen in Nicht-UTF-8-Umgebungen
  entfallen.
* Hilfeseiten durchgehend deutsch; Glossar der Argumentnamen und Einheiten
  (`?SimLev`, README).
* README: falsche Pfade und verwaiste CI-Badges korrigiert.
* Neue Tests für die C++-Kerne (`tests/testthat/test-cores.R`) und für jeden
  Befund des Stresstests (`tests/testthat/test-blue-*.R`).

### Korrektur der Fondskosten-Argumente

* `simulation()` brach mit „subscript out of bounds“ ab, wenn `funds_fee`
  oder `bonus_fee` außerhalb des Fondsmodus angegeben war und zugleich ein
  Argument, das später geprüft wird (`church_tax` > 0 mit `tax_rate`,
  `taxable_income`): Die Warnung über die ignorierten Fondskosten
  überschrieb die interne Liste der angegebenen Argumente. Jetzt folgt nur
  die Warnung, die Simulation läuft weiter.

### Bereinigung der Schnittstelle

* Entfernt: die interaktiven Grafiken `plot_interactive()` (beide Wege,
  plotly und eigenes HTML) und der Platzhalter `export_html_dashboard()`.
  Die statischen Grafiken (`plot()`, `export_dashboard()`) bleiben.
* Entfernt: `create_config()` (Alias von `bootstrap_config()`),
  `migrate_strategy()` (die veralteten Klassen `"etn_standard"` und
  `"etn_deliverable"` setzt `asset_config()` schon mit Warnung um) und
  `as_list()` mit seinen Methoden (eine klassenlose Liste liefert
  `unclass()`).
* `portfolio_templates()` ist in `portfolio_template()` aufgegangen: Ohne
  `name` (neuer Standard `NULL`) liefert `portfolio_template()` die
  Vorlagenliste wie bisher `portfolio_templates()`; `map` und weitere
  Argumente sind dann ein Fehler.
* `Suggests`: `plotly` und `TTR` gestrichen. `TTR` bleibt in den Beispielen
  eine bequeme Möglichkeit, Indikatoren für Signale zu berechnen; es ist
  keine Abhängigkeit von SimLev und wird bei Bedarf separat installiert.
* Referenzfälle: `bootstrap/cfg_create` entfällt; `data_prep/pt_list`
  ruft `portfolio_template()` auf (Ergebnis unverändert); neu
  `data_prep/pt_err5`.

### Optionale Pakete eingebaut

Funktionen, die bisher mit einem installierten optionalen Paket einen
anderen Weg nahmen als ohne, nehmen jetzt immer den Paket-Weg. Die dafür
nötigen Teile der Pakete sind lizenzkonform (GPL) in SimLev übernommen
(Herkunft, Autoren und Anpassungen in `inst/COPYRIGHTS`, Feld `Copyright`
in `DESCRIPTION`); die Pakete selbst sind nicht mehr nötig und aus den
`Suggests` gestrichen.

* evd: `fpot()` und `fpot.norm()` aus evd 2.3-7.1 (Alec Stephenson) als
  interne Funktion `.evd_fpot()` (`R/vendor_evd.R`, nur `model = "gpd"`
  ohne `cmax`/`mper`), die negative Log-Likelihood `nlgpd` aus evd
  `src/pot.c` mit unverändertem Rumpf in `src/vendor_evd.c` (gerufen über
  eine `.Call`-Hülle, die die Argumente wie `.C` prüft). Die Ergebnisse
  sind bitgleich zu evd (alle 129 Referenzfälle des Moduls `evd`
  unverändert). Sichtbare Änderung für Nutzer ohne evd: `bootstrap()`,
  `bootstrap_study()` u. a. mit Verfahren `"evt"` schätzen die GPD der
  Tails bei mindestens 30 Überschreitungen jetzt per Maximum-Likelihood
  (`method = "MLE"`) statt mit dem Momenten-Schätzer; bei weniger
  Überschreitungen oder wenn der Fit scheitert, bleibt es beim
  Momenten-Schätzer. Referenzfall `bootstrap/bs_evtparamslisttailprob01bothtails`
  (40 Überschreitungen) neu erzeugt.
* imputeTS mit stinepack: `na_interpolation()` und `na_locf()` aus
  imputeTS 3.4 (Steffen Moritz, Sebastian Gatscha, Earo Wang, Ron Hause)
  als interne Funktionen `.imputets_na_interpolation()` und
  `.imputets_na_locf()` (`R/vendor_imputets.R`, `option = "stine"` und
  `"linear"` – diese wie im Original mit `stats::approx`, `rule = 2`, sofern
  `rule` nicht über `...` gesetzt ist (`methods::hasArg`; `methods` ist
  dafür in den `Imports`); `"spline"` und `na_remaining = "rm"`/`"mean"`
  sind nicht übernommen und brechen ab), der C++-Kern `locf` aus imputeTS
  `src/locf.cpp` mit unverändertem Rumpf in `src/vendor_imputets.cpp`
  (`.imputets_locf()`), dazu `stinterp()`, `stinemanSlopes()` und
  `parabolaSlopes()` aus stinepack 1.5 (Tomas Johannesson, Halldor
  Bjornsson, Gabor Grothendieck; GPL (>= 2)) als
  `.stinepack_stinterp()` u. a. (`R/vendor_stinepack.R`). Die Ergebnisse
  sind bitgleich zu imputeTS/stinepack (alle 203 Referenzfälle des
  Moduls `imputets` unverändert, einschließlich der drei Fälle `ni_lin_*`
  mit `option = "linear"`). Sichtbare Änderung für Nutzer ohne imputeTS:
  `backcast_fit(index_fill = "stine")` und `backcast(fill = "stine",
  index_fill = "stine")` interpolieren jetzt nach Stineman statt linear,
  der Hinweis „Paket 'imputeTS' nicht installiert, verwende lineare
  Interpolation statt Stineman.“ entfällt. Referenzfälle
  `backcast/fill_stine_0`, `fill_stine_1`, `bf_stine` und `bc_stine` neu
  erzeugt.
* rugarch mit Rsolnp und truncnorm: `ugarchspec()`,
  `ugarchfit()` und `coef()` aus rugarch 1.5-6 (Alexios Galanos, Tobias
  Kley) für den Weg von `.fit_garch11()` (sGARCH bzw. gjrGARCH(1,1),
  ARMA(0,0) mit Mittelwert, Normalverteilung, Solver `"hybrid"`) als
  interne Funktionen `.rugarch_ugarchspec()`, `.rugarch_ugarchfit()` und
  `.rugarch_coef()` mit Startwerten, Schranken, Solver-Kette (solnp →
  nlminb → zweimal gosolnp), `.makefitmodel` (Hesse-Matrix, `robustvcv`)
  und Warnungen (`R/vendor_rugarch.R`; andere Modelle, Verteilungen,
  ARMA-Terme, Regressoren u. a. sind nicht übernommen und brechen ab), der
  C-Filter `sgarchfilterC`/`gjrgarchfilterC` aus rugarch `src/` mit
  unverändertem Rumpf in `src/vendor_rugarch.c` (über `.Call`-Hüllen, die
  die Argumente wie `.C` prüfen), dazu `solnp()` und `gosolnp()` aus
  Rsolnp 1.16 (Alexios Ghalanos, Stefan Theussl) als `.rsolnp_solnp()`,
  `.rsolnp_gosolnp()` (`R/vendor_rsolnp.R`, ohne `cluster`) und
  `rtruncnorm()` aus
  truncnorm 1.0-9 (Olaf Mersmann, Heike Trautmann, Detlef Steuer, Björn
  Bornkamp; GPL (>= 2)) als `.truncnorm_rtruncnorm()`
  (`R/vendor_truncnorm.R`, `src/vendor_truncnorm.c`). gosolnp setzt wie
  im Original den globalen Zufallszustand mit
  `set.seed(as.numeric(Sys.time()))`. Die Ergebnisse sind bitgleich zu
  den Paketen (alle 173 Referenzfälle des Moduls `rugarch` unverändert,
  einschließlich der gosolnp-Fälle mit fester Uhr). Sichtbare Änderung für
  Nutzer ohne rugarch: `bootstrap()` mit den Verfahren `"garch"` und
  `"gjr_garch"` (auch die Kopplung weiterer Reihen), `dcc_fit()` und
  `dependence_analysis()` schätzen die GARCH-Stufe jetzt per rugarch
  (`method = "rugarch"` in der Meldung bzw. in `dcc_fit()$garch`) statt
  per `optim` (Nelder-Mead); andere Parameter und damit andere Pfade bzw.
  Korrelationen. `optim` und die Momente bleiben der Rückfall, wenn der
  Fit mit einem Fehler scheitert. Bei weniger als 100 Beobachtungen
  erscheint die Warnung von rugarch („ugarchfit-->waring: using less than
  100 data points for estimation“). Referenzfälle `bootstrap/fit_garch`,
  `fit_gjr`, `fit_garch_short`, `bs_garch`, `bs_gjr_garch`,
  `bs_garch_joint`, `bs_garch_regime_eu`, `bs_garch_single`,
  `bs_cross_const`, `aux_level_garch` und `dependence/dcc_fit2`,
  `dcc_fit3`, `da_basic`, `da_breaks`, `da_day` neu erzeugt.
* Numerische Ableitungen (Richardson-Extrapolation) eigenständig
  implementiert: Hesse-Matrix und Scores in `.makefitmodel` rechnen
  `.sl_richardson_hessian()` und `.sl_richardson_jacobian()`
  (`R/richardson.R`) statt der Funktionen von numDeriv; die Ergebnisse
  sind gegen numDeriv geprüft und bitgleich (alle 173 Referenzfälle des
  Moduls `rugarch` unverändert).
* Referenzfälle: Das Feld `suggests` (welche optionalen Pakete R beim
  Erzeugen installiert hatte) entfällt in allen Fällen und in
  `golden/modules/ref_tools.R`; Python und Julia brauchen ohne nachgebildete
  optionale Pakete keinen Schalter mehr (`SIMLEV_R_SUGGESTS` entfällt).
  Inhaltlich sind die Fälle unverändert.

### Ohne Rcpp

* Die C++-Kerne sind jetzt über R's eigene C-Schnittstelle angebunden
  (`.Call`, Registrierung in `src/init.c`, `GetRNGstate`/`PutRNGstate`;
  Hilfen in `src/simlev_capi.h`) statt über Rcpp. `Imports` und `LinkingTo`
  enthalten damit keine Drittpakete mehr; zum Bauen genügen R und ein C-
  und C++-Compiler. `RcppExports.R`/`RcppExports.cpp` entfallen, die
  `.Call`-Hüllen stehen in `R/cores.R`.
* Ergebnisse, Ausgaben, Warnungen, Fehlermeldungen und der Zufallszustand
  (`.Random.seed`, auch nach Fehlern) sind unverändert; alle Referenzfälle
  sind bitgleich. Fehler aus den Kernen sind jetzt Bedingungen der Klasse
  `simpleError` (bisher `Rcpp::exception` bzw. `C++Error`), Text und
  (leerer) Aufruf wie bisher.
* Interne Hüllen der Engine-Kerne mit Punkt und ohne Rcpp-Bezug, z. B.
  `.sim_buy_cpp()` statt `perform_trade_buy_cpp()`, `.sim_p20_tax_cpp()`
  statt `p20_tax_rcpp()`, `.sim_market_update_batch_cpp()` statt
  `batch_market_update()`.

### MS-GARCH ohne MSGARCH

* Die Verfahren `"ms_garch"`, `"ms_ar_garch_m"` und `"tvtp_ms_garch"` von
  `bootstrap()` und `bootstrap_study()` brauchen das R-Paket „MSGARCH“ nicht
  mehr; es ist aus den `Suggests` gestrichen. SimLev schätzt das
  MS-GARCH-Modell selbst per Maximum Likelihood nach Haas, Mittnik und
  Paolella (2004): Normalverteilung, je Regime ein Varianzpfad `"sGARCH"`
  oder `"gjrGARCH"`, die Pfade aller Regime laufen parallel; Likelihood
  über den Hamilton-Filter (neuer C-Kern `src/ms_garch.c`), Maximierung mit
  `optim()` (BFGS) aus deterministischen Startwerten (Baum-Welch-EM des
  Gauß'schen HMM und Rangeinteilung der rollierenden Volatilität, je mit
  kleinem Raster für α, γ, β und die Übergangsmatrix), Regime aufsteigend
  nach unbedingter Varianz, Regimepfad per Viterbi. Die Schätzung zieht
  keine Zufallszahlen.
* Die Schätzwerte und damit die Pfade weichen von MSGARCH-Schätzungen ab
  (eigene Startwerte, Parametrisierung und Startvarianz).
* Als Varianzmodell je Regime (`ms_garch_model`, `ms_ar_garch_model`,
  `tvtp_garch_model`) sind nur noch `"sGARCH"` und `"gjrGARCH"` erlaubt,
  als Regimezahl ganze Zahlen ab 2; andere Werte sind ein Fehler mit
  deutscher Meldung.

### Parallelität gebündelt

* Mit `cores > 1` verteilt R die Arbeit unter Unix jetzt gebündelt: die
  Einheiten (Pfade, Chunks, Parameterkombinationen, Startdaten, Hebel) von
  `bootstrap()`, `bootstrap_study()`, `param_search()`,
  `sensitivity_grid()`, `sensitivity_rebalancing()`,
  `planning_lumpsum_vs_dca()` und `sensitivity_leverage()` (auch über
  `param_bootstrap()` und `overfit_walk_forward()`) gehen in höchstens
  `4 × cores` Pakete aufeinanderfolgender Einheiten, ein Fork je Paket statt
  je Einheit. Bei vielen kleinen Einheiten entfällt damit der größte Teil
  des Aufwands für die Forks (`bootstrap()` mit 400 Pfaden, `cores = 2`:
  2,18 s → 0,21 s; mit `cores = 1` 0,08 s, der Rest ist vor allem die
  Rückgabe der Pfade an den Elternprozess; `tools/bench/ergebnis_2026-10-26_rpar.csv`).
* Ergebnisse sind unverändert: jede Einheit startet wie bisher mit dem
  Zufallszustand des Aufrufers, der danach unverändert ist; Fehler einer
  Einheit ergeben dasselbe `try-error`-Element und dieselbe Warnung
  „k function calls resulted in an error“ wie bisher. Alle Referenzfälle
  sind bitgleich.
* Ausgaben und Meldungen der Einheiten werden wie bisher nicht eingefangen;
  innerhalb eines Pakets erscheinen sie jetzt in Einheitenreihenfolge
  (bisher in der Reihenfolge der Fertigstellung).
* Stürzt ein Kindprozess ab, sind alle Einheiten seines Pakets `NULL`
  (bisher nur die eine Einheit); die Warnung von `mclapply` zählt dann
  Pakete.
* Unverändert bleiben: ein Fork je Einheit mit der Normalverteilung
  `"Box-Muller"` oder einem eigenen Generator (`"user-supplied"`), deren
  Zustand nicht nur in `.Random.seed` liegt; `lapply` bei `cores < 2` oder
  einer Einheit; unter Windows der PSOCK-Cluster.

## SimLev 0.4.0

* Taktische Allokation: `tactical_rules()`, `tactical_rotation()` (Momentum,
  Dual Momentum, Canary- und Breitenschutz), `target_volatility()`,
  `glidepath()`, `blend_weights()`, `signal_state()`, `momentum_score()`;
  `tactical_simulation()` führt Zielgewichte über `event_col`/`event_weight`
  der unveränderten Engine aus.
* Optimierung: `portfolio_optimize()` (Minimum-Varianz, Mean-Variance,
  maximale Sharpe Ratio, maximale Diversifikation, Risikoparität mit
  Budgets, HRP, minimaler CVaR, inverse Volatilität, gleich; Grenzen,
  Ledoit-Wolf, Michaud-Resampling), `efficient_frontier()`,
  `rolling_optimization()`, `risk_contributions()`.
* Reihen: `bond_index_from_yields()`, `money_market_index()`,
  `currency_hedged_index()`.

## SimLev 0.3.0

* Tutorial (`inst/tutorial/SimLev_Tutorial.Rmd`).
* Auswertung: `deep_analysis()` (TWR und MWRR, Risiko, VaR/CVaR,
  Benchmark-Kennzahlen, Monats- und Jahrestabellen, Drawdown-Episoden,
  rollierende Kennzahlen).
* Sensitivitäten: `sensitivity_grid()`, `rebalancing_sensitivity()`,
  `lumpsum_vs_dca()`, `leveraged_series()`, `leverage_sensitivity()`.
* Engine: `simulation(balance_thresh_type = "relative")` (relative
  Rebalancing-Bänder; Standard unverändert).
* Signal-Bausteine: `signal_sma()`, `signal_ema()`, `signal_crossover()`,
  `signal_momentum()`, `signal_drawdown()`, `signal_volatility()`,
  `signal_combine()`.
* Parametersuche: `param_space()`, `param_range()`, `param_search()`
  (Raster, Zufall, Latin Hypercube), `plateau()`.
* Überanpassung: `pbo()`, `deflated_sharpe()`, `probabilistic_sharpe()`,
  `walk_forward()`, `param_bootstrap()`.
* Daten: `align_series()`, `check_series()`, `align_macro()`,
  `convert_currency()`, `total_return_index()`, `deflate()`,
  `splice_series()`, `strategy_from_weights()`, `portfolio_template()`,
  `portfolio_templates()`.
* Abhängigkeiten: `dependence_analysis()`, `fit_copula()`,
  `tail_dependence()`, `dcc_fit()` (DCC(1,1) in C++), `quantile_reg()`,
  `tail_regression()`, `covar_analysis()`, `validate_dependence()`,
  `regime_subset()`.

## SimLev 0.2.0

* Backcast: `backcast_fit()`, `backcast()` – Rückrechnung von ETF/ETP-
  Historien aus Basisindex, Kosten, Hebel und Finanzierungszins.
* Bootstrap: `bootstrap_config()` (Alias `create_config()`),
  `bootstrap()`, `bootstrap_data()`, `validate_bootstrap()`,
  `block_length()`, `bootstrap_study()`, `bootstrap_probability()`,
  `study_metrics()`; Kerne in C++.
* Entnahmephase: `withdrawal_rule()` (14 Regeln),
  `withdrawal_simulation()`, `withdrawal_cohorts()`, `withdrawal_paths()`,
  `withdrawal_max_rate()`, `perfect_withdrawal_rate()`, `result_index()`;
  Kern in C++.

## SimLev 0.1.0

Erste Fassung (zugleich Python und Julia 0.1.0):

* Engine `simulation()`: Buy-and-Hold und Signalstrategien, Sparpläne,
  kalender-, schwellen- und ereignisbasiertes Rebalancing, Splits,
  Bid-Ask-Spreads, laufende Fondskosten; deutsche Besteuerung mit
  Vorabpauschale, Teilfreistellung, Sparer-Pauschbetrag, Verlusttöpfen nach
  § 20 und § 23 EStG und Günstigerprüfung.
* Strategien: `asset_config()`, `create_strategy()`,
  `validate_strategy()`, `add_asset()`, `update_asset()`,
  `remove_asset()`, `migrate_strategy()`, `as_list()`.
* `compute_rebal_trigger()` für ereignisbasiertes Rebalancing.
* Ausgabe: `print`, `summary` und `plot` für Ergebnisse,
  `export_dashboard()`, `export_html_dashboard()`, `plot_interactive()`.
