# =============================================================================
#  reg_dependence.R  —  Abhaengigkeiten, Tail-Risiko und Drittvariablen
# -----------------------------------------------------------------------------
#  regime_subset()         Zeilen eines Regimes fuer Stress-Bootstraps
#
# Diese Datei enthaelt:
#   .e4_cond()
# =============================================================================


# Bedingung als Wahrheitswerte wie bisher ueber as.logical (Text "TRUE"/"FALSE", Zahlen ungleich 0 = TRUE), NA = FALSE
# (mildere Regel); Faktor, Datum, Liste und Matrix sind seit
# 1.6.4 ein Fehler
.e4_cond <- function(cond, fn) {
  ok <- is.null(dim(cond)) && !is.factor(cond) && !inherits(cond, c("Date", "POSIXt")) &&
    (is.logical(cond) || is.numeric(cond) || is.character(cond))
  if (!ok) chk_stop("e4.bedingung", fn)
  lg <- as.logical(cond)
  if (is.character(cond) && any(!is.na(cond) & is.na(lg))) chk_stop("e4.bedingung_text", fn)
  cond <- lg; cond[is.na(cond)] <- FALSE
  cond
}

#' Zeilen eines Regimes fuer Stress-Bootstraps
#'
#' Waehlt die Zeilen aus, in denen \code{condition} gilt (z. B. hohe
#' Inflation), und verwirft zu kurze Episoden. Mit Rendite-Eingabe
#' (\code{bootstrap_config(input = "returns")}) laesst sich das Ergebnis direkt
#' an [bootstrap()] oder [bootstrap_study()] uebergeben: Die Pfade bestehen
#' dann nur aus Bloecken dieses Regimes (inklusive der mitgezogenen
#' Zusatzreihen wie Zinsen). Die Episoden werden ohne Trennung
#' aneinandergehaengt; Bootstrap-Bloecke koennen daher ueber
#' Episodengrenzen hinwegreichen. Seit 1.7.0 werten Funktionen mit Kurs-Eingabe das Attribut
#' \code{episodes} aus: Renditen ueber eine Nahtstelle zwischen zwei Episoden (aus zwei weit
#' auseinanderliegenden Kursen) entfallen, mit Hinweis ([bootstrap()] und [bootstrap_study()] mit
#' \code{bootstrap_config(input = "prices")}, [dependence_analysis()], [tail_regression()],
#' [tail_covar()], [regime_hmm()], die Szenario- und Optimierungsfunktionen auf Kursen,
#' [portfolio_returns()], [bootstrap_pooled()]). Das Attribut gilt nur, solange es zur Tabelle passt
#' (Summe der Laengen = Zeilen).
#'
#' @param data data.frame, eine Zeile je Beobachtung (fuer [bootstrap()]
#'   typischerweise Tage mit Brutto-Renditen wie 1.002 und Zusatzreihen).
#'   Eine Spalte \code{date} ist optional.
#' @param condition Logischer Vektor der Laenge \code{nrow(data)} (NA =
#'   FALSE) oder Ausdruck als Zeichenkette, der in \code{data} ausgewertet
#'   wird, z. B. \code{"inflation >= 4"}.
#'   Seit 1.6.4 in allen Sprachen wie R as.logical gelesen (NA = FALSE);
#'   nicht lesbarer Text, Faktor, Datum, Liste oder Matrix sind ein Fehler; auch das Ergebnis
#'   des Ausdrucks.
#'   Seit 1.6.4 gelten Texte in R, Python und Julia gleich im gemeinsamen Umfang der
#'   Regeltexte von [tactical_rules()] (bis 1.6.3 in R jeder R-Ausdruck); \code{condition} kann
#'   auch eine Funktion von \code{data} sein (Ergebnis wie oben).
#' @param min_run Mindestlaenge einer Episode in Zeilen (ganze Zahl,
#'   Standard 1); kuerzere zusammenhaengende Abschnitte werden verworfen.
#'   Hinweis: \code{min_run} zaehlt Zeilen der Daten, bei Kalendertagsdaten also Kalendertage.
#' @return Teilmenge von \code{data} (Zeilen der behaltenen Episoden in
#'   urspruenglicher Reihenfolge) mit Attribut \code{episodes}: data.frame
#'   mit \code{start}, \code{end} (Zeilennummern in \code{data}),
#'   \code{length} (Zeilen) und, falls \code{data} eine Spalte \code{date}
#'   hat, \code{start_date}, \code{end_date}. Fehler, wenn keine Episode
#'   die Bedingung erfuellt.
#' @seealso [bootstrap()], [bootstrap_study()], [bootstrap_config()],
#'   [dependence_analysis()] (Regime nach Zustandsvariablen).
#' @examples
#' set.seed(1)
#' d <- data.frame(r = 1 + rnorm(100, 0, 0.01), infl = c(rep(1, 40), rep(5, 30), rep(1, 30)))
#' s <- regime_subset(d, "infl >= 4", min_run = 10)
#' attr(s, "episodes")
#' @export
regime_subset <- function(data, condition, min_run = 1L) {
  fn <- "regime_subset"                                           # seit 1.6.4
  chk_df(data, fn, "data")
  if (is.character(condition) && length(condition) != 1L) chk_stop("e4.bedingung", fn)
  .e4_count(min_run, fn, "min_run")
  # seit 1.6.4 Text nur im gemeinsamen RExpr-Umfang wie tactical_rules und view_prob (59, 72;
  # bis 1.6.3 eval(parse()) im vollen Umfang von R); eine Funktion von data ist auch in R erlaubt
  cond <- if (is.character(condition)) { chk_text1(condition, fn, "condition"); rx <- .e5_rexpr_env(parent.frame())
                                         .regel_fang(eval(.e5_rexpr_parse(condition), .sp_rexpr_data(data, rx), rx), fn, condition) }
          else if (is.function(condition)) condition(data)
          else condition
  cond <- .e4_cond(cond, fn)
  if (length(cond) != nrow(data)) stop(chk_msg("c.m_regime_subset"))
  # Laeufe von TRUE mit mindestens min_run Zeilen im Kern (seit 1.7.0, reg_runs; bis 1.6.6 rle)
  nc <- length(cond)
  ro <- .Call(C_reg_runs, as.double(cond), min_run, 1L + 3L * nc)
  m <- ro[1L]
  if (m == 0) stop(chk_msg("c.m_regime_subset_2"))
  ep <- data.frame(start = as.integer(ro[1L + seq_len(m)]), end = as.integer(ro[1L + nc + seq_len(m)]),
                   length = as.integer(ro[1L + 2L * nc + seq_len(m)]))
  rows <- unlist(Map(seq.int, ep$start, ep$end))
  out <- data[rows, , drop = FALSE]
  if ("date" %in% names(data)) { d <- .to_date(data$date, "regime_subset: data$date")
                                 ep$start_date <- d[ep$start]; ep$end_date <- d[ep$end] }
  attr(out, "episodes") <- ep
  out
}
