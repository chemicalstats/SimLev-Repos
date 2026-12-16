# =============================================================================
#  pla_planning.R  —  Renditeannahmen, Laender-Bootstrap und Zielplanung
# -----------------------------------------------------------------------------
#  planning_goal()        dynamische Programmierung: welches Portfolio
#                         maximiert je Zeitpunkt und Vermoegen die
#                         Wahrscheinlichkeit, ein Ziel zu erreichen (Das,
#                         Ostrov, Radhakrishnan & Srivastav 2020)
#
# Diese Datei enthaelt:
#   print.SimLevGoalPlan()
#   .goal_keep()
#   plot.SimLevGoalPlan()
# .Call-Huellen: src/b_pla.cpp (C_goal_dp, C_goal_forward), src/b_pla_research.cpp (C_pla_goal_grid,
#   C_pla_goal_keep), registriert in src/init.cpp; Rechnung in slc_gkx_ctx.cpp,
#   slk_pla_research.h (Kopien von core/).
# =============================================================================


#' Zielbasierte Allokation per dynamischer Programmierung
#'
#' Bestimmt fuer jeden Zeitpunkt und jedes Vermoegen das Portfolio aus einer
#' Kandidatenliste, das die Wahrscheinlichkeit maximiert, zum Horizont ein
#' Zielvermoegen zu erreichen (Das et al. 2020). Ein- und Auszahlungen je
#' Periode sind moeglich; mit Auszahlungen und \code{goal = 0} wird die
#' Wahrscheinlichkeit maximiert, dass das Geld bis zum Horizont reicht.
#' Die Renditen werden je Periode aus der Stichprobe \code{returns} gezogen
#' (unabhaengig ueber die Zeit; Zeilen = Szenarien, gemeinsam ueber die
#' Kandidaten). Die Wertfunktion wird auf einem logarithmischen
#' Vermoegensraster gespeichert und dazwischen linear in log(Vermoegen) auf
#' der Probit-Skala (\code{qnorm} der Wahrscheinlichkeit, vorher auf [1e-12, 1 - 1e-12]
#' begrenzt; bei mehrfach vorkommendem log(Vermoegen) im Raster gilt das
#' Mittel der Probit-Werte) interpoliert; in
#' der letzten Periode wird die 0/1-Zielbedingung exakt ausgewertet.
#'
#' Das Raster reicht logarithmisch gleichabstaendig von
#' \code{max(1e-6, m / 1000)} (m = kleinster positiver Wert von \code{goal}
#' und \code{start_value}) bis \code{20 * max(goal, start_value)};
#' \code{goal} (falls > 0) und \code{start_value} sind zusaetzlich exakte
#' Rasterpunkte. Unter dem kleinsten Rasterpunkt ist der Wert 0, auch wenn
#' spaeter Einzahlungen folgen (bei \code{goal = 0} der Wert am kleinsten Rasterpunkt, solange das
#' Vermoegen positiv ist). Faellt das Vermoegen nach einer Zahlung auf 0 oder darunter,
#' gilt der Pfad als gescheitert. Bei Gleichstand (Unterschied unter 1e-9)
#' waehlt die Politik den Kandidaten mit der geringsten Streuung der
#' Log-Renditen (Standardabweichung von \code{log(max(R, 1e-300))} der
#' Bruttorenditen R, eine Bruttorendite 0 zaehlt also als
#' \code{log(1e-300)}). Die Vorwaertssimulation wendet die Politik auf \code{n_sim}
#' zufaellige Pfade an (Kandidat des naechstniedrigeren Rasterpunkts des
#' Vermoegens vor der Zahlung).
#'
#' Seit 1.7.0: Folgt einer Einzahlung spaeter eine Entnahme (etwa erst sparen, dann entnehmen),
#' reicht das Raster bis 20 x max(\code{goal}, \code{start_value}, Summe der Entnahmen), und ueber
#' dem Raster gilt der Wert am oberen Rand. Bis 1.6.6 galt ein Vermoegen ueber 20 x max(\code{goal},
#' \code{start_value}) stets als Erfolg, auch wenn die spaeteren Entnahmen es aufzehrten (Proben:
#' bis 100 % statt 0 bis 43 %). Reine Spar- und reine Entnahmeplaene rechnen wie bisher.
#' \code{probability_se} ist nur der Simulationsfehler der Vorwaertssimulation (aus \code{n_sim}),
#' nicht die Unsicherheit aus den Daten: Beruht \code{returns} auf wenigen Jahren, streut die
#' Zielwahrscheinlichkeit viel staerker (ein Bootstrap von 19 Jahreszeilen um etwa 30
#' Prozentpunkte). Bei weniger als 100 Szenariozeilen warnt die Funktion.
#'
#' Verzerrung: Der DP-Wert (\code{probability_dp}) ist eine Naeherung des
#' Optimums und liegt typischerweise darueber, weil die interpolierte
#' Wertfunktion die Zielstufe zwischen den Rasterpunkten glaettet und das
#' Maximum ueber Kandidaten diese Fehler bevorzugt (bei grobem Raster einige
#' Prozentpunkte). Gemeldet wird daher als \code{probability} die in der
#' Vorwaertssimulation erreichte Erfolgsquote der gefundenen Politik: eine
#' unverzerrte Schaetzung der Zielwahrscheinlichkeit einer tatsaechlich
#' umsetzbaren Politik, also im Erwartungswert hoechstens das Optimum
#' (Stichprobenfehler \code{probability_se}). Weicht der DP-Wert um mehr als
#' 4 Standardfehler plus 1 Prozentpunkt davon ab, warnt die Funktion
#' (\code{n_grid} erhoehen). Auch \code{static} beruht auf der
#' interpolierten Wertfunktion und kann leicht ueberschaetzt sein.
#'
#' @param returns Numerische Matrix (Szenarien x Kandidaten) von
#'   Brutto-Periodenrenditen (z. B. 1.05 = +5 %), z. B. aus
#'   [portfolio_returns()] (historische Perioden) oder aus Bootstrap-Pfaden.
#'   Jede Zeile ist ein gleich wahrscheinliches Szenario fuer eine Periode.
#'   Spaltennamen benennen die Kandidaten (fehlen sie: \code{"P1"},
#'   \code{"P2"}, ...); fuer die Grafik aufsteigend nach Risiko sortieren.
#' @param start_value Startvermoegen (Geldbetrag, > 0).
#' @param goal Zielvermoegen zum Horizont (Geldbetrag in denselben Einheiten
#'   wie \code{start_value}; real oder nominal, passend zu den Renditen).
#'   Erfolg heisst Endvermoegen >= \code{goal}.
#' @param horizon Anzahl Perioden bis zum Ziel (ganze Zahl >= 1; Periodenlaenge
#'   wie die Zeilen von \code{returns}, z. B. Jahre bei Jahresrenditen).
#'   Nicht zu verwechseln mit \code{horizon} in [withdrawal_simulation()]
#'   (Objekt aus [withdrawal_horizon()] oder Jahre).
#'   Seit 1.6.4 hoechstens 36600 Perioden (wie path_length: 100 Jahre in Tagen).
#' @param contributions Zahlung je Periode als Geldbetrag (Standard 0):
#'   Skalar oder Vektor (wird mit \code{rep_len()} auf \code{horizon}
#'   Perioden gebracht); positiv = Einzahlung, negativ = Entnahme, jeweils
#'   zu Periodenbeginn vor der Rendite.
#' @param n_grid Anzahl Punkte des logarithmischen Vermoegensrasters
#'   (Standard 301, mindestens 2; dazu Ziel und Startwert); mehr Punkte =
#'   genauer, aber langsamer.
#'   Ganze Zahl.
#'   Seit 1.6.4 hoechstens 10^6.
#' @param n_sim Anzahl Pfade der Vorwaertssimulation der optimalen Politik
#'   (ganze Zahl, Standard 5000).
#'   Seit 1.6.4 hoechstens 10^8.
#' @param seed Startwert fuer die Vorwaertssimulation (Standard \code{NULL}). Mit Startwert (ganze Zahl, \eqn{|seed| < 2^{53}}) ist das Ergebnis reproduzierbar und der
#'   Zufallszustand von SimLev bleibt unveraendert; mit \code{NULL} wird genau einmal ein
#'   Startwert aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]), wiederholte
#'   Aufrufe liefern dann verschiedene Ergebnisse. \code{set.seed()} wirkt nicht.
#' @return Objekt der Klasse \code{SimLevGoalPlan} (Liste):
#'   \describe{
#'     \item{\code{probability}}{Zielwahrscheinlichkeit der gefundenen
#'       Politik als Anteil (0.8 = 80 Prozent): Erfolgsquote der
#'       Vorwaertssimulation (\code{mean(simulation$success)}, siehe Details,
#'       Verzerrung).}
#'     \item{\code{probability_se}}{Simulationsfehler (Standardfehler der Vorwaertssimulation) von \code{probability}
#'       (Anteil, aus \code{n_sim}).}
#'     \item{\code{probability_dp}}{Wert der dynamischen Programmierung
#'       (Anteil; Naeherung, meist ueber dem Optimum).}
#'     \item{\code{static}}{Benannter Vektor: Zielwahrscheinlichkeit (Anteil),
#'       wenn durchgehend derselbe Kandidat gehalten wird.}
#'     \item{\code{policy}}{Ganzzahlige Matrix Perioden x Rasterpunkte:
#'       Nummer des optimalen Kandidaten (Spalte von \code{returns}).}
#'     \item{\code{grid}}{Vermoegensraster (Geldbetraege, aufsteigend; Laenge
#'       \code{n_grid} plus Ziel und Startwert).}
#'     \item{\code{value}}{Liste der Laenge \code{horizon + 1}: Element
#'       \code{t} ist die Zielwahrscheinlichkeit je Rasterpunkt zu Beginn von
#'       Periode \code{t} (letztes Element: 0/1 am Horizont).}
#'     \item{\code{simulation}}{Liste mit \code{terminal} (Endvermoegen je
#'       Pfad), \code{choice} (Matrix Perioden x Pfade: gewaehlter Kandidat)
#'       und \code{success} (logisch: nie ruiniert und Endvermoegen >=
#'       \code{goal}).}
#'     \item{\code{goal}, \code{start_value}, \code{horizon}}{Eingaben.}
#'     \item{\code{contributions}}{Zahlungen je Periode (Laenge \code{horizon}).}
#'     \item{\code{candidates}}{Namen der Kandidaten.}
#'   }
#'   Ausgabe mit \code{print()}, Grafik der Politik mit \code{plot()}.
#' @seealso [portfolio_returns()], [bootstrap_pooled()],
#'   [withdrawal_simulation()]
#' @references Das, S. R., Ostrov, D., Radhakrishnan, A. & Srivastav, D.
#'   (2020), Dynamic portfolio allocation in goals-based wealth management,
#'   Computational Management Science 17, 613-640.
#' @examples
#' set.seed(1)
#' R <- sapply(c(a20 = 0.2, a60 = 0.6, a100 = 1),
#'             function(a) exp(rnorm(500, 0.01 + 0.04 * a, 0.02 + 0.16 * a)))
#' gp <- planning_goal(R, start_value = 100000, goal = 150000, horizon = 10,
#'                     contributions = 2000, n_grid = 101, n_sim = 1000, seed = 1)
#' gp
#' gp$probability          # Anteil, z. B. 0.79 = 79 %
#' plot(gp)
#' @export
planning_goal <- function(returns, start_value, goal, horizon, contributions = 0, n_grid = 301L,
                          n_sim = 5000L, seed = NULL) {
  R <- as.matrix(returns); K <- ncol(R); S <- nrow(R)
  num1 <- function(v) is.numeric(v) && length(v) == 1L && is.finite(v)
  if (!is.numeric(R) || !S || !K || any(!is.finite(R)) || any(R < 0))
    chk_stop("ut2.goal_returns", "planning_goal")
  # Meldungen ohne den Eingabewert (seit 1.6.4); n_grid und n_sim seit 1.6.4 ganzzahlig
  if (!num1(start_value) || start_value <= 0) chk_stop("ut2.geldbetrag_gt0", "planning_goal", "start_value")
  if (!num1(goal) || goal < 0) chk_stop("ut2.geldbetrag_ge0", "planning_goal", "goal")
  if (!num1(horizon) || horizon < 1 || horizon != round(horizon))
    chk_stop("ganz", "planning_goal", "horizon", "1")
  if (!num1(n_grid) || n_grid < 2 || n_grid != round(n_grid)) chk_stop("ganz", "planning_goal", "n_grid", "2")
  if (!num1(n_sim) || n_sim < 1 || n_sim != round(n_sim)) chk_stop("ganz", "planning_goal", "n_sim", "1")
  # seit 1.6.4 Obergrenzen (horizon in Perioden wie path_length: 36 600 = 100 Jahre in Tagen)
  chk_max(horizon, SL_MAX_TAGE, "planning_goal", "horizon")
  chk_max(n_grid, SL_MAX_GITTER, "planning_goal", "n_grid")
  chk_max(n_sim, SL_MAX_N, "planning_goal", "n_sim")
  if (!is.numeric(contributions) || !length(contributions) || any(!is.finite(contributions)))
    chk_stop("ut2.contributions", "planning_goal")
  horizon <- as.integer(horizon)
  if (is.null(colnames(R))) colnames(R) <- paste0("P", seq_len(K))
  cf <- rep_len(contributions, horizon)
  # Raster und Rangfolge im Kern (core/slk_pla_research.h, goal_grid; bis 1.6.6 hier): wmax = 20 max(goal, start),
  # wmin = max(1e-6, min der positiven von goal, start / 1000), Raster exp(seq(log wmin, log wmax, length.out =
  # n_grid)) ohne Punkte relativ naeher als 1e-12 an Ziel oder Startwert (seit 1.6.5), dazu diese als exakte
  # Rasterpunkte; Rangfolge der Streuung der Log-Renditen (ties "first")
  # seit 1.7.0 mit den Zahlungen: folgt einer Einzahlung spaeter eine Entnahme, reicht das Raster bis 20 max(goal,
  # start, Summe der Entnahmen) und ueber ihm gilt der Wert am oberen Rand (bis 1.6.6 1: das Ziel galt dort als
  # erreicht, auch wenn die spaeteren Entnahmen es aufzehrten); letzter Wert: 1 = weniger als 100 Szenariozeilen
  gg <- .Call(C_pla_goal_grid, as.numeric(c(as.double(R), as.double(cf))), S, K, start_value, goal, n_grid, 0, horizon,
              3L + n_grid + 2L + K + 1L)
  wmin <- gg[1L]; wmax <- gg[2L]; ng <- as.integer(gg[3L])
  grid <- gg[3L + seq_len(ng)]; risk_rank <- gg[3L + n_grid + 2L + seq_len(K)]
  if (gg[length(gg)] == 1) warning(chk_msg("m.goal_zeilen", S))
  # Rueckwaertsrekursion im Kern (core/slk_pla_research.h, goal_dp; bis 1.4.3 hier in R): Wertfunktion
  # 1(W >= goal) am Ende; dazwischen Interpolation linear in log(W) auf der Probit-Skala (Wahrscheinlichkeiten der
  # Form Phi((log W - a) / b) werden exakt getroffen), unter wmin 0 (bei goal = 0 Wert bei wmin); E[V(base * R_k)]
  # je Rasterpunkt; Gleichstand (innerhalb 1e-9): Kandidat mit der geringsten Streuung der Log-Renditen
  dp <- .goal_dp(R, grid, cf, goal, wmin, wmax, start_value, K + 1 - risk_rank)
  for (i in seq_len(dp$collapsed))                          # wie stats::approx bei gleichen log(grid)-Werten
    warning(simpleWarning("collapsing to unique 'x' values", quote(regularize.values(x, y, ties, missing(ties), na.rm = na.rm))))
  static <- stats::setNames(dp$static, colnames(R))
  pol <- dp$policy; Vt <- lapply(seq_len(horizon + 1L), function(t) dp$value[, t]); p_dp <- dp$p_dp
  # Vorwaertssimulation der Politik im Kern (goal_forward; bis 1.6.6 hier): je Periode Politik zum Vermoegen vor der
  # Zahlung, eine Ziehung je Pfad aus dem Hauptstrom, Ruin bei base <= 0. Kontrolle: weicht der DP-Wert deutlich ab,
  # gilt der simulierte; gemeldet wird die erreichte Erfolgsquote der Politik (unverzerrt, im Mittel <= Optimum),
  # nicht der nach oben verzerrte DP-Wert; grosse Abweichung = Raster zu grob
  st <- .sl_main_stream(seed, "planning_goal")                                   # Hauptstrom
  fw <- .sl_draw(C_goal_forward, st, `storage.mode<-`(R, "double"), as.double(grid), as.double(cf), pol,
                 as.double(c(start_value, goal, wmin, n_sim, p_dp)))
  sim <- list(terminal = fw$terminal, choice = fw$choice, success = fw$success)
  p_sim <- fw$kz[1L]; se <- fw$kz[2L]
  if (fw$warn) warning(chk_msg("m.num1_2", 100 * p_dp, 100 * p_sim))
  structure(list(probability = p_sim, probability_se = se, probability_dp = p_dp, static = static, policy = pol, grid = grid, value = Vt,
                 simulation = sim, goal = goal, start_value = start_value, horizon = horizon,
                 contributions = cf, candidates = colnames(R)), class = "SimLevGoalPlan")
}

#' Methoden fuer Zielplanungs-Objekte
#'
#' \code{print()} zeigt Ziel, Horizont, Zahlungen, die Zielwahrscheinlichkeit
#' der dynamischen Politik (simuliert mit Standardfehler, dazu der DP-Wert, in Prozent), die
#' Zielwahrscheinlichkeit jedes festen Kandidaten und die haeufigste Wahl im
#' ersten Schritt. \code{plot()} zeichnet die optimale Kandidatenwahl je
#' Periode und Vermoegen (Vermoegen log10, seit 1.7.0 Ausschnitt von
#' \code{min(goal / 20, start_value / 2)} bis \code{max(3 * goal, 2 * start_value)}, bei
#' \code{goal = 0} von \code{start_value / 20} bis \code{3 * start_value}; bis 1.6.6 von
#' \code{goal / 20} bis \code{3 * goal}, bei \code{goal = 0} ein Fehler; gestrichelte Linie = Ziel,
#' gepunktete Linie = Startwert).
#'
#' @param x Objekt der Klasse \code{SimLevGoalPlan} aus [planning_goal()].
#' @param ... Bei \code{plot()} weitere Argumente fuer
#'   [graphics::image()]; bei \code{print()} ohne Wirkung.
#' @return \code{x} (unsichtbar).
#' @seealso [planning_goal()]
#' @rdname SimLevGoalPlan-methods
#' @keywords internal
#' @export
print.SimLevGoalPlan <- function(x, ...) {
  # Leerzeichen als Tausendertrenner; seit 1.6.5 ueber "f" (bis 1.6.4 "d": ab 2^31 "NA")
  eur <- function(v) formatC(round(v), format = "f", digits = 0, big.mark = " ")
  cat(sprintf("Zielplanung: Ziel %s in %d Perioden, Start %s%s\n", eur(x$goal), x$horizon, eur(x$start_value),
              if (any(x$contributions != 0)) sprintf(", Zahlungen %s je Periode", paste(eur(unique(x$contributions)), collapse = "/")) else ""))
  cat(sprintf("Zielwahrscheinlichkeit dynamisch: %.1f %% (Vorw\u00e4rtssimulation, Simulationsfehler %.1f Prozentpunkte; DP-Wert %.1f %%)\n",
              100 * x$probability, 100 * (x$probability_se %||% NA_real_), 100 * x$probability_dp))
  best <- which.max(x$static)
  cat(sprintf("Bester fester Kandidat: %s mit %.1f %%\n\n", names(x$static)[best], 100 * x$static[best]))
  print(round(100 * x$static, 1))
  ch <- table(factor(x$candidates[x$simulation$choice[1, ]], levels = x$candidates))
  cat(sprintf("\nWahl im ersten Schritt: %s\n", names(ch)[which.max(ch)]))
  invisible(x)
}

# Gezeichnete Gitterwerte von plot.SimLevGoalPlan (seit 1.7.0, im Kern pla_goal_keep): von
# min(goal / 20, start_value / 2) bis max(3 goal, 2 start_value), bei goal <= 0 am Startwert (start_value / 20 bis
# 3 start_value); nur Werte > 0 (log10); liegt kein Wert im Ausschnitt, alle Werte > 0
.goal_keep <- function(grid, goal, start_value)
  .Call(C_pla_goal_keep, as.numeric(as.double(grid)), length(grid), goal, start_value, length(grid)) == 1

#' @rdname SimLevGoalPlan-methods
#' @export
plot.SimLevGoalPlan <- function(x, ...) {
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(4, 4.6, 2.6, 6), mgp = c(2.6, 0.6, 0), las = 1, cex.axis = 0.8)
  keep <- .goal_keep(x$grid, x$goal, x$start_value)
  K <- length(x$candidates); pal <- grDevices::colorRampPalette(c("#2C6E9B", "#F2E9DC", "#B5562B"))(K)
  graphics::image(seq_len(x$horizon), log10(x$grid[keep]), x$policy[, keep, drop = FALSE], col = pal, zlim = c(1, K),
                  xlab = "Periode", ylab = "Verm\u00f6gen (log10)", main = "Optimale Wahl je Zeit und Verm\u00f6gen", ...)
  if (x$goal > 0) graphics::abline(h = log10(x$goal), lty = 2)
  if (x$start_value > 0) graphics::abline(h = log10(x$start_value), lty = 3, col = "#555555")   # seit 1.7.0
  graphics::par(xpd = TRUE)
  graphics::legend(graphics::par("usr")[2], graphics::par("usr")[4], x$candidates, fill = pal, bty = "n", cex = 0.7, border = NA)
  invisible(x)
}
