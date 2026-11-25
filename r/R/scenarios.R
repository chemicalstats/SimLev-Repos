# =============================================================================
#  scenarios.R  —  Szenarien mit eigenen Annahmen und Stresstests
# -----------------------------------------------------------------------------
#  scenario_entropy_pooling()    gewichtet historische (oder simulierte) Szenarien so
#                       um, dass sie eigene Annahmen ("Views") erfuellen, bei
#                       minimaler relativer Entropie zur Ausgangsverteilung
#                       (Meucci 2008, Fully Flexible Probabilities)
#  view_mean(), view_prob(), view_vol()   Bausteine fuer Annahmen
#  scenario_copula()   Szenarien aus t- bzw. Gauss-Copula mit empirischen
#                       Raendern, optional unter Stress (bedingt auf ein
#                       Quantilband einzelner Anlagen)
#  scenario_risk()      Portfolio-Kennzahlen auf (gewichteten) Szenarien
#  scenario_crisis()      ein Portfolio durch historische Krisenfenster
# =============================================================================

#' Annahmen fuer Entropy Pooling
#'
#' Bausteine fuer die Annahmen ("Views") von [scenario_entropy_pooling()]. Jede
#' Funktion beschreibt nur die Annahme; geprueft und umgesetzt wird sie erst
#' in [scenario_entropy_pooling()] auf der Szenario-Tabelle. Werte stehen in der
#' Einheit der Szenario-Spalten: Bei Kursdaten sind das einfache Renditen in
#' Prozent je Periode (-5 = -5 %), Zustandsvariablen in ihrer eigenen
#' Einheit.
#' \describe{
#'   \item{view_mean}{Erwartungswert einer Spalte (Rendite in Prozent je
#'     Periode oder Zustandsvariable in ihrer Einheit).}
#'   \item{view_prob}{Wahrscheinlichkeit eines Ereignisses, als Ausdruck ueber
#'     die Spalten (z. B. \code{"aktien < -5"}).}
#'   \item{view_vol}{Standardabweichung einer Spalte (um ihren Erwartungswert
#'     unter der Ausgangsverteilung bzw. einer \code{view_mean}-Annahme mit
#'     \code{op = "="} fuer dieselbe Spalte). Umgesetzt wird die Bedingung
#'     an das zweite Moment um diesen festen Wert; verschiebt sich der
#'     Mittelwert durch andere Annahmen, kann die Standardabweichung nach
#'     der Umgewichtung davon abweichen.}
#'   \item{view_cor}{(seit 1.6.5, Meucci 2008) Korrelation zweier Spalten,
#'     umgesetzt als Bedingung an \eqn{E[(x_1 - m_1)(x_2 - m_2)] = \rho s_1 s_2}
#'     mit festen Mitteln \eqn{m} und Standardabweichungen \eqn{s} (aus
#'     Annahmen \code{view_mean}/\code{view_vol} mit \code{op = "="} fuer
#'     dieselbe Spalte, sonst aus der Ausgangsverteilung). Seit der
#'     Pruefrunde 1.6.5 haelt
#'     [scenario_entropy_pooling()] dazu Mittel und Standardabweichung beider
#'     Spalten als Gleichungen fest (Mittel \eqn{m}, zweites Moment um
#'     \eqn{m} gleich \eqn{s^2}), damit die Korrelation nach der
#'     Umgewichtung die Annahme trifft. Eigene Annahmen gehen vor: kein
#'     festes Mittel fuer eine Spalte mit \code{view_mean} oder
#'     \code{view_rank}, keine feste Streuung fuer eine Spalte mit
#'     \code{view_vol}; verschieben diese Mittel oder Streuung, kann die
#'     Korrelation danach abweichen.}
#'   \item{view_rank}{(seit 1.6.5, Meucci 2008) Rangfolge der
#'     Erwartungswerte, je benachbartes Paar eine Ungleichung an die Mittel.}
#' }
#' @param var Spaltenname der Szenario-Tabelle (Zeichenkette, Anlage oder
#'   Zustandsvariable).
#' @param value Zielwert: bei \code{view_mean} und \code{view_vol} in der
#'   Einheit der Spalte (bei Kursdaten Prozent je Periode), bei
#'   \code{view_prob} eine Wahrscheinlichkeit als Anteil (0.2 = 20 %). Eine
#'   endliche Zahl; bei \code{view_vol} >= 0, bei \code{view_prob} zwischen 0
#'   und 1 (sonst Fehler).
#' @param expr Ereignis als Zeichenkette, ein R-Ausdruck ueber die
#'   Spaltennamen der Szenario-Tabelle, der einen logischen Wert je
#'   Szenario liefert (z. B. \code{"aktien < -5 & inflation > 3"}).
#'   Seit 1.6.4 in R, Python und Julia gleich im gemeinsamen Ausdrucksumfang wie
#'   die Regeltexte von [tactical_rules()]; auch eine Funktion der
#'   Szenario-Tabelle (Ergebnis ein Wert je Szenario).
#' @param op Art der Bedingung: \code{"="} (Standard), \code{"<="} oder
#'   \code{">="}. Seit 1.6.5 genau einer dieser Texte (bis 1.6.4 wurde z. B.
#'   \code{"<"} still als \code{"<="} genommen).
#' @param var1,var2 \code{view_cor} (seit 1.6.5): zwei verschiedene
#'   Spaltennamen; \code{value} ist dort eine Korrelation zwischen -1 und 1.
#' @param vars \code{view_rank} (seit 1.6.5): mindestens zwei Spaltennamen,
#'   absteigend nach Erwartungswert (\code{vars[1] >= vars[2] >= ...}).
#' @return Liste mit \code{type} (\code{"mean"}, \code{"prob"}, \code{"vol"},
#'   \code{"cor"} oder \code{"rank"}), \code{var} bzw. \code{expr},
#'   \code{value} und \code{op}. \code{view_vol} mit \code{value = 0} gibt
#'   seit 1.6.5 einen Hinweis (die Gewichte fallen auf Szenarien mit genau dem
#'   Mittelwert); die Korrelation im Ergebnis ist fuer eine Spalte ohne
#'   Streuung \code{NA} (ohne englische Rohwarnung).
#' @seealso [scenario_entropy_pooling()], [scenario_risk()].
#' @examples
#' set.seed(1); X <- data.frame(aktien = rnorm(1000, 0.15, 2), anleihen = rnorm(1000, 0.05, 0.6))
#' v <- list(view_mean("aktien", -0.2), view_prob("aktien < -2", 0.15, ">="),
#'           view_vol("anleihen", 0.8))
#' ep <- scenario_entropy_pooling(X, c("aktien", "anleihen"), v)
#' ep$summary
#' # Korrelation und Rangfolge (seit 1.6.5)
#' ep2 <- scenario_entropy_pooling(X, c("aktien", "anleihen"),
#'   list(view_cor("aktien", "anleihen", -0.3), view_rank(c("anleihen", "aktien"))))
#' ep2$summary
#' @name views
NULL

#' @rdname views
#' @export
view_mean <- function(var, value, op = c("=", "<=", ">=")) {
  chk_name1(var, "view_mean", "var")                              # seit 1.6.4
  list(type = "mean", var = var, value = .view_value(value, "view_mean"), op = .view_op(op, "view_mean"))
}

# op der Annahmen: genau einer von "=", "<=", ">=" (seit 1.6.5: bis 1.6.4 match.arg mit
# Teilabgleich, "<" wurde still "<=", und englische Rohmeldungen)
.view_op <- function(op, fn) {
  if (identical(op, c("=", "<=", ">="))) return("=")
  chk_choice(op, fn, "op", c("=", "<=", ">="))
  op
}

#' Zielwert einer Annahme pruefen (eine endliche Zahl, ggf. mit Bereich)
#' @keywords internal
#' @noRd
.view_value <- function(value, what, lo = -Inf, hi = Inf) {
  if (is.factor(value) || !is.numeric(value) || length(value) != 1 || !is.finite(value) || value < lo || value > hi)   # seit 1.6.4 ohne Wert
    stop(chk_msg("c.m_view_value", what, if (is.finite(lo) && is.finite(hi)) sprintf(" zwischen %g und %g", lo, hi) else if (is.finite(lo)) sprintf(" >= %g", lo) else ""))
  value
}

#' @rdname views
#' @export
view_prob <- function(expr, value, op = c("=", "<=", ">=")) {
  if (!is.function(expr)) chk_name1(expr, "view_prob", "expr")   # seit 1.6.4; Funktion auch in R erlaubt
  list(type = "prob", expr = expr, value = .view_value(value, "view_prob", 0, 1), op = .view_op(op, "view_prob"))
}

#' @rdname views
#' @export
view_vol <- function(var, value, op = c("=", "<=", ">=")) {
  chk_name1(var, "view_vol", "var")                               # seit 1.6.4
  value <- .view_value(value, "view_vol", 0); op <- .view_op(op, "view_vol")
  if (value == 0) message(chk_msg("c.view_vol0", "view_vol"))     # seit 1.6.5
  list(type = "vol", var = var, value = value, op = op)
}

#' @rdname views
#' @export
view_cor <- function(var1, var2, value, op = c("=", "<=", ">=")) {
  # seit 1.6.5 (Meucci 2008): Korrelation zweier Spalten bei festen Mitteln und Standardabweichungen
  fn <- "view_cor"
  chk_name1(var1, fn, "var1"); chk_name1(var2, fn, "var2")
  if (identical(var1, var2)) chk_stop("c.view_gleich", fn)
  list(type = "cor", var = c(var1, var2), value = .view_value(value, fn, -1, 1), op = .view_op(op, fn))
}

#' @rdname views
#' @export
view_rank <- function(vars) {
  # seit 1.6.5 (Meucci 2008): Rangfolge der Erwartungswerte, vars[1] >= vars[2] >= ...
  fn <- "view_rank"
  .e4_names(vars, fn, "vars", no_date = FALSE)
  if (length(vars) < 2L) chk_stop("c.view_rang", fn)
  list(type = "rank", var = vars, value = 0, op = ">=")
}

#' Szenario-Matrix aus Daten (Renditen in Prozent je Periode, Zustaende verzoegert)
#' @keywords internal
#' @noRd
.scen_frame <- function(x, assets, states, frequency, fn) {
  # seit 1.6.4 vor der Rechnung: Namen ohne NA, doppelte und 'date', keine gemeinsame Spalte; Kursdaten wie
  # .e4_data, eine fertige Tabelle bzw. Matrix nur mit Zahlenspalten
  .e4_names(assets, fn, "assets")
  .e4_names(states, fn, "states", null_ok = TRUE)
  .e4_disjoint(assets, states, fn, "assets", "states")
  if (is.data.frame(x) && "date" %in% names(x)) .e4_data(x, c(assets, states), fn)
  else if (is.data.frame(x)) { chk_cols(x, c(assets, states), fn); for (k in c(assets, states)) .e4_numcol(x, k, fn) }
  else if (is.matrix(x) && is.numeric(x)) chk_cols(as.data.frame(x), c(assets, states), fn)   # seit 1.6.5 auch ohne Namen (V1, ...)
  else chk_stop("e4.szenarien", fn)
  if (is.data.frame(x) && "date" %in% names(x)) {
    if (nrow(x) < 2L) chk_stop("e4.wenige", fn)                   # seit 1.6.4 (0 oder 1 Zeile)
    rd <- .dep_returns(x, assets, states, frequency)
    for (a in assets) rd[[a]] <- .bcs_rv(5, rd[[a]])               # Renditen in Prozent (seit 1.6.7 im Kern)
    rd <- rd[stats::complete.cases(rd), , drop = FALSE]
    if (nrow(rd) < 2L) chk_stop("e4.wenige", fn)
    return(rd)
  }
  S <- as.data.frame(x)
  # seit 1.6.5: fertige Szenario-Tabelle nur mit endlichen Werten (bis 1.6.4 Rohfehler bzw. still Inf/NaN)
  for (k in c(assets, states)) if (!all(is.finite(S[[k]]))) chk_stop("e3.werte", fn, sprintf("Spalte '%s'", k))
  S
}

#' Entropy Pooling: Szenarien auf eigene Annahmen umgewichten
#'
#' Sucht die Szenario-Wahrscheinlichkeiten \eqn{q}, die alle Annahmen erfuellen
#' und dabei der Ausgangsverteilung \eqn{p} (Standard: gleichgewichtete
#' Historie) am naechsten kommen,
#' \deqn{\min_q \sum_j q_j \log(q_j / p_j)\quad\text{u. d. N.}\quad Aq = b,\; Gq \le h,\; \textstyle\sum q = 1.}
#' Geloest ueber das duale Problem (projizierter BFGS der C-Bibliothek von SimLev). Damit lassen sich Fragen
#' stellen wie: "Wie sieht die gemeinsame Verteilung von Aktien und Anleihen
#' aus, wenn die Inflation im Mittel 5 % betraegt?" - alle Abhaengigkeiten
#' bleiben aus der Historie erhalten, nur die Gewichte der Szenarien aendern
#' sich. Sind die Annahmen nicht (genau genug) erfuellbar, gibt die Funktion
#' eine Warnung aus. Seit 1.7.0 wird jede Annahme an ihrer eigenen Groesse
#' geprueft: verfehlt gilt eine Bedingung, wenn ihre Abweichung 1e-4 mal das
#' Groessere aus ihrem Zielwert und der Streuung ihrer Groesse unter der
#' Ausgangsverteilung uebersteigt (bis 1.6.6 eine Schwelle nach der groessten
#' Annahme, so dass eine unerfuellbare Annahme neben einer Annahme in grossen
#' Einheiten ohne Warnung blieb). Eine zweite Warnung kommt, wenn die Loesung
#' fast das ganze Gewicht auf ein Szenario legt (\code{effective_n < 2}).
#' Genauigkeit: Der Optimierer trifft erfuellbare Annahmen auf etwa 1e-8 bis
#' 4e-8 (relativ zu \code{max(1, |Zielwert|)}), nicht auf Rechengenauigkeit;
#' eine andere Reihenfolge der Szenarien aendert die Wahrscheinlichkeiten um
#' bis zu etwa 1e-9.
#'
#' Szenarien: Bei einem data.frame mit Spalte \code{date} wird je Periode
#' ein Szenario gebildet. Die Kurse werden wie in [dependence_analysis()]
#' aufbereitet (Fortschreiben fehlender Werte, letzte Zeile je ISO-Woche
#' bzw. Kalendermonat) und in einfache Renditen in Prozent je Periode
#' umgerechnet, \eqn{100 (P_t / P_{t-1} - 1)}; Zustandsspalten gehen mit dem
#' Wert am Ende der Vorperiode ein, Perioden mit fehlenden Werten entfallen.
#' Jede andere Eingabe wird unveraendert als Szenario-Tabelle verwendet
#' (eine Zeile je Szenario, Einheiten wie geliefert).
#'
#' @param x data.frame mit Spalte \code{date} (Date) und Kursspalten
#'   (Kursniveaus; Renditen werden gebildet) oder eine fertige
#'   Szenario-Tabelle (data.frame oder Matrix ohne \code{date}, z. B.
#'   simulierte Renditen).
#' @param assets Zeichenvektor der Anlagespalten (bei Kursdaten Kursspalten).
#' @param views Liste von Annahmen aus [view_mean()], [view_prob()],
#'   [view_vol()], [view_cor()] und [view_rank()]; eine leere Liste liefert
#'   die Ausgangsverteilung.
#' @param states Zeichenvektor der Zustandsspalten (z. B. Inflation, in ihrer
#'   eigenen Einheit), bei Kursdaten verzoegert wie in
#'   [dependence_analysis()]. \code{NULL} (Standard) = keine.
#' @param frequency Renditefrequenz bei Kursdaten: \code{"week"} (Standard,
#'   ISO-Woche), \code{"day"} oder \code{"month"}; bei einer fertigen
#'   Tabelle nur Beschriftung.
#' @param prior Ausgangswahrscheinlichkeiten als numerischer Vektor mit
#'   einem Wert je Szenario (also je Zeile nach der Aufbereitung; andere
#'   Laengen, negative oder nicht endliche Werte sind ein Fehler), wird auf
#'   Summe 1 normiert. \code{NULL} (Standard) = gleichverteilt.
#' @return Objekt der Klasse \code{SimLevScenarios}, eine Liste mit
#'   \code{scenarios} (Szenario-Tabelle; bei Kursdaten mit \code{date},
#'   Renditen in Prozent je Periode und Zustaenden), \code{prob} (neue
#'   Wahrscheinlichkeiten, Summe 1), \code{prior}, \code{effective_n}
#'   (effektive Szenarioanzahl \eqn{\exp(H)}, H = Entropie von
#'   \code{prob}), \code{summary} (data.frame je Anlage und Zustand:
#'   \code{var}, \code{mean_prior}, \code{mean_post}, \code{sd_prior},
#'   \code{sd_post}, in der Einheit der Spalte), \code{correlation}
#'   (Korrelationsmatrix der Anlagen nachher), \code{assets}, \code{states},
#'   \code{views}, \code{frequency} und \code{kind} (\code{"entropy_pooling"}).
#'   Methode \code{print}.
#' @seealso [view_mean()], [view_prob()], [view_vol()],
#'   [scenario_risk()], [scenario_copula()], [dependence_analysis()].
#' @references Meucci, A. (2008), Fully Flexible Views: Theory and Practice,
#'   Risk 21(10), 97-102.
#' @examples
#' set.seed(1); X <- data.frame(aktien = rnorm(1000, 0.15, 2), anleihen = rnorm(1000, 0.05, 0.6))
#' ep <- scenario_entropy_pooling(X, c("aktien", "anleihen"), list(view_mean("aktien", -0.2)))
#' ep
#' @export
scenario_entropy_pooling <- function(x, assets, views, states = NULL, frequency = c("week", "day", "month"), prior = NULL) {
  frequency <- .sl_arg(frequency, "scenario_entropy_pooling")
  fn <- "scenario_entropy_pooling"
  env <- parent.frame()                                           # freie Namen der Ausdruecke
  if (!is.list(views) || is.data.frame(views) || !all(vapply(views, function(v) is.list(v) && length(v$type) == 1L &&
                                                                 isTRUE(v$type %in% c("mean", "prob", "vol", "cor", "rank")), TRUE)))
    chk_stop("e4.views", fn)                                      # seit 1.6.4
  S <- .scen_frame(x, assets, states, frequency, fn)
  Tn <- nrow(S)
  if (!is.null(prior) && (is.factor(prior) || !is.numeric(prior) || length(prior) != Tn || any(!is.finite(prior)) || any(prior < 0) || sum(prior) <= 0))
    stop(chk_msg("m.scenario_entropy_pooling", Tn))   # seit 1.6.4 ohne Wert
  vars <- intersect(c(assets, states), names(S))
  mean_view <- vol_view <- stats::setNames(rep(NA_real_, length(vars)), vars)
  for (v in views) if (v$type == "mean" && v$op == "=") mean_view[v$var] <- v$value
  for (v in views) if (v$type == "vol" && v$op == "=") vol_view[v$var] <- v$value
  # seit 1.6.7 im Kern (core/slc_scen.cpp, sl_scen_ep_prep): p = prior / sum(prior), m0 = sum(p x), sd_of um mu_of
  X <- vapply(vars, function(v) as.double(S[[v]]), numeric(Tn)); dim(X) <- c(Tn, length(vars))
  own <- !is.na(mean_view[vars])
  pr <- .Call(C_sl_scen_ep_prep, X, if (is.null(prior)) NULL else as.double(prior), as.integer(own),
              as.double(ifelse(own, mean_view[vars], 0)))
  p <- pr$p; names(p) <- names(prior); m0 <- stats::setNames(pr$m0, vars)
  # seit 1.6.5: Korrelation mit festen Mitteln und Standardabweichungen (aus Annahmen mit op "=", sonst
  # aus der Ausgangsverteilung); Rangfolge als Ungleichungen der Mittel benachbarter Spalten
  mu_of <- function(k) if (is.na(mean_view[k])) m0[k] else mean_view[k]
  sd_of <- function(k) if (!is.na(vol_view[k])) vol_view[k] else pr$sdc[match(k, vars)]
  views0 <- views
  views <- unlist(lapply(views, function(v) {
    if (identical(v$type, "rank")) lapply(seq_len(length(v$var) - 1L), function(j)
      list(type = "rank", var = v$var[j:(j + 1L)], value = 0, op = ">=")) else list(v) }), recursive = FALSE)
  for (v in views) if (v$type %in% c("cor", "rank")) { miss <- setdiff(v$var, vars)
    if (length(miss)) stop(chk_msg("c.m_sd_of", miss[1])) }
  # seit 1.6.5: view_cor haelt Mittel und Streuung beider Spalten fest (Gleichungen an das
  # Mittel mu_of und das zweite Moment um mu_of mit sd_of wie in der Korrelationsbedingung), sonst verschieben sich
  # Mittel und Streuungen und die Korrelation danach trifft die Annahme nicht; eigene Annahmen gehen vor (Mittel:
  # view_mean oder view_rank mit der Spalte, Streuung: view_vol); angehaengt nach allen Annahmen, je Spalte in der
  # Reihenfolge des ersten Auftretens erst alle Mittel, dann alle Streuungen
  cv <- unique(unlist(lapply(views, function(v) if (v$type == "cor") v$var)))
  if (length(cv)) {
    own_m <- unlist(lapply(views, function(v) if (v$type %in% c("mean", "rank")) v$var))
    own_v <- unlist(lapply(views, function(v) if (v$type == "vol") v$var))
    views <- c(views,
      lapply(setdiff(cv, own_m), function(k) list(type = "mean", var = k, value = unname(mu_of(k)), op = "=")),
      lapply(setdiff(cv, own_v), function(k) list(type = "vol", var = k, value = unname(sd_of(k)), op = "=")))
  }
  rx <- if (any(vapply(views, function(v) v$type == "prob" && is.character(v$expr), TRUE))) .e5_rexpr_env(env)
  # seit 1.6.7: Zeilen der Annahmen auf vars rechnet der Kern (Bauplan art/j1/j2/c1/c2/s1/s2); view_prob und Annahmen
  # auf weiteren Spalten der Tabelle kommen als fertige Zeilen (Spalten von F)
  fz <- list()
  rows <- lapply(views, function(v) {
    j <- match(v$var, vars)
    r <- switch(v$type,
      mean = if (!is.na(j[1])) list(art = 1L, j1 = j[1], f = S[[v$var]]) else list(art = 0L, f = S[[v$var]]),
      cor = list(art = 3L, j1 = j[1], j2 = j[2], c1 = mu_of(v$var[1]), c2 = mu_of(v$var[2]), f = 0),
      rank = list(art = 4L, j1 = j[1], j2 = j[2], f = 0),
      prob = list(art = 0L, f = as.numeric(if (is.function(v$expr)) v$expr(S)               # seit 1.6.4 auch eine Funktion
                                           else .regel_fang(eval(.e5_rexpr_parse(v$expr), .sp_rexpr_data(S, rx), rx), "view_prob", v$expr))),   # RExpr-Umfang wie tactical_rules (59)
      vol = if (!is.na(j[1])) list(art = 2L, j1 = j[1], c1 = mu_of(v$var), f = S[[v$var]])
            else { mu <- if (is.na(mean_view[v$var])) m0[v$var] else mean_view[v$var]; sv <- S[[v$var]]
                   # seit 1.6.7: Spalte ohne Zahlen in allen Sprachen mit derselben Meldung abgelehnt
                   if (!(is.numeric(sv) || is.logical(sv)) || is.factor(sv)) stop(chk_msg("c.m_sd_of", v$var))
                   list(art = 0L, f = .bcs_rv(6, sv, mu)) },
      stop(chk_msg("m.sd_of")))
    f <- r$f
    if (is.null(f) || (length(f) != Tn && !(r$art %in% 3:4))) stop(chk_msg("c.m_sd_of", v$var %||% (if (is.function(v$expr)) "<Funktion>" else v$expr)))
    if (v$type == "vol" && !(is.numeric(v$value) && v$value >= 0)) stop(chk_msg("c.m_sd_of_2"))
    sg <- switch(v$op, "=" = 0, "<=" = 1, ">=" = -1)
    ff <- if (sg == -1) -f else f                                 # Vorzeichen dreht der Kern; hier nur die Prüfung von op
    if (r$art == 0L) { fz[[length(fz) + 1L]] <<- f; r$j1 <- length(fz) }
    list(art = r$art, j1 = r$j1, j2 = r$j2 %||% 0L, c1 = r$c1 %||% 0, c2 = r$c2 %||% 0,
         b = if (r$art == 0L && v$type == "vol") .bcs_rv(0, c(v$value, v$value), 1L, 1L) else v$value,
         s1 = if (v$type == "cor") sd_of(v$var[1]) else 0, s2 = if (v$type == "cor") sd_of(v$var[2]) else 0, sg = sg)
  })
  b <- vapply(rows, `[[`, 0, "b")
  ii <- function(k) vapply(rows, function(r) as.integer(r[[k]]), 0L)
  dd <- function(k) vapply(rows, function(r) as.double(r[[k]]), 0)
  Fm <- if (length(fz)) .sl_dmat(do.call(cbind, fz)) else matrix(0, Tn, 0L)
  # seit 1.6.7 im Kern (sl_scen_ep_solve): duale Aufgabe mit dem Optimierer (projizierter BFGS), Erfüllung,
  # effektive Anzahl
  es <- .Call(C_sl_scen_ep_solve, X, Fm, ii("art"), ii("j1"), ii("j2"), dd("c1"), dd("c2"), as.double(b), dd("s1"),
              dd("s2"), ii("sg"), p, 1L)
  q <- es$q; names(q) <- names(p)
  # seit 1.6.7 (Regel 1 des Kerns): jede Annahme an ihrer eigenen Groesse geprueft (bis 1.6.6 eine Schwelle nach der
  # groessten Annahme), Zahl der verfehlten Bedingungen; Warnung, wenn die Loesung fast alles auf ein Szenario legt
  if (bitwAnd(es$code, 1L)) warning(chk_msg("c.m_gr", sprintf("%.2e", es$vmax), bitwShiftR(es$code, 2L)))
  if (bitwAnd(es$code, 2L)) warning(chk_msg("c.ep_effn", sprintf("%.2f", es$effn)))
  # seit 1.6.7 im Kern (sl_scen_wstats): Zusammenfassung; Korrelation nachher, Varianz 0 als NA ohne die englische
  # Rohwarnung von cov2cor (seit 1.6.5)
  ws <- .Call(C_sl_scen_wstats, X, length(assets), p, q)
  summ <- data.frame(var = vars, mean_prior = ws$summ[, 1], mean_post = ws$summ[, 2], sd_prior = ws$summ[, 3],
                     sd_post = ws$summ[, 4], row.names = NULL, stringsAsFactors = FALSE)
  Cr <- ws$R; dimnames(Cr) <- list(assets, assets)
  if (ws$cw != 0L)
    .sl_st_warn(gettext("diag(V) had non-positive or NA entries; the non-finite result may be dubious", domain = "R-stats"),
                if (ws$cw == 1L) quote(stats::cov2cor(C)) else quote(stats::cov2cor(C[okv, okv, drop = FALSE])))
  structure(list(scenarios = S, prob = q, prior = p, assets = assets, states = states, views = views0,
                 effective_n = es$effn, summary = summ,
                 correlation = Cr, frequency = frequency, kind = "entropy_pooling"),
            class = "SimLevScenarios")
}

#' Szenarien aus einer Copula mit empirischen Raendern
#'
#' Passt eine t-Copula (oder Gauss-Copula) an die Periodenrenditen an:
#' Korrelationsmatrix aus Kendalls Tau (\eqn{\rho = \sin(\pi\tau/2)}),
#' Freiheitsgrade per Profil-Likelihood auf den Raengen, Raender empirisch.
#' Mit \code{stress} wird bedingt simuliert: Die genannten Anlagen werden in
#' ein Quantilband gezwungen (z. B. Aktien in ihre schlechtesten 5 % der
#' Wochen), die uebrigen folgen der bedingten Copula-Verteilung - so zeigt
#' sich, was die Abhaengigkeitsstruktur fuer die anderen Anlagen in solchen
#' Phasen erwarten laesst (einschliesslich gemeinsamer Abstuerze bei der
#' t-Copula).
#'
#' Die Periodenrenditen werden wie bei [scenario_entropy_pooling()] gebildet
#' (einfache Renditen in Prozent je Periode aus Kursdaten; eine fertige
#' Tabelle ohne \code{date} wird unveraendert verwendet). Die Raender sind
#' die empirischen Quantilfunktionen mit linearer Interpolation; simulierte
#' Werte liegen daher nie ausserhalb der historischen Spannweite. Die
#' Freiheitsgrade werden im Bereich 2.1 bis 100 gesucht; liegen sie an der
#' Obergrenze 100, gibt die Funktion seit 1.6.6 einen Hinweis (die Daten sind
#' dann von der Gauss-Copula kaum zu unterscheiden). Bei einer Anlage in
#' \code{stress} wird ihr Quantil gleichverteilt im Band gezogen; bei mehreren
#' werden deren Werte gemeinsam aus der Copula gezogen und nur Ziehungen
#' behalten, die in allen Baendern liegen (Verwerfungsverfahren, exakt
#' bedingt; bei einer gemeinsamen Trefferquote, die nach 5e7 Ziehungen keine
#' \code{n} Treffer liefert, bricht die Funktion ab; seit 1.7.0 schon frueher,
#' sobald die bisherige Trefferquote auch mit einem Zuschlag von rund fuenf
#' Standardabweichungen keine \code{n} Treffer bis 5e7 Ziehungen erwarten
#' laesst).
#'
#' Seit 1.6.6 (neuer Weg mit \code{families}, \code{structure} oder
#' \code{copula}): Paar- bzw. Vine-Copula aus [copula_vine_fit()], Simulation
#' ueber die inverse Rosenblatt-Transformation (je Szenario d gleichverteilte
#' Zahlen in der Ziehreihenfolge der Vine). Mit \code{stress} steht die
#' Stress-Anlage mit dem schmalsten Band (Gleichstand: die zuerst genannte) vorn
#' in der Ziehreihenfolge und wird gleichverteilt im Band gezogen; jede Vine
#' erlaubt jede Reihe als erste, das Modell bleibt dasselbe wie ohne
#' \code{stress}. Weitere Stress-Anlagen stehen so frueh wie moeglich; eine
#' Ziehung wird verworfen, sobald eine ihr Band verfehlt (exakt bedingt;
#' Obergrenze 5e7 Ziehungen wie oben, Hinweis bei mehr als 100 Ziehungen je
#' Szenario). Ohne die neuen Angaben rechnet die Funktion Bit fuer Bit wie bis
#' 1.6.5.
#'
#' @param x data.frame mit Spalte \code{date} (Date) und Kursspalten
#'   (Kursniveaus) oder fertige Tabelle von Periodenrenditen ohne
#'   \code{date}.
#' @param assets Zeichenvektor der Kurs- bzw. Renditespalten.
#' @param n Anzahl Szenarien (ganze Zahl, Standard 10000).
#'   Seit 1.6.4 hoechstens 10^8.
#' @param family Copula: \code{"t"} (Standard) oder \code{"gaussian"} (eine
#'   elliptische Copula fuer alle Reihen; nicht zusammen mit \code{families},
#'   \code{structure} oder \code{copula}).
#' @param stress Optional benannte Liste von Quantilbaendern je Anlage als
#'   Anteile \code{c(von, bis)} mit 0 <= von < bis <= 1, z. B.
#'   \code{list(aktien = c(0, 0.05))} (schlechteste 5 % der Perioden).
#'   Unbenannte Eintraege, unbekannte Anlagen und ungueltige Baender sind ein
#'   Fehler.
#'   \code{NULL} (Standard) = unbedingte Simulation.
#' @param frequency Renditefrequenz bei Kursdaten: \code{"week"} (Standard,
#'   ISO-Woche), \code{"day"} oder \code{"month"}.
#' @param seed Startwert der Ziehung. Mit Startwert (ganze Zahl, \eqn{|seed| < 2^{53}}) ist das Ergebnis reproduzierbar und der
#'   Zufallszustand von SimLev bleibt unveraendert; mit \code{NULL} wird genau einmal ein
#'   Startwert aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]), wiederholte
#'   Aufrufe liefern dann verschiedene Ergebnisse. \code{set.seed()} wirkt nicht.
#' @param families Seit 1.6.6: Kandidaten je Paar wie in [copula_vine_fit()]
#'   (\code{"all"} oder Namen; ein Name ohne Rotation steht fuer alle zum
#'   Vorzeichen von Kendalls Tau passenden Drehungen). Mit \code{families},
#'   \code{structure} oder \code{copula} rechnet die Funktion mit einer
#'   Paar-Copula (zwei Reihen) bzw. Vine-Copula (ab drei Reihen) statt der einen
#'   elliptischen Copula. \code{NULL} (Standard) = bisheriger Weg.
#' @param structure Seit 1.6.6: \code{"rvine"}, \code{"cvine"} oder
#'   \code{"dvine"} (ab drei Reihen; ohne Angabe bei gesetztem \code{families}
#'   \code{"rvine"}). \code{NULL} (Standard) = bisheriger Weg, sofern
#'   \code{families} und \code{copula} fehlen.
#' @param truncation,criterion,independence Seit 1.6.6: wie in
#'   [copula_vine_fit()] (Kuerzung, \code{"aic"} oder \code{"bic"},
#'   Unabhaengigkeitstest); nur zusammen mit \code{families} oder
#'   \code{structure}.
#' @param copula Seit 1.6.6: fertige Anpassung aus [copula_vine_fit()] an
#'   dieselben \code{assets} (wiederverwendbar fuer mehrere Stress-Faelle; die
#'   Raender kommen aus \code{x}). Dann sind \code{families},
#'   \code{structure}, \code{truncation}, \code{criterion} und
#'   \code{independence} nicht anzugeben.
#' @return Objekt der Klasse \code{SimLevScenarios} mit \code{scenarios}
#'   (data.frame mit \code{n} Zeilen, eine Spalte je Anlage, in der Einheit
#'   der Eingangsrenditen, bei Kursdaten Prozent je Periode), \code{prob}
#'   und \code{prior} (je 1 / n), \code{effective_n} (= n), \code{copula}
#'   (Liste: \code{family}, \code{correlation}, \code{df}; \code{Inf} bei
#'   \code{"gaussian"}; seit 1.6.6 im neuen Weg \code{family} = Struktur
#'   \code{"rvine"}/\code{"cvine"}/\code{"dvine"} bzw. Name der Paar-Copula,
#'   \code{correlation} = \eqn{\sin(\pi\tau/2)} (nur beschreibend),
#'   \code{df} = \code{NA} und \code{vine} (Ergebnis von
#'   [copula_vine_fit()]) bzw. bei zwei Reihen \code{pair} (Tabelle der
#'   Paar-Copula) und \code{criterion}), \code{stress}, \code{summary} (\code{var},
#'   \code{mean_prior}, \code{sd_prior} der Historie, \code{mean_post},
#'   \code{sd_post} der Szenarien), \code{correlation} (Pearson-Korrelation
#'   der Szenarien), \code{assets}, \code{frequency}, \code{kind}
#'   (\code{"copula"}). Methode \code{print}; weiter mit [scenario_risk()].
#' @seealso [scenario_risk()], [scenario_entropy_pooling()], [copula_fit()],
#'   [scenario_crisis()], [copula_vine_fit()].
#' @examples
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' e <- rnorm(n)
#' d$aktien <- 100 * cumprod(1 + 0.01 * e)
#' d$anleihen <- 100 * cumprod(1 + 0.004 * (0.3 * e + rnorm(n)))
#' cs <- scenario_copula(d, c("aktien", "anleihen"), n = 2000,
#'                        stress = list(aktien = c(0, 0.05)), seed = 1)
#' cs
#' scenario_risk(cs, c(aktien = 0.6, anleihen = 0.4))
#' d$gold <- 100 * cumprod(1 + 0.008 * rt(n, 4) / 2)
#' cv <- scenario_copula(d, c("aktien", "anleihen", "gold"), n = 2000, families = "all",
#'                        stress = list(aktien = c(0, 0.05)), seed = 1)
#' cv
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Eine Anlage ohne Schwankung (Standardabweichung der Renditen hoechstens 1e-10 je Periode, z. B. konstanter Kurs
#'   oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.
#' @export
scenario_copula <- function(x, assets, n = 10000L, family = c("t", "gaussian"), stress = NULL,
                             frequency = c("week", "day", "month"), seed = NULL, families = NULL, structure = NULL,
                             truncation = NULL, criterion = c("aic", "bic"), independence = NULL, copula = NULL) {
  # seit 1.6.6: Paar- bzw. Vine-Copula nur mit families, structure oder copula; ohne
  # diese Angaben wie bisher (eine elliptische Copula, gleiche Bits)
  if (!is.null(families) || !is.null(structure) || !is.null(copula))
    return(.scen_copula_vine(x, assets, n, family, stress, frequency, seed, families, structure, truncation, criterion,
                             independence, copula))
  if (!is.null(truncation) || !identical(criterion, c("aic", "bic")) || !is.null(independence))
    stop(chk_msg("co2.copula_alt"))
  family <- .sl_arg(family, "scenario_copula"); frequency <- .sl_arg(frequency, "scenario_copula")
  fn <- "scenario_copula"
  .e4_count(n, fn, "n")
  S <- .scen_frame(x, assets, NULL, frequency, fn)
  X <- as.matrix(S[, assets, drop = FALSE]); k <- ncol(X); Tn <- nrow(X)
  .flach_stop(fn, X, assets)                     # seit 1.6.7: Reihe ohne Schwankung -> Abbruch mit Spaltennamen
  # seit 1.6.7 im Kern (core/slc_scen.cpp, sl_scen_cop_fit): Pseudo-Beobachtungen, Kendall-Matrix, R = sin(pi tau / 2)
  # mit Eigenwertkorrektur, nu der t-Copula (Suchbereich 2.1 bis 100) und Randhinweis als Merker
  storage.mode(X) <- "double"
  th <- if (family == "t") .sl_nthreads() else 1L
  ft <- .Call(C_sl_scen_cop_fit, X, if (family == "t") 0L else 1L, th)
  if (ft$sdk) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"), quote(stats::cor(x, method = "kendall")))
  R <- ft$R; if (!ft$korr) dimnames(R) <- list(assets, assets)
  nu <- ft$nu
  # seit 1.6.6: Hinweis, wenn nu im letzten Promille des Suchbereichs an der
  # Obergrenze 100 liegt (Szenarien unveraendert; wie der Randhinweis von copula_fit)
  if (bitwAnd(ft$rand, 1L)) message(chk_msg("bi.copula_nu_rand", fn, format(nu, digits = 6)))
  if (!is.null(stress)) .scen_stress_check(stress, assets, Tn, fn)
  rs <- .sl_main_stream(seed, "scenario_copula")                                   # Hauptstrom
  st <- if (is.null(stress)) integer(0) else match(names(stress), assets)
  lo <- if (is.null(stress)) numeric(0) else vapply(stress, function(b) as.numeric(b[1]), 0, USE.NAMES = FALSE)
  hi <- if (is.null(stress)) numeric(0) else vapply(stress, function(b) as.numeric(b[2]), 0, USE.NAMES = FALSE)
  # seit 1.6.7 im Kern (sl_scen_cop_draw): Ziehung ohne, mit einem und mit mehreren Bändern (Verwerfung, höchstens
  # 5e7 Zeilen), übrige Anlagen bedingt
  r <- .sl_draw(C_sl_scen_cop_draw, rs, as.double(n), R, as.double(nu), as.integer(st), lo, hi, th)
  if (r[[2]] < n) stop(chk_msg("c.m_draw", sprintf("%.1e", r[[2]] / r[[3]]), sprintf("%.0e", r[[3]])))
  .scen_cop_out(X, r[[1]], n, if (is.finite(nu)) 0L else 1L, nu, th, assets, frequency, stress,
                list(family = family, correlation = R, df = nu))
}

# Ränder, Zusammenfassung und Ergebnisobjekt beider Wege (seit 1.6.7 im Kern, sl_scen_cop_margins): Y[, j] =
# approx((1:T - 0.5) / T, sort(X[, j]), V[, j], rule = 2)$y mit V = pt bzw. pnorm der Ziehung (art 0, 1) oder der
# gleichverteilten Ziehung der Vine (art 2)
.scen_cop_out <- function(X, Z, n, art, nu, th, assets, frequency, stress, cop) {
  storage.mode(X) <- "double"
  m <- .Call(C_sl_scen_cop_margins, X, Z, art, as.double(nu), th)
  Y <- m$Y; colnames(Y) <- assets
  out <- as.data.frame(Y)
  sm <- m$summ; nmv <- function(v) stats::setNames(v, assets)
  if (m$sd0) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"), quote(stats::cor(Y)))
  C <- m$C; dimnames(C) <- list(assets, assets)
  pr <- rep(.bcs_rv(7, numeric(0), n, 1L), n)                    # gleiche Gewichte (seit 1.6.7 im Kern)
  structure(list(scenarios = out, prob = pr, prior = pr, assets = assets, states = NULL,
                 effective_n = n, copula = cop, stress = stress,
                 summary = data.frame(var = assets, mean_prior = nmv(sm[, 1]), mean_post = nmv(sm[, 2]),
                                      sd_prior = nmv(sm[, 3]), sd_post = nmv(sm[, 4]), row.names = NULL),
                 correlation = C, frequency = frequency, kind = "copula"),
            class = "SimLevScenarios")
}

# Stress-Angabe prüfen (wie der bisherige Weg; Meldungen gleich) und Randhinweis
.scen_stress_check <- function(stress, assets, Tn, fn) {
  if (!is.list(stress) || !length(stress) || is.null(names(stress)) || any(names(stress) == "") || anyDuplicated(names(stress)))
    stop(chk_msg("c.m_ll_t"))
  unk <- setdiff(names(stress), assets)
  if (length(unk)) stop(chk_msg("m.ll_t", paste0("'", unk, "'", collapse = ", "), paste(assets, collapse = ", ")))
  for (a in names(stress)) { b <- stress[[a]]
    if (is.factor(b) || !is.numeric(b) || length(b) != 2 || any(!is.finite(b)) || b[1] < 0 || b[2] > 1 || b[1] >= b[2])
      stop(chk_msg("c.m_ll_t_2", a)) }
  for (a in names(stress)) { b <- stress[[a]]
    if (b[1] < 1 / Tn || b[2] > 1 - 1 / Tn) message(chk_msg("c.copula_rand", fn, a, Tn)) }
  invisible(stress)
}

# Neuer Weg (seit 1.6.6): Paar-Copula (zwei Reihen) bzw. Vine-Copula (ab drei Reihen) aus copula_vine_fit
# bzw. copula = <SimLevVine>; Simulation im Kern (sl_vine_sim), stress nach Skizze CO §5 B
.scen_copula_vine <- function(x, assets, n, family, stress, frequency, seed, families, structure, truncation, criterion,
                              independence, copula) {
  fn <- "scenario_copula"
  if (!identical(family, c("t", "gaussian"))) stop(chk_msg("co2.copula_family"))
  frequency <- match.arg(frequency, c("week", "day", "month"))
  .e4_count(n, fn, "n")
  if (!is.null(copula)) {
    if (!inherits(copula, "SimLevVine")) stop(chk_msg("co2.copula_copula"))
    if (!is.null(families) || !is.null(structure) || !is.null(truncation) || !identical(criterion, c("aic", "bic")) ||
        !is.null(independence)) stop(chk_msg("co2.copula_fest"))
  }
  S <- .scen_frame(x, assets, NULL, frequency, fn)
  X <- as.matrix(S[, assets, drop = FALSE]); k <- ncol(X); Tn <- nrow(X)
  if (!is.null(copula) && !identical(as.character(copula$assets), as.character(assets)))
    stop(chk_msg("co2.copula_assets", paste(copula$assets, collapse = ", ")))
  if (!is.null(stress)) .scen_stress_check(stress, assets, Tn, fn)
  fit <- if (is.null(copula)) .vine_fit_X(X, assets, families, structure, truncation, criterion, independence, NULL, fn)
         else copula
  ed <- .vine_edges(fit)
  st <- if (is.null(stress)) integer(0) else match(names(stress), assets)
  lo <- if (is.null(stress)) numeric(0) else vapply(stress, function(b) as.numeric(b[1]), 0, USE.NAMES = FALSE)
  hi <- if (is.null(stress)) numeric(0) else vapply(stress, function(b) as.numeric(b[2]), 0, USE.NAMES = FALSE)
  rs <- .sl_main_stream(seed, fn)                                                   # Hauptstrom
  r <- .sl_draw(C_sl_vine_sim, rs, ed$M, as.integer(ed$var1), as.integer(ed$var2), as.integer(ed$fam),
                as.integer(ed$rot), as.double(ed$par), as.double(n), as.integer(st), lo, hi, .sl_nthreads())
  if (r[[2]] < n) stop(chk_msg("c.m_draw", sprintf("%.1e", r[[2]] / r[[3]]), sprintf("%.0e", r[[3]])))
  if (length(st) > 1L && r[[3]] > 100 * n)
    message(chk_msg("co2.copula_treffer", sprintf("%.1e", n / r[[3]]), sprintf("%.0e", r[[3]]), n))
  if (isTRUE(r[[4]])) message(chk_msg("co2.vine_umkehr", fn))
  R <- fit$tau; R[] <- .bcs_rv(8, fit$tau)                        # Korrelation aus Kendalls tau (seit 1.6.7 im Kern)
  cop <- if (k == 2L) list(family = fit$pairs$family[1], correlation = R, df = NA_real_, pair = fit$pairs,
                           criterion = fit$criterion)
         else list(family = fit$structure, correlation = R, df = NA_real_, vine = fit)
  .scen_cop_out(X, r[[1]], n, 2L, NA_real_, 1L, assets, frequency, stress, cop)
}

# Kopfzeile der Copula in print.SimLevScenarios (seit 1.6.6 auch Paar- und Vine-Copula)
.scen_copula_line <- function(x) {
  cop <- x$copula
  st <- if (length(x$stress)) paste0(", Stress: ", paste(sprintf("%s in [%g, %g]", names(x$stress),
          vapply(x$stress, `[`, 0, 1), vapply(x$stress, `[`, 0, 2)), collapse = "; ")) else ""
  if (!is.null(cop$vine)) {
    v <- cop$vine
    lab <- c(rvine = "R-Vine", cvine = "C-Vine", dvine = "D-Vine")[[v$structure]]
    return(sprintf("Copula: %s, %d Reihen, %d Paare (%s), Kriterium %s%s", lab, length(v$assets), nrow(v$pairs),
                   .vine_counts(v$pairs$family), toupper(v$criterion), st))
  }
  if (!is.null(cop$pair)) return(sprintf("Copula: Paar-Copula %s, Kriterium %s%s", cop$family, toupper(cop$criterion), st))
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
#' Wert erreicht. Der CVaR ist der erwartete Verlust in der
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
#' @return Benannter numerischer Vektor: \code{mean}, \code{volatility},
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
  # Grenzszenario anteilig. Seit 1.6.7 im Kern (research_vec op 25)
  stats::setNames(.research_vec(25L, c(r, q), c(length(r), alpha), 8L),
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
#' fehlendem Startkurs einer Anlage) werden uebersprungen; liegt keine im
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
#'   (maximaler Drawdown des Portfolios im Fenster in Prozent, negativ),
#'   \code{days_to_recover} (Kalendertage ab Fensterende, bis der
#'   Kaufen-und-Halten-Wert des Portfolios (auch bei \code{rebalance =
#'   TRUE}) wieder den Wert bei Fensterbeginn erreicht; 0 = am Fensterende
#'   nicht darunter; \code{NA} =
#'   nicht erholt bzw. Daten enden) und je Anlage deren Rendite im Fenster in
#'   Prozent.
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
  # seit 1.6.7 im Kern (core/slc_scen.cpp, sl_scen_crisis): Fenster, Portfolio, Drawdown, Erholung je Krise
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
