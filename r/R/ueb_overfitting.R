# =============================================================================
#  ueb_overfitting.R  —  Schutz vor Ueberanpassung bei Parametersuchen
# -----------------------------------------------------------------------------
#  overfit_pbo()                    Probability of Backtest Overfitting mit
#                           Combinatorially Symmetric Cross-Validation
#                           (Bailey, Borwein, Lopez de Prado & Zhu 2017)
#  sharpe_deflated()        Deflated Sharpe Ratio (Bailey & Lopez de Prado
#                           2014) inkl. effektiver Versuchsanzahl
#  sharpe_probabilistic()   Probabilistic Sharpe Ratio (Bailey & Lopez de
#                           Prado 2012)
#  overfit_walk_forward()           rollierende Auswahl In-Sample, Bewertung
#                           Out-of-Sample
#  param_bootstrap()        beste Punkte einer Suche auf Bootstrap-Pfaden
#
#  Alle Verfahren arbeiten auf den taeglichen TWR-Renditen, die
#  param_search() je Punkt speichert. Pfadabhaengige Effekte (Steuern,
#  Signalzustand) stammen damit aus dem Lauf ueber die volle Historie; geprueft
#  wird der Auswahlprozess.
# =============================================================================

#' Renditematrix und Datum aus Suche oder Matrix holen, ggf. aggregieren
#' @keywords internal
#' @noRd
# fn: Funktionsname fuer die Meldungen (seit 1.6.4); Standard fuer den Aufrufer overfit_reality_check() (ueb_analysis_tests.R)
.of_returns <- function(x, frequency, dates = NULL, risk_free = 0, fn = "overfit_reality_check") {
  if (inherits(x, "SimLevParamSearch")) {
    if (is.null(x$returns)) chk_stop("rs.ps_ohne_renditen", fn)
    R <- x$returns; dates <- x$dates
  } else {
    .of_check_x(x, fn)
    R <- as.matrix(x)
    if (!is.numeric(R)) chk_stop("ut2.of_x", fn)
    if (is.null(colnames(R))) colnames(R) <- paste0("p", seq_len(ncol(R)))
    if (!is.null(dates)) {                                 # seit 1.6.4: Laenge, kein Faktor, aufsteigend ohne NA
      chk_nofactor(dates, fn, "dates")
      chk_len(dates, nrow(R), fn, "dates")
    }
  }
  # seit 1.7.0 im Kern (research_vec op 61 Art 0): Spalten mit mindestens einem endlichen Wert, Namen wie which()
  kc <- .of_rv(0, R, c(nrow(R), ncol(R)), ncol(R) + 1L)
  cols <- as.integer(utils::head(kc[-1L], kc[1L])); names(cols) <- colnames(R)[cols]
  R <- R[, cols, drop = FALSE]
  # seit 1.6.5: Renditen unter -1 (Verlust ueber 100 %) vor der Aggregation ablehnen (bis 1.6.4 fiel die
  # Periode bei Wochen-/Monatsdaten still weg, bei Tagesdaten blieb der Wert)
  if (any(R < -1, na.rm = TRUE)) chk_stop("b2.rendite_unter", fn)
  if (!is.null(dates)) {
    dates <- .to_date(dates, "dates")
    if (anyNA(dates) || is.unsorted(dates)) chk_stop("e5.datum_vektor", fn, "dates")
  }
  if (!is.null(dates) && frequency != "day") {
    # seit 1.7.0 im Kern: Periodenenden sl_kal_period_last, expm1(Summe log1p) je Periode in double in Zeilenfolge
    # (wie rowsum; sl_ana_period_returns, core/slc_ueb_ana.cpp); Zeilennamen = Schluessel der Periode
    if (length(dates) != nrow(R))
      stop(simpleError("incorrect length for 'group'", quote(rowsum.default(log1p(R), grp, reorder = FALSE))))
    e <- .period_last(dates, if (frequency == "week") "week" else "month")
    key <- format(dates[e], if (frequency == "week") "%G-%V" else "%Y-%m")
    R <- structure(.Call(C_sl_ana_period_returns, array(as.double(R), dim(R)), e), dimnames = list(key, colnames(R)))
    dates <- dates[e]
  }
  ok <- stats::complete.cases(R)
  R <- R[ok, , drop = FALSE]; if (!is.null(dates)) dates <- dates[ok]
  if (any(is.infinite(R))) chk_stop("e5.renditen_inf", fn)  # seit 1.6.4 (bis 1.6.3 still Sharpe NaN bzw. sr0 = 0)
  if (nrow(R) < 2L) chk_stop("e5.perioden", fn)            # seit 1.6.4 Mindestlaenge
  # seit 1.6.5: mindestens zwei verschiedene Tage (bis 1.6.4 ppy = Inf)
  if (!is.null(dates) && dates[length(dates)] == dates[1]) chk_stop("b2.datum_spanne", fn)
  ppy <- if (!is.null(dates) && length(dates) > 1) .Call(C_sl_kal_ppy, as.double(dates), NULL, 0L)   # seit 1.7.0 im Kern
         else switch(frequency, day = 252, week = 52, month = 12)
  R[] <- .of_rv(1, R, c(risk_free, ppy), length(R))   # R - risk_free / 100 / ppy (seit 1.7.0 im Kern, op 61 Art 1)
  list(R = R, dates = dates, ppy = ppy, cols = cols)
}

#' Renditematrix als Eingabe: Matrix oder data.frame nur aus Zahlen (seit 1.6.4 keine logischen Spalten;
#' Faktoren, Text und Datum ergaben schon bisher die Meldung)
#' @keywords internal
#' @noRd
.of_check_x <- function(x, fn = "overfit_reality_check") {
  ok <- if (is.data.frame(x)) all(vapply(x, function(v) is.numeric(v) && !is.factor(v), TRUE))
        else is.numeric(x) && !is.factor(x)
  if (!ok) chk_stop("ut2.of_x", fn)                         # seit 1.6.4 mit Funktionsnamen
  invisible(x)
}

#' Gemeinsame Pruefung von frequency, risk_free (seit 1.6.4)
#' @keywords internal
#' @noRd
.of_check_common <- function(fn, risk_free) {
  chk_num1(risk_free, fn, "risk_free")
  invisible(NULL)
}

#' Kennzahl aus Summen-Statistiken (spaltenweise, auch Matrizen). s2 und c1
#' sind Quadratsumme und Summe der um einen festen Wert je Spalte verschobenen
#' Renditen (Varianz ist verschiebungsinvariant); mit dem Spaltenmittel als
#' Verschiebung entfaellt die Ausloeschung in s2 - c1^2 / n.
#' @keywords internal
#' @noRd
# Seit 1.6.5: Sharpe bzw. Sortino ohne Schwankung (Standardabweichung bzw.
# Abwaertsschwankung <= 1e-10 je Periode, Schwelle von .of_drop_flat) ist NA (bis 1.6.4 m / sqrt(1e-300), ~1e146).
# Seit 1.7.0 rechnet der Kern (research_vec op 16, dieselbe Kennzahlfunktion wie overfit_pbo); hier bleibt die Auswahl
# der benoetigten Summen (nur diese werden ausgewertet).
.of_metric <- function(n, s1, s2, sdn, sl, metric, c1 = s1) {
  a <- switch(metric,
    sharpe = list(0, s2, c1),
    sortino = list(1, sdn, NULL),
    geometric = list(2, sl, NULL),
    mean = list(3, NULL, NULL),
    stop(chk_msg("b2b.m_flat_na")))
  m1 <- length(s1); m2 <- length(a[[2L]]); m3 <- length(a[[3L]])
  L <- switch(a[[1L]] + 1, if (m2 && m3) max(m2, m3) else 0L, m2, m2, m1)
  o <- .research_vec(16L, c(s1, a[[2L]], a[[3L]]), c(1, n, m1, m2, m3, a[[1L]]), L + 1)
  o <- .of_metric_lgl(o, L)
  nm <- names(if (a[[1L]] == 3) s1 else a[[2L]])
  if (length(nm) == L) names(o) <- nm
  o
}

#' Kennzahl je Spalte einer Renditematrix
#' @keywords internal
#' @noRd
# (seit 1.7.0 im Kern, research_vec op 16: zentrierte Summen, Warnung von log1p aus dem Zaehler des Kerns)
.of_col_metric <- function(R, metric) {
  code <- switch(metric, sharpe = 0, sortino = 1, geometric = 2, mean = 3, NA)
  if (is.na(code))
    stop(simpleError(chk_msg("b2b.m_flat_na"), quote(.of_metric(nrow(R), colSums(R), colSums(Rc^2),
                     colSums(pmin(R, 0)^2), colSums(log1p(R)), metric, c1 = colSums(Rc)))))
  N <- ncol(R)
  o <- .research_vec(16L, R, c(0, nrow(R), N, code), N + 2)
  if (o[N + 1L] > 0) warning(simpleWarning("NaNs produced", quote(log1p(R))))
  setNames(.of_metric_lgl(o[-(N + 1L)], N), colnames(R))
}
# Typ wie bisher: ifelse gab logisches NA, wenn der Varianzterm aller Spalten NA (nicht NaN) war (letzter Wert: Zahl)
.of_metric_lgl <- function(o, L) if (L > 0 && o[L + 1L] == L) as.logical(o[seq_len(L)]) else o[seq_len(L)]

#' Spalten ohne Schwankung (Sharpe Ratio nicht definiert) ausschliessen
#' @keywords internal
#' @noRd
.of_drop_flat <- function(rr, what) {
  N <- ncol(rr$R)                                                  # seit 1.7.0 sd und Schwelle im Kern (op 17)
  flat <- which(.research_vec(17L, rr$R, c(nrow(rr$R), N), 2 * N)[N + seq_len(N)] == 1)
  if (!length(flat)) return(rr)
  if (length(flat) == ncol(rr$R)) stop(chk_msg("b2b.m_of_drop_flat", what))
  warning(chk_msg("m.of_drop_flat", what, length(flat), paste(rr$cols[flat], collapse = ", ")))
  rr$R <- rr$R[, -flat, drop = FALSE]; rr$cols <- rr$cols[-flat]
  rr
}

#' Probability of Backtest Overfitting (CSCV)
#'
#' Teilt die Renditehistorie aller Punkte einer Parametersuche in \code{S}
#' gleich lange Bloecke und bildet alle \eqn{\binom{S}{S/2}} Aufteilungen in
#' In-Sample- und Out-of-Sample-Haelften. Je Aufteilung wird der In-Sample-
#' beste Punkt bestimmt und sein Rang Out-of-Sample gemessen
#' (Logit \eqn{\lambda}). Die PBO ist der Anteil der Aufteilungen, in denen der
#' gewaehlte Punkt Out-of-Sample nicht ueber dem Median landet
#' (\eqn{\lambda \le 0}, Schaetzer \eqn{\int_{-\infty}^0 f(\lambda)d\lambda}
#' nach Bailey et al.; \eqn{\lambda = 0}, also genau der Median-Rang, zaehlt
#' mit). Werte nahe 0 sprechen fuer echte Ueberlegenheit, Werte um 0.5 und
#' darueber fuer eine Auswahl nach Zufall. Bei reinem Zufall und ungerader
#' Punktezahl N landet der gewaehlte Punkt mit Wahrscheinlichkeit 1/N genau
#' auf dem Median; der Erwartungswert der PBO ist dann (N + 1) / (2N) statt
#' 0.5 (z. B. 0.67 bei N = 3, 0.6 bei N = 5). Gleichstaende (z. B. identische
#' Spalten) erhalten mittlere Raenge und koennen ebenfalls \eqn{\lambda = 0}
#' ergeben.
#'
#' Verwendet werden die letzten \eqn{S \lfloor T/S \rfloor} Perioden; jeder
#' Block braucht mindestens 4 Perioden. Eingabe ist eine Parametersuche oder
#' eine Renditematrix (eine Spalte je Variante). Mehrere fertige
#' Simulationen (Liste von \code{SimLevResult}) werden vorher zu einer
#' Matrix zusammengefasst, siehe Beispiel bei [overfit_reality_check()].
#'
#' Streuung (Studie nur mit simulierten Renditen, echte Maerkte sind nicht
#' geprueft): Ohne Koennen lag die PBO im Mittel bei 0,49 bis 0,52, die eines
#' einzelnen Datensatzes aber zwischen 0,12 und 0,90 (5- bis 95-%-Bereich); ein
#' einzelner Wert sagt also wenig. Bei einem echten Vorteil, den ein Test mit
#' bekannter Verteilung ohne Vorteil in 80 % der Faelle findet, fiel die PBO
#' nur in 9,5 bis 78 % der Datensaetze unter 0,05.
#'
#' @param x Renditequelle:
#'   \itemize{
#'     \item \code{SimLevParamSearch} aus [param_search()] mit gespeicherten
#'       Renditen (\code{keep_returns = "day"}); verwendet werden
#'       \code{x$returns} (taegliche Renditen je Punkt) und \code{x$dates};
#'     \item numerische Matrix oder data.frame nur aus numerischen Spalten
#'       (ohne Datumsspalte): Zeilen = Perioden, Spalten = Punkte bzw.
#'       Strategien, einfache Renditen als Anteil (0.01 = 1 %); ohne
#'       Spaltennamen heissen die Spalten \code{p1}, \code{p2}, ...
#'   }
#'   Spalten ohne endlichen Wert werden verworfen, danach alle Zeilen mit
#'   einem fehlenden Wert; bei \code{metric = "sharpe"} ausserdem Spalten ohne
#'   Schwankung (Standardabweichung <= 1e-10 je Periode, mit Warnung), deren
#'   Sharpe Ratio nicht definiert ist. Mindestens zwei Spalten noetig. Bei
#'   \code{print()}/\code{plot()}: Objekt der Klasse \code{SimLevPBO}.
#'   Seit 1.6.4 keine logischen Spalten und keine unendlichen Renditen; nach dem Entfernen der Zeilen mit fehlenden Werten mindestens zwei Perioden.
#' @param S Anzahl Bloecke (gerade ganze Zahl >= 2, Standard 16 ergibt
#'   \eqn{\binom{16}{8}} = 12870 Aufteilungen).
#'   Seit 1.6.4 ohne Abschneiden: eine gebrochene Zahl ist ein Fehler; hoechstens 24
#'   (\eqn{\binom{24}{12}} = 2704156 Aufteilungen, rund 0,5 GB Speicher, in Julia 0,8 GB).
#' @param metric Kennzahl je Periode (nach Abzug von \code{risk_free}, nicht
#'   annualisiert): \code{"sharpe"} (Standard; Mittelwert /
#'   Standardabweichung), \code{"sortino"} (Mittelwert / Wurzel des mittleren
#'   quadrierten negativen Teils), \code{"geometric"} (geometrische
#'   Periodenrendite \eqn{\exp(\overline{\log(1 + r)}) - 1}, Anteil) oder
#'   \code{"mean"} (arithmetisches Mittel, Anteil). Hoeher = besser.
#' @param frequency Periodenlaenge der Auswertung: \code{"week"} (Standard),
#'   \code{"day"} oder \code{"month"}. Mit Datum (bei \code{SimLevParamSearch}
#'   immer, bei Matrizen ueber \code{dates}) werden die Tagesrenditen
#'   geometrisch zu ISO-Wochen bzw. Kalendermonaten verkettet. Ohne Datum
#'   wird nicht aggregiert; die Zeilen gelten dann als Perioden dieser
#'   Frequenz (wichtig fuer \code{ppy}). Achtung: Eine Matrix von
#'   Tagesrenditen ohne \code{dates} braucht \code{frequency = "day"}; mit
#'   dem Standard \code{"week"} wird mit 52 statt 252 Perioden je Jahr
#'   annualisiert (betrifft annualisierte Sharpe Ratios und
#'   \code{risk_free}).
#' @param dates Datum je Zeile von \code{x} (Date oder umwandelbar), nur bei
#'   Matrix-Eingabe; \code{NULL} (Standard) = keine Aggregation. Bei
#'   \code{SimLevParamSearch} wird \code{x$dates} verwendet.
#'   Seit 1.6.4 genau ein Datum je Zeile, aufsteigend, ohne NA und kein Faktor.
#' @param risk_free Risikoloser Zins in Prozent p. a. (2 = 2 %, Standard 0);
#'   wird als \code{risk_free / 100 / ppy} von jeder Periodenrendite
#'   abgezogen. \code{ppy} (Perioden je Jahr) wird aus dem Datum geschaetzt:
#'   (Anzahl Perioden - 1) / (Zeitspanne in Tagen / 365.25); ohne Datum 252
#'   (\code{"day"}), 52 (\code{"week"}) bzw. 12 (\code{"month"}).
#' @param n_splits Seit 1.6.5: Anzahl zufaellig gewaehlter
#'   Aufteilungen (ganze Zahl >= 1). \code{NULL} (Standard) = alle
#'   \eqn{\binom{S}{S/2}} Aufteilungen wie bisher; ist \code{n_splits} kleiner, werden so
#'   viele ohne Zuruecklegen aus dem SimLev-Zufallsstrom gezogen. Naeherung ohne
#'   Literaturquelle (eigene Herleitung): der Standardfehler der PBO ist etwa
#'   \eqn{\sqrt{p(1-p)/n_{splits}}}; der Druck nennt ihn.
#' @param seed Startwert fuer die Zufallsauswahl (nur mit \code{n_splits}); wie bei
#'   [sharpe_test()].
#' @return Objekt der Klasse \code{SimLevPBO}, eine Liste mit
#'   \code{pbo} (Anteil der Aufteilungen mit \eqn{\lambda \le 0}),
#'   \code{lambda} (Logit je Aufteilung), \code{is_best} (In-Sample-Kennzahl
#'   des gewaehlten Punkts je Aufteilung), \code{oos_best} (seine
#'   Out-of-Sample-Kennzahl), \code{oos_median} (Median der
#'   Out-of-Sample-Kennzahl aller Punkte), \code{slope}, \code{intercept}
#'   (Regression \code{oos_best ~ is_best}; negative Steigung =
#'   Leistungsabfall), \code{prob_loss} (Anteil der Aufteilungen mit
#'   \code{oos_best < 0}), \code{S}, \code{n_combos} (Anzahl Aufteilungen),
#'   \code{n_points} (Anzahl Spalten), \code{n_obs} (verwendete Perioden),
#'   \code{metric}, \code{frequency} und \code{ppy}. Die Kennzahlen sind je
#'   Periode angegeben, nicht annualisiert.
#' @seealso [param_search()], [sharpe_deflated()], [overfit_walk_forward()],
#'   [param_plateau()]
#' @references Bailey, D. H., Borwein, J., Lopez de Prado, M. & Zhu, Q. J.
#'   (2017). The probability of backtest overfitting. Journal of Computational
#'   Finance 20(4), 39-69.
#' @examples
#' set.seed(1)
#' R <- matrix(rnorm(2000 * 30, 2e-4, 0.01), 2000)  # 30 Zufallsstrategien
#' overfit_pbo(R, S = 10, frequency = "day")$pbo           # ~ 0.5: reine Zufallsauswahl
#' pb <- overfit_pbo(R, S = 10, frequency = "day", metric = "geometric")
#' pb
#' plot(pb)
#' @export
overfit_pbo <- function(x, S = 16L, metric = c("sharpe", "sortino", "geometric", "mean"),
                frequency = c("week", "day", "month"), dates = NULL, risk_free = 0, n_splits = NULL, seed = NULL) {
  fn <- "overfit_pbo"
  .e5_choice(metric, c("sharpe", "sortino", "geometric", "mean"), fn, "metric")   # Pruefung (Meldung auswahl)
  metric <- match.arg(metric)
  .e5_choice(frequency, c("week", "day", "month"), fn, "frequency")   # Pruefung (Meldung auswahl)
  frequency <- match.arg(frequency)
  chk_int1(S, fn, "S", lo = 2)                          # seit 1.6.4 ganze Zahl (bis 1.6.3 abgeschnitten)
  if (S > 24) chk_stop("e5.pbo_S", fn)                  # seit 1.6.4 S <= 24 (Speicher; vorher 28 nach 56)
  S <- as.integer(S)
  if (S < 2L || S %% 2L) chk_stop("ut2.pbo_S", fn)
  .of_check_common(fn, risk_free)
  chk_int1(n_splits, fn, "n_splits", lo = 1, null_ok = TRUE)   # seit 1.6.5
  if (!is.null(seed)) .sl_check_seed(seed, fn)
  rr <- .of_returns(x, frequency, dates, risk_free, fn)
  if (metric == "sharpe") rr <- .of_drop_flat(rr, "overfit_pbo")
  R <- rr$R; N <- ncol(R); Tn <- nrow(R)
  if (N < 2L) chk_stop("rs.zwei_punkte", fn)
  bl <- Tn %/% S
  if (bl < 4L) chk_stop("rs.pbo_beob", fn, Tn, as.integer(S))
  R <- R[(Tn - bl * S + 1L):Tn, , drop = FALSE]
  # Blocksummen je Block (seit 1.7.0 im Kern, research_vec op 54; double in Zeilenfolge wie rowsum) von R, Rc^2 (Rc um
  # das Spaltenmittel zentriert: keine Ausloeschung), pmin(R, 0)^2, log1p(R) und Rc bzw. bei "geometric" der Zahl der
  # Totalverluste (seit 1.6.5: Rendite <= -1, auch nach Abzug von risk_free, log1p ohne diese Perioden; Kern: Haelfte mit
  # Totalverlust = -1; bis 1.6.4 -Inf - (-Inf) = NaN in allen Aufteilungen), dazu deren Spaltensummen
  mc <- match(metric, c("sharpe", "sortino", "geometric", "mean")) - 1
  BT <- .research_vec(54L, R, c(bl * S, N, S, mc), 5 * S * N + 5 * N)
  combos <- utils::combn(S, S / 2L)
  C_all <- ncol(combos)
  # seit 1.6.5: n_splits < C(S, S/2) zieht so viele Aufteilungen ohne Zuruecklegen aus dem
  # SimLev-Zufallsstrom (aufsteigend sortiert); Naeherung ohne Literaturquelle, Standardfehler etwa
  # sqrt(p (1 - p) / n_splits). Ohne n_splits (Standard) alle Aufteilungen wie bisher.
  if (!is.null(n_splits) && n_splits < C_all) {
    S_r <- .sl_main_stream(seed, fn)
    combos <- combos[, .of_rv(5, .sl_sample(C_all, n_splits, stream = S_r), NULL, n_splits), drop = FALSE]   # sort() im Kern
  }
  C <- ncol(combos); half <- bl * S / 2
  # je Aufteilung im Kern (core/slk_por_research.h, pbo_cscv; bis 1.4.3 hier in R): In-Sample-Summen Ind %*% B,
  # Out-of-Sample = Gesamt - In-Sample, Kennzahl wie .of_metric, bester IS-Punkt (max.col, erster), dessen
  # relativer OOS-Rang w und Logit log(w / (1 - w)), Median der OOS-Kennzahlen
  cs <- .pbo_cscv(BT[seq_len(5 * S * N)], BT[5 * S * N + seq_len(5 * N)], combos, half, metric, S, N)
  lam <- cs$lambda; isb <- cs$is_best; oosb <- cs$oos_best; oosm <- cs$oos_median
  # seit 1.7.0 im Kern (research_vec op 61 Art 2): Zahl der Paare ohne NA, Zahl der Aufteilungen ohne Kennzahl, PBO und
  # Verlustanteil (mean() logischer Werte ohne NA, NA ohne Wert)
  pz <- .of_rv(2, c(lam, isb, oosb), C, 4L)
  ok <- !is.na(isb) & !is.na(oosb)                              # wie lm(): Paare mit NA entfallen
  # seit 1.6.5: ohne zwei gueltige Paare keine Regression (bis 1.6.4 Rohmeldung von lm)
  cf <- if (pz[1L] == 1) .sl_lsfit(cbind(1, isb[ok]), oosb[ok])$coefficients else c(NA_real_, NA_real_)
  # seit 1.6.5: PBO und Verlustanteil ueber die Aufteilungen mit Kennzahl, Warnung mit
  # deren Zahl (bis 1.6.4 NA bzw. still verfaelscht)
  if (pz[2L] > 0) warning(chk_msg("b2.pbo_ohne", fn, as.integer(pz[2L]), C), call. = FALSE)
  out <- structure(list(pbo = pz[3L], lambda = lam, is_best = isb, oos_best = oosb, oos_median = oosm,
                 slope = unname(cf[2]), intercept = unname(cf[1]),
                 prob_loss = pz[4L], S = S, n_combos = C, n_points = N, n_obs = bl * S,
                 metric = metric, frequency = frequency, ppy = rr$ppy), class = "SimLevPBO")
  if (C < C_all) out$n_combos_all <- C_all
  out
}

#' @rdname overfit_pbo
#' @param ... ungenutzt.
#' @export
print.SimLevPBO <- function(x, ...) {
  # seit 1.7.0 im Kern (research_vec op 61 Art 3): Standardfehler, Median der Logits, Anteil OOS vor Median
  pz <- .of_rv(3, c(x$lambda, x$oos_best, x$oos_median), c(length(x$lambda), length(x$oos_best), x$pbo, x$n_combos), 3L)
  cat("Probability of Backtest Overfitting (PBO, CSCV)\n")
  cat(sprintf("  %d Punkte, %d Beobachtungen (%s), S = %d Bl\u00f6cke, %d Aufteilungen, Kennzahl %s\n",
              x$n_points, x$n_obs, x$frequency, x$S, x$n_combos, x$metric))
  if (!is.null(x$n_combos_all))
    cat(sprintf("  Zufallsauswahl: %d von %d Aufteilungen (Standardfehler der PBO etwa %.3f)\n", x$n_combos,
                x$n_combos_all, pz[1L]))
  cat(sprintf("  PBO:                              %.1f %%\n", 100 * x$pbo))
  cat(sprintf("  Median-Logit lambda:              %.2f\n", pz[2L]))
  cat(sprintf("  Leistungsabfall (Steigung OOS~IS): %.2f\n", x$slope))
  cat(sprintf("  OOS-Verlustwahrscheinlichkeit:    %.1f %%\n", 100 * x$prob_loss))
  cat(sprintf("  Gew\u00e4hlter Punkt OOS vor Median:   %.1f %%\n", 100 * pz[3L]))
  cat(sprintf("  Lesart: PBO nahe 0 = Auswahl tr\u00e4gt, um %.0f %% = Zufall%s, dar\u00fcber = Auswahl schadet.\n",
              100 * (x$n_points + x$n_points %% 2) / (2 * x$n_points), if (x$n_points %% 2) " (ungerade Punktezahl: (N + 1) / (2N))" else ""))
  invisible(x)
}

#' @rdname overfit_pbo
#' @export
plot.SimLevPBO <- function(x, ...) {
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mfrow = c(1, 2), mar = c(4.2, 4.2, 2.6, 1), mgp = c(2.5, 0.6, 0), las = 1, cex.axis = 0.85)
  graphics::hist(x$lambda, breaks = 40, col = "#2C6E9B", border = "white", main = sprintf("Logits (PBO %.0f %%)", 100 * x$pbo),
                 xlab = expression(lambda), ylab = "H\u00e4ufigkeit")
  graphics::abline(v = 0, col = "#B5562B", lwd = 2)
  graphics::plot(x$is_best, x$oos_best, pch = 16, cex = 0.4, col = grDevices::adjustcolor("#2C6E9B", 0.4),
                 xlab = sprintf("%s In-Sample (bester Punkt)", x$metric), ylab = "Out-of-Sample", main = "Leistungsabfall")
  graphics::abline(x$intercept, x$slope, col = "#B5562B", lwd = 2)
  graphics::abline(h = 0, col = "grey50", lty = 3)
  invisible(x)
}

#' Probabilistic Sharpe Ratio
#'
#' Wahrscheinlichkeit, dass die wahre Sharpe Ratio ueber \code{benchmark}
#' liegt, unter Beruecksichtigung von Stichprobenlaenge, Schiefe und Woelbung:
#' \deqn{PSR = \Phi\left(\frac{(\widehat{SR} - SR^*)\sqrt{T-1}}
#'       {\sqrt{1 - \gamma_3 \widehat{SR} + \frac{\gamma_4 - 1}{4}\widehat{SR}^2}}\right)}
#' Dabei sind \eqn{\widehat{SR}} (Mittelwert / Standardabweichung) und
#' \eqn{SR^*} Sharpe Ratios je Periode, \eqn{T} die Anzahl Renditen,
#' \eqn{\gamma_3} die Schiefe und \eqn{\gamma_4} die Woelbung (nicht
#' Exzess), geschaetzt als Mittel von \eqn{z^3} bzw. \eqn{z^4} mit
#' \eqn{z = (r - \bar r)/s} und der Standardabweichung \eqn{s} mit Teiler
#' \eqn{T - 1} (weder Populations- noch bereinigte Momente; der Unterschied zu
#' den Populationsmomenten ist gering). Eingabe ist ein Renditevektor; fuer ein Ergebnis von
#' [simulation()] z. B. \code{v <- result_index(res)$value; r <- v[-1] / v[-length(v)] - 1}.
#'
#' @param r Numerischer Vektor einfacher Periodenrenditen als Anteil
#'   (0.01 = 1 %); nicht endliche Werte werden entfernt. Ein risikoloser
#'   Zins wird nicht abgezogen.
#'   Seit 1.6.4 mindestens zwei endliche Werte, die nicht alle gleich sind (sonst Fehler).
#' @param benchmark Vergleichs-Sharpe-Ratio \eqn{SR^*} p. a. (Standard 0);
#'   intern durch \eqn{\sqrt{ppy}} geteilt.
#' @param ppy Perioden je Jahr der Renditen in \code{r} (Standard 52 =
#'   Wochenrenditen; z. B. 252 fuer Handelstage, 12 fuer Monate). Wird nicht
#'   geschaetzt und dient nur der Umrechnung von \code{benchmark}.
#' @return Eine Zahl: Wahrscheinlichkeit als Anteil (0 bis 1).
#' @seealso [sharpe_deflated()], [sharpe_min_track_record()], [sharpe_test()]
#' @examples
#' set.seed(1)
#' r <- rnorm(520, 0.002, 0.02)                    # 10 Jahre Wochenrenditen
#' sharpe_probabilistic(r, benchmark = 0, ppy = 52)  # P(wahre SR > 0)
#' sharpe_probabilistic(r, benchmark = 1, ppy = 52)  # P(wahre SR > 1 p. a.)
#' @references Bailey, D. H. & Lopez de Prado, M. (2012). The Sharpe ratio
#'   efficient frontier. Journal of Risk 15(2), 3-44.
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Eine Reihe mit Standardabweichung hoechstens 1e-10 je Periode gilt wie bei den uebrigen Sharpe-Funktionen als
#'   ohne Schwankung (Abbruch; bis 1.6.6 nur bei lauter gleichen Werten).
#' @section Annahme unabhaengiger Renditen (seit 1.7.1):
#'   Die Formel unterstellt unabhaengige Renditen: Schiefe und Woelbung gehen ein, Autokorrelation und
#'   Volatilitaetscluster nicht. In einer Studie mit simulierten Renditen (echte Maerkte nicht geprueft; 120 bis 1250
#'   Perioden, \code{benchmark} = wahre Sharpe Ratio, Soll 5 Prozent der Reihen mit PSR ueber 0,95) lag der Anteil bei
#'   unabhaengigen normal- oder t-verteilten Renditen bei 4,4 bis 5,9 Prozent, bei schiefen Renditen bis 8,7 Prozent
#'   (120 und 250 Perioden), bei Autokorrelation 0,2 (AR(1)) bei 8,6 bis 10,4 Prozent und bei GARCH-Renditen (alpha +
#'   beta = 0,975) mit Sharpe Ratio 0,3 je Periode bei 11 bis 19 Prozent. Bei abhaengigen Renditen ist die PSR also zu
#'   zuversichtlich.
#' @export
sharpe_probabilistic <- function(r, benchmark = 0, ppy = 52) {
  fn <- "sharpe_probabilistic"
  chk_nofactor(r, fn, "r")
  .e5_numvec(r, fn, "r")
  if (!is.null(dim(r))) chk_stop("zahlen", fn, "r")      # seit 1.6.5: Matrix wie in Julia abgelehnt
  chk_num1(benchmark, fn, "benchmark")
  chk_num1(ppy, fn, "ppy", lo = 0, lo_open = TRUE)
  # seit 1.6.4 mindestens zwei endliche Werte mit Schwankung; seit 1.7.0 Prüfung und PSR im Kern (research_vec op 14)
  o <- .research_vec(14L, r, c(benchmark, ppy, 1), 2L)                   # seit 1.7.0 Schwelle 1e-10 (regel 1)
  if (o[2L] == 1) chk_stop("e5.renditen_kurz", fn, "r")
  o[1L]
}

#' Deflated Sharpe Ratio
#'
#' Korrigiert die Sharpe Ratio des besten Punkts einer Suche um die Zahl der
#' Versuche: Die Nullhypothese ist nicht SR = 0, sondern die Sharpe Ratio, die
#' man als Maximum aus \eqn{N} wertlosen Versuchen erwarten wuerde,
#' \deqn{SR_0 = \sqrt{V[\widehat{SR}_n]}\; E\left[\max(Z_1, \ldots, Z_N)\right]}
#' mit \eqn{N} unabhaengigen Standardnormalverteilten \eqn{Z_i}. Standard
#' (\code{expected_max = "exact"}) ist der exakte Erwartungswert; mit
#' \code{expected_max = "bailey"} steht dort die Naeherung von Bailey & Lopez
#' de Prado (2014),
#' \eqn{(1-\gamma)\Phi^{-1}(1 - 1/N) + \gamma \Phi^{-1}(1 - 1/(N e))}
#' (\eqn{\gamma} Euler-Mascheroni). Ausgewiesen wird \code{sr0} wie
#' \code{sharpe} annualisiert. Standard ist seit 1.7.1 die Zahl \eqn{N} der
#' gueltigen Spalten (\code{effective = FALSE}); mit \code{effective = TRUE}
#' gilt wie bis 1.7.0 die effektive Versuchsanzahl \eqn{N_{eff} = \bar\rho + (1
#' - \bar\rho) N} aus der mittleren paarweisen Korrelation (mindestens 1; bei
#' negativer mittlerer Korrelation \eqn{N}), experimentell (Abschnitt
#' \dQuote{Experimentell}). \eqn{V[\widehat{SR}_n]} ist die Varianz der Sharpe
#' Ratios je
#' Periode ueber alle Punkte. PSR und DSR werden mit
#' [sharpe_probabilistic()] berechnet. Spalten ohne Schwankung
#' (Standardabweichung <= 1e-10 je Periode, z. B. ein Punkt, der nur
#' Geldmarkt mit festem Zins haelt) haben keine definierte Sharpe Ratio und
#' werden mit Warnung ausgeschlossen.
#'
#' @param x Renditequelle wie bei [overfit_pbo()]: \code{SimLevParamSearch} aus
#'   [param_search()] mit gespeicherten Renditen oder numerische
#'   Renditematrix bzw. data.frame nur aus numerischen Spalten (Zeilen =
#'   Perioden, Spalten = Punkte, einfache Renditen als Anteil). Bei
#'   \code{print()}: Objekt der Klasse \code{SimLevDSR}.
#' @param id Zu pruefender Punkt: bei \code{SimLevParamSearch} die
#'   \code{id} aus \code{x$results}, bei einer Matrix die Spaltennummer der
#'   urspruenglichen Matrix. \code{NULL} (Standard) = Punkt mit der hoechsten
#'   Sharpe Ratio.
#'   Seit 1.6.4 eine ganze Zahl.
#' @param n_trials Versuchsanzahl \eqn{N} (positive Zahl, ueberschreibt die
#'   Schaetzung), z. B. wenn vorher schon andere Suchen gelaufen sind.
#'   \code{NULL} (Standard) = aus \code{x} geschaetzt (siehe
#'   \code{effective}).
#'   Seit 1.6.4 eine einzelne endliche Zahl > 0.
#' @param effective Logisch. \code{FALSE} (Standard seit 1.7.1) = Anzahl
#'   gueltiger Spalten \eqn{N}; \code{TRUE} = effektive Versuchsanzahl
#'   \eqn{N_{eff}} (bis 1.7.0 der Standard; experimentell, Abschnitt
#'   \dQuote{Experimentell}). Ohne Wirkung mit \code{n_trials}.
#' @param rho_method Rechenweg der mittleren paarweisen Korrelation
#'   \eqn{\bar\rho}: \code{"cor"} (Standard) = Mittel des oberen Dreiecks der
#'   vollen Korrelationsmatrix (Rechenzeit wie \eqn{T N^2});
#'   \code{"linear"} = \eqn{(\lVert\sum_j z_j\rVert^2 - N) / (N (N - 1))} mit den
#'   zentrierten und auf Laenge 1 skalierten Spalten \eqn{z_j} (Rechenzeit wie
#'   \eqn{T N}). Mathematisch
#'   gleich; \code{rho}, \code{n_eff}, \code{n_trials}, \code{sr0} und
#'   \code{dsr} weichen in den letzten Stellen ab (in R, Python und Julia
#'   gleich). Mit nicht endlichen Renditen rechnet auch \code{"linear"} ueber
#'   die Korrelationsmatrix. Seit 1.6.4.
#' @inheritParams overfit_pbo
#' @param expected_max Seit 1.6.5: erwartetes Maximum von
#'   \eqn{N} wertlosen Versuchen. \code{"exact"} (Standard): exakter Erwartungswert des
#'   Maximums von \eqn{N} unabhaengigen Standardnormalverteilten fuer reelles
#'   \eqn{N \ge 1} (\eqn{\int z\,d\Phi(z)^N}, Gauss-Legendre-Quadratur im Kern; fuer
#'   \eqn{N = 1} genau 0, nie negativ); \code{"bailey"}: Naeherung nach Bailey & Lopez de
#'   Prado (2014) wie bis 1.6.4 (fuer \eqn{N} zwischen 1 und etwa 1,29 negativ). Die
#'   effektive Versuchsanzahl \eqn{N_{eff} = \bar\rho + (1 - \bar\rho) N} steht bei Bailey & Lopez de
#'   Prado (2014, Anhang A.3, Gl. 9; gelesen in der Vorabfassung vom 31. Juli 2014) als Interpolation zwischen einem
#'   Versuch (mittlere Korrelation 1) und \eqn{N} Versuchen (mittlere Korrelation 0), ohne Herleitung.
#' @param var_sr Seit 1.7.0: Varianz der Sharpe Ratios der Versuche, annualisiert wie das Feld \code{var_sr} des Ergebnisses (Varianz
#'   je Periode mal \code{ppy}; eine Zahl >= 0), z. B. aus einer frueheren Suche mit allen Versuchen. \code{NULL}
#'   (Standard) = aus den Spalten von \code{x} geschaetzt; bei nur einer Spalte und mehr als einem Versuch
#'   (\code{n_trials}) ist sie dort nicht schaetzbar, dann gilt mit Warnung der Ersatzwert 1/(T - 1) je Periode (T = Zahl
#'   der Perioden; Varianz der geschaetzten Sharpe Ratio eines Versuchs ohne Koennen). Bis 1.6.6 war die Varianz dort 0,
#'   also \code{sr0 = 0} und DSR = PSR ohne Meldung. Die Schaetzung aus den Spalten ist die Stichprobenvarianz der Sharpe Ratios je Periode mit dem Teiler (Zahl der Spalten - 1), mal \code{ppy}.
#' @return Objekt der Klasse \code{SimLevDSR}, eine Liste mit \code{id}
#'   (gepruefter Punkt), \code{sharpe} (seine Sharpe Ratio p. a.),
#'   \code{sr0} (erwartetes Maximum ohne Koennen, p. a.), \code{psr}
#'   (Wahrscheinlichkeit SR > 0, Anteil), \code{dsr} (Wahrscheinlichkeit SR >
#'   \code{sr0}, Anteil), \code{n_trials} (verwendete Versuchsanzahl),
#'   \code{n_points} (Anzahl Spalten), \code{n_eff}, \code{rho} (mittlere
#'   paarweise Korrelation), \code{var_sr} (Varianz der Sharpe Ratios,
#'   annualisiert: Varianz je Periode mal \code{ppy}), \code{n_obs} (Anzahl
#'   Perioden) und \code{frequency}. Annualisiert wird mit
#'   \eqn{\sqrt{ppy}}; \code{ppy} wird wie unter \code{risk_free}
#'   beschrieben bestimmt.
#' @seealso [param_search()], [overfit_pbo()], [sharpe_probabilistic()],
#'   [sharpe_haircut()]
#' @section Experimentell:
#' \code{effective = TRUE} (\eqn{N_{eff}}) ist experimentell: In einer Studie
#' nur mit simulierten Renditen (echte Maerkte sind nicht geprueft; 10 bis 200
#' Strategien ohne Koennen, 120 bis 1250 Perioden, normalverteilt und GARCH-t)
#' lag \code{sr0} mit \eqn{N_{eff}} bei gleich stark korrelierten Strategien
#' (Korrelation 0,5) beim 0,76- bis 0,92-Fachen des wahren erwarteten Maximums
#' der Sharpe Ratios, mit \eqn{N} beim 0,955- bis 1,007-Fachen: Die Streuung der
#' Sharpe Ratios ueber die Versuche enthaelt die Korrelation schon,
#' \eqn{N_{eff}} zaehlt sie ein zweites Mal. Die DSR des Besten lag dadurch ohne
#' Koennen oefter ueber 0,95 (in den ausgewerteten Zellen 2,4-4,3 % gegen
#' 1,5-2,7 % mit N). In Gruppen stark korrelierter Strategien (fuenf Gruppen,
#' Korrelation 0,8 innerhalb) ist \code{sr0} mit beiden Zaehlweisen zu hoch (ab
#' 50 Strategien das 1,08- bis 1,20-Fache; \eqn{N_{eff}} senkt das nur um 2 bis
#' 3 Prozentpunkte), die DSR dort also vorsichtig. Der erste Aufruf mit
#' \code{effective = TRUE} (ohne \code{n_trials}) in einer Sitzung gibt einen
#' Hinweis; die Umgebungsvariable \code{SIMLEV_EXPERIMENTAL=0} schaltet ihn ab.
#' @examples
#' set.seed(1)
#' R <- matrix(rnorm(2000 * 20, 2e-4, 0.01), 2000)   # 20 Zufallsstrategien
#' ds <- sharpe_deflated(R, frequency = "day")       # ohne Datum: ppy = 252
#' ds
#' sharpe_deflated(R, frequency = "day", n_trials = 100)$dsr
#'
#' # Parametersuche
#' set.seed(1)
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = 3000))
#' d$A <- 100 * cumprod(1 + rnorm(3000, 3e-4, 0.011))
#' st <- create_strategy(A = asset_config("etf", "signal", signal_buy = "buy", signal_sell = "sell"))
#' ps <- param_search(d, function(p) list(strategy = st, signal = function(df) signal_sma(df$A, p$n, p$band)),
#'                    param_space(n = c(50, 100, 200), band = c(0, 2)), burn_in = 250)
#' sharpe_deflated(ps)
#' @references Bailey, D. H. & Lopez de Prado, M. (2014). The deflated Sharpe
#'   ratio. Journal of Portfolio Management 40(5), 94-107.
#' @export
sharpe_deflated <- function(x, id = NULL, n_trials = NULL, effective = FALSE,
                            frequency = c("week", "day", "month"), dates = NULL, risk_free = 0,
                            rho_method = c("cor", "linear"), expected_max = c("exact", "bailey"), var_sr = NULL) {
  fn <- "sharpe_deflated"
  .e5_choice(expected_max, c("exact", "bailey"), fn, "expected_max")   # seit 1.6.5
  expected_max <- match.arg(expected_max)
  .e5_choice(frequency, c("week", "day", "month"), fn, "frequency")   # Pruefung (Meldung auswahl)
  frequency <- match.arg(frequency)
  .e5_choice(rho_method, c("cor", "linear"), fn, "rho_method")   # seit 1.6.4
  rho_method <- match.arg(rho_method)
  chk_int1(id, fn, "id", lo = 1, null_ok = TRUE)        # seit 1.6.4
  chk_num1(n_trials, fn, "n_trials", lo = 0, lo_open = TRUE, null_ok = TRUE)
  chk_bool1(effective, fn, "effective")
  chk_num1(var_sr, fn, "var_sr", lo = 0, null_ok = TRUE)   # seit 1.7.0
  .of_check_common(fn, risk_free)
  rr <- .of_drop_flat(.of_returns(x, frequency, dates, risk_free, fn), "sharpe_deflated"); R <- rr$R
  N <- ncol(R)
  jj <- if (is.null(id)) 0 else {
    jj <- match(id, rr$cols)
    if (is.na(jj)) chk_stop("rs.id_punkt", fn)
    jj }
  # seit 1.7.0 im Kern (research_vec op 21): Sharpe je Spalte, rho (1, rho_method = "linear" oder Mittel des oberen Dreiecks
  # von cor), n_eff, Varianz der Sharpe Ratios, erwartetes Maximum (seit 1.6.5 exakt, mit expected_max = "bailey" die
  # Naeherung von Bailey & Lopez de Prado 2014), sr0, PSR und DSR. Seit 1.7.0 var_sr (Varianz der Sharpe Ratios p. a.)
  # statt der Schaetzung; ohne var_sr bei einer Spalte und mehr als einem Versuch die Ersatzvarianz 1 / (T - 1) je
  # Periode mit Warnung (bis 1.6.6 Varianz 0, also sr0 = 0 und DSR = PSR ohne Meldung)
  if (effective && is.null(n_trials)) .sl_experimentell("sharpe_deflated(effective)")   # seit 1.7.1 (Standard FALSE)
  o <- .research_vec(21L, R, c(nrow(R), N, jj, n_trials %||% NA, effective, rho_method == "linear",
                               expected_max == "bailey", rr$ppy, var_sr %||% NA, 1), 11L)
  if (o[10L] == 1) invisible(.sl_cor(R))                 # Warnung von cor (Standardabweichung null) wie bisher
  if (o[11L] != 0 && is.null(var_sr)) warning(chk_msg("k.dsr_ersatz", chk_fmt(o[6L]), as.integer(o[11L])), call. = FALSE)
  j <- o[1L]; rho <- o[8L]; n_eff <- o[7L]
  rz <- .of_rv(11, NULL, rho, 2L)                        # seit 1.7.0 im Kern (op 61 Art 11): rho fehlt, rho < 0
  if (rz[1L] == 1) stop(simpleError("missing value where TRUE/FALSE needed", quote(if (rho < 0) n_eff <- N)))
  if (rz[2L] == 1) n_eff <- N
  Nt <- n_trials %||% (if (effective) n_eff else N)
  structure(list(id = rr$cols[j], sharpe = setNames(o[2L], colnames(R)[j]), sr0 = o[3L], psr = o[4L], dsr = o[5L],
                 n_trials = Nt, n_points = N, n_eff = n_eff, rho = rho, var_sr = o[9L], n_obs = nrow(R),
                 frequency = frequency, expected_max = expected_max), class = "SimLevDSR")
}

#' @rdname sharpe_deflated
#' @param ... ungenutzt.
#' @export
print.SimLevDSR <- function(x, ...) {
  cat("Deflated Sharpe Ratio\n")
  cat(sprintf("  Punkt #%d, %d Beobachtungen (%s)\n", x$id, x$n_obs, x$frequency))
  cat(sprintf("  Sharpe Ratio (p. a.):                 %.3f\n", x$sharpe))
  cat(sprintf("  Versuche: %d nominal, %.1f effektiv (mittlere Korrelation %.2f), verwendet %.1f\n",
              x$n_points, x$n_eff, x$rho, x$n_trials))
  cat(sprintf("  Erwartetes Maximum ohne K\u00f6nnen (p. a.):  %.3f\n", x$sr0))
  cat(sprintf("  PSR (SR > 0):                         %.1f %%\n", 100 * x$psr))
  cat(sprintf("  DSR (SR > erwartetes Maximum):        %.1f %%\n", 100 * x$dsr))
  cat("  Lesart: DSR \u00fcber 95 % = Ergebnis h\u00e4lt der Mehrfachtest-Korrektur stand.\n")
  invisible(x)
}

#' Walk-Forward-Auswahl
#'
#' Waehlt in rollierenden Trainingsfenstern den besten Punkt einer
#' Parametersuche (oder das beste Plateau) und verkettet dessen Renditen im
#' jeweils folgenden Testfenster. So entsteht eine Out-of-Sample-Reihe, die
#' nur Informationen nutzt, die zum Entscheidungszeitpunkt vorlagen.
#' Verglichen wird mit dem nachtraeglich besten Punkt (Rueckschau) und mit dem
#' Durchschnitt aller Punkte (zufaellige Wahl).
#' Die Renditen je Punkt stammen aus dessen Lauf ueber die ganze Historie.
#' Ein Wechsel des gewaehlten Punkts kostet nichts (kein Handel, kein Spread,
#' keine Steuer); der Zustand des neuen Punkts (Bestaende, Signale) wird aus
#' dessen Lauf uebernommen.
#'
#' Gerechnet wird auf den taeglichen Renditen der Suche (keine
#' Aggregation). Das erste Trainingsfenster beginnt am ersten Tag der
#' gespeicherten Renditen; die Fenster ruecken um \code{step} vor, bis das
#' Testfenster am oder nach dem letzten Tag beginnen wuerde oder ein Fenster zu
#' kurz ist (weniger als 20 Trainings- oder 5 Testtage). Das letzte
#' Testfenster kann kuerzer als \code{test} sein.
#'
#' @param x \code{SimLevParamSearch} aus [param_search()] mit gespeicherten
#'   Renditen (\code{keep_returns = "day"}). Renditematrizen oder Listen von
#'   Ergebnissen werden nicht angenommen, weil Parameterwerte (und bei
#'   \code{select = "plateau"} der Suchraum) gebraucht werden. Bei
#'   \code{print()}/\code{plot()}: Objekt der Klasse \code{SimLevWalkForward}.
#' @param train,test,step Laenge des Trainingsfensters, Laenge des
#'   Testfensters und Vorschub der Fenster, jeweils in Jahren (Standard 5, 1
#'   und \code{step = test}); intern in ganze Monate umgerechnet
#'   (\code{round(12 * Jahre)}; Fenstergrenzen = Startdatum plus Monate, auf
#'   das Monatsende begrenzt, z. B. 31.01. + 1 Monat = 29.02.). Mit \code{step < test} ueberlappen die
#'   Testfenster; in \code{series} und \code{summary} zaehlt jeder Tag dann
#'   nur einmal, fuer das juengste Fenster, dessen Test schon begonnen hat
#'   (die Kennzahlen in \code{windows} beziehen sich auf das ganze
#'   Testfenster). Mit \code{step > test} entstehen Luecken zwischen den
#'   Testfenstern; sie fehlen in \code{series} und zaehlen nicht als Zeit.
#'   Seit 1.6.4 je eine Zahl, die gerundet mindestens einen Monat ergibt (12 * Jahre >= 1), hoechstens 100 Jahre.
#' @param anchored Logisch. \code{FALSE} (Standard) = rollierendes
#'   Trainingsfenster der Laenge \code{train}; \code{TRUE} = Training beginnt
#'   immer am ersten Tag (expandierendes Fenster).
#' @param metric Auswahl- und Bewertungskennzahl, je Fenster aus den
#'   Tagesrenditen: \code{"sharpe"} (Standard), \code{"sortino"},
#'   \code{"geometric"} oder \code{"mean"} (Definitionen wie bei [overfit_pbo()], je
#'   Tag, nicht annualisiert; hoeher = besser).
#' @param select \code{"best"} (Standard): Punkt mit der hoechsten
#'   Trainings-Kennzahl; \code{"plateau"}: Punkt mit dem hoechsten Mittel der
#'   Trainings-Kennzahl ueber seine Nachbarschaft (Nachbarn wie in
#'   [param_plateau()] mit \code{radius = 1} bzw. \code{k = 5}).
#' @param risk_free Risikoloser Zins in Prozent p. a. (2 = 2 %, Standard 0);
#'   wird als \code{risk_free / 100 / ppy} von jeder Tagesrendite abgezogen,
#'   \code{ppy} = (Anzahl Tage - 1) / (Zeitspanne in Tagen / 365.25). Wirkt
#'   auch auf \code{series} und die CAGR in \code{summary} (dann
#'   Ueberrenditen).
#' @param correlation Seit 1.6.5: Art der
#'   Walk-Forward-Korrelation je Fenster zwischen der In-Sample- und der
#'   Out-of-Sample-Kennzahl aller Punkte (Tinsley 2026): \code{"spearman"}
#'   (Standard), \code{"kendall"} oder \code{"pearson"}. NA bei weniger als drei
#'   Punkten mit Kennzahl oder ohne Streuung.
#' @return Objekt der Klasse \code{SimLevWalkForward}, eine Liste mit
#'   \describe{
#'     \item{\code{windows}}{data.frame je Testfenster: \code{train_start},
#'       \code{test_start}, \code{test_end} (Date), \code{id} (gewaehlter
#'       Punkt), eine Spalte je Parameter, \code{is_metric} und
#'       \code{oos_metric} (Kennzahl im Trainings- bzw. Testfenster),
#'       \code{oos_rank} (Rang des gewaehlten Punkts im Testfenster als
#'       Anteil, (Rang - 0.5) / Anzahl Punkte; nahe 1 = bester, 0.5 =
#'       Zufall), \code{oos_return} (Rendite des gewaehlten Punkts im
#'       Testfenster, Anteil) und \code{oos_average} (mittlere Rendite aller
#'       Punkte im Testfenster, Anteil).}
#'     \item{\code{series}}{data.frame mit \code{date} und den
#'       Wachstumsindizes (Startwert 1 vor dem ersten Testtag)
#'       \code{walk_forward} (verkettete gewaehlte Punkte),
#'       \code{hindsight} (Punkt mit dem hoechsten Endwert ueber alle
#'       Testtage) und \code{average} (taeglich gleichgewichteter Durchschnitt
#'       aller Punkte).}
#'     \item{\code{summary}}{benannter Vektor \code{cagr_walk_forward},
#'       \code{cagr_hindsight}, \code{cagr_average} (CAGR ueber die
#'       Testtage, Anteil p. a.; annualisiert ueber die von den Testtagen
#'       ueberdeckte Zeit, d. h. die Summe der Abstaende jedes Testtags zum
#'       vorherigen Datentag ohne den ersten Testtag - bei luecklosen
#'       Testfenstern die Spanne vom ersten bis zum letzten Testtag), \code{mean_oos_rank}, \code{efficiency}
#'       (mittlere OOS- durch mittlere IS-Kennzahl) und \code{switches}
#'       (Anzahl Wechsel des gewaehlten Punkts).}
#'     \item{\code{windows} (seit 1.6.5)}{zusaetzlich \code{wfc} (Walk-Forward-Korrelation
#'       der Kennzahlen aller Punkte), \code{oos_positive} (Anteil der Punkte mit
#'       OOS-Kennzahl > 0) und \code{is_pos_oos_neg} (Anteil mit IS > 0 und OOS < 0);
#'       \code{summary} zusaetzlich \code{mean_wfc} und \code{median_wfc}. Kennzahlen
#'       ohne Schwankung (Standardabweichung bzw. Abwaertsschwankung <= 1e-10 je Tag)
#'       sind NA (mit Warnung) und werden weder gewaehlt noch gerankt; Gleichstaende
#'       bis auf 1e-12 relativ zaehlen bei Auswahl (erster Punkt) und Rang (mittlerer
#'       Rang) als Gleichstand.}
#'     \item{\code{hindsight_id}, \code{metric}, \code{select},
#'       \code{train}, \code{test}, \code{anchored}, \code{params}}{Rueckschau-Punkt
#'       und Einstellungen.}
#'   }
#' @seealso [param_search()], [param_plateau()], [overfit_pbo()], [param_bootstrap()]
#' @examples
#' set.seed(1)
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = 3000))
#' d$A <- 100 * cumprod(1 + rnorm(3000, 3e-4, 0.011))
#' st <- create_strategy(A = asset_config("etf", "signal", signal_buy = "buy", signal_sell = "sell"))
#' ps <- param_search(d, function(p) list(strategy = st, signal = function(df) signal_sma(df$A, p$n, p$band)),
#'                    param_space(n = c(50, 100, 200), band = c(0, 2)), burn_in = 250)
#' wf <- overfit_walk_forward(ps, train = 3, test = 1)
#' wf
#' wf$summary
#' plot(wf)
#' overfit_walk_forward(ps, train = 3, test = 1, anchored = TRUE, select = "plateau")$summary
#' @export
overfit_walk_forward <- function(x, train = 5, test = 1, step = test, anchored = FALSE,
                         metric = c("sharpe", "sortino", "geometric", "mean"),
                         select = c("best", "plateau"), risk_free = 0,
                         correlation = c("spearman", "kendall", "pearson")) {
  fn <- "overfit_walk_forward"
  .e5_choice(metric, c("sharpe", "sortino", "geometric", "mean"), fn, "metric")   # Pruefung (Meldung auswahl)
  metric <- match.arg(metric)
  .e5_choice(select, c("best", "plateau"), fn, "select")   # Pruefung (Meldung auswahl)
  select <- match.arg(select)
  .e5_choice(correlation, c("spearman", "kendall", "pearson"), fn, "correlation")   # seit 1.6.5
  correlation <- match.arg(correlation)
  if (!inherits(x, "SimLevParamSearch") || is.null(x$returns)) chk_stop("ut2.ps_renditen", "overfit_walk_forward")
  # seit 1.6.4: Jahre, die gerundet mindestens einen Monat ergeben, hoechstens 100 Jahre (step = 0 lief endlos)
  for (a in c("train", "test", "step")) {
    v <- get(a)
    chk_nofactor(v, fn, a)
    if (!(is.numeric(v) && length(v) == 1L && is.finite(v) && round(12 * v) >= 1)) chk_stop("e5.jahre_monat", fn, a)
    chk_max(v, 100, fn, a)
  }
  chk_bool1(anchored, fn, "anchored")
  .of_check_common(fn, risk_free)
  rr <- .of_returns(x, "day", risk_free = risk_free, fn = fn); R <- rr$R; d <- rr$dates
  # Nachbarn je Zeile von x$results als CSR (Anfaenge 0-basiert, Zeilen 1-basiert)
  ptr <- idx <- NULL
  if (select == "plateau") {
    nb <- .ps_neighbours(x)
    ptr <- c(0, cumsum(as.double(lengths(nb)))); idx <- as.integer(unlist(nb))
  }
  # seit 1.7.0 im Kern (core/slk_por_research.h, wf_windows): Fenstergrenzen von t0 aus ueber .add_months(t0,
  # round(Monate)) (auf das Monatsende begrenzt; Ende bei ts >= letzter Tag oder < 20 Trainings- bzw. < 5 Testtagen),
  # Kennzahl je Fenster (wie .of_col_metric), bei "plateau" Mittel ueber die Nachbarn (na.rm), Auswahl und Rang mit
  # Toleranz 1e-12 (wie .of_which_max_tol, .of_rank_tol), Walk-Forward-Korrelation (NA bei weniger als drei Paaren oder
  # ohne Streuung). Ueberrendite unter -1 bei "geometric": eigene Warnung statt "NaNs produced" (seit 1.6.5).
  par <- c(train, test, step, anchored, match(metric, c("sharpe", "sortino", "geometric", "mean")) - 1,
           match(correlation, c("pearson", "kendall", "spearman")) - 1, nrow(x$results), 1e-12, 1, 0)   # Regel 1 seit 1.7.0
  k <- .Call(C_wf_windows, R, as.double(d), rr$cols, ptr, idx, par)
  # seit 1.7.0 auch ohne eindeutigen Hoechstwert (lauter +Inf bzw. -Inf; bis 1.6.6 rechnete R dann mit NA weiter)
  if (k$code == 1L) chk_stop("b2.wf_keine_kennzahl", fn, format(d[k$wo]))
  nW <- k$nw
  if (!nW) chk_stop("rs.wf_kurz", fn)
  if (k$n_flat > 0) warning(chk_msg("b2.wf_flach", fn, as.integer(k$n_flat), as.integer(k$n_val)), call. = FALSE)
  if (any(k$tl == 1L)) warning(chk_msg("b2.wf_totalverlust", fn, rr$cols[k$tl == 1L]), call. = FALSE)
  i <- seq_len(nW)
  rows <- matrix(k$rows, k$cap, 3L)[i, , drop = FALSE]; V <- matrix(k$val, k$cap, 8L)[i, , drop = FALSE]
  id <- rr$cols[k$sel[i]]
  # Zeilennamen wie bis 1.6.6 (rbind der Fensterzeilen: Name des gewaehlten Punkts, make.unique)
  W <- data.frame(train_start = d[rows[, 1]], test_start = d[rows[, 2]], test_end = d[rows[, 3]], id = unname(id),
                  is_metric = V[, 1], oos_metric = V[, 2], oos_rank = V[, 3], oos_return = V[, 4], oos_average = V[, 5],
                  wfc = V[, 6], oos_positive = V[, 7], is_pos_oos_neg = V[, 8])
  if (!is.null(names(id))) attr(W, "row.names") <- make.unique(names(id), sep = "")
  W <- cbind(W[, 1:4], x$results[W$id, x$params, drop = FALSE], W[, -(1:4)])
  # Testtage ohne Ueberlappung (jeder Tag gehoert zum juengsten Fenster, dessen Test begonnen hat), Reihen, Rueckschau-
  # Punkt, Jahre ueber die Testtage (Luecken zwischen Fenstern zaehlen nicht) und Zusammenfassung im Kern (wf_series)
  s <- .Call(C_wf_series, R, as.double(d), rows, k$sel[i], V)
  m <- length(s$trow); S3 <- matrix(s$series, m, 3L); hind <- s$hind
  rn <- rownames(R)[s$trow]
  hs <- S3[, 2]; av <- S3[, 3]; names(hs) <- rn; names(av) <- rn
  series <- data.frame(date = d[s$trow], walk_forward = S3[, 1], hindsight = hs, average = av)
  smry <- setNames(c(s$cagr, s$smry), c("cagr_walk_forward", "cagr_hindsight", "cagr_average", "mean_oos_rank", "efficiency",
                                         "switches", "mean_wfc", "median_wfc"))
  structure(list(windows = W, series = series, summary = smry, hindsight_id = rr$cols[hind], metric = metric,
                 select = select, train = train, test = test, anchored = anchored, params = x$params,
                 correlation = correlation),
            class = "SimLevWalkForward")
}

#' @rdname overfit_walk_forward
#' @param ... ungenutzt.
#' @export
print.SimLevWalkForward <- function(x, ...) {
  cat(sprintf("Walk-Forward (%s, Training %g J., Test %g J., Auswahl %s nach %s)\n", if (x$anchored) "verankert" else "rollierend",
              x$train, x$test, x$select, x$metric))
  W <- x$windows
  y <- data.frame(Test = paste(format(W$test_start, "%Y-%m"), format(W$test_end, "%Y-%m"), sep = " bis "),
                  Punkt = W$id, W[, x$params, drop = FALSE],
                  IS = sprintf("%.3f", W$is_metric), OOS = sprintf("%.3f", W$oos_metric),
                  `OOS-Rang` = sprintf("%.0f %%", 100 * W$oos_rank), Rendite = sprintf("%.1f %%", 100 * W$oos_return),
                  Mittel = sprintf("%.1f %%", 100 * W$oos_average), check.names = FALSE)
  print(y, row.names = FALSE)
  s <- x$summary
  cat(sprintf("\nCAGR Walk-Forward %.2f %%, R\u00fcckschau-Bester (#%d) %.2f %%, Durchschnitt aller Punkte %.2f %%\n",
              100 * s["cagr_walk_forward"], x$hindsight_id, 100 * s["cagr_hindsight"], 100 * s["cagr_average"]))
  cat(sprintf("Mittlerer OOS-Rang %.0f %% (50 %% = Zufall), Effizienz OOS/IS %.2f, %d Wechsel\n",
              100 * s["mean_oos_rank"], s["efficiency"], s["switches"]))
  # seit 1.6.5: Walk-Forward-Korrelation je Fenster, Mittel und Median
  if (!is.null(x$correlation))
    cat(sprintf("Walk-Forward-Korrelation IS/OOS (%s) Mittel %.2f, Median %.2f\n", x$correlation,
                s["mean_wfc"], s["median_wfc"]))
  invisible(x)
}

#' @rdname overfit_walk_forward
#' @export
plot.SimLevWalkForward <- function(x, ...) {
  s <- x$series
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(3.6, 4.4, 2.6, 1), mgp = c(2.5, 0.6, 0), las = 1, cex.axis = 0.85)
  graphics::matplot(s$date, cbind(s$walk_forward, s$hindsight, s$average), type = "l", lty = 1, lwd = c(2, 1.3, 1.3),
                    col = c("#2C6E9B", "#B5562B", "grey45"), log = "y", xaxt = "n", xlab = "", ylab = "Wachstum (log)",
                    main = "Walk-Forward Out-of-Sample")
  graphics::axis.Date(1, s$date)
  graphics::legend("topleft", c("Walk-Forward", "R\u00fcckschau-Bester", "Durchschnitt"), col = c("#2C6E9B", "#B5562B", "grey45"),
                   lwd = 2, bty = "n", cex = 0.8)
  invisible(x)
}

#' Beste Punkte einer Parametersuche auf Bootstrap-Pfaden pruefen
#'
#' Baut fuer die \code{top} besten Punkte (nach Zielgroesse oder Plateau) die
#' Strategie-Spezifikationen mit dem \code{builder} der Suche und wertet sie
#' gemeinsam mit [bootstrap_study()] auf denselben Pfaden aus. Der
#' \code{builder} muss mit den Spaltennamen der Pfade arbeiten (Indizes,
#' Hebelprodukte, Zusatzreihen aus \code{config}); abweichende Namen lassen
#' sich ueber \code{map} in der Spezifikation abbilden.
#'
#' Die Signalfunktion der Spezifikation wird je Pfad neu berechnet; ein
#' \code{data}-Element der Spezifikation (Funktion \code{df -> df}, siehe
#' [param_search()]) wertet [bootstrap_study()] nicht aus. \code{sim_args}
#' und \code{burn_in} werden aus der Suche uebernommen, lassen sich aber
#' ueber \code{...} ueberschreiben.
#'
#' @param x \code{SimLevParamSearch} aus [param_search()] (verwendet werden
#'   \code{results}, \code{builder}, \code{sim_args} und \code{burn_in};
#'   gespeicherte Renditen sind nicht noetig).
#' @param data Historie fuer die Pfaderzeugung: data.frame oder Matrix mit
#'   den Spalten aus \code{config}, Format wie bei [bootstrap()].
#' @param config Konfiguration aus [bootstrap_config()].
#' @param ids Ganzzahliger Vektor von \code{id}-Werten aus \code{x$results};
#'   \code{NULL} (Standard) = die \code{top} besten Punkte nach \code{by}.
#'   Seit 1.6.4 nur vorhandene id-Werte ohne Doppel.
#' @param top Anzahl bester Punkte (ganze Zahl, Standard 5); nur ohne
#'   \code{ids}.
#'   Seit 1.6.4 ganze Zahl >= 1.
#' @param by Rangfolge fuer \code{top}: \code{"objective"} (Standard,
#'   Zielgroesse der Suche) oder \code{"plateau"} (\code{plateau_mean} aus
#'   [param_plateau()]); Richtung nach \code{x$maximize}, Punkte mit \code{NA}
#'   entfallen.
#' @param map Benannter Zeichenvektor von Spalten-Aliasen, die jeder
#'   Spezifikation hinzugefuegt werden, z. B. \code{c(letf = "eu_l2")}, wenn
#'   die Strategie in der Suche auf die Spalte \code{letf} zugreift und im
#'   Pfad das Hebelprodukt \code{eu_l2} heisst. \code{NULL} (Standard) =
#'   keine.
#' @param include Weitere Strategien als benannte Liste im Format von
#'   \code{strategies} in [bootstrap_study()], z. B. ein Buy-and-Hold
#'   (Standard: keine).
#' @param ... Weitere Argumente fuer [bootstrap_study()], z. B.
#'   \code{method}, \code{n} (Anzahl Pfade), \code{params}, \code{seed},
#'   \code{cores}, \code{progress}, \code{sim_args}, \code{burn_in}.
#'   Seit 1.6.4 nur Argumente von bootstrap_study(); unbekannte oder doppelte Namen sind ein Fehler.
#' @return Objekt der Klasse \code{SimLevBootstrapStudy} (siehe
#'   [bootstrap_study()]); die Strategien heissen \code{p<id>} (plus die
#'   Namen aus \code{include}). Attribut \code{param_ids}: benannter Vektor
#'   Strategiename -> \code{id}.
#' @seealso [param_search()], [bootstrap_study()], [bootstrap_probability()],
#'   [overfit_walk_forward()]
#' @examples
#' set.seed(2); n <- 1500
#' h <- data.frame(us = 1 + rnorm(n, 3e-4, 0.01))     # Historie: Brutto-Tagesrenditen
#' cfg <- bootstrap_config(c(us = "us"))
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n + 1),
#'                 us = 100 * cumprod(c(1, h$us)))
#' st <- create_strategy(us = asset_config("etf", "signal", signal_buy = "buy", signal_sell = "sell"))
#' ps <- param_search(d, function(p) list(strategy = st, signal = function(df) signal_sma(df$us, p$n)),
#'                    param_space(n = c(20, 50, 100)), burn_in = 100)
#' bs <- param_bootstrap(ps, h, cfg, top = 2, method = "stationary", n = 3,
#'                       params = list(L = 50), seed = 1, progress = FALSE)
#' attr(bs, "param_ids")
#' bs$results[, c("strategy", "path", "cagr", "max_drawdown")]
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Hat ohne ids kein Suchpunkt eine Zielgroesse (alle NA, z. B. auf einer Reihe ohne Schwankung), bricht die
#'   Funktion mit dieser Ursache ab (auch mit include).
#' @export
param_bootstrap <- function(x, data, config, ids = NULL, top = 5L, by = c("objective", "plateau"),
                            map = NULL, include = list(), ...) {
  fn <- "param_bootstrap"
  .e5_choice(by, c("objective", "plateau"), fn, "by")   # Pruefung (Meldung auswahl)
  by <- match.arg(by)
  if (!inherits(x, "SimLevParamSearch")) chk_stop("klasse", "param_bootstrap", "x", "param_search()")
  # seit 1.6.4: ids ganze Zahlen aus x$results$id ohne Doppel, top ganze Zahl >= 1,
  # map benannter Zeichenvektor, include benannte Liste, ... nur Argumente von bootstrap_study()
  if (!is.null(ids)) {
    chk_nofactor(ids, fn, "ids")
    if (!(is.numeric(ids) && length(ids) >= 1L && all(is.finite(ids)) && all(ids %in% x$results$id)) || anyDuplicated(ids))
      chk_stop("e5.ids", fn)
  }
  chk_int1(top, fn, "top", lo = 1)
  if (!is.null(map)) {
    chk_nofactor(map, fn, "map")
    nm <- names(map)
    if (!(is.character(map) && length(map) >= 1L && !anyNA(map) && all(nzchar(map)) && !is.null(nm) && !anyNA(nm) &&
          all(nzchar(nm)))) chk_stop("e5.map", fn)
  }
  if (!(is.list(include) && !is.data.frame(include) && (!length(include) || (!is.null(names(include)) &&
        !anyNA(names(include)) && all(nzchar(names(include)))))))
    chk_stop("e2.benannt", fn, "include")
  chk_dots(names(list(...)) %||% character(0), .pb_args, fn, taken = c("data", "config", "strategies"))
  if (is.null(ids)) {
    # seit 1.7.0 nach dem Plateau in der Reihenfolge aus dem Kern (wie order(plateau, decreasing, na.last = NA))
    ids <- if (by == "plateau") { pp <- .ps_plateau(x); x$results$id[utils::head(pp$ord, min(top, pp$nok))] }
           else x$results$id[utils::head(.of_order(x$results[[x$objective]], isTRUE(x$maximize), NA), top)]
    # seit 1.7.0: kein Suchpunkt mit Zielgroesse (alle NA, z. B. Reihe ohne Schwankung) -> Abbruch mit Ursache
    if (!length(ids)) chk_stop("k.pb_ohne", x$objective, nrow(x$results))
  }
  # seit 1.6.5: Namen p<id> ohne Exponentenschreibweise; ein Name aus include, der
  # fuer einen Suchpunkt vergeben ist, ist ein Fehler (bis 1.6.4: R Meldung zu doppelten Namen, Python/Julia ersetzten
  # den Suchpunkt still)
  nm_specs <- sprintf("p%d", as.integer(ids))
  dup <- intersect(nm_specs, names(include))
  if (length(dup)) chk_stop("b2.pb_include", fn, dup[1])
  specs <- lapply(ids, function(i) {
    sp <- .as_spec(x$builder(as.list(x$results[i, x$params, drop = FALSE])))
    # seit 1.6.5: map ersetzt gleiche Aliase der Suche (bis 1.6.4 gewann in R still
    # die Zuordnung der Suche, in Python und Julia die angegebene)
    if (!is.null(map)) { m <- sp$map; m[names(map)] <- map; sp$map <- m }
    sp
  })
  names(specs) <- nm_specs
  # sim_args aus ... ergaenzen die der Suche (oberste Ebene; Bausteine werden ersetzt, nicht gemischt)
  dots <- list(...); sa <- x$sim_args %||% list()
  if ("sim_args" %in% names(dots)) { sa <- .sim_args_set(sa, dots$sim_args, "param_bootstrap"); dots$sim_args <- NULL }
  args <- utils::modifyList(list(data = data, config = config, strategies = c(specs, include),
                                 burn_in = x$burn_in), dots)
  args$sim_args <- sa
  st <- do.call(bootstrap_study, args)
  attr(st, "param_ids") <- stats::setNames(ids, names(specs))
  st
}

# Argumente, die param_bootstrap() ueber ... an bootstrap_study() weitergibt (beim Bau festgelegt, seit 1.6.4)
.pb_args <- setdiff(names(formals(bootstrap_study)), c("data", "config", "strategies", "..."))

#' Sharpe-Ratio-Abschlag fuer Mehrfachtests (Harvey & Liu 2015)
#'
#' Wandelt die Sharpe Ratio jedes Punkts einer Suche (oder gegebene Sharpe
#' Ratios) in einen t-Wert und p-Wert, korrigiert die p-Werte fuer die Zahl
#' der Versuche (Bonferroni, Holm, Benjamini-Hochberg-Yekutieli) und rechnet
#' sie in eine "abgeschlagene" Sharpe Ratio zurueck:
#' \deqn{SR^{adj} = F_{T-1}^{-1}(1 - p^{adj}/2) / \sqrt{T}}
#' mit der t-Verteilung \eqn{F_{T-1}} mit \eqn{T - 1} Freiheitsgraden (Harvey & Liu
#' 2015, Gl. 3; mit \code{distribution = "normal"} steht \eqn{\Phi} an ihrer Stelle).
#' Der Abschlag \eqn{1 - SR^{adj}/SR} zeigt, wie viel der gemessenen
#' Sharpe Ratio die Suche selbst erklaert.
#'
#' Der t-Wert ist \eqn{SR \sqrt{T}} mit der Sharpe Ratio je Periode und
#' \eqn{T} Perioden, der p-Wert zweiseitig aus derselben Verteilung
#' (Standard t-Verteilung mit \eqn{T - 1} Freiheitsgraden). Die
#' abgeschlagene Sharpe Ratio je Periode wird mit \eqn{\sqrt{ppy}}
#' annualisiert und erhaelt das Vorzeichen von \eqn{SR}. Bei Renditen werden
#' Spalten ohne Schwankung (Standardabweichung <= 1e-10 je Periode) mit
#' Warnung ausgeschlossen (Sharpe Ratio nicht definiert).
#'
#' Die abgeschlagene Sharpe Ratio ist eine Testgroesse, kein Schaetzer der
#' wahren Sharpe Ratio. In einer Studie nur mit simulierten Renditen (echte
#' Maerkte sind nicht geprueft) hielten die Fehlerraten (mindestens ein
#' Fehlalarm mit Bonferroni und Holm 1,6 bis 5,6 %, Anteil falscher Funde mit
#' BHY 0,3 bis 2,4 %); der Abschlag des Besten betrug ohne Koennen 84 bis 97 %
#' (wahr waeren 100 %), bei einem echten Vorteil 26 bis 50 % (wahrer Abschlag
#' -1 bis 22 %).
#'
#' @param x Eingabe: \code{SimLevParamSearch} aus [param_search()] mit
#'   gespeicherten Renditen, numerische Renditematrix bzw. data.frame nur aus
#'   numerischen Spalten (Zeilen = Perioden, Spalten = Punkte, einfache
#'   Renditen als Anteil; wie bei [overfit_pbo()]) oder numerischer Vektor
#'   annualisierter Sharpe Ratios (dann \code{n_obs} und \code{ppy}
#'   angeben).
#' @param n_obs Anzahl Perioden \eqn{T}, auf denen die Sharpe Ratios
#'   beruhen (Perioden der Laenge, die \code{ppy} beschreibt); nur und
#'   zwingend bei Vektor-Eingabe. Sonst die Zeilenzahl nach Aggregation.
#'   Seit 1.6.4 ganze Zahl >= 1; die Sharpe Ratios in x muessen endlich sein.
#' @param n_tests Gesamtzahl der Versuche \eqn{M} (ganze Zahl).
#'   \code{NULL} (Standard) = Anzahl Sharpe Ratios bzw. Punkte; bei
#'   frueheren Suchen entsprechend hoeher ansetzen (fehlende Versuche gehen
#'   mit p = 1 in die Korrektur ein).
#'   Seit 1.6.4 ganze Zahl von 1 bis 10^8, mindestens die Anzahl Sharpe Ratios bzw. Punkte (sonst ein Fehler).
#' @param frequency,dates,risk_free Aggregation, Datum und risikoloser Zins
#'   (Prozent p. a.) wie bei [overfit_pbo()]; nur bei Suche oder Matrix.
#' @param ppy Perioden je Jahr, nur bei Vektor-Eingabe (Standard 52 =
#'   Wochen). Bei Suche oder Matrix wird es wie bei [overfit_pbo()] bestimmt (aus
#'   dem Datum geschaetzt, sonst 252/52/12 je \code{frequency}).
#' @param distribution Seit 1.6.5: Verteilung des t-Werts in beiden
#'   Richtungen (p-Wert und Rueckrechnung der abgeschlagenen Sharpe Ratio):
#'   \code{"t"} (Standard) = t-Verteilung mit \eqn{T - 1} Freiheitsgraden nach Harvey
#'   & Liu (2015, Gl. 3; braucht \code{n_obs >= 2}); \code{"normal"} =
#'   Normalverteilung wie bis 1.6.4. Wo der p-Wert unterlaeuft (unter 1e-290),
#'   rechnet SimLev im Log-Massstab (bis 1.6.4 Abschlag \code{-Inf}); die
#'   Spalten \code{p} und \code{p_*} zeigen dort 0. Die Korrektur nach Holm und BY
#'   rechnet ohne Auffuellen der weiteren Tests (gleiche Werte).
#' @return data.frame je Punkt, absteigend nach \code{sharpe} sortiert, mit
#'   \code{id} (Punkt bzw. Spaltennummer; bei Vektoren die Position),
#'   \code{sharpe} (p. a.), \code{t}, \code{p} und fuer jedes Verfahren
#'   \code{bonferroni}, \code{holm} und \code{bhy}
#'   (Benjamini-Hochberg-Yekutieli) die Spalten \code{p_<verfahren>}
#'   (angepasster p-Wert), \code{sharpe_<verfahren>} (abgeschlagene Sharpe
#'   Ratio p. a.) und \code{haircut_<verfahren>} (Abschlag als Anteil;
#'   \code{NA} bei \code{sharpe = 0}). Attribute \code{n_tests} und
#'   \code{n_obs}.
#' @seealso [sharpe_deflated()], [overfit_pbo()], [overfit_reality_check()],
#'   [param_search()]
#' @examples
#' # Zwei Sharpe Ratios p. a. aus 10 Jahren Wochendaten, 50 Versuche insgesamt
#' sharpe_haircut(c(1, 0.5), n_obs = 520, n_tests = 50, ppy = 52)
#' # Renditematrix: 20 Zufallsstrategien, Tagesrenditen ohne Datum (ppy = 252)
#' set.seed(1)
#' R <- matrix(rnorm(2000 * 20, 2e-4, 0.01), 2000)
#' head(sharpe_haircut(R, frequency = "day"), 3)
#' @references Harvey, C. R. & Liu, Y. (2015), Backtesting, Journal of
#'   Portfolio Management 42(1), 13-28.
#' @export
sharpe_haircut <- function(x, n_obs = NULL, n_tests = NULL, frequency = c("week", "day", "month"), dates = NULL,
                           risk_free = 0, ppy = 52, distribution = c("t", "normal")) {
  fn <- "sharpe_haircut"
  .e5_choice(frequency, c("week", "day", "month"), fn, "frequency")   # Pruefung (Meldung auswahl)
  frequency <- match.arg(frequency)
  .e5_choice(distribution, c("t", "normal"), fn, "distribution")   # seit 1.6.5
  distribution <- match.arg(distribution)
  # seit 1.6.4: n_tests ganze Zahl von 1 bis 10^8, Sharpe Ratios endlich, n_obs ganze Zahl
  if (!is.null(n_tests)) { chk_int1(n_tests, fn, "n_tests", lo = 1); chk_max(n_tests, 1e8, fn, "n_tests") }
  .of_check_common(fn, risk_free)
  if (is.numeric(x) && is.null(dim(x)) && !is.factor(x)) {
    if (!all(is.finite(x))) chk_stop("e2.zahlen_endlich", fn, "x")
    if (is.null(n_obs)) chk_stop("fehlt", fn, "n_obs")
    chk_int1(n_obs, fn, "n_obs", lo = 1)
    chk_num1(ppy, fn, "ppy", lo = 0, lo_open = TRUE)
    sr <- x; Tn <- n_obs; ids <- seq_along(x); ann <- 1
  } else {
    rr <- .of_drop_flat(.of_returns(x, frequency, dates, risk_free, fn), "sharpe_haircut")
    sr <- .of_col_metric(rr$R, "sharpe"); Tn <- nrow(rr$R)
    ppy <- rr$ppy; ids <- rr$cols; ann <- 0
  }
  # seit 1.6.4 mindestens so viele Tests wie Sharpe Ratios (bis dahin still durch deren Zahl ersetzt, das
  # Attribut n_tests nannte den angegebenen Wert)
  if (!is.null(n_tests) && n_tests < length(sr)) chk_stop("ut2.n_tests", fn)
  M <- n_tests %||% length(sr)
  # seit 1.6.5: Standard t-Verteilung mit T - 1 Freiheitsgraden in beiden Richtungen (Harvey & Liu
  # 2015, Gl. 3); distribution = "normal" rechnet wie bis 1.6.4 mit der Normalverteilung
  if (distribution == "t" && Tn < 2) chk_stop("b2.haircut_t", fn)
  # seit 1.6.5 t-Verteilung mit T - 1 Freiheitsgraden bzw. normal, wo p unterlaeuft (p < 1e-290) im Log-Massstab
  # (tail_logp, tail_logp_inv); seit 1.7.0 die ganze Rechnung samt Reihenfolge der Zeilen im Kern (research_vec op 22)
  k <- length(sr)
  o <- matrix(.research_vec(22L, sr, c(Tn, ppy, M, distribution == "normal", ann), 13 * k), k)
  sh <- o[, 1L]; if (!is.null(names(sr))) names(sh) <- names(sr)      # Zeilennamen wie bisher
  out <- data.frame(id = ids, sharpe = sh, t = o[, 2L], p = o[, 3L])
  meth <- c("bonferroni", "holm", "bhy")
  for (m in 1:3) {
    out[[paste0("p_", meth[m])]] <- o[, 3L * m + 1L]; out[[paste0("sharpe_", meth[m])]] <- o[, 3L * m + 2L]
    hc <- o[, 3L * m + 3L]
    out[[paste0("haircut_", meth[m])]] <- if (any(sh != 0, na.rm = TRUE)) hc else as.logical(hc)   # Typ wie ifelse
  }
  attr(out, "n_tests") <- M; attr(out, "n_obs") <- Tn
  attr(out, "distribution") <- distribution
  out[o[, 13L], ]
}

# Hilfskerne seit 1.6.5 (core/slk_por_research.h, research_vec; Python _signals_core.research_vec, Julia
# SignalsCore.research_vec): 1 erwartetes Maximum von N Standardnormalen, 2 sum(1 / (1:n)) wie R, 3 Risikozustand der
# Zielvolatilitaet, 4 expandierender Median, 5 Drawdown-Polster; seit 1.7.0 die Statistik-Helfer (ops 11-22, 39; Liste
# im Kern). Warnungen der Verteilungsbausteine gibt die Huelle wie bei .sl_pt aus.
.research_vec <- function(op, x, par, nout)
  .Call(C_research_vec, as.integer(op), as.numeric(x), as.numeric(par), as.numeric(nout))

# Rechnungen von overfitting, param_search und sensitivity im Kern (seit 1.7.0, research_vec op 61; Arten in
# core/slk_por_research.h bei research_vec)
.of_rv <- function(art, x, par, nout) .research_vec(61L, x, c(art, par), nout)

# order(v, decreasing, na.last) im Kern (op 61 Art 6, sl_r_order; stabil, NA und NaN fehlend, -0 == 0); 1-basiert
.of_order <- function(v, decreasing = FALSE, na_last = TRUE) {
  o <- .of_rv(6, v, c(decreasing, c(1, 0, -1)[match(na_last, c(TRUE, FALSE, NA))]), length(v) + 2L)
  as.integer(utils::head(o[-(1:2)], o[1L]))
}
