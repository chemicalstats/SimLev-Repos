# Messbasis (`tests/werkzeuge/bench/`)

Wiederholbare Laufzeitmessung in R, Python und Julia: Nachweis, dass Umbauten nicht langsamer
machen, und Vorher-Werte für Umbauten (z. B. Verlagerungen in den C++-Kern).

``` bash
R_LIBS=<Bibliothek mit installiertem SimLev> tests/werkzeuge/bench/run.py          # alle Aufgaben außer P1
R_LIBS=<…> tests/werkzeuge/bench/run.py P1                                          # cores = 1 gegen 2 (Julia mit 2 Threads)
R_LIBS=<…> tests/werkzeuge/bench/run.py T1,T8                                       # Auswahl
python3 tests/werkzeuge/bench/merge.py --md --alt tests/werkzeuge/bench/anhang_e_2026-10-20.csv tests/werkzeuge/bench/out/*.csv
```

`run.py` misst die drei Sprachen **nacheinander** (nichts anderes nebenher laufen lassen), mit
`LC_ALL=C.UTF-8` und einem Kern (`OMP_NUM_THREADS=1`, `OPENBLAS_NUM_THREADS=1`,
`JULIA_NUM_THREADS=1`, `cores = 1`), und schreibt `out/{r,python,julia}.csv` sowie
`ergebnis_<JJJJ-MM-TT>.csv`. Eine vorhandene Ergebnisdatei wird nie überschrieben: Der nächste Lauf
am selben Tag schreibt `ergebnis_<JJJJ-MM-TT>_2.csv`, dann `_3`, … (bei `P1`
`ergebnis_<JJJJ-MM-TT>_parallel_2.csv`). `out/` ist ein Zwischenordner mit den Einzelauszügen des
letzten Laufs; jeder Lauf überschreibt ihn (alle Zeilen stehen auch in der Ergebnisdatei). Die Skripte einzeln: `Rscript tests/werkzeuge/bench/bench.R [csv] [aufgaben]`,
`python3 tests/werkzeuge/bench/bench.py …`, `julia --project=julia tests/werkzeuge/bench/bench.jl …` (aus der Repo-Wurzel).

**Python:** `bench.py` misst mit der C-Erweiterung `simlev._ext` (Sprache `Python`). Seit 1.0.0
ist sie Pflicht; die frühere Messung ohne Erweiterung (`SIMLEV_NO_EXT=1`, Sprache `Python ohne
C`, `run.sh --ohne-c`) entfällt mit den reinen Python-Kernen. Ältere Ergebnisdateien enthalten
diese Zeilen noch.

**Messweise:** je Aufgabe 1 Aufwärmlauf (`erster_lauf_s`; in Julia mit Kompilierung), dann
3 Läufe; Spalten `aufgabe, sprache, median_s, min_s, max_s, erster_lauf_s`. Julia vorher einmal
vollständig vorkompilieren (ohne `SIMLEV_SKIP_PRECOMPILE`), sonst enthält der erste Lauf die
ganze Kompilierung.

**Daten:** in den Skripten mit festem Seed erzeugt, seit 1.0.0 mit dem Zufall von SimLev
(`simlev_seed()` und die Ziehungen der C-Bibliothek, bitgleich in allen drei Sprachen; vorher R's
Zufallsgenerator und seine Nachbildung in den Ports, daher andere Zahlen als in den früheren
Ergebnisdateien). Die Zeilen `Daten:`, `Daten2:` (seit 1.6.5) und `Daten3:` (seit 1.6.6) zeigen Prüfsummen, die in allen drei Sprachen gleich sein müssen.

| Aufgabe | Inhalt |
|---|---|
| `Laden` | `library(SimLev)` / `import simlev` / `using SimLev` im laufenden Prozess (einmal gemessen) |
| `S30` | `simulation` 30 Jahre täglich, 2 Assets, Steuer `person`, Sparplan 200 monatlich, Rebalancing vierteljährlich |
| `T1` | `bootstrap` stationär, 200 Pfade × 10 Jahre (2.520 Tage), Blocklänge `L = 20` (seit 1.6.6; vorher Standard, seit 1.6.5 `"auto"`) |
| `T1a` | wie `T1` mit `L = "auto"` (Politis-White; seit 1.6.6) |
| `T2` | `bootstrap` GARCH (eigene ML-Schätzung der C-Bibliothek, bis 0.10.0 rugarch-Weg), 50 Pfade × 10 Jahre |
| `T3` | `bootstrap_study` stationär, 50 Pfade × 10 Jahre, eine Strategie (Simulation je Pfad), `L = 20` (seit 1.6.6, wie `T1`) |
| `T3a` | wie `T3` mit `L = "auto"` (seit 1.6.6) |
| `T4` | `withdrawal_simulation`, konstante Entnahme 4 %, 2.000 Pfade × 30 Jahre |
| `T4s` | wie `T4` mit Steuern: `tax_profile(church_tax = 9, guenstigerpruefung = TRUE, income = income_rate(30))`, Basiszins 2,5 %, `cost_basis = 60` |
| `T4t` | wie `T4s` mit Tarifweg `income = income_tariff(40000)`: Veranlagung je Planjahr und Pfad |
| `T5` | `dependence_analysis`, 4 Assets mit DCC, ohne Copulas |
| `T6` | `portfolio_optimize` `min_cvar`, 4 Assets |
| `T7` | `portfolio_optimize` `hrp`, 4 Assets |
| `T8` | MS-GARCH-Schätzung `.ms_garch_fit` / `_ms_garch_fit`, 2 Regime gjrGARCH, n = 2.000 (Daten wie `tests/gleichlauf/erzeugen/modelle.R, Modul ms_garch`, `gjr2`) |
| `T3s` | `bootstrap_study` stationär, 200 Pfade × 10 Jahre, zwei Anlagen, `sim_args` mit Rebalancing vierteljährlich und Steuer, `L = 20` (seit 1.6.5) |
| `T4m` | `withdrawal_max_rate`, konstante Entnahme, Erfolgsquote 0,9 (seit 1.6.5) |
| `T9` | `bootstrap_pooled` aus zwei Reihen, 2.000 Pfade × 15 Jahre monatlich (seit 1.6.5) |
| `T10` | `signal_combine` aus drei Signalen einer Kursreihe mit 10^6 Zeilen (seit 1.6.5) |
| `T6s` | `portfolio_optimize` `max_sharpe`, 4 Assets (seit 1.6.6) |
| `T6r` | wie `T6s` mit `resample = 200`, `seed = 1` (seit 1.6.6) |
| `T11` | `quantile_regression`, τ = 0,05, n = 5.000, zwei Regressoren (Seed 11; seit 1.6.6) |
| `T12` | `signal_sma`, n = 200, Kursreihe von `T10` mit 10^6 Zeilen (seit 1.6.6) |
| `T13` | `indicator_ma`, n = 20, dieselbe Reihe (seit 1.6.6; nur in Ständen ab 1.6.6) |
| `T14` | `indicator_quantile` gleitender Median, n = 20, die ersten 200.000 Zeilen dieser Reihe (seit 1.6.6; nur ab 1.6.6) |
| `T15` | `copula_vine_fit`, 4 Assets, Wochenrenditen, Standardliste der Familien (seit 1.6.6; nur ab 1.6.6) |
| `T16` | `scenario_copula`, 4 Assets, 10.000 Szenarien, t-Copula wie bis 1.6.5 (seit 1.6.6) |
| `T3c2` | wie `T3`, aber `cores = 2` (Fork); nur R und nur auf Anforderung (`bench.R <csv> T3,T3c2`) |
| `P1c1`, `P1c2` | `bootstrap` stationär, 400 Pfade × 10 Jahre, `cores = 1` bzw. `2` (R/Python: Fork, Julia: Threads); nur mit `run.py P1`, Ergebnis `ergebnis_<JJJJ-MM-TT>_parallel.csv` |

**Blocklänge (seit 1.6.6):** Seit 1.6.5 ist `L = "auto"` der Standard; auf den
Bench-Daten (unabhängige Normalrenditen) wählt Politis-White L = 2 statt 20, und T1/T3 maßen damit eine
andere Aufgabe als bis 1.6.4. Seit 1.6.6 rechnen `T1` und `T3` wieder mit `L = 20` und sind mit den
Ergebnisdateien bis 1.6.4 vergleichbar; `T1a` und `T3a` messen den Weg `"auto"` (Schätzung der
Blocklänge und die kürzeren Blöcke). Die Werte `T1`/`T3` der Messungen mit 1.6.5 entsprechen `T1a`/`T3a`.

Daten von T1–T7: 4 Kursreihen über 20 Jahre täglich (Seed 7) und 30 × 2.000 Wachstumsfaktoren;
`S30`: Seed 1. `anhang_e_2026-10-20.csv` enthält die alten Werte (Anhang E des
Entwicklungsdokuments) zum Vergleich; `merge.py` stellt sie daneben.
`ergebnis_2026-10-26_rpar.csv`: R vor und nach dem Bündeln der Einheiten in `.par_lapply`
(Spalte `stand`; P1c1, P1c2, T3, T3c2).
