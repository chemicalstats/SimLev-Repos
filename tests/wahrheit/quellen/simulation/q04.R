.arg <- commandArgs(TRUE); .libPaths(c(.arg[1], .libPaths())); .hier <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); suppressMessages(library(SimLev)); source(file.path(.hier, "..", "gemein", "gen.R"))
S <- asNamespace("SimLev"); q <- function(e) suppressWarnings(suppressMessages(e))
# (1) Signal 0/1: Vorlage aus Seed s, Lauf mit Kursen und Signalen aus Seed s+100
sig <- function(df, k) { for (j in seq_len(k)) { m <- stats::filter(df[[j + 1L]], rep(1 / 50, 50), sides = 1); b <- !is.na(m) & df[[j + 1L]] > m; df[[paste0("b", j)]] <- as.numeric(b); df[[paste0("s", j)]] <- as.numeric(!b) }; df }
for (k in c(1L, 5L)) for (s in c(3L, 8L)) {
  l <- lapply(seq_len(k), function(j) asset_config(share = 1 / k, trading = "signal", signal_buy = paste0("b", j), signal_sell = paste0("s", j))); names(l) <- paste0("A", seq_len(k)); st <- do.call(create_strategy, l)
  a <- list(costs = sim_costs(order_fee = 1)); df <- sig(mkdata(2520L, k, seed = s), k); df2 <- sig(mkdata(2520L, k, seed = s + 100L), k)
  ref <- q(do.call(simulation, c(list(data = df2, strategy = st), a))); own <- S$.sim_study(); for (i in 1:3) r <- q(S$.sim_call(df, st, a))
  rp <- q(S$.sim_prep_run(S$.sim_study_env$prep[[1]], df2)); S$.sim_study_end(own)
  cat("signal01", k, s, if (is.list(rp)) identical(unclass(rp)[setdiff(names(rp), "call")], unclass(ref)[setdiff(names(ref), "call")]) else "Rueckfall", "\n")
}
# (2) Gewinn je Verkauf ohne Steuer: zwei Anlagen, Rebalancing monatlich, 5 Jahre
df <- mkdata(1260L, 2L, seed = 9); st <- mkstrat(2)
r0 <- q(simulation(df, st, rebalance = rebalance_plan(span = 1, unit = "month")))
r1 <- q(simulation(df, st, rebalance = rebalance_plan(span = 1, unit = "month"), tax = tax_profile(sparer_pauschbetrag = 0)))
f <- function(r, a) { s <- r$trades[[a]]$sells; cat(" Felder:", paste(names(s[[1]]), collapse = ","), "\n"); for (e in s[c(1, 2, length(s))]) cat("  ", format(e$event_date), sprintf("%.6f", e$asset_count), sprintf("%.4f", e$asset_price), " gain", format(e$event_gain), "\n") }
for (a in c("A1", "A2")) { cat(a, "ohne Steuer, Verkaeufe", length(r0$trades[[a]]$sells), "\n"); f(r0, a); cat(a, "mit Steuer\n"); f(r1, a) }
cat("erster Kaufpreis A1:", r0$trades$A1$buys[[1]]$asset_price, " Kaeufe A1:", length(r0$trades$A1$buys), "\n")
