# tests/gleichlauf/erzeugen/statistik.R – Bereich statistik als Szenarien und Tabellen (seit 1.4.2; bis 1.4.1 Einzelfälle je Modul und Funktion).
# Statistik: Signalanalyse, Sharpe-Tests, Reality Check, Mindestlänge, Heatmap und Tiefenanalyse (result_analysis),
# Eingabeprüfungen.
#   gleichlauf  Szenarien: je Szenario ein Aufruf bzw. eine kurze Aufrufkette, die mehrere Ergebnisse zugleich prüft
#               (Teile; Name = bisherige Fallkennung). Feld note: "prüft: …"
#   fehler      je Funktion eine Tabelle "Eingabe -> Meldung" (jede Zeile ein eigener Aufruf)
#   ausgabe     print()/summary() als Tabelle
# Herkunft der Erwartung: R. Daten und Hilfen wie in tests/werkzeuge/breite/statistik.R (Breitenprüfung mit allen bisherigen Fällen).
# Aufruf (Repo-Wurzel): LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek mit SimLev> Rscript tests/gleichlauf/erzeugen/statistik.R
# Ausgabe tests/{gleichlauf,fehler,ausgabe}/faelle/statistik.jsonl.gz (Format: ref_tools.R, Szenarien: szenario_tools.R).
source("tests/gleichlauf/erzeugen/ref_tools.R"); source("tests/gleichlauf/erzeugen/szenario_tools.R")
ref_bereich("statistik")
EIN <- list()   # Eingaben je bisherigem Fall (Momentaufnahme an der Stelle, an der der Fall im alten Generator stand)

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Modul analysis_tests
# ════════════════════════════════════════════════════════════════════════════════════════════════════
P <- "from namensraum import namensraum\nAT = namensraum('_ind_analysis_tests', '_pz_ind', '_ueb_analysis_tests', '_aus_analysis_tests')\n"
JH <- "AT = SL.AnalysisTests\n"   # Kopf des Julia-Codes (jl)
# seit 1.0.0: fit$model ist kein lm-Objekt mehr, sondern list(coefficients, fitted, degree, basis)
# table2d$n: Klasse table und benannte (leere) dimnames-Namen entfernen (reftree vergleicht dimnames als Liste)
LM <- "if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa"
# ── signal_analysis ─────────────────────────────────────────────────────────
set.seed(1); n <- 3 * 365
d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
d$mom <- c(rep(NA, 60), d$aktien[-(1:60)] / d$aktien[1:(n - 60)] - 1)
d$inv <- as.numeric(signal_state(signal_sma(d$aktien, 100)))
d$vol <- c(rep(NA, 20), vapply(21:n, function(i) sd(diff(log(d$aktien[(i - 20):i]))), 0))
d$const <- 1
I <- list(d = d)
EIN[["analysis_tests/sa_basic"]] <- I
EIN[["analysis_tests/sa_breaks"]] <- I
EIN[["analysis_tests/sa_binary"]] <- I
EIN[["analysis_tests/sa_2d"]] <- I
# unsortiert, doppelte Daten, fehlende Kurse, Datum als Text
d2 <- d[c(n:1, 100, 200, 300), ]; d2$aktien[c(50, 51, 400)] <- NA; d2$date <- format(d2$date)
EIN[["analysis_tests/sa_unsorted"]] <- list(d2 = d2)
small <- d[1:200, ]
EIN[["analysis_tests/sa_err_df"]] <- list()
EIN[["analysis_tests/sa_err_len"]] <- list(small = small)
EIN[["analysis_tests/sa_err_target"]] <- list(small = small)
EIN[["analysis_tests/sa_err_target_col"]] <- list(small = small)
EIN[["analysis_tests/sa_err_horizon0"]] <- list(small = small)
EIN[["analysis_tests/sa_err_step"]] <- list(small = small)
EIN[["analysis_tests/sa_err_breaks2"]] <- list(small = small)
EIN[["analysis_tests/sa_err_bins"]] <- list(small = small)
EIN[["analysis_tests/sa_err_few"]] <- list(small = small)
EIN[["analysis_tests/sa_err_const"]] <- I
# ── .hac_cov ────────────────────────────────────────────────────────────────
set.seed(2); Y <- matrix(rnorm(400), 100) + 0.3 * matrix(rnorm(400), 100)
# ── sharpe_test ─────────────────────────────────────────────────────────────
set.seed(1); n <- 3 * 365
p <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
p$a <- 100 * cumprod(1 + rnorm(n, 4e-4, 0.01)); p$b <- 100 * cumprod(1 + rnorm(n, 2e-4, 0.01))
ra <- diff(p$a) / p$a[-n]; rb <- diff(p$b) / p$b[-n]
I <- list(p = p, ra = ra, rb = rb)
PA <- "pa = p[['date', 'a']]; pb = p[['date', 'b']]\n"
EIN[["analysis_tests/st_vec_boot_noseed"]] <- I
EIN[["analysis_tests/st_identical"]] <- I
EIN[["analysis_tests/st_err_mixed"]] <- I
EIN[["analysis_tests/st_err_len"]] <- I
EIN[["analysis_tests/st_err_var"]] <- I
EIN[["analysis_tests/st_err_few"]] <- I
SIM <- "sa = simlev.simulation(p[['date', 'a']], simlev.create_strategy(a=simlev.asset_config(asset_class='etf', trading='bnh', spread=0.1)))\nsb = simlev.simulation(p[['date', 'b']], simlev.create_strategy(b=simlev.asset_config(asset_class='etf', trading='bnh', spread=0.1)), dca=simlev.dca_plan(value=100, span=1))\n"
EIN[["analysis_tests/st_sim"]] <- I
# ── .ret_from ───────────────────────────────────────────────────────────────
q <- p[c(1:40, 45:300), c("date", "a")]; q$a[c(5, 6)] <- NA
EIN[["analysis_tests/ret_from"]] <- list(q = q)
# ── overfit_reality_check ───────────────────────────────────────────────────────────
set.seed(4); R <- matrix(rnorm(800 * 10, 0, 0.01), 800); R[, 2] <- R[, 2] + 0.003
I <- list(R = R)
Rn <- R[, 1:4]; colnames(Rn) <- c("a", "b", "c", "d"); Rn[1:10, 4] <- NA; Rn <- cbind(Rn, e = NA)
EIN[["analysis_tests/rc_bench_name"]] <- list(Rn = Rn)
EIN[["analysis_tests/rc_df"]] <- list(Rn = as.data.frame(Rn))
dts <- seq.Date(as.Date("2018-01-01"), by = "day", length.out = 800)
set.seed(1); r1 <- matrix(rnorm(500, 0.0004, 0.01), ncol = 1)
EIN[["analysis_tests/rc_err_bench_num"]] <- I
EIN[["analysis_tests/rc_err_bench_len"]] <- I
EIN[["analysis_tests/rc_err_x"]] <- I
# ── sharpe_min_track_record ────────────────────────────────────────────────────────
set.seed(1); r <- rnorm(520, 0.002, 0.02)
nn <- 10 * 365
dm <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = nn)[seq(1, nn, 2)])
dm$value <- 100 * cumprod(1 + rnorm(nrow(dm), 4e-4, 0.01)); dm$other <- 1
I <- list(r = r, dm = dm)
EIN[["analysis_tests/mt_vec_inf"]] <- I
# ── result_heatmap ──────────────────────────────────────────────────────────
set.seed(1)
wk <- data.frame(date = seq.Date(as.Date("2005-01-01"), by = "week", length.out = 16 * 52 + 10))
wk$value <- 100 * cumprod(1 + rnorm(nrow(wk), 1.5e-3, 0.02))
dt <- seq.Date(as.Date("2010-01-01"), as.Date("2015-01-31"), by = "day")
lin <- data.frame(date = dt, value = 100 * 1.10^(as.numeric(dt - dt[1]) / 365.25))
cal <- seq.Date(as.Date("2012-01-01"), as.Date("2016-12-30"), by = "day"); td <- cal[!format(cal, "%u") %in% c("6", "7")]
set.seed(2); tdd <- data.frame(date = td, value = 100 * cumprod(1 + rnorm(length(td), 3e-4, 0.01)))
cpi <- data.frame(date = seq.Date(as.Date("2004-01-01"), by = "month", length.out = 240), value = 100 * 1.002^(0:239))
I <- list(wk = wk, lin = lin, tdd = tdd, cpi = cpi)
EIN[["analysis_tests/hm_week_all"]] <- I
EIN[["analysis_tests/hm_short"]] <- I
SIMH <- "rr = simlev.simulation(tdd.rename(columns={'value': 'A'}), simlev.create_strategy(A=simlev.asset_config(asset_class='etf', trading='bnh', spread=0.1)), dca=simlev.dca_plan(value=50, span=1))\n"
EIN[["analysis_tests/hm_sim"]] <- I

# Vorspann je Szenario bzw. Tabellenzeile (gemeinsame Objekte des Moduls)
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; AT = namensraum('_ind_analysis_tests', '_pz_ind', '_ueb_analysis_tests', '_aus_analysis_tests'))",
            jl = r"(AT = SL.AnalysisTests)")

ref_init("analysis_tests", gruppe = "gleichlauf")
SZ("signalanalyse", "signal_analysis mit Klassen (Grafikdaten), Grenzen, binärem Signal, zweitem Signal (2D), unsortierten Daten", vor = VOR, teile = list(
  sa_basic = teil(
    r"(sa <- signal_analysis(d, 'mom', 'aktien', horizon = 21, bins = 4, splits = 2); if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa)",
    r"(result = AT.signal_analysis(d, 'mom', 'aktien', horizon=21, bins=4, splits=2))",
    r"(result = AT.signal_analysis(d, "mom", "aktien"; horizon = 21, bins = 4, splits = 2))", druck = TRUE, inp = ein("analysis_tests/sa_basic", c("d"))),
  sa_breaks = teil(
    r"(sa <- signal_analysis(d, 'mom', 'aktien', horizon = 10, step = 5, breaks = c(-1, -0.02, 0, 0.03, 1), degree = 3); if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa)",
    r"(result = AT.signal_analysis(d, 'mom', 'aktien', horizon=10, step=5, breaks=[-1, -0.02, 0, 0.03, 1], degree=3))",
    r"(result = AT.signal_analysis(d, "mom", "aktien"; horizon = 10, step = 5, breaks = [-1, -0.02, 0, 0.03, 1], degree = 3))", druck = TRUE, inp = ein("analysis_tests/sa_breaks", c("d"))),
  sa_binary = teil(
    r"(sa <- signal_analysis(d, 'inv', 'aktien', horizon = 15); if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa)",
    r"(result = AT.signal_analysis(d, 'inv', 'aktien', horizon=15))",
    r"(result = AT.signal_analysis(d, "inv", "aktien"; horizon = 15))", druck = TRUE, inp = ein("analysis_tests/sa_binary", c("d"))),
  sa_2d = teil(
    r"(sa <- signal_analysis(d, d$mom, 'aktien', horizon = 7, bins = 3, signal2 = 'vol', bins2 = 2, splits = 3, degree = 0); if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa)",
    r"(result = AT.signal_analysis(d, d['mom'].to_numpy(), 'aktien', horizon=7, bins=3, signal2='vol', bins2=2, splits=3, degree=0))",
    r"(result = AT.signal_analysis(d, d.mom, "aktien"; horizon = 7, bins = 3, signal2 = "vol", bins2 = 2, splits = 3, degree = 0))", druck = TRUE, inp = ein("analysis_tests/sa_2d", c("d"))),
  sa_unsorted = teil(
    r"(sa <- signal_analysis(d2, 'mom', 'aktien', horizon = 30, bins = 6); if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa)",
    r"(result = AT.signal_analysis(d2, 'mom', 'aktien', horizon=30, bins=6))",
    r"(result = AT.signal_analysis(d2, "mom", "aktien"; horizon = 30, bins = 6))", druck = TRUE, inp = ein("analysis_tests/sa_unsorted", c("d2")))))
SZ("sharpe_tests", "sharpe_test Bootstrap ohne Startwert, identische Reihen, aus Simulationen; sharpe_min_track_record unendlich; .ret_from", vor = VOR, teile = list(
  st_vec_boot_noseed = teil(
    r"(simlev_seed(9); x <- sharpe_test(ra[1:200], rb[1:200], method = 'bootstrap', B = 100); c(x, SimLev:::.sl_runif(1)))",
    r"(simlev.simlev_seed(9); x = AT.sharpe_test(ra[:200], rb[:200], method='bootstrap', B=100); result = np.append(x.to_numpy(), simlev._pz_gzu.runif(1)))",
    r"(SL.simlev_seed(9); x = AT.sharpe_test(ra[1:200], rb[1:200]; method = "bootstrap", B = 100); result = vcat(x.values, SL.SLib.runif(1)))", inp = ein("analysis_tests/st_vec_boot_noseed", c("ra", "rb"))),
  st_identical = teil(
    r"(sharpe_test(ra, ra, ppy = 365))",
    r"(result = AT.sharpe_test(ra, ra, ppy=365))",
    r"(result = AT.sharpe_test(ra, ra; ppy = 365))", inp = ein("analysis_tests/st_identical", c("ra"))),
  st_sim = teil(
    r"(sa <- simulation(p[, c('date', 'a')], create_strategy(a = asset_config('etf', 'bnh', spread = 0.1)))
  sb <- simulation(p[, c('date', 'b')], create_strategy(b = asset_config('etf', 'bnh', spread = 0.1)), dca = dca_plan(value = 100, span = 1))
  list(sharpe_test(sa, sb, frequency = 'month'), sharpe_test(sa, sb, frequency = 'day'), sharpe_min_track_record(sb), sharpe_min_track_record(sa, frequency = 'day', target = 0.2)))",
    r"(sa = simlev.simulation(p[['date', 'a']], simlev.create_strategy(a=simlev.asset_config(asset_class='etf', trading='bnh', spread=0.1)))
sb = simlev.simulation(p[['date', 'b']], simlev.create_strategy(b=simlev.asset_config(asset_class='etf', trading='bnh', spread=0.1)), dca=simlev.dca_plan(value=100, span=1))
result = [AT.sharpe_test(sa, sb, frequency='month'), AT.sharpe_test(sa, sb, frequency='day'), AT.sharpe_min_track_record(sb), AT.sharpe_min_track_record(sa, frequency='day', target=0.2)])",
    r"(sa = SL.simulation(SL.RFrame("date" => p.date, "a" => p.a), SL.create_strategy("a" => SL.asset_config("etf", "bnh", spread = 0.1)))
sb = SL.simulation(SL.RFrame("date" => p.date, "b" => p.b), SL.create_strategy("b" => SL.asset_config("etf", "bnh", spread = 0.1)); dca = SL.dca_plan(; value = 100, span = 1))
result = Any[AT.sharpe_test(sa, sb; frequency = "month"), AT.sharpe_test(sa, sb; frequency = "day"), AT.sharpe_min_track_record(sb), AT.sharpe_min_track_record(sa; frequency = "day", target = 0.2)])", inp = ein("analysis_tests/st_sim", c("p"))),
  mt_vec_inf = teil(
    r"(sharpe_min_track_record(r, target = 3))",
    r"(result = AT.sharpe_min_track_record(r, target=3))",
    r"(result = AT.sharpe_min_track_record(r; target = 3))", inp = ein("analysis_tests/mt_vec_inf", c("r"))),
  ret_from = teil(
    r"(list(SimLev:::.ret_from(q, 'week'), SimLev:::.ret_from(q, 'month'), SimLev:::.ret_from(q, 'day'), SimLev:::.ret_from(q, 'month', 2), SimLev:::.ret_from(1:5 / 100, 'day')))",
    r"(result = [AT._ret_from(q, 'week'), AT._ret_from(q, 'month'), AT._ret_from(q, 'day'), AT._ret_from(q, 'month', 2), AT._ret_from(np.arange(1, 6) / 100, 'day')])",
    r"(result = Any[AT._ret_from(q, "week"), AT._ret_from(q, "month"), AT._ret_from(q, "day"), AT._ret_from(q, "month", 2), AT._ret_from(collect(1:5) ./ 100, "day")])", inp = ein("analysis_tests/ret_from", c("q")))))
SZ("reality_check", "overfit_reality_check mit benanntem Vergleich und mit Tabelle", vor = VOR, teile = list(
  rc_bench_name = teil(
    r"(overfit_reality_check(Rn, benchmark = 'c', B = 100, frequency = 'day', seed = 1))",
    r"(result = AT.overfit_reality_check(Rn, benchmark='c', B=100, frequency='day', seed=1))",
    r"(result = AT.overfit_reality_check(Rn; benchmark = "c", B = 100, frequency = "day", seed = 1))", druck = TRUE, inp = ein("analysis_tests/rc_bench_name", c("Rn"))),
  rc_df = teil(
    r"(overfit_reality_check(as.data.frame(Rn), B = 50, frequency = 'day', seed = 5))",
    r"(result = AT.overfit_reality_check(Rn, B=50, frequency='day', seed=5))",
    r"(result = AT.overfit_reality_check(Rn; B = 50, frequency = "day", seed = 5))", druck = TRUE, inp = ein("analysis_tests/rc_df", c("Rn")))))
SZ("heatmap", "result_heatmap auf Wochen und aus einer Simulation (Grafikdaten)", vor = VOR, teile = list(
  hm_week_all = teil(
    r"(result_heatmap(wk))",
    r"(result = AT.result_heatmap(wk))",
    r"(result = AT.result_heatmap(wk))", druck = TRUE, inp = ein("analysis_tests/hm_week_all", c("wk"))),
  hm_sim = teil(
    r"(rr <- simulation(setNames(tdd, c('date', 'A')), create_strategy(A = asset_config('etf', 'bnh', spread = 0.1)), dca = dca_plan(value = 50, span = 1)); result_heatmap(rr, inflation = 1.5))",
    r"(rr = simlev.simulation(tdd.rename(columns={'value': 'A'}), simlev.create_strategy(A=simlev.asset_config(asset_class='etf', trading='bnh', spread=0.1)), dca=simlev.dca_plan(value=50, span=1))
result = AT.result_heatmap(rr, inflation=1.5))",
    r"(rr = SL.simulation(SL.RFrame("date" => tdd.date, "A" => tdd.value), SL.create_strategy("A" => SL.asset_config("etf", "bnh", spread = 0.1)); dca = SL.dca_plan(; value = 50, span = 1))
result = AT.result_heatmap(rr; inflation = 1.5))", druck = TRUE, inp = ein("analysis_tests/hm_sim", c("tdd")))))
# seit 1.7.0 im Kern (aus_heatmap_ends, aus_heatmap_matrix, ind_cutb; Erwartung mit dem Stand vor dem Umzug der Rechnungen erzeugt): Jahresenden
# und Matrix von result_heatmap mit Monatsdaten (grob, Dezemberwert), Monatsdaten mit Lücke über ein Jahresende und
# Inflation, Jahresdaten zum 1.1. (max_years unter der Zahl der Jahre) und zum 31.12.; Bereiche von signal_analysis
# mit unendlichen Signalwerten (Quantile mit Inf und NaN) und als zweites Signal. Daten ohne Zufallszahlen.
hm60 <- data.frame(date = seq.Date(as.Date("2001-01-01"), by = "month", length.out = 120))
hm60$value <- 100 * cumprod(1 + 0.005 + 0.04 * sin(1.7 * seq_len(120)))
hl60 <- hm60[-(32:40), ]; rownames(hl60) <- NULL
ha60 <- data.frame(date = as.Date(sprintf("%d-01-01", 1990:2010)), value = 100 * cumprod(1 + 0.05 + 0.1 * sin(2.3 * seq_len(21))))
he60 <- data.frame(date = as.Date(sprintf("%d-12-31", 1990:2000)), value = 100 * cumprod(1 + 0.05 + 0.1 * cos(1.9 * seq_len(11))))
d60 <- data.frame(date = seq.Date(as.Date("2016-01-01"), by = "day", length.out = 400))
d60$aktien <- 100 * cumprod(1 + 3e-4 + 0.01 * sin(0.37 * seq_len(400)))
d60$z <- round(2 * sin(0.7 * seq_len(400)), 1); d60$zi <- d60$z; d60$zi[d60$zi > 1.5] <- Inf
K60 <- list(hm60 = hm60, hl60 = hl60, ha60 = ha60, he60 = he60, d60 = d60)
SZ("heatmap_jahresenden", "result_heatmap mit Monatsdaten, Monatsdaten mit Lücke und Inflation, Jahresdaten zum 1.1. und zum 31.12.; signal_analysis mit unendlichen Signalwerten", vor = VOR, teile = list(
  hm_monat = teil(
    r"(result_heatmap(hm60))",
    r"(result = AT.result_heatmap(hm60))",
    r"(result = AT.result_heatmap(hm60))"),
  hm_monat_luecke = teil(
    r"(result_heatmap(hl60, inflation = 2))",
    r"(result = AT.result_heatmap(hl60, inflation=2))",
    r"(result = AT.result_heatmap(hl60; inflation = 2))"),
  hm_jahr_anfang = teil(
    r"(result_heatmap(ha60, max_years = 3))",
    r"(result = AT.result_heatmap(ha60, max_years=3))",
    r"(result = AT.result_heatmap(ha60; max_years = 3))", druck = TRUE),
  hm_jahr_ende = teil(
    r"(result_heatmap(he60))",
    r"(result = AT.result_heatmap(he60))",
    r"(result = AT.result_heatmap(he60))"),
  sa_unendlich = teil(
    paste0(r"(sa <- signal_analysis(d60, 'zi', 'aktien', horizon = 5, bins = 3, degree = 0); )", LM),
    r"(result = AT.signal_analysis(d60, 'zi', 'aktien', horizon=5, bins=3, degree=0))",
    r"(result = AT.signal_analysis(d60, "zi", "aktien"; horizon = 5, bins = 3, degree = 0))"),
  sa_unendlich_zwei = teil(
    paste0(r"(sa <- signal_analysis(d60, 'z', 'aktien', horizon = 5, bins = 2, signal2 = 'zi', bins2 = 4, degree = 0); )", LM),
    r"(result = AT.signal_analysis(d60, 'z', 'aktien', horizon=5, bins=2, signal2='zi', bins2=4, degree=0))",
    r"(result = AT.signal_analysis(d60, "z", "aktien"; horizon = 5, bins = 2, signal2 = "zi", bins2 = 4, degree = 0))", druck = TRUE)),
  inp = K60)
# seit 1.7.0: result_heatmap mit einer Haltedauer ohne Wert (Monatsdaten ohne Dezember 2002): Warnungen von min und max
# und Inf, NA, -Inf, NaN in der Zusammenfassung in allen Sprachen (bis 1.6.6 brach Python ab). Daten ohne Zufallszahlen.
hle <- data.frame(date = seq.Date(as.Date("2001-01-01"), by = "month", length.out = 36))
hle$value <- 100 * cumprod(1 + 0.005 + 0.04 * sin(1.3 * seq_len(36)))
hle <- hle[format(hle$date, "%Y-%m") != "2002-12", ]; rownames(hle) <- NULL
SZ("heatmap_leer", "result_heatmap mit einer Haltedauer ohne Wert (fehlendes Jahresende): Warnungen von min und max", vor = VOR, teile = list(
  hm_leer = teil(
    r"(result_heatmap(hle))",
    r"(result = AT.result_heatmap(hle))",
    r"(result = AT.result_heatmap(hle))", druck = TRUE)),
  inp = list(hle = hle))
ref_done()
ref_init("analysis_tests", gruppe = "fehler")
TB("signal_analysis_grenzen", "signal_analysis mit wenigen Werten und Inf als größtem Wert (Grenzen doppelt: Meldung von cut)", vor = VOR, zeilen = list(
  zeile("sa_grenzen_doppelt",
    r"(signal_analysis(d60, 'zi', 'aktien', horizon = 5, bins = 100, degree = 0))",
    r"(result = AT.signal_analysis(d60, 'zi', 'aktien', horizon=5, bins=100, degree=0))",
    r"(result = AT.signal_analysis(d60, "zi", "aktien"; horizon = 5, bins = 100, degree = 0))", inp = K60)))
ref_done()

ref_init("analysis_tests", gruppe = "fehler")
TB("signal_analysis", "Meldungen und Warnungen von signal_analysis je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("sa_err_df",
    r"(signal_analysis(list(a = 1), 'a', 'b'))",
    r"(result = AT.signal_analysis({'a': 1}, 'a', 'b'))",
    r"(result = AT.signal_analysis(SL.RList("a" => 1), "a", "b"))", inp = ein("analysis_tests/sa_err_df", c())),
  zeile("sa_err_len",
    r"(signal_analysis(small, small$mom[-1], 'aktien'))",
    r"(result = AT.signal_analysis(small, small['mom'].to_numpy()[1:], 'aktien'))",
    r"(result = AT.signal_analysis(small, small.mom[2:end], "aktien"))", inp = ein("analysis_tests/sa_err_len", c("small"))),
  zeile("sa_err_target",
    r"(signal_analysis(small, 'mom', 2))",
    r"(result = AT.signal_analysis(small, 'mom', 2))",
    r"(result = AT.signal_analysis(small, "mom", 2))", inp = ein("analysis_tests/sa_err_target", c("small"))),
  zeile("sa_err_target_col",
    r"(signal_analysis(small, 'mom', 'x'))",
    r"(result = AT.signal_analysis(small, 'mom', 'x'))",
    r"(result = AT.signal_analysis(small, "mom", "x"))", inp = ein("analysis_tests/sa_err_target_col", c("small"))),
  zeile("sa_err_horizon0",
    r"(signal_analysis(small, 'mom', 'aktien', horizon = 0))",
    r"(result = AT.signal_analysis(small, 'mom', 'aktien', horizon=0))",
    r"(result = AT.signal_analysis(small, "mom", "aktien"; horizon = 0))", inp = ein("analysis_tests/sa_err_horizon0", c("small"))),
  zeile("sa_err_step",
    r"(signal_analysis(small, 'mom', 'aktien', step = 0))",
    r"(result = AT.signal_analysis(small, 'mom', 'aktien', step=0))",
    r"(result = AT.signal_analysis(small, "mom", "aktien"; step = 0))", inp = ein("analysis_tests/sa_err_step", c("small"))),
  zeile("sa_err_breaks2",
    r"(signal_analysis(small, 'mom', 'aktien', breaks = c(0, 2, 1)))",
    r"(result = AT.signal_analysis(small, 'mom', 'aktien', breaks=[0, 2, 1]))",
    r"(result = AT.signal_analysis(small, "mom", "aktien"; breaks = [0, 2, 1]))", inp = ein("analysis_tests/sa_err_breaks2", c("small"))),
  zeile("sa_err_bins",
    r"(signal_analysis(small, 'mom', 'aktien', bins = 1))",
    r"(result = AT.signal_analysis(small, 'mom', 'aktien', bins=1))",
    r"(result = AT.signal_analysis(small, "mom", "aktien"; bins = 1))", inp = ein("analysis_tests/sa_err_bins", c("small"))),
  zeile("sa_err_few",
    r"(signal_analysis(small, 'mom', 'aktien', horizon = 21))",
    r"(result = AT.signal_analysis(small, 'mom', 'aktien', horizon=21))",
    r"(result = AT.signal_analysis(small, "mom", "aktien"; horizon = 21))", inp = ein("analysis_tests/sa_err_few", c("small"))),
  zeile("sa_err_const",
    r"(signal_analysis(d, 'const', 'aktien'))",
    r"(result = AT.signal_analysis(d, 'const', 'aktien'))",
    r"(result = AT.signal_analysis(d, "const", "aktien"))", inp = ein("analysis_tests/sa_err_const", c("d")))))
TB("sharpe_test", "Meldungen und Warnungen von sharpe_test je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("st_err_mixed",
    r"(sharpe_test(ra, p[, c('date', 'a')]))",
    r"(pa = p[['date', 'a']]; pb = p[['date', 'b']]
result = AT.sharpe_test(ra, pa))",
    r"(pa = SL.RFrame("date" => p.date, "a" => p.a); pb = SL.RFrame("date" => p.date, "b" => p.b)
result = AT.sharpe_test(ra, pa))", inp = ein("analysis_tests/st_err_mixed", c("p", "ra"))),
  zeile("st_err_len",
    r"(sharpe_test(ra[1:1000], ra[1:500]))",
    r"(result = AT.sharpe_test(ra[:1000], ra[:500]))",
    r"(result = AT.sharpe_test(ra[1:1000], ra[1:500]))", inp = ein("analysis_tests/st_err_len", c("ra"))),
  zeile("st_err_var",
    r"(sharpe_test(ra[1:500], rep(0.001, 500)))",
    r"(result = AT.sharpe_test(ra[:500], np.repeat(0.001, 500)))",
    r"(result = AT.sharpe_test(ra[1:500], fill(0.001, 500)))", inp = ein("analysis_tests/st_err_var", c("ra"))),
  zeile("st_err_few",
    r"(sharpe_test(ra[1:3], ra[3:1] + 0.01))",
    r"(result = AT.sharpe_test(ra[:3], ra[2::-1] + 0.01))",
    r"(result = AT.sharpe_test(ra[1:3], ra[3:-1:1] .+ 0.01))", inp = ein("analysis_tests/st_err_few", c("ra")))))
TB("overfit_reality_check", "Meldungen und Warnungen von overfit_reality_check je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("rc_err_bench_num",
    r"(overfit_reality_check(R, benchmark = 11, B = 10, seed = 1))",
    r"(result = AT.overfit_reality_check(R, benchmark=11, B=10, seed=1))",
    r"(result = AT.overfit_reality_check(R; benchmark = 11, B = 10, seed = 1))", inp = ein("analysis_tests/rc_err_bench_num", c("R"))),
  zeile("rc_err_bench_len",
    r"(overfit_reality_check(R, benchmark = c(0.1, 0.2), B = 10, seed = 1))",
    r"(result = AT.overfit_reality_check(R, benchmark=[0.1, 0.2], B=10, seed=1))",
    r"(result = AT.overfit_reality_check(R; benchmark = [0.1, 0.2], B = 10, seed = 1))", inp = ein("analysis_tests/rc_err_bench_len", c("R"))),
  zeile("rc_err_x",
    r"(overfit_reality_check(letters, B = 10))",
    r"(result = AT.overfit_reality_check(np.array(list('abcdefghijklmnopqrstuvwxyz'), dtype=object), B=10))",
    r"(result = AT.overfit_reality_check(string.(collect("abcdefghijklmnopqrstuvwxyz")); B = 10))", inp = ein("analysis_tests/rc_err_x", c()))))
TB("result_heatmap", "Meldungen und Warnungen von result_heatmap je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("hm_short",
    r"(result_heatmap(tdd[1:300, ]))",
    r"(result = AT.result_heatmap(tdd.iloc[:300]))",
    r"(result = AT.result_heatmap(SL.rows(tdd, 1:300)))", inp = ein("analysis_tests/hm_short", c("tdd")))))
ref_done()

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Modul deep_analysis
# ════════════════════════════════════════════════════════════════════════════════════════════════════
P <- "from simlev import _aus_deep_analysis as DA\n"
JH <- "DA = SL.DeepAnalysis\n"   # Kopf des Julia-Codes (jl)
SIM_J <- 'a = SL.simulation(d, SL.create_strategy("A" => SL.asset_config("etf", "bnh"; spread = 0)))
b = SL.simulation(d, SL.create_strategy("A" => SL.asset_config("etf", "bnh", 0.6, spread = 0.1), "B" => SL.asset_config("etf", "bnh", 0.4, spread = 0.1)); dca = SL.dca_plan(; value = 300, span = 1), rebalance = SL.rebalance_plan(; span = 1, unit = "year"))
'
ST_J <- 'st = SL.create_strategy("A" => SL.asset_config("etf", "bnh"; share = 1, spread = 0))\n'
set.seed(1); n <- 558   # bis 1.4.1 n <- 3 * 365 + 20 (kürzer, Abdeckung gleich)
d <- data.frame(date = seq.Date(as.Date("2012-01-01"), by = "day", length.out = n))
d$A <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.010))
d$B <- 100 * cumprod(1 + rnorm(n, 1.5e-4, 0.004))
I <- list(d = d)
SIM_R <- "a <- simulation(d, create_strategy(A = asset_config('etf', 'bnh', spread = 0)))
b <- simulation(d, create_strategy(A = asset_config('etf', 'bnh', 0.6, spread = 0.1), B = asset_config('etf', 'bnh', 0.4, spread = 0.1)), dca = dca_plan(value = 300, span = 1), rebalance = rebalance_plan(span = 1, unit = 'year'))
"
SIM_P <- paste0(P, "a = simlev.simulation(d, simlev.create_strategy(A=simlev.asset_config(asset_class='etf', trading='bnh', spread=0)))
b = simlev.simulation(d, simlev.create_strategy(A=simlev.asset_config(asset_class='etf', trading='bnh', share=0.6, spread=0.1), B=simlev.asset_config(asset_class='etf', trading='bnh', share=0.4, spread=0.1)), dca=simlev.dca_plan(value=300, span=1), rebalance=simlev.rebalance_plan(span=1, unit='year'))
")
EIN[["deep_analysis/da_sim_df_bench_infl"]] <- I
EIN[["deep_analysis/da_sim_nofilled"]] <- I
# Kalendertage mit Luecken: Engine fuellt auf (filled), .da_series uebernimmt
td <- d[!format(d$date, "%u") %in% c("6", "7"), c("date", "A")]
# data.frame-Eingaben
x1 <- data.frame(date = d$date, value = d$A)
x2 <- data.frame(date = d$date[200:n], Kurs = d$B[200:n], Volumen = 1:(n - 199))
rf <- data.frame(date = as.Date(c("2012-01-01", "2013-06-01", "2014-01-01")), rate = c(0, 3, 1.5))
cpi <- data.frame(date = seq.Date(as.Date("2011-12-01"), by = "month", length.out = 48), value = 100 * 1.003^(0:47))
EIN[["deep_analysis/da_df_cpi_vec"]] <- list(x2 = x2, cpi = cpi)
# Handelstage, series_align (attr filled), unsortiert, doppelt, NA innen, Text-Datum
tdv <- data.frame(date = td$date, value = td$A)
EIN[["deep_analysis/da_df_aligned"]] <- list(tdv = tdv)
xm <- x1[c(n:1, 100, 500, 900), ]; xm$value[c(n - 99, n - 499)] <- xm$value[c(n - 99, n - 499)] * 1.05
xm$value[c(10, 11, 12, 300)] <- NA; xm$value[1:3] <- NA; xm$date <- format(xm$date)
EIN[["deep_analysis/da_df_messy"]] <- list(xm = xm)
mo <- data.frame(date = seq.Date(as.Date("1791-01-31"), by = "month", length.out = 120)); set.seed(2); mo$v <- 100 * cumprod(1 + rnorm(120, 0.004, 0.03))
EIN[["deep_analysis/da_short_series"]] <- list(x1 = x1)
up <- data.frame(date = d$date[1:500], value = 100 * 1.0004^(0:499))
EIN[["deep_analysis/da_summary_nodd"]] <- list(up = up, x1 = x1)
# Extremfaelle der MWRR: Beinahe-Totalverlust und sehr hohe Rendite mit Sparplan
dd1 <- seq.Date(as.Date("2020-01-01"), as.Date("2023-12-31"), by = "day"); p1 <- rep(100, length(dd1)); p1[dd1 >= as.Date("2023-12-20")] <- 1e-3
dd2 <- seq.Date(as.Date("2020-01-01"), as.Date("2020-03-31"), by = "day"); p2 <- 100 * 3^(seq_along(dd2) / length(dd2))
ex <- list(e1 = data.frame(date = dd1, A = p1), e2 = data.frame(date = dd2, A = p2))
ST <- "st = simlev.create_strategy(A=simlev.asset_config(asset_class='etf', trading='bnh', share=1, spread=0))\n"
EIN[["deep_analysis/da_bench_self_only"]] <- list(x1 = x1)
EIN[["deep_analysis/da_err_onecol"]] <- list()
EIN[["deep_analysis/da_err_nonum"]] <- I
EIN[["deep_analysis/da_err_value_chr"]] <- I
EIN[["deep_analysis/da_err_value_lgl"]] <- I
EIN[["deep_analysis/da_err_text_kurs"]] <- I
EIN[["deep_analysis/da_err_factor"]] <- I
EIN[["deep_analysis/da_err_novalues"]] <- I
EIN[["deep_analysis/da_err_nonpos"]] <- list(x1 = x1)
EIN[["deep_analysis/da_err_one"]] <- list(x1 = x1)
EIN[["deep_analysis/da_err_short"]] <- list(x1 = x1)
EIN[["deep_analysis/da_err_type"]] <- list()
EIN[["deep_analysis/da_err_empty"]] <- list()
EIN[["deep_analysis/da_err_bench_name"]] <- list(x1 = x1)
EIN[["deep_analysis/da_err_bench_exists"]] <- list(x1 = x1)
EIN[["deep_analysis/da_err_bench_common"]] <- list(x1 = x1)
EIN[["deep_analysis/da_err_rolling"]] <- list(x1 = x1)
EIN[["deep_analysis/da_err_var"]] <- list(x1 = x1)
EIN[["deep_analysis/da_err_cpi_late"]] <- list(x1 = x1, cpi = cpi)
EIN[["deep_analysis/da_err_plot_series"]] <- list(x1 = x1)
EIN[["deep_analysis/da_err_plot_metric"]] <- list(x1 = x1)

# Vorspann je Szenario bzw. Tabellenzeile (gemeinsame Objekte des Moduls)
VOR <- list(r = r"()",
            py = r"(from simlev import _aus_deep_analysis as DA)",
            jl = r"(DA = SL.DeepAnalysis)")

ref_init("deep_analysis", gruppe = "gleichlauf")
SZ("tiefenanalyse_simulation", "result_analysis aus Simulationen mit Vergleich und Inflation, ohne filled", vor = VOR, gemein = teil(
    r"(a <- simulation(d, create_strategy(A = asset_config('etf', 'bnh', spread = 0)))
b <- simulation(d, create_strategy(A = asset_config('etf', 'bnh', 0.6, spread = 0.1), B = asset_config('etf', 'bnh', 0.4, spread = 0.1)), dca = dca_plan(value = 300, span = 1), rebalance = rebalance_plan(span = 1, unit = 'year')))",
    r"(a = simlev.simulation(d, simlev.create_strategy(A=simlev.asset_config(asset_class='etf', trading='bnh', spread=0)))
b = simlev.simulation(d, simlev.create_strategy(A=simlev.asset_config(asset_class='etf', trading='bnh', share=0.6, spread=0.1), B=simlev.asset_config(asset_class='etf', trading='bnh', share=0.4, spread=0.1)), dca=simlev.dca_plan(value=300, span=1), rebalance=simlev.rebalance_plan(span=1, unit='year')))",
    r"(a = SL.simulation(d, SL.create_strategy("A" => SL.asset_config("etf", "bnh"; spread = 0)))
b = SL.simulation(d, SL.create_strategy("A" => SL.asset_config("etf", "bnh", 0.6, spread = 0.1), "B" => SL.asset_config("etf", "bnh", 0.4, spread = 0.1)); dca = SL.dca_plan(; value = 300, span = 1), rebalance = SL.rebalance_plan(; span = 1, unit = "year")))"), teile = list(
  da_sim_df_bench_infl = teil(
    r"(result_analysis(b, benchmark = d[, c('date', 'B')], inflation = 2, risk_free = 2, rolling_years = 0.5))",
    r"(result = DA.result_analysis(b, benchmark=d[['date', 'B']], inflation=2, risk_free=2, rolling_years=0.5))",
    r"(result = DA.result_analysis(b; benchmark = SL.RFrame("date" => d.date, "B" => d.B), inflation = 2, risk_free = 2, rolling_years = 0.5))", druck = TRUE, inp = ein("deep_analysis/da_sim_df_bench_infl", c("d"))),
  da_sim_nofilled = teil(
    r"(a$filled <- NULL; result_analysis(a))",
    r"(a.filled = None
result = DA.result_analysis(a))",
    r"(a = DA._without_filled(a)
result = DA.result_analysis(a))", druck = TRUE, inp = ein("deep_analysis/da_sim_nofilled", c("d")))))
SZ("tiefenanalyse_tabellen", "result_analysis mit CPI-Vektor, unsauberen Daten, kurzen Reihen, nur sich selbst als Vergleich, ausgerichteter Tabelle (Grafikdaten)", vor = VOR, teile = list(
  da_df_cpi_vec = teil(
    r"(result_analysis(x2, inflation = setNames(cpi$value, format(cpi$date)), rolling_years = 1))",
    r"(result = DA.result_analysis(x2, inflation=pd.Series(cpi['value'].to_numpy(), index=np.datetime_as_string(cpi['date'].to_numpy())), rolling_years=1))",
    r"(result = DA.result_analysis(x2; inflation = SL.RVector(cpi.value; names = string.(cpi.date)), rolling_years = 1))", druck = TRUE, inp = ein("deep_analysis/da_df_cpi_vec", c("x2", "cpi"))),
  da_df_messy = teil(
    r"(result_analysis(xm, rolling_years = 1))",
    r"(result = DA.result_analysis(xm, rolling_years=1))",
    r"(result = DA.result_analysis(xm; rolling_years = 1))", druck = TRUE, inp = ein("deep_analysis/da_df_messy", c("xm"))),
  da_short_series = teil(
    r"(result_analysis(list(k = x1[1:40, ], l = x1[20:60, ]), benchmark = 'k', rolling_years = 1))",
    r"(result = DA.result_analysis({'k': x1.iloc[:40], 'l': x1.iloc[19:60]}, benchmark='k', rolling_years=1))",
    r"(result = DA.result_analysis(SL.RList("k" => SL.rows(x1, 1:40), "l" => SL.rows(x1, 20:60)); benchmark = "k", rolling_years = 1))", druck = TRUE, inp = ein("deep_analysis/da_short_series", c("x1"))),
  da_bench_self_only = teil(
    r"(result_analysis(x1[1:400, ], benchmark = 'Strategie', var_levels = 0.05))",
    r"(result = DA.result_analysis(x1.iloc[:400], benchmark='Strategie', var_levels=0.05))",
    r"(result = DA.result_analysis(SL.rows(x1, 1:400); benchmark = "Strategie", var_levels = 0.05))", druck = TRUE, inp = ein("deep_analysis/da_bench_self_only", c("x1"))),
  da_df_aligned = teil(
    r"(al <- series_align(value = tdv); result_analysis(list(al = al, raw = tdv), benchmark = 'raw', risk_free = 4, rolling_years = 1))",
    r"(from simlev._kon_data_prep import series_align
al = series_align(value=tdv)
result = DA.result_analysis({'al': al, 'raw': tdv}, benchmark='raw', risk_free=4, rolling_years=1))",
    r"(al = SL.DataPrep.series_align(value = tdv)
result = DA.result_analysis(SL.RList("al" => al, "raw" => tdv); benchmark = "raw", risk_free = 4, rolling_years = 1))", druck = TRUE, inp = ein("deep_analysis/da_df_aligned", c("tdv")))))
# NaN und später NA in der Reihe (seit 1.6.3 rechnet Julia cummax wie R und Python; ohne Zufall)
dn <- data.frame(date = as.Date("2010-01-01") + 0:799, value = 100 * cumprod(1 + sin(seq_len(800) / 7) / 100))
dn$value[300] <- NaN; dn$value[420] <- NA
SZ("tiefenanalyse_luecken", "result_analysis mit NaN und später NA in der Reihe: Drawdown-Episoden, rollierende Kennzahlen, Druck", vor = VOR, teile = list(
  da_nan_na = teil(
    r"(result_analysis(dn, rolling_years = 1))",
    r"(result = DA.result_analysis(dn, rolling_years=1))",
    r"(result = DA.result_analysis(dn; rolling_years = 1))", druck = TRUE, inp = list(dn = dn))))
# Deflation mit Preisindex als Tabelle für Ergebnisse mit Zahlungen, MWRR mit Zahlungen, Inflation 0 (seit 1.7.0 im
# Kern, aus_da_deflate, aus_da_mwrr, aus_da_trades, aus_season_means)
SZ("tiefenanalyse_restrechnungen", "result_analysis mit Preisindex als Tabelle für Simulationen mit Sparplan (Wert, Depotwert und Zahlungen real, MWRR mit Zahlungen, Saisonalität) und mit Inflation 0", vor = VOR, gemein = teil(
    r"(a <- simulation(d, create_strategy(A = asset_config('etf', 'bnh', spread = 0)))
b <- simulation(d, create_strategy(A = asset_config('etf', 'bnh', 0.6, spread = 0.1), B = asset_config('etf', 'bnh', 0.4, spread = 0.1)), dca = dca_plan(value = 300, span = 1), rebalance = rebalance_plan(span = 1, unit = 'year')))",
    r"(a = simlev.simulation(d, simlev.create_strategy(A=simlev.asset_config(asset_class='etf', trading='bnh', spread=0)))
b = simlev.simulation(d, simlev.create_strategy(A=simlev.asset_config(asset_class='etf', trading='bnh', share=0.6, spread=0.1), B=simlev.asset_config(asset_class='etf', trading='bnh', share=0.4, spread=0.1)), dca=simlev.dca_plan(value=300, span=1), rebalance=simlev.rebalance_plan(span=1, unit='year')))",
    r"(a = SL.simulation(d, SL.create_strategy("A" => SL.asset_config("etf", "bnh"; spread = 0)))
b = SL.simulation(d, SL.create_strategy("A" => SL.asset_config("etf", "bnh", 0.6, spread = 0.1), "B" => SL.asset_config("etf", "bnh", 0.4, spread = 0.1)); dca = SL.dca_plan(; value = 300, span = 1), rebalance = SL.rebalance_plan(; span = 1, unit = "year")))"), teile = list(
  da_rest_cpi_df = teil(
    r"(result_analysis(list(a = a, b = b), benchmark = 'a', inflation = cpi, risk_free = 1))",
    r"(result = DA.result_analysis({'a': a, 'b': b}, benchmark='a', inflation=cpi, risk_free=1))",
    r"(result = DA.result_analysis(SL.RList("a" => a, "b" => b); benchmark = "a", inflation = cpi, risk_free = 1))", druck = TRUE, inp = list(d = d, cpi = cpi)),
  da_rest_infl0 = teil(
    r"(result_analysis(b, inflation = 0, rolling_years = 1))",
    r"(result = DA.result_analysis(b, inflation=0, rolling_years=1))",
    r"(result = DA.result_analysis(b; inflation = 0, rolling_years = 1))", druck = TRUE, inp = list(d = d))))
ref_done()

ref_init("deep_analysis", gruppe = "fehler")
TB("result_analysis", "Meldungen und Warnungen von result_analysis je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("da_err_onecol",
    r"(result_analysis(data.frame(x = 'a;b')))",
    r"(result = DA.result_analysis(pd.DataFrame({'x': ['a;b']})))",
    r"(result = DA.result_analysis(SL.RFrame("x" => ["a;b"])))", inp = ein("deep_analysis/da_err_onecol", c())),
  zeile("da_err_nonum",
    r"(result_analysis(data.frame(date = d$date[1:5], v = letters[1:5])))",
    r"(result = DA.result_analysis(pd.DataFrame({'date': d['date'][:5], 'v': list('abcde')})))",
    r"(result = DA.result_analysis(SL.RFrame("date" => d.date[1:5], "v" => ["a", "b", "c", "d", "e"])))", inp = ein("deep_analysis/da_err_nonum", c("d"))),
  zeile("da_err_value_chr",
    r"(result_analysis(data.frame(date = d$date[1:5], value = letters[1:5])))",
    r"(result = DA.result_analysis(pd.DataFrame({'date': d['date'][:5], 'value': list('abcde')})))",
    r"(result = DA.result_analysis(SL.RFrame("date" => d.date[1:5], "value" => ["a", "b", "c", "d", "e"])))", inp = ein("deep_analysis/da_err_value_chr", c("d"))),
  zeile("da_err_value_lgl",
    r"(result_analysis(data.frame(date = d$date[1:5], value = TRUE)))",
    r"(result = DA.result_analysis(pd.DataFrame({'date': d['date'][:5], 'value': True})))",
    r"(result = DA.result_analysis(SL.RFrame("date" => d.date[1:5], "value" => fill(true, 5))))", inp = ein("deep_analysis/da_err_value_lgl", c("d"))),
  zeile("da_err_text_kurs",
    r"(result_analysis(data.frame(date = d$date[1:5], Kurs = c('1,5', '2,5', '3,1', '4', '5'), Vol = 1:5)))",
    r"(result = DA.result_analysis(pd.DataFrame({'date': d['date'][:5], 'Kurs': ['1,5', '2,5', '3,1', '4', '5'], 'Vol': np.arange(1, 6)})))",
    r"(result = DA.result_analysis(SL.RFrame("date" => d.date[1:5], "Kurs" => ["1,5", "2,5", "3,1", "4", "5"], "Vol" => collect(1:5))))", inp = ein("deep_analysis/da_err_text_kurs", c("d"))),
  zeile("da_err_factor",
    r"(result_analysis(data.frame(date = d$date[1:5], value = factor(c('1,5', '2,5', '3,1', '4', '5')))))",
    r"(result = DA.result_analysis(pd.DataFrame({'date': d['date'][:5], 'value': pd.Categorical(['1,5', '2,5', '3,1', '4', '5'])})))",
    r"(result = DA.result_analysis(SL.RFrame("date" => d.date[1:5], "value" => SL.RFmt.RFactor([1, 2, 3, 4, 5], ["1,5", "2,5", "3,1", "4", "5"]))))", inp = ein("deep_analysis/da_err_factor", c("d"))),
  zeile("da_err_novalues",
    r"(result_analysis(data.frame(date = d$date[1:5], value = NA_real_)))",
    r"(result = DA.result_analysis(pd.DataFrame({'date': d['date'][:5], 'value': simlev._r.fmt.NA_REAL})))",
    r"(result = DA.result_analysis(SL.RFrame("date" => d.date[1:5], "value" => fill(SL.NA, 5))))", inp = ein("deep_analysis/da_err_novalues", c("d"))),
  zeile("da_err_nonpos",
    r"(z <- x1; z$value[100] <- 0; result_analysis(z))",
    r"(z = x1.copy(); z.loc[99, 'value'] = 0.0
result = DA.result_analysis(z))",
    r"(z = copy(x1); z.value[100] = 0.0
result = DA.result_analysis(z))", inp = ein("deep_analysis/da_err_nonpos", c("x1"))),
  zeile("da_err_one",
    r"(result_analysis(x1[1, ]))",
    r"(result = DA.result_analysis(x1.iloc[:1]))",
    r"(result = DA.result_analysis(SL.rows(x1, 1:1)))", inp = ein("deep_analysis/da_err_one", c("x1"))),
  zeile("da_err_short",
    r"(result_analysis(x1[1:2, ]))",
    r"(result = DA.result_analysis(x1.iloc[:2]))",
    r"(result = DA.result_analysis(SL.rows(x1, 1:2)))", inp = ein("deep_analysis/da_err_short", c("x1"))),
  zeile("da_err_type",
    r"(result_analysis(list(1)))",
    r"(result = DA.result_analysis([1]))",
    r"(result = DA.result_analysis(Any[1]))", inp = ein("deep_analysis/da_err_type", c())),
  zeile("da_err_empty",
    r"(result_analysis(list()))",
    r"(result = DA.result_analysis([]))",
    r"(result = DA.result_analysis(Any[]))", inp = ein("deep_analysis/da_err_empty", c())),
  zeile("da_err_bench_name",
    r"(result_analysis(list(a = x1, b = x1), benchmark = 'c'))",
    r"(result = DA.result_analysis({'a': x1, 'b': x1}, benchmark='c'))",
    r"(result = DA.result_analysis(SL.RList("a" => x1, "b" => x1); benchmark = "c"))", inp = ein("deep_analysis/da_err_bench_name", c("x1"))),
  zeile("da_err_bench_exists",
    r"(result_analysis(list(Strategie = x1, Benchmark = x1), benchmark = x1))",
    r"(result = DA.result_analysis({'Strategie': x1, 'Benchmark': x1}, benchmark=x1))",
    r"(result = DA.result_analysis(SL.RList("Strategie" => x1, "Benchmark" => x1); benchmark = x1))", inp = ein("deep_analysis/da_err_bench_exists", c("x1"))),
  zeile("da_err_bench_common",
    r"(b2 <- x1; b2$date <- b2$date + 3000; result_analysis(x1, benchmark = b2))",
    r"(b2 = x1.assign(date=x1['date'] + pd.Timedelta(days=3000))
result = DA.result_analysis(x1, benchmark=b2))",
    r"(b2 = copy(x1); b2.date = b2.date .+ Day(3000)
result = DA.result_analysis(x1; benchmark = b2))", inp = ein("deep_analysis/da_err_bench_common", c("x1"))),
  zeile("da_err_rolling",
    r"(result_analysis(x1, rolling_years = 0))",
    r"(result = DA.result_analysis(x1, rolling_years=0))",
    r"(result = DA.result_analysis(x1; rolling_years = 0))", inp = ein("deep_analysis/da_err_rolling", c("x1"))),
  zeile("da_err_var",
    r"(result_analysis(x1, var_levels = c(0.05, 1)))",
    r"(result = DA.result_analysis(x1, var_levels=[0.05, 1]))",
    r"(result = DA.result_analysis(x1; var_levels = [0.05, 1]))", inp = ein("deep_analysis/da_err_var", c("x1"))),
  zeile("da_err_cpi_late",
    r"(result_analysis(x1, inflation = cpi[cpi$date >= as.Date('2013-01-01'), ]))",
    r"(result = DA.result_analysis(x1, inflation=cpi[cpi['date'] >= np.datetime64('2013-01-01')]))",
    r"(result = DA.result_analysis(x1; inflation = SL.rows(cpi, cpi.date .>= Date(2013, 1, 1))))", inp = ein("deep_analysis/da_err_cpi_late", c("x1", "cpi"))),
  zeile("da_err_plot_series",
    r"(pdf(NULL); on.exit(dev.off()); plot(result_analysis(x1[1:400, ]), type = 'monthly', series = 3))",
    r"(result = DA.result_analysis(x1.iloc[:400]).plot(type='monthly', series=3))",
    r"(result = SL.r_plot(DA.result_analysis(SL.rows(x1, 1:400)); type = "monthly", series = 3, file = nothing))", inp = ein("deep_analysis/da_err_plot_series", c("x1"))),
  zeile("da_err_plot_metric",
    r"(pdf(NULL); on.exit(dev.off()); plot(result_analysis(x1[1:400, ]), metric = 'x'))",
    r"(result = DA.result_analysis(x1.iloc[:400]).plot(metric='x'))",
    r"(result = SL.r_plot(DA.result_analysis(SL.rows(x1, 1:400)); metric = "x", file = nothing))", inp = ein("deep_analysis/da_err_plot_metric", c("x1")))))
ref_done()

ref_init("deep_analysis", gruppe = "ausgabe")
TB("result_analysis", "Druckausgabe von result_analysis je Zeile", vor = VOR, zeilen = list(
  zeile("da_summary_nodd",
    r"(summary(result_analysis(list(up = up, x = x1[1:500, ]), benchmark = x1, rolling_years = 1)))",
    r"(result = DA.result_analysis({'up': up, 'x': x1.iloc[:500]}, benchmark=x1, rolling_years=1).summary())",
    r"(result = SL.r_summary(DA.result_analysis(SL.RList("up" => up, "x" => SL.rows(x1, 1:500)); benchmark = x1, rolling_years = 1)))", inp = ein("deep_analysis/da_summary_nodd", c("up", "x1")))))
ref_done()

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Grenzfälle der Tests und ihrer Hilfen (seit 1.7.0; Erwartung mit dem Stand vor dem Umzug der Rechnungen in den
# gemeinsamen Kern erzeugt). Eigene Zufallsfolge (set.seed), die Fälle davor bleiben unverändert.
# ════════════════════════════════════════════════════════════════════════════════════════════════════
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; AT = namensraum('_ind_analysis_tests', '_pz_ind', '_ueb_analysis_tests', '_aus_analysis_tests'))",
            jl = r"(AT = SL.AnalysisTests)")
set.seed(167); n7 <- 400
p7 <- data.frame(date = seq.Date(as.Date("2016-01-01"), by = "day", length.out = n7))
p7$a <- 100 * cumprod(1 + rnorm(n7, 4e-4, 0.01)); p7$b <- 100 * cumprod(1 + rnorm(n7, 2e-4, 0.012))
r7a <- diff(p7$a) / p7$a[-n7]; r7b <- diff(p7$b) / p7$b[-n7]
pl7 <- p7[-(100:140), ]
d7 <- p7[, c("date", "a")]; names(d7)[2] <- "aktien"
d7$sig <- c(rep(NA, 20), d7$aktien[-(1:20)] / d7$aktien[1:(n7 - 20)] - 1)
d7$z <- rep(c(0, 0, 1, -1), length.out = n7)   # mit -0 weicht Python im Vorzeichen von bins$from/to ab (offen)
d7$g <- rep(c(1, 1, 1, 2), length.out = n7)
set.seed(168); X7 <- matrix(rnorm(300 * 3, 2e-4, 0.01), 300); X7[, 2] <- X7[, 2] - 0.002
K8 <- list(r7a = r7a, r7b = r7b, pa7 = p7[, c("date", "a")], pb7 = p7[, c("date", "b")], pla = pl7[, c("date", "a")],
           plb = pl7[, c("date", "b")], Y7 = matrix(c(r7a[1:60], r7b[1:60]), 60), X7 = X7, d7 = d7,
           bna = replace(rnorm(300, 0, 0.01), c(5, 50), NA))
ref_init("analysis_tests", gruppe = "gleichlauf")
SZ("tests_hilfen_raender", ".sa_lrv mit Lag 0, 3 und Lag ab der Länge; .hac_cov mit lag 0 und 3 direkt", vor = VOR, teile = list(
  lrv = teil(
    r"(list(SimLev:::.sa_lrv(r7a[1:30], r7b[1:30], 0), SimLev:::.sa_lrv(r7a[1:30], r7b[1:30], 3), SimLev:::.sa_lrv(r7a[1:5], r7b[1:5], 9), SimLev:::.sa_lrv(r7a[1:30], r7a[1:30], 29)))",
    r"(result = [AT._sa_lrv(r7a[:30], r7b[:30], 0), AT._sa_lrv(r7a[:30], r7b[:30], 3), AT._sa_lrv(r7a[:5], r7b[:5], 9), AT._sa_lrv(r7a[:30], r7a[:30], 29)])",
    r"(result = [AT._sa_lrv(r7a[1:30], r7b[1:30], 0), AT._sa_lrv(r7a[1:30], r7b[1:30], 3), AT._sa_lrv(r7a[1:5], r7b[1:5], 9), AT._sa_lrv(r7a[1:30], r7a[1:30], 29)])"),
  hac = teil(
    r"(list(SimLev:::.hac_cov(Y7, lag = 0), SimLev:::.hac_cov(Y7, lag = 3), SimLev:::.hac_cov(Y7)))",
    r"(result = [AT._hac_cov(Y7, lag=0), AT._hac_cov(Y7, lag=3), AT._hac_cov(Y7)])",
    r"(result = [AT._hac_cov(Y7, 0), AT._hac_cov(Y7, 3), AT._hac_cov(Y7)])")),
  inp = K8[c("r7a", "r7b", "Y7")])
SZ("sharpe_test_raender", "sharpe_test: Bootstrap studentisiert und nicht studentisiert mit seed und block, HAC je kernel und prewhiten, Tabellen mit Lücke und month; sharpe_min_track_record mit SR unter dem Ziel und NA/Inf", vor = VOR, teile = list(
  st_boot = teil(
    r"(list(sharpe_test(r7a, r7b, method = 'bootstrap', B = 60, seed = 3), sharpe_test(r7a, r7b, method = 'bootstrap', B = 60, seed = 3, studentize = FALSE), sharpe_test(r7a, r7b, method = 'bootstrap', B = 40, seed = 4, block = 7), sharpe_test(r7a, r7b, method = 'bootstrap', B = 40, seed = 4, block = 3, studentize = FALSE)))",
    r"(result = [AT.sharpe_test(r7a, r7b, method='bootstrap', B=60, seed=3), AT.sharpe_test(r7a, r7b, method='bootstrap', B=60, seed=3, studentize=False), AT.sharpe_test(r7a, r7b, method='bootstrap', B=40, seed=4, block=7), AT.sharpe_test(r7a, r7b, method='bootstrap', B=40, seed=4, block=3, studentize=False)])",
    r"(result = [AT.sharpe_test(r7a, r7b; method = "bootstrap", B = 60, seed = 3), AT.sharpe_test(r7a, r7b; method = "bootstrap", B = 60, seed = 3, studentize = false), AT.sharpe_test(r7a, r7b; method = "bootstrap", B = 40, seed = 4, block = 7), AT.sharpe_test(r7a, r7b; method = "bootstrap", B = 40, seed = 4, block = 3, studentize = false)])"),
  st_kern = teil(
    r"(unlist(lapply(c('bartlett', 'qs'), function(k) lapply(c(FALSE, TRUE), function(w) sharpe_test(r7a, r7b, kernel = k, prewhiten = w))), recursive = FALSE))",
    r"(result = [AT.sharpe_test(r7a, r7b, kernel=k, prewhiten=w) for k in ['bartlett', 'qs'] for w in [False, True]])",
    r"(result = [AT.sharpe_test(r7a, r7b; kernel = k, prewhiten = w) for k in ["bartlett", "qs"] for w in [false, true]])"),
  st_boot_kern = teil(
    r"(list(sharpe_test(r7a, r7b, method = 'bootstrap', B = 30, seed = 5, kernel = 'qs'), sharpe_test(r7a, r7b, method = 'bootstrap', B = 30, seed = 5, prewhiten = FALSE)))",
    r"(result = [AT.sharpe_test(r7a, r7b, method='bootstrap', B=30, seed=5, kernel='qs'), AT.sharpe_test(r7a, r7b, method='bootstrap', B=30, seed=5, prewhiten=False)])",
    r"(result = [AT.sharpe_test(r7a, r7b; method = "bootstrap", B = 30, seed = 5, kernel = "qs"), AT.sharpe_test(r7a, r7b; method = "bootstrap", B = 30, seed = 5, prewhiten = false)])"),
  st_luecke = teil(
    r"(list(sharpe_test(pla, plb), sharpe_test(pla, plb, frequency = 'month'), sharpe_test(pla, plb, frequency = 'day')))",
    r"(result = [AT.sharpe_test(pla, plb), AT.sharpe_test(pla, plb, frequency='month'), AT.sharpe_test(pla, plb, frequency='day')])",
    r"(result = [AT.sharpe_test(pla, plb), AT.sharpe_test(pla, plb; frequency = "month"), AT.sharpe_test(pla, plb; frequency = "day")])"),
  mtr = teil(
    r"(list(sharpe_min_track_record(r7a, target = 50), sharpe_min_track_record(r7a, target = 0.1, frequency = 'day'), sharpe_min_track_record(c(r7a[1:50], NA, Inf, -Inf, NaN), frequency = 'day'), sharpe_min_track_record(pla, frequency = 'month')))",
    r"(result = [AT.sharpe_min_track_record(r7a, target=50), AT.sharpe_min_track_record(r7a, target=0.1, frequency='day'), AT.sharpe_min_track_record(np.concatenate([r7a[:50], [simlev._r.fmt.NA_REAL, np.inf, -np.inf, np.nan]]), frequency='day'), AT.sharpe_min_track_record(pla, frequency='month')])",
    r"(result = [AT.sharpe_min_track_record(r7a; target = 50), AT.sharpe_min_track_record(r7a; target = 0.1, frequency = "day"), AT.sharpe_min_track_record(vcat(r7a[1:50], [SL.NA, Inf, -Inf, NaN]); frequency = "day"), AT.sharpe_min_track_record(pla; frequency = "month")])")),
  inp = K8[c("r7a", "r7b", "pla", "plb")])
SZ("reality_check_raender", "overfit_reality_check mit einer Spalte, Vergleichsvektor mit NA, vorgegebenem block und unterlegenen Kandidaten", vor = VOR, teile = list(
  orc_k1 = teil(
    r"(overfit_reality_check(X7[, 1, drop = FALSE], B = 50, seed = 2, frequency = 'day'))",
    r"(result = AT.overfit_reality_check(X7[:, :1], B=50, seed=2, frequency='day'))",
    r"(result = AT.overfit_reality_check(X7[:, 1:1]; B = 50, seed = 2, frequency = "day"))"),
  orc_bench_na = teil(
    r"(overfit_reality_check(X7, benchmark = bna, B = 50, block = 4, seed = 2, frequency = 'day'))",
    r"(result = AT.overfit_reality_check(X7, benchmark=bna, B=50, block=4, seed=2, frequency='day'))",
    r"(result = AT.overfit_reality_check(X7; benchmark = bna, B = 50, block = 4, seed = 2, frequency = "day"))"),
  orc_unter = teil(
    r"(overfit_reality_check(X7[, 2:3] - 0.01, benchmark = 1, B = 40, block = 9, seed = 7, frequency = 'day'))",
    r"(result = AT.overfit_reality_check(X7[:, 1:3] - 0.01, benchmark=1, B=40, block=9, seed=7, frequency='day'))",
    r"(result = AT.overfit_reality_check(X7[:, 2:3] .- 0.01; benchmark = 1, B = 40, block = 9, seed = 7, frequency = "day"))")),
  inp = K8[c("X7", "bna")])
SZ("signal_analysis_raender", "signal_analysis mit step < horizon, degree 0 und 3, splits mit leerer Zelle, Signal mit Nullen und zwei Werten (Welch-Test)", vor = VOR, teile = list(
  sa_step = teil(
    r"(sa <- signal_analysis(d7, 'sig', 'aktien', horizon = 10, step = 3, degree = 0); if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa)",
    r"(result = AT.signal_analysis(d7, 'sig', 'aktien', horizon=10, step=3, degree=0))",
    r"(result = AT.signal_analysis(d7, "sig", "aktien"; horizon = 10, step = 3, degree = 0))"),
  sa_deg3_splits = teil(
    r"(sa <- signal_analysis(d7, 'sig', 'aktien', horizon = 5, bins = 3, splits = 4, degree = 3); if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa)",
    r"(result = AT.signal_analysis(d7, 'sig', 'aktien', horizon=5, bins=3, splits=4, degree=3))",
    r"(result = AT.signal_analysis(d7, "sig", "aktien"; horizon = 5, bins = 3, splits = 4, degree = 3))"),
  sa_null = teil(
    r"(sa <- signal_analysis(d7, 'z', 'aktien', horizon = 4, step = 1, signal2 = 'g', bins2 = 2); if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa)",
    r"(result = AT.signal_analysis(d7, 'z', 'aktien', horizon=4, step=1, signal2='g', bins2=2))",
    r"(result = AT.signal_analysis(d7, "z", "aktien"; horizon = 4, step = 1, signal2 = "g", bins2 = 2))"),
  sa_zwei = teil(
    r"(sa <- signal_analysis(d7, 'g', 'aktien', horizon = 7, step = 1); if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa)",
    r"(result = AT.signal_analysis(d7, 'g', 'aktien', horizon=7, step=1))",
    r"(result = AT.signal_analysis(d7, "g", "aktien"; horizon = 7, step = 1))")),
  inp = K8["d7"])
ref_done()

VOR <- list(r = r"()",
            py = r"(from simlev import _aus_deep_analysis as DA)",
            jl = r"(DA = SL.DeepAnalysis)")
set.seed(182); nd20 <- 800
x20 <- data.frame(date = seq.Date(as.Date("2016-01-01"), by = "day", length.out = nd20), value = 100 * cumprod(1 + rnorm(nd20, 4e-4, 0.01)))
bw20 <- x20[as.integer(format(x20$date, "%u")) < 6, ]; bw20$value <- 50 * cumprod(1 + rnorm(nrow(bw20), 2e-4, 0.008))
bs20 <- bw20[bw20$date >= as.Date("2016-07-01"), ]
bk20 <- data.frame(date = x20$date, value = 100)
up20 <- data.frame(date = x20$date[1:400], value = 100 * 1.0004^(0:399))
dd20 <- data.frame(date = x20$date[1:300], value = c(100, 110, 99, 110, 99, 115, rep(120, 50), 100 + (1:244) / 100))
m2 <- data.frame(date = seq.Date(as.Date("2020-01-31"), by = "day", length.out = 60), value = 100 + sin(1:60))
cpi20 <- data.frame(date = seq.Date(as.Date("2015-12-01"), by = "month", length.out = 30), value = 100 * 1.002^(0:29))
K20 <- list(x20 = x20, bw20 = bw20, bs20 = bs20, bk20 = bk20, up20 = up20, dd20 = dd20, m2 = m2, cpi20 = cpi20)
ref_init("deep_analysis", gruppe = "gleichlauf")
SZ("auswertung_raender", "result_analysis mit Benchmark aus anderem Kalender (Werktage), später beginnendem Benchmark, Benchmark ohne Schwankung, Preisindex als Deflator mit Benchmark und risk_free, nur steigenden Monaten, offenem und gleich tiefem Drawdown, genau zwei Monaten", vor = VOR, teile = list(
  ra_kalender = teil(
    r"(list(result_analysis(x20, benchmark = bw20, rolling_years = 0.5), result_analysis(x20, benchmark = bs20, risk_free = 1.5, rolling_years = 1)))",
    r"(result = [DA.result_analysis(x20, benchmark=bw20, rolling_years=0.5), DA.result_analysis(x20, benchmark=bs20, risk_free=1.5, rolling_years=1)])",
    r"(result = [DA.result_analysis(x20; benchmark = bw20, rolling_years = 0.5), DA.result_analysis(x20; benchmark = bs20, risk_free = 1.5, rolling_years = 1)])"),
  ra_konstant_defl = teil(
    r"(list(result_analysis(x20, benchmark = bk20, rolling_years = 0.5), result_analysis(x20, benchmark = bw20, inflation = cpi20, risk_free = 2, rolling_years = 0.5)))",
    r"(result = [DA.result_analysis(x20, benchmark=bk20, rolling_years=0.5), DA.result_analysis(x20, benchmark=bw20, inflation=cpi20, risk_free=2, rolling_years=0.5)])",
    r"(result = [DA.result_analysis(x20; benchmark = bk20, rolling_years = 0.5), DA.result_analysis(x20; benchmark = bw20, inflation = cpi20, risk_free = 2, rolling_years = 0.5)])"),
  ra_formen = teil(
    r"(list(result_analysis(up20, rolling_years = 0.25), result_analysis(dd20, top_drawdowns = 3, rolling_years = 0.25), result_analysis(m2)))",
    r"(result = [DA.result_analysis(up20, rolling_years=0.25), DA.result_analysis(dd20, top_drawdowns=3, rolling_years=0.25), DA.result_analysis(m2)])",
    r"(result = [DA.result_analysis(up20; rolling_years = 0.25), DA.result_analysis(dd20; top_drawdowns = 3, rolling_years = 0.25), DA.result_analysis(m2)])"),
  momente = teil(
    r"(xs <- list(c(1, 2), c(1, 2, 4), c(1, 2, 4, 8), c(3, 3, 3, 3), c(1, Inf, 2, 3), c(1, NA, 2, 5, 3)); list(vapply(xs, SimLev:::calculate_skewness, 0), vapply(xs, SimLev:::calculate_kurtosis, 0), vapply(xs, SimLev:::calculate_kurtosis, 0, excess = FALSE)))",
    r"(NA = simlev._r.fmt.NA_REAL
from namensraum import namensraum
_sb = namensraum('_sim_base', '_pz_sim')
xs = [np.array(v, dtype=float) for v in ([1, 2], [1, 2, 4], [1, 2, 4, 8], [3, 3, 3, 3], [1, np.inf, 2, 3], [1, NA, 2, 5, 3])]
result = [np.array([_sb.calculate_skewness(v) for v in xs]), np.array([_sb.calculate_kurtosis(v) for v in xs]), np.array([_sb.calculate_kurtosis(v, excess=False) for v in xs])])",
    r"(xs = [[1.0, 2], [1.0, 2, 4], [1.0, 2, 4, 8], [3.0, 3, 3, 3], [1.0, Inf, 2, 3], [1.0, SL.NA, 2, 5, 3]]
result = [[SL.calculate_skewness(v) for v in xs], [SL.calculate_kurtosis(v) for v in xs], [SL.calculate_kurtosis(v; excess = false) for v in xs]])")),
  inp = K20)
ref_done()


# ══════════════════════════════════════════════════════════════════
# Bootstrap von sharpe_test mit gebrochenem block und HAC mit ppy (seit 1.7.0; Erwartung mit dem Stand vor dem Umzug der
# Bootstrap-Schleifen in den gemeinsamen Kern erzeugt). Eigene Zufallsfolge (set.seed).
# ══════════════════════════════════════════════════════════════════
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; AT = namensraum('_ind_analysis_tests', '_pz_ind', '_ueb_analysis_tests', '_aus_analysis_tests'))",
            jl = r"(AT = SL.AnalysisTests)")
set.seed(172); n12 <- 240
r12a <- rnorm(n12, 5e-4, 0.01); r12b <- 0.6 * r12a + rnorm(n12, 1e-4, 0.008)
K12 <- list(r12a = r12a, r12b = r12b)
ref_init("analysis_tests", gruppe = "gleichlauf")
SZ("sharpe_test_bootstrap_raender", "sharpe_test: Bootstrap nicht studentisiert mit gebrochenem block, studentisiert mit kleinem B, HAC mit vorgegebenem ppy", vor = VOR, teile = list(
  st_block_gebrochen = teil(
    r"(list(sharpe_test(r12a, r12b, method = 'bootstrap', B = 25, seed = 11, block = 3.5, studentize = FALSE), sharpe_test(r12a, r12b, method = 'bootstrap', B = 3, seed = 12, block = 2)))",
    r"(result = [AT.sharpe_test(r12a, r12b, method='bootstrap', B=25, seed=11, block=3.5, studentize=False), AT.sharpe_test(r12a, r12b, method='bootstrap', B=3, seed=12, block=2)])",
    r"(result = [AT.sharpe_test(r12a, r12b; method = "bootstrap", B = 25, seed = 11, block = 3.5, studentize = false), AT.sharpe_test(r12a, r12b; method = "bootstrap", B = 3, seed = 12, block = 2)])"),
  st_hac_ppy = teil(
    r"(list(sharpe_test(r12a, r12b, ppy = 250), sharpe_test(r12a, r12b, frequency = 'month', kernel = 'qs')))",
    r"(result = [AT.sharpe_test(r12a, r12b, ppy=250), AT.sharpe_test(r12a, r12b, frequency='month', kernel='qs')])",
    r"(result = [AT.sharpe_test(r12a, r12b; ppy = 250), AT.sharpe_test(r12a, r12b; frequency = "month", kernel = "qs")])")),
  inp = K12)
ref_done()

# ══════════════════════════════════════════════════════════════════
# signal_analysis mit Bereich aus einem Wert (Welch-Rückfall), leerem obersten Bereich,
# ausfallendem Polynomkoeffizienten und Doppeltagen (seit 1.7.0; Erwartung mit dem Stand vor dem Umzug der Rechnung in
# den gemeinsamen Kern erzeugt). Eigene Zufallsfolge (set.seed).
# ══════════════════════════════════════════════════════════════════
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; AT = namensraum('_ind_analysis_tests', '_pz_ind', '_ueb_analysis_tests', '_aus_analysis_tests'))",
            jl = r"(AT = SL.AnalysisTests)")
set.seed(190); n30 <- 300
d30 <- data.frame(date = seq.Date(as.Date("2018-03-01"), by = "day", length.out = n30))
d30$aktien <- 100 * cumprod(1 + rnorm(n30, 3e-4, 0.01))
d30$eins <- c(runif(n30 - 1, -1, 1), 5)[c(seq_len(150), n30, 151:(n30 - 1))]   # genau ein Wert über 4
d30$aus <- runif(n30); d30$aus[c(41, 161)] <- c(1000, -40)                       # Ausreißer (Polynom)
d30$zwei <- 2^(0:(n30 - 1))                                                      # Vorwärtsrendite überall 1
d30$k3 <- rep(c(1, 2, 3), length.out = n30)
d30$s2 <- rnorm(n30)
d30b <- rbind(d30, d30[c(10, 11, 200), ]); d30b <- d30b[order(d30b$date), ]; rownames(d30b) <- NULL
d30b$aktien[c(11, 13)] <- d30b$aktien[c(11, 13)] * 1.01
K30 <- list(d30 = d30, d30b = d30b)
SA30 <- "; if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa"
ref_init("analysis_tests", gruppe = "gleichlauf")
SZ("signal_analysis_bereiche", "signal_analysis mit einem Bereich aus genau einem Wert (Welch-Rückfall), leerem obersten Bereich, ausfallendem Polynomkoeffizienten, Doppeltagen mit zweitem Signal und Abschnitten", vor = VOR, teile = list(
  sa_ein_wert = teil(
    paste0(r"(sa <- signal_analysis(d30, 'eins', 'aktien', horizon = 3, breaks = c(-2, 0, 4, 9), degree = 1))", SA30),
    r"(result = AT.signal_analysis(d30, 'eins', 'aktien', horizon=3, breaks=[-2, 0, 4, 9], degree=1))",
    r"(result = AT.signal_analysis(d30, "eins", "aktien"; horizon = 3, breaks = [-2, 0, 4, 9], degree = 1))", druck = TRUE),
  sa_leer_oben = teil(
    paste0(r"(sa <- signal_analysis(d30, 'eins', 'aktien', horizon = 2, breaks = c(-3, 0, 100, 200), splits = 3))", SA30),
    r"(result = AT.signal_analysis(d30, 'eins', 'aktien', horizon=2, breaks=[-3, 0, 100, 200], splits=3))",
    r"(result = AT.signal_analysis(d30, "eins", "aktien"; horizon = 2, breaks = [-3, 0, 100, 200], splits = 3))"),
  sa_polynom_ausfall = teil(
    paste0(r"(sa <- signal_analysis(d30, 'aus', 'aktien', horizon = 1, degree = 5))", SA30),
    r"(result = AT.signal_analysis(d30, 'aus', 'aktien', horizon=1, degree=5))",
    r"(result = AT.signal_analysis(d30, "aus", "aktien"; horizon = 1, degree = 5))"),
  sa_doppelt_2d = teil(
    paste0(r"(sa <- signal_analysis(d30b, 'aus', 'aktien', horizon = 6, step = 2, bins = 4, signal2 = 's2', bins2 = 3, splits = 3, degree = 1))", SA30),
    r"(result = AT.signal_analysis(d30b, 'aus', 'aktien', horizon=6, step=2, bins=4, signal2='s2', bins2=3, splits=3, degree=1))",
    r"(result = AT.signal_analysis(d30b, "aus", "aktien"; horizon = 6, step = 2, bins = 4, signal2 = "s2", bins2 = 3, splits = 3, degree = 1))", druck = TRUE)),
  inp = K30)
ref_done()

# ══════════════════════════════════════════════════════════════════
# signal_analysis an Stellen, an denen Python bis 1.6.6 von R und Julia abwich (seit 1.7.0 eine Rechnung im gemeinsamen
# Kern): Signal aus -0 und 0 (Vorzeichen von from/to), Bereich aus einem Wert mit step < horizon und Bereiche ohne
# Schwankung (Python: Abbruch durch Division durch 0), Kurs 0 (Python: zusätzliche Warnung "divide by zero").
# Erwartung aus R, das sich dabei nicht geändert hat. Eigene Zufallsfolge (set.seed).
# ══════════════════════════════════════════════════════════════════
set.seed(192); n32 <- 240
d32 <- data.frame(date = seq.Date(as.Date("2018-05-01"), by = "day", length.out = n32))
d32$aktien <- 100 * cumprod(1 + rnorm(n32, 3e-4, 0.01))
d32$nz <- rep(c(-0, 0, 1, -1), length.out = n32)
d32$eins <- c(runif(n32 - 1, -1, 1), 5)[c(seq_len(100), n32, 101:(n32 - 1))]
d32$zwei <- 2^(0:(n32 - 1))
d32$k3 <- rep(c(1, 2, 3), length.out = n32)
d32$null <- d32$aktien; d32$null[c(31, 61)] <- 0
K32 <- list(d32 = d32)
ref_init("analysis_tests", gruppe = "gleichlauf")
SZ("signal_analysis_vereinheitlicht", "signal_analysis mit Signal aus -0 und 0, einem Bereich aus einem Wert bei step < horizon und Bereichen ohne Schwankung", vor = VOR, teile = list(
  sa_minus_null = teil(
    paste0(r"(sa <- signal_analysis(d32, 'nz', 'aktien', horizon = 4, step = 1, signal2 = 'k3', bins2 = 2))", SA30),
    r"(result = AT.signal_analysis(d32, 'nz', 'aktien', horizon=4, step=1, signal2='k3', bins2=2))",
    r"(result = AT.signal_analysis(d32, "nz", "aktien"; horizon = 4, step = 1, signal2 = "k3", bins2 = 2))"),
  sa_ein_wert_nw = teil(
    paste0(r"(sa <- signal_analysis(d32, 'eins', 'aktien', horizon = 4, step = 1, breaks = c(-2, 0, 4, 9), degree = 0))", SA30),
    r"(result = AT.signal_analysis(d32, 'eins', 'aktien', horizon=4, step=1, breaks=[-2, 0, 4, 9], degree=0))",
    r"(result = AT.signal_analysis(d32, "eins", "aktien"; horizon = 4, step = 1, breaks = [-2, 0, 4, 9], degree = 0))"),
  sa_konstant = teil(
    paste0(r"(sa <- signal_analysis(d32, 'k3', 'zwei', horizon = 1, splits = 2))", SA30),
    r"(result = AT.signal_analysis(d32, 'k3', 'zwei', horizon=1, splits=2))",
    r"(result = AT.signal_analysis(d32, "k3", "zwei"; horizon = 1, splits = 2))", druck = TRUE)),
  inp = K32)
ref_done()
ref_init("analysis_tests", gruppe = "fehler")
TB("signal_analysis_kurs_null", "signal_analysis mit Kurs 0 (Vorwärtsrendite unendlich, Abbruch im Polynom)", vor = VOR, zeilen = list(
  zeile("sa_kurs_null",
    r"(signal_analysis(d32, 'eins', 'null', horizon = 2))",
    r"(result = AT.signal_analysis(d32, 'eins', 'null', horizon=2))",
    r"(result = AT.signal_analysis(d32, "eins", "null"; horizon = 2))", inp = K32)))
ref_done()
# Auswertung im gemeinsamen Kern (seit 1.7.0; Erwartung mit dem Stand vor dem Umzug der Rechnungen in den Kern
# erzeugt): Rauschreihe (Schiefe/Kurtosis), Drawdowns direkt (keiner, offen, gleich tief), Kennzahlen mit konstanter
# Reihe, aufgefüllten Tagen und einer echten Rendite, rollierend mit früh endendem und konstantem Benchmark,
# Zins mit Deflator auf Zeilen mit Lücken, Periodenwerte über einen Jahreswechsel. Eigene Zufallsfolge.
VOR <- list(r = r"()",
            py = r"(from simlev import _aus_deep_analysis as DA)",
            jl = r"(DA = SL.DeepAnalysis)")
set.seed(1212); nd40 <- 500
d40 <- seq.Date(as.Date("2018-12-20"), by = "day", length.out = nd40)
ra40 <- data.frame(date = d40, value = 100 * 1.0001^(0:(nd40 - 1)))
x40 <- data.frame(date = d40, value = 100 * cumprod(1 + rnorm(nd40, 3e-4, 0.01)))
lu40 <- x40; lu40$value[sample(2:(nd40 - 1), 150)] <- NA
bf40 <- data.frame(date = d40[1:200], value = 50 * cumprod(1 + rnorm(200, 1e-4, 0.008)))
bk40 <- data.frame(date = d40, value = 7)
kt40 <- data.frame(date = d40[1:40], value = 5)
e40 <- data.frame(date = d40[1:3], value = c(100, NA, 101))
dt40 <- data.frame(date = d40[1:12], value = c(100, 90, 100, 90, 95, 100, 101, 91.9, 101, 120, 108, 110))
rr40 <- round(cumsum(rnorm(nd40, 0, 0.02)) + 2, 4)
cpi40 <- 100 * cumprod(1 + rnorm(nd40, 2e-4, 1e-3))
K40 <- list(ra40 = ra40, x40 = x40, lu40 = lu40, bf40 = bf40, bk40 = bk40, kt40 = kt40, e40 = e40, dt40 = dt40, rr40 = rr40,
            cpi40 = cpi40)
ref_init("deep_analysis", gruppe = "gleichlauf")
SZ("auswertung_kern", "Auswertung im gemeinsamen Kern: Rauschreihe, Drawdowns direkt, Kennzahlen mit konstanter Reihe, aufgefüllten Tagen und einer echten Rendite, rollierend mit früh endendem und konstantem Benchmark, Zins mit Deflator, Periodenwerte", vor = VOR, teile = list(
  ak_rauschen = teil(
    r"(result_analysis(list(R = ra40, X = x40), benchmark = "X", rolling_years = 0.25))",
    r"(result = DA.result_analysis({'R': ra40, 'X': x40}, benchmark='X', rolling_years=0.25))",
    r"(result = DA.result_analysis(["R" => ra40, "X" => x40]; benchmark = "X", rolling_years = 0.25))"),
  ak_drawdowns = teil(
    r"(s <- SimLev:::.da_series(dt40, 'A'); k <- SimLev:::.da_series(kt40, 'K'); list(SimLev:::.da_drawdowns(s$date, s$value, Inf), SimLev:::.da_drawdowns(s$date, s$value, 0), SimLev:::.da_drawdowns(k$date, k$value)))",
    r"(s = DA._da_series(dt40, 'A'); k = DA._da_series(kt40, 'K'); result = [DA._da_drawdowns(s['date'], s['value'], float('inf')), DA._da_drawdowns(s['date'], s['value'], 0), DA._da_drawdowns(k['date'], k['value'])])",
    r"(s = DA._da_series(dt40, "A"); k = DA._da_series(kt40, "K"); result = [DA._da_drawdowns(s.date, s.value, Inf), DA._da_drawdowns(s.date, s.value, 0), DA._da_drawdowns(k.date, k.value)])"),
  ak_kennzahlen = teil(
    r"(f <- function(x, n) { s <- SimLev:::.da_series(x, n); unname(SimLev:::.da_metrics(s, rr40[seq_along(s$date)], 252, c(0.01, 0.05))) }; list(f(kt40, 'K'), f(lu40, 'L'), f(e40, 'E'), f(dt40, 'D')))",
    r"(import numpy as np
def f(x, n):
    s = DA._da_series(x, n)
    return DA._da_metrics(s, np.asarray(rr40, dtype=np.float64)[:len(s['date'])], 252.0, [0.01, 0.05]).to_numpy()
result = [f(kt40, 'K'), f(lu40, 'L'), f(e40, 'E'), f(dt40, 'D')])",
    r"(f(x, n) = (s = DA._da_series(x, n); DA._da_metrics(s, collect(Float64, rr40)[1:length(s.date)], 252.0, [0.01, 0.05])[2])
result = [f(kt40, "K"), f(lu40, "L"), f(e40, "E"), f(dt40, "D")])"),
  ak_rolling = teil(
    r"(s <- SimLev:::.da_series(x40, 'A'); cum <- SimLev:::.da_rf(s$date, rr40, 1L, NULL)$cum; list(SimLev:::.da_rolling(s, SimLev:::.da_series(bf40, 'B'), 3, cum), SimLev:::.da_rolling(s, SimLev:::.da_series(bk40, 'C'), 2, cum), SimLev:::.da_rolling(s, NULL, 30, cum)))",
    r"(s = DA._da_series(x40, 'A'); cum = DA._da_rf(s['date'], rr40, [0], None)['cum']; result = [DA._da_rolling(s, DA._da_series(bf40, 'B'), 3, cum), DA._da_rolling(s, DA._da_series(bk40, 'C'), 2, cum), DA._da_rolling(s, None, 30, cum)])",
    r"(s = DA._da_series(x40, "A"); cum = DA._da_rf(s.date, collect(Float64, rr40), [1], nothing)["cum"]; result = Any[DA._da_rolling(s, DA._da_series(bf40, "B"), 3, cum), DA._da_rolling(s, DA._da_series(bk40, "C"), 2, cum), DA._da_rolling(s, nothing, 30, cum)])"),
  ak_zins = teil(
    r"(s <- SimLev:::.da_series(lu40, 'L'); kk <- c(1L, which(!s$filled[-1]) + 1L); z <- SimLev:::.da_rf(s$date, rr40, kk, cpi40 / cpi40[1]); p <- SimLev:::.da_period_values(s$date, s$value, 'year'); list(z$r, z$ann, z$cum, as.numeric(p$date), p$value, SimLev:::.da_monthly_table(s)))",
    r"(import numpy as np
s = DA._da_series(lu40, 'L'); kk = np.concatenate([[0], np.flatnonzero(~s['filled'][1:]) + 1]); c = np.asarray(cpi40, dtype=np.float64)
z = DA._da_rf(s['date'], rr40, kk, c / c[0]); p = DA._da_period_values(s['date'], s['value'], 'year')
result = [z['r'], z['ann'], z['cum'], np.asarray(p['date'], dtype=np.float64), np.asarray(p['value'], dtype=np.float64), DA._da_monthly_table(s)])",
    r"(s = DA._da_series(lu40, "L"); kk = vcat(1, findall(.!s.filled[2:end]) .+ 1); c = collect(Float64, cpi40)
z = DA._da_rf(s.date, collect(Float64, rr40), kk, c ./ c[1]); p = DA._da_period_values(s.date, s.value, "year")
result = Any[z["r"], z["ann"], z["cum"], p.date, p.value, DA._da_monthly_table(s)])")),
  inp = K40)
ref_done()
# Benchmark-Kennzahlen, Korrelationen und Aufbereitung der Reihen im gemeinsamen Kern (seit 1.7.0; Erwartung mit dem
# Stand vor dem Umzug der Rechnungen in den Kern erzeugt): Reihe und Benchmark mit aufgefüllten Tagen (innere NA und
# Attribut filled aus series_align), Benchmark nur steigend bzw. nur fallend, drei Reihen mit verschiedenen Kalendern,
# gemeinsame Tage in einem, drei und zu wenigen Monaten, .da_benchmark direkt (Zins als Reihe, Deflator), .da_series
# mit unsortierten und doppelten Zeilen und NA am Rand; als Fehler zu wenige gemeinsame Renditen und genau zwei Monate.
# Eigene Zufallsfolge.
VOR <- list(r = r"()",
            py = r"(from simlev import _aus_deep_analysis as DA)",
            jl = r"(DA = SL.DeepAnalysis)")
set.seed(1213); nd50 <- 400
d50 <- seq.Date(as.Date("2019-01-01"), by = "day", length.out = nd50)
a50 <- data.frame(date = d50, value = 100 * cumprod(1 + rnorm(nd50, 3e-4, 0.01)))
a50$value[sample(2:(nd50 - 1), 40)] <- NA
w50 <- a50[as.integer(format(a50$date, "%u")) < 6, ]; w50$value <- 80 * cumprod(1 + rnorm(nrow(w50), 2e-4, 0.008))
w50$value[c(30, 31, 90)] <- NA; rownames(w50) <- NULL
l50 <- data.frame(date = d50[sort(sample(31:nd50, 250))], value = 60 * cumprod(1 + rnorm(250, 1e-4, 0.012)))
up50 <- data.frame(date = d50, value = 100 * cumprod(1 + 1e-4 + abs(rnorm(nd50, 0, 0.002))))
dn50 <- data.frame(date = d50, value = 100 * cumprod(1 - 1e-4 - abs(rnorm(nd50, 0, 0.002))))
m1a <- data.frame(date = seq.Date(as.Date("2021-01-01"), by = "day", length.out = 31), value = 100 * cumprod(1 + rnorm(31, 0, 0.01)))
m1b <- m1a; m1b$value <- 50 * cumprod(1 + rnorm(31, 0, 0.01))
m3a <- data.frame(date = seq.Date(as.Date("2021-01-10"), by = "day", length.out = 70), value = 100 * cumprod(1 + rnorm(70, 0, 0.01)))
m3b <- m3a; m3b$value <- 50 * cumprod(1 + rnorm(70, 0, 0.01))
m2a <- data.frame(date = seq.Date(as.Date("2021-01-10"), by = "day", length.out = 45), value = 100 * cumprod(1 + rnorm(45, 0, 0.01)))
m2b <- m2a; m2b$value <- 50 * cumprod(1 + rnorm(45, 0, 0.01))
k25 <- m3a[1:25, ]
b3 <- data.frame(date = d50[1:3], value = c(10, 10.5, 10.2))
rf50 <- data.frame(date = d50[c(1, 200)], rate = c(1, 3))
rr50 <- round(cumsum(rnorm(nd50, 0, 0.05)) + 1.5, 4)
us50 <- data.frame(date = d50[c(20, 5, 7, 7, 9, 9, 3, NA, 12, 15, 2, 30, 11)], value = c(NA, 1, 2, 3, 4, NA, NA, 9, 5, 6, 7, NA, 8))
K50 <- list(a50 = a50, w50 = w50, l50 = l50, up50 = up50, dn50 = dn50, m1a = m1a, m1b = m1b, m3a = m3a, m3b = m3b, m2a = m2a,
            m2b = m2b, k25 = k25, b3 = b3, rr50 = rr50, us50 = us50, rf50 = rf50)
ref_init("deep_analysis", gruppe = "gleichlauf")
SZ("auswertung_benchmark", "Benchmark-Kennzahlen und Korrelationen: aufgefüllte Tage, Benchmark nur steigend oder fallend, drei Kalender, gemeinsame Tage in einem und drei Monaten oder zu wenige, .da_benchmark direkt mit Zins als Reihe und Deflator, .da_series mit unsortierten und doppelten Zeilen", vor = VOR, teile = list(
  ab_gefuellt = teil(
    r"(result_analysis(list(A = a50, B = series_align(value = w50)), benchmark = 'B', risk_free = 1, rolling_years = 0.5))",
    r"(from simlev._kon_data_prep import series_align
result = DA.result_analysis({'A': a50, 'B': series_align(value=w50)}, benchmark='B', risk_free=1, rolling_years=0.5))",
    r"(result = DA.result_analysis(SL.RList("A" => a50, "B" => SL.DataPrep.series_align(value = w50)); benchmark = "B", risk_free = 1, rolling_years = 0.5))"),
  ab_richtung = teil(
    r"(list(result_analysis(list(A = a50, U = up50), benchmark = 'U', rolling_years = 0.5), result_analysis(list(D = dn50, A = a50), benchmark = 'D', inflation = 2, rolling_years = 0.5)))",
    r"(result = [DA.result_analysis({'A': a50, 'U': up50}, benchmark='U', rolling_years=0.5), DA.result_analysis({'D': dn50, 'A': a50}, benchmark='D', inflation=2, rolling_years=0.5)])",
    r"(result = [DA.result_analysis(SL.RList("A" => a50, "U" => up50); benchmark = "U", rolling_years = 0.5), DA.result_analysis(SL.RList("D" => dn50, "A" => a50); benchmark = "D", inflation = 2, rolling_years = 0.5)])"),
  ab_kalender3 = teil(
    r"(result_analysis(list(A = a50, W = w50, L = l50), benchmark = 'W', risk_free = rf50, rolling_years = 0.5))",
    r"(result = DA.result_analysis({'A': a50, 'W': w50, 'L': l50}, benchmark='W', risk_free=rf50, rolling_years=0.5))",
    r"(result = DA.result_analysis(SL.RList("A" => a50, "W" => w50, "L" => l50); benchmark = "W", risk_free = rf50, rolling_years = 0.5))"),
  ab_monate = teil(
    r"(list(result_analysis(list(A = m1a, B = m1b)), result_analysis(list(A = m3a, B = m3b), rolling_years = 0.25), result_analysis(list(A = k25, B = m3b))))",
    r"(result = [DA.result_analysis({'A': m1a, 'B': m1b}), DA.result_analysis({'A': m3a, 'B': m3b}, rolling_years=0.25), DA.result_analysis({'A': k25, 'B': m3b})])",
    r"(result = [DA.result_analysis(SL.RList("A" => m1a, "B" => m1b)), DA.result_analysis(SL.RList("A" => m3a, "B" => m3b); rolling_years = 0.25), DA.result_analysis(SL.RList("A" => k25, "B" => m3b))])"),
  ab_direkt = teil(
    r"(s <- SimLev:::.da_series(a50, 'A'); b <- SimLev:::.da_series(w50, 'W'); r <- rr50[seq_along(s$date)]; sd <- SimLev:::.da_deflate(s, 2); list(unname(SimLev:::.da_benchmark(s, b, r, 250, 0.05, 0.03)), unname(SimLev:::.da_benchmark(sd, b, r, 365.25, 0.01, 0.02)), unname(SimLev:::.da_benchmark(b, s, rr50[seq_along(b$date)], 12, 0, 0))))",
    r"(import numpy as np
s = DA._da_series(a50, 'A'); b = DA._da_series(w50, 'W'); r = np.asarray(rr50, dtype=np.float64)[:len(s['date'])]; sd = DA._da_deflate(s, 2)
result = [DA._da_benchmark(s, b, r, 250.0, 0.05, 0.03), DA._da_benchmark(sd, b, r, 365.25, 0.01, 0.02), DA._da_benchmark(b, s, np.asarray(rr50, dtype=np.float64)[:len(b['date'])], 12.0, 0.0, 0.0)])",
    r"(s = DA._da_series(a50, "A"); b = DA._da_series(w50, "W"); r = collect(Float64, rr50)[1:length(s.date)]; sd = DA._da_deflate(s, 2)
result = [DA._da_benchmark(s, b, r, 250.0, 0.05, 0.03), DA._da_benchmark(sd, b, r, 365.25, 0.01, 0.02), DA._da_benchmark(b, s, collect(Float64, rr50)[1:length(b.date)], 12.0, 0.0, 0.0)])"),
  ab_reihe = teil(
    r"(s <- SimLev:::.da_series(us50, 'U'); g <- SimLev:::.da_series(series_align(value = w50), 'G'); list(as.numeric(s$date), s$value, s$filled, as.numeric(g$date), g$value, g$filled))",
    r"(import numpy as np
from simlev._kon_data_prep import series_align
s = DA._da_series(us50, 'U'); g = DA._da_series(series_align(value=w50), 'G')
result = [np.asarray(s['date'], dtype=np.float64), s['value'], s['filled'], np.asarray(g['date'], dtype=np.float64), g['value'], g['filled']])",
    r"(s = DA._da_series(us50, "U"); g = DA._da_series(SL.DataPrep.series_align(value = w50), "G")
result = Any[s.date, s.value, s.filled, g.date, g.value, g.filled])")),
  inp = K50)
ref_done()
ref_init("deep_analysis", gruppe = "fehler")
TB("auswertung_benchmark_fehler", "result_analysis mit zu wenigen gemeinsamen Renditen zum Benchmark und mit gemeinsamen Tagen in genau zwei Monaten", vor = VOR, zeilen = list(
  zeile("ab_wenig",
    r"(result_analysis(list(A = a50, B = b3), benchmark = 'B'))",
    r"(result = DA.result_analysis({'A': a50, 'B': b3}, benchmark='B'))",
    r"(result = DA.result_analysis(SL.RList("A" => a50, "B" => b3); benchmark = "B"))", inp = K50),
  zeile("ab_zwei_monate",
    r"(result_analysis(list(A = m2a, B = m2b)))",
    r"(result = DA.result_analysis({'A': m2a, 'B': m2b}))",
    r"(result = DA.result_analysis(SL.RList("A" => m2a, "B" => m2b)))", inp = K50)))
ref_done()
# Reihen ohne Schwankung (seit 1.7.0: eine Prüfung im Kern, Abbruch mit Spaltennamen bzw. NA mit Hinweis; Sharpe-
# Funktionen mit der Schwelle 1e-10 je Periode; RSI ohne Kursänderung mit dem Vortageswert; Signale bei Gleichstand ohne
# Kauf und Verkauf). Daten: zwei Irrfahrten a, b, konstanter Kurs k, Geldmarkt mit festem Zins g (Streuung der
# Renditen im Rundungsrauschen), Irrfahrt f mit flachem Abschnitt (Zeilen 101 bis 260). Eigene Zufallsfolge.
set.seed(4170); nk <- 420
dk <- data.frame(date = seq.Date(as.Date("2016-01-04"), by = "day", length.out = nk * 7 / 5 + 7))
dk <- dk[!(as.POSIXlt(dk$date)$wday %in% c(0, 6)), , drop = FALSE][seq_len(nk), , drop = FALSE]; rownames(dk) <- NULL
dk$a <- 100 * cumprod(1 + rnorm(nk, 3e-4, 0.01)); dk$b <- 50 * cumprod(1 + rnorm(nk, 2e-4, 0.008))
dk$k <- rep(100, nk); dk$g <- 100 * 1.0001^(0:(nk - 1))
fk <- 80 * cumprod(1 + rnorm(nk, 0, 0.01)); fk[101:260] <- fk[101]; dk$f <- fk
rgk <- diff(dk$g) / dk$g[-nk]; rak <- diff(dk$a) / dk$a[-nk]
KK <- list(dk = dk, rgk = rgk, rak = rak)
VOR <- list(r = r"()",
            py = r"(import pandas as pd
from simlev import _ueb_overfitting as OF, _por_optimize as O, _abh_dependence as D, _abh_scenarios as SC
from namensraum import namensraum
AT = namensraum('_ind_analysis_tests', '_pz_ind', '_ueb_analysis_tests', '_aus_analysis_tests')
from simlev import _reg_regimes as RG, _tak_tactical as T, _ind_indicators as IND, _ind_signals as SG, _sim_simulation as EN, _pz_sim as PZS)",
            jl = r"(AT = SL.AnalysisTests; OF = SL.Overfitting; O = SL.Optimize; D = SL.Dependence; SC = SL.Scenarios
RG = SL.Regimes; T = SL.Tactical; IND = SL.Indicators; SG = SL.Signals)")
ref_init("konstant", gruppe = "gleichlauf")
SZ("konstante_verlaeufe_werte", "Reihen ohne Schwankung mit Ergebnis: RSI, Stochastik auf dem RSI und ConnorsRSI im flachen Abschnitt (Vortageswert, Stochastik 50), RSI nach Ehlers auf konstantem Kurs (NA mit Hinweis), Signale auf konstantem Kurs (weder Kauf noch Verkauf), rollierende Korrelation mit flachem Abschnitt (NA mit Hinweis), Optimierung mit Geldmarkt (Hinweis), Schiefe und Kurtosis im Rundungsrauschen (NA)", vor = VOR, teile = list(
  kv_rsi_flach = teil(
    r"(list(indicator_rsi(dk$f, n = 14), indicator_stochastic(dk$f, n = 14, source = 'rsi', rsi_n = 14), indicator_connors_rsi(dk$f)))",
    r"(result = [IND.indicator_rsi(dk['f'], n=14), IND.indicator_stochastic(dk['f'], n=14, source='rsi', rsi_n=14), IND.indicator_connors_rsi(dk['f'])])",
    r"(result = Any[IND.indicator_rsi(dk.f; n = 14), IND.indicator_stochastic(dk.f; n = 14, source = "rsi", rsi_n = 14), IND.indicator_connors_rsi(dk.f)])"),
  kv_rsi_ehlers = teil(
    r"(list(indicator_rsi(dk$k, method = 'ehlers'), indicator_rsi(dk$f, method = 'ehlers')))",
    r"(result = [IND.indicator_rsi(dk['k'], method='ehlers'), IND.indicator_rsi(dk['f'], method='ehlers')])",
    r"(result = Any[IND.indicator_rsi(dk.k; method = "ehlers"), IND.indicator_rsi(dk.f; method = "ehlers")])"),
  kv_signale = teil(
    r"(list(signal_sma(dk$k, n = 50), signal_ema(dk$k * 1.2345, n = 50), signal_crossover(dk$k, fast = 5, slow = 20, type = 'ema'), signal_momentum(dk$k, n = 20), signal_sma(dk$f, n = 20)))",
    r"(result = [SG.signal_sma(dk['k'], n=50), SG.signal_ema(dk['k'] * 1.2345, n=50), SG.signal_crossover(dk['k'], fast=5, slow=20, type='ema'), SG.signal_momentum(dk['k'], n=20), SG.signal_sma(dk['f'], n=20)])",
    r"(result = Any[SG.signal_sma(dk.k; n = 50), SG.signal_ema(dk.k .* 1.2345; n = 50), SG.signal_crossover(dk.k; fast = 5, slow = 20, type = "ema"), SG.signal_momentum(dk.k; n = 20), SG.signal_sma(dk.f; n = 20)])"),
  kv_rollkor = teil(
    r"(dependence_analysis(dk, c('a', 'f'), frequency = 'day', window = 20L, copulas = FALSE, dcc = FALSE, B = 0)$rolling)",
    r"(result = D.dependence_analysis(dk, ['a', 'f'], frequency='day', window=20, copulas=False, dcc=False, B=0)['rolling'])",
    r"(result = D.dependence_analysis(dk, ["a", "f"]; frequency = "day", window = 20, copulas = false, dcc = false, B = 0)["rolling"])"),
  kv_opt_hinweis = teil(
    r"(portfolio_optimize(dk, c('a', 'b', 'g'), method = 'min_variance')$weights)",
    r"(result = O.portfolio_optimize(dk, assets=['a', 'b', 'g'], method='min_variance')['weights'])",
    r"(result = O.portfolio_optimize(dk; assets = ["a", "b", "g"], method = "min_variance")["weights"])"),
  kv_momente = teil(
    r"(list(SimLev:::calculate_skewness(rgk), SimLev:::calculate_kurtosis(rgk), SimLev:::calculate_skewness(rak)))",
    r"(result = [PZS.calculate_skewness(rgk), PZS.calculate_kurtosis(rgk), PZS.calculate_skewness(rak)])",
    r"(result = Any[SL.calculate_skewness(rgk), SL.calculate_kurtosis(rgk), SL.calculate_skewness(rak)])")),
  inp = KK)
ref_done()
ref_init("konstant", gruppe = "fehler")
TB("konstante_verlaeufe_abbruch", "Reihen ohne Schwankung, wo das Verfahren nicht definiert ist: Abbruch mit Funktions- und Spaltennamen (Taktik mit Risikoanlage, Optimierung max_sharpe/max_diversification/CPCV, Abhängigkeit, Szenarien, Regime, Signal-Analyse, Sharpe-Funktionen mit der Schwelle 1e-10 je Periode)", vor = VOR, zeilen = list(
  zeile("kv_ttv",
    r"(tactical_target_volatility(dk, c(a = 0.6, k = 0.4), safe = 'g'))",
    r"(result = T.tactical_target_volatility(dk, pd.Series({'a': 0.6, 'k': 0.4}), safe='g'))",
    r"(result = T.tactical_target_volatility(dk, SL.named("a" => 0.6, "k" => 0.4), "g"))", inp = KK),
  zeile("kv_tcv",
    r"(tactical_conditional_volatility(dk, c(a = 0.5, g = 0.5), safe = 'k'))",
    r"(result = T.tactical_conditional_volatility(dk, pd.Series({'a': 0.5, 'g': 0.5}), safe='k'))",
    r"(result = T.tactical_conditional_volatility(dk, SL.named("a" => 0.5, "g" => 0.5), "k"))", inp = KK),
  zeile("kv_opt_ms",
    r"(portfolio_optimize(dk, c('a', 'b', 'g'), method = 'max_sharpe'))",
    r"(result = O.portfolio_optimize(dk, assets=['a', 'b', 'g'], method='max_sharpe'))",
    r"(result = O.portfolio_optimize(dk; assets = ["a", "b", "g"], method = "max_sharpe"))", inp = KK),
  zeile("kv_opt_md",
    r"(portfolio_optimize(dk, c('a', 'b', 'g'), method = 'max_diversification'))",
    r"(result = O.portfolio_optimize(dk, assets=['a', 'b', 'g'], method='max_diversification'))",
    r"(result = O.portfolio_optimize(dk; assets = ["a", "b", "g"], method = "max_diversification"))", inp = KK),
  zeile("kv_cpcv",
    r"(portfolio_cpcv(dk, c('a', 'k')))",
    r"(result = O.portfolio_cpcv(dk, assets=['a', 'k']))",
    r"(result = O.portfolio_cpcv(dk; assets = ["a", "k"]))", inp = KK),
  zeile("kv_dep",
    r"(dependence_analysis(dk, c('a', 'k')))",
    r"(result = D.dependence_analysis(dk, ['a', 'k']))",
    r"(result = D.dependence_analysis(dk, ["a", "k"]))", inp = KK),
  zeile("kv_tail_covar",
    r"(tail_covar(dk, 'a', c('g', 'b')))",
    r"(result = D.tail_covar(dk, 'a', ['g', 'b']))",
    r"(result = D.tail_covar(dk, "a", ["g", "b"]))", inp = KK),
  zeile("kv_scen",
    r"(scenario_copula(dk, c('a', 'k'), n = 20, seed = 1))",
    r"(result = SC.scenario_copula(dk, ['a', 'k'], n=20, seed=1))",
    r"(result = SC.scenario_copula(dk, ["a", "k"]; n = 20, seed = 1))", inp = KK),
  zeile("kv_hmm",
    r"(regime_hmm(dk, c('a', 'g'), frequency = 'day'))",
    r"(result = RG.regime_hmm(dk, ['a', 'g'], frequency='day'))",
    r"(result = RG.regime_hmm(dk, ["a", "g"]; frequency = "day"))", inp = KK),
  zeile("kv_siga",
    r"(signal_analysis(dk, 'a', 'k'))",
    r"(result = AT.signal_analysis(dk, 'a', 'k'))",
    r"(result = AT.signal_analysis(dk, "a", "k"))", inp = KK),
  zeile("kv_sharpe_test",
    r"(sharpe_test(rgk, rak))",
    r"(result = AT.sharpe_test(rgk, rak))",
    r"(result = AT.sharpe_test(rgk, rak))", inp = KK),
  zeile("kv_psr",
    r"(sharpe_probabilistic(rgk))",
    r"(result = OF.sharpe_probabilistic(rgk))",
    r"(result = OF.sharpe_probabilistic(rgk))", inp = KK),
  zeile("kv_mtr",
    r"(sharpe_min_track_record(rgk))",
    r"(result = AT.sharpe_min_track_record(rgk))",
    r"(result = AT.sharpe_min_track_record(rgk))", inp = KK)))
ref_done()
ref_schreiben()
