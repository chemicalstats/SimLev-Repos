# =============================================================================
#  por_scenarios.R  —  Szenarien mit eigenen Annahmen und Stresstests
# -----------------------------------------------------------------------------
#  scenario_entropy_pooling()    gewichtet historische (oder simulierte) Szenarien so
#                       um, dass sie eigene Annahmen ("Views") erfuellen, bei
#                       minimaler relativer Entropie zur Ausgangsverteilung
#                       (Meucci 2008, Fully Flexible Probabilities)
#  view_mean(), view_prob(), view_vol()   Bausteine fuer Annahmen
#
# Diese Datei enthaelt:
#   .view_op()
#   .view_value()
#   view_cor()
#   view_rank()
# .Call-Huellen: src/b_kon.cpp (C_kon_mul); src/b_por.cpp (C_sl_scen_ep_prep, C_sl_scen_ep_solve, C_sl_scen_wstats),
#   registriert in src/init.cpp; Rechnung in slc_por_scen.cpp, slc_por_scen.h, slk_kon_research.h (Kopien von core/).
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

#' Entropy Pooling: Szenarien auf eigene Annahmen umgewichten
#'
#' Sucht die Szenario-Wahrscheinlichkeiten \eqn{q}, die alle Annahmen erfuellen
#' und dabei der Ausgangsverteilung \eqn{p} (Standard: gleichgewichtete
#' Historie) am naechsten kommen,
#' \deqn{\min_q \sum_j q_j \log(q_j / p_j)\quad\text{u. d. N.}\quad Aq = b,\; Gq \le h,\; \textstyle\sum q = 1.}
#' Geloest ueber das duale Problem (projizierter BFGS der C-Bibliothek von SimLev). Damit lassen sich Fragen
#' stellen wie: "Wie sieht die gemeinsame Verteilung von Aktien und Anleihen
#' aus, wenn die Inflation im Mittel 5 % betraegt?" - die Szenarien
#' bleiben die der Historie, nur ihre Gewichte aendern sich (damit kann sich
#' auch die Abhaengigkeit aendern). Sind die Annahmen nicht (genau genug) erfuellbar, gibt die Funktion
#' eine Warnung aus. Seit 1.7.0 wird jede Annahme an ihrer eigenen Groesse
#' geprueft: verfehlt gilt eine Bedingung, wenn ihre Abweichung 1e-4 mal das
#' Groessere aus ihrem Zielwert und der Streuung ihrer Groesse unter der
#' Ausgangsverteilung uebersteigt (bis 1.6.6 eine Schwelle nach der groessten
#' Annahme, so dass eine unerfuellbare Annahme neben einer Annahme in grossen
#' Einheiten ohne Warnung blieb). Bei \code{view_vol} ist die Bedingung das
#' zweite Moment: Zielwert ist das Quadrat des angenommenen Werts, Groesse die
#' quadrierte Abweichung vom festen Mittelwert (Varianzeinheit, nicht Einheit
#' der Annahme). Eine zweite Warnung kommt, wenn die Loesung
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
#'   Seit 1.6.6: bei \code{"day"} nur gemeinsame Handelstage aller Anlagen (Attribut \code{filled} aus \code{series_align}, ohne \code{filled} die Regel der Indikatoren; fehlende Kurse zaehlen nicht); die Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie \code{calendar = "intersect"}). Bis 1.6.5 jede Zeile mit Nullrenditen an den Feiertagen einzelner Anlagen.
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
  # seit 1.7.0 im Kern (core/slc_por_scen.cpp, sl_scen_ep_prep): p = prior / sum(prior), m0 = sum(p x), sd_of um mu_of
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
  # seit 1.7.0: Zeilen der Annahmen auf vars rechnet der Kern (Bauplan art/j1/j2/c1/c2/s1/s2); view_prob und Annahmen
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
                   # seit 1.7.0: Spalte ohne Zahlen in allen Sprachen mit derselben Meldung abgelehnt
                   if (!(is.numeric(sv) || is.logical(sv)) || is.factor(sv)) stop(chk_msg("c.m_sd_of", v$var))
                   list(art = 0L, f = .Call(C_por_sq_dev, as.numeric(sv), mu, length(sv))) },
      stop(chk_msg("m.sd_of")))
    f <- r$f
    if (is.null(f) || (length(f) != Tn && !(r$art %in% 3:4))) stop(chk_msg("c.m_sd_of", v$var %||% (if (is.function(v$expr)) "<Funktion>" else v$expr)))
    if (v$type == "vol" && !(is.numeric(v$value) && v$value >= 0)) stop(chk_msg("c.m_sd_of_2"))
    sg <- switch(v$op, "=" = 0, "<=" = 1, ">=" = -1)
    ff <- if (sg == -1) -f else f                                 # Vorzeichen dreht der Kern; hier nur die Prüfung von op
    if (r$art == 0L) { fz[[length(fz) + 1L]] <<- f; r$j1 <- length(fz) }
    list(art = r$art, j1 = r$j1, j2 = r$j2 %||% 0L, c1 = r$c1 %||% 0, c2 = r$c2 %||% 0,
         b = if (r$art == 0L && v$type == "vol") .Call(C_kon_mul, as.numeric(c(v$value, v$value)), 1L, 1L) else v$value,
         s1 = if (v$type == "cor") sd_of(v$var[1]) else 0, s2 = if (v$type == "cor") sd_of(v$var[2]) else 0, sg = sg)
  })
  b <- vapply(rows, `[[`, 0, "b")
  ii <- function(k) vapply(rows, function(r) as.integer(r[[k]]), 0L)
  dd <- function(k) vapply(rows, function(r) as.double(r[[k]]), 0)
  Fm <- if (length(fz)) .sl_dmat(do.call(cbind, fz)) else matrix(0, Tn, 0L)
  # seit 1.7.0 im Kern (sl_scen_ep_solve): duale Aufgabe mit dem Optimierer (projizierter BFGS), Erfüllung,
  # effektive Anzahl
  es <- .Call(C_sl_scen_ep_solve, X, Fm, ii("art"), ii("j1"), ii("j2"), dd("c1"), dd("c2"), as.double(b), dd("s1"),
              dd("s2"), ii("sg"), p, 1L)
  q <- es$q; names(q) <- names(p)
  # seit 1.7.0 (Regel 1 des Kerns): jede Annahme an ihrer eigenen Groesse geprueft (bis 1.6.6 eine Schwelle nach der
  # groessten Annahme), Zahl der verfehlten Bedingungen; Warnung, wenn die Loesung fast alles auf ein Szenario legt
  if (bitwAnd(es$code, 1L)) warning(chk_msg("c.m_gr", sprintf("%.2e", es$vmax), bitwShiftR(es$code, 2L)))
  if (bitwAnd(es$code, 2L)) warning(chk_msg("c.ep_effn", sprintf("%.2f", es$effn)))
  # seit 1.7.0 im Kern (sl_scen_wstats): Zusammenfassung; Korrelation nachher, Varianz 0 als NA ohne die englische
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
