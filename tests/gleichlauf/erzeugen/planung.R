# tests/gleichlauf/erzeugen/planung.R – Bereich planung als Szenarien und Tabellen (seit 1.4.2; bis 1.4.1 Einzelfälle je Modul und Funktion).
# Planung: verschobene Renditen, gepoolter Bootstrap, Portfoliorenditen, Zielplanung, Szenarien (Entropy Pooling,
# Copula, Krisen) und taktische Allokation (Regeln, Rotation, Zielvolatilität, Gleitpfad), Eingabeprüfungen.
#   gleichlauf  Szenarien: je Szenario ein Aufruf bzw. eine kurze Aufrufkette, die mehrere Ergebnisse zugleich prüft
#               (Teile; Name = bisherige Fallkennung). Feld note: "prüft: …"
#   fehler      je Funktion eine Tabelle "Eingabe -> Meldung" (jede Zeile ein eigener Aufruf)
#   ausgabe     print()/summary() als Tabelle
# Herkunft der Erwartung: R. Daten und Hilfen wie in tests/werkzeuge/breite/planung.R (Breitenprüfung mit allen bisherigen Fällen).
# Aufruf (Repo-Wurzel): LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek mit SimLev> Rscript tests/gleichlauf/erzeugen/planung.R
# Ausgabe tests/{gleichlauf,fehler,ausgabe}/faelle/planung.jsonl.gz (Format: ref_tools.R, Szenarien: szenario_tools.R).
source("tests/gleichlauf/erzeugen/ref_tools.R"); source("tests/gleichlauf/erzeugen/szenario_tools.R")
ref_bereich("planung")
EIN <- list()   # Eingaben je bisherigem Fall (Momentaufnahme an der Stelle, an der der Fall im alten Generator stand)

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Modul planning
# ════════════════════════════════════════════════════════════════════════════════════════════════════
P <- "from namensraum import namensraum\nPL = namensraum('_kon_planning', '_boo_planning', '_por_planning', '_pla_planning', '_gnu_planning')\n"
JH <- "PL = SL.Planning\n"   # Kopf des Julia-Codes (jl)
SH <- function(call) sprintf("x <- %s; list(data = x, shift = attr(x, 'shift'))", call)
PSH <- function(call) paste0(P, sprintf("x = %s\nresult = {'data': x, 'shift': x.attrs['shift']}", call))
# ── series_shift_return ─────────────────────────────────────────────────────
set.seed(1)
d <- data.frame(date = seq.Date(as.Date("2000-01-01"), by = "day", length.out = 1500))
d$us <- exp(rnorm(1500, 3e-4, 0.01)); d$eu <- exp(rnorm(1500, 1e-4, 0.012)); d$x <- 1
pr <- data.frame(date = d$date, us = 100 * cumprod(d$us), eu = 100 * cumprod(d$eu))
set.seed(2); o <- sample(nrow(pr)); prs <- pr[o, ]
dn <- d; dn$us[c(3, 700)] <- NA
I <- list(d = d, pr = pr, prs = prs, dn = dn)
EIN[["planning/ser_named"]] <- I
EIN[["planning/ser_prices_unsorted"]] <- I
EIN[["planning/ser_nodate"]] <- I
EIN[["planning/ser_err_df"]] <- I
EIN[["planning/ser_err_col"]] <- I
EIN[["planning/ser_err_target"]] <- I
EIN[["planning/ser_err_named"]] <- list()
EIN[["planning/ser_err_dup"]] <- I
# ── .period_gross ───────────────────────────────────────────────────────────
pg <- pr[seq(1, 1500, 3), ]; pg$us[c(1, 2, 40)] <- NA
# ── bootstrap_pooled ────────────────────────────────────────────────────────
set.seed(1)
land <- function(mu, n = 70) {
  d <- data.frame(date = seq.Date(as.Date("1950-12-31"), by = "year", length.out = n))
  d$aktien <- 100 * cumprod(exp(rnorm(n, mu, 0.18)))
  d$anleihen <- 100 * cumprod(exp(rnorm(n, 0.02, 0.06)))
  d$cpi <- 100 * cumprod(exp(rnorm(n, 0.025, 0.02)))
  d
}
ds <- list(de = land(0.05), us = land(0.07), jp = land(0.03, 40))
mland <- function(mu, n = 240) {
  d <- data.frame(date = seq.Date(as.Date("1990-01-31"), by = "month", length.out = n))
  d$aktien <- 100 * cumprod(exp(rnorm(n, mu / 12, 0.05))); d$anleihen <- 100 * cumprod(exp(rnorm(n, 0.002, 0.01)))
  d$cpi <- 100 * cumprod(exp(rnorm(n, 0.002, 0.003))); d
}
dm <- list(a = mland(0.06), b = mland(0.02, 180))
dm$b$aktien[c(5, 6)] <- NA
I <- list(ds = ds, dm = dm)
EIN[["planning/pb_default"]] <- I
EIN[["planning/pb_unnamed_w"]] <- I
EIN[["planning/pb_target"]] <- I
EIN[["planning/pb_target_named"]] <- I
EIN[["planning/pb_err_names"]] <- I
EIN[["planning/pb_err_w_neg"]] <- I
EIN[["planning/pb_err_w_names"]] <- I
EIN[["planning/pb_err_few"]] <- I
EIN[["planning/pb_err_freq"]] <- I
# ── portfolio_returns ───────────────────────────────────────────────────────
set.seed(1); n <- 650   # bis 1.4.1 n <- 1300 (kürzer, Abdeckung gleich)
pd0 <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "3 days", length.out = n))
pd0$aktien <- 100 * cumprod(1 + rnorm(n, 1e-3, 0.02)); pd0$anleihen <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.004))
pd0$gold <- 100 * cumprod(1 + rnorm(n, 2e-4, 0.01)); pd0$gold[1:200] <- NA; pd0$anleihen[c(500, 501)] <- NA
cand <- lapply(c(a20 = 0.2, a60 = 0.6, a100 = 1), function(a) c(aktien = a, anleihen = 1 - a))
I <- list(pd0 = pd0, cand = cand)
PC <- "cand = {k: pd.Series(v) for k, v in cand.items()}\n"
# Episoden aus regime_subset (seit 1.7.0 im Katalog): Monatsrenditen nur innerhalb der Episoden Jan-Feb und Mai-Jun
EIN[["planning/pr_episoden"]] <- list(pm = data.frame(date = as.Date(c("2020-01-31", "2020-02-29", "2020-03-31", "2020-04-30",
                                                                      "2020-05-31", "2020-06-30")),
                                                    A = c(100, 110, 120, 130, 140, 154), k = c(1, 1, 0, 0, 1, 1)))
EIN[["planning/pr_quarter"]] <- I
EIN[["planning/pr_month_gold"]] <- I
# ── planning_goal ───────────────────────────────────────────────────────────
set.seed(1)
R <- sapply(c(a20 = 0.2, a60 = 0.6, a100 = 1), function(a) exp(rnorm(120, 0.01 + 0.04 * a, 0.02 + 0.16 * a)))
I <- list(R = R)
EIN[["planning/go_ex"]] <- I
EIN[["planning/go_noname"]] <- I
EIN[["planning/go_df"]] <- I
set.seed(3)
S5 <- cbind(safe = exp(rnorm(5, 0.02, 0.01)), mid = exp(rnorm(5, 0.04, 0.1)), risky = exp(rnorm(5, 0.06, 0.25)))
EIN[["planning/go_warn"]] <- list(S5 = S5)
EIN[["planning/go_err_R"]] <- I
EIN[["planning/go_err_start"]] <- I
EIN[["planning/go_err_goal"]] <- I
EIN[["planning/go_err_h0"]] <- I
EIN[["planning/go_err_grid"]] <- I
EIN[["planning/go_err_sim"]] <- I
EIN[["planning/go_err_cf0"]] <- I

# Vorspann je Szenario bzw. Tabellenzeile (gemeinsame Objekte des Moduls)
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; PL = namensraum('_kon_planning', '_boo_planning', '_por_planning', '_pla_planning', '_gnu_planning'))",
            jl = r"(PL = SL.Planning)")

ref_init("planning", gruppe = "gleichlauf")
SZ("verschobene_renditen", "series_shift_return mit benannter Verschiebung, Kursen unsortiert, ohne Datum", vor = VOR, teile = list(
  ser_named = teil(
    r"(x <- series_shift_return(d, c('us', 'eu'), c(eu = 3, us = 5)); list(data = x, shift = attr(x, 'shift')))",
    r"(x = PL.series_shift_return(d, ['us', 'eu'], pd.Series({'eu': 3, 'us': 5}))
result = {'data': x, 'shift': x.attrs['shift']})",
    r"(x = PL.series_shift_return(d, ["us", "eu"], SL.named("eu" => 3, "us" => 5))
result = SL.RList("data" => x, "shift" => SL.attrs(x)["shift"]))", inp = ein("planning/ser_named", c("d"))),
  ser_prices_unsorted = teil(
    r"(x <- series_shift_return(prs, 'us', 4, type = 'prices'); list(data = x, shift = attr(x, 'shift')))",
    r"(x = PL.series_shift_return(prs, 'us', 4, type='prices')
result = {'data': x, 'shift': x.attrs['shift']})",
    r"(x = PL.series_shift_return(prs, "us", 4; type = "prices")
result = SL.RList("data" => x, "shift" => SL.attrs(x)["shift"]))", inp = ein("planning/ser_prices_unsorted", c("prs"))),
  ser_nodate = teil(
    r"(x <- series_shift_return(d[, c('us', 'eu')], 'eu', 2); list(data = x, shift = attr(x, 'shift')))",
    r"(x = PL.series_shift_return(d[['us', 'eu']], 'eu', 2)
result = {'data': x, 'shift': x.attrs['shift']})",
    r"(x = PL.series_shift_return(SL.RFrame("us" => d.us, "eu" => d.eu), "eu", 2)
result = SL.RList("data" => x, "shift" => SL.attrs(x)["shift"]))", inp = ein("planning/ser_nodate", c("d")))))
SZ("gepoolter_bootstrap", "bootstrap_pooled Standard, unbenannte Gewichte, Ziel (unbenannt und benannt)", vor = VOR, teile = list(
  pb_default = teil(
    r"(bootstrap_pooled(ds, 'aktien', n = 20, seed = 2))",
    r"(result = PL.bootstrap_pooled(ds, 'aktien', n=20, seed=2))",
    r"(result = PL.bootstrap_pooled(ds, "aktien"; n = 20, seed = 2))", inp = ein("planning/pb_default", c("ds"))),
  pb_unnamed_w = teil(
    r"(bootstrap_pooled(ds, c('aktien', 'anleihen'), weights = c(3, 1), n = 10, years = 12, L = 2.5, country_weights = c(1, 2, 1), seed = 3))",
    r"(result = PL.bootstrap_pooled(ds, ['aktien', 'anleihen'], weights=[3, 1], n=10, years=12, L=2.5, country_weights=[1, 2, 1], seed=3))",
    r"(result = PL.bootstrap_pooled(ds, ["aktien", "anleihen"]; weights = [3, 1], n = 10, years = 12, L = 2.5, country_weights = [1, 2, 1], seed = 3))", inp = ein("planning/pb_unnamed_w", c("ds"))),
  pb_target = teil(
    r"(bootstrap_pooled(ds, c('aktien', 'anleihen'), weights = c(anleihen = 0.5, aktien = 0.5), n = 15, years = 20, L = 4, target = 4, inflation = 'cpi', seed = 4))",
    r"(result = PL.bootstrap_pooled(ds, ['aktien', 'anleihen'], weights=pd.Series({'anleihen': 0.5, 'aktien': 0.5}), n=15, years=20, L=4, target=4, inflation='cpi', seed=4))",
    r"(result = PL.bootstrap_pooled(ds, ["aktien", "anleihen"]; weights = SL.named("anleihen" => 0.5, "aktien" => 0.5), n = 15, years = 20, L = 4, target = 4, inflation = "cpi", seed = 4))", inp = ein("planning/pb_target", c("ds"))),
  pb_target_named = teil(
    r"(bootstrap_pooled(ds, c('aktien', 'anleihen'), n = 15, years = 10, L = 3, target = c(aktien = 5), seed = 5))",
    r"(result = PL.bootstrap_pooled(ds, ['aktien', 'anleihen'], n=15, years=10, L=3, target=pd.Series({'aktien': 5}), seed=5))",
    r"(result = PL.bootstrap_pooled(ds, ["aktien", "anleihen"]; n = 15, years = 10, L = 3, target = SL.named("aktien" => 5), seed = 5))", inp = ein("planning/pb_target_named", c("ds")))))
SZ("portfoliorenditen", "portfolio_returns je Quartal und monatlich mit Gold", vor = VOR, teile = list(
  pr_quarter = teil(
    r"(portfolio_returns(pd0, cand, 'quarter'))",
    r"(cand = {k: pd.Series(v) for k, v in cand.items()}
result = PL.portfolio_returns(pd0, cand, frequency='quarter'))",
    r"(result = PL.portfolio_returns(pd0, cand; frequency = "quarter"))", inp = ein("planning/pr_quarter", c("pd0", "cand"))),
  pr_month_gold = teil(
    r"(portfolio_returns(pd0, list(c(gold = 1, aktien = 1), c(anleihen = 2)), frequency = 'month'))",
    r"(result = PL.portfolio_returns(pd0, [pd.Series({'gold': 1, 'aktien': 1}), pd.Series({'anleihen': 2})], frequency='month'))",
    r"(result = PL.portfolio_returns(pd0, Any[SL.named("gold" => 1.0, "aktien" => 1.0), SL.named("anleihen" => 2.0)]; frequency = "month"))", inp = ein("planning/pr_month_gold", c("pd0"))),
  pr_episoden = teil(
    r"(portfolio_returns(regime_subset(pm, 'k == 1'), list(c(A = 1)), frequency = 'month'))",
    r"(from simlev import _reg_dependence as D
result = PL.portfolio_returns(D.regime_subset(pm, 'k == 1'), [pd.Series({'A': 1})], frequency='month'))",
    r"(result = PL.portfolio_returns(SL.Dependence.regime_subset(pm, "k == 1"), Any[SL.named("A" => 1.0)]; frequency = "month"))", inp = ein("planning/pr_episoden", c("pm")))))
SZ("zielplanung", "planning_goal mit Beispiel (Grafikdaten), Matrix ohne Namen und Tabelle", vor = VOR, teile = list(
  go_ex = teil(
    r"(planning_goal(R, start_value = 100000, goal = 150000, horizon = 6, contributions = 2000, n_grid = 41, n_sim = 400, seed = 1))",
    r"(result = PL.planning_goal(R, start_value=100000, goal=150000, horizon=6, contributions=2000, n_grid=41, n_sim=400, seed=1))",
    r"(result = PL.planning_goal(R, 100000, 150000, 6; contributions = 2000, n_grid = 41, n_sim = 400, seed = 1))", druck = TRUE, inp = ein("planning/go_ex", c("R"))),
  go_noname = teil(
    r"(planning_goal(unname(R[1:50, 2:3]), 100, 130, 3, n_grid = 15, n_sim = 100, seed = 4))",
    r"(result = PL.planning_goal(R.to_numpy()[:50, 1:3], 100, 130, 3, n_grid=15, n_sim=100, seed=4))",
    r"(result = PL.planning_goal(R.data[1:50, 2:3], 100, 130, 3; n_grid = 15, n_sim = 100, seed = 4))", druck = TRUE, inp = ein("planning/go_noname", c("R"))),
  go_df = teil(
    r"(planning_goal(as.data.frame(R[1:30, ]), 100, 110, 1, n_grid = 8, n_sim = 60, seed = 6))",
    r"(result = PL.planning_goal(R.iloc[:30], 100, 110, 1, n_grid=8, n_sim=60, seed=6))",
    r"(result = PL.planning_goal(SL.RFrame(R.colnames, [R.data[1:30, j] for j in 1:3]), 100, 110, 1; n_grid = 8, n_sim = 60, seed = 6))", druck = TRUE, inp = ein("planning/go_df", c("R")))))
ref_done()

ref_init("planning", gruppe = "fehler")
TB("series_shift_return", "Meldungen und Warnungen von series_shift_return je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("ser_err_df",
    r"(series_shift_return(as.matrix(d[, 2:3]), 'us', 4))",
    r"(result = PL.series_shift_return(d[['us', 'eu']].to_numpy(), 'us', 4))",
    r"(result = PL.series_shift_return(hcat(d.us, d.eu), "us", 4))", inp = ein("planning/ser_err_df", c("d"))),
  zeile("ser_err_col",
    r"(series_shift_return(d, c('us', 'jp', 'cn'), 4))",
    r"(result = PL.series_shift_return(d, ['us', 'jp', 'cn'], 4))",
    r"(result = PL.series_shift_return(d, ["us", "jp", "cn"], 4))", inp = ein("planning/ser_err_col", c("d"))),
  zeile("ser_err_target",
    r"(series_shift_return(d, 'us', '4'))",
    r"(result = PL.series_shift_return(d, 'us', '4'))",
    r"(result = PL.series_shift_return(d, "us", "4"))", inp = ein("planning/ser_err_target", c("d"))),
  zeile("ser_err_named",
    r"(series_shift_return(data.frame(us = rep(1.001, 10), eu = 1.001), c('us', 'eu'), c(us = 4)))",
    r"(result = PL.series_shift_return(pd.DataFrame({'us': np.repeat(1.001, 10), 'eu': 1.001}), ['us', 'eu'], pd.Series({'us': 4})))",
    r"(result = PL.series_shift_return(SL.RFrame("us" => fill(1.001, 10), "eu" => fill(1.001, 10)), ["us", "eu"], SL.named("us" => 4)))", inp = ein("planning/ser_err_named", c())),
  zeile("ser_err_dup",
    r"(series_shift_return(rbind(pr[1:10, ], pr[5, ]), 'us', 4, type = 'prices'))",
    r"(result = PL.series_shift_return(pd.concat([pr.iloc[:10], pr.iloc[[4]]]), 'us', 4, type='prices'))",
    r"(result = PL.series_shift_return(SL.rows(pr, [1:10; 5]), "us", 4; type = "prices"))", inp = ein("planning/ser_err_dup", c("pr")))))
TB("bootstrap_pooled", "Meldungen und Warnungen von bootstrap_pooled je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("pb_err_names",
    r"(bootstrap_pooled(unname(ds), 'aktien', n = 5))",
    r"(result = PL.bootstrap_pooled(list(ds.values()), 'aktien', n=5))",
    r"(result = PL.bootstrap_pooled(collect(values(ds)), "aktien"; n = 5))", inp = ein("planning/pb_err_names", c("ds"))),
  zeile("pb_err_w_neg",
    r"(bootstrap_pooled(ds, c('aktien', 'anleihen'), weights = c(1, -1), n = 5))",
    r"(result = PL.bootstrap_pooled(ds, ['aktien', 'anleihen'], weights=[1, -1], n=5))",
    r"(result = PL.bootstrap_pooled(ds, ["aktien", "anleihen"]; weights = [1, -1], n = 5))", inp = ein("planning/pb_err_w_neg", c("ds"))),
  zeile("pb_err_w_names",
    r"(bootstrap_pooled(ds, c('aktien', 'anleihen'), weights = c(aktien = 0.6, bonds = 0.4), n = 5, L = 5, seed = 1))",
    r"(result = PL.bootstrap_pooled(ds, ['aktien', 'anleihen'], weights=pd.Series({'aktien': 0.6, 'bonds': 0.4}), n=5, L=5, seed=1))",
    r"(result = PL.bootstrap_pooled(ds, ["aktien", "anleihen"]; weights = SL.named("aktien" => 0.6, "bonds" => 0.4), n = 5, L = 5, seed = 1))", inp = ein("planning/pb_err_w_names", c("ds"))),
  zeile("pb_err_few",
    r"(bootstrap_pooled(list(a = ds$de[1:2, ], b = ds$us), 'aktien', n = 5))",
    r"(result = PL.bootstrap_pooled({'a': ds['de'].iloc[:2], 'b': ds['us']}, 'aktien', n=5))",
    r"(result = PL.bootstrap_pooled(SL.RList("a" => SL.rows(ds.de, 1:2), "b" => ds.us), "aktien"; n = 5))", inp = ein("planning/pb_err_few", c("ds"))),
  zeile("pb_err_freq",
    r"(bootstrap_pooled(ds, 'aktien', frequency = 'week'))",
    r"(result = PL.bootstrap_pooled(ds, 'aktien', frequency='week'))",
    r"(result = PL.bootstrap_pooled(ds, "aktien"; frequency = "week"))", inp = ein("planning/pb_err_freq", c("ds")))))
TB("planning_goal", "Meldungen und Warnungen von planning_goal je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("go_warn",
    r"(planning_goal(S5, 100, 123.4, 4, n_grid = 301, n_sim = 3000, seed = 1))",
    r"(result = PL.planning_goal(S5, 100, 123.4, 4, n_grid=301, n_sim=3000, seed=1))",
    r"(result = PL.planning_goal(S5, 100, 123.4, 4; n_grid = 301, n_sim = 3000, seed = 1))", print = TRUE, inp = ein("planning/go_warn", c("S5"))),
  zeile("go_err_R",
    r"(planning_goal(-R, 1, 2, 3))",
    r"(result = PL.planning_goal(-R, 1, 2, 3))",
    r"(result = PL.planning_goal(-R.data, 1, 2, 3))", inp = ein("planning/go_err_R", c("R"))),
  zeile("go_err_start",
    r"(planning_goal(R, 0, 1e5, 10))",
    r"(result = PL.planning_goal(R, 0, 1e5, 10))",
    r"(result = PL.planning_goal(R, 0, 1e5, 10))", inp = ein("planning/go_err_start", c("R"))),
  zeile("go_err_goal",
    r"(planning_goal(R, 1e5, -1, 10))",
    r"(result = PL.planning_goal(R, 1e5, -1, 10))",
    r"(result = PL.planning_goal(R, 1e5, -1, 10))", inp = ein("planning/go_err_goal", c("R"))),
  zeile("go_err_h0",
    r"(planning_goal(R, 1e5, 1.5e5, 0))",
    r"(result = PL.planning_goal(R, 1e5, 1.5e5, 0))",
    r"(result = PL.planning_goal(R, 1e5, 1.5e5, 0))", inp = ein("planning/go_err_h0", c("R"))),
  zeile("go_err_grid",
    r"(planning_goal(R, 1e5, 1.5e5, 2, n_grid = 1))",
    r"(result = PL.planning_goal(R, 1e5, 1.5e5, 2, n_grid=1))",
    r"(result = PL.planning_goal(R, 1e5, 1.5e5, 2; n_grid = 1))", inp = ein("planning/go_err_grid", c("R"))),
  zeile("go_err_sim",
    r"(planning_goal(R, 1e5, 1.5e5, 2, n_sim = 0))",
    r"(result = PL.planning_goal(R, 1e5, 1.5e5, 2, n_sim=0))",
    r"(result = PL.planning_goal(R, 1e5, 1.5e5, 2; n_sim = 0))", inp = ein("planning/go_err_sim", c("R"))),
  zeile("go_err_cf0",
    r"(planning_goal(R, 1e5, 1.5e5, 2, contributions = numeric(0)))",
    r"(result = PL.planning_goal(R, 1e5, 1.5e5, 2, contributions=[]))",
    r"(result = PL.planning_goal(R, 1e5, 1.5e5, 2; contributions = Float64[]))", inp = ein("planning/go_err_cf0", c("R")))))
ref_done()

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Modul scenarios
# ════════════════════════════════════════════════════════════════════════════════════════════════════
P <- "from namensraum import namensraum\nSC = namensraum('_por_scenarios', '_abh_scenarios', '_sze_scenarios')\n"
J <- 'SC = SL.Scenarios\n'
EIN[["scenarios/view_err2"]] <- list()
EIN[["scenarios/view_err3"]] <- list()
EIN[["scenarios/view_err4"]] <- list()
EIN[["scenarios/view_err6"]] <- list()
# ── scenario_entropy_pooling ──────────────────────────────────────────────────────
set.seed(1); X <- data.frame(a = rnorm(400, 0.2, 2), b = rnorm(400, 0.05, 0.5)); X$b <- X$b + 0.1 * X$a
EI <- list(X = X)
# Kursdaten mit Zuständen
set.seed(2); n <- 383   # bis 1.4.1 n <- 3 * 365 (kürzer, Abdeckung gleich)
d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
e <- rnorm(n)
d$aktien <- 100 * cumprod(1 + 0.01 * e)
d$anleihen <- 100 * cumprod(1 + 0.004 * (0.3 * e + rnorm(n)))
d$gold <- 100 * cumprod(1 + 0.008 * rnorm(n))
d$inflation <- 2 + cumsum(rnorm(n, 0, 0.05))
d$aktien[c(30, 31)] <- NA
DI <- list(d = d)
# view_prob: Ausdrücke in R-Syntax (gemeinsamer Auswerter, Modul rexpr); freie Variablen global (R: parent.frame() von scenario_entropy_pooling)
EPV <- c("a < -2 | !b > 0", "abs(a) > 2 * sd(a)", "a > quantile(a, 0.9)", "if (lim > 1) b > 0.5 else FALSE", "(a %/% 1) %% 2 == 0",
         "ifelse(a > 0, \"1\", \"0\")", "a > 0 &\n b > 0")
epq <- function(x) paste0("'", gsub("\n", "\\n", x, fixed = TRUE), "'")
epj <- function(x) paste0('"', gsub("\n", "\\n", gsub('"', '\\"', x, fixed = TRUE), fixed = TRUE), '"')
EPO <- c("=", "<=", "=", "=", ">=", "=", "=")
EPP <- c(0.6, 0.1, 0.15, 0.2, 0.4, 0.5, 0.3)
for (k in seq_along(EPV)) EIN[[paste0("scenarios/", sprintf("ep_rx_%02d", k))]] <- EI
for (k in seq_along(EPE <- c("a < ", "zz > 0", "a[1] > 0", "a > \"x\""))) EIN[[paste0("scenarios/", sprintf("ep_rx_err%d", 
    k))]] <- EI
set.seed(7); XS <- data.frame(x = rnorm(150), y = rnorm(150)); XS$z <- XS$x + 1e-9 * rnorm(150)
EIN[["scenarios/cs_table_psd"]] <- list(XS = XS)
JST <- c("1" = "[[0, 0.1]]", "2" = "(zz = [0, 0.1],)", "3" = "(x = [0.2, 0.1],)", "4" = "(x = [0, 5],)", "5" = "(x = 0.1,)",
         "6" = "SL.RList()", "7" = "(x = [SL.NA, 0.1],)")
for (st in list(c("1", "list(c(0, 0.1))", "[[0, 0.1]]"), c("2", "list(zz = c(0, 0.1))", "{'zz': [0, 0.1]}"), c("3", "list(x = c(0.2, 0.1))", 
    "{'x': [0.2, 0.1]}"), c("4", "list(x = c(0, 5))", "{'x': [0, 5]}"), c("5", "list(x = 0.1)", "{'x': 0.1}"), c("6", "list()", 
    "{}"), c("7", "list(x = c(NA, 0.1))", "{'x': [simlev._r.fmt.NA_REAL, 0.1]}"))) EIN[[paste0("scenarios/", paste0("cs_err", 
    st[1]))]] <- list(XS = XS)
PE <- paste0(P, "ep = SC.scenario_entropy_pooling(X, ['a', 'b'], [])\n")
JE <- paste0(J, 'ep = SC.scenario_entropy_pooling(X, ["a", "b"], [])\n')
EIN[["scenarios/risk_err1"]] <- list()
# ── scenario_crisis ────────────────────────────────────────────────────────
set.seed(3); n <- 1095   # bis 1.4.1 n <- 6 * 365 (kürzer, Abdeckung gleich)
dc <- data.frame(date = seq.Date(as.Date("2006-06-01"), by = "day", length.out = n))
dc$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.012)); dc$anleihen <- 100 * cumprod(1 + rnorm(n, 1e-4, 0.003))
dc$aktien[c(500, 501)] <- NA
CI <- list(dc = dc)
kr <- data.frame(crisis = c("A", "B", "C", "D"), start = as.Date(c("2007-05-01", "2008-01-01", "2012-05-01", "2001-01-01")),
                 end = as.Date(c("2007-09-30", "2008-01-01", "2012-05-30", "2001-06-01")))
EIN[["scenarios/crisis_custom"]] <- list(dc = dc, kr = kr)
dlate <- dc[dc$date >= as.Date("2008-01-10"), ]
EIN[["scenarios/crisis_chr"]] <- list(dlate = dlate)
EIN[["scenarios/crisis_err1"]] <- list(dc = dc[1:5, ])
EIN[["scenarios/crisis_err2"]] <- list(dc = dc[1:5, ])
EIN[["scenarios/crisis_err4"]] <- list(dc = dc[1:5, ])
EIN[["scenarios/crisis_err5"]] <- list(dc = dc[1:5, ])
EIN[["scenarios/crisis_err6"]] <- list(dc = dc[1:50, ])
EIN[["scenarios/crisis_err7"]] <- list(dc = dc[1:5, ])

# Vorspann je Szenario bzw. Tabellenzeile (gemeinsame Objekte des Moduls)
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; SC = namensraum('_por_scenarios', '_abh_scenarios', '_sze_scenarios'))",
            jl = r"(SC = SL.Scenarios)")

ref_init("scenarios", gruppe = "gleichlauf")
SZ("entropy_pooling", "scenario_entropy_pooling mit Volatilitäts- und Mittelwert-Sicht, Prior, Matrix, Wahrscheinlichkeits-Sicht in R-Syntax; scenario_risk", vor = VOR, teile = list(
  ep_vol_mean = teil(
    r"(scenario_entropy_pooling(X, c('a', 'b'), list(view_vol('a', 1.5), view_mean('a', 0.5), view_mean('b', 0, '>=')), frequency = 'month'))",
    r"(result = SC.scenario_entropy_pooling(X, ['a', 'b'], [SC.view_vol('a', 1.5), SC.view_mean('a', 0.5), SC.view_mean('b', 0, op='>=')], frequency='month'))",
    r"(result = SC.scenario_entropy_pooling(X, ["a", "b"], [SC.view_vol("a", 1.5), SC.view_mean("a", 0.5), SC.view_mean("b", 0, ">=")]; frequency = "month"))", druck = TRUE, inp = ein("scenarios/ep_vol_mean", c("X"))),
  ep_prior = teil(
    r"(scenario_entropy_pooling(X, c('a', 'b'), list(view_mean('b', 0.1)), prior = seq_len(400)))",
    r"(result = SC.scenario_entropy_pooling(X, ['a', 'b'], [SC.view_mean('b', 0.1)], prior=np.arange(1, 401)))",
    r"(result = SC.scenario_entropy_pooling(X, ["a", "b"], [SC.view_mean("b", 0.1)]; prior = collect(1:400)))", druck = TRUE, inp = ein("scenarios/ep_prior", c("X"))),
  ep_matrix = teil(
    r"(scenario_entropy_pooling(unname(as.matrix(X)), c('V1', 'V2'), list(view_mean('V1', 0))))",
    r"(result = SC.scenario_entropy_pooling(X.to_numpy(), ['V1', 'V2'], [SC.view_mean('V1', 0)]))",
    r"(result = SC.scenario_entropy_pooling(Matrix(hcat(X["a"], X["b"])), ["V1", "V2"], [SC.view_mean("V1", 0)]))", druck = TRUE, inp = ein("scenarios/ep_matrix", c("X"))),
  ep_rx_06 = teil(
    r"-(lim <<- 1.5; scenario_entropy_pooling(X, c('a', 'b'), list(view_prob("ifelse(a > 0, \"1\", \"0\")", 0.5, '='))))-",
    r"(lim = 1.5
result = SC.scenario_entropy_pooling(X, ['a', 'b'], [SC.view_prob('ifelse(a > 0, "1", "0")', 0.5, op='=')]))",
    r"-(lim = 1.5; result = SC.scenario_entropy_pooling(X, ["a", "b"], [SC.view_prob("ifelse(a > 0, \"1\", \"0\")", 0.5, "=")]; env = @__MODULE__))-", druck = TRUE, inp = ein("scenarios/ep_rx_06", c("X"))),
  risk = teil(
    r"(ep <- scenario_entropy_pooling(X, c('a', 'b'), list(view_mean('a', -0.2))); cs <- scenario_copula(X, c('a', 'b'), n = 300, seed = 1)
  list(scenario_risk(ep, c(a = 0.6, b = 0.4)), scenario_risk(ep, c(b = 1), alpha = 0.2), scenario_risk(cs, c(a = 0.5, b = 0.5), 0.01)))",
    r"(ep = SC.scenario_entropy_pooling(X, ['a', 'b'], [SC.view_mean('a', -0.2)]); cs = SC.scenario_copula(X, ['a', 'b'], n=300, seed=1)
result = [SC.scenario_risk(ep, {'a': 0.6, 'b': 0.4}), SC.scenario_risk(ep, pd.Series({'b': 1.0}), alpha=0.2), SC.scenario_risk(cs, {'a': 0.5, 'b': 0.5}, alpha=0.01)])",
    r"(ep = SC.scenario_entropy_pooling(X, ["a", "b"], [SC.view_mean("a", -0.2)]); cs = SC.scenario_copula(X, ["a", "b"]; n = 300, seed = 1)
result = [SC.scenario_risk(ep, SL.named("a" => 0.6, "b" => 0.4)), SC.scenario_risk(ep, SL.named("b" => 1.0); alpha = 0.2), SC.scenario_risk(cs, (a = 0.5, b = 0.5); alpha = 0.01)])", inp = ein("scenarios/risk", c("X")))))
SZ("copula_szenarien", "scenario_copula gaussian mit Stress, Stress auf zwei Reihen, Tabelle mit nicht positiv definiter Korrelation", vor = VOR, teile = list(
  cs_stress1g = teil(
    r"(scenario_copula(d, c('aktien', 'anleihen'), n = 200, family = 'gaussian', stress = list(anleihen = c(0.9, 1)), seed = 4))",
    r"(result = SC.scenario_copula(d, ['aktien', 'anleihen'], n=200, family='gaussian', stress={'anleihen': [0.9, 1]}, seed=4))",
    r"(result = SC.scenario_copula(d, ["aktien", "anleihen"]; n = 200, family = "gaussian", stress = (anleihen = [0.9, 1],), seed = 4))", druck = TRUE, inp = ein("scenarios/cs_stress1g", c("d"))),
  cs_stress2 = teil(
    r"(scenario_copula(d, c('aktien', 'anleihen', 'gold'), n = 100, stress = list(gold = c(0, 0.3), aktien = c(0, 0.3)), seed = 5))",
    r"(result = SC.scenario_copula(d, ['aktien', 'anleihen', 'gold'], n=100, stress={'gold': [0, 0.3], 'aktien': [0, 0.3]}, seed=5))",
    r"(result = SC.scenario_copula(d, ["aktien", "anleihen", "gold"]; n = 100, stress = (gold = [0, 0.3], aktien = [0, 0.3]), seed = 5))", druck = TRUE, inp = ein("scenarios/cs_stress2", c("d"))),
  cs_table_psd = teil(
    r"(scenario_copula(XS, c('x', 'y', 'z'), n = 200, seed = 8))",
    r"(result = SC.scenario_copula(XS, ['x', 'y', 'z'], n=200, seed=8))",
    r"(result = SC.scenario_copula(XS, ["x", "y", "z"]; n = 200, seed = 8))", druck = TRUE, inp = ein("scenarios/cs_table_psd", c("XS")))))
SZ("krisen", "scenario_crisis mit eigener Krisentabelle (Umschichten) und Datum als Text", vor = VOR, teile = list(
  crisis_custom = teil(
    r"(list(scenario_crisis(dc, c(aktien = 3, anleihen = 1), kr, rebalance = TRUE), scenario_crisis(dc, c(anleihen = 1), kr)))",
    r"(result = [SC.scenario_crisis(dc, {'aktien': 3, 'anleihen': 1}, crises=kr, rebalance=True), SC.scenario_crisis(dc, {'anleihen': 1}, crises=kr)])",
    r"(result = [SC.scenario_crisis(dc, (aktien = 3, anleihen = 1), kr; rebalance = true), SC.scenario_crisis(dc, (anleihen = 1,), kr)])", inp = ein("scenarios/crisis_custom", c("dc", "kr"))),
  crisis_chr = teil(
    r"(kc <- data.frame(crisis = 'X', start = '2009-01-05', end = '2010-02-01'); scenario_crisis(dlate[c(2, 1, 3:nrow(dlate)), ], c(aktien = 0.5, anleihen = 0.5), kc))",
    r"(kc = pd.DataFrame({'crisis': ['X'], 'start': ['2009-01-05'], 'end': ['2010-02-01']}); result = SC.scenario_crisis(dlate.iloc[[1, 0] + list(range(2, len(dlate)))], {'aktien': 0.5, 'anleihen': 0.5}, crises=kc))",
    r"(kc = SL.RFrame("crisis" => ["X"], "start" => ["2009-01-05"], "end" => ["2010-02-01"]); result = SC.scenario_crisis(SL.rows(dlate, vcat([2, 1], 3:SL.nrow(dlate))), (aktien = 0.5, anleihen = 0.5), kc))", inp = ein("scenarios/crisis_chr", c("dlate")))))
# NaN und später NA im Fenster der Krise A (seit 1.6.3 rechnet Julia cummax wie R und Python; ohne Zufall aus dc)
dcl <- dc; dcl$anleihen[400] <- NaN; dcl$aktien[c(420, 421)] <- NA
SZ("krisen_mit_luecken", "scenario_crisis mit NaN und später NA in den Kursen innerhalb einer Krise (LOCF), mit und ohne Umschichten", vor = VOR, teile = list(
  crisis_gap = teil(
    r"(list(scenario_crisis(dcl, c(aktien = 0.5, anleihen = 0.5), kr), scenario_crisis(dcl, c(aktien = 0.5, anleihen = 0.5), kr, rebalance = TRUE)))",
    r"(result = [SC.scenario_crisis(dcl, {'aktien': 0.5, 'anleihen': 0.5}, crises=kr), SC.scenario_crisis(dcl, {'aktien': 0.5, 'anleihen': 0.5}, crises=kr, rebalance=True)])",
    r"(result = [SC.scenario_crisis(dcl, (aktien = 0.5, anleihen = 0.5), kr), SC.scenario_crisis(dcl, (aktien = 0.5, anleihen = 0.5), kr; rebalance = true)])", inp = list(dcl = dcl, kr = kr))))
ref_done()

ref_init("scenarios", gruppe = "fehler")
TB("view_prob", "Meldungen und Warnungen von view_prob je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("view_err2",
    r"(view_prob('a > 1', 1.5))",
    r"(result = SC.view_prob('a > 1', 1.5))",
    r"(result = SC.view_prob("a > 1", 1.5))", inp = ein("scenarios/view_err2", c()))))
TB("view_vol", "Meldungen und Warnungen von view_vol je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("view_err3",
    r"(view_vol('a', -1))",
    r"(result = SC.view_vol('a', -1))",
    r"(result = SC.view_vol("a", -1))", inp = ein("scenarios/view_err3", c()))))
TB("view_mean", "Meldungen und Warnungen von view_mean je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("view_err4",
    r"(view_mean('a', c(1, 2)))",
    r"(result = SC.view_mean('a', [1, 2]))",
    r"(result = SC.view_mean("a", [1, 2]))", inp = ein("scenarios/view_err4", c())),
  zeile("view_err6",
    r"(view_mean('a', 1, '=='))",
    r"(result = SC.view_mean('a', 1, op='=='))",
    r"(result = SC.view_mean("a", 1, "=="))", inp = ein("scenarios/view_err6", c()))))
TB("scenario_entropy_pooling", "Meldungen und Warnungen von scenario_entropy_pooling je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("ep_err_prior3",
    r"(scenario_entropy_pooling(X, 'a', list(), prior = rep(0, 400)))",
    r"(result = SC.scenario_entropy_pooling(X, 'a', [], prior=np.zeros(400)))",
    r"(result = SC.scenario_entropy_pooling(X, "a", []; prior = zeros(400)))", inp = ein("scenarios/ep_err_prior3", c("X"))),
  zeile("ep_err_view3",
    r"(scenario_entropy_pooling(X, 'a', list(view_vol('zz', 1))))",
    r"(result = SC.scenario_entropy_pooling(X, 'a', [SC.view_vol('zz', 1)]))",
    r"(result = SC.scenario_entropy_pooling(X, "a", [SC.view_vol("zz", 1)]))", inp = ein("scenarios/ep_err_view3", c("X"))),
  zeile("ep_err_view4",
    r"(scenario_entropy_pooling(X, 'a', list(list(type = 'skew', var = 'a', value = 1, op = '='))))",
    r"(result = SC.scenario_entropy_pooling(X, 'a', [{'type': 'skew', 'var': 'a', 'value': 1, 'op': '='}]))",
    r"(result = SC.scenario_entropy_pooling(X, "a", [SL.RList("type" => "skew", "var" => "a", "value" => 1, "op" => "=")]))", inp = ein("scenarios/ep_err_view4", c("X"))),
  zeile("ep_rx_err4",
    r"(scenario_entropy_pooling(X, 'a', list(view_prob("a > \"x\"", 0.5))))",
    r"(result = SC.scenario_entropy_pooling(X, 'a', [SC.view_prob('a > "x"', 0.5)]))",
    r"(result = SC.scenario_entropy_pooling(X, "a", [SC.view_prob("a > \"x\"", 0.5)]))", print = TRUE, inp = ein("scenarios/ep_rx_err4", c("X"))),
  zeile("risk_err2",
    r"(ep <- scenario_entropy_pooling(X, c('a', 'b'), list()); scenario_risk(ep, c(a = 1), alpha = 1))",
    r"(ep = SC.scenario_entropy_pooling(X, ['a', 'b'], [])
result = SC.scenario_risk(ep, {'a': 1}, alpha=1))",
    r"(ep = SC.scenario_entropy_pooling(X, ["a", "b"], [])
result = SC.scenario_risk(ep, (a = 1,); alpha = 1))", inp = ein("scenarios/risk_err2", c("X"))),
  zeile("risk_err3",
    r"(ep <- scenario_entropy_pooling(X, c('a', 'b'), list()); scenario_risk(ep, c(1, 2)))",
    r"(ep = SC.scenario_entropy_pooling(X, ['a', 'b'], [])
result = SC.scenario_risk(ep, [1, 2]))",
    r"(ep = SC.scenario_entropy_pooling(X, ["a", "b"], [])
result = SC.scenario_risk(ep, [1, 2]))", inp = ein("scenarios/risk_err3", c("X"))),
  zeile("risk_err4",
    r"(ep <- scenario_entropy_pooling(X, c('a', 'b'), list()); scenario_risk(ep, c(a = 1, q = 2)))",
    r"(ep = SC.scenario_entropy_pooling(X, ['a', 'b'], [])
result = SC.scenario_risk(ep, {'a': 1, 'q': 2}))",
    r"(ep = SC.scenario_entropy_pooling(X, ["a", "b"], [])
result = SC.scenario_risk(ep, (a = 1, q = 2)))", inp = ein("scenarios/risk_err4", c("X")))))
TB("scenario_copula", "Meldungen und Warnungen von scenario_copula je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("cs_err1",
    r"(scenario_copula(XS, c('x', 'y'), n = 10, family = 'gaussian', stress = list(c(0, 0.1))))",
    r"(result = SC.scenario_copula(XS, ['x', 'y'], n=10, family='gaussian', stress=[[0, 0.1]]))",
    r"(result = SC.scenario_copula(XS, ["x", "y"]; n = 10, family = "gaussian", stress = [[0, 0.1]]))", inp = ein("scenarios/cs_err1", c("XS"))),
  zeile("cs_err2",
    r"(scenario_copula(XS, c('x', 'y'), n = 10, family = 'gaussian', stress = list(zz = c(0, 0.1))))",
    r"(result = SC.scenario_copula(XS, ['x', 'y'], n=10, family='gaussian', stress={'zz': [0, 0.1]}))",
    r"(result = SC.scenario_copula(XS, ["x", "y"]; n = 10, family = "gaussian", stress = (zz = [0, 0.1],)))", inp = ein("scenarios/cs_err2", c("XS"))),
  zeile("cs_err5",
    r"(scenario_copula(XS, c('x', 'y'), n = 10, family = 'gaussian', stress = list(x = 0.1)))",
    r"(result = SC.scenario_copula(XS, ['x', 'y'], n=10, family='gaussian', stress={'x': 0.1}))",
    r"(result = SC.scenario_copula(XS, ["x", "y"]; n = 10, family = "gaussian", stress = (x = 0.1,)))", inp = ein("scenarios/cs_err5", c("XS")))))
TB("scenario_risk", "Meldungen und Warnungen von scenario_risk je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("risk_err1",
    r"(scenario_risk(list(), c(a = 1)))",
    r"(result = SC.scenario_risk({}, {'a': 1}))",
    r"(result = SC.scenario_risk(SL.RList(), (a = 1,)))", inp = ein("scenarios/risk_err1", c()))))
TB("scenario_crisis", "Meldungen und Warnungen von scenario_crisis je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("crisis_err1",
    r"(scenario_crisis(as.matrix(dc[, -1]), c(aktien = 1)))",
    r"(result = SC.scenario_crisis(dc.iloc[:, 1:].to_numpy(), {'aktien': 1}))",
    r"(result = SC.scenario_crisis(hcat(dc["aktien"], dc["anleihen"]), (aktien = 1,)))", inp = ein("scenarios/crisis_err1", c("dc"))),
  zeile("crisis_err2",
    r"(scenario_crisis(dc, c(aktien = 1), data.frame(a = 1)))",
    r"(result = SC.scenario_crisis(dc, {'aktien': 1}, crises=pd.DataFrame({'a': [1]})))",
    r"(result = SC.scenario_crisis(dc, (aktien = 1,), SL.RFrame("a" => [1])))", inp = ein("scenarios/crisis_err2", c("dc"))),
  zeile("crisis_err4",
    r"(scenario_crisis(dc, c(aktien = 1, zz = 1)))",
    r"(result = SC.scenario_crisis(dc, {'aktien': 1, 'zz': 1}))",
    r"(result = SC.scenario_crisis(dc, (aktien = 1, zz = 1)))", inp = ein("scenarios/crisis_err4", c("dc"))),
  zeile("crisis_err5",
    r"(scenario_crisis(dc, c(aktien = 1, anleihen = -1.5)))",
    r"(result = SC.scenario_crisis(dc, {'aktien': 1, 'anleihen': -1.5}))",
    r"(result = SC.scenario_crisis(dc, (aktien = 1, anleihen = -1.5)))", inp = ein("scenarios/crisis_err5", c("dc"))),
  zeile("crisis_err6",
    r"(scenario_crisis(dc, c(aktien = 1)))",
    r"(result = SC.scenario_crisis(dc, {'aktien': 1}))",
    r"(result = SC.scenario_crisis(dc, (aktien = 1,)))", inp = ein("scenarios/crisis_err6", c("dc"))),
  zeile("crisis_err7",
    r"(scenario_crisis(dc, c(0.5, 0.5)))",
    r"(result = SC.scenario_crisis(dc, [0.5, 0.5]))",
    r"(result = SC.scenario_crisis(dc, [0.5, 0.5]))", inp = ein("scenarios/crisis_err7", c("dc")))))
ref_done()

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Modul tactical
# ════════════════════════════════════════════════════════════════════════════════════════════════════
P <- "from namensraum import namensraum\nT = namensraum('_ind_tactical', '_tak_tactical', '_pz_tak', '_por_tactical', '_pz_por')\nimport numpy as np, pandas as pd, math\n"
J <- "T = SL.Tactical\n"   # Kopf des Julia-Codes (jl)
make_mkt <- function(n = 1022, seed = 1) {   # bis 1.4.1 n = 365 * 4 (kürzer, Abdeckung gleich)
  set.seed(seed)
  d <- data.frame(date = seq.Date(as.Date("2012-01-01"), by = "day", length.out = n))
  d$A <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.012)); d$B <- 100 * cumprod(1 + rnorm(n, 2e-4, 0.009))
  d$C <- 100 * cumprod(1 + rnorm(n, 1e-4, 0.004)); d$CASH <- 100 * cumprod(rep(1 + 0.02 / 365, n))
  d
}
d <- make_mkt()
d$infl <- round(2 + cumsum(rnorm(nrow(d), 0, 0.05)), 2)
dna <- d; dna$A[c(1:3, 400:410)] <- NA; dna$B[700] <- NA
set.seed(5)
buy <- runif(nrow(d)) < 0.02; sell <- runif(nrow(d)) < 0.02
I <- list(d = d, buy = buy, sell = sell)
EIN[["tactical/ss_none"]] <- I
dme <- data.frame(date = seq.Date(as.Date("2019-01-01"), as.Date("2021-12-31"), by = "day"))
dme$A <- as.numeric(dme$date - dme$date[1]) + 100
wd <- d[!format(d$date, "%u") %in% c("6", "7"), c("date", "A", "B")]
EIN[["tactical/ms_posixct"]] <- I
EIN[["tactical/ms_err_miss"]] <- I
# ── tactical_rules: Bedingungen als Text in R-Syntax (gemeinsamer Auswerter, Modul rexpr) ──
qpy <- function(x) paste0('"', gsub('"', '\\"', gsub("\n", "\\n", gsub("\\", "\\\\", x, fixed = TRUE), fixed = TRUE), fixed = TRUE), '"')
qjl <- function(x) paste0('"', gsub("$", "\\$", gsub('"', '\\"', gsub("\n", "\\n", gsub("\\", "\\\\", x, fixed = TRUE), fixed = TRUE), fixed = TRUE), fixed = TRUE), '"')
TRX <- c("!A > B", "A > B & !infl > 2.2", "infl %in% c(2, 2.05, 2.1)", "A > mean(A)", "A > quantile(A, 0.8)",
         "date >= as.Date('2013-06-01') & date < as.Date('2014-01-01')", "(A %/% 5) %% 2 == 0", "A > 105 & NA",
         "A > max(A) - 10 | B < min(B) + 2", "infl > c(2, 2.2)", "cumsum(A > 110) > 0", "abs(A - B) < 5",
         "sqrt(A) > 10.2", "log(A / B) > 0.05", "is.na(infl) | infl > 2.3", "\"TRUE\"", "ifelse(A > B, 1, 0)",
         "as.character(A > B)", "A > B\n& infl > 2", "A > ", "A >> B", "Z > 1", "A > B && infl > 2",
         "TRUE + (A > 100) == 2L", "A[-1] > A[-length(A)]", "{a <- A / B; a > 1.05}", "A > B # Kommentar",
         "date > \"2014-03-01\"", "infl == 2 | infl == 2.25", "!(A > B | B > C)")
for (k in seq_along(TRX)) EIN[[paste0("tactical/", sprintf("tr_rx_%02d", k))]] <- I
EIN[["tactical/rot_breadth"]] <- I
EIN[["tactical/rot_invvol"]] <- I
EIN[["tactical/rot_err_safe"]] <- I
EIN[["tactical/rot_err_top"]] <- I
EIN[["tactical/rot_err_breadth"]] <- I
EIN[["tactical/rot_err_short"]] <- I
EIN[["tactical/tv_safe_in_w"]] <- I
EIN[["tactical/tv_warn"]] <- I
EIN[["tactical/tv_err_kredit"]] <- I
EIN[["tactical/tv_err_miss"]] <- I
EIN[["tactical/tv_err_safe"]] <- I
EIN[["tactical/tv_err_unnamed"]] <- I
EIN[["tactical/tv_err_mismatch"]] <- I
EIN[["tactical/tv_err_short"]] <- I
EIN[["tactical/cv_fixed"]] <- I
EIN[["tactical/cv_msg"]] <- I
EIN[["tactical/cv_target_warn"]] <- I
EIN[["tactical/cv_err_kredit"]] <- I
EIN[["tactical/cv_err_base"]] <- I
EIN[["tactical/cv_err_min"]] <- I
EIN[["tactical/cv_err_upper"]] <- I
EIN[["tactical/cv_err_lower"]] <- I
EIN[["tactical/cv_err_fixed"]] <- I
EIN[["tactical/cv_err_high"]] <- I
EIN[["tactical/cv_err_low"]] <- I
EIN[["tactical/cv_err_short"]] <- I
EIN[["tactical/gp_jump"]] <- I
EIN[["tactical/gp_err"]] <- I
EIN[["tactical/bl_basic"]] <- I
EIN[["tactical/bl_err_shares"]] <- I
EIN[["tactical/bl_err_empty"]] <- I
EIN[["tactical/bl_err_dates"]] <- I
EIN[["tactical/helpers"]] <- I
EIN[["tactical/helpers_err"]] <- I
EIN[["tactical/as_weights_err"]] <- I
# ── tactical_simulation ──────────────────────────────────────────────────────
ds <- make_mkt(365 * 3)[, c("date", "A", "C")]
set.seed(9); b2 <- runif(nrow(ds)) < 0.01; s2 <- runif(nrow(ds)) < 0.01
I3 <- list(ds = ds, b2 = b2, s2 = s2)
cal <- seq.Date(as.Date("2021-01-04"), as.Date("2021-03-31"), by = "day")
wkd <- cal[!format(cal, "%u") %in% c("6", "7")]
set.seed(11); al <- data.frame(date = cal, aktien = NA_real_, geld = 100)
al$aktien[match(wkd, cal)] <- 100 * cumprod(1 + rnorm(length(wkd), 0, 0.01))
fl <- cbind(aktien = is.na(al$aktien), geld = !cal %in% wkd)
al$aktien <- SimLev:::.fill_na(al$aktien, "locf")
I4 <- list(al = al, fl = fl)

# Vorspann je Szenario bzw. Tabellenzeile (gemeinsame Objekte des Moduls)
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; T = namensraum('_ind_tactical', '_tak_tactical', '_pz_tak', '_por_tactical', '_pz_por')
import numpy as np, pandas as pd, math)",
            jl = r"(T = SL.Tactical)")

ref_init("tactical", gruppe = "gleichlauf")
SZ("signale_und_regeln", "signal_state ohne Signal, POSIXct-Datum, tactical_rules mit R-Syntax und NA, Hilfen .period_last", vor = VOR, teile = list(
  ss_none = teil(
    r"(signal_state(list(buy = c(F, F, F), sell = c(F, F, F))))",
    r"(result = T.signal_state({'buy': [False] * 3, 'sell': [False] * 3}))",
    r"(result = T.signal_state(SL.RList("buy" => fill(false, 3), "sell" => fill(false, 3))))", inp = ein("tactical/ss_none", c("buy", "sell"))),
  ms_posixct = teil(
    r"(x2 <- data.frame(date = as.POSIXct(format(d$date[1:400]), tz = 'Europe/Berlin'), A = d$A[1:400]); momentum_score(x2, 'A', lookbacks = c(1, 2)))",
    r"(x2 = pd.DataFrame({'date': pd.to_datetime(d['date'][:400]).dt.tz_localize('Europe/Berlin'), 'A': d['A'][:400]}); result = T.momentum_score(x2, 'A', lookbacks=[1, 2]))",
    r"(x2 = SL.RFrame("date" => DateTime.(d.date[1:400]), "A" => d.A[1:400]); result = T.momentum_score(x2, "A"; lookbacks = [1, 2]))", inp = ein("tactical/ms_posixct", c("d"))),
  tr_rx_08 = teil(
    r"(attr(tactical_rules(d, list(list(when = "A > 105 & NA", weights = c(A = 1)), list(when = 'B > 100', weights = c(B = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': "A > 105 & NA", 'weights': {'A': 1}}, {'when': 'B > 100', 'weights': {'B': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "A > 105 & NA", "weights" => SL.named("A" => 1)), SL.RList("when" => "B > 100", "weights" => SL.named("B" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  helpers = teil(
    r"(dd <- d$date[1:800]; list(SimLev:::.period_last(dd, 'day')[1:5], SimLev:::.period_last(dd, 'week'), SimLev:::.period_last(dd, 'month'),
                SimLev:::.period_last(dd, 'quarter'), SimLev:::.period_last(dd, 'year'),
                SimLev:::.hold_rows(10L, c(3L, 7L), matrix(1:6, 2, dimnames = list(NULL, c('x', 'y', 'z'))))))",
    r"(dd = d['date'].to_numpy()[:800]; result = [T._period_last(dd, 'day')[:5], T._period_last(dd, 'week'), T._period_last(dd, 'month'),
          T._period_last(dd, 'quarter'), T._period_last(dd, 'year'),
          T._hold_rows(10, [3, 7], pd.DataFrame([[1., 3, 5], [2, 4, 6]], columns=['x', 'y', 'z']))])",
    r"(dd = d.date[1:800]; result = [T._period_last(dd, "day")[1:5], T._period_last(dd, "week"), T._period_last(dd, "month"),
          T._period_last(dd, "quarter"), T._period_last(dd, "year"),
          T._hold_rows(10, [3, 7], SL.NamedMat([1.0 3 5; 2 4 6]; colnames = ["x", "y", "z"]))])", inp = ein("tactical/helpers", c("d")))))
SZ("rotation_und_volatilitaet", "tactical_rotation (Breite, inverse Volatilität), tactical_target_volatility mit sicherem Asset in den Gewichten, tactical_conditional_volatility fest und mit Hinweis", vor = VOR, teile = list(
  rot_breadth = teil(
    r"(tactical_rotation(d, c('A', 'B', 'C'), top = 2, safe = 'CASH', canary = c('A', 'B', 'C'), breadth = 2, type = '13612w', every = 'quarter'))",
    r"(result = T.tactical_rotation(d, ['A', 'B', 'C'], top=2, safe='CASH', canary=['A', 'B', 'C'], breadth=2, type='13612w', every='quarter'))",
    r"(result = T.tactical_rotation(d, ["A", "B", "C"]; top = 2, safe = "CASH", canary = ["A", "B", "C"], breadth = 2, type = "13612w", every = "quarter"))", druck = TRUE, inp = ein("tactical/rot_breadth", c("d"))),
  rot_invvol = teil(
    r"(tactical_rotation(d, c('A', 'B', 'C'), top = 2, safe = 'CASH', weighting = 'inverse_vol', lookbacks = c(1, 6)))",
    r"(result = T.tactical_rotation(d, ['A', 'B', 'C'], top=2, safe='CASH', weighting='inverse_vol', lookbacks=[1, 6]))",
    r"(result = T.tactical_rotation(d, ["A", "B", "C"]; top = 2, safe = "CASH", weighting = "inverse_vol", lookbacks = [1, 6]))", druck = TRUE, inp = ein("tactical/rot_invvol", c("d"))),
  rot_invvol_kal = teil(   # seit 1.6.6: Kalendertagsdaten aus series_align, Fenster in Handelstagen
    r"(dw <- d[as.integer(format(d$date, '%u')) <= 5L, ]; dk <- series_align(x = dw); w <- tactical_rotation(dk, c('A', 'B', 'C'), top = 2, safe = 'CASH', weighting = 'inverse_vol', lookbacks = 1)
   list(w = w, rows = attr(w, 'decision_rows'), n = nrow(dk)))",
    r"(import simlev
dw = d[pd.to_datetime(d['date']).dt.dayofweek.to_numpy() < 5].reset_index(drop=True); dk = simlev.series_align(x=dw); w = T.tactical_rotation(dk, ['A', 'B', 'C'], top=2, safe='CASH', weighting='inverse_vol', lookbacks=1)
result = {'w': w, 'rows': w.attrs['decision_rows'], 'n': len(dk)})",
    r"(dw = SL.rows(d, Dates.dayofweek.(d.date) .<= 5); dk = SL.series_align(; x = dw); w = T.tactical_rotation(dk, ["A", "B", "C"]; top = 2, safe = "CASH", weighting = "inverse_vol", lookbacks = 1)
result = SL.RList("w" => w, "rows" => SL.attrs(w)["decision_rows"], "n" => SL.nrow(dk)))", inp = ein("tactical/rot_invvol_kal", c("d"))),
  tv_safe_in_w = teil(
    r"(tactical_target_volatility(d, c(A = 0.6, CASH = 0.4), safe = 'CASH', target = 20))",
    r"(result = T.tactical_target_volatility(d, pd.Series({'A': 0.6, 'CASH': 0.4}), safe='CASH', target=20))",
    r"(result = T.tactical_target_volatility(d, SL.named("A" => 0.6, "CASH" => 0.4), "CASH"; target = 20))", druck = TRUE, inp = ein("tactical/tv_safe_in_w", c("d"))),
  cv_fixed = teil(
    r"(tactical_conditional_volatility(d, c(A = 1), safe = 'CASH', base = 0.7, min_history = 1, scaling = 'fixed', high_exposure = 0.3, low_exposure = 0.9))",
    r"(result = T.tactical_conditional_volatility(d, {'A': 1}, safe='CASH', base=0.7, min_history=1, scaling='fixed', high_exposure=0.3, low_exposure=0.9))",
    r"(result = T.tactical_conditional_volatility(d, SL.named("A" => 1), "CASH"; base = 0.7, min_history = 1, scaling = "fixed", high_exposure = 0.3, low_exposure = 0.9))", druck = TRUE, inp = ein("tactical/cv_fixed", c("d"))),
  cv_msg = teil(
    r"(tactical_conditional_volatility(d, c(A = 1), safe = 'CASH', min_history = 1))",
    r"(result = T.tactical_conditional_volatility(d, {'A': 1}, safe='CASH', min_history=1))",
    r"(result = T.tactical_conditional_volatility(d, SL.named("A" => 1), "CASH"; min_history = 1))", druck = TRUE, inp = ein("tactical/cv_msg", c("d")))))
SZ("gleitpfad_und_simulation", "tactical_glidepath mit Sprung, Gleitpfad mit Rotation (Grafikdaten), Kette Gleitpfad und Regeln -> tactical_blend -> tactical_simulation mit Toleranz, Verzögerung und Sparplan, Simulation mit gefüllten Tagen", vor = VOR, teile = list(
  gp_jump = teil(
    r"(tactical_glidepath(d, from = c(A = 0.9, C = 0.1), to = c(A = 0.4, C = 0.6), start = '2013-06-15', end = '2013-06-15'))",
    r"(result = T.tactical_glidepath(d, from_={'A': 0.9, 'C': 0.1}, to={'A': 0.4, 'C': 0.6}, start='2013-06-15', end='2013-06-15'))",
    r"(result = T.tactical_glidepath(d, SL.named("A" => 0.9, "C" => 0.1), SL.named("A" => 0.4, "C" => 0.6); start = "2013-06-15", end_ = "2013-06-15"))", druck = TRUE, inp = ein("tactical/gp_jump", c("d"))),
  bl_basic = teil(
    r"(gp <- tactical_glidepath(d, from = c(A = 0.9, C = 0.1), to = c(A = 0.3, C = 0.7)); ro <- tactical_rotation(d, c('A', 'B'), top = 1, safe = c('C', 'CASH'))
   tactical_blend(x = gp, y = ro, shares = c(0.5, 0.5)))",
    r"(gp = T.tactical_glidepath(d, from_={'A': 0.9, 'C': 0.1}, to={'A': 0.3, 'C': 0.7}); ro = T.tactical_rotation(d, ['A', 'B'], top=1, safe=['C', 'CASH'])
result = T.tactical_blend(gp, ro, shares=[0.5, 0.5]))",
    r"(gp = T.tactical_glidepath(d, SL.named("A" => 0.9, "C" => 0.1), SL.named("A" => 0.3, "C" => 0.7)); ro = T.tactical_rotation(d, ["A", "B"]; top = 1, safe = ["C", "CASH"])
result = T.tactical_blend(gp, ro; shares = [0.5, 0.5]))", druck = TRUE, inp = ein("tactical/bl_basic", c("d"))),
  ts_tol_dca = teil(
    r"(ws <- tactical_blend(x = tactical_glidepath(ds, from = c(A = 0.8, C = 0.2), to = c(A = 0.4, C = 0.6), every = 'quarter'), y = tactical_rules(ds, list(list(when = list(buy = b2, sell = s2), weights = c(A = 1))), default = c(A = 0.3, C = 0.7)), shares = c(0.5, 0.5))
   res <- tactical_simulation(ds, ws, rebalance = 'month', tolerance = 5, lag = 2, dca = dca_plan(500, 1, unit = 'quarter'), asset_args = list(spread = 0.1, partial_exemption = c(A = 30, C = 0))); list(tactical = res$tactical, worth = res$worth, dates = res$dates))",
    r"(ws = T.tactical_blend(T.tactical_glidepath(ds, from_={'A': 0.8, 'C': 0.2}, to={'A': 0.4, 'C': 0.6}, every='quarter'), T.tactical_rules(ds, [{'when': {'buy': b2, 'sell': s2}, 'weights': {'A': 1}}], default={'A': 0.3, 'C': 0.7}), shares=[0.5, 0.5])
res = T.tactical_simulation(ds, ws, rebalance='month', tolerance=5, lag=2, dca=simlev.dca_plan(500, 1, unit='quarter'), asset_args={'spread': 0.1, 'partial_exemption': pd.Series({'A': 30, 'C': 0})})
result = {'tactical': res.tactical, 'worth': res.worth, 'dates': res.dates})",
    r"(ws = T.tactical_blend(T.tactical_glidepath(ds, SL.named("A" => 0.8, "C" => 0.2), SL.named("A" => 0.4, "C" => 0.6); every = "quarter"), T.tactical_rules(ds, [SL.RList("when" => SL.RList("buy" => b2, "sell" => s2), "weights" => SL.named("A" => 1))], SL.named("A" => 0.3, "C" => 0.7)); shares = [0.5, 0.5])
res = T.tactical_simulation(ds, ws; rebalance = "month", tolerance = 5, lag = 2, dca = SL.dca_plan(500, 1; unit = "quarter"), asset_args = (spread = 0.1, partial_exemption = SL.named("A" => 30, "C" => 0)))
result = SL.RList("tactical" => res.tactical, "worth" => res.worth, "dates" => res.dates))", inp = ein("tactical/ts_dca", c("ds", "b2", "s2"))),
  ts_filled = teil(
    r"(a2 <- al; attr(a2, 'filled') <- fl
   w <- tactical_rules(a2, list(list(when = a2$date >= as.Date('2021-02-05'), weights = c(aktien = 1))), default = c(geld = 1))
   res <- tactical_simulation(a2, w, lag = 1, asset_args = list(spread = 0)); list(tactical = res$tactical, worth = res$worth, dates = res$dates))",
    r"(a2 = al.copy(); a2.attrs['filled'] = fl
w = T.tactical_rules(a2, [{'when': a2['date'] >= np.datetime64('2021-02-05'), 'weights': {'aktien': 1}}], default={'geld': 1})
res = T.tactical_simulation(a2, w, lag=1, asset_args={'spread': 0})
result = {'tactical': res.tactical, 'worth': res.worth, 'dates': res.dates})",
    r"(a2 = copy(al); SL.attrs(a2)["filled"] = fl
w = T.tactical_rules(a2, [SL.RList("when" => a2.date .>= Date(2021, 2, 5), "weights" => SL.named("aktien" => 1))], SL.named("geld" => 1))
res = T.tactical_simulation(a2, w; lag = 1, asset_args = (spread = 0,))
result = SL.RList("tactical" => res.tactical, "worth" => res.worth, "dates" => res.dates))", inp = ein("tactical/ts_filled", c("al", "fl")))))
SZ("mischung_gleiche_anteile", "tactical_blend ohne shares (gleiche Anteile) mit zwei und drei Reihen, Druck", vor = VOR, teile = list(
  bl_gleich = teil(
    r"(gp <- tactical_glidepath(d, from = c(A = 0.9, C = 0.1), to = c(A = 0.3, C = 0.7)); ro <- tactical_rotation(d, c('A', 'B'), top = 1, safe = c('C', 'CASH'))
   list(tactical_blend(gp, ro), tactical_blend(gp, ro, tactical_glidepath(d, from = c(B = 1), to = c(CASH = 1), every = 'quarter'))))",
    r"(gp = T.tactical_glidepath(d, from_={'A': 0.9, 'C': 0.1}, to={'A': 0.3, 'C': 0.7}); ro = T.tactical_rotation(d, ['A', 'B'], top=1, safe=['C', 'CASH'])
result = [T.tactical_blend(gp, ro), T.tactical_blend(gp, ro, T.tactical_glidepath(d, from_={'B': 1}, to={'CASH': 1}, every='quarter'))])",
    r"(gp = T.tactical_glidepath(d, SL.named("A" => 0.9, "C" => 0.1), SL.named("A" => 0.3, "C" => 0.7)); ro = T.tactical_rotation(d, ["A", "B"]; top = 1, safe = ["C", "CASH"])
result = [T.tactical_blend(gp, ro), T.tactical_blend(gp, ro, T.tactical_glidepath(d, SL.named("B" => 1), SL.named("CASH" => 1); every = "quarter"))])", inp = ein("tactical/bl_basic", c("d"))),
  bl_gleich_druck = teil(
    r"(tactical_blend(tactical_glidepath(d, from = c(A = 1), to = c(C = 1)), tactical_glidepath(d, from = c(C = 1), to = c(A = 1))))",
    r"(result = T.tactical_blend(T.tactical_glidepath(d, from_={'A': 1}, to={'C': 1}), T.tactical_glidepath(d, from_={'C': 1}, to={'A': 1})))",
    r"(result = T.tactical_blend(T.tactical_glidepath(d, SL.named("A" => 1), SL.named("C" => 1)), T.tactical_glidepath(d, SL.named("C" => 1), SL.named("A" => 1))))", druck = TRUE, inp = ein("tactical/bl_basic", c("d")))))
ref_done()

SZ("text_logik", "signal_state mit NA (pd.NA bzw. missing) und Zahlen, tactical_rules mit Textvektor als Bedingung (jedes Element ein Ausdruck in R-Syntax, Ergebnis des letzten; seit 1.6.3 in Python und Julia wie R)", vor = VOR, teile = list(
  ss_lgl_na = teil(
    r"(signal_state(list(buy = c(TRUE, NA, FALSE, TRUE), sell = c(FALSE, TRUE, NA, FALSE))))",
    r"(result = T.signal_state({'buy': pd.array([True, pd.NA, False, True], dtype='boolean'), 'sell': pd.array([False, True, pd.NA, False], dtype='boolean')}))",
    r"(result = T.signal_state(SL.RList("buy" => [true, missing, false, true], "sell" => [false, true, missing, false])))", inp = list()),
  ss_num = teil(
    r"(signal_state(list(buy = c(1, 0, NA, 1), sell = c(0, 1, 0, NaN))))",
    r"(result = T.signal_state({'buy': [1.0, 0.0, simlev._r.fmt.NA_REAL, 1.0], 'sell': [0.0, 1.0, 0.0, math.nan]}))",
    r"(result = T.signal_state(SL.RList("buy" => [1.0, 0.0, SL.NA, 1.0], "sell" => [0.0, 1.0, 0.0, NaN])))", inp = list()),
  tr_txtvec = teil(
    r"(attr(tactical_rules(d, list(list(when = c("A > 105", "B > 100"), weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': ['A > 105', 'B > 100'], 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => ["A > 105", "B > 100"], "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d")))))
ref_init("tactical", gruppe = "fehler")
TB("signal_state", "Meldungen von signal_state bei Text statt logischer Werte je Zeile (seit 1.6.3 in Python und Julia wie R: Text in sell scheitert an !, Text in buy an &)", vor = VOR, zeilen = list(
  zeile("ss_err_num2",   # seit 1.6.4 Fehler (nur 0/1; bis 1.6.3 Teil ss_num von text_logik)
    r"(signal_state(list(buy = c(1, 0, NA, 2), sell = c(0, 1, 0, NaN))))",
    r"(result = T.signal_state({'buy': [1.0, 0.0, simlev._r.fmt.NA_REAL, 2.0], 'sell': [0.0, 1.0, 0.0, math.nan]}))",
    r"(result = T.signal_state(SL.RList("buy" => [1.0, 0.0, SL.NA, 2.0], "sell" => [0.0, 1.0, 0.0, NaN])))", inp = list()),
  zeile("ss_err_buy_text",
    r"(signal_state(list(buy = c("TRUE", "FALSE", NA, "TRUE"), sell = c(FALSE, TRUE, FALSE, NA))))",
    r"(result = T.signal_state({'buy': ['TRUE', 'FALSE', None, 'TRUE'], 'sell': [False, True, False, None]}))",
    r"(result = T.signal_state(SL.RList("buy" => ["TRUE", "FALSE", missing, "TRUE"], "sell" => [false, true, false, missing])))", inp = list()),
  zeile("ss_err_sell_text",
    r"(signal_state(list(buy = c(TRUE, FALSE), sell = c("FALSE", "TRUE"))))",
    r"(result = T.signal_state({'buy': [True, False], 'sell': np.array(['FALSE', 'TRUE'])}))",
    r"(result = T.signal_state(SL.RList("buy" => [true, false], "sell" => ["FALSE", "TRUE"])))", inp = list()),
  zeile("ss_err_buy_na_text",
    r"(signal_state(list(buy = NA_character_, sell = FALSE)))",
    r"(result = T.signal_state({'buy': pd.array([None], dtype='string'), 'sell': [False]}))",
    r"(result = T.signal_state(SL.RList("buy" => Union{Missing,String}[missing], "sell" => [false])))", inp = list())))
TB("momentum_score", "Meldungen und Warnungen von momentum_score je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("ms_err_miss",
    r"(momentum_score(d, c('A', 'X', 'Y')))",
    r"(result = T.momentum_score(d, ['A', 'X', 'Y']))",
    r"(result = T.momentum_score(d, ["A", "X", "Y"]))", inp = ein("tactical/ms_err_miss", c("d"))),
  # seit 1.6.6: Ersatzweg ausserhalb der Jahre 1000 bis 9000 (Datum um 3 x 400 Jahre verschoben, gleiche Wochentage)
  zeile("ms_ersatzweg_tage",
    r"(d1 <- d[, c('date', 'A', 'B')]; d1$date <- d1$date - 146097 * 3
momentum_score(d1, c('A', 'B'), lookbacks = c(7, 14), unit = 'days'))",
    r"(d1 = d[['date', 'A', 'B']].copy(); d1['date'] = np.asarray(d1['date'], dtype='datetime64[D]') - np.timedelta64(146097 * 3, 'D')
result = T.momentum_score(d1, ['A', 'B'], lookbacks=[7, 14], unit='days'))",
    r"(d1 = SL.RFrame("date" => d["date"] .- Dates.Day(146097 * 3), "A" => d["A"], "B" => d["B"])
result = T.momentum_score(d1, ["A", "B"]; lookbacks = [7, 14], unit = "days"))", inp = ein("tactical/ms_err_miss", c("d"))),
  zeile("ms_ersatzweg_monate",
    r"(d1 <- d[, c('date', 'A', 'B')]; d1$date <- d1$date - 146097 * 3
momentum_score(d1, c('A', 'B'), lookbacks = c(1, 3)))",
    r"(d1 = d[['date', 'A', 'B']].copy(); d1['date'] = np.asarray(d1['date'], dtype='datetime64[D]') - np.timedelta64(146097 * 3, 'D')
result = T.momentum_score(d1, ['A', 'B'], lookbacks=[1, 3]))",
    r"(d1 = SL.RFrame("date" => d["date"] .- Dates.Day(146097 * 3), "A" => d["A"], "B" => d["B"])
result = T.momentum_score(d1, ["A", "B"]; lookbacks = [1, 3]))", inp = ein("tactical/ms_err_miss", c("d")))))
TB("tactical_rules", "Meldungen und Warnungen von tactical_rules je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("tr_err_signal_text",
    r"(attr(tactical_rules(d, list(list(when = list(buy = rep(c("TRUE", "FALSE"), length.out = nrow(d)), sell = rep(c("FALSE", "TRUE"), length.out = nrow(d))), weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': {'buy': np.resize(['TRUE', 'FALSE'], len(d)), 'sell': np.resize(['FALSE', 'TRUE'], len(d))}, 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => SL.RList("buy" => repeat(["TRUE", "FALSE"], outer = cld(SL.nrow(d), 2))[1:SL.nrow(d)], "sell" => repeat(["FALSE", "TRUE"], outer = cld(SL.nrow(d), 2))[1:SL.nrow(d)]), "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_err_textvec_na",
    r"(attr(tactical_rules(d, list(list(when = c("TRUE", NA, "FALSE", "TRUE"), weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': np.array(['TRUE', None, 'FALSE', 'TRUE'], dtype=object), 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => ["TRUE", missing, "FALSE", "TRUE"], "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_rx_16",
    r"(attr(tactical_rules(d, list(list(when = "\"TRUE\"", weights = c(A = 1)), list(when = 'B > 100', weights = c(B = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': "\"TRUE\"", 'weights': {'A': 1}}, {'when': 'B > 100', 'weights': {'B': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "\"TRUE\"", "weights" => SL.named("A" => 1)), SL.RList("when" => "B > 100", "weights" => SL.named("B" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_16", c("d"))),
  zeile("tr_rx_25",
    r"(attr(tactical_rules(d, list(list(when = "A[-1] > A[-length(A)]", weights = c(A = 1)), list(when = 'B > 100', weights = c(B = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': "A[-1] > A[-length(A)]", 'weights': {'A': 1}}, {'when': 'B > 100', 'weights': {'B': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "A[-1] > A[-length(A)]", "weights" => SL.named("A" => 1)), SL.RList("when" => "B > 100", "weights" => SL.named("B" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_25", c("d"))),
  # seit 1.6.6: Handelstage nur in Teilausdrücken über mehrere Zeilen; Kurzform des Kontexts bei Syntaxfehlern
  zeile("tr_hdl_ruhig",
    r"(attr(tactical_rules(d, list(list(when = 'A > 100 & infl < 2.2', weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': 'A > 100 & infl < 2.2', 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "A > 100 & infl < 2.2", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_hdl_fenster",
    r"(attr(tactical_rules(d, list(list(when = 'A > cummax(A) * 0.9 & infl < 2.2', weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': 'A > cummax(A) * 0.9 & infl < 2.2', 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "A > cummax(A) * 0.9 & infl < 2.2", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_hdl_vortag",
    r"(attr(tactical_rules(d, list(list(when = 'c(NA, infl[-length(infl)]) < infl', weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': 'c(NA, infl[-length(infl)]) < infl', 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "c(NA, infl[-length(infl)]) < infl", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_syn_256",
    r"(attr(tactical_rules(d, list(list(when = paste0(strrep('x + ', 63), 'x ))'), weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': 'x + ' * 63 + 'x ))', 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "x + "^63 * "x " * ')' * ')', "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_syn_255",
    r"(attr(tactical_rules(d, list(list(when = paste0(strrep('x + ', 63), 'x )'), weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': 'x + ' * 63 + 'x )', 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "x + "^63 * "x " * ')', "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_syn_nl_ende",
    r"(attr(tactical_rules(d, list(list(when = paste0(strrep('x + ', 70), '\n'), weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': 'x + ' * 70 + '\n', 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "x + "^70 * "\n", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_syn_umlaut",
    r"(attr(tactical_rules(d, list(list(when = paste0(strrep('x + ', 47), 'xx ä ä'), weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': 'x + ' * 47 + 'xx ä ä', 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "x + "^47 * "xx ä ä", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_syn_zweizeilig",
    r"(attr(tactical_rules(d, list(list(when = 'x +\ny ) z', weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': 'x +\ny ) z', 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "x +\ny ) z", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_syn_tab",
    r"(attr(tactical_rules(d, list(list(when = 'x\t+ ) 1', weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': 'x\t+ ) 1', 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "x\t+ ) 1", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_syn_pipebind",
    r"(attr(tactical_rules(d, list(list(when = 'x => y', weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': 'x => y', 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "x => y", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_syn_pipebind_offen",
    r"(attr(tactical_rules(d, list(list(when = 'x => (y', weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': 'x => (y', 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "x => (y", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_syn_pipebind_str",
    r"(attr(tactical_rules(d, list(list(when = "x => 'a", weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': "x => 'a", 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "x => 'a", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_syn_u_offen",
    r"(attr(tactical_rules(d, list(list(when = "x > '\\u{1", weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': "x > '\\u{1", 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "x > '\\u{1", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d"))),
  zeile("tr_syn_u_gross",
    r"(attr(tactical_rules(d, list(list(when = "x > '\\u{110000}'", weights = c(A = 1))), default = c(C = 1)), 'regime'))",
    r"(result = T.tactical_rules(d, [{'when': "x > '\\u{110000}'", 'weights': {'A': 1}}], default={'C': 1}).attrs['regime'])",
    r"(result = SL.attrs(T.tactical_rules(d, [SL.RList("when" => "x > '\\u{110000}'", "weights" => SL.named("A" => 1))], SL.named("C" => 1); env = @__MODULE__))["regime"])", inp = ein("tactical/tr_rx_08", c("d")))))
TB("tactical_rotation", "Meldungen und Warnungen von tactical_rotation je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("rot_err_safe",
    r"(tactical_rotation(d, c('A', 'B')))",
    r"(result = T.tactical_rotation(d, ['A', 'B']))",
    r"(result = T.tactical_rotation(d, ["A", "B"]))", inp = ein("tactical/rot_err_safe", c("d"))),
  zeile("rot_err_top",
    r"(tactical_rotation(d, c('A', 'B'), safe = 'CASH', top = 3))",
    r"(result = T.tactical_rotation(d, ['A', 'B'], safe='CASH', top=3))",
    r"(result = T.tactical_rotation(d, ["A", "B"]; safe = "CASH", top = 3))", inp = ein("tactical/rot_err_top", c("d"))),
  zeile("rot_err_breadth",
    r"(tactical_rotation(d, c('A', 'B'), safe = 'CASH', canary = 'A', breadth = 0))",
    r"(result = T.tactical_rotation(d, ['A', 'B'], safe='CASH', canary='A', breadth=0))",
    r"(result = T.tactical_rotation(d, ["A", "B"]; safe = "CASH", canary = "A", breadth = 0))", inp = ein("tactical/rot_err_breadth", c("d"))),
  zeile("rot_err_short",
    r"(tactical_rotation(d[1:300, ], c('A', 'B'), safe = 'CASH'))",
    r"(result = T.tactical_rotation(d.iloc[:300], ['A', 'B'], safe='CASH'))",
    r"(result = T.tactical_rotation(SL.rows(d, 1:300), ["A", "B"]; safe = "CASH"))", inp = ein("tactical/rot_err_short", c("d"))),
  # seit 1.6.6: Hinweis auf entfallene Termine, eigene Meldung ohne Termin
  zeile("rot_hinweis_ausgelassen",
    r"(d1 <- d[, c('date', 'A', 'B')]; d1$G <- 100
m <- character(0); r <- withCallingHandlers({tactical_rotation(d1, c('A', 'B', 'G'), top = 2, absolute = FALSE, weighting = 'inverse_vol', lookbacks = 1)}, message = function(e) { m <<- c(m, sub('\n$', '', conditionMessage(e))); invokeRestart('muffleMessage') }); list(r, m))",
    r"(d1 = d[['date', 'A', 'B']].copy(); d1['G'] = 100.0
import io, contextlib
buf = io.StringIO()
with contextlib.redirect_stderr(buf):
    r = T.tactical_rotation(d1, ['A', 'B', 'G'], top=2, absolute=False, weighting='inverse_vol', lookbacks=1)
result = [r, buf.getvalue().splitlines()])",
    r"(d1 = SL.RFrame("date" => d["date"], "A" => d["A"], "B" => d["B"], "G" => fill(100.0, SL.nrow(d)))
m = mktemp() do path, io
    global r = redirect_stderr(io) do
        T.tactical_rotation(d1, ["A", "B", "G"]; top = 2, absolute = false, weighting = "inverse_vol", lookbacks = 1)
    end
    flush(io)
    s = read(path, String)
    isempty(s) ? String[] : String.(split(chomp(s), "\n"))
end
result = Any[r, m])", inp = ein("tactical/rot_err_short", c("d"))),
  zeile("rot_err_kein_termin",
    r"(d1 <- d[, c('date', 'A', 'B')]; d1$G <- 100
tactical_rotation(d1, c('A', 'B', 'G'), top = 3, absolute = FALSE, weighting = 'inverse_vol', lookbacks = 1))",
    r"(d1 = d[['date', 'A', 'B']].copy(); d1['G'] = 100.0
result = T.tactical_rotation(d1, ['A', 'B', 'G'], top=3, absolute=False, weighting='inverse_vol', lookbacks=1))",
    r"(d1 = SL.RFrame("date" => d["date"], "A" => d["A"], "B" => d["B"], "G" => fill(100.0, SL.nrow(d)))
result = T.tactical_rotation(d1, ["A", "B", "G"]; top = 3, absolute = false, weighting = "inverse_vol", lookbacks = 1))", inp = ein("tactical/rot_err_short", c("d")))))
TB("tactical_target_volatility", "Meldungen und Warnungen von tactical_target_volatility je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("tv_warn",
    r"(tactical_target_volatility(d, c(A = 1), safe = 'CASH', target = 0.1))",
    r"(result = T.tactical_target_volatility(d, {'A': 1}, safe='CASH', target=0.1))",
    r"(result = T.tactical_target_volatility(d, SL.named("A" => 1), "CASH"; target = 0.1))", print = TRUE, inp = ein("tactical/tv_warn", c("d"))),
  zeile("tv_err_kredit",
    r"(tactical_target_volatility(d, c(A = 1), safe = 'CASH', max_exposure = 2))",
    r"(result = T.tactical_target_volatility(d, {'A': 1}, safe='CASH', max_exposure=2))",
    r"(result = T.tactical_target_volatility(d, SL.named("A" => 1), "CASH"; max_exposure = 2))", inp = ein("tactical/tv_err_kredit", c("d"))),
  zeile("tv_err_miss",
    r"(tactical_target_volatility(d, c(A = 1, gold = 0.5, x = 1), safe = 'CASH'))",
    r"(result = T.tactical_target_volatility(d, {'A': 1, 'gold': 0.5, 'x': 1}, safe='CASH'))",
    r"(result = T.tactical_target_volatility(d, SL.named("A" => 1, "gold" => 0.5, "x" => 1), "CASH"))", inp = ein("tactical/tv_err_miss", c("d"))),
  zeile("tv_err_safe",
    r"(tactical_target_volatility(d, c(A = 1), safe = 'geld'))",
    r"(result = T.tactical_target_volatility(d, {'A': 1}, safe='geld'))",
    r"(result = T.tactical_target_volatility(d, SL.named("A" => 1), "geld"))", inp = ein("tactical/tv_err_safe", c("d"))),
  zeile("tv_err_unnamed",
    r"(tactical_target_volatility(d, c(1, 2), safe = 'CASH'))",
    r"(result = T.tactical_target_volatility(d, [1, 2], safe='CASH'))",
    r"(result = T.tactical_target_volatility(d, [1, 2], "CASH"))", inp = ein("tactical/tv_err_unnamed", c("d"))),
  zeile("tv_err_mismatch",
    r"(tactical_target_volatility(d, tactical_rules(d[1:100, ], list(), default = c(A = 1)), safe = 'CASH'))",
    r"(result = T.tactical_target_volatility(d, T.tactical_rules(d.iloc[:100], [], default={'A': 1}), safe='CASH'))",
    r"(result = T.tactical_target_volatility(d, T.tactical_rules(SL.rows(d, 1:100), [], SL.named("A" => 1)), "CASH"))", inp = ein("tactical/tv_err_mismatch", c("d"))),
  zeile("tv_err_short",
    r"(tactical_target_volatility(d[1:50, ], c(A = 1), safe = 'CASH'))",
    r"(result = T.tactical_target_volatility(d.iloc[:50], {'A': 1}, safe='CASH'))",
    r"(result = T.tactical_target_volatility(SL.rows(d, 1:50), SL.named("A" => 1), "CASH"))", inp = ein("tactical/tv_err_short", c("d")))))
TB("tactical_conditional_volatility", "Meldungen und Warnungen von tactical_conditional_volatility je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("cv_target_warn",
    r"(tactical_conditional_volatility(d, c(B = 1), safe = 'C', base = 0.5, min_history = 1.5, target = 0.12, min_exposure = 0.2, max_exposure = 0.9, every = 'quarter'))",
    r"(result = T.tactical_conditional_volatility(d, {'B': 1}, safe='C', base=0.5, min_history=1.5, target=0.12, min_exposure=0.2, max_exposure=0.9, every='quarter'))",
    r"(result = T.tactical_conditional_volatility(d, SL.named("B" => 1), "C"; base = 0.5, min_history = 1.5, target = 0.12, min_exposure = 0.2, max_exposure = 0.9, every = "quarter"))", print = TRUE, inp = ein("tactical/cv_target_warn", c("d"))),
  zeile("cv_err_kredit",
    r"(tactical_conditional_volatility(d, c(A = 1), safe = 'CASH', max_exposure = 1.5))",
    r"(result = T.tactical_conditional_volatility(d, {'A': 1}, safe='CASH', max_exposure=1.5))",
    r"(result = T.tactical_conditional_volatility(d, SL.named("A" => 1), "CASH"; max_exposure = 1.5))", inp = ein("tactical/cv_err_kredit", c("d"))),
  zeile("cv_err_base",
    r"(tactical_conditional_volatility(d, c(A = 1), safe = 'CASH', base = 1.2, max_exposure = 1))",
    r"(result = T.tactical_conditional_volatility(d, {'A': 1}, safe='CASH', base=1.2))",
    r"(result = T.tactical_conditional_volatility(d, SL.named("A" => 1), "CASH"; base = 1.2, max_exposure = 1))", inp = ein("tactical/cv_err_base", c("d"))),
  zeile("cv_err_min",
    r"(tactical_conditional_volatility(d, c(A = 1), safe = 'CASH', base = 0.5, min_exposure = 0.6))",
    r"(result = T.tactical_conditional_volatility(d, {'A': 1}, safe='CASH', base=0.5, min_exposure=0.6))",
    r"(result = T.tactical_conditional_volatility(d, SL.named("A" => 1), "CASH"; base = 0.5, min_exposure = 0.6))", inp = ein("tactical/cv_err_min", c("d"))),
  zeile("cv_err_upper",
    r"(tactical_conditional_volatility(d, c(A = 1), safe = 'CASH', upper = 1))",
    r"(result = T.tactical_conditional_volatility(d, {'A': 1}, safe='CASH', upper=1))",
    r"(result = T.tactical_conditional_volatility(d, SL.named("A" => 1), "CASH"; upper = 1))", inp = ein("tactical/cv_err_upper", c("d"))),
  zeile("cv_err_lower",
    r"(tactical_conditional_volatility(d, c(A = 1), safe = 'CASH', lower = 0.9))",
    r"(result = T.tactical_conditional_volatility(d, {'A': 1}, safe='CASH', lower=0.9))",
    r"(result = T.tactical_conditional_volatility(d, SL.named("A" => 1), "CASH"; lower = 0.9))", inp = ein("tactical/cv_err_lower", c("d"))),
  zeile("cv_err_fixed",
    r"(tactical_conditional_volatility(d, c(A = 1), safe = 'CASH', scaling = 'fixed', high_exposure = 0.3))",
    r"(result = T.tactical_conditional_volatility(d, {'A': 1}, safe='CASH', scaling='fixed', high_exposure=0.3))",
    r"(result = T.tactical_conditional_volatility(d, SL.named("A" => 1), "CASH"; scaling = "fixed", high_exposure = 0.3))", inp = ein("tactical/cv_err_fixed", c("d"))),
  zeile("cv_err_high",
    r"(tactical_conditional_volatility(d, c(A = 1), safe = 'CASH', base = 0.5, scaling = 'fixed', high_exposure = 0.6, lower = NULL))",
    r"(result = T.tactical_conditional_volatility(d, {'A': 1}, safe='CASH', base=0.5, scaling='fixed', high_exposure=0.6, lower=None))",
    r"(result = T.tactical_conditional_volatility(d, SL.named("A" => 1), "CASH"; base = 0.5, scaling = "fixed", high_exposure = 0.6, lower = nothing))", inp = ein("tactical/cv_err_high", c("d"))),
  zeile("cv_err_low",
    r"(tactical_conditional_volatility(d, c(A = 1), safe = 'CASH', base = 0.5, scaling = 'fixed', high_exposure = 0.3, low_exposure = 0.4))",
    r"(result = T.tactical_conditional_volatility(d, {'A': 1}, safe='CASH', base=0.5, scaling='fixed', high_exposure=0.3, low_exposure=0.4))",
    r"(result = T.tactical_conditional_volatility(d, SL.named("A" => 1), "CASH"; base = 0.5, scaling = "fixed", high_exposure = 0.3, low_exposure = 0.4))", inp = ein("tactical/cv_err_low", c("d"))),
  zeile("cv_err_short",
    r"(tactical_conditional_volatility(d[1:40, ], c(A = 1), safe = 'CASH', base = 0.8))",
    r"(result = T.tactical_conditional_volatility(d.iloc[:40], {'A': 1}, safe='CASH', base=0.8))",
    r"(result = T.tactical_conditional_volatility(SL.rows(d, 1:40), SL.named("A" => 1), "CASH"; base = 0.8))", inp = ein("tactical/cv_err_short", c("d")))))
TB("tactical_glidepath", "Meldungen und Warnungen von tactical_glidepath je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("gp_err",
    r"(tactical_glidepath(d, from = c(A = 0.9, C = 0.1), to = c(A = 0.4, C = 0.6), start = '2014-01-01', end = '2013-01-01'))",
    r"(result = T.tactical_glidepath(d, from_={'A': 0.9, 'C': 0.1}, to={'A': 0.4, 'C': 0.6}, start='2014-01-01', end='2013-01-01'))",
    r"(result = T.tactical_glidepath(d, SL.named("A" => 0.9, "C" => 0.1), SL.named("A" => 0.4, "C" => 0.6); start = "2014-01-01", end_ = "2013-01-01"))", inp = ein("tactical/gp_err", c("d")))))
TB("tactical_blend", "Meldungen und Warnungen von tactical_blend je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("bl_err_shares",
    r"(tactical_blend(tactical_rules(d, list(), default = c(A = 1)), tactical_rules(d, list(), default = c(B = 1)), shares = 0.7))",
    r"(result = T.tactical_blend(T.tactical_rules(d, [], default={'A': 1}), T.tactical_rules(d, [], default={'B': 1}), shares=0.7))",
    r"(result = T.tactical_blend(T.tactical_rules(d, [], SL.named("A" => 1)), T.tactical_rules(d, [], SL.named("B" => 1)); shares = 0.7))", inp = ein("tactical/bl_err_shares", c("d"))),
  zeile("bl_err_empty",
    r"(tactical_blend())",
    r"(result = T.tactical_blend())",
    r"(result = T.tactical_blend())", inp = ein("tactical/bl_err_empty", c())),
  zeile("bl_err_dates",
    r"(tactical_blend(tactical_rules(d, list(), default = c(A = 1)), tactical_rules(d[1:10, ], list(), default = c(B = 1))))",
    r"(result = T.tactical_blend(T.tactical_rules(d, [], default={'A': 1}), T.tactical_rules(d.iloc[:10], [], default={'B': 1})))",
    r"(result = T.tactical_blend(T.tactical_rules(d, [], SL.named("A" => 1)), T.tactical_rules(SL.rows(d, 1:10), [], SL.named("B" => 1))))", inp = ein("tactical/bl_err_dates", c("d")))))
TB(".period_last", "Meldungen und Warnungen von .period_last je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("helpers_err",
    r"(SimLev:::.period_last(d$date, 'decade'))",
    r"(result = T._period_last(d['date'], 'decade'))",
    r"(result = T._period_last(d.date, "decade"))", inp = ein("tactical/helpers_err", c("d")))))
TB(".as_weights", "Meldungen und Warnungen von .as_weights je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("as_weights_err",
    r"(SimLev:::.as_weights(d$date[1:3], matrix(c(1, 0, NA, 0, -1, 0), 3)))",
    r"(result = T._as_weights(d['date'][:3], np.array([[1, 0], [0, -1], [simlev._r.fmt.NA_REAL, 0]])))",
    r"(result = T._as_weights(d.date[1:3], [1 0; 0 -1; SL.NA 0]))", inp = ein("tactical/as_weights_err", c("d")))))
TB("tactical_simulation", "Meldungen und Warnungen von tactical_simulation je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("ts_err_w",
    r"(tactical_simulation(ds, c(A = 1)))",
    r"(result = T.tactical_simulation(ds, {'A': 1}))",
    r"(result = T.tactical_simulation(ds, SL.named("A" => 1)))", inp = ein("tactical/ts_err_w", c("ds"))),
  zeile("ts_err_args",
    r"(tactical_simulation(ds, tactical_rules(ds, list(), default = c(A = 1)), balance_mode = TRUE, event_col = 'x'))",
    r"(result = T.tactical_simulation(ds, T.tactical_rules(ds, [], default={'A': 1}), balance_mode=True, event_col='x'))",
    r"(result = T.tactical_simulation(ds, T.tactical_rules(ds, [], SL.named("A" => 1)); balance_mode = true, event_col = "x"))", inp = ein("tactical/ts_err_args", c("ds"))),
  zeile("ts_err_cols",
    r"(tactical_simulation(ds, tactical_rules(ds, list(), default = c(A = 1, X = 1, Y = 1))))",
    r"(result = T.tactical_simulation(ds, T.tactical_rules(ds, [], default={'A': 1, 'X': 1, 'Y': 1})))",
    r"(result = T.tactical_simulation(ds, T.tactical_rules(ds, [], SL.named("A" => 1, "X" => 1, "Y" => 1))))", inp = ein("tactical/ts_err_cols", c("ds"))),
  zeile("ts_err_lag2",
    r"(tactical_simulation(ds, tactical_rules(ds, list(), default = c(A = 1)), lag = 'x'))",
    r"(result = T.tactical_simulation(ds, T.tactical_rules(ds, [], default={'A': 1}), lag='x'))",
    r"(result = T.tactical_simulation(ds, T.tactical_rules(ds, [], SL.named("A" => 1)); lag = "x"))", inp = ein("tactical/ts_err_lag2", c("ds")))))
ref_done()

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Grenzfälle der Kalender-, Signal- und Taktikhelfer (seit 1.7.0; Erwartung mit dem Stand vor dem Umzug der
# Rechnungen in den gemeinsamen Kern erzeugt). Eigene Zufallsfolge (set.seed), die Fälle davor bleiben unverändert.
# ════════════════════════════════════════════════════════════════════════════════════════════════════
ref_init("tactical", gruppe = "gleichlauf")
SZ("kalenderhilfen_raender", ".period_last (ISO-Woche 53/1, doppelte Tage, Länge 1), .hold_rows (doppelte und leere Entscheidungszeilen, erste Zeile > 1)", vor = VOR, teile = list(
  pl_iso = teil(
    r"(dw <- as.Date('2015-12-24') + 0:20; dz <- as.Date('2020-12-24') + 0:20; list(SimLev:::.period_last(dw, 'week'), SimLev:::.period_last(dz, 'week'), SimLev:::.period_last(dw, 'year')))",
    r"(dw = np.datetime64('2015-12-24') + np.arange(21); dz = np.datetime64('2020-12-24') + np.arange(21); result = [T._period_last(dw, 'week'), T._period_last(dz, 'week'), T._period_last(dw, 'year')])",
    r"(dw = Date(2015, 12, 24) .+ Day.(0:20); dz = Date(2020, 12, 24) .+ Day.(0:20); result = [T._period_last(dw, "week"), T._period_last(dz, "week"), T._period_last(dw, "year")])"),
  pl_dup = teil(
    r"(dd <- as.Date(c('2020-01-30', '2020-01-31', '2020-01-31', '2020-02-01', '2020-02-01')); list(SimLev:::.period_last(dd, 'month'), SimLev:::.period_last(dd, 'quarter'), SimLev:::.period_last(dd, 'day'), SimLev:::.period_last(dd, 'week')))",
    r"(dd = np.array(['2020-01-30', '2020-01-31', '2020-01-31', '2020-02-01', '2020-02-01'], dtype='datetime64[D]'); result = [T._period_last(dd, 'month'), T._period_last(dd, 'quarter'), T._period_last(dd, 'day'), T._period_last(dd, 'week')])",
    r"(dd = Date.(["2020-01-30", "2020-01-31", "2020-01-31", "2020-02-01", "2020-02-01"]); result = [T._period_last(dd, "month"), T._period_last(dd, "quarter"), T._period_last(dd, "day"), T._period_last(dd, "week")])"),
  pl_one = teil(
    r"(d1 <- as.Date('2020-01-05'); list(SimLev:::.period_last(d1, 'week'), SimLev:::.period_last(d1, 'month'), SimLev:::.period_last(d1, 'day')))",
    r"(d1 = np.array(['2020-01-05'], dtype='datetime64[D]'); result = [T._period_last(d1, 'week'), T._period_last(d1, 'month'), T._period_last(d1, 'day')])",
    r"(d1 = [Date(2020, 1, 5)]; result = [T._period_last(d1, "week"), T._period_last(d1, "month"), T._period_last(d1, "day")])"),
  hr_dup = teil(
    r"(SimLev:::.hold_rows(6L, c(2L, 2L, 4L), matrix(c(1, 2, 3, 4, 5, 6), 3, dimnames = list(NULL, c('x', 'y')))))",
    r"(result = T._hold_rows(6, [2, 2, 4], pd.DataFrame([[1., 4], [2, 5], [3, 6]], columns=['x', 'y'])))",
    r"(result = T._hold_rows(6, [2, 2, 4], SL.NamedMat([1.0 4; 2 5; 3 6]; colnames = ["x", "y"])))"),
  hr_leer = teil(
    r"(SimLev:::.hold_rows(4L, integer(0), matrix(numeric(0), 0, 2, dimnames = list(NULL, c('x', 'y')))))",
    r"(result = T._hold_rows(4, [], pd.DataFrame(np.zeros((0, 2)), columns=['x', 'y'])))",
    r"(result = T._hold_rows(4, Int[], SL.NamedMat(zeros(0, 2); colnames = ["x", "y"])))"),
  hr_spaet = teil(
    r"(SimLev:::.hold_rows(4L, 3L, matrix(c(1, 4), 1, dimnames = list(NULL, c('x', 'y')))))",
    r"(result = T._hold_rows(4, [3], pd.DataFrame([[1., 4]], columns=['x', 'y'])))",
    r"(result = T._hold_rows(4, [3], SL.NamedMat([1.0 4]; colnames = ["x", "y"])))")))
SZ("signal_state_raender", "signal_state mit NA-Kombinationen in buy/sell, Länge 0 und initial = TRUE", vor = VOR, teile = list(
  ss_na = teil(
    r"(signal_state(list(buy = c(NA, TRUE, NA, FALSE, NA, TRUE, FALSE), sell = c(NA, NA, TRUE, NA, FALSE, TRUE, TRUE))))",
    r"(result = T.signal_state({'buy': np.array([None, True, None, False, None, True, False], dtype=object), 'sell': np.array([None, None, True, None, False, True, True], dtype=object)}))",
    r"(result = T.signal_state(SL.RList("buy" => Union{Missing,Bool}[missing, true, missing, false, missing, true, false], "sell" => Union{Missing,Bool}[missing, missing, true, missing, false, true, true])))"),
  ss_na_init = teil(
    r"(signal_state(list(buy = c(NA, FALSE, NA, TRUE), sell = c(FALSE, NA, NA, NA)), initial = TRUE))",
    r"(result = T.signal_state({'buy': np.array([None, False, None, True], dtype=object), 'sell': np.array([False, None, None, None], dtype=object)}, initial=True))",
    r"(result = T.signal_state(SL.RList("buy" => Union{Missing,Bool}[missing, false, missing, true], "sell" => Union{Missing,Bool}[false, missing, missing, missing]); initial = true))"),
  ss_leer = teil(
    r"(list(signal_state(list(buy = logical(0), sell = logical(0))), signal_state(list(buy = logical(0), sell = logical(0)), initial = TRUE)))",
    r"(result = [T.signal_state({'buy': np.zeros(0, dtype=bool), 'sell': np.zeros(0, dtype=bool)}), T.signal_state({'buy': np.zeros(0, dtype=bool), 'sell': np.zeros(0, dtype=bool)}, initial=True)])",
    r"(result = [T.signal_state(SL.RList("buy" => Bool[], "sell" => Bool[])), T.signal_state(SL.RList("buy" => Bool[], "sell" => Bool[]); initial = true)])")))
ref_done()

ref_init("tactical", gruppe = "gleichlauf")
dt7 <- make_mkt(760, seed = 167); dt7$A2 <- dt7$A
dt7l <- dt7[!(format(dt7$date, "%Y-%m") %in% c("2012-05", "2012-06")), ]
dt7w <- dt7[as.integer(format(dt7$date, "%u")) <= 5L, ]
dt7n <- dt7; dt7n$B[1:40] <- NA
dt7z <- dt7; dt7z$C <- dt7z$C - 120
K10 <- list(dt7 = dt7, dt7l = dt7l, dt7w = dt7w, dt7n = dt7n, dt7z = dt7z)
TVE <- function(call, py, jl) list(r = sprintf("w <- %s; list(w = w, exposure = attr(w, 'exposure'))", call),
                                   py = sprintf("w = %s\nresult = {'w': w, 'exposure': w.attrs['exposure']}", py),
                                   jl = sprintf("w = %s\nresult = SL.RList(\"w\" => w, \"exposure\" => SL.attrs(w)[\"exposure\"])", jl))
tv <- function(args_r, args_py, args_jl, data = "dt7") TVE(
  sprintf("tactical_target_volatility(%s, c(A = 0.7, B = 0.3), safe = 'CASH'%s)", data, args_r),
  sprintf("T.tactical_target_volatility(%s, {'A': 0.7, 'B': 0.3}, 'CASH'%s)", data, args_py),
  sprintf("T.tactical_target_volatility(%s, SL.named(\"A\" => 0.7, \"B\" => 0.3), \"CASH\"%s)", sub("^dt7n$", "dt7n", data), args_jl))
tt <- function(x) teil(x$r, x$py, x$jl)
SZ("zielvolatilitaet_optionen", "tactical_target_volatility mit exponent, min_exposure, risk_floor, reference median, cushion, estimator ewma, risk var/es/lpm/downside und ppy rolling (Attribut exposure)", vor = VOR, teile = list(
  tv_exponent_floor = tt(tv(", exponent = 0.5, min_exposure = 0.2, risk_floor = 0.75", ", exponent=0.5, min_exposure=0.2, risk_floor=0.75", "; exponent = 0.5, min_exposure = 0.2, risk_floor = 0.75")),
  tv_exponent2 = tt(tv(", exponent = 2, target = 8, every = 'day'", ", exponent=2, target=8, every='day'", "; exponent = 2, target = 8, every = \"day\"")),
  tv_median = tt(tv(", reference = 'median', every = 'week'", ", reference='median', every='week'", "; reference = \"median\", every = \"week\"")),
  tv_cushion = tt(tv(", cushion = 20, cushion_window = 60", ", cushion=20, cushion_window=60", "; cushion = 20, cushion_window = 60")),
  tv_ewma_var = tt(tv(", estimator = 'ewma', lambda = 0.9, risk = 'var', alpha = 0.1", ", estimator='ewma', lambda_=0.9, risk='var', alpha=0.1", "; estimator = \"ewma\", lambda = 0.9, risk = \"var\", alpha = 0.1")),
  tv_lpm = tt(tv(", risk = 'lpm', lpm_order = 3, window = 40", ", risk='lpm', lpm_order=3, window=40", "; risk = \"lpm\", lpm_order = 3, window = 40")),
  tv_rolling_es = tt(tv(", ppy = 'rolling', risk = 'es', every = 'quarter'", ", ppy='rolling', risk='es', every='quarter'", "; ppy = \"rolling\", risk = \"es\", every = \"quarter\"")),
  tv_downside_ewma = tt(tv(", risk = 'downside', estimator = 'ewma'", ", risk='downside', estimator='ewma'", "; risk = \"downside\", estimator = \"ewma\"")),
  tv_alles = tt(tv(", exponent = 1.5, risk_floor = 0.5, reference = 'median', cushion = 30, estimator = 'ewma', risk = 'lpm', lpm_order = 2, ppy = 'rolling'",
                   ", exponent=1.5, risk_floor=0.5, reference='median', cushion=30, estimator='ewma', risk='lpm', lpm_order=2, ppy='rolling'",
                   "; exponent = 1.5, risk_floor = 0.5, reference = \"median\", cushion = 30, estimator = \"ewma\", risk = \"lpm\", lpm_order = 2, ppy = \"rolling\"")),
  tv_fuehrend_na = tt(tv(", window = 20", ", window=20", "; window = 20", data = "dt7n")),
  tv_wochentage = tt(tv(", ppy = 'rolling'", ", ppy='rolling'", "; ppy = \"rolling\"", data = "dt7w"))),
  inp = K10[c("dt7", "dt7n", "dt7w")])
SZ("rotation_und_bedingte_vol_raender", "tactical_rotation mit vol_window, ausgelassenem Termin, Gleichstand der Scores und safe unter den Anlagen; tactical_conditional_volatility mit target, min_history 0, every day/quarter und ohne Schwellen", vor = VOR, teile = list(
  rot_volwin = teil(
    r"(tactical_rotation(dt7, c('A', 'B', 'C'), top = 2, safe = 'CASH', weighting = 'inverse_vol', vol_window = 20))",
    r"(result = T.tactical_rotation(dt7, ['A', 'B', 'C'], top=2, safe='CASH', weighting='inverse_vol', vol_window=20))",
    r"(result = T.tactical_rotation(dt7, ["A", "B", "C"]; top = 2, safe = "CASH", weighting = "inverse_vol", vol_window = 20))"),
  rot_luecke = teil(
    r"(tactical_rotation(dt7l, c('A', 'B', 'C'), top = 1, safe = 'CASH', lookbacks = c(1, 3)))",
    r"(result = T.tactical_rotation(dt7l, ['A', 'B', 'C'], top=1, safe='CASH', lookbacks=[1, 3]))",
    r"(result = T.tactical_rotation(dt7l, ["A", "B", "C"]; top = 1, safe = "CASH", lookbacks = [1, 3]))"),
  rot_gleichstand = teil(
    r"(list(tactical_rotation(dt7, c('A2', 'A', 'B'), top = 1, safe = 'CASH'), tactical_rotation(dt7, c('A', 'A2', 'C'), top = 2, absolute = FALSE, weighting = 'inverse_vol', every = 'week')))",
    r"(result = [T.tactical_rotation(dt7, ['A2', 'A', 'B'], top=1, safe='CASH'), T.tactical_rotation(dt7, ['A', 'A2', 'C'], top=2, absolute=False, weighting='inverse_vol', every='week')])",
    r"(result = [T.tactical_rotation(dt7, ["A2", "A", "B"]; top = 1, safe = "CASH"), T.tactical_rotation(dt7, ["A", "A2", "C"]; top = 2, absolute = false, weighting = "inverse_vol", every = "week")])"),
  rot_safe_in = teil(
    r"(tactical_rotation(dt7, c('A', 'B', 'CASH'), top = 2, safe = 'CASH'))",
    r"(result = T.tactical_rotation(dt7, ['A', 'B', 'CASH'], top=2, safe='CASH'))",
    r"(result = T.tactical_rotation(dt7, ["A", "B", "CASH"]; top = 2, safe = "CASH"))"),
  cv_target = teil(
    r"(list(tactical_conditional_volatility(dt7, c(A = 1), safe = 'CASH', target = 12, every = 'day'), tactical_conditional_volatility(dt7, c(A = 0.5, B = 0.5), safe = 'CASH', min_history = 0, every = 'quarter'), tactical_conditional_volatility(dt7, c(A = 1), safe = 'CASH', base = 0.5, min_history = 50, scaling = 'fixed', high_exposure = 0.2, low_exposure = 0.8)))",
    r"(result = [T.tactical_conditional_volatility(dt7, {'A': 1}, 'CASH', target=12, every='day'), T.tactical_conditional_volatility(dt7, {'A': 0.5, 'B': 0.5}, 'CASH', min_history=0, every='quarter'), T.tactical_conditional_volatility(dt7, {'A': 1}, 'CASH', base=0.5, min_history=50, scaling='fixed', high_exposure=0.2, low_exposure=0.8)])",
    r"(result = [T.tactical_conditional_volatility(dt7, SL.named("A" => 1), "CASH"; target = 12, every = "day"), T.tactical_conditional_volatility(dt7, SL.named("A" => 0.5, "B" => 0.5), "CASH"; min_history = 0, every = "quarter"), T.tactical_conditional_volatility(dt7, SL.named("A" => 1), "CASH"; base = 0.5, min_history = 50, scaling = "fixed", high_exposure = 0.2, low_exposure = 0.8)])")),
  inp = K10[c("dt7", "dt7l")])
SZ("gewichte_mischen_gleitpfad_raender", "tactical_blend mit drei Tabellen verschiedener Spalten; tactical_glidepath mit start = end, Ende vor dem ersten Tag und einer Anlage; .as_weights mit NA/Inf/negativen Werten und einer Spalte", vor = VOR, teile = list(
  blend_drei = teil(
    r"(tactical_blend(tactical_glidepath(dt7, c(A = 1), c(B = 1)), tactical_glidepath(dt7, c(C = 0.5, CASH = 0.5), c(CASH = 1)), tactical_glidepath(dt7, c(B = 1), c(A2 = 1), every = 'month'), shares = c(0.5, 0.3, 0.2)))",
    r"(result = T.tactical_blend(T.tactical_glidepath(dt7, {'A': 1}, {'B': 1}), T.tactical_glidepath(dt7, {'C': 0.5, 'CASH': 0.5}, {'CASH': 1}), T.tactical_glidepath(dt7, {'B': 1}, {'A2': 1}, every='month'), shares=[0.5, 0.3, 0.2]))",
    r"(result = T.tactical_blend(T.tactical_glidepath(dt7, SL.named("A" => 1), SL.named("B" => 1)), T.tactical_glidepath(dt7, SL.named("C" => 0.5, "CASH" => 0.5), SL.named("CASH" => 1)), T.tactical_glidepath(dt7, SL.named("B" => 1), SL.named("A2" => 1); every = "month"); shares = [0.5, 0.3, 0.2]))"),
  gp_raender = teil(
    r"(list(tactical_glidepath(dt7, c(A = 0.8, B = 0.2), c(B = 1), start = '2012-06-30', end = '2012-06-30', every = 'month'), tactical_glidepath(dt7, c(A = 1), c(B = 1), start = '2010-01-01', end = '2011-01-01', every = 'quarter'), tactical_glidepath(dt7$date, c(A = 1), c(A = 1))))",
    r"(result = [T.tactical_glidepath(dt7, {'A': 0.8, 'B': 0.2}, {'B': 1}, start='2012-06-30', end='2012-06-30', every='month'), T.tactical_glidepath(dt7, {'A': 1}, {'B': 1}, start='2010-01-01', end='2011-01-01', every='quarter'), T.tactical_glidepath(dt7['date'], {'A': 1}, {'A': 1})])",
    r"(result = [T.tactical_glidepath(dt7, SL.named("A" => 0.8, "B" => 0.2), SL.named("B" => 1); start = "2012-06-30", end_ = "2012-06-30", every = "month"), T.tactical_glidepath(dt7, SL.named("A" => 1), SL.named("B" => 1); start = "2010-01-01", end_ = "2011-01-01", every = "quarter"), T.tactical_glidepath(dt7.date, SL.named("A" => 1), SL.named("A" => 1))])"),
  asw_raender = teil(
    r"(list(SimLev:::.as_weights(dt7$date[1:4], matrix(c(1, NA, Inf, -2, 1, 1, 2, 3), 4, dimnames = list(NULL, c('a', 'b')))), SimLev:::.as_weights(dt7$date[1:3], matrix(c(2, 0.5, 7), 3, dimnames = list(NULL, 'x')))))",
    r"(result = [T._as_weights(dt7['date'][:4], pd.DataFrame(np.array([[1, 1], [simlev._r.fmt.NA_REAL, 1], [np.inf, 2], [-2, 3]]), columns=['a', 'b'])), T._as_weights(dt7['date'][:3], pd.DataFrame({'x': [2, 0.5, 7]}))])",
    r"(result = [T._as_weights(dt7.date[1:4], SL.NamedMat([1 1; SL.NA 1; Inf 2; -2 3]; colnames = ["a", "b"])), T._as_weights(dt7.date[1:3], SL.NamedMat(reshape([2, 0.5, 7], 3, 1); colnames = ["x"]))])")),
  inp = K10["dt7"])
SZ("taktik_simulation_raender", "tactical_simulation mit lag = 0, lag über dem Rest, aufgefüllten Tagen nur für einen Teil und Gewichten mit weniger Tagen", vor = VOR, teile = list(
  ts_lag0 = teil(
    r"(w <- tactical_rotation(dt7, c('A', 'B'), top = 1, safe = 'CASH'); x <- tactical_simulation(dt7, w, lag = 0); list(x$worth[c(1, 100, 400, 760)], x$cagr, x$ttwror))",
    r"(w = T.tactical_rotation(dt7, ['A', 'B'], top=1, safe='CASH'); x = T.tactical_simulation(dt7, w, lag=0); result = [np.asarray(x['worth'])[[0, 99, 399, 759]], x['cagr'], x['ttwror']])",
    r"(w = T.tactical_rotation(dt7, ["A", "B"]; top = 1, safe = "CASH"); x = T.tactical_simulation(dt7, w; lag = 0); result = Any[x["worth"][[1, 100, 400, 760]], x["cagr"], x["ttwror"]])"),
  ts_lag_gross = teil(
    r"(w <- tactical_rotation(dt7, c('A', 'B'), top = 1, safe = 'CASH'); x <- tactical_simulation(dt7, w, lag = 900); list(x$worth[c(1, 100, 400, 760)], x$cagr, x$ttwror))",
    r"(w = T.tactical_rotation(dt7, ['A', 'B'], top=1, safe='CASH'); x = T.tactical_simulation(dt7, w, lag=900); result = [np.asarray(x['worth'])[[0, 99, 399, 759]], x['cagr'], x['ttwror']])",
    r"(w = T.tactical_rotation(dt7, ["A", "B"]; top = 1, safe = "CASH"); x = T.tactical_simulation(dt7, w; lag = 900); result = Any[x["worth"][[1, 100, 400, 760]], x["cagr"], x["ttwror"]])"),
  ts_filled_teil = teil(
    r"(dk <- series_align(x = dt7w[, c('date', 'A', 'CASH')]); attr(dk, 'filled')[1:200, ] <- FALSE; w <- tactical_glidepath(dk, c(A = 1), c(CASH = 1), every = 'month'); x <- tactical_simulation(dk, w); list(x$worth[c(1, 100, 400, nrow(dk))], x$cagr, x$ttwror))",
    r"(dk = simlev.series_align(x=dt7w[['date', 'A', 'CASH']]); f = dk.attrs['filled'].copy(); f.iloc[:200, :] = False; dk.attrs['filled'] = f; w = T.tactical_glidepath(dk, {'A': 1}, {'CASH': 1}, every='month'); x = T.tactical_simulation(dk, w); result = [np.asarray(x['worth'])[[0, 99, 399, len(dk) - 1]], x['cagr'], x['ttwror']])",
    r"(dk = SL.series_align(; x = SL.RFrame("date" => dt7w.date, "A" => dt7w.A, "CASH" => dt7w.CASH)); f = SL.attrs(dk)["filled"]; for c in SL.names(f); f[c][1:200] .= false; end; w = T.tactical_glidepath(dk, SL.named("A" => 1), SL.named("CASH" => 1); every = "month"); x = T.tactical_simulation(dk, w); result = Any[x["worth"][[1, 100, 400, SL.nrow(dk)]], x["cagr"], x["ttwror"]])"),
  ts_kurz = teil(
    r"(w <- tactical_glidepath(dt7[1:500, ], c(A = 1), c(B = 1)); x <- tactical_simulation(dt7, w); list(x$worth[c(1, 100, 400, 760)], x$cagr, x$ttwror))",
    r"(w = T.tactical_glidepath(dt7.iloc[:500], {'A': 1}, {'B': 1}); x = T.tactical_simulation(dt7, w); result = [np.asarray(x['worth'])[[0, 99, 399, 759]], x['cagr'], x['ttwror']])",
    r"(w = T.tactical_glidepath(SL.rows(dt7, 1:500), SL.named("A" => 1), SL.named("B" => 1)); x = T.tactical_simulation(dt7, w); result = Any[x["worth"][[1, 100, 400, 760]], x["cagr"], x["ttwror"]])")),
  inp = K10[c("dt7", "dt7w")])
ref_done()
ref_init("tactical", gruppe = "fehler")
TB("tactical_taktik_raender", "Meldungen und Warnungen der Taktik an den Rändern: .as_weights mit Zeilensumme 0, Rotation mit negativem Kurs (inverse Volatilität), Zielvolatilität mit Gewichtszeile 0", vor = VOR, zeilen = list(
  zeile("asw_summe0",
    r"(SimLev:::.as_weights(dt7$date[1:3], matrix(c(1, 0, 2, 1, 0, 0), 3)))",
    r"(result = T._as_weights(dt7['date'][:3], np.array([[1., 1], [0, 0], [2, 0]])))",
    r"(result = T._as_weights(dt7.date[1:3], [1.0 1; 0 0; 2 0]))"),
  zeile("rot_negativ",
    r"(tactical_rotation(dt7z, c('A', 'C'), top = 1, safe = 'CASH', weighting = 'inverse_vol'))",
    r"(result = T.tactical_rotation(dt7z, ['A', 'C'], top=1, safe='CASH', weighting='inverse_vol'))",
    r"(result = T.tactical_rotation(dt7z, ["A", "C"]; top = 1, safe = "CASH", weighting = "inverse_vol"))"),
  zeile("gp_ende_vor_start",
    r"(tactical_glidepath(dt7, c(A = 1), c(B = 1), start = '2013-01-01', end = '2012-01-01'))",
    r"(result = T.tactical_glidepath(dt7, {'A': 1}, {'B': 1}, start='2013-01-01', end='2012-01-01'))",
    r"(result = T.tactical_glidepath(dt7, SL.named("A" => 1), SL.named("B" => 1); start = "2013-01-01", end_ = "2012-01-01"))")),
  inp = K10[c("dt7", "dt7z")])
ref_done()

VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; PL = namensraum('_kon_planning', '_boo_planning', '_por_planning', '_pla_planning', '_gnu_planning'))",
            jl = r"(PL = SL.Planning)")
set.seed(171); n11 <- 900
pr11 <- data.frame(date = seq.Date(as.Date("2001-01-01"), by = "day", length.out = n11))
pr11$a <- 100 * cumprod(1 + rnorm(n11, 3e-4, 0.01)); pr11$b <- 50 * cumprod(1 + rnorm(n11, 1e-4, 0.005))
pr11$a[1:45] <- NA
pg11 <- pr11[!(format(pr11$date, "%Y-%m") %in% c("2001-07", "2002-02")), ]
prs11 <- pr11[c(900:1, 3), c("date", "a", "b")][-901, ]; prs11$a[c(1, 2, 899)] <- NA
rt11 <- data.frame(date = pr11$date, a = c(NA, pr11$b[-1] / pr11$b[-n11]), b = 1.0001); rt11$a[c(10, 11)] <- NA
land11 <- function(mu, n, seed) {
  set.seed(seed)
  d <- data.frame(date = seq.Date(as.Date("1960-12-31"), by = "year", length.out = n))
  d$aktien <- 100 * cumprod(exp(rnorm(n, mu, 0.18))); d$cpi <- 100 * cumprod(exp(rnorm(n, 0.02, 0.02))); d
}
ds11 <- list(de = land11(0.05, 50, 1), us = land11(0.07, 60, 2), ch = land11(0.04, 45, 3))
set.seed(172); R11 <- sapply(c(a20 = 0.2, a100 = 1), function(a) exp(rnorm(80, 0.005 + 0.03 * a, 0.02 + 0.2 * a)))
K11 <- list(pr11 = pr11, pg11 = pg11, prs11 = prs11, rt11 = rt11, ds11 = ds11, R11 = R11)
ref_init("planning", gruppe = "gleichlauf")
SZ("planung_raender", ".period_gross mit fehlender Periode je frequency, führenden NA und einer Periode; portfolio_returns mit negativem Gewicht und einer Spalte; bootstrap_pooled mit benanntem target für die Inflation, ungleichen country_weights und periods; series_shift_return mit NA am Rand, unsortiertem Datum und Renditen mit NA; planning_goal mit Ruin, goal 0 und Beitragsvektor", vor = VOR, teile = list(
  pg_raender = teil(
    r"(c(lapply(c('year', 'quarter', 'month'), function(f) SimLev:::.period_gross(pg11, c('a', 'b'), f)), list(SimLev:::.period_gross(pr11[1:40, ], c('a', 'b'), 'quarter'))))",
    r"(result = [PL._period_gross(pg11, ['a', 'b'], f) for f in ['year', 'quarter', 'month']] + [PL._period_gross(pr11.iloc[:40], ['a', 'b'], 'quarter')])",
    r"(result = vcat([PL._period_gross(pg11, ["a", "b"], f) for f in ["year", "quarter", "month"]], [PL._period_gross(SL.rows(pr11, 1:40), ["a", "b"], "quarter")]))"),
  pr_raender = teil(
    r"(list(portfolio_returns(pr11, list(lev = c(a = 1.5, b = -0.5), nur = c(b = 1)), 'month'), portfolio_returns(pr11[, c('date', 'b')], list(x = c(b = 1)), 'quarter')))",
    r"(result = [PL.portfolio_returns(pr11, {'lev': pd.Series({'a': 1.5, 'b': -0.5}), 'nur': pd.Series({'b': 1.0})}, frequency='month'), PL.portfolio_returns(pr11[['date', 'b']], {'x': pd.Series({'b': 1.0})}, frequency='quarter')])",
    r"(result = [PL.portfolio_returns(pr11, SL.RList("lev" => SL.named("a" => 1.5, "b" => -0.5), "nur" => SL.named("b" => 1.0)); frequency = "month"), PL.portfolio_returns(SL.RFrame("date" => pr11.date, "b" => pr11.b), SL.RList("x" => SL.named("b" => 1.0)); frequency = "quarter")])"),
  bp_raender = teil(
    r"(list(bootstrap_pooled(ds11, 'aktien', inflation = 'cpi', target = c(aktien = 5, cpi = 2), n = 15, years = 12, seed = 3), bootstrap_pooled(ds11, 'aktien', country_weights = c(de = 0.6, us = 0.3, ch = 0.1), n = 10, years = 8, seed = 4), bootstrap_pooled(ds11, 'aktien', n = 8, periods = 7, seed = 5)))",
    r"(result = [PL.bootstrap_pooled(ds11, 'aktien', inflation='cpi', target={'aktien': 5, 'cpi': 2}, n=15, years=12, seed=3), PL.bootstrap_pooled(ds11, 'aktien', country_weights={'de': 0.6, 'us': 0.3, 'ch': 0.1}, n=10, years=8, seed=4), PL.bootstrap_pooled(ds11, 'aktien', n=8, periods=7, seed=5)])",
    r"(result = [PL.bootstrap_pooled(ds11, "aktien"; inflation = "cpi", target = SL.named("aktien" => 5, "cpi" => 2), n = 15, years = 12, seed = 3), PL.bootstrap_pooled(ds11, "aktien"; country_weights = SL.named("de" => 0.6, "us" => 0.3, "ch" => 0.1), n = 10, years = 8, seed = 4), PL.bootstrap_pooled(ds11, "aktien"; n = 8, periods = 7, seed = 5)])"),
  ssr_raender = teil(
    r"(x1 <- series_shift_return(prs11, c('a', 'b'), c(a = 2, b = 1), type = 'prices'); x2 <- series_shift_return(rt11, 'a', 3); list(x1, attr(x1, 'shift'), x2, attr(x2, 'shift')))",
    r"(x1 = PL.series_shift_return(prs11, ['a', 'b'], {'a': 2, 'b': 1}, type='prices'); x2 = PL.series_shift_return(rt11, 'a', 3)
result = [x1, x1.attrs['shift'], x2, x2.attrs['shift']])",
    r"(x1 = PL.series_shift_return(prs11, ["a", "b"], SL.named("a" => 2, "b" => 1); type = "prices"); x2 = PL.series_shift_return(rt11, "a", 3)
result = Any[x1, SL.attrs(x1)["shift"], x2, SL.attrs(x2)["shift"]])"),
  goal_raender = teil(
    r"(list(planning_goal(R11, start_value = 1000, goal = 5000, horizon = 5, contributions = c(-400, -400, -400, 0, 0), n_grid = 21, n_sim = 200, seed = 2), planning_goal(R11, start_value = 100, goal = 0, horizon = 3, n_grid = 11, n_sim = 100, seed = 3), planning_goal(R11, start_value = 1000, goal = 2000, horizon = 4, contributions = c(100, 200, 0, 300), n_grid = 31, n_sim = 150, seed = 4)))",
    r"(result = [PL.planning_goal(R11, start_value=1000, goal=5000, horizon=5, contributions=[-400, -400, -400, 0, 0], n_grid=21, n_sim=200, seed=2), PL.planning_goal(R11, start_value=100, goal=0, horizon=3, n_grid=11, n_sim=100, seed=3), PL.planning_goal(R11, start_value=1000, goal=2000, horizon=4, contributions=[100, 200, 0, 300], n_grid=31, n_sim=150, seed=4)])",
    r"(result = [PL.planning_goal(R11, 1000, 5000, 5; contributions = [-400, -400, -400, 0, 0], n_grid = 21, n_sim = 200, seed = 2), PL.planning_goal(R11, 100, 0, 3; n_grid = 11, n_sim = 100, seed = 3), PL.planning_goal(R11, 1000, 2000, 4; contributions = [100, 200, 0, 300], n_grid = 31, n_sim = 150, seed = 4)])")),
  inp = K11)
ref_done()

VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; SC = namensraum('_por_scenarios', '_abh_scenarios', '_sze_scenarios'))",
            jl = r"(SC = SL.Scenarios)")
set.seed(173); n12 <- 260
f12 <- rnorm(n12)
dsc <- data.frame(date = as.Date("2015-01-02") + 7 * (0:(n12 - 1)))
dsc$a <- 100 * cumprod(1 + 0.02 * (0.7 * f12 + 0.7 * rnorm(n12))); dsc$b <- 100 * cumprod(1 + 0.015 * (0.6 * f12 + 0.8 * rnorm(n12)))
dsc$c <- 100 * cumprod(1 + 0.01 * rnorm(n12))
dsc$z <- dsc$a * (1 + 1e-9 * rnorm(n12))
X12 <- data.frame(a = rnorm(300, 0.2, 2), b = rnorm(300, 0.05, 0.5), k = 0.3); X12$b <- X12$b - 0.2 * X12$a
set.seed(174); nd <- 900
dc12 <- data.frame(date = seq.Date(as.Date("2006-06-01"), by = "day", length.out = nd))
dc12$aktien <- 100 * cumprod(1 + rnorm(nd, -4e-4, 0.012)); dc12$anleihen <- 100 * cumprod(1 + rnorm(nd, 1e-4, 0.003))
dc12$aktien[1:40] <- NA
kr12 <- data.frame(crisis = c("Anfang", "Ende", "Lang"), start = as.Date(c("2006-06-10", "2008-09-01", "2007-01-01")),
                   end = as.Date(c("2006-08-01", "2008-11-16", "2007-06-30")))
K12 <- list(dsc = dsc, X12 = X12, dc12 = dc12, kr12 = kr12)
ref_init("scenarios", gruppe = "gleichlauf")
SZ("szenarien_raender", "scenario_entropy_pooling mit view_cor, view_rank, view_prob als Funktion und konstanter Spalte; scenario_risk mit ungleichen Wahrscheinlichkeiten, alpha auf einer Stufe und Gewicht 0; scenario_crisis mit rebalance am Datenende, Gewicht 0 mit NA am Start, ohne Erholung; scenario_copula mit mehreren Bändern (t), einem Band (Gauß) und Eigenwertkorrektur", vor = VOR, teile = list(
  ep_cor_rank = teil(
    r"(list(scenario_entropy_pooling(X12, c('a', 'b'), list(view_cor('a', 'b', 0.3))), scenario_entropy_pooling(X12, c('a', 'b'), list(view_rank(c('b', 'a')))), scenario_entropy_pooling(X12, c('a', 'b', 'k'), list(view_mean('a', 0.5), view_cor('a', 'b', -0.5, '>=')))))",
    r"(result = [SC.scenario_entropy_pooling(X12, ['a', 'b'], [SC.view_cor('a', 'b', 0.3)]), SC.scenario_entropy_pooling(X12, ['a', 'b'], [SC.view_rank(['b', 'a'])]), SC.scenario_entropy_pooling(X12, ['a', 'b', 'k'], [SC.view_mean('a', 0.5), SC.view_cor('a', 'b', -0.5, op='>=')])])",
    r"(result = [SC.scenario_entropy_pooling(X12, ["a", "b"], [SC.view_cor("a", "b", 0.3)]), SC.scenario_entropy_pooling(X12, ["a", "b"], [SC.view_rank(["b", "a"])]), SC.scenario_entropy_pooling(X12, ["a", "b", "k"], [SC.view_mean("a", 0.5), SC.view_cor("a", "b", -0.5, ">=")])])"),
  ep_prob_fun = teil(
    r"(scenario_entropy_pooling(X12, c('a', 'b'), list(view_prob(function(x) x$a > 1 & x$b < 0, 0.3))))",
    r"(result = SC.scenario_entropy_pooling(X12, ['a', 'b'], [SC.view_prob(lambda x: (x['a'] > 1) & (x['b'] < 0), 0.3)]))",
    r"(result = SC.scenario_entropy_pooling(X12, ["a", "b"], [SC.view_prob(x -> (x["a"] .> 1) .& (x["b"] .< 0), 0.3)]))"),
  risk_raender = teil(
    r"(ep <- scenario_entropy_pooling(X12, c('a', 'b'), list(view_mean('a', -0.4))); eq <- scenario_entropy_pooling(X12[1:200, ], c('a', 'b'), list()); list(scenario_risk(ep, c(a = 0.7, b = 0.3), alpha = 0.1), scenario_risk(eq, c(a = 1), alpha = 0.05), scenario_risk(eq, c(a = 0, b = 1), alpha = 0.25), scenario_risk(eq, c(a = 0, b = 0), alpha = 0.1)))",
    r"(ep = SC.scenario_entropy_pooling(X12, ['a', 'b'], [SC.view_mean('a', -0.4)]); eq = SC.scenario_entropy_pooling(X12.iloc[:200], ['a', 'b'], [])
result = [SC.scenario_risk(ep, {'a': 0.7, 'b': 0.3}, alpha=0.1), SC.scenario_risk(eq, {'a': 1}, alpha=0.05), SC.scenario_risk(eq, {'a': 0, 'b': 1}, alpha=0.25), SC.scenario_risk(eq, {'a': 0, 'b': 0}, alpha=0.1)])",
    r"(ep = SC.scenario_entropy_pooling(X12, ["a", "b"], [SC.view_mean("a", -0.4)]); eq = SC.scenario_entropy_pooling(SL.rows(X12, 1:200), ["a", "b"], [])
result = [SC.scenario_risk(ep, SL.named("a" => 0.7, "b" => 0.3); alpha = 0.1), SC.scenario_risk(eq, SL.named("a" => 1); alpha = 0.05), SC.scenario_risk(eq, SL.named("a" => 0, "b" => 1); alpha = 0.25), SC.scenario_risk(eq, SL.named("a" => 0, "b" => 0); alpha = 0.1)])"),
  crisis_raender = teil(
    r"(list(scenario_crisis(dc12, c(aktien = 0.6, anleihen = 0.4), kr12, rebalance = TRUE), scenario_crisis(dc12, c(aktien = 0, anleihen = 1), kr12), scenario_crisis(dc12, c(aktien = 1), kr12[3, ])))",
    r"(result = [SC.scenario_crisis(dc12, {'aktien': 0.6, 'anleihen': 0.4}, crises=kr12, rebalance=True), SC.scenario_crisis(dc12, {'aktien': 0, 'anleihen': 1}, crises=kr12), SC.scenario_crisis(dc12, {'aktien': 1}, crises=kr12.iloc[2:3])])",
    r"(result = [SC.scenario_crisis(dc12, (aktien = 0.6, anleihen = 0.4), kr12; rebalance = true), SC.scenario_crisis(dc12, (aktien = 0, anleihen = 1), kr12), SC.scenario_crisis(dc12, (aktien = 1,), SL.rows(kr12, 3:3))])"),
  cs_baender = teil(
    r"(list(scenario_copula(dsc, c('a', 'b', 'c'), n = 150, stress = list(a = c(0, 0.2), b = c(0, 0.3)), seed = 5), scenario_copula(dsc, c('a', 'b', 'c'), n = 120, family = 'gaussian', stress = list(c = c(0.4, 0.6)), seed = 6), scenario_copula(dsc, c('a', 'z', 'b'), n = 80, seed = 7)))",
    r"(result = [SC.scenario_copula(dsc, ['a', 'b', 'c'], n=150, stress={'a': [0, 0.2], 'b': [0, 0.3]}, seed=5), SC.scenario_copula(dsc, ['a', 'b', 'c'], n=120, family='gaussian', stress={'c': [0.4, 0.6]}, seed=6), SC.scenario_copula(dsc, ['a', 'z', 'b'], n=80, seed=7)])",
    r"(result = [SC.scenario_copula(dsc, ["a", "b", "c"]; n = 150, stress = (a = [0, 0.2], b = [0, 0.3]), seed = 5), SC.scenario_copula(dsc, ["a", "b", "c"]; n = 120, family = "gaussian", stress = (c = [0.4, 0.6],), seed = 6), SC.scenario_copula(dsc, ["a", "z", "b"]; n = 80, seed = 7)])")),
  inp = K12)
ref_done()
ref_init("scenarios", gruppe = "fehler")
TB("szenarien_raender_meldungen", "scenario_entropy_pooling mit unerfüllbarer Sicht und Varianz 0", vor = VOR, zeilen = list(
  zeile("ep_unerfuellbar",
    r"(scenario_entropy_pooling(X12, c('a', 'b'), list(view_mean('a', 50))))",
    r"(result = SC.scenario_entropy_pooling(X12, ['a', 'b'], [SC.view_mean('a', 50)]))",
    r"(result = SC.scenario_entropy_pooling(X12, ["a", "b"], [SC.view_mean("a", 50)]))"),
  zeile("ep_varianz0",
    r"(scenario_entropy_pooling(X12, c('a', 'k'), list(view_vol('k', 1))))",
    r"(result = SC.scenario_entropy_pooling(X12, ['a', 'k'], [SC.view_vol('k', 1)]))",
    r"(result = SC.scenario_entropy_pooling(X12, ["a", "k"], [SC.view_vol("k", 1)]))")),
  inp = K12["X12"])
ref_done()

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# planning_goal an den Rändern von Raster und Simulation (seit 1.7.0; Erwartung mit dem Stand vor dem Umzug von Raster
# und Vorwärtssimulation in den gemeinsamen Kern erzeugt). Eigene Zufallsfolge (set.seed).
# ════════════════════════════════════════════════════════════════════════════════════════════════════
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; PL = namensraum('_kon_planning', '_boo_planning', '_por_planning', '_pla_planning', '_gnu_planning'))",
            jl = r"(PL = SL.Planning)")
set.seed(197); G16 <- matrix(exp(rnorm(40, 0.05, 0.15)), 20, 2)
ref_init("planning", gruppe = "gleichlauf")
SZ("zielplanung_raender_kern", "planning_goal mit einem Kandidaten, n_grid = 2 und n_sim = 1; Ruin in der ersten Periode; Ziel unter dem Start", vor = VOR, teile = list(
  go_raender = teil(
    r"(list(planning_goal(G16[, 1, drop = FALSE], 1000, 1500, 3, n_grid = 2, n_sim = 1, seed = 1), planning_goal(G16, 1000, 1500, 2, contributions = c(-2000, 0), n_grid = 5, n_sim = 7, seed = 2), planning_goal(G16, 1000, 400, 4, contributions = -100, n_grid = 9, n_sim = 50, seed = 3)))",
    r"(result = [PL.planning_goal(G16[:, :1], 1000, 1500, 3, n_grid=2, n_sim=1, seed=1), PL.planning_goal(G16, 1000, 1500, 2, contributions=[-2000, 0], n_grid=5, n_sim=7, seed=2), PL.planning_goal(G16, 1000, 400, 4, contributions=-100, n_grid=9, n_sim=50, seed=3)])",
    r"(result = [PL.planning_goal(G16[:, 1:1], 1000, 1500, 3; n_grid = 2, n_sim = 1, seed = 1), PL.planning_goal(G16, 1000, 1500, 2; contributions = [-2000, 0], n_grid = 5, n_sim = 7, seed = 2), PL.planning_goal(G16, 1000, 400, 4; contributions = -100, n_grid = 9, n_sim = 50, seed = 3)])")),
  inp = list(G16 = G16))
ref_done()

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Szenario-Kennzahlen an den Rändern: scenario_risk mit alpha nahe 1, scenario_crisis mit Fenster aus
# zwei Zeilen und Krise vor Datenbeginn (seit 1.7.0; Erwartung mit dem Stand vor dem Umzug der Rechnungen in den
# gemeinsamen Kern erzeugt). Eigene Zufallsfolge (set.seed).
# ════════════════════════════════════════════════════════════════════════════════════════════════════
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; SC = namensraum('_por_scenarios', '_abh_scenarios', '_sze_scenarios'))",
            jl = r"(SC = SL.Scenarios)")
set.seed(197)
X19 <- data.frame(a = rnorm(120, 0.1, 2), b = rnorm(120, 0, 1))
kr19 <- data.frame(crisis = c("Vorher", "Kurz", "Mitte"), start = as.Date(c("1990-01-01", "2007-03-01", "2007-05-10")),
                   end = as.Date(c("1991-01-01", "2007-03-02", "2007-11-20")))
K19 <- list(X19 = X19, dc12 = dc12, kr19 = kr19)
ref_init("scenarios", gruppe = "gleichlauf")
SZ("szenario_kennzahlen_raender", "scenario_risk mit alpha nahe 1 und 0,5; scenario_crisis mit Fenster aus zwei Zeilen, Krise vor Datenbeginn, mit und ohne rebalance", vor = VOR, teile = list(
  risk_alpha = teil(
    r"(eq <- scenario_entropy_pooling(X19, c('a', 'b'), list()); list(scenario_risk(eq, c(a = 0.5, b = 0.5), alpha = 0.99), scenario_risk(eq, c(b = 1), alpha = 0.5)))",
    r"(eq = SC.scenario_entropy_pooling(X19, ['a', 'b'], [])
result = [SC.scenario_risk(eq, {'a': 0.5, 'b': 0.5}, alpha=0.99), SC.scenario_risk(eq, {'b': 1.0}, alpha=0.5)])",
    r"(eq = SC.scenario_entropy_pooling(X19, ["a", "b"], [])
result = [SC.scenario_risk(eq, SL.named("a" => 0.5, "b" => 0.5); alpha = 0.99), SC.scenario_risk(eq, SL.named("b" => 1.0); alpha = 0.5)])"),
  crisis_kurz = teil(
    r"(list(scenario_crisis(dc12, c(aktien = 0.5, anleihen = 0.5), kr19, rebalance = TRUE), scenario_crisis(dc12, c(aktien = 2, anleihen = -1), kr19)))",
    r"(result = [SC.scenario_crisis(dc12, {'aktien': 0.5, 'anleihen': 0.5}, crises=kr19, rebalance=True), SC.scenario_crisis(dc12, {'aktien': 2, 'anleihen': -1}, crises=kr19)])",
    r"(result = [SC.scenario_crisis(dc12, (aktien = 0.5, anleihen = 0.5), kr19; rebalance = true), SC.scenario_crisis(dc12, (aktien = 2, anleihen = -1), kr19)])")),
  inp = K19)
ref_done()

# ═══════════════════════════════════════════════════════════════════════════════════════════════════
# scenario_copula (elliptischer Weg) an den Rändern: mehrere Bänder ohne Rest (t und Gauß), eine Anlage, Band am
# äußersten Rand (unendliches Quantil), Anlage ohne Schwankung, ungültiger Startwert nach Hinweis (seit 1.7.0;
# Erwartung mit dem Stand vor dem Umzug von Anpassung, Ziehung und Rändern in den gemeinsamen Kern erzeugt). Eigene
# Zufallsfolge (set.seed).
# ═══════════════════════════════════════════════════════════════════════════════════════════════════
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; SC = namensraum('_por_scenarios', '_abh_scenarios', '_sze_scenarios'))",
            jl = r"(SC = SL.Scenarios)")
set.seed(198)
X20 <- data.frame(a = rnorm(60), b = rnorm(60), c = rnorm(60)); X20$b <- X20$b + 0.5 * X20$a
X20k <- X20[, c("a", "b")]; X20k$b <- 2
K20 <- list(dsc = dsc, X20 = X20, X20k = X20k)
ref_init("scenarios", gruppe = "gleichlauf")
SZ("copula_kern_raender", "scenario_copula mit mehreren Bändern ohne Rest (t, Gauß), einer Anlage mit und ohne Band und einem Band am äußersten Rand", vor = VOR, teile = list(
  cs_ohne_rest = teil(
    r"(list(scenario_copula(dsc, c('a', 'b'), n = 120, stress = list(a = c(0, 0.5), b = c(0.2, 0.9)), seed = 11), scenario_copula(dsc, c('a', 'b', 'c'), n = 100, family = 'gaussian', stress = list(c = c(0.3, 0.8), a = c(0.1, 0.7), b = c(0, 0.6)), seed = 12)))",
    r"(result = [SC.scenario_copula(dsc, ['a', 'b'], n=120, stress={'a': [0, 0.5], 'b': [0.2, 0.9]}, seed=11), SC.scenario_copula(dsc, ['a', 'b', 'c'], n=100, family='gaussian', stress={'c': [0.3, 0.8], 'a': [0.1, 0.7], 'b': [0, 0.6]}, seed=12)])",
    r"(result = [SC.scenario_copula(dsc, ["a", "b"]; n = 120, stress = (a = [0, 0.5], b = [0.2, 0.9]), seed = 11), SC.scenario_copula(dsc, ["a", "b", "c"]; n = 100, family = "gaussian", stress = (c = [0.3, 0.8], a = [0.1, 0.7], b = [0, 0.6]), seed = 12)])"),
  cs_eine_anlage = teil(
    r"(list(scenario_copula(dsc, c('a'), n = 50, seed = 13), scenario_copula(dsc, c('c'), n = 40, family = 'gaussian', stress = list(c = c(0, 0.2)), seed = 14)))",
    r"(result = [SC.scenario_copula(dsc, ['a'], n=50, seed=13), SC.scenario_copula(dsc, ['c'], n=40, family='gaussian', stress={'c': [0, 0.2]}, seed=14)])",
    r"(result = [SC.scenario_copula(dsc, ["a"]; n = 50, seed = 13), SC.scenario_copula(dsc, ["c"]; n = 40, family = "gaussian", stress = (c = [0, 0.2],), seed = 14)])"),
  cs_randband = teil(
    r"(scenario_copula(X20, c('a', 'b'), n = 60, stress = list(a = c(1 - 1e-15, 1)), seed = 1))",
    r"(result = SC.scenario_copula(X20, ['a', 'b'], n=60, stress={'a': [1 - 1e-15, 1]}, seed=1))",
    r"(result = SC.scenario_copula(X20, ["a", "b"]; n = 60, stress = (a = [1 - 1e-15, 1],), seed = 1))")),
  inp = K20)
ref_done()
ref_init("scenarios", gruppe = "fehler")
TB("copula_kern_meldungen", "scenario_copula mit einer Anlage ohne Schwankung und mit ungültigem Startwert nach dem Randhinweis", vor = VOR, zeilen = list(
  zeile("cs_konstant",
    r"(scenario_copula(X20k, c('a', 'b'), n = 20, seed = 1))",
    r"(result = SC.scenario_copula(X20k, ['a', 'b'], n=20, seed=1))",
    r"(result = SC.scenario_copula(X20k, ["a", "b"]; n = 20, seed = 1))"),
  zeile("cs_seed_nach_hinweis",
    r"(scenario_copula(X20, c('a', 'b'), n = 20, stress = list(a = c(0, 0.01)), seed = 1.5))",
    r"(result = SC.scenario_copula(X20, ['a', 'b'], n=20, stress={'a': [0, 0.01]}, seed=1.5))",
    r"(result = SC.scenario_copula(X20, ["a", "b"]; n = 20, stress = (a = [0, 0.01],), seed = 1.5))")),
  inp = K20[c("X20", "X20k")])
ref_done()

# ══════════════════════════════════════════════════════════════════════════════════
# scenario_entropy_pooling an den Rändern des Rechenteils: Prior mit Nullen und ganzzahlig, eine Anlage, view_cor mit
# eigener Streuung, Rangfolge über drei Spalten, Annahme auf einer Zusatzspalte und auf einem Zustand, Anlage ohne
# Schwankung allein, Varianz unter dem kleinsten Normalwert (Warnung von cov2cor), nicht endliche Zeilen (Abbruch des
# Optimierers) (seit 1.7.0; Erwartung mit dem Stand vor dem Umzug des Rechenteils in den gemeinsamen Kern erzeugt).
# Eigene Zufallsfolge (set.seed).
# ══════════════════════════════════════════════════════════════════════════════════
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; SC = namensraum('_por_scenarios', '_abh_scenarios', '_sze_scenarios'))",
            jl = r"(SC = SL.Scenarios)")
set.seed(199)
X21 <- data.frame(a = rnorm(80, 0.2, 2), b = rnorm(80, 0.05, 0.5), c = rnorm(80, 0.1, 1), s = 2 + cumsum(rnorm(80, 0, 0.1)),
                  x = rnorm(80))
X21$b <- X21$b + 0.1 * X21$a
pr0 <- runif(80); pr0[seq(2, 80, 2)] <- 0
pri <- seq_len(80)
X21k <- data.frame(a = rep(1.5, 30))
X21t <- data.frame(a = rnorm(50) * 1e-160, b = rnorm(50))
X21n <- X21; X21n$x[7] <- NA
K21 <- list(X21 = X21, pr0 = pr0, pri = pri, X21k = X21k, X21t = X21t, X21n = X21n)
ref_init("scenarios", gruppe = "gleichlauf")
SZ("ep_kern_raender", "scenario_entropy_pooling mit Prior mit Nullen und ganzzahlig, einer Anlage, view_cor mit eigener Streuung, Rangfolge über drei Spalten, Annahmen auf Zusatzspalte und Zustand, Anlage ohne Schwankung allein", vor = VOR, teile = list(
  ep_prior = teil(
    r"(list(scenario_entropy_pooling(X21, c('a', 'b'), list(view_mean('a', 0.3)), prior = pr0), scenario_entropy_pooling(X21, c('a', 'b'), list(view_mean('b', 0.1)), prior = pri)))",
    r"(result = [SC.scenario_entropy_pooling(X21, ['a', 'b'], [SC.view_mean('a', 0.3)], prior=pr0), SC.scenario_entropy_pooling(X21, ['a', 'b'], [SC.view_mean('b', 0.1)], prior=pri)])",
    r"(result = [SC.scenario_entropy_pooling(X21, ["a", "b"], [SC.view_mean("a", 0.3)]; prior = pr0), SC.scenario_entropy_pooling(X21, ["a", "b"], [SC.view_mean("b", 0.1)]; prior = pri)])"),
  ep_annahmen = teil(
    r"(list(scenario_entropy_pooling(X21, 'a', list(view_vol('a', 0.8, '<='), view_prob('a > 0', 0.6))), scenario_entropy_pooling(X21, c('a', 'b', 'c'), list(view_vol('a', 1.2), view_cor('a', 'b', 0.5), view_mean('b', 0, '>='))), scenario_entropy_pooling(X21, c('a', 'b', 'c'), list(view_rank(c('c', 'a', 'b')), view_prob('a < 0', 0.3, '<=')))))",
    r"(result = [SC.scenario_entropy_pooling(X21, ['a'], [SC.view_vol('a', 0.8, op='<='), SC.view_prob('a > 0', 0.6)]), SC.scenario_entropy_pooling(X21, ['a', 'b', 'c'], [SC.view_vol('a', 1.2), SC.view_cor('a', 'b', 0.5), SC.view_mean('b', 0, op='>=')]), SC.scenario_entropy_pooling(X21, ['a', 'b', 'c'], [SC.view_rank(['c', 'a', 'b']), SC.view_prob('a < 0', 0.3, op='<=')])])",
    r"(result = [SC.scenario_entropy_pooling(X21, ["a"], [SC.view_vol("a", 0.8, "<="), SC.view_prob("a > 0", 0.6)]), SC.scenario_entropy_pooling(X21, ["a", "b", "c"], [SC.view_vol("a", 1.2), SC.view_cor("a", "b", 0.5), SC.view_mean("b", 0, ">=")]), SC.scenario_entropy_pooling(X21, ["a", "b", "c"], [SC.view_rank(["c", "a", "b"]), SC.view_prob("a < 0", 0.3, "<=")])])"),
  ep_spalten = teil(
    r"(list(scenario_entropy_pooling(X21, c('a', 'b'), list(view_mean('x', 0.2))), scenario_entropy_pooling(X21, c('a', 'b'), list(view_mean('s', 1), view_cor('a', 's', -0.2)), states = 's'), scenario_entropy_pooling(X21k, 'a', list())))",
    r"(result = [SC.scenario_entropy_pooling(X21, ['a', 'b'], [SC.view_mean('x', 0.2)]), SC.scenario_entropy_pooling(X21, ['a', 'b'], [SC.view_mean('s', 1), SC.view_cor('a', 's', -0.2)], states=['s']), SC.scenario_entropy_pooling(X21k, ['a'], [])])",
    r"(result = [SC.scenario_entropy_pooling(X21, ["a", "b"], [SC.view_mean("x", 0.2)]), SC.scenario_entropy_pooling(X21, ["a", "b"], [SC.view_mean("s", 1), SC.view_cor("a", "s", -0.2)]; states = ["s"]), SC.scenario_entropy_pooling(X21k, ["a"], [])])")),
  inp = K21[c("X21", "pr0", "pri", "X21k")])
ref_done()
ref_init("scenarios", gruppe = "fehler")
TB("ep_kern_meldungen", "scenario_entropy_pooling mit Varianz unter dem kleinsten Normalwert und mit nicht endlichen Zeilen", vor = VOR, zeilen = list(
  zeile("ep_winzig",
    r"(scenario_entropy_pooling(X21t, c('a', 'b'), list(view_mean('b', 0.1))))",
    r"(result = SC.scenario_entropy_pooling(X21t, ['a', 'b'], [SC.view_mean('b', 0.1)]))",
    r"(result = SC.scenario_entropy_pooling(X21t, ["a", "b"], [SC.view_mean("b", 0.1)]))"),
  zeile("ep_zusatz_na",
    r"(scenario_entropy_pooling(X21n, c('a', 'b'), list(view_mean('x', 0.2))))",
    r"(result = SC.scenario_entropy_pooling(X21n, ['a', 'b'], [SC.view_mean('x', 0.2)]))",
    r"(result = SC.scenario_entropy_pooling(X21n, ["a", "b"], [SC.view_mean("x", 0.2)]))"),
  zeile("ep_prob_na",
    r"(scenario_entropy_pooling(X21, c('a', 'b'), list(view_prob(function(x) ifelse(x$a > 0, NA, 1), 0.5))))",
    r"(import numpy as np
result = SC.scenario_entropy_pooling(X21, ['a', 'b'], [SC.view_prob(lambda x: np.where(x['a'] > 0, np.nan, 1.0), 0.5)]))",
    r"(result = SC.scenario_entropy_pooling(X21, ["a", "b"], [SC.view_prob(x -> [v > 0 ? NaN : 1.0 for v in x["a"]], 0.5)]))")),
  inp = K21[c("X21", "X21t", "X21n")])
ref_done()

# ══════════════════════════════════════════════════════════════════════════════════════
# Taktik an den Rändern des Rechenteils: Gewichtszeilen mit Summe 0 im Risikoteil (.risk_vol, beide
# Volatilitätssteuerungen), eine Gewichtszelle NaN, Rotation ohne Termin (seit 1.7.0; Erwartung mit dem Stand vor dem
# Umzug der Rechnungen in den gemeinsamen Kern erzeugt). Keine Zufallszahlen (Daten dt7).
# ══════════════════════════════════════════════════════════════════════════════════════
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; T = namensraum('_ind_tactical', '_tak_tactical', '_pz_tak', '_por_tactical', '_pz_por')
import numpy as np, pandas as pd, math)",
            jl = r"(T = SL.Tactical)")
ref_init("tactical", gruppe = "gleichlauf")
SZ("taktik_kern_raender", ".risk_vol und Volatilitätssteuerung mit Gewichtszeilen der Summe 0 im Risikoteil und mit einer NaN-Gewichtszelle", vor = VOR, teile = list(
  rv_summe0 = teil(
    r"(w <- tactical_glidepath(dt7, c(CASH = 1), c(A = 0.6, B = 0.4), every = 'quarter'); rv <- SimLev:::.risk_vol(dt7, w, 'CASH', 63L, NULL); list(rv$vol, rv$vol_move, rv$ppy, rv$rs, rv$pr, attr(tactical_target_volatility(dt7, w, safe = 'CASH'), 'exposure'), attr(tactical_conditional_volatility(dt7, w, safe = 'CASH', min_history = 0.5), 'exposure')))",
    r"(w = T.tactical_glidepath(dt7, {'CASH': 1}, {'A': 0.6, 'B': 0.4}, every='quarter'); rv = T._risk_vol(dt7, w, 'CASH', 63, None); result = [rv['vol'], rv['vol_move'], rv['ppy'], rv['rs'], rv['pr'], T.tactical_target_volatility(dt7, w, 'CASH').attrs['exposure'], T.tactical_conditional_volatility(dt7, w, 'CASH', min_history=0.5).attrs['exposure']])",
    r"(w = T.tactical_glidepath(dt7, SL.named("CASH" => 1), SL.named("A" => 0.6, "B" => 0.4); every = "quarter"); rv = T._risk_vol(dt7, w, "CASH", 63, nothing); result = Any[rv.vol, rv.vol_move, rv.ppy, rv.rs, rv.pr, SL.attrs(T.tactical_target_volatility(dt7, w, "CASH"))["exposure"], SL.attrs(T.tactical_conditional_volatility(dt7, w, "CASH"; min_history = 0.5))["exposure"]])"),
  rv_nan = teil(
    r"(w <- tactical_glidepath(dt7, c(A = 0.5, B = 0.5), c(A = 0.5, B = 0.5)); w$A[300] <- NaN; rv <- SimLev:::.risk_vol(dt7, w, 'CASH', 63L, NULL); list(rv$vol, rv$vol_move, rv$ppy, sum(rv$move, na.rm = TRUE)))",
    r"(w = T.tactical_glidepath(dt7, {'A': 0.5, 'B': 0.5}, {'A': 0.5, 'B': 0.5}); w.loc[299, 'A'] = np.nan; rv = T._risk_vol(dt7, w, 'CASH', 63, None); result = [rv['vol'], rv['vol_move'], rv['ppy'], int(np.sum(rv['move']))])",
    r"(w = T.tactical_glidepath(dt7, SL.named("A" => 0.5, "B" => 0.5), SL.named("A" => 0.5, "B" => 0.5)); w["A"][300] = NaN; rv = T._risk_vol(dt7, w, "CASH", 63, nothing); result = Any[rv.vol, rv.vol_move, rv.ppy, count(isequal(true), rv.move)])")),
  inp = K10[c("dt7")])
ref_done()
ref_init("tactical", gruppe = "fehler")
TB("taktik_kern_meldungen", "Meldungen der Taktik an den Rändern des Rechenteils: Rotation ohne Termin, NaN-Gewichtszelle in der Zielvolatilität", vor = VOR, zeilen = list(
  zeile("rot_keine_termine",
    r"(tactical_rotation(dt7[1:20, ], c('A', 'B'), safe = 'CASH', lookbacks = 12))",
    r"(result = T.tactical_rotation(dt7.iloc[:20], ['A', 'B'], safe='CASH', lookbacks=[12]))",
    r"(result = T.tactical_rotation(SL.rows(dt7, 1:20), ["A", "B"]; safe = "CASH", lookbacks = [12]))"),
  zeile("tv_nan_gewicht",
    r"(w <- tactical_glidepath(dt7, c(A = 0.5, B = 0.5), c(A = 0.5, B = 0.5)); w$A[300] <- NaN; attr(tactical_target_volatility(dt7, w, safe = 'CASH'), 'exposure'))",
    r"(w = T.tactical_glidepath(dt7, {'A': 0.5, 'B': 0.5}, {'A': 0.5, 'B': 0.5}); w.loc[299, 'A'] = np.nan; result = T.tactical_target_volatility(dt7, w, 'CASH').attrs['exposure'])",
    r"(w = T.tactical_glidepath(dt7, SL.named("A" => 0.5, "B" => 0.5), SL.named("A" => 0.5, "B" => 0.5)); w["A"][300] = NaN; result = SL.attrs(T.tactical_target_volatility(dt7, w, "CASH"))["exposure"])")),
  inp = K10[c("dt7")])
ref_done()

ref_schreiben()
