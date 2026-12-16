# Änderungen der eingefrorenen Schnittstelle (`tests/schnittstelle/frozen/`)

Jede Festschreibung von `frozen/` hat hier einen Eintrag, der neueste oben.
`tests/schnittstelle/run.py --freeze` schreibt `frozen/` nur, wenn der oberste
Eintrag neu ist (seine Überschrift steht noch nicht als `stand` in `frozen/`)
und diese Form hat:

```
## JJJJ-MM-TT – Titel
- Was: welche Funktionen, Argumente oder Standardwerte sich ändern
- Warum: Grund (Version, fachlicher Grund, Fehler)
```

Die Überschrift ohne `## ` wird als `stand` in alle drei Dateien geschrieben;
`run.py --check` meldet einen `stand`, der hier nicht steht.

## 2026-12-11 – 1.8: Sammelzugang research_vec entfällt (interne Ebene; Schnittstelle unverändert)
- Was: Interne Ebene: Der Sammelzugang `research_vec` (Kern `core/slk_iba_verteiler.h` mit den Unterverteilern, R `.research_vec`/`C_research_vec`, Python `research_vec`/`_ext.research_vec`, Julia `SignalsCore.research_vec`/`simlev_c_research_vec`) entfällt; jede der 156 Rechenarten hat eine eigene Kernfunktion im Research-Kopf ihres Bereichs und eine eigene Bindung je Sprache (`C_<ber>_<name>`, `<ber>_<name>`, `simlev_c_<ber>_<name>`; Belegung in `core/README.md`). Öffentliche Schnittstelle (R `NAMESPACE`, Python `simlev.__all__`, Julia `exports.jl`), Ergebnisse und Meldungstexte unverändert, auch „research_vec: Abmessungen passen nicht (op N)“.
- Warum: Stufenrichtung: Jede Hülle ruft nur noch die Bindung ihrer Rechenart, keine Kante mehr über einen gemeinsamen Verteiler in den Bereich IBA.

## 2026-12-10 – 1.8: Überlauf der Achsenteilung als Fehler des Kerns (Schnittstelle unverändert)
- Was: Achsenteilung `r_pretty` (Python `simlev._iau_svg.r_pretty`, Julia `SimLev.r_pretty`; genutzt von den SVG-Grafiken und dem Dashboard): Ist die Spannweite der Werte nicht darstellbar (etwa `r_pretty(-1e308, 1e308)`), bricht der Kern mit dem Text „r_pretty: Achsenteilung nicht möglich, die Spannweite der Werte ist nicht darstellbar (Überlauf).“ ab (Schlüssel `m.r_pretty` in `core/meldungen.tsv`). Python: `ValueError` statt `OverflowError("cannot convert float infinity to integer")`; Julia: Fehler statt der stillen Marken `[-Inf, NaN]`. R nutzt `pretty()` aus R und ist nicht betroffen. Signaturen, Standardwerte und Ergebnisse gültiger Eingaben unverändert.
- Warum: Gleiche Meldung in Python und Julia aus dem Kern (bisher je Sprache verschieden, in Julia ohne Meldung).

## 2026-12-01 – 1.8.0: Julia-Vertretermethode nach Ladefolge (attrs; Schnittstelle unverändert)
- Was: Eingefrorener Eintrag von Julia `attrs`: Argument `x` (Methode `attrs(@nospecialize(x))` in `r/types.jl`) statt `F` (Methode `attrs(F::ApproxFun)` in `r/stats_smooth.jl`); Methoden, Signaturen und Bindungen aller Module unverändert, R und Python unverändert.
- Warum: Von Methoden mit gleich vielen Argumenten hält der Stand seit 1.8.0 die zuerst geladene fest (Ladefolge aus `core/dateien.tsv`), nicht mehr die erste nach Dateinamen; so ändern Umbenennungen und Zerlegungen der Julia-Dateien (1.8.0: Hülle nach Bereichen) den Stand nicht.

## 2026-11-26 – 1.7.1: regime_hmm mit Standard max_iter = 5000
- Was: `regime_hmm()` Standardwert von `max_iter` 300 -> 5000 (R `5000L`, Python und Julia `5000`); übrige Argumente unverändert.
- Warum: Ohne Regime endete die Baum-Welch-Schätzung mit 300 Schritten in 15 bis 38 % der Läufe an der Grenze (Warnung, `converged = FALSE`); mit 5000 erreichten in der Nachmessung der Studie zu Regime und Korrelation alle Schätzungen die Abbruchschranke, Ergebnisse mit Regimen bitgleich.

## 2026-11-25 – 1.7.1: sharpe_deflated zählt standardmäßig alle Spalten (effective = FALSE)
- Was: Standardwert von `effective` in `sharpe_deflated()` (R `FALSE` statt `TRUE`, Python `False` statt `True`, Julia `false` statt `true`): Versuchsanzahl ohne `n_trials` ist die Zahl der gültigen Spalten; `effective = TRUE` (N_eff) bleibt wählbar, mit Hinweis „experimentell“. Namen, Reihenfolge und übrige Standardwerte unverändert; im Abgleich der Sprachen keine neue Abweichung.
- Warum: Version 1.7.1: In einer Studie mit simulierten Daten lag `sr0` mit N_eff bei korrelierten Strategien deutlich unter dem wahren erwarteten Maximum (0,76- bis 0,92-fach), mit der Spaltenzahl 0,955- bis 1,007-fach.

## 2026-11-25 – 1.7.1: neuer Copula-Standard (Unabhängigkeit nach BIC, Familie nach AIC)
- Was: Standardwert von `criterion` in `copula_fit()`, `copula_vine_fit()` und `scenario_copula()` (R `c("bic_aic", "aic", "bic")` statt `c("aic", "bic")`, Python `("bic_aic", "aic", "bic")`, Julia `("bic_aic", "aic", "bic")`); neuer Wert `"bic_aic"`. Ohne Angabe gilt `"bic_aic"` mit der Standardliste (`families` fehlt oder `"all"`), mit einer eigenen Familienliste `"aic"` wie bisher. Ergebnisform: `copula_fit()` hat mit `"bic_aic"` bei Unabhängigkeit eine erste Zeile `independence` (Spalten unverändert). Standardliste von `families` ohne `galambos`, `tawn1`, `tawn2` (nur noch mit Namen, Hinweis „experimentell“). Namen, Reihenfolge und übrige Standardwerte unverändert; im Abgleich der Sprachen keine neue Abweichung.
- Warum: Version 1.7.1: Copula-Standard nach einer Studie mit simulierten Daten (höhere Trefferquote der wahren Familie, Ergebnis „unabhängig“ bei unabhängigen Reihen); Galambos und Tawn experimentell.

## 2026-11-24 – 1.7.1: Beschleunigung in indicator_roc (experimentell)
- Was: `indicator_roc()` bekommt nach `unit` die neuen Argumente `accel`, `smooth` und `ma` (R Stellen 6 bis 8 `accel = NULL, smooth = NULL, ma = NULL`, davor stehende Argumente unverändert, `trading`, `data`, `columns`, `trading_days` rücken nach; Python Schlüsselwörter `accel=None, smooth=None, ma=None`; Julia Schlüsselwörter `accel = nothing, smooth = nothing, ma = nothing`). Ohne `accel` bitgleich wie bisher, Ergebnisse und Meldungen unverändert. Übrige Funktionen, Argumente und Standardwerte unverändert; im Abgleich der Sprachen keine neue Abweichung.
- Warum: Version 1.7.1: Beschleunigung A(t) = M(t) − M(t − accel) der Änderungsrate mit Glättung, als experimentell gekennzeichnet.

## 2026-11-22 – 1.7.0: Fenster der rollierenden Renditen im Dashboard
- Was: neues Argument `rolling_window = 1` (Fenster der rollierenden Renditen in Jahren) in R `plot.SimLevResult`
  (nach `colors`), Python `plot_dashboard` (nach `file`) und Julia `plot_dashboard` (Schlüsselwort); `export_dashboard`
  reicht es weiter. Übrige Namen, Reihenfolge und Standardwerte unverändert.
- Warum: Antwort des Nutzers zum Dashboard (Fenster wählbar, Standard ein Jahr; bisher fest bis zu 30 Zeilen).

## 2026-11-22 – 1.7.0: häufige Argumente nach Stellung, trades in R
- Was: Python und Julia nehmen dieselben Positionsargumente (Vereinigung der bisherigen beider Sprachen) und
  `simulation()` dazu `start_value` als drittes: in Python werden bisher nur benannte Argumente nach Stellung zulässig
  (`asset_config` alle elf, `backcast(fit)`, `bootstrap(method)`, `bootstrap_block_length(transform)`,
  `bootstrap_data(i)`, `copula_fit(families)`, `dca_plan(days)`, `export_dashboard(filename)`, `funds_costs`,
  `harvest_rule`, `income_rate(soli_rate)`, `income_tariff(tariff)`, `index_bond(yield_)`, `quantile_regression(X, tau)`,
  `rebalance_plan(span, days)`, `scenario_crisis(crises)`, `signal_crossover`/`signal_drawdown` (zwei), `signal_ema`,
  `signal_momentum`, `signal_sma`, `signal_volatility` (je eins), `sim_costs`, `strategy_validate(data)`,
  `tail_dependence(q)`, `tax_profile(rate)`, `tax_tariff(file)`, `view_cor`/`view_mean`/`view_prob`/`view_vol(op)`,
  `withdrawal_horizon(type)`, `withdrawal_rule(type)`, `withdrawal_max_rate(rule)`, `withdrawal_simulation(rule)`,
  `simulation(start_value)`), in Julia Positionsaliasse für `simulation(start_value)`, `bootstrap_study(n,
  strategies)` und `series_roles(roles)`. R: neue Methode `$.SimLevResult` (Abruf `res$trades`). Namen, Reihenfolge
  und Standardwerte unverändert.
- Warum: Antworten des Nutzers (häufige Argumente auch nach Stellung wie in R, inklusive `simulation(daten, strategie,
  5000)`; Buchungsliste `trades` auch in R); bestehende Aufrufe und Ergebnisse unverändert.

## 2026-11-22 – 1.7.0: gewichtetes Plateau in param_plateau
- Was: `param_plateau()` bekommt das Argument `weighted` (Standard `FALSE`/`False`/`false` = ungewichtetes Mittel wie
  bisher) am Ende der Argumente (R, Python, Julia). Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Antwort des Nutzers zur Parametersuche (zusätzlich gewichtete Plateau-Fassung als Argument, damit Randpunkte
  fair gewichtet werden können); mit dem Standard gleiche Ergebnisse.

## 2026-11-22 – 1.7.0: Bootstrap-Intervalle in tail_covar
- Was: `tail_covar()` bekommt die Argumente `B` (Standard 0 = keine Intervalle), `block` (Standard `NULL`/`None`/`nothing`)
  und `seed` (Standard `NULL`/`None`/`nothing`) am Ende der Argumente (R, Python, Julia). Übrige Funktionen, Argumente
  und Standardwerte unverändert.
- Warum: Antwort des Nutzers zur Unsicherheit von CoVaR (Bootstrap-Intervalle für beta und Delta-CoVaR als Option);
  mit dem Standard gleiche Ergebnisse und Laufzeit.

## 2026-11-22 – 1.7.0: var_sr in sharpe_deflated, scope in tactical_target_volatility
- Was: `sharpe_deflated()` bekommt das Argument `var_sr` (Standard `NULL`/`None`/`nothing`: aus den Spalten geschätzt,
  bei einer Spalte und mehreren Versuchen Ersatzwert mit Warnung); `tactical_target_volatility()` bekommt `scope`
  (Standard `"risky"` wie bisher, `"portfolio"` = Ziel für das Depot). Alle drei Sprachen.
- Warum: Antworten des Nutzers zu den Sharpe-Tests (eigene Varianz der Sharpe Ratios) und zur Zielvolatilität mit
  sicherer Anlage (Schalter „Ziel für das Depot“); Standardergebnisse bleiben gleich.

## 2026-11-22 – 1.7.0: Ernte mit Kostenprüfung, Zins im Vergleich Einmalanlage/Sparplan
- Was: `harvest_rule()`: neues Argument `cost_check` (Standard `TRUE`/`True`/`true`) am Ende der Argumente (Julia auch als drittes Positionsargument); der Baustein enthält das Feld nur bei `FALSE`. `planning_lumpsum_vs_dca()`: neues Argument `cash_rate` (Standard 0) am Ende der Argumente. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Version 1.7.0: Ernte nur, wenn die Steuerersparnis Spread und Gebühren übersteigt (abschaltbar); Zins auf den noch nicht gezahlten Betrag des Sparplans im Vergleich (Standard 0 wie bisher).

## 2026-11-22 – 1.7.0: Geldzins in simulation (cash_rate)
- Was: `simulation()` hat das neue Argument `cash_rate` (Standard 0) am Ende der Argumentliste (R, Python, Julia).
- Warum: Zins auf Geld im Depot (wartendes Geld einer Signal-Anlage oder einer Anlage bis zu ihrem eigenen Handelstag); mit dem Standard unverändert.

## 2026-11-22 – 1.7.0: Grundlage der Drawdowns im Sparplan (dca_plan drawdown)
- Was: `dca_plan()`: neues Argument `drawdown` (R Vorgabevektor `c("twr_index", "worth")`, Python `drawdown=("twr_index", "worth")`, Julia Schlüsselwort `drawdown = ("twr_index", "worth")`) am Ende der Argumente. Ohne Angabe gilt der zeitgewichtete Wertindex wie bisher mit Einzahlungen; der Baustein enthält das Feld nur bei `"worth"`. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Version 1.7.0: Entscheidung zur Drawdown-Grundlage (wählbar nur mit Sparplan; ohne Sparplan der Depotwert).

## 2026-11-22 – 1.7.0: Reststreuung der Rückrechnung (backcast residuals, seed)
- Was: `backcast()`: neue Argumente `residuals` (R Vorgabevektor `c("none", "resample")`, Python `residuals=("none", "resample")`, Julia Schlüsselwort `residuals = ("none", "resample")`) und `seed` (Standard `NULL`/`None`/`nothing`), in R vor `...`. Ohne Angabe rechnet `backcast()` wie bisher. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Version 1.7.0: Antwort zur Rückrechnung (wählbare Reststreuung, ohne Angabe wie ohne Residuen).

## 2026-11-21 – 1.7.0: Bootstrap-Standards (method stationary, cross joint)
- Was: `bootstrap()`: Standardwert von `method` ist `"stationary"` (bis 1.6.6 `"raw"`; Python `method="stationary"`, Julia Schlüsselwort `method = "stationary"`). `bootstrap_config()`: Standardwert von `cross` ist `"joint"` (R Vorgabevektor `c("joint", "ratio")`, Python `cross=("joint", "ratio")`, Julia ohne Angabe `"joint"`). Neu ist nur der Eintrag `garch_drift` in `params` von `bootstrap()`/`bootstrap_study()` (keine Signaturänderung). Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Version 1.7.0: Antworten zu den Bootstrap-Fragen (Blöcke als Standard wie in `bootstrap_study()`; gemeinsames Ziehen eigenständiger Anlagen statt der Kopplung über das Verhältnis).

## 2026-11-18 – 1.7.0: Verzug von Makroreihen (release), lag in Handelstagen einer Anlage (lag_column)
- Was: `series_align_macro()` bekommt hinten das Argument `release = NULL` (Python `release=None`, Julia Schlüsselwort `release = nothing`; Spalte von `macro` mit dem Veröffentlichungsdatum je Wert); der Standard von `lag` ist jetzt `NULL` (Python `None`, Julia `nothing`; ohne `lag` und `release` ein Kalendermonat Verzug mit Hinweis, bis 1.6.6 `lag = 0`). `signal_sma`, `signal_ema`, `signal_crossover`, `signal_momentum`, `signal_drawdown`, `signal_volatility`, `signal_threshold` und `signal_cross` bekommen hinten das Argument `lag_column = NULL` (Python `lag_column=None`, Julia Schlüsselwort `lag_column = nothing`); ohne Angabe rechnen sie wie bisher. R: Methode `[.SimLevRoles` (Tabellen mit Rollen behalten sie bei Spaltenauswahl). Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Version 1.7.0: Antworten zu den Kalenderfragen (Veröffentlichungsdatum und Standardverzug für Makroreihen; lag eines Signals wahlweise in den Handelstagen einer Anlage; Rollen in R so haltbar wie in pandas).

## 2026-11-18 – 1.7.0: Rolle je Spalte (series_roles, series_align roles)
- Was: neu in R, Python und Julia `series_roles(data, roles = NULL)` (Python `roles=None`, Julia `series_roles(data; roles = nothing)`): liest bzw. setzt das Attribut `roles` (Rollen "kurs", "stufe", "ereignis"). `series_align()` bekommt das Argument `roles = NULL` (R nach `end`, Python `roles=None` nach `end` vor den Quellen, Julia Schlüsselwort `roles = nothing` nach `end_`); ohne Angabe rechnet die Funktion wie bisher Bit für Bit. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Version 1.7.0: Datenmodell je Spalte als Grundlage der Kalenderfragen (Rolle einer Spalte an der Tabelle statt Argumenten je Funktion); eine Quelle namens `roles` lässt sich in `series_align()` nicht mehr als benanntes Argument übergeben.

## 2026-11-18 – 1.7.0: Warnklasse SimLevWarning (Python)
- Was: Python neu die Klasse `simlev.SimLevWarning` (Unterklasse von `UserWarning`); alle Warnungen des Pakets gehören zu ihr (`SimLevBoundsPercent` ist jetzt ihre Unterklasse). R und Julia ohne Änderung ihrer Schnittstelle; übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Version 1.7.0: Python warnt wie R und Julia bei jedem Aufruf; Nutzer filtern die Warnungen von SimLev über diese Klasse.

## 2026-11-12 – 1.6.6: Auswahlwert gerber_a1 für cov
- Was: Das Argument `cov` von `portfolio_optimize`, `portfolio_frontier` und `portfolio_risk_contributions` (Python/Julia auch die internen Auswahllisten) hat den zusätzlichen Wert `"gerber_a1"` am Ende der Auswahl (R: Vorgabevektor `c("sample", "ledoit_wolf", "ewma", "denoise", "gerber", "gerber_a1")`); Standard weiter `"sample"`.
- Warum: `"gerber"` rechnet jetzt die Form der Autoren (Gerber et al. 2022, Gleichung A-3), die bisherige Form bleibt als `"gerber_a1"` wählbar.

## 2026-11-12 – 1.6.6: Vine-Copula copula_vine_fit und scenario_copula mit Paar- und Vine-Copulas
- Was: neu in R, Python und Julia `copula_vine_fit(x, assets = NULL, families = NULL, structure = c("rvine", "cvine", "dvine"), truncation = NULL, criterion = c("aic", "bic"), independence = NULL, order = NULL, frequency = c("week", "day", "month"))` (Python ab `assets` nur Schlüsselwörter, Auswahlen als Tupel; Julia alles außer `x` nach `;`) mit Klasse `SimLevVine` und den Methoden `print`/`summary` (Python `SimLevVine.format`/`.summary`, Julia `show`/`r_summary`). `scenario_copula()` bekommt hinten die Argumente `families = NULL, structure = NULL, truncation = NULL, criterion = c("aic", "bic"), independence = NULL, copula = NULL` (Python Schlüsselwörter, Julia nach `;`); ohne `families`, `structure` und `copula` rechnet die Funktion wie bisher Bit für Bit. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: bei drei und mehr Reihen Vine-Copulas (Aas et al. 2009; Czado 2019), Standard R-Vine mit Baumwahl nach Dißmann et al. (2013), C- und D-Vine wählbar; `scenario_copula()` ohne neue Angaben wie bisher (t-Copula); Unabhängigkeitstest, Kürzung und BIC nur als Option.

## 2026-11-12 – 1.6.6: Copula-Familien Joe, Galambos, Tawn in copula_fit
- Was: `copula_fit(x, y, families = NULL, criterion = c("aic", "bic"))` in R, Python (`criterion=("aic", "bic")`, Schlüsselwort) und Julia (`criterion = ("aic", "bic")`, Schlüsselwort) mit neuem letztem Argument `criterion` (Standard wie bisher AIC, Sortierung der Tabelle bitgleich). Bedeutungsänderungen ohne Signaturänderung: `families` nimmt zusätzlich `"joe"`, `"galambos"`, `"tawn1"`, `"tawn2"` (je mit `_90`, `_180`, `_270`) und `"all"` (allein); die Standardliste (`NULL`) enthält diese Familien (15 statt 7 Zeilen; bisherige Zeilen unverändert), damit ändert sich in `dependence_analysis()` gegebenenfalls die beste Familie (Spalte `copula`). Übrige Funktionen, Argumente und Standardwerte unverändert; im Abgleich der Sprachen keine neue Abweichung.
- Warum: neue Familien Joe, Tawn und Galambos; Tawn mit zwei Parametern als `tawn1`/`tawn2`; Standardliste erweitert; AIC bleibt Standard, BIC wählbar.

## 2026-11-12 – 1.6.6: gemeinsame Festschreibung der Ehlers-Indikatoren und der Persistenz-Indikatoren
- Was: keine Signaturänderung; gemeinsame Festschreibung der Einträge zu den Ehlers- und den Persistenz-Indikatoren (unten). Geändert sind nur Bedeutungen: `indicator_persistence()`, `indicator_variance_ratio()` und `indicator_turbulence()` geben für Fenster ohne Schwankung weiter NA, jetzt mit einem Hinweis samt Zahl dieser Zeilen (wie `indicator_sharpe()`).
- Warum: beide Einträge wurden getrennt festgeschrieben; Fenster ohne Schwankung geben NA mit Hinweis wie `indicator_sharpe()`.

## 2026-11-12 – 1.6.6: Indikatoren Ehlers-Filter, adaptive Mittel, Trendmodus, Center of Gravity
- Was: neu in R, Python und Julia `indicator_adaptive_ma(x = NULL, n = NULL, method = c("kama", "frama", "mama", "ehlers"), fast = NULL, slow = NULL, fast_limit = NULL, slow_limit = NULL, …)`, `indicator_filter(x = NULL, period = NULL, type = NULL, period2 = NULL, poles = NULL, bandwidth = NULL, gamma = NULL, q = NULL, …)`, `indicator_trend_mode(x = NULL, …)` und `indicator_cog(x = NULL, n = NULL, …)`, je mit `trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")` am Ende (Standards `NULL`/`None`/`nothing`, Werte je Methode aus `core/indikatoren.tsv`; Python nur Schlüsselwörter nach `x`, Julia nach `;`, Auswahlen als Tupel). Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Indikatorbibliothek 1.6.6 (Formeln und Standardwerte nach dem Erfinder, sonst TTR, sonst TA-Lib; Rechnung auf Handelstagen).

## 2026-11-12 – 1.6.6: Indikatoren Persistenz, Varianzquotient, Turbulenz
- Was: neu in R, Python und Julia `indicator_persistence(x = NULL, n = NULL, method = c("hurst", "peng"), scales = NULL, order = NULL, …)`, `indicator_variance_ratio(x = NULL, n = NULL, output = c("ratio", "z", "z_homo"), q = NULL, …)` und `indicator_turbulence(x = NULL, n = NULL, per_asset = NULL, …)`, je mit `trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")` am Ende wie die übrigen `indicator_*` (Standards `NULL`/`None`/`nothing`, Werte je Methode aus `core/indikatoren.tsv`; Python nur Schlüsselwörter nach `x`, Julia nach `;`). Hüllen in eigenen Dateien (`r/R/indicators_persistence.R`, `python/simlev/indicators_persistence.py`, `julia/src/indicators_persistence.jl`; Python-Untermodul `simlev.indicators_persistence`). Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Indikatorbibliothek 1.6.6 (Formeln und Standardwerte nach dem Erfinder, sonst TTR, sonst TA-Lib; Rechnung auf Handelstagen); mehrere Spalten über die gemeinsamen Handelstage.

## 2026-11-12 – 1.6.6: gemeinsame Festschreibung der Momentum- und der Trend-Indikatoren
- Was: keine Signaturänderung; gemeinsame Festschreibung der Einträge zu den Momentum- und den Trend-Indikatoren (unten). Geändert sind nur Bedeutungen: `momentum_score(unit = "days")` und `indicator_roc(unit = "days")` zählen Handelstage (bisher Kalendertage), der Supertrend von `indicator_stop()` kehrt bei Gleichheit von Kurs und Stopp nur mit ATR > 0 um.
- Warum: beide Einträge wurden getrennt festgeschrieben; `unit = "days"` zählt Handelstage wie die übrigen Indikatoren, beim Supertrend behalten konstante Abschnitte die Richtung.

## 2026-11-11 – 1.6.6: Indikatoren Momentum, Volatilität, Bänder, Stopps
- Was: Neu `indicator_distance(x = NULL, n = NULL, unit = NULL, ma = NULL, vol_n = NULL, v = NULL, …)`, `indicator_macd(x = NULL, fast = NULL, scale = c("price", "percent"), slow = NULL, signal = NULL, ma = NULL, …)`, `indicator_trix(x = NULL, n = NULL, signal = NULL, …)`, `indicator_roc(x = NULL, n = NULL, type = c("return", "log", "diff", "sign"), skip = NULL, unit = NULL, …)`, `indicator_rsi(x = NULL, n = NULL, method = c("wilder", "cutler", "chande", "ehlers"), gamma = NULL, …)`, `indicator_stochastic(x = NULL, n = NULL, scale = c("percent", "williams"), smooth_k = NULL, smooth_d = NULL, source = NULL, rsi_n = NULL, …)`, `indicator_connors_rsi(x = NULL, n_rsi = NULL, n_streak = NULL, n_rank = NULL, …)`, `indicator_tsi(x = NULL, long = NULL, short = NULL, signal = NULL, …)`, `indicator_cci(x = NULL, n = NULL, c = NULL, …)`, `indicator_schaff(x = NULL, fast = NULL, slow = NULL, cycle = NULL, factor = NULL, …)`, `indicator_volatility(x = NULL, n = NULL, method = c("close", "ewma", "chaikin"), lambda = NULL, roc_n = NULL, output = NULL, regime_n = NULL, ppy = NULL, …)`, `indicator_atr(x = NULL, n = NULL, output = c("atr", "tr", "natr"), …)`, `indicator_bands(x = NULL, n = NULL, type = NULL, k = NULL, atr_n = NULL, ma = NULL, lag = NULL, …)`, `indicator_stop(x = NULL, n = NULL, type = NULL, k = NULL, …)` (je mit `trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")` am Ende; Python mit Schlüsselwörtern nach `x`, `lambda_` bzw. `lambda` über `**kwargs`, Julia nach `;`, Auswahlen als Tupel), `signal_threshold(x = NULL, buy = NULL, sell = NULL, band = 0, lag = 0, trading = NULL, data = NULL, column = NULL)` und `signal_cross(x = NULL, y = NULL, band = 0, lag = 0, trading = NULL, data = NULL, column = NULL)` (Python und Julia mit Schlüsselwörtern nach `x`). `momentum_score()` bekommt die neuen letzten Argumente `weights = NULL` und `unit = c("months", "days")` (Python `weights=None, unit=("months", "days")`, Julia `weights = nothing, unit = nothing`); ohne sie bitgleich. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Indikatorbibliothek 1.6.6 (Formeln und Standardwerte nach dem Erfinder, sonst TTR, sonst TA-Lib; Rechnung auf Handelstagen), dazu die Bindeglieder zwischen Indikatoren und Signalen und `momentum_score`.

## 2026-11-11 – 1.6.6: Indikatoren Trend, Regime, Drawdown
- Was: neu in R, Python und Julia `indicator_sar(x, af_start, af_step, af_max, …)`, `indicator_ichimoku(x, tenkan, kijun, senkou, …)`, `indicator_aroon(x, n, …)`, `indicator_adx(x, n, …)`, `indicator_efficiency(x, n, type, …)`, `indicator_drawdown(x, window, output = c("depth", "duration", "max", "ulcer", "vix_fix"), n, …)`, `indicator_sharpe(x, n, method = c("sharpe", "sortino"), rf, ppy, …)`, je mit `trading, data, columns, trading_days` wie die übrigen `indicator_*` (Standards `NULL`/`None`/`nothing`, Werte je Methode aus `core/indikatoren.tsv`; Python nur Schlüsselwörter nach `x`, Julia nach `;`). Übrige Funktionen, Argumente und Standardwerte unverändert; im Abgleich der Sprachen keine neue Abweichung.
- Warum: Indikatorbibliothek 1.6.6 (Formeln und Standardwerte nach dem Erfinder, sonst TTR, sonst TA-Lib; Rechnung auf Handelstagen).

## 2026-11-11 – 1.6.6: gemeinsame Festschreibung der Bausteine und Glättung
- Was: keine eigene Änderung; gemeinsame Festschreibung des Eintrags „1.6.6: Indikatorbibliothek Bausteine und Glättung“ (unten) mit dem Stand der Steuertarife und der Signale auf Handelstagen.
- Warum: der Eintrag war ohne die Steuertarife und die Signale auf Handelstagen festgeschrieben.

## 2026-11-11 – 1.6.6: gemeinsame Festschreibung der Steuertarife und der Signale auf Handelstagen
- Was: keine eigene Änderung; gemeinsame Festschreibung der Einträge „1.6.6: tax_tariff(year), tax_tariff_compare, print(income)“ und „1.6.6: Signale auf Handelstagen“ (unten).
- Warum: beide Einträge wurden getrennt festgeschrieben.

## 2026-11-11 – 1.6.6: Indikatorbibliothek Bausteine und Glättung
- Was: `indicator_ma()` bekommt die Methoden `"wma"`, `"alma"`, `"dema"`, `"tema"`, `"tillson_gd"`, `"tillson"`, `"hma"`, `"zlema"`, `"median"` (Standard von `method` weiter `"sma"`, der Auswahlvektor bzw. das Tupel nennt alle zwölf) und die Argumente `v`, `offset`, `sigma`, `zlema_form` (nach `start`, Standard `NULL`/`None`/`nothing`). `indicator_rolling()` bekommt die Statistiken `"sum"`, `"min"`, `"range"`, `"sd"`, `"zscore"`, `"wilder_sum"` und das Argument `cumulative` (nach `sample`, Standard `NULL`). Neu `indicator_quantile(x = NULL, n = NULL, stat = NULL, prob = NULL, constant = NULL, ties = NULL, current = NULL, trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))`, `indicator_correlation(x = NULL, y = NULL, output = c("cor", "cov"), n = NULL, trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))` und `indicator_regression(x = NULL, n = NULL, output = NULL, y = NULL, log = NULL, ppy = NULL, trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))` (Python mit Schlüsselwörtern nach `x`, Julia nach `;`, Auswahlen als Tupel). Bisherige Aufrufe bitgleich (Bereich `indikatoren` und die Zufallsfamilie `ind`: alle Werte gleich, nur die Meldung für eine ungültige Auswahl nennt die neuen Werte). Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Indikatorbibliothek 1.6.6 (Formeln und Standardwerte nach dem Erfinder, sonst TTR, sonst TA-Lib; Rechnung auf Handelstagen).

## 2026-11-11 – 1.6.6: tax_tariff(year), tax_tariff_compare, print(income)
- Was: (1) `tax_tariff()` bekommt das neue letzte Argument `year` (R `tax_tariff(file = NULL, year = NULL)`, Python `tax_tariff(*, file=None, year=None)`, Julia `tax_tariff(file_pos = nothing; file = file_pos, year = nothing)`): Veranlagungsjahr 2000 bis 2026 wählt die mitgelieferte Datei `steuertarif_<year>.csv`; `file` und `year` schließen sich aus. Ohne beides wie bisher der neueste Tarif (ab VZ 2026, Zonen und Soli bitgleich). (2) Neu `tax_tariff_compare(x, y, income = c(20000, 50000, 100000))` (Python `tax_tariff_compare(x, y, *, income=(20000, 50000, 100000))`, Julia `tax_tariff_compare(x, y; income = [20000, 50000, 100000])`) mit der Klasse `SimLevTaxTariffCompare` und ihrer Druckmethode `print.SimLevTaxTariffCompare` (Python: Klasse mit `format()`, Julia: `register_print!`). (3) `print.SimLevTaxTariff` bekommt das Argument `income = c(20000, 50000, 100000)` (Python `format(income=…)`/`print(income=…)`, Julia registrierte Druckmethode mit Schlüsselwort `income`; Beispielwerte, `NULL` = keine). Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Steuertarife je Veranlagungsjahr 2000 bis heute, Anzeige mit Formeln und Beispielwerten, Vergleich zweier Jahre; ohne Jahr gilt die neueste Datei.

## 2026-11-11 – 1.6.6: Signale auf Handelstagen
- Was: `signal_sma`, `signal_ema`, `signal_crossover`, `signal_momentum`, `signal_drawdown` und `signal_volatility` bekommen die Argumente `trading`, `data`, `column` (R am Ende, Standard `NULL`; Python Schlüsselwörter `None`; Julia nach `;` `nothing`); `x` ist jetzt optional (R `x = NULL`, Python `x=None`, Julia `x = nothing`), weil statt `x` auch `data` mit `column` gehen. `signal_volatility(ppy)`: Standard `NULL`/`None`/`nothing` statt 365.25 (bei einem Vektor ohne `trading` weiter 365.25, bitgleich; mit `data` aus den Handelstagen; mit `trading` Pflicht). Aufrufe mit Vektoren unverändert gültig und bitgleich. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: die Signale rechnen auf Handelstagen; Tabelle bzw. Maske wie bei den Indikatoren.

## 2026-11-11 – 1.6.6: gemeinsame Festschreibung der Indikatorbibliothek und von portfolio_rolling(periods)
- Was: keine eigene Änderung; gemeinsame Festschreibung der Einträge zur Indikatorbibliothek und zu `portfolio_rolling(periods)` (unten).
- Warum: die Einträge wurden getrennt festgeschrieben.

## 2026-11-11 – 1.6.6: Standards nach TTR
- Was: Signaturen unverändert (`n`, `sample` bleiben `NULL`/`None`/`nothing`); der Kern setzt für ein nicht gesetztes Argument den Standard aus `core/indikatoren.tsv` ein, neu nach TTR: `indicator_ma()` `n = 10` für `"sma"`, `"ema"` und `"wilder"` (bei `"ema"` mit `lambda` und `start = "first"` gilt er nicht), `indicator_rolling()` `n = 10` und bei `"var"` `sample = TRUE`; `stat` bleibt Pflicht. Aufrufe ohne `n` bzw. `sample` liefern jetzt Werte statt der Meldung „fehlt“; die Meldung `i1a.lambda_n` entfällt. `core/indikatoren.tsv` mit neuer Spalte `herkunft`, die Hilfe nennt die Herkunft der Standards. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: ohne Wert des Erfinders gilt der Standard von TTR, sonst von TA-Lib, sonst Pflicht.

## 2026-11-11 – 1.6.6: Indikatorbibliothek indicator_ma, indicator_rolling, series_trading_days
- Was: Neu `indicator_ma(x = NULL, n = NULL, method = c("sma", "ema", "wilder"), lambda = NULL, start = NULL, trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))`, `indicator_rolling(x = NULL, n = NULL, stat = NULL, sample = NULL, trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))` und `series_trading_days(data, column, trading_days = c("auto", "filled", "all"))` (R, Python, Julia; Python mit Schlüsselwörtern nach `x` bzw. `column`, `lambda` als `lambda_` oder `**{"lambda": …}`, Auswahlen als Tupel; Julia nach `;`, Auswahlen als Tupel). Argumente und Standards aus `core/indikatoren.tsv` (Prüfung `core/gen_indikatoren.py --check`). Übrige Funktionen, Argumente und Standardwerte unverändert; im Abgleich der Sprachen keine neue Abweichung.
- Warum: Gerüst der Indikatorbibliothek 1.6.6 (Formeln und Standardwerte nach dem Erfinder, sonst TTR, sonst TA-Lib; Rechnung auf Handelstagen).

## 2026-11-11 – 1.6.6: portfolio_rolling(periods)
- Was: `portfolio_rolling()` bekommt das neue Argument `periods` (R vor `...`, Standard `NULL`; Python `None`, Julia `nothing`, als Schlüsselwort): Fensterlänge als Zahl der Perioden von `frequency` (ganze Zahl >= 2), schließt `window` aus. Standard bitgleich. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Fensterlänge wahlweise in Perioden statt Jahren wie bei den übrigen Funktionen mit `periods` (in 1.6.5 zurückgestellt).

## 2026-11-10 – 1.6.5: sharpe_test nach Ledoit & Wolf, print(param_range)
- Was: `sharpe_test()` bekommt die neuen letzten Argumente `studentize` (R `TRUE`, Python `True`, Julia `true`), `kernel` und `prewhiten` (R `NULL`, Python `None`, Julia `nothing`). Standard von `method = "bootstrap"` ändert das Ergebnis (studentisierter zirkulärer Block-Bootstrap); `method = "hac"` (Standard) bitgleich. Neue R-Methode `print.SimLevParamRange` (`NAMESPACE`); ohne Signaturänderung: Spalte `valid` in `param_plateau()`, Attribut `failed` in `sensitivity_leverage()`. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: studentisierter zirkulärer Block-Bootstrap nach Ledoit & Wolf (2008) als Standard; `method = "hac"` mit Kern und Prewhitening (Andrews 1991; Andrews & Monahan 1992).

## 2026-11-10 – 1.6.5: gemeinsame Festschreibung (Teil 1)
- Was: keine eigene Änderung; gemeinsame Festschreibung der Einträge zu `overfit_pbo` und zur Zielvolatilität (unten) mit dem Stand der beiden Einträge darunter.
- Warum: die Einträge waren getrennt festgeschrieben; der gemeinsame Stand braucht eine Festschreibung.

## 2026-11-10 – 1.6.5: overfit_pbo(n_splits, seed)
- Was: `overfit_pbo()` bekommt die neuen letzten Argumente `n_splits` (R `NULL`, Python `None`, Julia `nothing`; Zufallsauswahl der Aufteilungen) und `seed` (Startwert der Auswahl). Standard (alle Aufteilungen) bitgleich.
- Warum: Zufallsauswahl der Aufteilungen ohne Zurücklegen über den SimLev-Zufallsstrom als Option; Standard (alle Aufteilungen) bitgleich.

## 2026-11-10 – 1.6.5: Zielvolatilität, Walk-Forward-Korrelation, DSR, Haircut
- Was: neue letzte Argumente: `tactical_target_volatility()` `risk`, `estimator`, `alpha`, `lpm_order`, `lambda` (Python `lambda_`, auch `**{"lambda": …}`), `exponent`, `min_exposure`, `risk_floor`, `reference`, `cushion`, `cushion_window` (Standardwerte wie bisher; `ppy` auch `"rolling"`); `overfit_walk_forward()` `correlation = c("spearman", "kendall", "pearson")`; `sharpe_deflated()` `expected_max = c("exact", "bailey")` (Standard ändert das Ergebnis); `sharpe_haircut()` `distribution = c("t", "normal")` (Standard ändert das Ergebnis); `tactical_rotation()` `vol_window = 63L`. Python/Julia als Schlüsselwörter.
- Warum: Erweiterungen der Kennzahlen und Signale (t-Verteilung nach Harvey & Liu 2015; Fenster von `inverse_vol`).

## 2026-11-10 – 1.6.5: gemeinsame Festschreibung von view_cor und periods
- Was: keine eigene Änderung; gemeinsame Festschreibung der Einträge „1.6.5: view_cor, view_rank, cvar_coarse“ und „1.6.5: periods, Blocklänge auto, cores als Höchstwert“ (unten).
- Warum: beide Einträge wurden getrennt festgeschrieben; der gemeinsame Stand braucht eine Festschreibung.

## 2026-11-10 – 1.6.5: view_cor, view_rank, cvar_coarse
- Was: neue Funktionen `view_cor(var1, var2, value, op = c("=", "<=", ">="))` (Ansicht auf die Korrelation zweier Variablen; Python `op` als Schlüsselwort, Julia `op_pos`/`op` wie `view_mean`) und `view_rank(vars)` (Rangfolge der Mittelwerte, `vars[1] >= vars[2] >= …`) für `scenario_entropy_pooling()`, in R (`NAMESPACE`), Python (`simlev.__all__`) und Julia (`export`); neues letztes Argument `cvar_coarse` in `portfolio_optimize()` (R Stelle 16 `cvar_coarse = TRUE`, Python Schlüsselwort `cvar_coarse=True`, Julia Schlüsselwort `cvar_coarse = true`; nur `method = "min_cvar"`: `FALSE` ohne grobe Vorstufe der Glättung), über `...` auch in `portfolio_rolling()`. Ohne Signaturänderung neue Bestandteile der Ergebnisse: `portfolio_rolling()` Attribut `turnover` (Umschlag je Termin), `scenario_crisis(rebalance = TRUE)` Spalte `days_to_recover_rebalanced`, `backcast_fit()` Feld `convergence`, `regime_hmm()` Felder `iterations`, `converged`, `n_failed` (Druck mit Zeile „Schritte“). Standardwerte bitgleich (`cvar_coarse = TRUE` rechnet wie bisher); übrige Funktionen, Argumente und Standardwerte unverändert; im Abgleich der Sprachen keine neue Abweichung.
- Warum: Ansichten auf Korrelation und Rangfolge, Umschlag, Erholung umgeschichtet; `min_cvar` ohne Vorstufe nur als Option; HMM-Schritte; Konvergenz der Rückrechnung.

## 2026-11-10 – 1.6.5: periods, Blocklänge auto, cores als Höchstwert
- Was: neues letztes Argument `periods` (Laufzeit in Perioden statt Jahren, ganze Zahl; Standard ohne Wirkung) in `withdrawal_simulation()` (R Stelle 20 `periods = NULL`, Python Schlüsselwort `periods=None`, Julia Schlüsselwort `periods = nothing`; ebenso in den beiden anderen Funktionen), `withdrawal_cohorts()` (R Stelle 11) und `bootstrap_pooled()` (R Stelle 12); `years` und `periods` zusammen sind ein Fehler (Baustein `b1.years_periods`), bei `withdrawal_cohorts()`/`bootstrap_pooled()` gilt `years` dann nur mit dem Standard 30. Ohne Signaturänderung: (1) Standardwerte in `params` von `bootstrap()`/`bootstrap_study()`: `L` und `block_length` `"auto"` statt 20 (Politis-White wie `bootstrap_block_length()`, Wert als Meldung; die Ergebnisse von `stationary`, `block`, `circular` ohne Angabe ändern sich), neuer Eintrag `vol_unit = "rows"` (`"days"`: Regimefenster in Kalendertagen); unbekannte Namen in `params`/`ess_grid` sind ein Fehler statt still ignoriert. (2) Bedeutung einer festen Zahl in `cores` (`bootstrap()`, `bootstrap_study()`, `param_search()`, `sensitivity_*()`, `planning_lumpsum_vs_dca()`): Höchstwert der automatischen Wahl (SimLev misst und plant wie mit `"auto"`, nimmt höchstens so viele Prozesse); bis 1.6.4 immer so viele Prozesse ohne Messung. Ergebnisse hängen weiterhin nicht von `cores` ab. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Laufzeit wahlweise in Perioden (`years` bleibt ganze Jahre); Blocklänge auto; feste `cores` als Höchstwert von auto; Regimefenster in Kalendertagen; unbekannte Parameter sind ein Fehler.

## 2026-11-10 – 1.6.5: Depotgebühr, UND-Auslöser, portfolio_template
- Was: neues Argument `custody_fee` in `sim_costs()` (R Stelle 3 `custody_fee = NULL`, Python Schlüsselwort `custody_fee=None`, Julia Schlüsselwort `custody_fee = nothing`; jährliche Depotgebühr, Prozent oder fest); neues letztes Argument `combine` in `rebalance_trigger()` (`"or"` Standard, `"and"`; nur mit `type = "combined"`); Python `portfolio_template(name=None, *, …)`: `name` auch als erstes Positionsargument wie in R und Julia (bisher nur Schlüsselwort). Standardwerte bitgleich: ohne `custody_fee` derselbe Baustein und dieselben Ergebnisse, `combine = "or"` wie bisher.
- Warum: Depotgebühr und UND-Verknüpfung der Auslöser; Python `portfolio_template` positionsweise wie R.

## 2026-11-08 – 1.6.4: Standard cores auto (Planer)
- Was: Standardwert von `cores` ist in allen Funktionen mit `cores` `"auto"` statt `1` (R `cores = "auto"` statt `1L`, Python `cores="auto"` statt `1`, Julia `cores = "auto"` statt `1`): `bootstrap()`, `bootstrap_study()`, `param_search()`, `sensitivity_grid()`, `sensitivity_rebalancing()`, `sensitivity_leverage()`, `planning_lumpsum_vs_dca()` (über `...` auch `param_bootstrap()`). `"auto"`: SimLev misst die ersten Einheiten nacheinander und wählt dann Läufe und Kern-Threads je Lauf mit einem gemeinsamen Planer im Kern (`sl_par_plan`: freie Prozessoren = Prozessoren minus andere laufende Prozesse, freier Speicher, Rechenzeit je Einheit, Startkosten je Sprache); Ergebnisse bitgleich zu `cores = 1`, Ausgaben, Meldungen, Warnungen und Fehler der Einheiten wie mit `cores = 1` (Kopfzeile von `bootstrap_study()`: „auto Kern(e)“). Eine feste ganze Zahl rechnet wie bisher; ungültige Werte ergeben jetzt die Meldung `<fn>: cores muss "auto" oder eine ganze Zahl ≥ 1 sein.` (Baustein `par.cores`, bisher `… muss eine ganze Zahl ≥ 1 sein.`). Übrige Funktionen, Argumente und Standardwerte unverändert; im Abgleich der Sprachen keine neue Abweichung.
- Warum: Parallelität 1.6.4: Standard `cores = "auto"` mit Planer, eine feste Zahl bleibt möglich; der Planer rechnet die Last anderer Prozesse ein, eine ungültige Angabe hat eine eigene Meldung.

## 2026-11-08 – 1.6.4: sharpe_deflated(rho_method)
- Was: `sharpe_deflated()` bekommt in R, Python und Julia das neue letzte Argument `rho_method` (Rechenweg der mittleren paarweisen Korrelation): R `rho_method = c("cor", "linear")`, Python `rho_method=("cor", "linear")`, Julia `rho_method = nothing` (= `"cor"`), Auswahl wie `frequency` (Präfixe, ungültige Werte mit der Meldung `sharpe_deflated: rho_method muss einer von "cor", "linear" sein.`). Standard `"cor"` rechnet wie bisher über die volle Korrelationsmatrix (bitgleich); `"linear"` über (‖Σ_j z_j‖² − N) / (N (N − 1)) mit standardisierten Spalten in O(T N), Ergebnis in den letzten Stellen anders, in R, Python und Julia Bit für Bit gleich; mit nicht endlichen Renditen auch dort über die Korrelationsmatrix. Übrige Funktionen, Argumente und Standardwerte unverändert; im Abgleich der Sprachen keine neue Abweichung.
- Warum: beide Wege einbauen und wählbar machen, Standard bleibt cor.

## 2026-11-04 – 1.6.3: WithdrawalPathsPB entfällt
- Was: Python verliert die Methode `print.withdrawal_paths` (`simlev.planning.WithdrawalPathsPB.format`; die Klasse war nicht exportiert und nur der Rückfall von `bootstrap_pooled()` für den Fall, dass `simlev.withdrawal` keine Klasse liefert, also nie erreicht). `bootstrap_pooled()` liefert wie bisher `simlev.withdrawal.WithdrawalPaths`; Ergebnis und Ausgabe unverändert. R und Julia unverändert; im Abgleich der Sprachen entfallen die zwei bewussten Abweichungen zu `print.withdrawal_paths` (in R und Julia „fehlt“), keine neue. Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: der tote Rückfall wird schon in 1.6.3 entfernt, nicht erst in 2.0.0.

## 2026-11-01 – 1.1.0: Entnahmesteuer, keep_returns, keep_paths
- Was: (1) `param_search()`: Standardwert von `keep_returns` ist `c("day", "none")` statt `TRUE` (R; Python `("day", "none")`, Julia `nothing` = `match.arg`); `"day"` speichert die täglichen Renditen wie bisher `TRUE`, `"none"` keine wie bisher `FALSE`; `TRUE`/`FALSE` ergeben ohne Alias den Fehler `param_search: keep_returns ist "day" oder "none" (früher TRUE/FALSE).`; die Folgemeldung der Overfitting-Funktionen lautet `Suche ohne gespeicherte Renditen (keep_returns = "none").` (2) `keep_paths` von `bootstrap_study()` und `withdrawal_simulation()` (Typ/Doku, Signatur und Standardwerte unverändert, 0 bzw. `TRUE`): `TRUE` = alle Pfade, `FALSE`/0 = keine, ganze Zahl k >= 1 = die ersten k Pfade (k größer als die Pfadzahl: alle); `NA`, Text, Vektoren, negative und nicht ganze Zahlen ergeben einen Fehler. `bootstrap_study(keep_paths = TRUE)` behält jetzt alle Pfade (bisher still 1); Chunk-Dateien tragen bei k > 0 den Zusatz `_keep<k>`. `withdrawal_simulation(keep_paths = k)` liefert `wealth` mit den ersten k Spalten; `plot.SimLevWithdrawal` zeichnet den Vermögensfächer dann mit den Gewichten dieser Spalten und dem Titelzusatz „(erste k von n Pfaden)“ (Python/Julia: auch als Attribut `title` von `data["wealth"]`). (3) Ohne Signaturänderung: `withdrawal_simulation(tax = tax_profile(...))` wertet zusätzlich `church_tax`, `guenstigerpruefung` und `income = income_rate()` aus (Satz wie `simulation()`, gemeinsamer interner Helfer `.tax_rates`/`_tax_rates`); `income_tariff()` ergibt einen Fehler mit Verweis auf `income_rate()`; `private_sale_threshold` ≠ 1000, `base_rate` und `harvest` bleiben Fehler (neuer Meldungstext). Übrige Funktionen, Argumente und Standardwerte unverändert; im Abgleich der Sprachen keine neue Abweichung.
- Warum: Version 1.1.0: Entnahmesteuer, `keep_returns` als Text, `keep_paths` mit Pfadzahl.

## 2026-10-27 – 1.0.0: SimLev eigenständig
- Was: (1) Neu `simlev_seed(seed = NULL)` in R, Python (`seed=None`) und Julia (`seed = nothing`): setzt den Zufallszustand von SimLev (C-Bibliothek slc, xoshiro256**); R 116 Funktionen. (2) Python und Julia verlieren die Exporte `set_seed` und `rng_kind` (Nachbildung von R's `set.seed`/`RNGkind`, `simlev._r.rng` bzw. `RRng`); sie wirkten in der Entwicklung von 1.0.0 schon nicht mehr auf SimLev. Python 119, Julia 129 Funktionen; im Abgleich der Sprachen entfallen die zwei bewussten Abweichungen `set_seed`/`rng_kind` (R fehlt), keine neue. Übrige Funktionen, Argumente und Standardwerte unverändert. Ohne Signaturänderung, aber mit geändertem Verhalten `seed = NULL` zieht genau einmal aus dem SimLev-Zustand statt aus R's globalem Strom, `set.seed` wirkt nicht mehr; `seed` muss eine ganze Zahl mit |seed| < 2^53 sein; alle zufälligen Ergebnisse ändern sich (anderer Generator); GARCH (eigene ML, GJR mit γ ≥ 0), GPD, Spline, Stineman, Copula/DCC-Optimum numerisch anders im Rahmen der Toleranzen; GARCH-Methodenlabel `"ml"` statt `"rugarch"`/`"optim"`; `signal_analysis()$fit$model` ist eine Liste `(coefficients, fitted, degree, basis)` statt eines `lm`-Objekts; `backcast_fit(model = "spline")` mit SimLev-Splineobjekt; `withdrawal_max_rate` löst `horizon$seed = NULL` einmal auf; `dependence_dcc` ist deterministisch. Schalter entfallen: `SIMLEV_NO_EXT` (die C-Erweiterung ist in Python Pflicht, keine reinen Python-Kerne mehr), `SIMLEV_LAPACK`, `SIMLEV_R_SYS_TIME`; neu `SIMLEV_LEGACY_TESTS` und `SIMLEV_CC` (Julia-Bau). Julia braucht für `Pkg.build` einen C-Compiler. Intern entfallen die Python-Module `simlev._r.{rng, nmath, _toms708, _cmath, _blas, _lapack, _linpack, _lbfgsb, port, _sbart, _fft, evd, rugarch, solnp, truncnorm, stinepack, imputets}` und `simlev._bootstrap_core`, Teile von `linalg`, `stats_models`, `stats_smooth`, `stats_optim`, `_optim`, sowie in Julia `RRng`, `RNmath`, `RPort`, `REvd`, `RRugarch`, `RSolnp`, `RTruncnorm`, `RStinepack`, `RImputeTS`, `BootstrapCore` und Teile von `RLinalg`/`RStats`; in R `vendor_*`, `richardson.R` und die alten Bootstrap-, DCC- und MS-GARCH-Kerne.
- Warum: Version 1.0.0: SimLev rechnet ohne übernommene Pakete und ohne Nachbildungen von R-Routinen mit der eigenen C-Bibliothek slc; Festschreibung mit dem Entfernen der Nachbildungen.

## 2026-10-27 – 0.10.0: Auswahl aus SimLevWrapperNav
- Was: R neu die S3-Methode `[.SimLevWrapperNav(x, ...)`: jede Auswahl (`x[i, ]`, `x[j]`, `x[]`, über `[` auch `head()`, `tail()`, `subset()`) liefert einen gewöhnlichen data.frame ohne Klasse und ohne die Attribute `inner`/`wrapper`. Python (Auswahl = `pandas.DataFrame` ohne `attrs`) und Julia (`rows()` ohne Klasse und Attribute) ohne Änderung ihrer Schnittstelle; im Abgleich der Sprachen zwei neue bewusste Abweichungen (`[.SimLevWrapperNav` fehlt in Python und Julia, `known_differences.tsv`). `strategy_from_weights(weights, ...)` und `portfolio_template(name, map, ...)` nehmen `wrapper` je Asset über `...` (keine Signaturänderung). Übrige Funktionen, Argumente und Standardwerte unverändert.
- Warum: Version 0.10.0: Eine Auswahl aus dem Anteilswert ist in allen drei Sprachen eine gewöhnliche Tabelle, weil das innere Ergebnis nicht mehr zum Ausschnitt passt.

## 2026-10-26 – 0.10.0: Fonds-Wrapper
- Was: Neu `wrapper_config(strategy, rebalance = NULL, costs = funds_costs(), order_fee = NULL, volume = NULL)` und `wrapper_nav(data, wrapper, splits = NULL)` (R, Python, Julia; in Python mit Schlüsselwörtern nach `strategy` bzw. `wrapper`, in Julia nach `;`), `asset_config()` mit neuem letztem Argument `wrapper` (Standard `NULL`/`None`/`nothing`, Stelle 11), Druckmethoden `print.SimLevWrapperConfig` und `print.SimLevWrapperNav` (Python: Klassen `SimLevWrapperConfig` und `SimLevWrapperNav` mit `format()`, Julia: `register_print!`). Übrige Funktionen, Argumente und Standardwerte unverändert; im Abgleich der Sprachen keine neue Abweichung.
- Warum: Version 0.10.0: Fonds-Wrapper als eigene Kursreihe (Anteilswert) aus einer inneren Strategie, in R, Python und Julia.

## 2026-10-26 – 0.10.0: Standard-Spread 0, alter Fondsmodus entfernt
- Was: `asset_config()` hat den Standardwert `spread = 0` statt `0.1` (R, Python, Julia). `simulation()` verliert das Argument `funds` (R, Python, Julia); `simulation(..., funds = …)` ergibt den üblichen Fehler der Sprache für ein unbekanntes Argument. `funds_costs()` und `print.SimLevFundsCosts` bleiben unverändert.
- Warum: Version 0.10.0: Der alte Fondsmodus wird durch den Fonds-Wrapper `wrapper_config()` ersetzt (folgender Eintrag), für den `funds_costs()` der Kostenbaustein ist; innere Spreads gelten unverändert, daher der Standard 0.

## 2026-10-26 – Schnittstelle 0.5.0 festgehalten
- Was: Erste Festschreibung der öffentlichen Schnittstelle von R, Python und Julia 0.5.0 (Stand 0.9.0: neue Namen, `simulation()` mit Bausteinen, Aufrufer umgestellt, Argumentordnung). R 113 Funktionen und 75 S3-Methoden, Python 118 Funktionen, 77 Methoden und 52 Klassen, Julia 128 Funktionen, 75 Methoden und 9 Typen.
- Warum: Spätere Erweiterungen sollen die Schnittstelle nur gezielt und nachvollziehbar ändern; die Tests in allen drei Sprachen prüfen dagegen.
