# core/ – Bibliothek slc (SimLev core)

Kanonische Quellen der Bibliothek slc und der geteilten Kerne, die R, Python und Julia gemeinsam nutzen.
**Nur hier ändern**, danach `python3 core/sync.py --write`; `--check` prüft die Kopien
(SHA-256), `core/slc_constants.h` gegen den Generator und die Meldungstabellen gegen `meldungen.tsv`.
Welche Datei wohin kopiert und wie übersetzt wird, steht allein in der Bau-Tabelle `core/dateien.tsv` (eine Zeile je
Quelldatei in `core/`, `r/src`, `r/R`, `python/src`, `python/simlev`, `julia/src`, `julia/deps/core`; Spalten
`ziel_r`, `ziel_py`, `ziel_jl` für die Kopien, `platz` für die Reihenfolge). Daraus erzeugt `core/sync.py --write`
`r/src/Makevars`, `Makevars.win` (eine Regel je `.cpp`, abhängig von allen mittelbar eingebundenen Kopfdateien),
`Collate` in `r/DESCRIPTION` und `python/MANIFEST.in`; `python/setup.py` und `julia/deps/build.jl` lesen ihre Quellen
aus der Kopie der Tabelle. `--check` meldet jede Datei der genannten Ordner, die nicht in der Tabelle steht.

**Sprache (seit 1.6.0):** Übersetzt wird nur C++ (`-std=gnu++17 -O2 -ffp-contract=off -fno-fast-math` in allen
drei Builds, `r/src/Makevars`, `python/setup.py`, `julia/deps/build.jl`); bis 1.5.2 war slc C99 (`slc_*.c`). Die
Dateien sind im gemeinsamen Teil von C und C++ geschrieben (keine Klassen, keine Templates, `<math.h>` mit
double-Aufrufen); die öffentliche Schnittstelle (`slc.h`, `slc_*.h`, `cabi_*.cpp`) hat C-Bindung
(`extern "C"`), die exportierten Symbole und die `ccall`s sind unverändert. Alle Deklarationen tragen `SL_NOTHROW`
(`__attribute__((nothrow))` unter GCC/Clang in C++, sonst leer): slc wirft nie; ohne die Angabe legt g++ an jedem
Aufruf über Dateigrenzen Ausnahmepfade an und ordnete die heiße Schleife des MS-GARCH-Gradienten anders (Julia-Fit
7 % langsamer). Mit ihr ist der Maschinencode jeder Kerndatei gleich dem mit `-fno-exceptions`. Belegt bitgleich gegen R 1.5.2
(Gleichlauf und Zufallsprüfungen gegen `rlib152`, Ergebnisse der Bench-Aufgaben Byte für Byte); seit 1.6.2 mit
genaueren Formeln (expm1/log1p, CAGR, Copula-Dichte) und Householder + QL statt Jacobi, Referenz R 1.6.2 (`rlib162`), seit 1.6.3 R 1.6.3 (`rlib163`, Zufallsreferenzen inhaltlich gleich 1.6.2), seit 1.6.4 R 1.6.4 (`rlib164`), seit 1.6.6 R 1.6.6 (`rlib166`).

| Datei | Inhalt |
|---|---|
| `slc.h` | öffentliche Schnittstelle (C-ABI, `extern "C"`): Kontext `sl_ctx`, Generator `sl_rng`, Ziehungen, Verteilungen |
| `slc_gkx_internal.h` | interne Hilfen: Gleitkomma-Schutz, Abbruchprüfung; seit 1.6.3 Quantil Typ 7 (`slc_quantile7`, für Bandbreite und CDaR); die NaN-Regeln `slc_quiet`/`slc_lnan` (1.6.4 bis 1.6.6) entfallen mit der Fehlwert-Regel |
| `slc_constants.h` | **erzeugt** von `gen_constants.py` (nicht von Hand ändern) |
| `slc_gkx_ctx.cpp` | Fehler, Warnungen, Benutzerabbruch ohne `longjmp` |
| `slc_gzu_rng.cpp` | xoshiro256**, SplitMix64-Seeding, Sprung um 2^128, Ströme, Gleichverteilung |
| `slc_gzu_sample.cpp` | ganze Zahlen (Lemire), Stichproben (seit 1.7.0 gewichtet ohne Zurücklegen über einen Fenwick-Baum), normal (Inversion), exponentiell, geometrisch, Gamma (Marsaglia–Tsang), Chi-Quadrat |
| `slc_gsp_normal.cpp` | `erfc`, `pnorm`, `qnorm`, `dnorm` |
| `slc_gsp_special.cpp` | `lgamma`, unvollständige Beta, `pt`, `qt`, `plogis`, `qlogis` |
| `slc_gel_elem.h`, `slc_gel_elem.cpp` | seit 1.7.0: Elementarfunktionen an einer Stelle (`sl_exp` … `sl_hypot`; `sl_libm_*` mit Absicht über die libm des Systems nur in Nachbauten von R-Grundfunktionen); alle 14 eigen in double ohne fma und long double: `exp`, `log`, `log1p`, `log2`, `log10` (Tang 1989, 1990), `expm1`, `tanh` (Tang 1992), `pow` (log als Paar, exp eines Paars; exakte Fälle `pow(x, -1)`, `pow(x, 2)`, `pow(x, 0.5)`), `hypot` (Dekker 1971), `atan`, `asin` (Tabellen), `sin`, `cos`, `tan` (Reduktion nach Cody, Waite 1980 und Payne, Hanek 1983, Tabelle `i pi/64`). `sl_r_pow1`, `sl_r_pow`, `sl_r_pow_rec` (`slc_gel_rbase.cpp`) rechnen mit `sl_pow`, die Fassungen `*_libm` mit der libm für R's `^` in den Sprachschichten. Prüfung: `tests/werkzeuge/numerik/elem.py --check`, `elem_abnahme.py` (auch `--gross`), `pruefsumme.py` |
| `slc_gla_linalg.h` | Schnittstelle von linearer Algebra, Matrixprodukt, kleinsten Quadraten, Stineman, Spline und Kerndichte (eingebunden von `slc.h`) |
| `slk_gnu_la.h` | kompensierte Summen (Neumaier), Normen, NA, stabile Sortierung; seit 1.6.4 Mittel und Stichprobenvarianz `slc_mean`/`slc_var_m` (GARCH, MS-GARCH, GPD, Kerndichte) |
| `slc_gla_linalg.cpp` | Cholesky, Band-Cholesky, Dreieckslöser, SPD-Löser (seit 1.7.0 mit geschätzter reziproker Kondition in der 1-Norm nach Hager/Higham), log det, symmetrische Eigenwerte (Householder-Tridiagonalisierung und implizites QL, seit 1.6.2; bis 1.6.1 zyklisches Jacobi) |
| `slc_gla_matmul.cpp` | Matrixprodukt `A B`, `X'Y`, `X Y'` mit fester Summationsreihenfolge |
| `slc_gla_lsq.cpp` | kleinste Quadrate (Householder-QR, begrenzte Spaltenpivotisierung; seit 1.7.0 normierter Spiegel auch bei Unterlauf), Logit-IRLS |
| `slc_gla_stine.cpp` | Stineman-Interpolation |
| `slc_gla_spline.cpp` | kubischer Glättungsspline (Reinsch, GCV, Spur nach Hutchinson/de Hoog), Vorhersage |
| `slc_gmo_kde.cpp` | Gauß-Kerndichte (seit 1.7.0 direkt bis n ngrid = 1e8), Bandbreite nach Silverman |
| `slc_gop_opt.h`, `slc_gop_opt.cpp`, `slc_prn_opt_test.cpp` | Optimierer BFGS (Wolfe-Liniensuche), projizierter BFGS, Nelder-Mead, numerischer Gradient; Rückfrage an den Host und `sl_minimize`; Prüffunktionen (Quellen: Nocedal/Wright, Bertsekas, Kelley, Nelder/Mead, Lagarias u. a., Gill/Murray/Wright, Moré/Garbow/Hillstrom) |
| `slc_models.h`, `slc_gmo_garch.cpp`, `slc_gmo_gpd.cpp`, `slc_abh_dcc.cpp`, `slc_gfe_msgarch.cpp`, `slc_gmo_msgarch.cpp`, `slc_boo_boot.cpp`, `slc_gfe_boot.cpp` | Modelle: GARCH/GJR(1,1) (ML, Umparametrisierung, Rückfall Momente), GPD (ML, Startwerte nach Hosking/Wallis), DCC(1,1) (Filter, BFGS, Rückfall Nelder-Mead), MS-GARCH (Filter, Starts aus HMM-EM und Rangeinteilung, BFGS, Viterbi; seit 1.6.3 Vorwärts-Rückwärts-Schritt `sl_hmm_fb` und gleitendes Mittel `sl_roll_mean` auch für `slk_por_research.h`), Bootstrap-Kerne mit Strom `sl_rng`; seit 1.7.0 Rückfall der GARCH-Schätzung bei Randlösung auf konstante Schwankung, GJR-Persistenz mit dem Anteil der Verlusttage der Residuen, stationäre Erwartungen der parallelen MS-GARCH-Varianzpfade (`sl_msgarch_uncvar`) als Start (bis 1.7.0) und Langfrist-Varianz des MS-GARCH-Bootstraps; seit 1.7.1 geglättete Regimewahrscheinlichkeiten (`sl_msgarch_smooth`, Kim 1994) für Start aus den Daten und Regimemittel, Warnmerker zu großer Pfadvolatilität in `sl_boot_ms_garch`, reset um das Spaltenmittel mit Prüfung (`sl_boot_reset_check`) und Münzwurf je Segment auch für das erste, evt mit Kopplung `joint` und Randtag nach der nächsten Überschreitung, GARCH-Rand mit omega relativ zur Stichprobenvarianz, Startvarianz der GARCH-Pfade nur bei Langfrist-Volatilität im 0,5- bis 2-Fachen der Daten und Warnmerker (Persistenz ab 0,99 bzw. ab 1, Langfrist-Niveau) aus `sl_garch11_estimate` (Quellen: Bollerslev, Glosten/Jagannathan/Runkle, Pickands, Davison/Smith, Hosking/Wallis, Engle, Haas/Mittnik/Paolella, Hamilton, Baum u. a., Viterbi, Efron, Künsch, Politis/Romano, Wu, Liu, Mammen, Barone-Adesi u. a.; eigener SimLev-Code) Aufteilung: `slc_boo_boot.cpp`: `sl_boot_ms_garch`, `sl_boot_reset_check`; `slc_gfe_msgarch.cpp`: `sl_roll_mean`; `slc_gmo_msgarch.cpp`: `sl_hmm_fb`, `sl_msgarch_uncvar`, `sl_msgarch_smooth`. |
| `slc_gel_rbase.h`, `slc_gka_rbase.h`, `slc_gla_rbase.h`, `slc_gnu_rbase.h`, `slc_gop_rbase.h`, `slc_gel_rbase.cpp`, `slc_gka_rbase.cpp`, `slc_gla_rbase.cpp`, `slc_gnu_rbase.cpp`, `slc_gop_rbase.cpp`, `slc_gnu_rbase_sort.cpp`, `slc_gnu_rbase_cov.cpp` | Grundfunktionen mit R-Regeln **für Python und Julia** (R rechnet sie selbst; nicht in `slc.h`); nur `slc_gel_rbase.cpp`, `slc_gka_rbase.cpp`, `slc_gla_rbase.cpp`, `slc_gnu_rbase.cpp` und `slc_gop_rbase.cpp` und `slc_gel_rbase.h`, `slc_gka_rbase.h`, `slc_gla_rbase.h`, `slc_gnu_rbase.h` und `slc_gop_rbase.h` gehen auch nach `r/src/` (`sl_r_sum` für die Summen der Tagesengine `slk_sim_engine.h`, die Grundfunktionen und `sl_r_zeroin2` der Auswertung `slk_sim_evaluate.h`, die Auswertung je Pfad der Entnahme `slk_ent_withdrawal.h`), seit 1.7.0 auch `slc_gnu_rbase_sort.cpp`, dazu `slc_gnu_rbase_cov.cpp` (Bausteine der gemeinsamen Kerne; R selbst ruft sie nicht): `sum`, `prod`, `mean`, `var`, `cumsum`/`cumprod`/`cummax`/`cummin`, `rowSums`/`colSums` (seit 1.7.0 nach der Summen- und Mittelregel des Kerns in double, bis 1.6.6 long double wie R; seit 1.6.3 `colSums`/`colMeans` auch über ausgewählte Zeilen ohne Kopie, `sl_r_colsums_idx`), `^`, R's `log` (`sl_r_log1`, seit 1.6.3 auch für HMM-EM und Entnahme), Kalender (`sl_r_civil_from_days`/`sl_r_days_from_civil`, seit 1.6.3 hier; seit 1.7.0 rechnen Python und Julia Tag ↔ Jahr/Monat/Tag nur noch damit, Hüllen `slc_r_civil`/`slc_r_days` bzw. `_rb_civil`/`_rb_days`), `round`/`signif` (`sl_r_fround`/`sl_r_fprec`, seit 1.6.3 hier, auch für den Tarif), `approx` (Interpolation je Punkt wie `approx1` von `stats::approx`, seit 1.5.0; Prüfung `approx_fuzz.R`), `order`, `rank`, `sort(partial =)`, `quantile` Typ 1–9, `tabulate`, `findInterval`, `cov`/`cor` (pearson, kendall; alle `use`). Seit 1.7.0 rechnen sie wie die SimLev-eigenen Kerne ohne long double (Summen- und Mittelregel des Kerns, `slk_gnu_la.h`; bis 1.6.6 absichtlich in long double, bitgleich zu R); long double bleibt nur beim Lesen und Formatieren von Zahlen (`slc_gnu_rbase_num.cpp`). Prüfung gegen R 4.3.3 (≥ 10.000 Zufallsfälle je Kern). Hüllen: `python/src/_ext_gel.cpp`, `python/src/_ext_gka.cpp`, `python/src/_ext_gla.cpp`, `python/src/_ext_gnu.cpp`, `julia/src/r/rbase_c.jl` Aufteilung: `slc_gel_rbase.h`: `sl_r_log1`; `slc_gka_rbase.cpp`: `sl_r_civil_from_days`, `sl_r_days_from_civil`; `slc_gnu_rbase.cpp`: `sl_r_sum`, `sl_r_colsums_idx`, `sl_r_fround`, `sl_r_fprec`; `slc_gop_rbase.cpp`: `sl_r_zeroin2`. |
| `slc_gka_rbase_date.cpp`, `slc_gnu_rbase_num.cpp` | wie `slc_g*_rbase*` nur für Python und Julia: Datumsformat und -lesen (`format.Date`/`strftime` in der C-Locale, `as.Date(x, "%Y-%m-%d")`, proleptisch gregorianisch; dokumentierte Umwandlungen aus `?strptime` textgleich zu R) und weitere long-double-Wege von R (`R_strtod`, `%%`, `%/%`, `scientific()` von `formatReal`), mit denen Julia die Nachbildung `ld80.jl` und Python `numpy.longdouble` ablöst. Schalter, Breiten und E/O im Datumsformat wie glibc unter Linux, `digits.secs` für `%OS`. Prüfung: Gleichlauf (`date_fuzz*`, `rbase_fuzz*`) |
| `slc_gnu_rbase2.h`, `slc_gnu_rbase_clust.cpp`, `slc_gnu_rbase_vec.cpp`, `slc_gnu_rbase_cor.cpp`, `slc_gnu_rbase_smooth.cpp`, `slc_gmo_rbase_models.cpp`, `slc_gfm_rbase_fmt.cpp` | seit 1.6.0, für Python und Julia; `slc_gnu_rbase2.h`, `slc_gnu_rbase_clust.cpp`, `slc_gnu_rbase_vec.cpp` (seit 1.7.0), `slc_gnu_rbase_cor.cpp` (für `cov2cor` in `slc_por_pf.cpp`) und `slc_gnu_rbase_smooth.cpp` gehen auch nach `r/src/` (Bausteine der gemeinsamen Kerne; `core/dateien.tsv`, Spalte `ziel_r`), `slc_gmo_rbase_models.cpp` und `slc_gfm_rbase_fmt.cpp` nicht: die bis 1.5.2 je Sprache doppelten Nachbildungen `dist`/`hclust` (Lance-Williams nach `hclust.f`), `cut`/`.bincode`, `seq.int(length.out)`, `median`, seit 1.7.0 auch `utils::combn` (`sl_r_combn`; Python und Julia, R ruft `combn` selbst), `from:to`, `seq.default` mit `length.out` und `by` sowie `cut` mit einer Intervallzahl (bis 1.6.6 Nachbildungen nur in Python/Julia: `withdrawal`, `dependence`, `param_search`; Fehler als Code `SL_SEQ_*`/`SL_CUT_*`, die Texte setzen die Sprachen), `cor`/`cov` mit Rängen (kendall, spearman, alle `use`, paarweise), `cov2cor`, `scale`, `regularize.values`, `filter` (Faltung, rekursiv), `p.adjust`, `ecdf` und das Zahlformat: `formatReal`/`encodeReal`, `as.character` für Zahlen, `formatC` (`str_signif`) und `sprintf` mit R's Vektorsemantik über `snprintf` der C-Bibliothek (eine Fassung statt zwei je Sprache). Die Sprachen behalten dünne Hüllen (Argumente, NA-Kennung, Rückgabe); Funktionen als `ties` von `approx` rechnet der Host über die Gruppennummern des Kerns. Hüllen: `python/src/_ext_gfm.cpp`, `python/src/_ext_gmo.cpp`, `python/src/_ext_gnu.cpp`, `julia/src/r/rbase_c2.jl`. Prüfung: Gleichlauf `clust_fuzz.R`, `vec_fuzz.R`, `folge_fuzz.R` (seit 1.7.0, gegen R 1.6.6), `cor_fuzz.R`, `padj_fuzz.R`, `fmt_fuzz.R` (und `approx_fuzz.R` mit `filter`) gegen R 1.5.2. Seit 1.6.3 stehen die NA-Hilfen dieser Dateien einmal in `slc_gnu_rbase2.h` (`slr_bits_d`, `slr_is_na`, `SLR_NA`, `SLR_NAN`) |
| `gen_constants.py` | Konstanten, Bernoulli-Zahlen, zeta(k), Stützwerte und Taylor-Polynome, Sprungpolynom, selbst angepasste rationale Näherungen für `qnorm` (nur Standardbibliothek) |
| `meldungen.tsv`, `gen_meldungen.py` | seit 1.6.0: Code→Text-Tabellen der Tagesengine (Warnungen, Abbrüche, `details`-Ausgaben, Anlässe, Steuerbezeichnungen) und der Auswertung (Ursachen, Warnungen) aus einer Quelle; der Generator (nur Standardbibliothek) schreibt `r/R/meldungen.R`, `python/simlev/_meldungen.py` und `julia/src/meldungen.jl` (nicht von Hand ändern). Die Auswahl der Texte und ihre Argumente bleiben je Sprache in `.sim_engine_signal`/`.sim_engine_detail`, `.sim_eval_detail`/`.sim_eval_warn` und den Gegenstücken |
| `slc_gka_prep.h`, `slc_gpa_prep.h`, `slc_ind_prep.h`, `slc_gka_prep.cpp`, `slc_gpa_prep.cpp`, `slc_ind_prep.cpp` | seit 1.6.0: Kerne für Wirtsfunktionen großer Fälle (eigener SimLev-Code, Regeln von SimLev 1.5.2): Threads (`sl_par_threads`, `sl_par_run`; POSIX mit `SLC_THREADS`, Ergebnis unabhängig von der Zahl; Höchstwert `sl_nprocs`, unter Linux seit 1.7.0 die erlaubten Prozessoren: Affinität, CPU-Kontingent der cgroup), Kalenderauffüllung von `simulation()` (`sl_cal_index`, `sl_cal_fill_real`, `sl_cal_fill_int`; bis 1.5.2 R `merge()`, Python und Julia je eine Schleife), Momentum-Scores (`sl_mom_back`, `sl_mom_score`; Rückblick ganzzahlig über den Kalender, LOCF, `rowMeans` über `sl_r_rowsums` nach der Summenregel des Kerns). Hüllen: `r/src/b_gka.cpp`, `r/src/b_gpa.cpp`, `r/src/b_ind.cpp`, `python/src/_ext_gka.cpp`, `python/src/_ext_gpa.cpp`, `python/src/_ext_ind.cpp`, `julia/src/gka_slib_prep.jl`, `julia/src/ind_slib_prep.jl`. Prüfung: Gleichlauf `cal_fuzz.R`, `mom_fuzz.R` gegen R 1.5.2 Aufteilung: `slc_gka_prep.cpp`: `sl_cal_index`, `sl_cal_fill_real`, `sl_cal_fill_int`; `slc_gpa_prep.cpp`: `sl_par_threads`, `sl_par_run`, `sl_nprocs`; `slc_ind_prep.cpp`: `sl_mom_back`, `sl_mom_score`. |
| `slc_boo_bootpath.cpp` | seit 1.6.0: Pfadaufbau im Bootstrap (`sl_boot_path`: Kurspfade, Hebelprodukte, Zusatzreihen und Niveau-Variante eines Pfads in einem Aufruf; bis 1.5.2 `.build_path` je Sprache; seit 1.6.3 `sl_boot_path_src`: die Renditen als Zeilen `idx` der Quellrenditen mit Schrittweiten, ohne die Kopie `returns[idx, ]` je Pfad, Bit für Bit wie `sl_boot_path` auf der Kopie; Hüllen nur Python `slc_boot_path_src` und Julia per `ccall`, in R ohne messbaren Gewinn). Prüfung: `boot_fuzz.R` |
| `slc_abh_tcop.cpp`, `slc_gop_opt_fmin.cpp` | seit 1.6.0: Profil-Likelihood der t-Copula ganz im Kern (`sl_tcop_fit` für `copula_fit`/`dependence_analysis`, `sl_tcop_nu` für `scenario_copula`; qt über `sl_qt_mt` auf mehreren Threads, im eigenen Abschnitt von `slc_gsp_special.cpp`) und Brent fmin wie `stats::optimize` als Frage/Antwort (`sl_fmin_init`/`_ask`/`_tell`, `sl_fmin`; Herkunftsblock, übersetzt über die bis 1.5.2 vorhandenen Ports). Seit 1.7.0 ruft nur `sl_cop_fit` die bivariate Profil-Likelihood (kein Sprachweg mehr; Warnungen von qt kommen aus dem Kern). Prüfung: `copula_fuzz.R` |
| `slc_gka_kal.h`, `slc_kon_kal.h`, `slc_gka_kal.cpp`, `slc_kon_kal.cpp` | seit 1.7.0: Kalender-, Füll- und Haltebausteine (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung): Periodenschlüssel und -enden je Woche (ISO)/Monat/Quartal/Jahr (`sl_kal_key`, `sl_kal_ym`, `sl_kal_period_last`), Monatsaddition mit Begrenzung auf das Monatsende (`sl_kal_monat`, auch für `sl_mom_back`; `sl_kal_add_months`) und ohne sie wie `seq.Date` (`sl_kal_seq_month`, dieselbe Monatsrechnung; `planning_lumpsum_vs_dca` in Python/Julia), Jahrestage (`sl_kal_anniv_ends`), as-of wie `findInterval` (`sl_kal_asof`), Halten von Entscheidungszeilen (`sl_kal_hold`), `match` auf Tagen (`sl_kal_match`), Füllen einer Spalte je Rolle (`sl_kal_spalte`: LOCF, linear über `sl_r_approx`, Stineman über `sl_stineman`, NA → 0; einzige Füllstelle für die späteren Rollen `kurs`/`stufe`/`ereignis`), Ausführungszeilen von Terminen auf Handelstagen (`sl_kal_termin`; einzige Stelle, die Termine auf Handelstage legt, `tactical_simulation`), die Datenaufbereitung (Kalender und Spaltenschritt von `series_align`: `sl_kal_kalender`, `sl_kal_align_col`; `series_align_macro`: `sl_kal_macro`; `series_splice`: `sl_kal_splice`; Umrechnen in `series_deflate` und `series_convert_currency`: `sl_kal_umrechnen`), dazu ohne Aufrufer in 1.7.0 `sl_kal_ppy` (Perioden je Jahr), `sl_kal_fenster` (Fenster in Zeilen oder Kalendertagen; zeilenweise Bezüge in `sl_kal_macro`), `sl_kal_pfadtage`. Hüllen: `r/src/b_gka.cpp`, `r/src/b_kon.cpp`, `python/src/_ext_gka.cpp`, `python/src/_ext_kon.cpp`, `julia/src/gka_slib_kal.jl`, `julia/src/kon_slib_kal.jl`. Prüfung: Gleichlauf `kal_fuzz.R`, `handel_fuzz.R`, `folge_fuzz.R`, `aufb_fuzz.R`, `mom_fuzz.R`, `cal_fuzz.R` gegen R 1.6.6 Aufteilung: `slc_gka_kal.cpp`: `sl_kal_key`, `sl_kal_ym`, `sl_kal_period_last`, `sl_kal_monat`, `sl_kal_add_months`, `sl_kal_seq_month`, `sl_kal_anniv_ends`, `sl_kal_asof`, `sl_kal_hold`, `sl_kal_match`, `sl_kal_spalte`, `sl_kal_termin`, `sl_kal_kalender`, `sl_kal_ppy`, `sl_kal_fenster`, `sl_kal_pfadtage`; `slc_kon_kal.cpp`: `sl_kal_align_col`, `sl_kal_macro`, `sl_kal_splice`, `sl_kal_umrechnen`. |
| `slc_ind_sig.h`, `slc_ind_sig.cpp` | seit 1.7.0: Signal-Bausteine (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung): Kauf- und Verkaufsbedingungen der `signal_*` (Kurs gegen Mittel mit Band `sl_sig_band`, Rendite über n Handelstage `sl_sig_momentum`, Schwellen `sl_sig_threshold`, zweite Reihe `sl_sig_cross`, Abstand zum laufenden oder gleitenden Hoch `sl_sig_drawdown`), Verzögerung und Fortschreiben auf Handelstagen (`sl_sig_run`; die Maske kommt als Argument von `trading_mask`; Argument `tol` für eine spätere Gleichstandsregel, in 1.7.0 nur 0), beides in einem Aufruf (`sl_sig_signal`), `signal_state` (`sl_sig_state`) und `signal_combine` dreiwertig wie R (`sl_sig_combine`, mit der Namensquelle für den R-Weg mit Attributen); Ereignisspalten nur über `sl_kal_spalte` (Rolle Ereignis), alle Vergleiche über eine innere Funktion. Hüllen: `r/src/b_ind.cpp`, `python/src/_ext_ind.cpp`, `julia/src/ind_slib_sig.jl`. Prüfung: Gleichlauf `sig_fuzz.R` gegen R 1.6.6 |
| `slc_idx_idx.h`, `slc_kon_idx.h`, `slc_idx_idx.cpp`, `slc_kon_idx.cpp` | seit 1.7.0: Indexreihen (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung): Anleihe-Index konstanter Laufzeit exakt oder über Duration und Konvexität, dazu Duration und Konvexität je Tag (`sl_idx_bond`; Kuponertrag in einer inneren Funktion), Geldmarkt-Index (`sl_idx_money_market`), währungsgesicherte Reihe (`sl_idx_hedged`), Total-Return-Index (`sl_idx_total_return`) und gehebelte Reihe mit Knock-out (`sl_idx_leverage`); Tagesrenditen in der Klammerung von R mit der NaN-Regel von R (`slc_lnan`; Kursrenditen über `sl_ret_quot`), Index über `sl_r_cumprod`; Füllen nur über `sl_kal_spalte` (Index von `series_leverage`: Rolle Kurs, Dividenden: Rolle Ereignis); datenabhängige Abbrüche als Zeile, die Texte setzen die Sprachen. Hüllen: `r/src/b_idx.cpp`, `r/src/b_kon.cpp`, `python/src/_ext_idx.cpp`, `python/src/_ext_kon.cpp`, `julia/src/idx_slib_idx.jl`, `julia/src/kon_slib_idx.jl`. Prüfung: Gleichlauf `idx_fuzz.R` gegen R 1.6.6 Aufteilung: `slc_idx_idx.cpp`: `sl_idx_bond`, `sl_idx_money_market`, `sl_idx_hedged`, `sl_idx_total_return`; `slc_kon_idx.cpp`: `sl_idx_leverage`. |
| `slc_por_pf.h`, `slc_por_pf.cpp` | seit 1.7.0: Portfolio-Schätzer (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung in den früheren Dateien `optimize.R/.py/.jl`): Kovarianzschätzer sample, ledoit_wolf, ewma, denoise, gerber, gerber_a1 (`sl_pf_cov`, mit Faktor für die Perioden je Jahr), Risikoparität mit Budgets (`sl_pf_risk_parity`), Hierarchical Risk Parity (`sl_pf_hrp`) und die Test-/Trainingsmasken einer Aufteilung von `portfolio_cpcv()` (`sl_pf_cpcv_masks`); Bausteine `sl_r_cov`, `sl_crossprod`, `sl_matmul`, `sl_eigen_sym`, `sl_r_cov2cor`, `sl_r_dist`/`sl_r_hclust`, `sl_solve_spd`; logische Werte mit NA und die NaN-Regel wie R. Datenabhängige Meldungen (Ledoit-Wolf nicht definiert, Warnungen von `cov2cor`, Rohmeldungen von R) als Code, die Texte setzen die Sprachen; Fehler der Bausteine als Code 4 mit dem Text des Bausteins, damit die Sprache vorher die Warnungen ausgibt. Die Kennzahlen (`.opt_summary`, `portfolio_risk_contributions()`, CPCV) rechnet `research_vec` (ops 26–30, 41). Hüllen: `r/src/b_por.cpp`, `python/src/_ext_por.cpp`, `julia/src/por_slib_pf.jl`. Prüfung: Gleichlauf `pf_fuzz.R` gegen R 1.6.6 |
| `slc_boo_bst.h`, `slc_ueb_bst.h`, `slc_boo_bst.cpp`, `slc_ueb_bst.cpp` | seit 1.7.0: Hilfsrechnungen des Bootstraps (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung in den früheren Dateien `bootstrap.R/.py/.jl`): Zuteilung der Pfade auf ESS-Kombinationen (`sl_bst_ess_alloc`), Randschätzung GPD-ML / Momente / empirisch / Standard (`sl_bst_fit_tail`), Ränder und Kern der Verfahren evt und tails (`sl_bst_tail_info`), Regime aus rollierender Volatilität (`sl_bst_regime_info`), Vorbereitung der MS-GARCH-Verfahren nach dem Fit: Regimemittel, AR-M, Langfrist-Varianz, zeitvariable Übergänge, standardisierte Residuen, Pools, stationäre Verteilung, seit 1.7.1 Start der Pfade aus den Daten und Kennzahlen (Stichprobenvarianz, Trennung der Regime mit Hinweisgrenze) (`sl_bst_ms_info`) und die Richtung der Kennzahlen im gepaarten Vergleich von `summary()` einer Studie (`sl_bst_richtung`, seit 1.7.0 mit Argument `regel`: 1 für die Studie mit sd/lpm/taxes kleiner und neutralen Kennzahlen, 0 wie bis 1.6.6 für `param_plateau`); seit 1.7.0 Randschätzung mit Abbruchcodes unter 5 bzw. bei lauter gleichen Überschreitungen und Langfrist-Varianz des MS-GARCH nach Regel 1; Bausteine `sl_r_quantile`, `sl_r_mean`, `sl_r_var`, `sl_r_median`, `sl_r_fround`, `sl_r_seq_out`, `sl_gpd_fit`, `sl_lsfit`, `sl_logit_irls`, `sl_msgarch_stat`, `sl_rolling_vol(_days)`, `sl_assign_regimes`, `sl_estimate_trans_mat`; NaN-Regel, `max`/`min` und `&&` mit NA wie R. Datenabhängige Meldungen (Standardstufe, Rohfehler von `quantile` und `if`) als Code, die Texte setzen die Sprachen; Warnungen der Regressionen ohne Zusammenfassen in Reihenfolge. Blocklänge, gewichtete Quantile, Wahrscheinlichkeiten, gewichtetes Mittel und ESS je Verfahren rechnet `research_vec` (ops 31–34, 42), seit 1.7.0 auch die übrigen Zahlen von `bootstrap()`, `bootstrap_validate()`, `bootstrap_study()` und `bootstrap_study_metrics()` (op 56: Gewichte, Versuche, häufigste Länge, Kennzahlen, Niveau einer Rate, automatische Blocklänge, seit 1.7.0 Stichprobenmittel und Prüfung von reset; op 33 seit 1.7.0 mit Wilson-Intervall). Hüllen: `r/src/b_boo.cpp`, `r/src/b_ueb.cpp`, `python/src/_ext_boo.cpp`, `python/src/_ext_ueb.cpp`, `julia/src/boo_slib_bst.jl`, `julia/src/ueb_slib_bst.jl`. Prüfung: Gleichlauf `bst_fuzz.R` gegen R 1.6.6 Aufteilung: `slc_boo_bst.cpp`: `sl_bst_ess_alloc`, `sl_bst_fit_tail`, `sl_bst_tail_info`, `sl_bst_regime_info`, `sl_bst_ms_info`; `slc_ueb_bst.cpp`: `sl_bst_richtung`. |
| `slc_ueb_ps.h`, `slc_ueb_ps.cpp` | seit 1.7.0: Parametersuche (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung in den früheren Dateien `param_search.R/.py/.jl`): Rasterwerte einer Dimension (`sl_ps_levels`: `seq` mit Schritt oder Anzahl, Log-Raster, `round`, `unique`; für R der Typ integer von `seq()` bei ganzzahlig getypten Grenzen), Abbildung gleichverteilter Zahlen auf Stellen bzw. Werte (`sl_ps_map`), Ziehung des Versuchsplans mit Strom `sl_rng` (`sl_ps_lhs`: je Spalte `sample` und `runif` bzw. `runif`), Nachbarn im Raster über Zellen und Versätze bzw. paarweise (`sl_ps_neighbours_grid`, CSR in zwei Aufrufen) und im rangskalierten Raum (`sl_ps_neighbours_knn`: `rank`, euklidischer Abstand über `sl_r_dist`, stabile Ordnung); Argument `regel` für die Korrekturstufe vorgesehen (heute nur 0). Das Plateau (Mittel, ungünstigster Wert, gültige Nachbarn, Reihenfolge der Punkte nach dem Plateau) rechnet `research_vec` (op 35). Hüllen: `r/src/b_ueb.cpp`, `python/src/_ext_ueb.cpp`, `julia/src/ueb_slib_ps.jl`. Prüfung: Gleichlauf `ps_fuzz.R` gegen R 1.6.6 |
| `slc_aus_da.h`, `slc_aus_da.cpp` | seit 1.7.0: Rechnungen der Auswertung `result_analysis()` (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung in den früheren Dateien `deep_analysis.R/.py/.jl`): `sl_da_rf` (Zins je ausgewerteter Rendite, kumulierter Log-Zins, Zins p. a.; Zähler der NaN aus `log1p`/`log` für R's Warnung), `sl_da_periods` (Monats- bzw. Jahresenden über `sl_kal_period_last` und die Periodenrenditen), `sl_da_drawdowns` (Episoden unter dem Hoch, stabil nach Tiefe sortiert), `sl_da_metrics` (28 Kennzahlen einer Reihe und VaR/CVaR je Stufe; Maske `handel` vom Aufrufer, Zähler für R's Rohwarnungen leerer Mengen), `sl_da_rolling` (rollierende Kennzahlen auf Monatsbasis, Benchmark as-of über `sl_kal_asof`, Zähler der Monate nach dem Benchmarkende), `sl_da_benchmark` (Benchmark-Kennzahlen auf den gemeinsamen Tagen: Renditen von echtem zu echtem gemeinsamen Tag, Beta, Alpha, Tracking Error, Capture auf Monatsbasis, Korrelationen mit Warnmerkern, Information Ratio, M², Treynor), `sl_da_common` (gemeinsame Tage mehrerer Reihen), `sl_da_cor` (Korrelationen der Tages- und Monatsrenditen auf den gemeinsamen Tagen mit Code für zu wenige Tage bzw. genau eine Monatsrendite), `sl_da_reihe` (Zeilenauswahl einer Eingabereihe: stabil nach Datum, je Datum der letzte vorhandene Wert, ohne NA am Rand); `regel` (und bei `sl_da_cor` die Maske `handel`) für die Korrekturstufe vorgesehen (heute nur 0 bzw. NULL). Die Kennzahlformeln teilt die Datei mit `slk_sim_evaluate.h` (`slc_gnu_num.h`); wo die beiden Auswertungen bis 1.6.6 verschieden rechneten, gilt seit 1.7.0 die Formel von `simulation()` (Drawdown (Hoch − Wert) / Hoch, Läufe Wert < Hoch, Rauschschwelle bei Schiefe/Kurtosis). Lesen und Prüfen der Eingaben, aufgefüllte Tage (Kernstelle `trading_mask` über die Sprache), Füllen, Namen, Tabellen und Meldungen bleiben in den Sprachen; Deflationieren, die Vorbereitung der geldgewichteten Rendite (`.xirr_rate` bzw. `.cagr_q`), die Zahl der Käufe und Verkäufe, die Saisonalität und die Drawdown-Linie der Grafik rechnet seit 1.7.0 `research_vec` op 59 (`rv_da`, `slk_por_research.h`) mit den übrigen Rechnungen von `data_prep` und den gemeinsamen Hilfen (Zeitraum von `series_align()`, Bezugszeile von `series_deflate()`, Preisindex vor seinem ersten Datum, `which.min`/`which.max`, Quotient minus 1, Anteil der Zahlen als Text). Hüllen: `r/src/b_aus.cpp`, `python/src/_ext_aus.cpp`, `julia/src/aus_slib_da.jl`. Prüfung: Gleichlauf `da_fuzz.R` gegen R 1.6.6 (ausgewiesene Abweichungen), `dab_fuzz.R`, `rolling_fuzz.R`, Bereich `statistik` |
| `slc_tak_tac.h`, `slc_tak_tac.cpp` | seit 1.7.0: Rechnungen der Taktik (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung in den früheren Dateien `tactical.R/.py/.jl`): `sl_tac_weights` (Zielgewichte: nicht endlich und negativ 0, Zeilensumme, Teilen; Zähler für die Meldung), `sl_tac_regime` (Regelauswahl von `tactical_rules()`, Bedingungen über `sl_kal_spalte` mit Rolle Ereignis), `sl_tac_rotation` (Termine, Auswahl stabil absteigend über eine innere Vergleichsfunktion mit Toleranz 0, Gewichte je Termin mit sicherer Anlage, Kanarien und inverser Schwankung, Halten; Codes für die Meldungen), `sl_tac_risk_vol` (Risiko des Portfolios je Zeile: Kurse über `sl_kal_spalte`, Renditen an einer inneren Stelle, Bewegungstage, `ppy` über `sl_kal_ppy`, Risikomaß je Zeile mit den Gewichten der Zeile; bis 1.6.6 `research_vec` op 3 in `slk_por_research.h`), `sl_tac_exposure_tv` (Zielvolatilität mit expandierendem Median und Drawdown-Polster, bis 1.6.6 op 4 und 5), `sl_tac_exposure_cv` (bedingte Steuerung: Quantile je Monatsende über `sl_r_quantile`, Zustand, Termine), `sl_tac_risk_weights`, `sl_tac_blend`, `sl_tac_glide`, `sl_tac_lag` (Gewichte und Termine von `tactical_simulation()`, Ausführungszeilen über `sl_kal_termin`). Handelstage nur als Argument `handel` (Kernstelle `trading_mask` über die Sprache), `regel`/`tol` für die Korrekturstufe vorgesehen (heute nur 0). Prüfungen, Momentum-Scores, Schwankung der Rotation (`rot_vol`), Namen, Tabellen, Attribute und Meldungen bleiben in den Sprachen. Hüllen: `r/src/b_tak.cpp`, `python/src/_ext_tak.cpp`, `julia/src/tak_slib_tac.jl`. Prüfung: Gleichlauf `tac_fuzz.R` gegen R 1.6.6, `vol_fuzz.R`, `handel_fuzz.R`, Bereich `planung` |
| `slc_kon_chk.h`, `slc_sim_chk.h`, `slc_kon_chk.cpp`, `slc_sim_chk.cpp` | seit 1.7.0: Auslöser und Prüfung von Kursreihen (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung in den früheren Dateien `compute_rebal_trigger.R`/`trigger.py`/`trigger.jl` und `data_prep.R/.py/.jl`): `rebalance_trigger()` als eine Rechnung über alle Teile eines Auslösers (`sl_trig_run`: Referenz = erster Wert ohne NA, Toleranz der Schwellen, Ersatz einer Referenz 0, eigene Auslöser mit eigener Referenz und UND-Gruppen mit gemeinsamer Fortschreibung; die Sprache prüft die Teile in der bisherigen Reihenfolge und ebnet verschachteltes „or“ ein) und die Funde von `series_check()`: Datum (`sl_series_dates`: fehlend, doppelt, unsortiert, Kalenderlücke über `sl_r_median`) und je Spalte (`sl_series_scan`: Werte <= 0, Sprünge mit Spike/Split, stehende Kurse über die Zeilen einer Maske von `trading_mask`, Zusammenfassung). Fundarten als Codes, die Texte setzen die Sprachen; der Rohfehler von R bei nicht entscheidbarem Rücklauf als Code. Die Argumente `modus`/`regel` nehmen in 1.7.0 nur 0. Hüllen: `r/src/b_kon.cpp`, `r/src/b_sim.cpp`, `python/src/_ext_kon.cpp`, `python/src/_ext_sim.cpp`, `julia/src/kon_slib_chk.jl`, `julia/src/sim_slib_chk.jl`. Prüfung: Gleichlauf `chk_fuzz.R` gegen R 1.6.6 Aufteilung: `slc_kon_chk.cpp`: `sl_series_dates`, `sl_series_scan`; `slc_sim_chk.cpp`: `sl_trig_run`. |
| `slc_ent_wd.h`, `slc_ent_wd.cpp` | seit 1.7.0: Ziehung des Entnahmehorizonts von `withdrawal_simulation()` (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung in den früheren Dateien `withdrawal.R/.py/.jl`): `sl_wd_draw_horizon` für die Arten fixed, uniform, discrete, normal, triangular und sample (Typen `SL_WD_HZ_*`) aus dem übergebenen Strom `sl_rng` (fixed ohne Strom), gerundet wie R's `round()`, normal auf [min, max] begrenzt, Ergebnis `as.integer(pmax(1, ·))`; Bausteine `sl_sample`, `sl_rnorm`, `sl_runif`, `sl_r_fround`. Seit 1.7.0 auch die Rechnungen von `withdrawal_cohorts()` und `withdrawal_paths()`: Monatsraster (`sl_wd_monthly`: Monatsenden über `sl_kal_period_last`, Füllen über `sl_kal_spalte`, Monatslücke, Kurs- und Indexniveau und Monatsfaktor der Rate als Codes, Preisindex aus Rate p. a. bzw. Zahl, Monatsquotienten über `sl_ret_quot`), Kohorten (`sl_wd_cohorts`: Starts, Monate modulo nm, Produkt je Periode mit `sl_r_prod`, CAPE und Basiszins zu Periodenbeginn), Periodenwerte eines Pfads (`sl_wd_path_periods`: Quotient an den Periodenenden, Rate p. a. als Niveau über die Tage mit `sl_r_pow_rec` und `sl_r_cumprod`, Wert zu Periodenbeginn) und Inflation als Zahl je Periode (`sl_wd_infl_const`); die Pfadtage kommen aus `sl_kal_pfadtage`, die Periodenenden aus `sl_kal_anniv_ends`. Hüllen: `r/src/b_ent.cpp`, `python/src/_ext_ent.cpp`, `julia/src/ent_slib_wd.jl`. Prüfung: Gleichlauf `entp_fuzz.R` und `wdp_fuzz.R` gegen R 1.6.6, Katalog (entnahme) |
| `slc_ind_ana.h`, `slc_ueb_ana.h`, `slc_ind_ana.cpp`, `slc_ueb_ana.cpp` | seit 1.7.0: Rechnungen von `signal_analysis()` und die Periodenrenditen von `.of_returns` (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung in den früheren Dateien `analysis_tests.R/.py/.jl`, `slc_linalg.R` und `overfitting.R/.py/.jl`): `sl_ana_forward` (Stichtage, Vorwärtsrenditen), `sl_ana_bins` (Kennzahlen je Bereich und aller Stichtage mit min/max wie R, Spread mit Welch-Test bzw. Newey-West über `sl_num_lrv`, ppy über `sl_kal_ppy`; Regelbits `SL_ANA_*` für spätere Regeln vorgesehen und abgelehnt), `sl_ana_group_mean` (Mittel und Anzahl je Zelle), `sl_ana_polyfit` (Polynom über `sl_lsfit`), `sl_ana_period_returns` (expm1 der Summe der log1p je Periode in double in Zeilenfolge wie `rowsum`). Bereichsgrenzen, Beschriftungen, Handelstage und Füllen kommen vom Aufrufer. Hüllen: `r/src/b_ind.cpp`, `r/src/b_ueb.cpp`, `python/src/_ext_ind.cpp`, `python/src/_ext_ueb.cpp`, `julia/src/ind_slib_ana.jl`, `julia/src/ueb_slib_ana.jl`. Prüfung: Gleichlauf `ana_fuzz.R` gegen R 1.6.6 Aufteilung: `slc_ind_ana.cpp`: `sl_ana_forward`, `sl_ana_bins`, `sl_ana_group_mean`, `sl_ana_polyfit`; `slc_ueb_ana.cpp`: `sl_ana_period_returns`. |
| `slc_abh_dep.h`, `slc_abh_dep.cpp`, `slc_abh_scen.h`, `slc_gnu_scen.h`, `slc_por_scen.h`, `slc_sze_scen.h`, `slc_abh_scen.cpp`, `slc_por_scen.cpp`, `slc_sze_scen.cpp` | seit 1.7.0: Kennzahlen von Abhängigkeit und Szenarien (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung in den früheren Dateien `dependence.R/.py/.jl` und `scenarios.R/.py/.jl`): `sl_dep_tail` (Tail-Abhängigkeit, Teiler n q; Regelbit `SL_DEP_TEILER_K` vorgesehen), `sl_dep_regime_breaks`, `sl_dep_regime_cor`, `sl_dep_cond_stats` (Kennzahlen je Paar und Regime von `dependence_analysis()`), `sl_dep_boot` (Bootstrap der Regimevergleiche mit Strom `sl_rng`, Intervalle und p-Werte; Bits `SL_DEP_P_ZUSCHLAG`, `SL_DEP_MINDESTZAHL` vorgesehen), `sl_dep_pair_stats`, `sl_dep_path_pick` (Bit `SL_DEP_PFADE_GLEICH` vorgesehen), `sl_dep_paths_sum` (`dependence_validate()`), `sl_dep_dcc` (DCC ab den Residuen über `sl_dcc_fit`/`sl_dcc_filter`; Bits `SL_DEP_DCC_*` vorgesehen), `sl_scen_crisis` (Krisenfenster; `handel` vorgesehen). Dazu der unbedingte Teil von `dependence_analysis()`: `sl_dep_cormat` (Pearson, Spearman, Kendall als Matrizen), `sl_dep_basis` (ppy über `sl_kal_ppy`, Fenster, Korrelationsmatrizen, Tail je Paar und Quantil); `sl_dep_boot` gibt auch die Schätzwerte der Regimedifferenzen aus. Für `scenario_copula()`: `sl_scen_cop_fit` (Pseudo-Beobachtungen, Kendall-Matrix, Eigenwertkorrektur, nu der t-Copula über `sl_tcop_nu`; Randhinweis als Bitfeld, Merker für Spalten ohne Schwankung), `sl_scen_cop_draw` (Ziehung mit Strom `sl_rng`, ein Band, Verwerfung mehrerer Bänder bis 5e7 Zeilen, übrige Anlagen bedingt), `sl_scen_cop_margins` (empirische Ränder und Zusammenfassung, auch für den Vine-Weg). Für `scenario_entropy_pooling()`: `sl_scen_ep_prep` (Normierung des Priors, Mittel, Streuung um das Mittel der Annahme, Merker für Spalten ohne Schwankung), `sl_scen_ep_solve` (Zeilen der Annahmen auf `assets`/`states` nach einem Bauplan, fertige Zeilen des Hosts für `view_prob` und weitere Spalten, duale Aufgabe mit dem Optimierer `sl_minimize` statt der Rückfrage an den Host, Erfüllung mit Argument `regel` und Bitfeld, effektive Anzahl), `sl_scen_wstats` (gewichtete Zusammenfassung, Korrelation nachher mit NA bei Varianz 0, Merker für die Warnung von `cov2cor`). In `slk_por_research.h` dazu `research_vec` ops 25 (`scenario_risk`), 48 (rollierende Korrelation über `roll_cov_p`), 49 (Prüfung auf Schwankung und Blocklänge), 50 (`tail_covar`). Hüllen: `r/src/b_abh.cpp`, `r/src/b_por.cpp`, `r/src/b_sze.cpp`, `python/src/_ext_abh.cpp`, `python/src/_ext_por.cpp`, `python/src/_ext_sze.cpp`, `julia/src/abh_slib_dep.jl`, `julia/src/por_slib_dep.jl`, `julia/src/sze_slib_dep.jl`. Prüfung: Gleichlauf `dep_fuzz.R`, `depr_fuzz.R`, `scen_fuzz.R` und `ep_fuzz.R` gegen R 1.6.6 Aufteilung: `slc_abh_scen.cpp`: `sl_scen_cop_fit`, `sl_scen_cop_draw`, `sl_scen_cop_margins`; `slc_por_scen.cpp`: `sl_scen_ep_prep`, `sl_scen_ep_solve`, `sl_scen_wstats`; `slc_sze_scen.cpp`: `sl_scen_crisis`. |
| `slc_gre_ret.h`, `slc_gre_ret.cpp` | seit 1.7.0: Renditen aus Kursreihen (eigener SimLev-Code, Regeln von SimLev 1.6.6; bis 1.6.6 je Sprache eine Fassung in `dependence`, `optimize`, `planning`, `bootstrap`): `sl_ret_quot` ist die einzige Renditebildung aus Kursen für alle Kerne (einfache Rendite, Bruttoquotient, Log-Differenz, Sprungrendite zwischen positiven Werten, `(b − a) / a` und `log1p((b − a) / a)` je Paar; NaN-Regel von R; Indexreihen, Signal-Analyse, Auswertung, Rückrechnung, Datenprüfung, Szenarien, Taktik und die Indikatorkerne rufen sie, `cx` darf `NULL` sein); `sl_ret_dep` (Periodenrenditen von `.dep_returns` für `dependence_analysis()`, `tail_regression()`, `tail_covar()`, `regime_hmm()`, `scenario_copula()`), `sl_ret_opt` (einfache Periodenrenditen von `.opt_returns` mit der Regel der angebrochenen letzten Periode und die Fensterrenditen von `portfolio_rolling()` auf denselben Feldern, `ppy` über `sl_kal_ppy`), `sl_ret_roll_lo` (Fensteranfang bei `periods`), `sl_ret_period_gross` (Kalenderperioden von `portfolio_returns()`/`bootstrap_pooled()` mit Niveauprüfung und Perioden über Lücken als Codes), `sl_ret_portfolio`, `sl_ret_target`, `sl_ret_pooled` (Renditeannahme, Auswahl und Mischung von `bootstrap_pooled()`), `sl_ret_shift` (`series_shift_return()`). Periodenenden über `sl_kal_period_last` bzw. die übergebene Handelstagsmaske, Füllen über `sl_kal_spalte`; `regel`, Abschnittsgrenzen (`grenze`, `bruch`), Zustandszeilen und Zähler der Perioden ohne eigenen Kurs sind für die Korrekturstufe vorgesehen (heute nur 0 bzw. `NULL`). Prüfungen, Sortieren, Kursprüfung, Meldungstexte und die Tabellen bleiben in den Sprachen. Hüllen: `r/src/b_gre.cpp`, `python/src/_ext_gre.cpp`, `julia/src/gre_slib_ret.jl`. Prüfung: Gleichlauf `ret_fuzz.R` und `depr_fuzz.R` gegen R 1.6.6 |
| `slc_gnu_num.h` | seit 1.7.0: eine Stelle für kleine Formeln der Sprachen und Kerne (eigener SimLev-Code, Regeln von SimLev 1.6.6, `static inline`, Arbeitsfelder vom Aufrufer): Renditeformeln `sl_cagr_q`, `sl_pow1m`, `sl_geo_ret`, `sl_geo_ann`, `sl_log1mr2`, Vergleich mit Toleranz `sl_near_eq`/`sl_near_eq3` (dreiwertig wie R), Langfristkovarianz `sl_num_lrv`, seit 1.7.0 auch CVaR und CDaR (`sl_num_tail_mean`: Mittel ab dem Quantil Typ 7, `sl_num_cvar_hist`, `sl_num_cdar_hist`), Schwelle „ohne Schwankung“ `SL_SD_FLACH`, seit 1.7.0 auch die Kennzahlformeln der Auswertung, die `simulation()` (`slk_sim_evaluate.h`) und `result_analysis()` (`slc_aus_da.cpp`) teilen: Rauschschwelle `sl_num_sd_eff`, Sharpe-Quotient `sl_num_sharpe`, Downside-Abweichung `sl_num_downside`, Ulcer Index `sl_num_ulcer`, Drawdown `sl_num_dd1`, Läufe unter dem Hoch `sl_num_dd_laeufe`, Schiefe und Kurtosis `sl_num_moments` (auch `calculate_skewness`/`calculate_kurtosis` über `research_vec` op 38); das CDaR der Serenity Ratio über `sl_num_tail_mean`. Benutzt von `slk_sim_evaluate.h`, `slk_por_research.h`, `slc_abh_cop.cpp`, `slc_abh_tcop.cpp`, `slc_aus_da.cpp`; die Sprachen rufen die Formeln über `research_vec` (op 11, 38, 39). Prüfung: Gleichlauf `prec_fuzz.R`, `st_fuzz.R`, `pf_fuzz.R`, `sim_fuzz.R`, `metric_fuzz.R`, `da_fuzz.R` gegen R 1.6.6 |
| `slc_abh_cop.h`, `slc_abh_cop.cpp` | seit 1.6.6: bivariate Copula-Familien (Unabhängigkeit, Gauß, t, Clayton, Gumbel, Frank, Joe, Galambos, Tawn Typ 1/2) mit Rotationen 90/180/270: Log-Dichte, Verteilung, h-Funktionen und ihre Umkehrung (geschlossen bzw. Brent-Nullstelle `sl_r_zeroin2`), Kendalls τ und zurück (adaptive Gauß-Legendre-Quadratur), Tail-Koeffizienten, Pseudo-ML-Anpassung je Familie (`sl_cop_fit`; die fünf alten Familien Bit für Bit wie `copula_fit` bis 1.6.6; seit 1.7.0 rechnet `copula_fit` alle Familien hier, Schalter `opt` mit `SL_COP_FIT_ZEIGEN` für die Güte an den gezeigten Parametern, `edge` als Bitfeld; `.cop_ll`/`.cop_lambda` sind Hüllen auf `sl_cop_loglik`/`sl_cop_tail`, Tawn mit projiziertem BFGS), Auswahl nach AIC/BIC (`sl_cop_select`), Unabhängigkeitstest (Genest & Favre 2007). Schnittstelle für die Vine-Copula. Hüllen: `r/src/b_abh.cpp`, `python/src/_ext_abh.cpp`, `julia/src/abh_slib_cop.jl`. Prüfung: Bereich `copula`, Zufallsfamilien `cop_fuzz.R`, `copalt_fuzz.R` (alte Familien gegen R 1.6.6); Orakel pyvinecopulib 1.0.1, evd 2.3-7.1 |
| `slc_abh_vine.h`, `slc_abh_vine.cpp` | seit 1.6.6: reguläre Vine-Copulas aus den Familien von `slc_cop`: Baumwahl (R-Vine nach Dißmann et al. 2013 über den maximalen Spannbaum nach Kruskal mit |τ|, C-Vine mit Wurzel nach größter Summe |τ|, D-Vine-Pfad exakt nach Held & Karp bis 15 Reihen, darüber genähert; Vorgabe `order`), feste Kandidatennummerierung und Gleichstandsregeln, sequentielle Schätzung je Baum (Aufgaben Kante × Familie dynamisch auf Threads, Auswahl wie `sl_cop_select`; Kürzung, Unabhängigkeitstest), Kendalls τ-b wie `kendall_tau_core`, R-Vine-Matrix (`sl_vine_fit`); Ziehreihenfolge mit Stress-Bändern (dynamische Programmierung über die Kanten, `sl_vine_order`); Zahl der Paare d (d − 1) / 2 für die Formprüfung übergebener Vine-Objekte (`sl_vine_paare`, seit 1.8.3); Simulation über die inverse Rosenblatt-Transformation blockweise mit frühem Verwerfen (`sl_vine_sim`). Ergebnis unabhängig von Threads und Blockgröße. Hüllen: `r/src/b_abh.cpp`, `python/src/_ext_abh.cpp`, `julia/src/abh_slib_cop.jl`. Prüfung: Bereich `vine`, Zufallsfamilie `vine_fuzz.R`; Orakel VineCopula 2.6.1, rvinecopulib 1.0.0.1.0 |

**Geteilte C++-Kerne von R, Python und Julia:** Auch die C++-Kerne liegen hier: `slk_iho_core.h` (Aufbau, Host-Schnittstelle, `NA`),
`slk_sim_engine.h` (Tagesengine; bis 1.3.0 `simulation_core_impl.h`, `fifo_core_impl.h`,
`tax_core_impl.h`), `slk_sim_prepare.h` (Vorbereitung von `simulation()`), `slk_sim_evaluate.h`
(Auswertung von `simulation()` und XIRR), `slk_sim_tariff.h` (Einkommensteuertarif), `slk_por_research.h`
(Optimierung, Quantilsregression, HMM, rollierende Kennzahlen, Kendalls Tau) und
`slk_ent_withdrawal.h` (Entnahme), seit 1.5.1 `slk_sim_wrapper.h` (NAV der Fonds-Wrapper). Sie folgen nicht den slc-Regeln unten (eigener SimLev-Code, C++17,
Host-Makros `SIMLEV_*`) und werden nach `r/src/`, `python/src/core/` und `julia/deps/core/`
kopiert: Julia ruft sie über die C-ABI-Hülle `cabi_*.cpp`
(nur `julia/deps/core/`; `extern "C"`, Zeiger, Längen, Skalare, Fehler als Rückgabecode mit Text) per `ccall`
aus `libslc` auf (bis 1.1.0 eigene Ports). Beim Verschieben nach `core/` blieb ihr Maschinencode in R gleich
(Vergleich der Objektdateien Funktion für Funktion). Fehlwerte (Kernvertrag Regel 6): ein Zustand „fehlend“ (`x != x`), der
Kern unterscheidet nicht zwischen NA und NaN und rechnet nach IEEE (bis 1.6.6 die Regel „NA vor NaN“ über
`simlev_add`/`_sub`/`_mul`/`_div` und den linken NaN-Operanden über `slc_lnan`). An der Grenze zur Sprache setzt
`sl_na_auslass` (`slc_gkx_ctx.cpp`, Muster `SL_NA_BITS` in `slc.h`) jedes fehlende double in einem Durchgang auf das
stille NaN mit unterem Wort 1954, das R als NA zeigt: R für alle `.Call`-Ergebnisse (`r/src/init.cpp`), Python für
alle Funktionen von `simlev._ext` (`python/src/_ext.cpp`, dazu die bytearray-Ergebnisse); Julia zeigt jeden
fehlenden Wert als `NaN` (Bitmuster dort ohne Zusage, noch kein Auslass). Prüfung: `tests/werkzeuge/numerik/fehlwert.py --check` (0 Hilfen übrig). Die Spalte `exporte` von
`register/numerik.tsv` prüft `tests/werkzeuge/numerik/bindung.py` über die Bindungen (Teil von `numerik.py --check
--kanten`): jeder Export, der eine Bindung ruft, deren Rumpf die Funktion einer Zeile erreicht, steht dort.

**Tagesengine:** `slk_sim_engine.h` rechnet die Tagesschleife von `simulation()` als ein Kern mit eigenem
Zustand (C++-Strukturen statt Host-Objekten, wie `slk_sim_tariff.h`), Ereignisprotokoll (Warnungen und Abbrüche
als Codes, Texte in den Hüllen) und den Phasen: Batch- und Marktupdate, Aktivierung, Sparplan, Handel,
Rebalancing, Liquidation, Steuerphasen, Splits, Freibetrag und Abschluss mit Probelauf, `details`-Ausgaben
als Ereignisse mit Werten (Texte wortgleich in den Hüllen, mit den Warnungen verzahnt). Seit 1.4.0 rechnet
der Kern alle Läufe; die bis 1.3.0 eigenen Engines der Sprachen und die Engine-Kerne `simulation_core_impl.h`,
`fifo_core_impl.h`, `tax_core_impl.h` mit ihren Hüllen sind entfallen. Hüllen: `r/src/b_sim.cpp`, `python/src/_ext_sim.cpp`
(`sim_engine_run`), `cabi_*.cpp` (`simlev_c_engine_*`). Seit 1.6.3 kompakte Lot-Ausgabe (`Engine::open_lots_n`/
`open_lots_out`: nur die offenen Lots spaltenweise; mit den Zählern statt der Einzelobjekte je Lot, Verkauf und
Steuerbuchung): R `inp$compact`; der Python-Zweig `compact` und die Julia-Exporte `simlev_c_engine_open_lots_n`/`_open_lots`
ohne Aufrufer entfallen seit 1.6.4. Summen kompensiert (Neumaier) über `sl_r_sum`
(`slc_gnu_rbase.cpp`, dafür auch in `r/src/`). Prüfung: Gleichlauf `sim_fuzz.R` gegen R 1.3.0.

**Vorbereitung:** `slk_sim_prepare.h` rechnet vor der Tagesschleife die Termine (`calculate_dates_flags`
mit der Monatsarithmetik von `seq.Date`), Split-Termine, die Tagesflags samt Verschieben von Terminen auf
aufgefüllten Tagen, Aktivierung, Freibetragstage, Jahreswechsel und VP-Abrechnungstage, Startgewichte und
Anfangszustand; die Engine bindet sie ein (`Engine::setup_prepared`). Die Sprachen prüfen die Eingaben (Texte) und
wandeln die Angaben (`span`, `days`, `harvest_day`) wie R (`.sched_spec`). Hüllen wie die Tagesengine, dazu
`calculate_dates_flags` (`C_sim_dates_flags`, `sim_dates_flags`, `simlev_c_dates_flags`). Prüfung zusätzlich:
Gleichlauf `sched_fuzz.R` (Datums-Fuzz) gegen R 1.3.0.

**Auswertung:** `slk_sim_evaluate.h` rechnet nach dem Lauf Depotwert und Zuflüsse je Tag, CAGR (mit
Einzahlungen geldgewichtet über XIRR: Brent wie `stats::uniroot` über `sl_r_zeroin2` in `slc_gop_rbase.cpp`), TTWROR,
zeitgewichteten Wertindex, Drawdowns, Tagesrenditen ohne aufgefüllte Tage, Performance- und Risikokennzahlen
(Sharpe, Sortino, Calmar, Omega, Ulcer, Martin, Serenity, Schiefe, Kurtosis, Partialmomente, Drawdown-Dauern),
Käufe/Verkäufe je Jahr und die Ursachen nicht definierter Kennzahlen (`undefined_metrics`) als Codes. Warnungen
und Abbrüche (NA in einer Bedingung) meldet der Kern mit Werten bzw. Stelle; die Sprachen setzen die Texte und
rechnen `risk_free` aus `data` (Typen, Meldungen). Hüllen: `r/src/b_sim.cpp` (`C_sim_evaluate`,
`C_sim_xirr`), `python/src/_ext_sim.cpp` (`sim_evaluate`, `sim_xirr`), `cabi_*.cpp` (`simlev_c_eval_*`,
`simlev_c_xirr`). Summen, Mittel, Varianz, Kumulationen und Potenz wie R über `slc_gel_rbase.cpp` und `slc_gnu_rbase.cpp`. Seit 1.7.0 kommen die
Formeln, die auch `result_analysis()` rechnet (Rauschschwelle, Sharpe und Sortino, Ulcer, Drawdown, Läufe unter dem Hoch,
Momente, CDaR), aus `slc_gnu_num.h` (eine Stelle mit `slc_aus_da.cpp`). Prüfung zusätzlich:
Gleichlauf `metric_fuzz.R` (Fuzz der Kennzahlen) gegen R 1.3.0.

**Entnahme:** `slk_ent_withdrawal.h` rechnet die Pfade von `withdrawal_simulation()` (`wd_simulate`, Regeln,
Steuer, Tarifweg) und seit 1.5.0 auch die Auswertung je Pfad, die bis 1.4.3 jede Sprache selbst rechnete:
`wd_metrics` (Mittel, Minimum, Drawdown `max(1 - c / cummax(c))`, Sicherheitsäquivalent und Summe der Entnahmen
über die vollen Planjahre bzw. bis zum Horizont), `wd_pwr` (Perfect Withdrawal Rate mit den Prüfungen von
`withdrawal_perfect_rate()` als Status; je Pfad bis zum Horizont) und `wd_tariff_compact` (Jahreszeilen des Tarifwegs). Reine Funktionen auf Zeigern (reentrant); Summen,
Mittel, Produkte, Kumulationen und Potenz über `slc_gel_rbase.cpp`, `slc_gnu_rbase.cpp`, `min`/`max`/`pmax` mit R's NA-Regeln. Die Sprachen
setzen die Meldungen (Texte und Aufrufe wie bisher), Namen und Datenrahmen. Hüllen: `r/src/b_ent.cpp`
(`C_wd_metrics`, `C_wd_pwr`, `C_wd_tariff_compact`), `python/src/_ext_ent.cpp`,
`cabi_*.cpp` (`simlev_c_wd_*`). Prüfung zusätzlich: Gleichlauf `wd_fuzz.R` gegen R 1.4.2. Seit 1.7.0 rechnet `wd_lots` die Lots für
die Entnahme (`.wd_lots`, `.wd_held`: gehaltene Lots, Verteilung eines Geldrests auf Lots und Anlagen mit Toleranz),
`wd_tariff_check` mit den Arten 4 (Tarifzone `x`), 5 (Grenzsteuersatz) und 6 (Beispieltabelle von `tax_tariff()`) die
Tarifhilfen aller Sprachen (`slk_sim_tariff.h`: `x_of`, `zone`, `marginal`; `income_tax` nutzt sie), `research_vec` die
Steuersätze `.tax_rates` (op 36), `result_index()` alter Form und die Dashboard-Renditen (op 37) und `.ls_summary`
(op 40), seit 1.7.0 auch die übrigen Zahlen von `withdrawal_rule()`, `withdrawal_simulation()`, `withdrawal_max_rate()`, `summary()`, `print()` eines Horizonts und `.annual_real` (op 57: exp_return-Standard, Anschaffungskosten aus Lots bzw. Einzahlungen, gleiche Werte mit Toleranz, Rest des Sparer-Pauschbetrags, Inflation je Periode, Einkommen je Planjahr, Erschöpfungsjahr und Erfolg bis zum Horizont, Bisektionsschritt, Pfade je Planjahr, `min(na.rm = TRUE)`, Kennzahlen gezogener Laufzeiten, Kirchensteuer und Abgeltungsteuersatz des Tarifwegs, reale Jahresrenditen). Prüfung: Gleichlauf `entp_fuzz.R` und `tariff_fuzz.R` (Orakel `tariff_ref.R` mit dem Code von R 1.6.6).

**Forschung (seit 1.5.0):** `slk_por_research.h` rechnet außer Optimierung, Quantilsregression, Vorwärts-
Rückwärts-Schritt und rollierenden Kennzahlen (seit 1.6.3 auch das rollierende Maximum `roll_max_core` in O(n) für
`signal_drawdown(window)`; Hüllen `C_roll_max_core`, `roll_max_core`, `simlev_c_roll_max_core`) auch den Baum-Welch-EM von `regime_hmm()` (`hmm_em`: E-Schritt mit
Log-Dichten über `sl_chol`/`sl_trisolve`, M-Schritt mit `sl_crossprod`, Abbruchtest; ein Fehler verwirft wie bisher
den Startwert), die Rückwärtsrekursion von `planning_goal()` (`goal_dp`: Wertfunktion auf dem Gitter, Interpolation
über `sl_r_approx`, `sl_qnorm`/`sl_pnorm`, Politik je Periode; gleiche `log(grid)`-Werte fasst es wie `approx`
zusammen und meldet die Zahl der Aufrufe für die Warnungen der Sprachen) und die Aufteilungen der CSCV von
`overfit_pbo()` (`pbo_cscv`: Blocksummen über `sl_matmul`, Kennzahlen, bester Punkt, Rang, Logit, Median).
Startwerte und Zufall (`regime_hmm`), Gitter und Vorwärtssimulation (`planning_goal`) und die Regression
(`overfit_pbo`; die Blocksummen seit 1.7.0 im Kern, op 54) bleiben in den Sprachen. Hüllen: `r/src/b_pla.cpp`, `r/src/b_reg.cpp` und `r/src/b_ueb.cpp` (`C_hmm_em_core`, `C_goal_dp`,
`C_pbo_cscv`), `python/src/_ext_pla.cpp`, `python/src/_ext_reg.cpp`, `python/src/_ext_ueb.cpp`, `cabi_*.cpp` (`simlev_c_hmm_em`, `simlev_c_goal_dp`,
`simlev_c_pbo_cscv`). Prüfung zusätzlich: Gleichlauf `hmm_fuzz.R`, `goal_fuzz.R`, `pbo_fuzz.R` gegen R 1.4.2. Der
Risikozustand der Volatilitätssteuerung, der expandierende Median und das Drawdown-Polster (bis 1.6.6 `research_vec` ops 3
bis 5) liegen seit 1.7.0 in `slc_tak_tac.cpp`. Seit 1.7.0
rechnet `research_vec` (ops 11–22, 39) auch die Statistik-Helfer der Sprachen: Newey-West-Kovarianz, PSR und
Mindestlänge der Sharpe Ratio, Kennzahlen je Spalte (`.of_metric`/`.of_col_metric` über dieselbe Kennzahlfunktion
`pbo_metric`), Standardabweichung je Spalte, lineare mittlere Korrelation, p-Anpassung, Rang mit Toleranz, die Rechnung
von `sharpe_deflated()` und `sharpe_haircut()` und die Formeln aus `slc_gnu_num.h`; Prüfungen, Meldungen und Ergebnisobjekte
bleiben in den Sprachen. Die drei Hüllen von `research_vec` geben seitdem Warnungen der Verteilungsbausteine aus dem
Kontext aus (wie bei den slc-Kernen). Prüfung: Gleichlauf `st_fuzz.R` gegen R 1.6.6. Seit 1.7.0 liegen auch `sharpe_test()`
(`sharpe_delta`: Schwankung, Sharpe Ratios, Delta-Methode mit HAC, Standard-Blocklänge, `ppy` über `sl_kal_ppy`;
`sharpe_boot`: Wiederholungen mit Auswertung), `overfit_reality_check()` (`reality_check`) und der Bootstrap von
`tail_regression()` (`tail_reg_boot`) mit ihren Schleifen hier; sie ziehen aus dem übergebenen Strom `sl_rng`
(`sl_boot_idx_block`/`_stationary`, je Wiederholung genau eine Ziehung). Die Quantilsregression rechnet dafür auf
Zeigern (`quantile_reg_p`, Zeigersicht `qr_mat`; `quantile_reg_core` ist die Host-Hülle darum), die Skalierung
`.qr_scale`/`.qr_unscale` als ops 23/24. Hüllen: `C_sharpe_delta`, `C_sharpe_boot`, `C_reality_check`, `C_tail_reg_boot`
(`r/src/b_abh.cpp`, `r/src/b_ueb.cpp`, Zustand `raw(32)` über `.sl_draw`), gleichnamig in `python/src/_ext_abh.cpp`, `python/src/_ext_ueb.cpp`,
`simlev_c_*` in `cabi_*.cpp`. Prüfung: Gleichlauf `stb_fuzz.R` gegen R 1.6.6. Seit 1.7.0 rechnet `research_vec` auch
die Portfolio-Kennzahlen: CVaR und CDaR (ops 26, 27), `.opt_summary` (op 28), `portfolio_risk_contributions()` (op 29),
die Kennzahlen je Aufteilung von `portfolio_cpcv()` (op 30) und ihre Zusammenfassung je Verfahren (op 41: Mittel, sd,
Quantile, Median, Anteil der besten Aufteilungen, Reihenfolge); die Reihenfolge der Verfahren nach der Kollation gibt die
Sprache vor. Prüfung: Gleichlauf `pf_fuzz.R` gegen R 1.6.6. Seit 1.7.0 rechnet `research_vec` auch die Hilfsrechnungen
des Bootstraps: Blocklänge nach Politis und White samt Umformung je Spalte (op 31), gewichtete Quantile (op 32),
Wahrscheinlichkeiten mit Gewichten für `bootstrap_probability()` und den gepaarten Vergleich von `summary()` einer Studie
(op 33), `weighted.mean` (op 34) und die ESS je Verfahren (op 42), mit R's Index- und Recycling-Regeln bei Eingaben
verschiedener Länge. Prüfung: Gleichlauf `bst_fuzz.R` gegen R 1.6.6. Seit 1.7.0 liegen auch die bisher in den Sprachen
gebliebenen Teile von `planning_goal()` und `regime_hmm()` hier: Raster und Rangfolge (`goal_grid`, op 46), die
Vorwärtssimulation der Politik aus dem übergebenen Strom (`goal_forward`, je Periode eine Ziehung `sl_sample`; Hüllen
`C_goal_forward`, `goal_forward`, `simlev_c_goal_forward`), die Startwerte des HMM aus Klassen bzw. der Rangeinteilung
(`hmm_init`, op 47), ridge und Fenster (`hmm_prep`, op 44), Ordnung der Zustände und Kennzahlen (`hmm_order`, op 45)
und die Auswahl von `regime_states()` (`regime_pick`, op 43, über `sl_kal_asof`). Die Startschleife mit den Zufallsstarts,
Korrelationen und Meldungen bleiben in den Sprachen; seit 1.7.0 liegen auch die Auswahl des besten Starts, der
Viterbi-Pfad aus log(A) und log(p0) (NA/NaN: Meldung `rs.viterbi_na` in allen Sprachen) und die Rangklassen ohne
endliche Schwankung im Kern (op 58, `rv_dep`, mit den übrigen Rechnungen von `dependence`, `regimes` und `vine`:
Pseudo-Beobachtungen, Regime-Codes wie `cut`, Zeilen je Regime, Vorzeichen für die Familienwahl, Reihenfolge nach dem
Kriterium, Skala und Blocklänge der Quantils- bzw. Tail-Regression, Log-Renditen von `dependence_validate()`, Läufe
von `regime_subset()`, Kennzahlen der Vine, `min()`/`max()` wie R). `goal_dp` nimmt
das Argument `regel_oben` und `hmm_em` die Ausgabe `abbruch` (Ende an der Abbruchschranke) für die Korrekturstufe; in
1.7.0 nur `regel_oben = 0`, die Sprachen werten `abbruch` nicht aus. Prüfung: Gleichlauf `goal_fuzz.R`, `hmm_fuzz.R`,
`entp_fuzz.R` gegen R 1.6.6. Seit 1.7.0 rechnet `research_vec` auch das Plateau von `param_plateau()`
(`rv_ps_plateau`, op 35): Mittel und ungünstigster Wert der Nachbarwerte (Richtung der Kennzahl über `sl_bst_richtung`),
Zahl der gültigen Nachbarn und die Reihenfolge der Punkte nach dem Plateau für `summary()` und
`param_bootstrap(by = "plateau")`; `art` und `regel` sind für die Korrekturstufe vorgesehen (heute nur 0). Prüfung:
Gleichlauf `ps_fuzz.R` gegen R 1.6.6.
Seit 1.7.0 rechnet `opt_weights` die Gewichte eines Optimierungsschritts (`.opt_core`) für alle zehn Verfahren ab der
Kovarianz der Sprache: gleiche Gewichte, inverse Volatilität, die quadratischen Programme, die Max-Sharpe- und
Max-Diversification-Suche entlang der Effizienzgrenze (Raster über `sl_r_seq_out`, Warmstart, Randverlängerung mit dem
Hinweis als Zähler, goldener Schnitt), die Risikoparität mit Budgets über `sl_pf_risk_parity`, HRP über `sl_pf_hrp`,
`min_cvar` mit Startwert und Glättung und `min_cdar`; `frontier` rechnet die Effizienzgrenze von `portfolio_frontier()`
samt Sharpe Ratio und doppelten Punkten. Dafür rechnen die quadratischen und linearen Programme auf Zeigern
(`qp_box_simplex_p`, `qp_max_ratio_p`, `min_cvar_p`, `min_cdar_p`, Zeigersicht `qr_mat`; `qp_box_simplex`,
`min_cvar_core` sind die Host-Hüllen, die Hülle von `qp_max_ratio` entfällt). Der Rückfall von
`min_cdar` bewertet mit der CDaR-Formel aus `slc_gnu_num.h`. Dazu `research_vec` ops 51 (`.front_best`, `.front_flat`), 52
(`.opt_flat`; `regel` für die Korrekturstufe) und 53 (Standard-`block` von `resample`). Rohmeldungen von R (negative
quadratische Form, NA in der Suche, Risikoparität, HRP) kommen als Zähler und Codes; die Texte setzen die Sprachen, die
Prüfungen und Vorab-Warnungen bleiben dort. `regel` von `opt_weights` und das Merkbit „keine Überrendite“ sind für die
Korrekturstufe vorgesehen (heute nur 0). Hüllen: `C_opt_weights`, `C_frontier`, gleichnamig in
`python/src/_ext_por.cpp`, `simlev_c_opt_weights`, `simlev_c_frontier`. Prüfung: Gleichlauf `opt_fuzz.R`,
`pf_fuzz.R`, `rolling_fuzz.R`, `eigen_fuzz.R` gegen R 1.6.6.
Seit 1.7.0 rechnet `research_vec` op 60 (`rv_optat`) auch die übrigen Zahlen von `optimize` und `analysis_tests`: Quotient minus 1 der Periodenrenditen, Bereiche von `signal_analysis()` wie `cutb()` (Grenzen aus wenigen Werten bzw. Quantilen, Code für doppelte Grenzen), `ppy` aus den Daten, Jahresenden, Matrix und Zusammenfassung von `result_heatmap()` (Zähler für R's Rohwarnungen), das Mittel des Resamplings, Termine und Fensteranfänge von `portfolio_rolling()` mit `window`, gleiche Gewichte gescheiterter Termine und Umschlag; R ruft `frontier` wie Python und Julia. Prüfung: Gleichlauf `ana_fuzz.R`, `opt_fuzz.R`, `pf_fuzz.R`, `rolling_fuzz.R` gegen R 1.6.6.
Seit 1.7.0 rechnet `wf_windows` die Fenster von `overfit_walk_forward()` (Grenzen von `t0` aus über `sl_kal_add_months`
mit gerundeten Monaten, Kennzahl je Spalte wie op 16, Plateau-Mittel über die Nachbarn als CSR mit derselben Hilfe wie
op 35, Auswahl und Rang mit Toleranz wie op 20, Walk-Forward-Korrelation über `sl_r_cor`, Zähler für die Warnungen)
und `wf_series` Testtage ohne Überlappung, Reihen, Rückschau-Punkt, Jahre und Zusammenfassung; `regel` (Gleichstand)
und `art` (Plateau-Fassung) sind für die Korrekturstufe vorgesehen (heute nur 0). `research_vec` op 54 bildet die
Blocksummen von `overfit_pbo()` (double in Zeilenfolge wie `rowsum`). Prüfungen, Nachbarn, Tabellen und Meldungen
bleiben in den Sprachen. Hüllen: `C_wf_windows`, `C_wf_series`, gleichnamig in `python/src/_ext_ueb.cpp`,
`simlev_c_wf_windows`, `simlev_c_wf_series`. Prüfung: Gleichlauf `wf_fuzz.R`, `pbo_fuzz.R` gegen R 1.6.6.

**Fonds-Wrapper (seit 1.5.1):** `slk_sim_wrapper.h` rechnet die Tagesschleife des Anteilswerts von `wrapper_nav()`
(`wrapper_nav_core`: Verwaltungsgebühr je Kalendertag mit Schaltjahr, Performancegebühr über der High Water Mark,
Festschreibung am letzten NAV-Tag des Jahres; meldet den ersten Tag ohne Anteilswert). Innere Rechnung, Auswahl der
NAV-Tage, Jahr je Tag und Meldungen bleiben in den Sprachen. Hüllen: `r/src/b_sim.cpp`
(`C_wrapper_nav_core`), `python/src/_ext_sim.cpp`, `cabi_*.cpp` (`simlev_c_wrapper_nav`). Prüfung
zusätzlich: Gleichlauf `nav_fuzz.R` gegen R 1.5.0.

**Indikatorbibliothek (seit 1.6.6):** `indikatoren.tsv` beschreibt alle 33 Funktionen
mit Methoden (Kennzahl, Stand der Umsetzung, Ausgaben, Grenzfälle der
Sonderfallliste), Argumenten (Platz im Parameterfeld, Typ, Bereich und Standard je Methode, Herkunft des Standards, Quelle; Standard
des Erfinders, sonst von TTR, sonst von TA-Lib, ohne alle drei Pflicht). `gen_indikatoren.py` (nur Standardbibliothek) erzeugt daraus `indicator_ids.h` (Kennzahlen,
Parameterplätze, `n_par`, `n_out`, Standards, Bereiche, Geltung je Methode), `r/R/indicators_spec.R`,
`python/simlev/_indicators_spec.py`, `julia/src/indicators_spec.jl` und die Standardtabellen der Hilfe (zwischen den Marken
`indikatoren.tsv: Beginn/Ende <funktion>` in `r/man/<funktion>.Rd`, `python/simlev/_ind_indicators.py`, `julia/src/indicators.jl`)
und prüft die Signaturen der drei Sprachen; `sync.py --write` ruft ihn, `--check` prüft ihn. `slk_ind_core.h`
(Muster `slk_por_research.h`, Host-Makros dazu `SIMLEV_IND_VIEW`/`SIMLEV_IND_PTR`) enthält den Treiber für k
Eingabespalten: Handelstage (`trading_mask`: Vektor alle Zeilen mit Zählung des Wochenendmusters; Tabelle Attribut
`filled`, sonst bei Kalendertagsdaten (Sonntagszeilen) Wochenend- und Werktage mit unverändertem Kurs, oder alle; `ppy` aus den
Tagesnummern; seit 1.7.0 mit Zusatzregel `HANDEL_WERT`/`HANDEL_POSITIV` und als Mehrspaltenmaske
`trading_mask_gemeinsam`: einzige Stelle für „was ist ein Handelstag“, auch für Taktik, Abhängigkeit, Momentum-Scores
und `signal_analysis`), Schnitt der Masken, Abschnitte aus endlichen Werten, laufende Größen über Lücken, Verteilung mit dem Vorwert,
Prüfung von Familie, Methode, `n_par`, `n_out` und Parametern gegen `indicator_ids.h`. Familien je Paket in eigenen Dateien
(`slk_ind_roll.h` Fenster: ruft `roll_mean_core`, `roll_max_core`, `roll_cov_core` aus `slk_gfe_research.h`, ohne sie zu
verlegen; `slk_ind_rec.h` Rekursion; seit 1.6.6 `slk_ind_stat.h` Ordnungsstatistiken über einen Fenwick-Baum,
Korrelation und Regression; seit 1.6.6 `slk_ind_mom.h` Momentum #10–#19 und `slk_ind_vol.h` Volatilität, Bänder,
Stopps #20–#23, die gleitende Mittel über den Kernweg von `indicator_ma` (`ind_ma_seg`) nutzen; die Änderungsrate in
Kalendermonaten rechnet der Treiber über die Tagesnummern aller Handelstage (seit 1.7.1 auch die Beschleunigung
`accel`, experimentell: `ind_roc_accel` in Zeilen, `ind_roc_kalender_accel` in Monaten, Glättung je Lauf endlicher
Werte über `ind_ma_seg`, Reihe ohne Schwankung über `sl_num_flach_kurse` im Treiber); seit 1.6.6 `slk_ind_trend.h`
Ichimoku, Aroon, ADX, Effizienzmaße, Sharpe/Sortino und `slk_ind_state.h` Parabolic SAR und Drawdown; seit 1.6.6
`slk_ind_ehlers.h` adaptive Mittel, Hilbert-Kern, Ehlers-Filter und Center of Gravity, Hüllen in eigenen Dateien
`indicators_ehlers.*`; seit 1.6.6 `slk_ind_persist.h` Hurst, DFA, Varianzquotient und Turbulenz über mehrere
Spalten mit `sl_chol` aus `slc_linalg`, Hüllen in `indicators_persistence.*`; seit 1.7.0 `slk_ind_signal.h`, am Ende
von `slk_ind_core.h` eingebunden: Volatilität von `signal_volatility` über `roll_cov_core` mit den Vergleichen aus
`sl_sig_signal` und die Schwankung der Rotation (`.rot_vol`) über den Treiber, Log-Renditen der Handelstage an einer
Stelle). `ppy` aus den Tagesnummern rechnet seit 1.7.0 `sl_kal_ppy` (`slc_gka_kal.cpp`). Die Teile
`slk_ind_*.h` gehen in alle drei Ziele. Hüllen: `r/src/b_gka.cpp` und `r/src/b_ind.cpp`
(`C_gka_mask`, seit 1.7.0 `C_gka_mask_gemeinsam`, `C_sig_cond`, `C_ind_rotvol`, `C_ind_run`),
`python/src/_ext_gka.cpp` und `python/src/_ext_ind.cpp` (`gka_mask`, `gka_mask_gemeinsam`, `sig_cond`, `ind_rotvol`, `ind_run`), `cabi_*.cpp`
(`simlev_c_gka_mask`, `simlev_c_gka_mask_gemeinsam`, `simlev_c_sig_cond`, `simlev_c_ind_rotvol`, `simlev_c_indicator`); die Prüfung der Argumente mit den Meldungen machen `.ind_call` (R) und
`_ind_call` (Python, Julia) in fester Reihenfolge aus der Spezifikation. Prüfung: Bereich `indikatoren` (Gleichlauf,
Fehler; seit 1.6.6 dazu Bereich `indikatoren_i3c`), Zufallsfamilie `ind` (`tests/werkzeuge/gleichlauf/ind_fuzz.R`, Teil
I3c in `ind_fuzz_i3c.R`; seit 1.7.0 für `slk_ind_signal.h` die Familie `vol` in `vol_fuzz.R`), Orakel TTR/TA-Lib (`tests/werkzeuge/indikatoren/`, Teil I3c mit pracma und Basis-R in `orakel_i3c.R`).

**Meldungen der Indikatorbibliothek:** Schlüssel je Paket mit eigenem Präfix (`i1a.`, `i1b.`, `i2.`, `i3a.`, `i3b.`,
`i3c.`). Am Ende der Tabelle `eingabe` in `meldungen.tsv` steht je Paket ein Block zwischen den Kommentarzeilen
`# --- Indikatorbibliothek 1.6.6: Paket <P> …` und `# --- Ende Paket <P> ---`; ein Paket fügt seine Zeilen nur in seinem
Block unmittelbar vor der Endmarke ein (nie dahinter), damit gleichzeitig laufende Pakete sich nicht berühren.
Danach `python3 core/gen_meldungen.py`.

Kopien (Pakete bauen nur aus ihrem Teilbaum): `r/src/` (flach), `python/src/core/`,
`julia/deps/core/` (slc, die geteilten Kerne und `cabi_*.cpp`). Die Hüllen gibt es nur je Sprache: `r/src/b_gkx.cpp`, `r/src/b_gsp.cpp` und `r/src/b_gzu.cpp` (+ `r/R/boo_slc.R`),
`python/src/_ext_gsp.cpp` und `python/src/_ext_gzu.cpp` (+ `python/simlev/_gzu_lib.py`), `julia/src/slib.jl` (`ccall`, gebaut von
`julia/deps/build.jl`).

## Nur für den Kern-Gleichlauf (seit 1.6.3 gekennzeichnet)

Diese Einsprünge ruft keine Paketfunktion; sie prüfen Kernbausteine im Gleichlauf (`tests/gleichlauf/erzeugen/slc.R`,
`tests/methodik/test-slc.R`). Sie sind keine Nachbildungen von R-Funktionen im Sinn der NEWS-Regel von 1.6.1 und
bleiben, solange der Baustein nicht über Paketfunktionen geprüft wird.

- **Ohne Aufrufer im Kern:** `sl_garch11_nll`, `sl_garch11_grad` (`slc_gmo_garch.cpp`), `sl_gpd_nll`, `sl_gpd_pwm`
  (`slc_gmo_gpd.cpp`), `sl_msgarch_nll`, `sl_msgarch_grad`, `sl_msgarch_fit`, `sl_hmm_em_univ` (`slc_gmo_msgarch.cpp`),
  `sl_pbeta` (`slc_gsp_special.cpp`), `sl_rexp`, `sl_rgamma` (`slc_gzu_sample.cpp`)
  und die Prüffunktionen in `slc_prn_opt_test.cpp`; dazu ihre Hüllen in `r/R/*_slc*.R`, `python/simlev/_*_lib*.py` und
  `julia/src/*_slib*.jl`.
- **Kern intern genutzt, Hülle nur für Prüfungen:** R `.sl_chol_band`, `.sl_stineman_*`, `.sl_garch11_filter`,
  `.sl_garch11_fit`, `.sl_ms_garch_starts`, `.sl_erfc`, `.sl_plogis`, `.sl_qlogis`, `.sl_hmm_viterbi` und die
  gleichnamigen Hüllen in Python und Julia; nur in R zusätzlich `.sl_backsolve`, `.sl_ms_garch_filter`,
  `.sl_state_hex`.
- **Wege einer Paketfunktion, die nur die Prüfungen nutzen (seit 1.6.4 gekennzeichnet):** der numerische Gradient
  `sl_numgrad` (`slc_gop_opt.cpp`, Aufrufer nur `sl_opt_test_numgrad`), die Spaltenpivotisierung `pivot = 2` von `sl_lsfit`
  mit `swap_cols` (`slc_gla_lsq.cpp`; die Pakete rufen nur `pivot = 1`, geprüft in `boo_slc.R` Fall `voll_piv2` und
  `test-slc.R`). Sie bleiben als Prüfzugang, weil Gleichlauffälle und das Argument `pivot` der drei `lsfit`-Hüllen sie
  nutzen.

## Regeln

- **Reinraum.** Kerne entstehen nur aus Veröffentlichungen und Mathematik (DLMF,
  Abramowitz/Stegun, Blackman/Vigna, Steele u. a., Lemire, Knuth, Devroye, Marsaglia/Tsang,
  Lentz, Dekker). Nicht gelesen werden dabei `r/R/vendor_*`, `r/src/vendor_*`, die Port-Module
  in `python/simlev/_r/` und `julia/src/r/` (`rng`, `nmath`, `_toms708` …), `python/src/_rng_r.c`
  sowie R- und Paketquellen. R und die alten Pakete dienen nur als Prüforakel (Zahlen vergleichen).
- **Reinraum lineare Algebra, Glättung, Kerndichte.** Zusätzliche Quellen: Golub/Van Loan, Jacobi, Bowdler/Martin/Reinsch/Wilkinson, Demmel/Veselić,
  Businger/Golub, Higham, Neumaier, McCullagh/Nelder, Stineman, Reinsch, Green/Silverman,
  Craven/Wahba, Hutchinson/de Hoog, Kiefer, Knuth, Silverman, Scott, Wand/Jones, Hyndman/Fan; nicht
  gelesen werden zusätzlich die Ports `_linpack`, `_lapack`, `_blas`, `linalg`, `stinepack`,
  `imputets`, `_sbart`, `stats_smooth`, `_fft` (und ihre Julia-Gegenstücke). stinepack, imputeTS
  und R dienen nur als Black-Box-Orakel.
- **Dateikopf.** Jede Kerndatei nennt Verfahren, Quellen (vollständige Angabe, bei DLMF die
  Gleichungsnummer), Herkunft der Konstanten, die Reinraum-Erklärung und das Prüforakel.
  Ausnahme: `slc_g*_rbase*` sind keine Reinraum-Kerne, sondern über die Ports aus
  R-Quellen übersetzt; sie tragen statt der Reinraum-Erklärung den Herkunftsblock (Felder
  „Herkunft“, „Rechte“, „Lizenz der Vorlage“, „Änderungen“; Schema in den COPYRIGHTS-Dateien).
  Ebenso tragen übernommene gemeinfreie Teile (Kalender nach Hinnant) einen Herkunftsblock mit „Teil“.
- **Ordnung.** Jede Kerndatei gehört zu einem Bereich (Kürzel im Namen: `slc_<ber>_*`, `slk_<ber>_*`, `cabi_<ber>`;
  Bau-Tabelle `dateien.tsv`, je Einheit `register/einheiten.tsv`) und einer Schicht: `cabi_*` ist Bindung (B), alles
  übrige Kern (K). Der Kern ruft keine Bindung und keine Hülle; Ziele im Wirtsrahmen IHO (Host-Makros `SIMLEV_*`,
  `simlev_host`, von der einbindenden Bindung festgelegt) sind erlaubt. Stufenrichtung: Aufrufe und Einbindungen
  zeigen nur auf Bereiche derselben oder einer inneren Stufe (Stufen in `STRUKTUR.md`, Abschnitt „Ordnung“; Quelle
  `tests/werkzeuge/ordnung/zuordnen.py`); ein Kopf, der nur hinter einer einbindenden Datei übersetzt, hängt von ihr
  ab (Prüfung `tests/werkzeuge/ordnung/karte_pruefen.py --stufen`, Kantenarten `kontext` und `einbettung`). Die
  Infrastruktur IPR, IRN, IAU und ILS ist von der Stufenrichtung ausgenommen. Darum bindet jeder Research-Kopf
  `slk_<ber>_research.h` ein, was er braucht (`slk_iho_core.h`, `slk_gnu_research.h` und die Köpfe, deren Rechnungen
  er ruft), und übersetzt allein hinter dem Wirtsrahmen; den Verteiler `slk_iba_verteiler.h` binden nur die
  Bindungen des Bereichs IBA ein (`r/src/b_iba.cpp`, `python/src/_ext_iba.cpp`, `cabi_iba.cpp`), er selbst bindet
  `slk_por_research.h` mit den übrigen Research-Köpfen ein. Die Indikatorbibliothek (`slk_ind_grund.h`) bindet für
  die Rollkerne nur `slk_gfe_research.h` ein.
- **Konstanten** werden in `gen_constants.py` hergeleitet (Herleitung im Kopf des Skripts);
  Verfahrensparameter aus einem Aufsatz stehen mit Fundstelle im Dateikopf.
- **Schnittstelle.** Kein `exit`, kein `longjmp`, keine Ausgabe; Status als Rückgabewert, Text im
  Kontext; Warnungen gesammelt (gleiche Texte einmal), vom Host nach dem Aufruf ausgegeben. Kein
  globaler Zustand.
- **Gleitkomma.** Nur `double`; Flags in allen drei Builds `-O2 -std=c99 -ffp-contract=off
  -fno-fast-math` (R: `r/src/Makevars`, Python: `python/setup.py`, Julia: `julia/deps/build.jl`);
  `slc_gkx_internal.h` bricht bei `__FAST_MATH__` ab. Bitgleichheit gilt auf derselben Maschine mit
  demselben Compiler und derselben libm.
- **NA/NaN.** Elementweise Funktionen geben bei NaN-Eingabe die Eingabe selbst zurück (NA bleibt
  NA); ein ungültiger Parameter ergibt NaN und genau eine Warnung „<funktion>: NaN erzeugt“.

- **Reinraum Modelle.** Zusätzlich nicht gelesen: `python/simlev/_r/{rugarch,solnp,evd,truncnorm}.py` und die
  Julia-Gegenstücke, Quellen von rugarch, Rsolnp, evd, MSGARCH. Überführt wurde nur eigener SimLev-Code
  (`ms_garch_impl.c`, `bootstrap_core_impl.h`, `dependence_core_impl.h`, `boo_ms_garch.R`, `reg_regimes.R`,
  `.fit_garch11`/`.fit_tail` bis zur Grenze der Übernahmen). rugarch, evd und MSGARCH dienen nur als Orakel.
## Schätzer der Modelle (Stand und Herkunft)

- **GJR mit γ < 0 (seit 1.0.0).** GJR in `slc_gmo_garch.cpp` und je Regime in `slc_gmo_msgarch.cpp` mit γ < 0, solange
  α + γ ≥ 0 (Umparametrisierung (α/2, (α + γ)/2, β); Glosten/Jagannathan/Runkle 1993); GJR-GARCH mit
  BFGS von sieben Rasterpunkten; MS-GARCH mit analytischem Gradienten (Vorwärtsmodus, Griewank/Walther
  2008; LU nach Golub/Van Loan 2013 für die Ableitung der stationären Verteilung), `sl_msgarch_grad`,
  GJR mit 20 Starts (`SL_MSGARCH_MAXSTART` 20). Reinraum wie bei den Modellen; rugarch und MSGARCH nur als Orakel.
- **Analytischer Gradient von GJR und sGARCH (seit 1.1.0).** `slc_gmo_garch.cpp`: Vorwärtsrekursion der Ableitungen der
  bedingten Varianz (Fiorentini/Calzolari/Panattoni 1996, Griewank/Walther 2008), f und g in einem
  Durchlauf, Logarithmen über ein laufendes Produkt, `sl_garch11_grad` (theta mit 5 Werten bei GJR, 4 bei sGARCH).
- **GPD, DCC, Backcast (seit 1.1.0).** GPD-Fit (`slc_gmo_gpd.cpp`) mit geschlossenem Gradienten (Grenzfall ξ → 0 über
  eine Reihe); DCC-Fit (`slc_abh_dcc.cpp`) mit BFGS und analytischem Gradienten (Vorwärtsrekursion von ∂Q_t/∂(a, b)) vom
  bisherigen Start, Nelder-Mead nur als Rückfall (bis 1.0.0 allein Nelder-Mead); `slc_kon_backcast.cpp`: Zielfunktion
  von `backcast_fit` mit analytischem Gradienten und Fit über `sl_minimize` (glatte Verluste rmse, mse, hybrid; mae,
  median, max mit zentralen Differenzen); seit 1.7.0 die eine Zielfunktion aller Suchwege (Gitter, Brent über `sl_fmin`,
  BFGS, ohne Parameter) und die übrige Rechnung von `backcast_fit` und `backcast` (Vorbereitung, Lag-Suche, Fenster,
  Regressionspaare, Modellrenditen, Kennzahlen des Gitters; Diagnosen und Verkettung über `sl_r_cumsum`/`sl_r_sum`
  mit den Summenregeln von R); seit 1.7.0 hybrides Ziel in Einheiten der Wirkung von drag, Achsenabschnitt der
  linearen Regression je Kalendertag, Verkettung über die Handelszeilen (`handel`) und Reststreuung
  (`sl_backcast_resid`). Kein `long double` in den SimLev-eigenen Kernen: Summen in
  `slk_sim_engine.h` kompensiert (Neumaier), Kendalls Tau in `slk_por_research.h` ganzzahlig und in double-double
  (gleiche Ergebnisse auf x86-64 und aarch64). Quellen: Griewank/Walther (2008), Magnus/Neudecker (2019),
  Neumaier (1974), Dekker (1971), Shewchuk (1997).
- **MS-GARCH in einem Durchlauf, Threads (seit 1.2.0).** `slc_gmo_msgarch.cpp`: f und g in einem Durchlauf mit Speicher
  wie beim GARCH-Fit, Ableitungen der Anteile vor der Zeitschleife, mitgeführte Ableitung der stationären
  Verteilung nur bei 1000 Schritten, eigene Übersetzung für K = 2, 3 (alles bitgleich);
  `sl_msgarch_estimate_mt`: Starts auf mehreren POSIX-Threads (Schalter `SLC_THREADS`,
  gesetzt in `r/src/Makevars`, `python/setup.py` und `julia/deps/build.jl`, nicht unter Windows), Auswahl
  in fester Reihenfolge, Ergebnis unabhängig von der Zahl der Threads; die Hüllen reichen `cores` durch.
- **sGARCH-Fit in einem Lauf (seit 1.2.0).** `slc_gmo_garch.cpp`: Trust-Region-Newton mit exakter Hesse-Matrix (`sg_fgh`:
  f, g und H in einem Durchlauf, Vorwärtsmodus) in den natürlichen Parametern mit den Schranken ω ≥ 0, α ≥ 0,
  β ≥ 0, α + β ≤ 1 − 2⁻⁵⁰ (aktive Menge; Teilproblem über die Eigenzerlegung, Moré/Sorensen 1983). Startpunkt:
  kleinste NLL unter 12 Punkten mit Varianz-Targeting (`nll_screen`) und 8 Momentenschätzern je β (kleinste
  Quadrate, `sg_ls`), nur ausgewertet. α und β können genau 0 sein, ω ebenso. Bis 1.1.0 BFGS in der
  Umparametrisierung. GJR unverändert.

Prüfung: Plausibilität gegen R und eine eigene decimal-Referenz (nicht im Repository),
Gleichlauf der Sprachen (`tests/werkzeuge/gleichlauf/run.py --quick`).

`research_vec` op 61 (seit 1.7.0, `rv_ofps` in `slk_iba_verteiler.h`; eigener SimLev-Code, Regeln von SimLev 1.6.6, bis
1.6.6 je Sprache eine Fassung in `overfitting`, `param_search` und `sensitivity`): Spalten mit endlichem Wert und
Renditen über `risk_free` von `.of_returns`, Zusammenfassung und Druck von `overfit_pbo()` (PBO, Verlustanteil, Zahl
der Aufteilungen ohne Kennzahl; Standardfehler, Median der Logits, Anteil OOS vor Median), Klassen des Logit-Histogramms
(Grafik in Python und Julia), `sort()` und `order()` über `sl_r_order`, bester Hebel mit Gleichstand (`sl_near_eq3`),
Hebelreihe mit Werten <= 0, Stückzahlprüfung und Endwert des Sparplans von `planning_lumpsum_vs_dca()`, Quotienten und
`n_eff` von `sharpe_deflated()` bei negativer mittlerer Korrelation; Arten in der Beschreibung bei `research_vec`.
Hüllen `.of_rv`, `.of_order` (R), `_of_rv`, `_of_order` (Python, Julia). Prüfung: Gleichlauf `pbo_fuzz.R`,
`ps_fuzz.R`, `wf_fuzz.R`, `st_fuzz.R`, `study_fuzz.R`, Bereich `forschung`.

Seit 1.7.0 rechnet `research_vec` op 62 (`rv_tsp`) auch die übrigen Zahlen von `signals`, `tactical`, `planning` und `tax_tariff`: die EMA der Signale (`.sig_ema` bis vor den nächsten fehlenden Wert, mit unendlichen Kursen und in `.ema` ab dem ersten vorhandenen Wert über `sl_r_mean` und `sl_r_filter_rec`), Werktage und Bedingungen der Hinweise zu Handelstagen, das Fortschreiben der Teilausdrücke von Regeltexten auf alle Zeilen (R), die gleichen Anteile von `tactical_blend()`, Blocklänge, Pfadlänge und Ländergewichte von `bootstrap_pooled()` sowie die Differenz von `tax_tariff_compare()`; `series_shift_return()` ordnet über op 58 Art 12. Prüfung: Gleichlauf `sig_fuzz.R`, `tac_fuzz.R`, `ret_fuzz.R`, `goal_fuzz.R` gegen R 1.6.6.

`research_vec` op 63 (seit 1.7.0, `rv_bcsc` in `slk_iba_verteiler.h`; eigener SimLev-Code, Regeln von SimLev 1.6.6, bis
1.6.6 je Sprache eine Fassung in `backcast`, `scenarios` und den damaligen Bindungshüllen `slc_stats.R`, `slc_linalg.R`,
`_lib_linalg.py`, `slib_linalg.jl`): Index mal Wechselkurs und Produktkurse <= 0 als NA in der Vorbereitung der
Rückrechnung, `r_squared`, `drag_per_day` und Auflegung von `backcast_fit()`, Renditen in Prozent (`100 * expm1`) der
Szenarien, `view_vol()` auf einer weiteren Spalte (Abweichung im Quadrat, Zielwert im Quadrat), gleiche Gewichte und
Korrelation aus Kendalls tau (`sin(pi tau / 2)`) von `scenario_copula()`, Ränge je Spalte (`rank(na.last = "keep")`
über `sl_r_rank`) und Spiegeln der paarweisen Rangkorrelation (R), Wurzel von `.sl_sd` (R), Residuen von `lsfit` und
Bereich der Kerndichte; Arten in der Beschreibung bei `research_vec`. Hüllen `.bcs_rv` (R, `gnu_slc.R`), `bcs_rv`
(Python `_gla_lib_linalg.py`, Julia `SLib` in `gla_slib_linalg.jl`). Prüfung: Gleichlauf `bc_fuzz.R`, `scen_fuzz.R`, `ep_fuzz.R`, `st_fuzz.R`,
`cor_fuzz.R`, Bereiche `copula`, `slc`, `daten`, `planung`, `vine`.

Seit 1.7.0 rechnet `research_vec` op 64 (`rv_eng`) die übrigen Zahlen der Engine-Schicht: im Steuerbericht von `simulation()` die Teilfreistellung je Asset (100 · bonus), die Ersparnis des Pauschbetrags, den im Folgejahr genutzten Pauschbetrag (`max()` wie R) und den Saldo der privaten Veräußerungen; in `summary()` Jahre (`round()` über `sl_r_fround`), Startkapital (`sum(na.rm = TRUE)` über `sl_r_sum`), Gesamtrendite und Rendite auf das Eingezahlte; in Python und Julia die offenen Lots am letzten Tag wie `Engine::open_lots_out`. Hüllen `.eng_rv` (R), `_eng_rv` (Python, Julia). Prüfung: Gleichlauf `sim_fuzz.R`, `nav_fuzz.R`, `study_fuzz.R`, Bereiche `engine`, `wrapper`, `tarif` gegen R 1.6.6.

`research_vec` op 65 (seit 1.7.0, `rv_svix` in `slk_iba_verteiler.h`; eigener SimLev-Code, Regeln von SimLev 1.6.6,
bis 1.6.6 je Sprache eine Fassung in `svg`, `indicators`, `regimes` und `dashboard`): Achsenteilung `r_pretty()` der
Python- und Julia-Grafiken (Nachbildung von `R_pretty` mit der bisherigen Rechenfolge, `log10` und `pow` aus libm, Status
für die bisherigen Abbrüche), Wochenendtage eines ergänzten Attributs `filled` der Indikatoren, `cov2cor` der
Korrelationen von `regime_hmm()` in R (`sl_r_cov2cor` wie Python und Julia) und Prüfung der Zahlungsreihen des
Dashboards (Meldung `c.dash_flows`); Arten in der Beschreibung bei `research_vec`. Die Hinweise zu Werktagen und zum
Wochenrhythmus der Indikatoren nutzen op 62 Art 1, die Quotienten minus 1 von `analysis_tests` op 59 Art 9 (op 60 Art 0
bleibt als Verweis darauf). Hüllen `.svx_rv` (R, `gnu_indicators.R`), `.reg_cov2cor` (R), `r_pretty` (Python `_iau_svg.py`,
Julia `iau_svg.jl`). Prüfung: Gleichlauf `handel_fuzz.R`, `idx_fuzz.R`, `hmm_fuzz.R`, `wd_fuzz.R`, `st_fuzz.R`, Bereiche
`indikatoren`, `statistik`, `entnahme`, `modelle`.
