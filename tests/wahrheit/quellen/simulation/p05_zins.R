# Wahrheitsfall Geldmarktanlage, die genau den risikolosen Zins nach Kalendertagen verdient => Ueberschussrendite 0 an jedem Tag
.arg <- commandArgs(TRUE); .libPaths(c(.arg[1], .libPaths())); .hier <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); suppressMessages(library(SimLev)); source(file.path(.hier, "..", "gemein", "gen.R"))
out <- file.path(.arg[2], "p05_roh.txt"); sink(out, split = TRUE)
df <- mkdata(2520, 1, seed = 7); d <- as.numeric(df$date - df$date[1]); n <- nrow(df)
for (basis in c(365.25, 365)) {
  gm <- data.frame(date = df$date, A1 = 100 * 1.02^(d / basis))
  w <- function(e) { m <- NULL; v <- withCallingHandlers(e, warning = function(x) { m <<- c(m, conditionMessage(x)); invokeRestart("muffleWarning") }); list(v = v, m = m) }
  s <- w(simulation(gm, create_strategy(A1 = asset_config(share = 1)), risk_free = 2)); st <- s$v$statistics
  a <- w(result_analysis(s$v, risk_free = 2)); m <- a$v$metrics
  cat(sprintf("Geldmarkt 2 %% (Jahr = %s Tage): simulation sharpe %s sortino %s | result_analysis %s\n", basis, format(st$sharpe), format(st$sortino),
              paste(sprintf("%s=%s", rownames(m)[grep("sharpe|sortino", rownames(m), ignore.case = TRUE)], format(m[grep("sharpe|sortino", rownames(m), ignore.case = TRUE), 1])), collapse = " ")))
  x <- gm$A1[-1] / gm$A1[-n] - 1; yrs <- d[n] / 365.25; P <- (n - 1) / yrs
  e1 <- x - (1.02^(1 / P) - 1); e2 <- x - (1.02^(diff(d) / 365.25) - 1)
  cat(sprintf("  eigene Rechnung: Zins je Beobachtung: Mittel %.2e sd %.2e Sharpe %.4f | Zins je Kalenderabstand: max|Ueberschuss| %.1e\n", mean(e1), sd(e1), mean(e1) / sd(e1) * sqrt(P), max(abs(e2))))
  if (length(c(s$m, a$m))) cat("  Meldungen:", substr(paste(unique(c(s$m, a$m)), collapse = " | "), 1, 300), "\n")
}
# riskante Anlage: Groesse des Unterschieds beider Wege und Standard rf in result_analysis
r <- simulation(df, create_strategy(A1 = asset_config(share = 1)), risk_free = 2); m0 <- result_analysis(r)$metrics; m2 <- result_analysis(r, risk_free = 2)$metrics
i <- grep("^sharpe|^sortino", rownames(m0), ignore.case = TRUE)
cat("riskant: simulation sharpe", r$statistics$sharpe, "sortino", r$statistics$sortino, "\n  result_analysis(r):", paste(rownames(m0)[i], signif(m0[i, 1], 7)), "\n  result_analysis(r, risk_free = 2):", paste(rownames(m2)[i], signif(m2[i, 1], 7)), "\n")
x <- df$A1[-1] / df$A1[-n] - 1; yrs <- d[n] / 365.25; P <- (n - 1) / yrs
e1 <- x - (1.02^(1 / P) - 1); e2 <- x - (1.02^(diff(d) / 365.25) - 1)
cat(sprintf("  eigene Rechnung Sharpe: je Beobachtung %.6f, je Kalenderabstand %.6f\n", mean(e1) / sd(e1) * sqrt(P), mean(e2) / sd(e2) * sqrt(P)))
cat("  Zeilen der Analyse-Kennzahlen:", paste(rownames(m0), collapse = ", "), "\n")
sink()
