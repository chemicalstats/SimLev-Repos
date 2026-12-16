.arg <- commandArgs(TRUE); .libPaths(c(.arg[1], .libPaths())); .hier <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); suppressMessages(library(SimLev)); source(file.path(.hier, "..", "gemein", "gen.R"))
S <- asNamespace("SimLev"); q <- function(e) suppressWarnings(suppressMessages(e))
d0 <- mkdata(2520L, 1L, seed = 3); df <- d0; m <- stats::filter(df$A1, rep(1 / 50, 50), sides = 1); b <- !is.na(m) & df$A1 > m; df$b1 <- b; df$s1 <- !b
np <- function(df, st, args) { own <- S$.sim_study(); for (i in 1:3) r <- q(S$.sim_call(df, st, args)); n <- length(S$.sim_study_env$prep); S$.sim_study_end(own); n }
bh <- create_strategy(A1 = asset_config(share = 1)); sg <- create_strategy(A1 = asset_config(share = 1, trading = "signal", signal_buy = "b1", signal_sell = "s1"))
cat("bnh ohne Zusatzspalten:", np(d0, bh, list()), "\n"); cat("bnh mit Zusatzspalten:", np(df, bh, list()), "\n")
cat("bnh mit Zusatzspalte numerisch:", np(cbind(d0, z = 1), bh, list()), "\n")
cat("signal:", np(df, sg, list()), "\n"); df$b1 <- as.numeric(df$b1); df$s1 <- as.numeric(df$s1); cat("signal 0/1:", np(df, sg, list()), "\n")
cat("private_sale bnh:", np(d0, create_strategy(A1 = asset_config(share = 1, tax_regime = "private_sale")), list(tax = tax_profile())), "\n")
cat("capital_gains bnh:", np(d0, create_strategy(A1 = asset_config(share = 1, tax_regime = "capital_gains")), list(tax = tax_profile())), "\n")
