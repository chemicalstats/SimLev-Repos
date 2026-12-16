# Entwicklernotiz: Python-Fassung von SimLev

Diese Notiz gilt für alle Änderungen an `python/simlev/`. Die Rechenkerne
liegen als gemeinsamer C/C++-Code in `core/` und rechnen in R, Python und
Julia dieselben Zahlen; Python bildet die Schnittstelle darum (Eingabeprüfung,
Datenaufbereitung, Ablauf, Ergebnisobjekte, Druck, Grafik). Die Notiz
beschreibt die Konventionen, mit denen dieser Python-Teil bitgleich zu den
Gegenstücken in R und Julia bleibt, das Prüfwerkzeug und die Zuordnung der
R-Dateien zu den Python-Modulen. Die
Zuordnung aller öffentlichen Funktionen zu Dateien in R, Python und Julia
steht in [`STRUKTUR.md`](../STRUKTUR.md).
Was speziell die Engine (`simulation()`) betrifft, steht im Abschnitt
[Engine](#engine-simulation).

> **Stand:** Zufall und Numerik rechnet die eigene C-Bibliothek slc, die Engine von
> `simulation()` der gemeinsame C++-Kern (Abschnitte [C-Erweiterung](#c-erweiterung),
> [Zufall](#zufall) und [Tests](#tests)). `simlev/_r/` bildet nur noch Grundfunktionen von R
> nach (Liste und Herkunft in [`COPYRIGHTS.md`](COPYRIGHTS.md)); Nachbildungen von R's Zufall,
> nmath, BLAS/LAPACK/LINPACK, `optim`/`nlminb` und der früher übernommenen Pakete gibt es nicht
> mehr, ebenso keine reinen Python-Kerne.

## Bauen, Abgleich der C-Quellen und Tests

Aus der Repo-Wurzel, immer mit `LC_ALL=C.UTF-8`:

``` bash
python3 core/sync.py --check          # Kopien der C-Quellen in r/src, python/src/core, julia/deps/core prüfen
python3 core/sync.py --write          # nach einer Änderung in core/ verteilen
(cd python && python3 setup.py build_ext --inplace --force)   # C-Erweiterung im Klon bauen
PYTHONPATH=python python3 -m pytest tests                     # Tests (Gruppen gleichlauf, fehler, ausgabe, schnittstelle)
tests/werkzeuge/gleichlauf/run.py --quick                       # Gleichlauf mit R und Julia
tests/werkzeuge/doku/beispiele.py python                        # Beispiele der READMEs und des Tutorials
```

Die C-Quellen werden nur in `core/` geändert (Regeln in [`core/README.md`](../core/README.md)).
Die Tests liegen im Ordner `tests/` des Repositorys, nach Zweck gegliedert, und gehören nicht
zum Paket; Katalog und Befehle stehen in [`tests/README.md`](../tests/README.md). Sie sollen
künftig nur lokal liegen (dort Abschnitt „Lokal aufbewahren“); Bauen, `pip install` und
`pip wheel` laufen ohne sie.

## Voraussetzungen

- Für die Rechenkerne gilt `core/` (Regeln in `core/README.md`). Verhalten und Meldungen der
  Schnittstelle sind in allen drei Sprachen gleich; als Vergleich dienen die Gegenstücke in
  `r/R/*.R` und `julia/src/`, die Hilfe (`r/man/*.Rd`, Docstrings) und die Referenzfälle. Für die nachgebauten
  R-Grundfunktionen in `simlev/_r/` sind es die Quellen von R 4.3.3 (`src/main`, `src/nmath`
  nur `fround.c`/`fprec.c`, `src/library/stats`, `src/library/base`; Liste in
  [`COPYRIGHTS.md`](COPYRIGHTS.md)).
- Referenzfälle erzeugt R 4.3.3 mit dem installierten R-Paket SimLev
  und `jsonlite`; kein Generator braucht ein weiteres Paket. MS-GARCH, GARCH, GPD, DCC und die Bootstrap-Kerne
  rechnet die C-Bibliothek (`simlev._kon_lib_models`).
- Bitgleichheit setzt Linux x86-64 (80-Bit-`long double`), glibc-libm und denselben Compiler
  mit denselben Flags für die C-Bibliothek voraus (seit 1.0.0 keine System-LAPACK mehr).
- Immer mit `LC_ALL=C.UTF-8` arbeiten; unter dem C-Locale schlagen die
  Vergleiche der Druckausgabe wegen der Umlaute fehl.

## Ziel

Jede exportierte R-Funktion hat ein Python-Gegenstück mit gleichem Namen
(Punkte im R-Namen werden zu `_`), gleichen Argumentnamen und gleichen
Voreinstellungen. Ergebnisse sind **bitgleich** (IEEE-754-Doubles
identisch), Druckausgaben (`print`) zeichengleich, Fehlermeldungen und
Warnungen wortgleich (deutsch). Argumente, die in Python Schlüsselwörter
sind, heißen `yield_`, `raise_` und `from_`. Nicht-Pflichtargumente öffentlicher Funktionen
gehen nur als Schlüsselwort (`*` in der Signatur, seit
0.9.0); Pflichtargumente bleiben positionell, auch wenn sie in R nach
optionalen Argumenten stehen (`bootstrap_study(data, config, method, n,
strategies, *, …)`, `param_search(data, builder, space, *, …)`,
`tactical_glidepath(data, from_, to, *, …)`).

## Datenstrukturen (R ↔ Python)

- R-Listen-Ergebnisse mit Klasse → Python-Klasse, die von
  `simlev._r.rlist.RList` erbt (dict-artig: `x["name"]` und `x.name`,
  Reihenfolge der Elemente wie in R; `format()`, `__str__` und `__repr__`
  liefern exakt die Ausgabe von R's `print`-Methode). `summary()` ist eine
  Methode `x.summary()`, deren Ergebnis wieder wie in R druckt; das
  generische `simlev.summary(x)` bzw. `simlev.plot(x)` ruft die Methode auf.
- `data.frame` → `pandas.DataFrame` (Spaltennamen wie in R; Datumsspalten
  `datetime64[ns]` oder `[D]`, beim Vergleich gleichwertig).
- Benannter Vektor → `pandas.Series` (Index = Namen); unbenannter Vektor →
  `numpy.ndarray`; Länge-1-Werte dürfen Python-Skalare sein.
- Matrix → 2-D-`numpy.ndarray`, mit dimnames → `pandas.DataFrame`.
- `NULL` → `None`, numerisches `NA` → `simlev.NA` (NaN mit R's Nutzlast
  1954), sonst `None`. Definiert ist es einmal als `simlev._r.rnum.NA_REAL`;
  `simlev._r.fmt.NA_REAL` und die übrigen Module importieren es von dort.
  R's `NaN` ist ein gewöhnliches `nan` (`math.nan`, `np.nan`). Wo R
  `NA_real_` setzt, `NA_REAL` setzen; Arithmetik erhält die Nutzlast wie in
  R. Erkennen mit `_r.rnum.r_isna`/`r_isna_arr` (wie `R_IsNA`).
  numpy-Funktionen, die NaN neu erzeugen (`np.full(n, np.nan)`, `reindex`,
  `shift`, `np.nanmean`), nicht für R-NA verwenden. `NA_REAL` ist
  signalisierend; öffentliche Funktionen eines Moduls laufen deshalb unter
  `quiet_fp` (`simlev/_r/base.py`, am Modulende `quiet_fp(globals(),
  __all__ + [...])`), das numpys „invalid value“-Warnungen unterdrückt.
- Funktionsargumente akzeptieren dieselben Formen (`Series`, `dict`,
  Array, `DataFrame`).
- Bedingungen, die R als Ausdruck erhält (`tactical_rules()`,
  `bootstrap_probability()`, `regime_subset()`, `view_prob()`), sind in
  Python Text in R-Syntax und werden wie in Julia mit `simlev._r.rexpr`
  ausgewertet (R-Vorrang, NA-Logik, `%in%`, `!`, Indizierung, if/else;
  freie Variablen aus `env`, sonst aus dem Namensraum des Aufrufers).
  Python-Funktionen sind als Bedingung ebenfalls erlaubt. Funktionen mit
  `env = parent.frame()` in R tragen den Dekorator `env_from_caller`
  (`simlev/_r/base.py`); `quiet_fp` setzt dann bei fehlendem `env` den
  Namensraum des Aufrufers ein, die Funktion selbst liest keinen Frame.
- Meldungen: `stop()` → `ValueError`, `warning()` → `simlev._irn_warnung.warn`
  (`SimLevWarning`, Unterklasse von `UserWarning`; seit 1.7.0 ohne Register der
  Wiederholungen, also bei jedem Aufruf wie in R; die C-Erweiterung warnt über
  dieselbe Funktion), `message()` → `sys.stderr`; `cat()` und `print()` gehen
  nach `stdout`. Neue Warnungen nie über `warnings.warn` direkt.

## Regeln für Bitgleichheit

1. Rechenreihenfolge 1:1 aus R/C++ übernehmen; keine Umformungen, auch
   keine mathematisch gleichwertigen.
2. R akkumuliert `sum`, `mean`, `cumsum`, `prod`, `rowSums`, `colSums`,
   `var`/`cov` in 80-Bit-`long double`. Dafür gibt es die C-Kerne
   `core/slc_g*_rbase*.cpp` hinter `simlev._r.rnum` bzw. `simlev._r.base` (`r_sum`,
   `r_mean`, `r_colmeans`, …; seit 1.3.0 kein `numpy.longdouble` mehr); `np.sum`
   und `np.cumsum` ergeben andere Bits. `cumprod` nutzt in R `LDOUBLE`,
   `cummax`/`cummin` nicht.
3. **Keine numpy-Transzendentalfunktionen** (`np.exp`, `np.log`,
   `np.log1p`, `np.expm1`, `np.power`, `np.tanh`, `np.arctanh`, …). Auf
   Rechnern mit AVX-512 weichen sie von glibc-libm ab; R nutzt libm.
   Stattdessen `simlev._r.libm` (`exp`, `log`, `log1p`, `expm1`, `pow`,
   `tanh`, … elementweise über `math`). `+ - * / sqrt abs floor` von numpy
   sind exakt gerundet. `x^2` ist in R `x*x`, `x^y` sonst libm-`pow` (siehe
   `_r.rnum.r_pow`).
4. Zufallszahlen ausschließlich über den Zustand von SimLev (`simlev._gzu_lib`) bzw. einen `Stream`
   (`simlev._gzu_lib`), siehe [Zufall](#zufall); die Reihenfolge der Ziehungen muss exakt der in R entsprechen.
5. R-Grundfunktionen (`quantile`, `median`, `cor`, `optimize`, `hclust`, `approx`,
   `filter`, `p.adjust`, …) kommen aus `simlev._r.stats`, Formatierung (`format`, `formatC`,
   `round`, `signif`, `print` von Vektoren, Matrizen und data.frames) aus
   `simlev._r.fmt`. Fehlt dort etwas, wird es dort ergänzt (mit Gleichlauf-Fällen und einem
   Eintrag in `COPYRIGHTS.md`), nicht im aufrufenden Modul nachgebaut.
6. Lineare Algebra (`%*%`, `crossprod`, `solve`, `chol`, `eigen`, `qr`, kleinste Quadrate),
   Verteilungen (`qnorm`, `pt`, `qt`, `lgamma`, …), Optimierer und Modelle kommen aus der
   C-Bibliothek slc (`simlev._gzu_lib` und die übrigen Hüllen `simlev._*_lib*`, z. B. `_gla_lib_linalg`,
   `_gop_lib_opt`, `_kon_lib_models`; in R `.sl_*`).
   Ein neues Verfahren gehört nach `core/` (nach Veröffentlichungen, Quellen im Dateikopf und im
   [`LITERATUR.md`](../LITERATUR.md)), nicht in ein Python-Modul.
7. Nichts erfinden: Maßgeblich sind R-Code und R-Ergebnis. Bei Unklarheit
   in R nachrechnen.
8. Grafiken (SVG über `simlev/_iau_svg.py`, wie in Julia) müssen nicht bitgleich
   sein, aber dasselbe zeigen; die berechneten Daten dahinter und
   `SimLevPlot.data` sind bitgleich.
9. Zeichenketten sortieren und vergleichen nur über `simlev._r.stats`
   (`order`, `sort`, `rank`, `str_collate`; ICU-Kollation wie R), nie über
   `sorted`, `np.sort`, `np.unique` oder `pd.Categorical` mit Standardordnung.
10. Bedingungen als Text nur über `simlev._r.rexpr.eval_r` (R-Syntax).
11. Keine Funktionen aus fremden Paketen: SimLev übernimmt keinen Code und ruft keine Pakete
    außer numpy und pandas; andere Pakete dienen höchstens als Prüforakel bei der Entwicklung.

## Gemeinsam genutzte Helfer

Die internen R-Helfer (`.name`) heißen in Python `_name` und stehen im
Modul der R-Datei, aus der sie stammen, mit derselben Signatur:

| Helfer | Modul |
|---|---|
| `_to_date`, `_add_months`, `series_align`, `_num_text_cols`, `_num_text_stop`, `_cpi_level` | `_kon_data_prep.py, _gnu_data_prep.py` |
| `_fill_na`, `_resolve_series` | `_kon_backcast.py, _idx_backcast.py` |
| `_roll_mean`, `_roll_var`, `_roll_cov` | `_ind_signals.py` |
| `_extract_returns`, `_pw_block`, `_fit_garch11`, `_wquantile` | `_boo_bootstrap.py, _ent_bootstrap.py, _gnu_bootstrap.py` |
| `_par_lapply` (= `par_lapply`; `_boo_bootstrap._par_lapply` leitet weiter) | `_r/parallel.py` |
| `_hmm_em`, `_hmm_init_rank`, `_hmm_init_cl`, `_hmm_viterbi` | `_reg_regimes.py` |
| `_ms_garch_fit`, `_ms_garch_check` | `_boo_ms_garch.py, _gmo_ms_garch.py` |
| `result_index`, `_wd_ppy`, `_anniv_ends` | `_ent_withdrawal.py, _aus_withdrawal.py` |
| `_dep_sort_dates`, `_dep_check_prices`, `_dep_returns`, `_kendall` | `_abh_dependence.py, _gnu_dependence.py, _sze_dependence.py` |
| `_as_weights`, `_period_last`, `_hold_rows` | `_tak_tactical.py, _por_tactical.py` |
| `_of_returns`, `_as_spec`, `_ps_neighbours`, `param_plateau` | `_ueb_overfitting.py`, `_ueb_param_search.py` |
| `_da_series`, `_da_deflate` | `_aus_deep_analysis.py` |
| `simulation`, `_xirr_rate`, `calculate_dates_flags` | `_sim_simulation.py` (`simulation`; die übrigen stehen in `_sim_base.py` und sind über `_sim_simulation` erreichbar) |
| `_strategy_columns`, `_strategy_wrappers`, `_wrapper_assets_text` (R `wra_wrapper.R`) | `_sim_config.py` (Schicht 1, weil `strategy_validate` sie braucht; `_wra_wrapper.py` holt sie von dort) |
| `_wrapper_nav_calc` (R `.wrapper_nav_calc`), `_nav_raw` (Tage und Anteilswerte ohne Kopie der `attrs`) | `_sim_wrapper.py` |

`.par_lapply(X, FUN, cores)` wird zu
`simlev._r.parallel.par_lapply(X, FUN, cores)` und rechnet wie R mit Fork
(siehe [Parallelität](#parallelität-cores)).

## Parallelität (`cores`)

`par_lapply` in `simlev/_r/parallel.py` ist die einzige Stelle, die parallel
rechnet; `bootstrap`, `bootstrap_study`, `param_search` (auch über
`overfit_walk_forward`/`param_bootstrap`), `sensitivity_grid`,
`sensitivity_rebalancing`, `planning_lumpsum_vs_dca` und `sensitivity_leverage` rufen
sie auf. Sie bildet `parallel::mclapply(mc.preschedule = FALSE, mc.set.seed =
FALSE)` nach (Verhalten in R 4.3.3). R bündelt die
Einheiten in Pakete (ein Fork je Paket; seit 1.6.4 bei fester Zahl wie bei `"auto"` höchstens `2 × c` Pakete über
`.par_auto_fork`, bis dahin `mclapply` mit höchstens `4 × cores` Paketen) mit denselben Ergebnissen und demselben
Zufallszustand; Ausgaben, Warnungen und Fehler erscheinen dort wie mit `cores = 1`.

- `cores` wird wie in `mclapply` ganzzahlig abgeschnitten; unter zwei Kernen
  oder mit höchstens einem Element ist es `lapply`.
- Jede Einheit läuft als parallele Einheit (`simlev._ils_lib.in_unit`): Der globale Zufallszustand ist
  darin gesperrt, auch bei `cores = 1`; zufällige Einheiten bekommen ihren Strom als Argument.
  Ergebnisse in Eingangsreihenfolge, gleich für jedes `cores`.
- Kinder über `multiprocessing` mit Kontext `"fork"`, je Kern ein Prozess mit
  dynamischer Zuteilung (wie `mc.preschedule = FALSE`); die Arbeitsfunktion
  liegt vor dem Fork in `_JOB`, an die Kinder gehen nur Indizes, zurück
  gepickelte Ergebnisse. Nicht pickelbare Ergebnisse (etwa mit Closures)
  rechnet der Elternprozess selbst nach, mit demselben Zufallszustand.
- `sys.stdout`/`sys.stderr` und Warnungen eines Kinds werden eingefangen und im
  Elternprozess in Einheitenreihenfolge wiedergegeben (seit 1.6.4, auch bei fester Zahl: derselbe
  Weg `_forked` wie `"auto"`, nur ohne Messung; bis dahin gingen Warnungen bei fester Zahl verloren); beim ersten
  Fehler (in Einheitenreihenfolge) erscheinen die Ausgaben der Einheiten davor, dann wird der Fehler geworfen (wie bei
  `cores = 1`; R ebenso seit 1.6.4, bis dahin bei fester Zahl ein `try-error`-Element).
- Ohne Fork (Windows, macOS) rechnet `par_lapply` nacheinander wie mit `cores = 1`. Python ≥ 3.12 warnt bei
  `fork()` mit laufenden Threads (BLAS) mit einer `DeprecationWarning`, die die Standardfilter nicht zeigen.

**`cores = "auto"` (Standard seit 1.6.4):** `par_lapply` ruft `_auto`. Die ersten
Einheiten laufen nacheinander im Elternprozess, bis die Startzeit eines weiteren Laufs vergangen ist
(`_gpa_lib.par_probe`, mindestens zwei Einheiten); dann wählt der Planer im Kern (`sl_par_plan`, `core/slc_gpa_prep.cpp`,
gleiche Regel wie R und Julia) Läufe und Kern-Threads je Lauf aus der Zahl der freien Prozessoren (Prozessoren minus
andere laufende Prozesse; ohne die mit niedrigerer Priorität, also größerem `nice`), dem freien Speicher, der gemessenen Rechenzeit je Einheit, der Ergebnisgröße und den
gemessenen Startkosten (Konstanten im Kern; Fork-Kosten wachsen mit dem Speicher des eigenen Prozesses). Bei c > 1
schneidet `_forked(record=True)` im Kind auch die Warnungen und Änderungen der Warnungsfilter mit; der Elternprozess
gibt sie in Elementreihenfolge über `warnings.warn_explicit` mit dem Register des auslösenden Moduls wieder, so dass
Ausgaben, Warnungen und Fehler wie bei `cores = 1` erscheinen. Testschalter (nicht öffentlich): `SIMLEV_TEST_RUNNING`
(Zahl der laufenden Prozesse) und die Argumente von `_gpa_lib.par_plan` (Zahl der Prozessoren, Speicher, Last).

**Regeln für neue Module (Prozess-Sicherheit):**

1. Parallel nur über `par_lapply`, nie eigene Prozesse, Threads oder Pools.
2. Eine Einheit darf sich nicht auf Änderungen verlassen, die eine andere
   Einheit oder der Elternprozess während der Rechnung macht: Globale Zustände,
   Caches und Closures sind im Kind Kopien; was eine Einheit dort ändert, geht
   verloren (wie im Fork in R; dort sehen es seit dem Bündeln höchstens die
   folgenden Einheiten desselben Pakets). Ergebnisse gehören in den Rückgabewert.
3. Rückgabewerte müssen pickelbar sein, wenn es schnell gehen soll (sonst
   rechnet der Elternprozess die Einheit nach). numpy-, pandas- und
   `RList`-Objekte kommen bitgleich zurück (NA mit Nutzlast 1954, -0).
4. Ausgaben nur über `sys.stdout`/`sys.stderr` (zur Laufzeit nachschlagen,
   nicht beim Import binden), Meldungen über die `_message`-Helfer; direkte
   Schreibzugriffe auf die Dateideskriptoren 1/2 fängt `par_lapply` nicht ein.
5. Zufall in einer Einheit nur über den mitgegebenen `Stream` (`simlev._gzu_lib`), nie über den
   globalen Zustand (siehe [Zufall](#zufall)).
6. Eine neue Funktion mit `cores` braucht Referenzfälle mit `cores = 1` und
   `cores = 2` (wie `sg_cores1_rng`/`sg_cores2_rng` in `tests/gleichlauf/faelle/forschung.jsonl.gz`).

## Zuordnung R-Datei → Python-Modul

| R-Quelle | Python |
|---|---|
| `sim_simulation.R`, `sim_utils.R` | `_sim_simulation.py` (Einstieg `simulation()`, Engine `_simulation_flat()`), `_sim_dates.py` (Numerik aus `_r/rnum.py`) |
| `sim_blocks.R` | `_sim_blocks.py, _ueb_sim_blocks.py` (Bausteine, Übersetzer `_sim_from_blocks`, `sim_args` und Pfade der Aufrufer: `_sim_args_set`, `_sim_check_names`, `_sim_call`) |
| `sim_base.R` | `_sim_base.py` |
| `sim_validate.R`, `sim_prepare.R` | `_sim_phases.py` |
| `sim_engine.R` | `_sim_engine.py` (Phasen 4 und 5 über den C++-Kern `core/slk_sim_engine.h`) |
| `sim_evaluate.R` | `_sim_evaluate.py` |
| `b_sim.cpp` (Kerne `core/slk_sim_engine.h`, `slk_sim_prepare.h`, `slk_sim_evaluate.h`, `slk_sim_tariff.h`) | Hülle `src/_ext_sim.cpp` in `simlev._ext`, aufgerufen aus `_sim_engine.py` (siehe [C-Erweiterung](#c-erweiterung)) |
| `sim_asset_config.R`, `sim_strategy.R` | `_sim_config.py` |
| `wra_wrapper.R` (Fonds-Wrapper, seit 0.10.0) | `_wra_wrapper.py` (`wrapper_config`, `wrapper_nav`, `SimLevWrapperConfig`, `SimLevWrapperNav`; Engine-Schicht, rechnet mit `simulation()`) |
| `sim_compute_rebal_trigger.R` | `_sim_trigger.py` |
| `sim_tax_tariff.R`, `inst/extdata/steuertarif_<VZ>.csv` (2000 bis 2026, `steuertarif.csv` = Kopie der neuesten) | `_sim_tax_tariff.py`, `data/steuertarif_<VZ>.csv` (gleiche Dateien) |
| `print`/`summary` von `SimLevResult` | `_sim_result.py` |
| `dsh_plot_dashboard.R` | `_dsh_dashboard.py` (Daten und Panels; R-Farbnamen in `data/r_colors.csv`) |
| Grafik (ohne R-Datei; R zeichnet mit Basisgrafik) | `_iau_svg.py` (`SimLevPlot`, plot-API, alle SVG-Zeichenbausteine) |
| `kon_data_prep.R` | `_kon_data_prep.py` |
| `kon_backcast.R` | `_kon_backcast.py` |
| `idx_bonds.R` | `_idx_bonds.py` |
| `ind_signals.R`; `.roll_mean_core`, `.roll_cov_core` aus `b_gfe.cpp` | `_ind_signals.py`, `_gfe_signals_core.py` |
| `ind_indicators.R`, `indicators_spec.R` (erzeugt); Kern `b_ind.cpp` (seit 1.6.6) | `_ind_indicators.py`, `_indicators_spec.py` (erzeugt; Kern `src/_ext_ind.cpp`) |
| `boo_bootstrap.R` (Kerne `.sl_boot_*` in der C-Bibliothek) | `_boo_bootstrap.py` (`simlev._boo_lib_models.boot_*`) |
| `boo_ms_garch.R` (Kern `.sl_ms_garch_fit` in der C-Bibliothek) | `_boo_ms_garch.py` (`simlev._kon_lib_models`) |
| `ent_withdrawal.R`, `b_ent.cpp` | `_ent_withdrawal.py`, `_ent_withdrawal_core.py` |
| `abh_dependence.R`; `.kendall_tau_core`, `.quantile_reg_core`, `.hmm_em_core` aus `b_abh.cpp` und `b_reg.cpp`; DCC in der C-Bibliothek | `_abh_dependence.py`, `_abh_dependence_core.py` (Hüllen um `simlev._ext`) |
| `reg_regimes.R` | `_reg_regimes.py` |
| `por_scenarios.R` | `_por_scenarios.py` |
| `por_optimize.R`; `.proj_box_simplex`, `.qp_box_simplex`, `.min_cvar_core` aus `b_por.cpp` | `_por_optimize.py`, `_por_optimize_core.py` |
| `tak_tactical.R` | `_tak_tactical.py` |
| `aus_deep_analysis.R` | `_aus_deep_analysis.py` |
| `pla_planning.R` | `_pla_planning.py` |
| `ind_analysis_tests.R` | `_ind_analysis_tests.py` |
| `ueb_overfitting.R` | `_ueb_overfitting.py` |
| `ueb_param_search.R` | `_ueb_param_search.py` |
| `stu_sensitivity.R` | `_stu_sensitivity.py` |
| R-Grundfunktionen (R 4.3.3) | `_r/`: `rnum.py` (unterste Schicht: `NA_REAL`, long-double-Summen, `R_pow`), `rformat.py` (Hülle über `fmt.py` für Runden und `formatReal`; `sprintf` für die Engine), `parallel.py` (`.par_lapply`, siehe [Parallelität](#parallelität-cores)), `stats.py` (Sammelmodul der Themen `stats_sort.py`, `stats_cor.py`, `stats_smooth.py`, `stats_optim.py`, `stats_models.py`, `stats_cluster.py`), `linalg.py` (`outer`, `diag`, `isSymmetric`), `base.py`, `libm.py`, `fmt.py`, `_collate.py`, `rlist.py`, `rexpr.py`, `env.py`; Herkunft in [`COPYRIGHTS.md`](COPYRIGHTS.md) |
| C-Bibliothek slc (`core/slc*.cpp`) | `_gzu_lib.py` (Zufall, `simlev_seed`, Verteilungen), `_gla_lib_linalg.py`, `_gop_lib_opt.py`, `_kon_lib_models.py` (Hüllen um `simlev._ext`) |

Die `.Call`-Hüllen (`r/R/ent_cores.R`, `r/src/init.cpp`, `r/src/simlev_capi.h`)
haben kein Gegenstück. Ein
Python-Modul je R-Datei (Ausnahmen: die Engine-Phasen, siehe
[Aufbau der Engine](#aufbau-der-engine), und die stats-Interna, siehe
[stats-Interna](#stats-interna)); C++-Kerne stehen in `simlev/_<name>_core.py`.
Öffentliche Funktionen stehen in `__all__` des Moduls und werden in
`simlev/__init__.py` exportiert (seit 1.8.0 sind `bootstrap`, `backcast` und
`param_search` dort nur die Funktionen, kein aufrufbares Modul mehr); `result_analysis` steht in
den Teilen von `deep_analysis`.

## stats-Interna

`simlev/_r/stats.py` ist das Sammelmodul: Es bietet alle Namen der
Themenmodule wieder an, damit `from simlev._r.stats import …` und
`simlev._r.stats.<name>` gültig bleiben (von den internen Namen nutzt nur
`tests/werkzeuge/gleichlauf/approx_fuzz.R` `_rmean` über `stats`, RExpr `sort_partial`; die Module
importieren `_warn` direkt aus `stats_sort`). Neue Funktionen kommen in das passende Themenmodul (mit
`__all__` und `quiet_fp` am Modulende) und werden in `stats.py` ergänzt. Die
Julia-Dateien heißen gleich und gehören alle zum Untermodul `RStats`.

| Python (`simlev/_r/`) | Julia (`julia/src/r/`) | Inhalt |
|---|---|---|
| `stats.py` | `stats.jl` | Sammelmodul bzw. Modulkopf `RStats` mit Exporten und `include`s |
| `stats_sort.py` | `stats_sort.jl` | Hilfen, `order`, `sort`, `rank`, `cut`, partielle Sortierung, `quantile`, `median`; nur Julia `rle`, `tabulate`, `findInterval` (seit 1.6.1; `complete_cases`, `weighted_mean` in beiden entfallen, ohne Aufrufer) |
| `stats_cor.py` | `stats_cor.jl` | `cor`, `cov`, `var`, `sd`, `cov2cor`, `scale` (cov.c) |
| `stats_smooth.py` | `stats_smooth.jl` | `approx`, `filter`; nur Julia `approxfun` (seit 1.6.1) (seit 1.0.0 ohne `fft`, `bw_nrd0`, `density`, `smooth_spline`) |
| `stats_optim.py` | `r/pz_irn_rstats.jl` | `optimize` (seit 1.0.0 ohne `optim`, `optimhess`, `nlminb`; seit 1.5.2 ohne `uniroot`) |
| `stats_models.py` | `stats_models.jl` | `coef`, `fitted`, `residuals`, `p_adjust`; nur Julia `ecdf`, `ave`, `aggregate` (seit 1.6.1; seit 1.0.0 ohne `lm`, `glm`, `poly`, `summary_lm`, `predict`, `t_test`) |
| `stats_cluster.py` | `r/pz_irn_rstats.jl` | `dist`, `as_dist`, `dist_as_matrix`, `hclust` |

Importrichtung (ohne Kreise): `stats_sort` ← `stats_cor`, `stats_sort` ← `stats_smooth` ←
`stats_models`; `stats_optim` und `stats_cluster` brauchen nur `stats_sort`.

## Engine (`simulation()`)

Dieser Abschnitt gilt für `simulation()` und alles, was daran hängt
(`_sim_simulation.py`, `_sim_base.py`, `_sim_phases.py`, `_sim_engine.py`,
`_sim_evaluate.py`, `_sim_dates.py`, `_sim_config.py`, `_sim_trigger.py`,
`_sim_result.py`, `_sim_tax_tariff.py`, `_sim_blocks.py`, `_wra_wrapper.py`, `_dsh_dashboard.py`), und für Module, die die
Engine aufrufen oder ihre Helfer verwenden.

**Fonds-Wrapper (`_wra_wrapper.py`, seit 0.10.0).** `_sim_check_inputs` rechnet nach der Prüfung der
Datumsspalte je Wrapper-Asset den Anteilswert mit `_wrapper_nav_calc` aus den normalisierten Daten
(ein `_Frame`; `simulation()` nimmt ihn über `_to_frame` als Kopie an) und hängt ihn als Kursspalte an;
`cfg["no_split"]` nimmt die Wrapper von den Splits aus, `cfg["wrappers"]` (nur mit `details`) wird
`result.wrappers`. Die innere Rechnung sichert `_sim_base._FEE` (R `.fee_env`) und stellt ihn auch
nach einem Fehler wieder her; ihre Meldungen gibt ein Strom an Stelle von `sys.stderr` mit Präfix
weiter (je Meldung bis zum Zeilenende), ihre Warnungen werden gesammelt und mit Präfix neu
ausgegeben, Fehler als `ValueError` mit Präfix. `SimLevWrapperNav` ist ein `DataFrame`; jede Auswahl daraus ist ein
gewöhnlicher `pandas.DataFrame` ohne `attrs` (`_constructor = pd.DataFrame`; die `attrs` `inner` und
`wrapper` stehen in einem `_NavAttrs`, das bei der Weitergabe durch pandas, `copy.deepcopy`, ein
leeres `dict` ergibt; R `[.SimLevWrapperNav`). Die Engine liest Tage und Werte über
`_nav_raw`.

### Aufbau der Engine

Die Engine ist wie in R und Julia nach Phasen auf Dateien verteilt:

| Python | R | Julia | Inhalt |
|---|---|---|---|
| `_sim_blocks.py, _ueb_sim_blocks.py, _pla_sim_blocks.py` | `sim_blocks.R` | `sim_blocks.jl, ueb_sim_blocks.jl, pla_sim_blocks.jl` | Bausteine `sim_costs()`, `dca_plan()`, `rebalance_plan()`, `split_rule()`, `tax_profile()`, `income_rate()`, `income_tariff()`, `harvest_rule()`, `funds_costs()` mit Prüfung und Druck; `_sim_from_blocks` übersetzt sie in die flachen Engine-Argumente; `_sim_args_set` setzt `sim_args` und Pfade wie `"dca.value"` der Aufrufer |
| `_sim_simulation.py` | `sim_simulation.R` | `sim_simulation.jl` (Kopf, `include`s), `sim_evaluate.jl` (`simulation`, `_simulation_flat`) | Einstieg `simulation()` (Bausteine) und Engine `_simulation_flat()` (flache Argumente); bietet die öffentlichen Helfer und `_as_date`, `_r_class_name` weiter an |
| `_sim_base.py` | `sim_base.R` | `sim_simulation.jl` | Ausgabe- und Datumshilfen, Spaltendaten (`_Frame`), Gebühren, Termine und Flags, Handels- und Steuerfunktionen, Tarifweg, Jahreswechsel, Kennzahlen (`_xirr_rate`, Schiefe, Wölbung) |
| `_sim_phases.py` | `sim_validate.R`, `sim_prepare.R` | `sim_phases.jl` | Phase 1 `_sim_check_inputs`, Phase 2 `_sim_prepare_data`, `_sim_build_state`, `_sim_build_calendar`, `_sim_init_weights`, `_sim_build_schedule` |
| `_sim_engine.py` | `sim_engine.R` | `sim_engine.jl` | Phasen 4 und 5 über den gemeinsamen C++-Kern (`core/slk_sim_engine.h`, Vorbereitung `core/slk_sim_prepare.h`): Tagesschleife und Abschluss des letzten Jahres (Eingabe `_sim_engine_input`, Abschluss `_sim_engine_finish`); die Texte der Warnungen, `details`-Ausgaben und Abbrüche setzt `_sim_engine_signal` |
| `_sim_evaluate.py` | `sim_evaluate.R` | `sim_evaluate.jl` | Phase 6 `_sim_compact_trades`, `_sim_returns`, `_sim_risk_stats`, `_sim_undefined_metrics`, `_sim_result` |

`simulation()` steht in Python in `_sim_simulation.py` (in Julia in `sim_evaluate.jl`),
weil `_sim_simulation.py` alle Phasenmodule einbindet und diese ihrerseits
`_sim_base.py` nutzen; so gibt es keine Kreisimporte.


### Stand

- Die Engine-Fälle (bis 1.4.0 `cases` 55/55 und `extra` 35/35) sind bitgleich (seit 0.10.0 ohne die 15 Fälle des Fondsmodus),
  einschließlich Druckausgabe und `details = TRUE`
  (`python3 tests/werkzeuge/gleichlauf/vergleich.py [Pfade] [-k id] [-v]`).
- Zusätzlich frisch erzeugte Fälle (300 Zufallsfälle, Seed 777 bzw. 999,
  jeweils mit den festen Fällen des Generators): `engine_faelle.R` und
  `engine_stress.R` ergeben 669/669. Die neuen Argumente (order_fee, dca_fee,
  church_tax, harvest_*, taxable_income, tax_tariff) wurden zusätzlich in
  750 Fällen voll verglichen.
- Diese Zahlen beschreiben den Stand vor 1.0.0. Der Gleichlauf
  (`tests/werkzeuge/gleichlauf/run.py --full`) ergab am 27.10.2026 Engine 1.182/1.182 und Module
  4.260/4.260. Seit 1.4.2 prüfen die Szenarien und Tabellen in `tests/` (siehe [Tests](#tests)).

### Abbildung der Engine-Objekte

| R | Python |
|---|---|
| `SimLevResult` (benannte Liste) | `simlev.SimLevResult(RList)`: `res["worth"]` und `res.worth`; Elemente in R-Reihenfolge |
| numerischer Vektor | `numpy.ndarray` (float64) |
| `Date`-Vektor | `numpy.ndarray` `datetime64[D]` |
| benannter Vektor (`buys`, `sells`) | `pandas.Series` mit Assetnamen als Index |
| Liste ohne Klasse (`statistics`, `tax_report`, `report$A`, `next_year`) | `dict` |
| `data.frame` (`undefined_metrics`, `tariff_years`, `open_lots$A$lots`) | `pandas.DataFrame` |
| `NULL` (z. B. `open_lots` ohne Steuern, `order_fee` nicht gesetzt) | `None`; ein Element, das R weglässt, fehlt auch im dict |
| `asset_config`, `strategy`, `SimLevTaxTariff`, `summary.SimLevResult` | `AssetConfig`, `Strategy`, `SimLevTaxTariff`, `SimLevSummary` (alle `RList`; `format()` liefert genau die R-Druckausgabe) |
| `attr(data, "filled")` | `data.attrs["filled"]`: bool-`DataFrame`, eine Spalte je Kursreihe (wie in `series_align`) |

- Python-`int` zählt als R-`double`. `_r_class_name()` in `_sim_base.py` (über `engine` erreichbar)
  liefert für Meldungen den Klassennamen wie `class(x)[1]`.
- `res.trades` gibt es nur in Python (Lots, Verkäufe, Steuer- und
  Gebührenbuchungen je Asset). In R gibt es kein Gegenstück, die
  Golden-Vergleiche lassen es aus.
- `match.arg` mit typografischen Anführungszeichen:
  `_ipr_pruefen._match_arg(value, choices, argname)`; `pmatch` liegt in
  `_ipr_pruefen._pmatch`.
- `summary(res)` druckt nicht, sondern gibt `SimLevSummary` zurück.
  `print(res)` bzw. `res.print()` druckt.

### Argumente: angegeben oder nicht

R prüft an mehreren Stellen `missing(arg)`. In der Engine haben solche
Argumente als Standardwert `_Default(wert)`. `_unwrap()` liefert den Wert,
und `given` hält fest, welche Argumente ausdrücklich angegeben wurden.

### R-Numerik der Engine: `simlev/_r/rnum.py`, `simlev/_r/rformat.py`

Die Engine nutzt bewusst `_r.rnum` und `_r.rformat` direkt (nicht die
R-Namen aus `_r.base` bzw. `_r.fmt`). In `rnum.py` stehen die Summen
(`r_sum`, `r_mean` mit Korrekturdurchlauf, `r_mean_int`, `r_cumsum`,
`r_prod`, `r_cumprod`, `r_cummax`, `r_var`, `r_sd`, `r_median`,
`r_rowsums`, `r_colsums`, `r_rowmeans`, `r_colmeans`; alle über die C-Kerne
`core/slc_g*_rbase*.cpp`) und `r_pow` (`core/slc_gnu_rbase_num.cpp`, seit 1.3.0), in
`rformat.py` Runden und Textausgabe (seit 1.5.2 rechnen Runden und `formatReal` die Funktionen
aus `fmt.py`; nur `r_sprintf` ist eine eigene, skalare Fassung):

- Runden: `r_round` (fround.c, R ≥ 4), `r_signif` (fprec.c).
- Formatieren: `r_format(x, digits, nsmall, big_mark, scientific, width)`
  (formatReal, gibt eine Liste zurück), `r_format1`, `r_as_character`
  (15 Stellen, Drop0), `r_deparse`, `r_sprintf(fmt, *args)`. Die letzte
  Funktion unterstützt `%*.*f`; NA, Inf und -Inf werden wie in R als `%s`
  mit `"NA"`, `"Inf"` bzw. `"-Inf"` ausgegeben.

`_kon_util.py` (`from_days`, `fmt_date`) und `_sim_dates.py` (`year_of`) rechnen mit Tageszahlen ab 1970; R-`strptime` für `"%Y-%m-%d"` (Semantik von get_number)
rechnet der Kern `core/slc_gka_rbase_date.cpp` (`_gnu_data_prep._strptime_ymd`).

### Öffentliche Engine-Helfer für andere Module

`simulation`, `xirr_rate` / `_xirr_rate`, `calculate_dates_flags`,
`_apply_spread`, `create_strategy`, `asset_config` (sowie `strategy_add_asset`,
`strategy_update_asset`, `strategy_remove_asset`, `strategy_validate`),
`rebalance_trigger` und `tax_tariff`. Dazu kommen die
Dashboard-Daten `_dsh_dashboard._dashboard_returns(res)` (wie
`.dashboard_returns`).

### Grafik

`plot_dashboard` bzw. `res.plot()` zeichnet wie die Julia-Fassung ohne
Zusatzpaket als SVG und gibt ein `simlev.SimLevPlot` zurück (R: invisible
NULL): Felder `svg`, `data` (`dict[str, DataFrame]`, die dargestellten
Werte je Panel, nicht ausgedünnt und unskaliert), `source` (das
Eingabeobjekt) und `kind` (dessen Klasse). Python und Julia schreiben
dasselbe SVG und dieselben `data`. Gleich wie in R sind Prüfungen,
Meldungen, alle Beschriftungstexte, Monatsrenditen, rollierende Renditen und
Korrelationen sowie die Farben der Vergleichstabelle. Abgeglichen wurde das über einen
`trace()`-Mitschnitt in R. Schriftgrößen und Ränder sind dagegen nur
angenähert. R-Farbnamen stehen in `simlev/data/r_colors.csv`
(`grDevices::colors()`).

Alle Zeichenbausteine stehen im Grafikmodul `simlev/_iau_svg.py`, dem
Gegenstück zu `julia/src/iau_svg.jl`: gleiche Gliederung, gleiche Namen
(Julias `name!` heißt in Python `name`). Die Module enthalten nur ihre
Zeichenfunktionen (`_plot_*`, `plot_SimLev*`) mit der Datenaufbereitung
und holen die Bausteine mit `from ._iau_svg import …`; `_dsh_dashboard.py` hat die
Dashboard-Daten und die Panels. Abschnitte von `_iau_svg.py`:

1. Grafikobjekt `SimLevPlot`.
2. Einheitliche Grafik-API: `_plot_method`, `_check_svg_file`,
   `_write_svg`, `_warn_unknown_kw`.
3. Gemeinsame Hilfen: `_esc` (Textschutz aller Stile), `r_pretty`,
   Farben (`_col2rgba`, `_svgcol`, `_alpha` …), Datumshilfen
   (`_MONATE_KURZ`, `_ym`, `_days_from_civil`, `_to_days`, `_fmt_day`).
4. bis 9. je ein Grafikstil; ein Präfix je Stil, damit gleichnamige
   Bausteine mit anderem Aussehen nicht verwechselt werden:

| Abschnitt | Präfix | Bausteine (Auswahl) | Grafiken |
|---|---|---|---|
| 4. Stil Dashboard | – | `_Canvas`, `_Panel`, `_text`, `_line`, `_rect`, `_polyline`, `_area`, `_frame`, `_date_ticks`, `_yaxis` | `plot_dashboard`, `plot(<SimLevResult>)` |
| 5. Stil Analysegrafiken | `_ana_` | `_AnaSvg`, `_AnaPanel`, `_ana_panel`, `_ana_lines`, `_ana_hline`, `_ana_rect`, `_ana_text`, `_ana_points`, `_ana_legend`, `_ana_ramp`, `_ana_svg_done`, `_ana_year_ticks` | deep_analysis, analysis_tests (Signal, Heatmap), planning |
| 6. Stil Rastergrafiken | `_grid_` | `_GridBox`, `_grid_svg`, `_grid_axes`, `_grid_lines`, `_grid_bars`, `_grid_scatter`, `_grid_hline`, `_grid_legend`, `_grid_ticks` | dependence (Abhängigkeit, Tail-Regression, CoVaR), regimes |
| 7. Stil Ergebnisgrafiken | `_res_` | `_ResFig`, `_ResPanel`, `_res_fig`, `_res_panel`, `_res_line`, `_res_points`, `_res_rect`, `_res_vline`, `_res_hline`, `_res_abline`, `_res_legend`, `_res_ramp`, `_res_finish` | overfitting (PBO, Walk-Forward), param_search, sensitivity |
| 8. Stil Rückrechnung | `_bc_` | `_bc_doc`, `_bc_panel`, `_bc_esc` (ohne `"`) | backcast |
| 9. Stil Allokationsgrafiken | `_alloc_` | `_alloc_ticks`, `_alloc_c`, `_alloc_ramp` | optimize (Gewichte, Effizienzgrenze), tactical (Zielgewichte) |

10. Zahlen wie in Julia (nur Python): `_jl_str`, `_jl_round`,
    `_jl_round_sig`, `_jl_pow`, `_jl_log10`, `_jl_range`, `_jl_min`/
    `_jl_max`, `_jl_minimum`/`_jl_maximum`, `_jl_fmt`, `_jl_unique`,
    `_jl_sort_levels` …, die Julias Base-Funktionen beim Schreiben der
    Zahlen genau nachbilden.

Die Grafiken von withdrawal und bootstrap entstehen direkt in der
Zeichenfunktion.
Ein neuer Baustein kommt in den Abschnitt seines Stils (mit dessen Präfix)
und zugleich nach `julia/src/iau_svg.jl`.

## Referenzfälle und Prüfung

Die Referenzfälle liegen seit 1.4.1 im Ordner `tests/` des Repositorys (Katalog
[`tests/README.md`](../tests/README.md)); frische Fälle erzeugt und vergleicht die
Gleichlaufprüfung.

Die Engine prüfen die Szenarien und Tabellen in `tests/<gruppe>/faelle/engine.jsonl.gz` (seit 1.4.2; die
Zufallsfälle im Engine-Format nur noch im Gleichlauf, `tests/werkzeuge/zufall`)
(`tests/werkzeuge/gleichlauf/vergleich.py`, `tests/gleichlauf/test_gleichlauf.py`; siehe
[Engine](#engine-simulation)). Alle übrigen Funktionen und die
R-Interna prüfen Referenzfälle unter `tests/<gruppe>/faelle/<bereich>.jsonl.gz`.

- Je Modul gibt es einen Generator `tests/gleichlauf/erzeugen/<bereich>.R`, der
  `tests/gleichlauf/erzeugen/ref_tools.R` lädt. Aufruf aus der Repo-Wurzel:

  ``` bash
  LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek mit SimLev> Rscript tests/gleichlauf/erzeugen/<bereich>.R
  ```

  `ref_init()` leert den Zielordner, jeder `ref_case()` schreibt
  `tests/<gruppe>/faelle/<bereich>.jsonl.gz` (eine Zeile je Fall) mit Eingaben, R-Code, Python-Code,
  Julia-Code (Feld `jl`, für die Julia-Fassung), Ergebnis,
  Konsolenausgabe, Druckausgabe, Warnungen bzw. Fehlermeldung (Format in
  `tests/README.md`). Beispiel:

  ``` r
  source("tests/gleichlauf/erzeugen/ref_tools.R"); ref_init("signals")
  set.seed(1); px <- 100 * cumprod(1 + rnorm(300, 0, 0.01))
  ref_case("sma1", r = "signal_sma(px, 20)",
           py = "result = simlev.signal_sma(px, 20)",
           jl = "result = signal_sma(px, 20)", inputs = list(px = px))
  ref_done()
  ```

- Fälle decken typische Aufrufe, alle Argumentvarianten und die Randfälle
  aus `tests/run.R` ab, auch Fehler- und Warnpfade. Zufallsabhängige
  Fälle setzen den Startwert in allen Codes (seit 1.0.0 `simlev_seed(5)` ↔
  `simlev.simlev_seed(5)` ↔ `simlev_seed(5)` in Julia, oder `seed = 5` am Aufruf). R's
  `set.seed` dient nur noch zum Erzeugen gespeicherter Eingaben im R-Generator.
- Dateien klein halten (Eingaben höchstens etwa 2.000 Zeilen, nur so viele
  Pfade wie nötig).
- Prüfen:

  ``` bash
  python3 tests/werkzeuge/gleichlauf/vergleich.py [datei.jsonl.gz ...] [-k id] [-v]
  python3 -m pytest tests/gleichlauf/test_gleichlauf.py -k <modul>
  ```

  `tests/lib/reftree.py` lädt einen Fall, führt den Python-Code aus und
  vergleicht Ergebnis, Ausgaben, Warnungen und Fehlermeldung bitgenau.
- Engine: `tests/werkzeuge/gleichlauf/vergleich.py` vergleicht Golden-Fälle (`.json`/`.json.gz`)
  in einem oder mehreren Ordnern. Frische Fälle erzeugen
  `Rscript tests/werkzeuge/zufall/engine_faelle.R <ziel> N SEED` bzw. `engine_stress.R`; das
  Ziel liegt **außerhalb des Repos** (z. B. in einem temporären Ordner),
  danach `tests/werkzeuge/gleichlauf/vergleich.py` aufrufen.

Nach jeder Änderung an der Rechenlogik läuft die Gleichlaufprüfung
(`tests/werkzeuge/gleichlauf/run.py --quick`, vor einer neuen Version `--full`); alle Fälle müssen in Python
und Julia bitgleich zu R sein. Sie vergleicht alle Fälle der Generatoren, die Tests (`tests/` (pytest)) die Auswahl im Katalog.

Was ein Referenzfall bitgleich prüft, steht nicht noch einmal als Test in
`tests/`. Die
Tests in `tests/` prüfen, was kein Fall abdeckt: Eigenschaften und
Handrechnungen auf eigenen Daten, Fehlerklassen, Warnungen, Dateien,
Grafiken und Schalter.

## Eingefrorene Schnittstelle

Die öffentliche Schnittstelle ist in `tests/schnittstelle/frozen/py.json`
festgehalten (seit 0.9.0): je Funktion aus `simlev.__all__` und je Methode
`print`/`summary`/`plot` der Klassen mit `r_class` die Argumente in
Reihenfolge mit Art (`positional_or_keyword`, `keyword_only`, …) und
Standardwert als Text (`repr`), dazu die Namen der exportierten Klassen;
ohne Modul, Datei, Zeile und Datum. `tests/schnittstelle/test_api.py` ruft dafür den
Auszug `tests/schnittstelle/api_py.py --frozen-check` in einem eigenen Prozess
auf und nennt bei Abweichung jede Änderung (Funktion neu oder weg, Argument
neu, weg oder umsortiert, Art oder Standardwert geändert).

Eine gewollte Änderung der Schnittstelle wird bewusst neu festgeschrieben:
Eintrag oben in `tests/schnittstelle/CHANGES.md` (Datum, was sich ändert,
warum), dann aus der Repo-Wurzel `tests/schnittstelle/run.py --freeze`; das
schreibt `frozen/` für alle drei Sprachen neu und bricht ohne neuen Eintrag
ab. Einzelheiten in [`tests/schnittstelle/README.md`](../tests/schnittstelle/README.md).

## Schalter `SIMLEV_*`

Alle Umgebungsschalter liest (und setzt) `simlev/_r/env.py`; Paket,
Tests und Werkzeuge holen sie von dort. Ausnahme: `SIMLEV_THREADS` (Threads der elementweisen Kerne,
seit 1.6.0; seit 1.6.4 höchstens und ohne Angabe Zahl der Prozessoren, mindestens 1, mehr mit Hinweis begrenzt; in jedem
Kindprozess von `par_lapply` höchstens Prozessoren // Kinder)
liest `simlev/_gpa_lib.py` (`nthreads`) direkt.
Wann gelesen wird, bestimmt die aufrufende Stelle: `tests/lib/reftree.py` und
`tests/werkzeuge/gleichlauf/vergleich.py` beim Laden, `_collate` beim ersten Vergleich.

| Schalter | Zweck | Art |
|---|---|---|
| `SIMLEV_COLLATE` | Sortierung: `icu:<Locale>` (`icu:root` wie R unter C.UTF-8) oder `C` (Bytes); ohne Angabe nach `LC_ALL`/`LC_COLLATE`/`LANG` | Nutzer |
| `SIMLEV_ICU` | Pfad zur ICU-Bibliothek (`libicui18n`) | Nutzer |
| `SIMLEV_STRICT_ZERO` | `0`: −0 = +0 im Vergleich (`tests/lib/reftree.py`) | Prüfung |
| `SIMLEV_LOCPATH` | glibc-Locale-Ordner mit übersetzter Locale `de_DE.UTF-8` für den Test der Zahltexte unter deutscher Spracheinstellung (`tests/fehler/test_ausgabe_dashboard.py`, Eigenschaft A-10); ohne ihn übersprungen; nur Tests, nicht über die Schalterstelle gelesen | Prüfung |
| `SIMLEV_FAELLE_DIR` | anderer Ordner der Bereichsdateien für `tests/` (pytest) (seit 1.4.1; `SIMLEV_GOLDEN_DIR` und `SIMLEV_MODULE_DIR` entfallen seit 1.4.2) | Prüfung |

Seit 1.0.0 entfallen `SIMLEV_NO_EXT` (die C-Erweiterung ist Pflicht),
`SIMLEV_LAPACK` und `SIMLEV_R_SYS_TIME`.

`tests/lib/reftree.py` setzt `SIMLEV_COLLATE=icu:root`, falls nicht gesetzt (die
Referenzen entstanden unter C.UTF-8). Die Generatoren in `tests/gleichlauf/erzeugen/`
lesen eigene Schalter (u. a. `SIMLEV_FAELLE_DIR`, `SIMLEV_GEN_ALLE`, `SIMLEV_GEN_SUBSET`; siehe
`tests/README.md`).

## C-Erweiterung

**Pflicht seit 1.0.0.** `simlev._ext` enthält die C-Bibliothek slc (Zufall, Verteilungen,
lineare Algebra, Optimierer, Modelle, Bootstrap-Kerne) und die mit R geteilten Kerne der Engine,
FIFO, Steuer, Research und Entnahme. `setup.py` baut sie mit `optional=False`: Ohne C++-Compiler
scheitert die Installation mit der Meldung von setuptools. Reine Python-Kerne als Rückfall gibt es
nicht mehr (`SIMLEV_NO_EXT` entfällt); `_ueb_dependence_core.py`, `_por_optimize_core.py`,
`_gfe_signals_core.py` und `_ent_withdrawal_core.py` sind dünne Hüllen, die die Argumente wie R umwandeln
und `simlev._ext` rufen. Julia ruft seit 1.2.0 dieselben Kerne über die C-ABI-Hülle `core/cabi_*.cpp` per `ccall` auf
(vorher eigene Ports).

**Ort der Quellen (`core/`):** Kanonisch sind alle C-Quellen in `core/` (nur dort
ändern):

| Dateien in `core/` | Kopien | Hüllen |
|---|---|---|
| `slc*.cpp`, `slc*.h` (C-Bibliothek slc) | `r/src/`, `python/src/core/`, `julia/deps/core/` | R `r/src/b_*.cpp` (`.Call`, `R/*_slc*.R`), Python `src/_ext_*.cpp` (`simlev._gzu_lib*`), Julia `src/*_slib*.jl` (`ccall`) |
| seit 1.6.6 `slk_ind_core.h`, `indicator_ids.h` (erzeugt aus `indikatoren.tsv`), `slk_ind_roll.h`, `slk_ind_rec.h`, `slk_ind_stat.h` (seit 1.6.6), `slk_ind_mom.h`, `slk_ind_vol.h` (seit 1.6.6), `slk_ind_trend.h`, `slk_ind_state.h` (seit 1.6.6), `slk_ind_ehlers.h` (seit 1.6.6), `slk_ind_persist.h` (seit 1.6.6; Indikatorbibliothek) | `r/src/`, `python/src/core/`, `julia/deps/core/` | R `r/src/b_gka.cpp` und `r/src/b_ind.cpp` (`C_ind_mask`, `C_ind_run`), Python `src/_ext_gka.cpp`, `src/_ext_ind.cpp`, Julia `cabi_*.cpp` (`simlev_c_ind_mask`, `simlev_c_indicator`; `src/indicators.jl`, seit 1.6.6 auch `src/ind_indicators_ehlers.jl`, seit 1.6.6 `src/ind_indicators_persistence.jl`) |
| `slk_iho_core.h`, `slk_por_research.h`, `slk_ent_withdrawal.h`, `slk_sim_engine.h`, `slk_sim_prepare.h`, `slk_sim_evaluate.h`, `slk_sim_tariff.h`, seit 1.5.1 `slk_sim_wrapper.h` (geteilte Kerne) | `r/src/`, `python/src/core/`, `julia/deps/core/` (dort mit der C-ABI-Hülle `cabi_*.cpp`) | R `r/src/<kern>.cpp` (`.Call`, `R/ent_cores.R`), Python `src/_ext_abh.cpp`, `src/_ext_gfe.cpp`, `src/_ext_iba.cpp`, `src/_ext_pla.cpp`, `src/_ext_por.cpp`, `src/_ext_reg.cpp`, `src/_ext_sim.cpp`, `src/_ext_ueb.cpp`, `_ext_ent.cpp`, `_ext_sim.cpp` |

`core/sync.py --write` kopiert (nur geänderte Dateien) und entfernt veraltete Kopien;
`--check` vergleicht alle Kopien per SHA-256 (Ende 1 bei Abweichung) und läuft in jeder
Gleichlaufprüfung. Quellen und Kopfdateien der Erweiterung liest `setup.py` aus `src/core/dateien.tsv`, der Kopie
der Bau-Tabelle `core/dateien.tsv` (Bindungen `src/*.cpp` in der Reihenfolge der Spalte `platz`, danach die
Kerndateien mit `ziel_py`); `MANIFEST.in` erzeugt `core/sync.py --write` aus der Tabelle. Eine neue Datei in `src/`
oder `simlev/` braucht eine Zeile in der Tabelle.
Die Python-Hüllen binden die Kopien als `#include "core/<datei>"` ein. Beim Verschieben nach
`core/` (1.0.0) blieb der Maschinencode der R-Kerne gleich (Vergleich der Objektdateien Funktion
für Funktion). `garch_filter` (seit 1.0.0 ohne Aufrufer) ist aus `slk_por_research.h` und den
Hüllen entfernt; die Ergebnisse der übrigen Research-Kerne blieben bitgleich.

- **Aufbau der geteilten Kerne:** Rechnung in `core/slk_<bereich>_<thema>.h` ohne R- und
  Python-Header, Host über `simlev_host::NumVec`, `IntVec`, `NumMat` (Engine: `Obj` und die
  Zugriffe) und die Makros `SIMLEV_*` (`slk_iho_core.h`); R-Host `r/src/simlev_capi.h`,
  Python-Host `src/_ext_common.h` bzw. `_ext_sim.cpp`. Fehler: `SIMLEV_FAIL` → R `stop()`,
  Python `ValueError` (die Hülle setzt es in `WdError`, `QuantileRegError` um).
- **Hüllen:** nehmen Felder über das Buffer-Protokoll (numpy `float64`/`int32`, zusammenhängend),
  prüfen Typ, Länge und Beschreibbarkeit und melden unpassende Eingaben als `ValueError`
  (früher rechnete dann der reine Python-Kern).
- **Bau:** im Klon `rm -rf build && python3 setup.py build_ext --inplace` (legt `simlev/_ext*.so`
  ab), sonst `pip install .`. Gleitkomma wie R: `-O2 -fno-fast-math -ffp-contract=off`, alle
  Quellen C++ `-std=gnu++17` (seit 1.6.0, auch slc), dazu `-fstrict-overflow`, sofern der Compiler es
  kennt, und seit 1.6.1 `-Wa,-mbranches-within-32B-boundaries`, sofern der Assembler es kennt; MSVC
  `/O2 /fp:precise`. Jede Kerndatei bricht bei `-ffast-math` ab.
- **NaN-Nutzlast:** Treffen zwei NaN verschiedener Nutzlast aufeinander, wählt der Compiler die
  Operandenfolge. Das Makro `EXT_FAIL_IF` (Prüfung als unwahrscheinlich markiert, damit der Kern wie
  in R übersetzt wird) nutzten nur die mit 1.0.0 entfallenen Bootstrap-Hüllen; seit 1.6.3 ist es
  entfernt (der Gleichlauf ist ohne den Hinweis bitgleich). Die früheren Nachbildungen der
  Operandenfolge in den reinen Python-Kernen (`n_add` usw.) sind mit ihnen entfallen. Die
  gemeinsamen Hilfen der slc-Hüllen (`py_interrupted`, `ctx_init`, `finish`, Puffer) stehen seit
  1.6.3 einmal in `src/_ext_slc_hull.h`.
- **Neuen Kern hinzufügen:** Rechnung in `core/` (slc: Regeln in `core/README.md`; geteilter
  C++-Kern: `core/slk_<bereich>_<thema>.h` mit Host-Namen), `core/sync.py --write`, R-Hülle und
  Registrierung in `r/src/init.cpp`, Python-Hülle `src/_ext_<kern>.c(pp)` mit Methodentabelle (in
  `_ext_common.h` deklarieren, in `_ext.cpp` eintragen, in `setup.py` aufnehmen), Julia-Hülle per
  `ccall` (slc) bzw. eigener Port; Referenzfälle in `tests/gleichlauf/erzeugen/slc.R`.
- **Schichten:** `_ext` gehört zu Schicht 0.

## Zufall

Alle Ziehungen rechnet die C-Bibliothek (xoshiro256**, SplitMix64-Seeding, Ströme über Sprünge um
2^128); `simlev._gzu_lib` hält den globalen Zustand G (prozessweit, mit Sperre). Die
Regeln sind in R, Python und Julia gleich, damit die Ergebnisse bitgleich sind:

1. `simlev_seed(seed)` setzt G reproduzierbar (ganze Zahl, |seed| < 2^53); `simlev_seed()` und das
   Laden des Pakets setzen G aus Uhrzeit, Prozessnummer und Zähler.
2. `seed=None` an einer zufälligen Funktion zieht **genau einmal** k = `next_seed()` aus G und
   rechnet dann wie mit `seed=k` (`bootstrap`/`bootstrap_study` legen k unter `seed` ab).
3. `seed=s` lässt G unberührt; der Hauptstrom ist `Stream(s)` (`main_stream`), alle Ziehungen im
   Hauptprozess folgen der Reihenfolge des R-Codes Zeile für Zeile.
4. Funktionen mit `cores` geben Einheit i den Strom U_i = J^i(S_0) (`streams`, vor der Verteilung);
   das Ergebnis hängt nicht von `cores` oder `chunk_size` ab. In einer Einheit ist G gesperrt
   (`in_unit`, Fehler „interner Fehler: globaler Zufallszustand in paralleler Einheit“).
5. R's `set.seed`/`.Random.seed` wirken nicht; die Nachbildung von R's Zufall (`simlev._r.rng`,
   Exporte `set_seed`/`rng_kind`) und ihre C-Fassung `src/_rng_r.c` sind mit 1.0.0 entfallen.

## Tests

Die Tests stehen in `tests/` (siehe [Bauen, Abgleich der C-Quellen und
Tests](#bauen-abgleich-der-c-quellen-und-tests)): Python prüft die Gruppen `gleichlauf`, `fehler`,
`ausgabe` und `schnittstelle` mit `python3 -m pytest tests` bzw. `tests/<gruppe>` gegen die
Referenzfälle aus R. Dazu kommt die **Gleichlaufprüfung** `tests/werkzeuge/gleichlauf/run.py
[--quick | --full]`: Sie baut R, Python und Julia, prüft `core/sync.py --check`, erzeugt die
Referenzfälle mit dem aktuellen R neu und vergleicht Python und Julia streng dagegen.
Ausgenommen sind die Module, die entfallene R-Nachbildungen prüfen (`r_nmath`, `r_rng`,
`r_linalg`, `r_nlminb`, `rugarch`, `evd`, `imputets`) und in `r_stats` die Fälle der entfallenen
Funktionen.

## Schichten und Laden

Die Module gehören zu fünf Schichten:
0 R-Interna (`simlev/_r/`), 1 Daten und Strategie (die Teile von config, data_prep, backcast, bonds,
signals, trigger, `_sim_tax_tariff`, die Teile von dates; seit 1.8.0 je Bereich eine Datei `_<ber>_<name>.py`),
2 Engine (`_sim_simulation`, `_sim_*` einschließlich `_sim_blocks`, `_sim_result`), 3 Analysen (je Bereich ein
Teil mit seinem Kern), 4 Ausgabe (`_iau_svg`, `_dsh_dashboard`). Funktionen, die nur die Tests rufen, liegen je Bereich in
`_pz_<ber>.py` (Prüfzugang; `simlev._pz_<ber>` lädt beim ersten Zugriff). Kein Modul importiert eine höhere Schicht;
Ausnahmen sind vor allem die plot-Methoden der Analysen, die die
Grafikbausteine aus `_iau_svg` holen.

`import simlev` lädt die Analysemodule nicht: `__init__.py` nennt ihre
Namen in `_LAZY` und lädt ein Modul beim ersten Zugriff auf einen seiner
Namen (PEP 562, `__getattr__`/`__dir__`). `from simlev import X`,
`simlev.X`, `dir(simlev)` und `__all__` wirken wie zuvor. Ein neuer
öffentlicher Name eines Analysemoduls kommt in `_LAZY` und `__all__`.

## Codestil

- Deutsch in Docstrings und Meldungen wie im R-Paket; Docstrings mit
  kurzer Beschreibung und Argumentliste (aus `r/man/*.Rd` übernommen).
- Keine Abhängigkeiten außer numpy und pandas (auch nicht für Grafiken). Die C-Erweiterung ist
  Pflicht und braucht zum Bau nur einen C++-Compiler (C++17) und die Python-Header (keine
  numpy-Header).
