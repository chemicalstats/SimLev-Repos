# =============================================================================
#  sze_scenarios.R  —  Szenarien mit eigenen Annahmen und Stresstests
# -----------------------------------------------------------------------------
#  scenario_risk()      Portfolio-Kennzahlen auf (gewichteten) Szenarien
#  scenario_crisis()      ein Portfolio durch historische Krisenfenster
#
# Diese Datei enthaelt:
#   .scen_copula_line()
#   print.SimLevScenarios()
#   .default_crises
# .Call-Huellen: src/b_sze.cpp (C_sl_scen_crisis), registriert in src/init.cpp; Rechnung in slc_sze_scen.cpp,
#   slc_sze_scen.h (Kopien von core/).
# =============================================================================


# Kopfzeile der Copula in print.SimLevScenarios (seit 1.6.6 auch Paar- und Vine-Copula)
.scen_copula_line <- function(x) {
  cop <- x$copula
  st <- if (length(x$stress)) paste0(", Stress: ", paste(sprintf("%s in [%g, %g]", names(x$stress),
          vapply(x$stress, `[`, 0, 1), vapply(x$stress, `[`, 0, 2)), collapse = "; ")) else ""
  if (!is.null(cop$vine)) {
    v <- cop$vine
    lab <- c(rvine = "R-Vine", cvine = "C-Vine", dvine = "D-Vine")[[v$structure]]
    return(sprintf("Copula: %s, %d Reihen, %d Paare (%s), Kriterium %s%s", lab, length(v$assets), nrow(v$pairs),
                   .vine_counts(v$pairs$family), .cop_crit_text(v$criterion), st))
  }
  if (!is.null(cop$pair)) return(sprintf("Copula: Paar-Copula %s, Kriterium %s%s", cop$family, .cop_crit_text(cop$criterion), st))
  sprintf("Copula: %s, Freiheitsgrade %.1f%s", cop$family, cop$df, st)
}

#' @export
print.SimLevScenarios <- function(x, ...) {
  cat(sprintf("SimLev-Szenarien (%s): %d Szenarien, effektiv %.0f, Renditen in %% je %s\n", x$kind,
              nrow(x$scenarios), x$effective_n, switch(x$frequency, week = "Woche", day = "Tag", month = "Monat")))
  if (!is.null(x$copula)) cat(.scen_copula_line(x), "\n", sep = "")
  s <- x$summary
  print(data.frame(Variable = s$var, `Mittel vorher` = sprintf("%.3f", s$mean_prior), `Mittel nachher` = sprintf("%.3f", s$mean_post),
                   `Sd vorher` = sprintf("%.3f", s$sd_prior), `Sd nachher` = sprintf("%.3f", s$sd_post), check.names = FALSE), row.names = FALSE)
  cat("\nKorrelation nachher\n"); print(round(x$correlation, 3))
  invisible(x)
}

#' Portfolio-Kennzahlen auf Szenarien
#'
#' Berechnet die Portfoliorendite \eqn{r_j = \sum_i w_i X_{ji}} je Szenario
#' und daraus Kennzahlen, gewichtet mit den Szenario-Wahrscheinlichkeiten
#' \code{x$prob} (z. B. nach [scenario_entropy_pooling()]). Quantile sind die
#' kleinste Szenariorendite, bei der die kumulierte Wahrscheinlichkeit den
#' Wert erreicht (verglichen mit \eqn{a (1 - 4\epsilon)} fuer das Niveau
#' \eqn{a}, \eqn{\epsilon} = Maschinengenauigkeit 2.2e-16). Der CVaR ist der erwartete Verlust in der
#' Wahrscheinlichkeitsmasse \code{alpha} der schlechtesten Szenarien
#' (Rockafellar & Uryasev 2002): Szenarien unterhalb des VaR zaehlen voll,
#' das Grenzszenario (das den VaR bestimmt) mit dem Teil seiner
#' Wahrscheinlichkeit, der die Masse auf \code{alpha} auffuellt. Damit ist
#' der CVaR kohaerent und faellt monoton in \code{alpha}.
#' Dieser Weg passt zu ungleich gewichteten Szenarien. \code{\link[=result_analysis]{result_analysis()}}
#' und die Kennzahl \code{cvar} von \code{\link[=portfolio_optimize]{portfolio_optimize()}} rechnen den
#' historischen CVaR dagegen wie PerformanceAnalytics: Mittel aller Verluste ab
#' dem Quantil nach Typ 7. Bei gleich gewichteten Szenarien und ganzzahligem
#' \eqn{\alpha n} ohne gleiche Werte stimmen beide ueberein, sonst
#' unterscheiden sie sich meist erst in der vierten Stelle.
#'
#' @param x Objekt der Klasse \code{SimLevScenarios} aus
#'   [scenario_entropy_pooling()] oder [scenario_copula()].
#' @param weights Benannter Gewichtsvektor (Anteile, Namen = Anlagespalten
#'   der Szenarien); wird nicht normiert.
#' @param alpha Tail-Wahrscheinlichkeit als Anteil fuer VaR und CVaR
#'   (Standard 0.05).
#' @return Benannter numerischer Vektor: \code{mean}, \code{volatility}
#'   (gewichtete Standardabweichung ohne Freiheitsgradkorrektur),
#'   \code{var}, \code{cvar} (Verluste positiv), \code{q05}, \code{q50},
#'   \code{q95} (Quantile der Portfoliorendite mit Vorzeichen) in der Einheit
#'   der Szenarien (bei Kursdaten Prozent je Periode) sowie
#'   \code{prob_loss} (Wahrscheinlichkeit einer negativen Rendite als Anteil
#'   0 bis 1).
#' @seealso [scenario_entropy_pooling()], [scenario_copula()], [scenario_crisis()],
#'   [portfolio_risk_contributions()].
#' @references Rockafellar, R. T. & Uryasev, S. (2002), Conditional
#'   value-at-risk for general loss distributions, Journal of Banking &
#'   Finance 26(7), 1443-1471.
#' @examples
#' set.seed(1); X <- data.frame(aktien = rnorm(1000, 0.15, 2), anleihen = rnorm(1000, 0.05, 0.6))
#' ep <- scenario_entropy_pooling(X, c("aktien", "anleihen"), list(view_mean("aktien", -0.2)))
#' scenario_risk(ep, c(aktien = 0.6, anleihen = 0.4))
#' @export
scenario_risk <- function(x, weights, alpha = 0.05) {
  if (!inherits(x, "SimLevScenarios")) stop(chk_msg("c.m_scenario_risk"))
  if (is.factor(alpha) || !is.numeric(alpha) || length(alpha) != 1 || !is.finite(alpha) || alpha <= 0 || alpha >= 1)   # seit 1.6.4 ohne Wert
    stop(chk_msg("c.m_scenario_risk_2"))
  if (is.factor(weights) || !is.numeric(weights) || !is.null(dim(weights)) || is.null(names(weights)) || any(names(weights) == ""))
    stop(chk_msg("c.m_scenario_risk_3"))
  if (!all(is.finite(weights))) chk_stop("e3.werte", "scenario_risk", "weights")   # seit 1.6.4
  if (anyDuplicated(names(weights))) chk_stop("e2.doppelt", "scenario_risk", "weights")
  unk <- setdiff(names(weights), names(x$scenarios))
  if (length(unk)) stop(chk_msg("m.scenario_risk", paste0("'", unk, "'", collapse = ", ")))
  X <- as.matrix(x$scenarios[, names(weights), drop = FALSE]); q <- x$prob
  r <- unname(drop(X %m% weights))
  # seit 1.6.5: Quantile mit Toleranz wie quantile(type = 1) (bis 1.6.4 ein Szenario daneben, wenn die Summe der Gewichte
  # knapp unter a blieb); CVaR nach Rockafellar & Uryasev (2002): Masse alpha der schlechtesten Szenarien,
  # Grenzszenario anteilig. Seit 1.7.0 im Kern (sze_scenario_risk)
  stats::setNames(.Call(C_sze_scenario_risk, as.numeric(c(r, q)), length(r), alpha, 8L),
                  c("mean", "volatility", "var", "cvar", "q05", "q50", "q95", "prob_loss"))
}

#' Historische Krisenfenster
#' @keywords internal
#' @noRd
.default_crises <- data.frame(
  crisis = c("\u00d6lkrise 1973/74", "Schwarzer Montag 1987", "Dotcom 2000-02", "Finanzkrise 2007-09",
             "Eurokrise 2011", "Covid 2020", "Inflation/Zinsen 2022"),
  start = as.Date(c("1973-01-11", "1987-08-25", "2000-03-24", "2007-10-09", "2011-04-29", "2020-02-19", "2022-01-03")),
  end = as.Date(c("1974-10-03", "1987-12-04", "2002-10-09", "2009-03-09", "2011-10-03", "2020-03-23", "2022-10-12")),
  stringsAsFactors = FALSE)

#' Portfolio durch historische Krisen fuehren
#'
#' Rechnet ein heutiges Portfolio durch historische Krisenfenster
#' (Standard: grosse Aktienkrisen von 1973 bis 2022, Hoch bis Tief des
#' US-Aktienmarkts) und meldet Rendite, maximalen Drawdown und die
#' Erholungsdauer nach dem Fensterende, je Anlage und fuer das Portfolio.
#' Das Fenster beginnt an der ersten Datenzeile ab \code{start} und endet an
#' der letzten Zeile bis \code{end}; fehlende Kurse werden mit dem letzten
#' Wert fortgeschrieben. Krisen ausserhalb des Datenzeitraums (oder mit
#' hoechstens einer Datenzeile im Fenster oder mit fehlendem Startkurs einer
#' Anlage) werden uebersprungen; liegt keine im
#' Zeitraum, bricht die Funktion ab.
#'
#' Eingebaute Krisen (\code{crises = NULL}): Oelkrise 1973/74
#' (1973-01-11 bis 1974-10-03), Schwarzer Montag 1987 (1987-08-25 bis
#' 1987-12-04), Dotcom 2000-02 (2000-03-24 bis 2002-10-09), Finanzkrise
#' 2007-09 (2007-10-09 bis 2009-03-09), Eurokrise 2011 (2011-04-29 bis
#' 2011-10-03), Covid 2020 (2020-02-19 bis 2020-03-23), Inflation/Zinsen
#' 2022 (2022-01-03 bis 2022-10-12).
#'
#' @param data data.frame mit Spalte \code{date} (Date) und Kursspalten
#'   (Kursniveaus, keine Renditen, positiv), typischerweise taeglich. Die
#'   Zeilen werden nach \code{date} sortiert (mit Hinweis, falls noetig);
#'   fehlende oder doppelte Daten sind ein Fehler.
#' @param weights Benannter Gewichtsvektor (Namen = Kursspalten), wird auf
#'   Summe 1 normiert (Summe muss positiv sein; unbekannte Namen sind ein
#'   Fehler).
#' @param crises data.frame mit \code{crisis} (Name), \code{start},
#'   \code{end} (Date). \code{NULL} (Standard) = eingebaute Liste (siehe
#'   oben).
#' @param rebalance Logisch: \code{FALSE} (Standard, Kaufen und Halten ab
#'   Fensterbeginn) oder \code{TRUE} (an jeder Datenzeile auf die Gewichte
#'   zurueck).
#' @return data.frame je Krise im Datenzeitraum: \code{crisis}, \code{start},
#'   \code{end} (tatsaechlich verwendete Datenzeilen), \code{portfolio}
#'   (Portfoliorendite im Fenster in Prozent), \code{max_drawdown}
#'   (maximaler Drawdown des Portfolios im Fenster in Prozent, hoechstens 0),
#'   \code{days_to_recover} (Kalendertage ab Fensterende, bis der
#'   Kaufen-und-Halten-Wert des Portfolios (auch bei \code{rebalance =
#'     TRUE}) wieder den Wert bei Fensterbeginn erreicht; 0 = am Fensterende
#'   nicht darunter; \code{NA} =
#'   nicht erholt bzw. Daten enden) und je Anlage deren Rendite im Fenster in
#'   Prozent.
#'   Seit 1.6.5: \code{days_to_recover} auch, wenn das Fenster an der letzten
#'   Datenzeile endet (0, wenn der Wert dort nicht unter dem Start liegt); mit
#'   \code{rebalance = TRUE} zusaetzlich die Spalte
#'   \code{days_to_recover_rebalanced} (Erholung des taeglich umgeschichteten
#'   Portfolios, nach dem Fenster mit denselben Umschichtungen fortgeschrieben).
#'   Eine Anlage, die wie eine Ergebnisspalte heisst, ist ein Fehler;
#'   liegt eine Krise nur teilweise in den Daten (Beginn bzw. Ende mehr als 7
#'   Tage daneben), kommt ein Hinweis; Anlagen mit Gewicht 0 brauchen keinen
#'   Startkurs.
#' @seealso [scenario_copula()], [scenario_risk()], [regime_subset()],
#'   [series_align()].
#' @examples
#' set.seed(1); n <- 4 * 365
#' d <- data.frame(date = seq.Date(as.Date("2018-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.012))
#' d$anleihen <- 100 * cumprod(1 + rnorm(n, 1e-4, 0.003))
#' scenario_crisis(d, c(aktien = 0.6, anleihen = 0.4))
#' kr <- data.frame(crisis = "Test", start = as.Date("2019-05-01"), end = as.Date("2019-09-30"))
#' scenario_crisis(d, c(aktien = 0.6, anleihen = 0.4), crises = kr, rebalance = TRUE)
#' @export
scenario_crisis <- function(data, weights, crises = NULL, rebalance = FALSE) {
  crises <- crises %||% .default_crises
  fn <- "scenario_crisis"
  if (!is.data.frame(data) || !"date" %in% names(data)) stop(chk_msg("c.m_scenario_crisis"))
  if (!is.data.frame(crises) || !all(c("crisis", "start", "end") %in% names(crises)))
    stop(chk_msg("c.m_scenario_crisis_2"))
  if (is.factor(weights) || !is.numeric(weights) || !is.null(dim(weights)) || is.null(names(weights)) || any(names(weights) == "") ||
      any(!is.finite(weights)))
    stop(chk_msg("c.m_scenario_crisis_3"))
  if (anyDuplicated(names(weights))) chk_stop("e2.doppelt", fn, "weights")   # seit 1.6.4
  unk <- setdiff(names(weights), setdiff(names(data), "date"))
  if (length(unk)) stop(chk_msg("m.scenario_crisis", paste0("'", unk, "'", collapse = ", ")))
  chk_col_nofactor(data, "date", fn)                              # seit 1.6.4
  for (k in names(weights)) .e4_numcol(data, k, fn)
  for (k in c("start", "end")) chk_col_nofactor(crises, k, fn)
  chk_bool1(rebalance, fn, "rebalance")
  if (sum(weights) <= 0) chk_stop("ut3.krise_summe", fn)          # seit 1.6.4 ohne Wert und Zusatz
  # seit 1.6.5: Anlage mit dem Namen einer Ergebnisspalte ist ein Fehler
  res_cols <- c("crisis", "start", "end", "portfolio", "max_drawdown", "days_to_recover", if (rebalance) "days_to_recover_rebalanced")
  if (length(kol <- intersect(names(weights), res_cols))) chk_stop("c.krise_name", fn, paste0("'", kol, "'", collapse = ", "))
  data <- .dep_sort_dates(data)
  d <- data$date; a <- names(weights)
  crises$start <- .to_date(crises$start, "scenario_crisis: crises$start"); crises$end <- .to_date(crises$end, "scenario_crisis: crises$end")
  P <- vapply(a, function(k) .fill_na(.dep_check_prices(as.numeric(data[[k]]), k, d), "locf", keep_leading = TRUE), numeric(nrow(data)))
  if (!is.matrix(P)) P <- matrix(P, ncol = length(a), dimnames = list(NULL, a))
  # seit 1.7.0 im Kern (core/slc_sze_scen.cpp, sl_scen_crisis): Fenster, Portfolio, Drawdown, Erholung je Krise
  kr <- .Call(C_sl_scen_crisis, unname(P), as.numeric(d), as.double(weights), as.numeric(crises$start), as.numeric(crises$end),
              rebalance)
  rows <- lapply(seq_len(nrow(crises)), function(i) {
    if (!kr$ok[i]) return(NULL)
    s <- kr$se[i, 1L]; e <- kr$se[i, 2L]; v <- kr$res[i, ]
    # seit 1.6.5: Hinweis bei angeschnittener Krise (Daten beginnen mehr als 7 Tage nach dem Start bzw. enden
    # mehr als 7 Tage vor dem Ende)
    if (as.numeric(d[s] - crises$start[i]) > 7 || as.numeric(crises$end[i] - d[e]) > 7)
      message(chk_msg("c.krise_teil", fn, crises$crisis[i], format(d[s]), format(d[e]), format(crises$start[i]), format(crises$end[i])))
    out_i <- data.frame(crisis = crises$crisis[i], start = d[s], end = d[e], portfolio = v[1L],
                        max_drawdown = v[2L], days_to_recover = v[3L], stringsAsFactors = FALSE)
    if (rebalance) out_i$days_to_recover_rebalanced <- v[4L]   # seit 1.6.5: Erholung des umgeschichteten Portfolios
    cbind(out_i, data.frame(as.list(stats::setNames(v[4L + seq_along(a)], a)), check.names = FALSE))
  })
  out <- do.call(rbind, rows)
  if (is.null(out)) chk_stop("c.krise_keine", fn)                 # seit 1.6.5 mit Funktionsnamen
  rownames(out) <- NULL
  out
}
