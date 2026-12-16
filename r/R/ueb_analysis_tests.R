# =============================================================================
#  ueb_analysis_tests.R  —  Signal-Analyse, statistische Tests, Heatmaps
# -----------------------------------------------------------------------------
#  sharpe_test()        Unterschied zweier Sharpe Ratios (Ledoit & Wolf 2008:
#                       HAC-Delta-Methode oder Block-Bootstrap)
#  overfit_reality_check()      White (2000) Reality Check und Hansen (2005) SPA:
#                       schlaegt die beste von vielen Strategien die
#                       Benchmark mehr als zufaellig?
#  sharpe_min_track_record()   Mindestlaenge einer Historie fuer eine Sharpe-Aussage
#                       (Bailey & Lopez de Prado 2012)
#
# Diese Datei enthaelt:
#   .ret_from()
#   print.SimLevRealityCheck()
# .Call-Huellen: src/b_ueb.cpp (C_reality_check, C_sharpe_boot, C_sharpe_delta); src/b_ueb_research.cpp
#   (C_ueb_ppy_dates, C_ueb_ratio_m1, C_ueb_sharpe_min_track), registriert in src/init.cpp;
#   Rechnung in slc_gkx_ctx.cpp, slk_ueb_research.h (Kopien von core/).
# =============================================================================

#' Periodenrenditen aus Ergebnis, data.frame oder Vektor
#' @keywords internal
#' @noRd
.ret_from <- function(x, frequency, inflation = NULL) {
  if (is.numeric(x) && is.null(dim(x))) return(list(r = x, date = NULL))
  s <- .da_series(x, "x")
  if (!is.null(inflation)) s <- .da_deflate(s, inflation)
  if (frequency == "day") { keep <- c(TRUE, !s$filled[-1]); d <- s$date[keep]; v <- s$value[keep] }
  else { e <- .period_last(s$date, frequency); d <- s$date[e]; v <- s$value[e] }   # seit 1.7.0 im Kern
  list(r = .Call(C_ueb_ratio_m1, as.double(v), max(length(v) - 1L, 0L)), date = d[-1], lvl = v,
       ldate = d)   # Quotient - 1 (ueb_ratio_m1)
}

#' Test auf gleiche Sharpe Ratios
#'
#' Prueft, ob sich die Sharpe Ratios zweier Strategien unterscheiden, mit Standardfehlern fuer autokorrelierte,
#' heteroskedastische und schwer verteilte Renditen (Ledoit & Wolf 2008; bei Volatilitaetsclustern zusammen mit
#' hoeherer Sharpe Ratio nicht verlaesslich, siehe Wahl des Verfahrens): mit der Delta-Methode und
#' Newey-West-Kovarianz (\code{"hac"}) oder einem Block-Bootstrap der Renditepaare (\code{"bootstrap"}, seit 1.6.5
#' studentisiert und zirkulaer wie bei Ledoit & Wolf). Der klassische Jobson-Korkie-Test unterstellt Normalverteilung
#' und unabhaengige Renditen und ist fuer Finanzdaten zu optimistisch.
#'
#' Fertige Simulationen lassen sich direkt vergleichen: \code{x} und
#' \code{y} duerfen Ergebnisse von [simulation()] sein. Die Sharpe Ratio ist
#' hier Mittelwert / Standardabweichung der Periodenrenditen, ohne Abzug
#' eines risikolosen Zinses, annualisiert mit \eqn{\sqrt{ppy}}.
#'
#' Mindestens 10 gemeinsame Renditepaare sind noetig, und keine der beiden
#' Reihen darf die Varianz 0 haben (sonst Fehler). Identische Reihen ergeben
#' \code{difference = 0}, \code{se = 0}, \code{z = 0} und \code{p_value = 1}.
#'
#' Studentisierter Bootstrap (Standard bei \code{method = "bootstrap"} seit 1.6.5, Ledoit & Wolf 2008,
#' Abschnitt 3.2.2 und Bemerkung 3.2): \eqn{\Delta = \mu_x/\sigma_x - \mu_y/\sigma_y}; Standardfehler
#' \eqn{s(\hat\Delta) = \sqrt{\nabla f' \hat\Psi \nabla f / T}} (Gl. 5) mit der HAC-Kovarianz der Momente
#' \eqn{(r_x, r_y, r_x^2, r_y^2)}; Teststatistik \eqn{d = |\hat\Delta| / s(\hat\Delta)}. Je Wiederholung
#' \eqn{m} werden Bloecke der festen Laenge \eqn{b} mit gleichverteiltem Start zyklisch gezogen; der
#' Standardfehler der Stichprobe ist \eqn{s(\hat\Delta^*_m)} aus
#' \eqn{\hat\Psi^* = l^{-1} \sum_{j=1}^{l} \zeta_j \zeta_j'}, \eqn{\zeta_j = b^{-1/2} \sum_{t=1}^{b} y^*_{(j-1)b+t}},
#' \eqn{l = \lfloor T/b \rfloor} (Gl. 8), \eqn{d^*_m = |\hat\Delta^*_m - \hat\Delta| / s(\hat\Delta^*_m)}.
#' p-Wert \eqn{(\#\{d^*_m \ge d\} + 1)/(B + 1)} (Gl. 9), Intervall
#' \eqn{\hat\Delta \pm z^*_{0.95}\, s(\hat\Delta)} mit dem 95-%-Quantil
#' der \eqn{d^*_m} (Gl. 7); \code{se} ist
#' \eqn{s(\hat\Delta)}, \code{z} = \code{difference / se}. Die Blocklaenge waehlt SimLev nicht
#' datenabhaengig (die Kalibrierung von Ledoit & Wolf, Algorithmus 3.1, ist nicht umgesetzt).
#'
#' @param x,y Zwei Renditequellen derselben Art (nicht mischen, sonst
#'   Fehler):
#'   \itemize{
#'     \item numerische Vektoren einfacher Periodenrenditen als Anteil
#'       (0.01 = 1 %), gleich lang und zeitgleich; Paare mit einem nicht
#'       endlichen Wert werden entfernt;
#'     \item \code{SimLevResult} aus [simulation()] (verwendet wird der um
#'       Ein- und Auszahlungen bereinigte Wertindex aus [result_index()];
#'       bei \code{"day"} ohne aufgefuellte Tage) oder \code{data.frame} mit
#'       Spalte \code{date} und einer Wertspalte (\code{value}, sonst die
#'       erste numerische Spalte; Niveaus, keine Renditen). Daraus werden
#'       Renditen von Periodenende zu Periodenende der \code{frequency}
#'       gebildet und nur gemeinsame Perioden-Enddaten verwendet.
#'   }
#' @param frequency Periodenlaenge: \code{"week"} (Standard, ISO-Wochen),
#'   \code{"day"} oder \code{"month"}. Bei Vektor-Eingabe bestimmt sie nur
#'   den Standardwert von \code{ppy}.
#' @param method \code{"hac"} (Standard): Delta-Methode mit
#'   HAC-Kovarianz (Standard Newey-West, Bartlett-Kern, Lag
#'   \eqn{\lfloor 4 (T/100)^{2/9} \rfloor}; siehe \code{kernel}, \code{prewhiten}); \code{"bootstrap"}:
#'   seit 1.6.5 studentisierter zirkulaerer Block-Bootstrap der Renditepaare nach Ledoit & Wolf (2008,
#'   Abschnitt 3.2.2, siehe \code{studentize} und Details); mit \code{studentize = FALSE}
#'   stationaerer Block-Bootstrap wie bis 1.6.4 (Standardfehler =
#'   Standardabweichung der Bootstrap-Differenzen, p-Wert = Anteil der
#'   Wiederholungen mit \eqn{|d^* - d| \ge |d|}, Intervall = 2.5- und
#'   97.5-%-Quantil der Bootstrap-Differenzen).
#' @param B Anzahl Bootstrap-Wiederholungen (ganze Zahl, Standard 2000); nur
#'   bei \code{method = "bootstrap"}.
#'   Seit 1.6.4 hoechstens 10^8.
#' @param block Blocklaenge in Perioden: mit \code{studentize = TRUE} die feste Laenge \eqn{b} der Bloecke des
#'   zirkulaeren Block-Bootstraps (ganze Zahl), sonst die mittlere Blocklaenge des stationaeren Bootstraps
#'   (geometrisch verteilte Blocklaengen, Bloecke laufen zyklisch ueber das
#'   Ende); \code{NULL} (Standard) = \code{max(2, round(T^(1/3)))} mit
#'   \eqn{T} = Anzahl Renditepaare. Nur bei \code{method = "bootstrap"}.
#'   Seit 1.6.4 eine Zahl >= 1. Mit \code{studentize = TRUE} seit 1.6.5 hoechstens
#'   \eqn{T/4}: die Block-Kovarianz \eqn{\hat\Psi^*} braucht mindestens 4 Bloecke
#'   (\eqn{l = \lfloor T/b \rfloor \ge 4}, sonst Fehler; bei weniger Bloecken ist sie
#'   singulaer und p-Wert und Intervall sind unbrauchbar). Die Guete des Tests sinkt schon
#'   vorher mit wachsender Blocklaenge; \eqn{T/4} ist nur die Mindestbedingung.
#' @param ppy Perioden je Jahr fuer die Annualisierung. \code{NULL}
#'   (Standard) = bei Vektoren 252 (\code{"day"}), 52 (\code{"week"}) bzw. 12
#'   (\code{"month"}); bei Ergebnissen und data.frames aus den gemeinsamen
#'   Daten geschaetzt: (Anzahl Perioden - 1) / (Zeitspanne in Tagen /
#'   365.25).
#'   Seit 1.6.4 eine Zahl > 0.
#' @param seed Startwert fuer den Bootstrap (Standard \code{NULL}). Mit Startwert (ganze Zahl, \eqn{|seed| < 2^{53}}) ist das Ergebnis reproduzierbar und der
#'   Zufallszustand von SimLev bleibt unveraendert; mit \code{NULL} wird genau einmal ein
#'   Startwert aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]), wiederholte
#'   Aufrufe liefern dann verschiedene Ergebnisse. \code{set.seed()} wirkt nicht.
#' @param studentize Logisch (seit 1.6.5, Standard \code{TRUE}): bei \code{method = "bootstrap"} der studentisierte
#'   zirkulaere Block-Bootstrap nach Ledoit & Wolf (2008); \code{FALSE} = der nicht studentisierte stationaere
#'   Block-Bootstrap bis 1.6.4 (bitgleich). Von \code{studentize = FALSE} wird abgeraten (siehe Wahl des Verfahrens).
#' @param kernel Kern der HAC-Kovarianz (seit 1.6.5): \code{"bartlett"} (Lag \eqn{\lfloor 4 (T/100)^{2/9} \rfloor})
#'   oder \code{"qs"} (Quadratic Spectral mit automatischer Bandbreite \eqn{S_T = 1.3221 (\hat\alpha(2) T)^{1/5}} nach
#'   Andrews 1991 aus AR(1)-Naeherungen je Moment). \code{NULL} (Standard) = \code{"bartlett"} bei \code{method =
#'   "hac"} (wie bis 1.6.4), \code{"qs"} beim studentisierten Bootstrap (Standardfehler der Ausgangsstichprobe wie bei
#'   Ledoit & Wolf 2008). Die automatische Bandbreite haengt seit 1.7.1 nicht von der Masseinheit der Renditen ab:
#'   jede Momentreihe geht mit dem Gewicht \eqn{1/s_a^4} ein (\eqn{s_a^2} Innovationsvarianz ihrer AR(1)-Naeherung),
#'   also \eqn{\hat\alpha(2) = \sum_a 4 \rho_a^2 / (1 - \rho_a)^8 / \sum_a (1 - \rho_a)^{-4}}. Bis 1.7.0 und im
#'   R-Paket PeerPerformance (\code{sharpeTesting}) ist das Gewicht 1; dort haengt das Ergebnis leicht von der Einheit
#'   ab (Anteil oder Prozent; z um bis etwa 0,07).
#' @param prewhiten Logisch (seit 1.6.5): Prewhitening mit einem VAR(1) nach Andrews & Monahan (1992). \code{NULL}
#'   (Standard) = \code{FALSE} bei \code{method = "hac"}, \code{TRUE} beim studentisierten Bootstrap. Ausser bei
#'   Bartlett ohne Prewhitening (Newey-West wie bisher) rechnet SimLev den Schaetzer von Ledoit & Wolf (2008,
#'   Abschnitt 3.1) mit dem Faktor \eqn{T/(T-4)}. Seit 1.7.1 schaetzt SimLev das VAR(1) auf je Moment normierten
#'   Momenten und prueft die Singularitaet dort, also unabhaengig von der Masseinheit (bis 1.7.0 brach es schon bei
#'   Streuungen je Periode um 1e-6 ab).
#' @return Benannter numerischer Vektor: \code{sharpe_x}, \code{sharpe_y}
#'   (Sharpe Ratios p. a.), \code{difference} (\code{sharpe_x - sharpe_y},
#'   p. a.), \code{se} (Standardfehler der Differenz, p. a.), \code{z}
#'   (\code{difference / se}), \code{p_value} (zweiseitig, Anteil),
#'   \code{ci_low}, \code{ci_high} (95-%-Intervall der Differenz, p. a.) und
#'   \code{n} (Anzahl verwendeter Renditepaare).
#' @seealso [sharpe_min_track_record()], [sharpe_probabilistic()],
#'   [overfit_reality_check()] (viele Strategien gegen eine Benchmark),
#'   [result_analysis()]
#' @examples
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$a <- 100 * cumprod(1 + rnorm(n, 4e-4, 0.01))
#' d$b <- 100 * cumprod(1 + rnorm(n, 2e-4, 0.01))
#' # Kursreihen als data.frame(date, Wert): Wochenrenditen, ppy geschaetzt
#' sharpe_test(d[, c("date", "a")], d[, c("date", "b")])
#' sharpe_test(d[, c("date", "a")], d[, c("date", "b")], method = "bootstrap",
#'             B = 500, seed = 1)
#' # Ergebnisse von simulation()
#' r1 <- simulation(d, create_strategy(a = asset_config("etf", "bnh")))
#' r2 <- simulation(d, create_strategy(b = asset_config("etf", "bnh")))
#' sharpe_test(r1, r2, frequency = "month")
#' # Renditevektoren (Kalendertage, daher ppy = 365)
#' sharpe_test(diff(d$a) / d$a[-n], diff(d$b) / d$b[-n], ppy = 365)
#' @references Ledoit, O. & Wolf, M. (2008), Robust performance hypothesis
#'   testing with the Sharpe ratio, Journal of Empirical Finance 15(5),
#'   850-859.
#'
#'   Andrews, D. W. K. (1991), Heteroskedasticity and autocorrelation consistent covariance matrix estimation,
#'   Econometrica 59(3), 817-858.
#'
#'   Andrews, D. W. K. & Monahan, J. C. (1992), An improved heteroskedasticity and autocorrelation consistent
#'   covariance matrix estimator, Econometrica 60(4), 953-966.
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Eine Reihe mit Standardabweichung hoechstens 1e-10 je Periode gilt wie bei den uebrigen Sharpe-Funktionen als
#'   ohne Schwankung; die Sharpe Ratio ist dann nicht definiert (Abbruch; bis 1.6.6 nur bei Varianz genau 0).
#' @section Wahl des Verfahrens und entartete Faelle (seit 1.7.0, Zahlen seit 1.7.1):
#'   Gemessen in einer Studie mit simulierten Renditen (echte Maerkte nicht geprueft; 120 bis 1250 Perioden, Sharpe
#'   Ratio 0,1 je Periode, je Zelle 10 000 Laeufe, nominal 5 Prozent): Der Standard \code{method = "hac"}
#'   (Delta-Methode mit Newey-West) lehnte die Nullhypothese gleicher Sharpe Ratios bei unabhaengigen Renditen
#'   (normal, t-verteilt, schief) in 5,0 bis 7,3 Prozent der Laeufe ab (bei 120 Perioden 6,0 bis 7,3, ab 250 Perioden
#'   hoechstens 5,9 Prozent), bei Autokorrelation (AR(1) 0,2) und Volatilitaetsclustern (GARCH) in 5,8 bis 8,1 Prozent
#'   (GARCH mit t-Schocks 7,3 bis 7,5 Prozent bei jeder Laenge). Nicht verlaesslich ist er bei Volatilitaetsclustern
#'   zusammen mit hoeherer Sharpe Ratio: mit GARCH-Renditen (alpha + beta = 0,975) und einer Sharpe Ratio ab etwa 0,2
#'   je Periode (bei Wochenrenditen etwa 1,4 p. a., bei Tagesrenditen etwa 3,2 p. a.) deckte das 95-Prozent-Intervall
#'   den wahren Unterschied nur in 80 bis 89 Prozent der Faelle; bei 0,3 je Periode lehnte er in 15 bis 17 Prozent der
#'   Laeufe ab. Mehr Daten helfen dort nicht (1250 Perioden waren schlechter als 250). Bei 0,1 je Periode und kleinem
#'   Unterschied lag die Ueberdeckung bei 91 bis 93 Prozent. Der studentisierte Bootstrap (\code{method =
#'   "bootstrap"}, Ledoit & Wolf 2008) lag bei GARCH mit t-Schocks bei 4,3 bis 6,2 Prozent (0,1 je Periode) bzw. 10
#'   bis 14 Prozent (0,3 je Periode); bei 120 Perioden lehnte er mit der Standard-Blocklaenge eher zu selten ab (3,4
#'   bis 4,3 Prozent). Er ist deutlich langsamer (mit B = 999 in der Studie 60- bis 140-mal) und nur mit \code{seed}
#'   wiederholbar; bei Volatilitaetsclustern ist er dem Standard vorzuziehen. Die Delta-Methode mit \code{kernel =
#'   "qs"} und \code{prewhiten = TRUE} lag bei 4,9 bis 6,2 (unabhaengig) bzw. 5,0 bis 7,2 Prozent (abhaengig). Der
#'   nicht studentisierte Bootstrap (\code{studentize = FALSE}) deckte in keiner Zelle besser ab als der Standard
#'   (Ueberdeckung 90,3 bis 94,4 Prozent, Fehlalarm 5,2 bis 9,0 Prozent; gemessen bis 500 Perioden); von ihm wird
#'   abgeraten. Identische Reihen und proportionale Reihen (\code{y = c * x} mit \code{c > 0}, bis auf die Rundung;
#'   relativ hoechstens 1e-12 je Wert) haben dieselbe Sharpe Ratio; der Test ist dann entartet und liefert Differenz
#'   0, \code{se = 0}, \code{z = 0} und \code{p_value = 1} (proportionale Reihen mit Hinweis; bis 1.6.6 NaN, in Python
#'   ein Abbruch).
#' @export
sharpe_test <- function(x, y, frequency = c("week", "day", "month"), method = c("hac", "bootstrap"),
                        B = 2000L, block = NULL, ppy = NULL, seed = NULL, studentize = TRUE, kernel = NULL,
                        prewhiten = NULL) {
  .e5_choice(frequency, c("week", "day", "month"), "sharpe_test", "frequency")   # seit 1.6.4 Pruefung vor match.arg (Meldung auswahl)
  .e5_choice(method, c("hac", "bootstrap"), "sharpe_test", "method")
  frequency <- match.arg(frequency); method <- match.arg(method)
  # seit 1.6.4: B, block, ppy und seed vor der Rechnung
  chk_int1(B, "sharpe_test", "B")
  chk_max(B, SL_MAX_N, "sharpe_test", "B")   # seit 1.6.4 (wie n)
  chk_num1(block, "sharpe_test", "block", lo = 1, null_ok = TRUE)
  chk_num1(ppy, "sharpe_test", "ppy", lo = 0, lo_open = TRUE, null_ok = TRUE)
  if (!is.null(seed)) .sl_check_seed(seed, "sharpe_test")
  # seit 1.6.5: studentisierter zirkulaerer Block-Bootstrap (Standard), Kern und Prewhitening
  chk_bool1(studentize, "sharpe_test", "studentize")
  if (!is.null(kernel)) .e5_choice(kernel, c("bartlett", "qs"), "sharpe_test", "kernel")
  if (!is.null(prewhiten)) chk_bool1(prewhiten, "sharpe_test", "prewhiten")
  stud <- method == "bootstrap" && studentize
  kernel <- kernel %||% (if (stud) "qs" else "bartlett"); prewhiten <- prewhiten %||% stud
  if (stud && !is.null(block) && block != trunc(block)) chk_stop("b2b.st_block_ganz", "sharpe_test")
  a <- .ret_from(x, frequency); b <- .ret_from(y, frequency)
  if (is.null(a$date) != is.null(b$date))
    stop(chk_msg("b2b.m_sharpe_test"))
  if (!is.null(a$date)) {                                         # dann auch b$date (Pruefung oben)
    # seit 1.6.5: erst die gemeinsamen Perioden-Enddaten, dann die Renditen zwischen
    # ihnen (bis 1.6.4 Renditen je Reihe, nach einer Luecke in nur einer Reihe Mehr- neben Einperiodenrendite)
    la <- as.numeric(a$ldate); lb <- as.numeric(b$ldate)
    cl <- intersect(la, lb)
    nskip <- length(setdiff(la, cl)) + length(setdiff(lb, cl))
    if (nskip > 0L) message(chk_msg("b2.st_luecke", "sharpe_test", nskip))
    va <- a$lvl[match(cl, la)]; vb <- b$lvl[match(cl, lb)]; m <- length(cl)
    ra <- .Call(C_ueb_ratio_m1, as.double(va), max(m - 1L, 0L))                             # seit 1.7.0 im Kern
    rb <- .Call(C_ueb_ratio_m1, as.double(vb), max(m - 1L, 0L))
    common <- cl[-1]
    # seit 1.7.0: ppy aus den gemeinsamen Enddaten im Kern (sl_kal_ppy, Regel 0 = (Zahl - 1) / Spanne in Jahren); ohne
    # gemeinsame Enddaten die Rohwarnungen von range() wie bis 1.6.6
    if (is.null(ppy) && !length(common)) invisible(range(common))
    day <- common
  } else {
    if (length(a$r) != length(b$r)) stop(chk_msg("m.sharpe_test", length(a$r), length(b$r)))
    ra <- a$r; rb <- b$r; ppy <- ppy %||% switch(frequency, day = 252, week = 52, month = 12); day <- numeric(0)
  }
  ok <- is.finite(ra) & is.finite(rb); ra <- as.double(ra[ok]); rb <- as.double(rb[ok]); Tn <- length(ra)
  if (Tn < 10) stop(chk_msg("m.sharpe_test_2", Tn))
  # seit 1.7.0 im Kern (sharpe_delta, sharpe_boot in core/slk_por_research.h; bis 1.6.6 hier mit einem Kernaufruf je
  # Wiederholung): Schwankung von x und y, Sharpe Ratios, identische Reihen, Delta-Methode mit HAC-Kovarianz (Newey-West
  # bzw. Ledoit & Wolf 2008), Standard-block, Bootstrap (studentisiert: zirkulaerer Block-Bootstrap nach Ledoit & Wolf
  # 2008, Abschnitt 3.2.2, p = (#{d* >= d} + 1) / (B + 1); sonst stationaer), Skalierung mit sqrt(ppy). Codes in der
  # Reihenfolge der Pruefungen, Texte hier. Seit 1.7.0 gilt eine Reihe mit Standardabweichung <= 1e-10 je Periode als
  # ohne Schwankung (regel 1, dieselbe Schwelle wie die uebrigen Sharpe-Funktionen; bis 1.6.6 nur Varianz genau 0).
  # Seit 1.7.0 gelten proportionale Reihen (y = c x, c > 0) wie identische (p = 1, Hinweis; bis 1.6.6 NaN).
  o <- .Call(C_sharpe_delta, ra, rb, as.double(day), as.double(c(ppy %||% NA, method == "bootstrap", stud,
                                                                 if (kernel == "qs") 2 else 1, prewhiten, block %||% NA, 1, 1)))
  if (o$code == 1L || o$code == 2L) stop(chk_msg("b2b.m_sharpe_test_2", c("x", "y")[o$code]))
  if (o$code == 3L) chk_stop("b2b.st_prewhiten", "sharpe_test")
  if (o$code == 4L) chk_stop("b2b.st_bandbreite", "sharpe_test")
  if (bitwAnd(o$flags, 2L)) warning(simpleWarning("NaNs produced", quote(sqrt(drop(t(grad) %m% Psi %m% grad)/Tn))))
  if (o$code == 5L) chk_stop("b2.st_block", "sharpe_test", Tn)
  if (o$code == 6L) chk_stop("pf2.st_bloecke", "sharpe_test", Tn %/% 4L, Tn)
  nm <- c("sharpe_x", "sharpe_y", "difference", "se", "z", "p_value", "ci_low", "ci_high", "n")
  if (bitwAnd(o$flags, 4L)) message(chk_msg("k.sharpe_prop"))
  if (o$fertig) return(stats::setNames(o$out, nm))
  S <- .sl_main_stream(seed, "sharpe_test")                                  # Hauptstrom
  bo <- .sl_draw(C_sharpe_boot, S, ra, rb, as.double(c(stud, o$block, B, 1, o$aux)))
  if (bo$n_bad > 0) chk_stop("b2.st_var0", "sharpe_test", as.integer(bo$n_bad), B)
  stats::setNames(bo$out, nm)
}

#' White Reality Check und Hansen-SPA-Test
#'
#' Prueft, ob die beste von K Strategien (z. B. alle Punkte einer
#' Parametersuche) eine Benchmark mehr als zufaellig schlaegt, unter
#' Beruecksichtigung, dass die beste aus vielen gewaehlt wurde. Der
#' SPA-Test (Hansen 2005) ist weniger empfindlich gegen schlechte, irrelevante
#' Strategien als der Reality Check (White 2000). Beide mit stationaerem
#' Block-Bootstrap der Ueberrenditen \eqn{d_{t,k} = r_{t,k} - b_t}.
#'
#' Die SPA-Statistik der Daten ist mit \eqn{\hat\omega_k} studentisiert, der
#' Streuung von \eqn{\sqrt{T}\bar d_k}, geschaetzt mit dem Kernschaetzer, der
#' zum stationaeren Bootstrap passt (seit 1.6.6; Autokovarianz zum Lag \eqn{i}
#' mit Gewicht \eqn{(1 - i/T)\rho^i + (i/T)\rho^{T-i}}, \eqn{\rho = 1 -
#' 1/block}; Politis & Romano 1994; Kernschaetzer wie in Python arch). Seit
#' 1.7.1 ist auch jede Bootstrap-Wiederholung mit ihrer eigenen Streuung
#' \eqn{\hat\omega^*_k} studentisiert (derselbe Kernschaetzer auf der gezogenen
#' Reihe; ein Kandidat ohne Schwankung in der gezogenen Reihe zaehlt in dieser
#' Wiederholung nicht). Das weicht bewusst von Hansen (2005) ab, der
#' \eqn{\hat\omega_k} der Daten fuer alle Wiederholungen nimmt: Mit Bloecken
#' laenger als eine Periode ist \eqn{\hat\omega_k} verrauscht und im Mittel zu
#' klein, und die SPA lehnte ohne echten Vorteil zu oft ab (die Simulation der
#' Quelle nutzt Blocklaenge 1). Gemessen nur mit simulierten Daten (echte
#' Maerkte sind nicht geprueft; Renditen ohne Vorteil, \code{B = 499},
#' Standardblock, Anteil \code{p_spa < 0.05}, dieselben Datensaetze vor und nach
#' 1.7.1): normalverteilt mit 50 Strategien und 250 Perioden 5,2 % (bis 1.7.0
#' 10,5 %), mit 120 Perioden 5,8 % (14,7 %), mit 10 Strategien und 250
#' Perioden 5,8 % (7,9 %; je 4000 Datensaetze), mit 25 zusaetzlichen deutlich
#' schlechteren Strategien 4,3 % (8,6 %), GARCH(1,1) mit t-Schocks 4,8 % (8,9
#' %; je 2000), 200 Strategien 6,5 % (600 Datensaetze). Preis: etwas weniger
#' Trennschaerfe - einen Vorteil, den ein Test mit bekannter Verteilung ohne
#' Vorteil in 80 % der Faelle findet, fand die SPA in 74,6 % statt 81,2 %
#' (normal) bzw. 76,4 % statt 82,2 % (GARCH-t) der Datensaetze (50 Strategien,
#' 250 Perioden, je 500) - und gut die doppelte Rechenzeit (50 Strategien, 250
#' Perioden, \code{B = 499}: 0,07 statt 0,03 s). Der Reality Check (\code{p_rc})
#' ist unveraendert. Bis 1.6.5 kam \eqn{\hat\omega_k} aus der Standardabweichung
#' derselben B Bootstrap-Mittel, aus denen auch der p-Wert gezaehlt wird; die
#' SPA-p-Werte schwankten dadurch mit \code{seed} etwa doppelt so stark wie bei
#' arch und aenderten sich mit 1.6.6 (der Reality Check nicht).
#'
#' Trennschaerfe des Reality Checks bei unruhigen Daten: Er ist nicht
#' studentisiert, Strategien mit zufaellig grosser Schwankung bestimmen sein
#' Maximum. Unter GARCH(1,1) mit t-Schocks (50 Strategien, nur simulierte Daten)
#' fand er einen Vorteil, den ein Test mit bekannter Verteilung ohne Vorteil in
#' rund 80 % der Faelle findet, nur in 53, 58 bzw. 63 % der Datensaetze (120,
#' 250, 500 Perioden; die SPA seit 1.7.1 in 76 % bei 250 Perioden). Bei
#' unruhigen Daten ist \code{p_spa} vorzuziehen.
#'
#' Eingabe ist eine Parametersuche oder eine Renditematrix mit einer Spalte
#' je Strategie. Mehrere fertige Simulationen (Liste von \code{SimLevResult})
#' werden vorher zu einer Matrix zusammengefasst, z. B. mit
#' \code{sapply(liste, function(r) { v <- result_index(r)$value; v[-1] / v[-length(v)] - 1 })}
#' (gleicher Kalender aller Laeufe vorausgesetzt; Datum dazu
#' \code{result_index(liste[[1]])$date[-1]}), siehe Beispiel.
#'
#' @param x Renditequelle:
#'   \itemize{
#'     \item \code{SimLevParamSearch} aus [param_search()] mit gespeicherten
#'       Renditen (\code{keep_returns = "day"}); verwendet werden
#'       \code{x$returns} (taegliche Renditen je Punkt, Spalten \code{p<id>})
#'       und \code{x$dates};
#'     \item numerische Matrix oder data.frame nur aus numerischen Spalten
#'       (ohne Datumsspalte): Zeilen = Perioden, Spalten = Strategien,
#'       einfache Renditen als Anteil (0.01 = 1 %); ohne Spaltennamen
#'       heissen die Spalten \code{p1}, \code{p2}, ...
#'   }
#'   Spalten ohne endlichen Wert werden verworfen, danach alle Zeilen mit
#'   einem fehlenden Wert. Bei \code{print()}: Objekt der Klasse
#'   \code{SimLevRealityCheck}.
#' @param benchmark Vergleich: \code{NULL} (Standard) = Rendite 0; eine
#'   einzelne Zahl oder Zeichenkette = Spaltennummer bzw. -name in \code{x}
#'   (nach dem Verwerfen leerer Spalten), diese Spalte wird aus den
#'   Kandidaten entfernt; ein numerischer Vektor (Laenge > 1) =
#'   Benchmark-Renditen als Anteil mit genau einem Wert je Periode nach
#'   Aggregation und Entfernen unvollstaendiger Zeilen.
#'   Seit 1.6.4 eine Spaltennummer als ganze Zahl, kein Faktor.
#' @param B Anzahl Bootstrap-Wiederholungen (ganze Zahl, Standard 999).
#'   Seit 1.6.4 hoechstens 10^8.
#' @param block Mittlere Blocklaenge des stationaeren Bootstraps in Perioden
#'   (geometrisch verteilte Blocklaengen, zyklisch); \code{NULL} (Standard) =
#'   \code{max(2, round(T^(1/3)))} mit \eqn{T} = Anzahl Perioden.
#'   Seit 1.6.4 eine Zahl >= 1.
#' @param frequency Periodenlaenge: \code{"week"} (Standard), \code{"day"}
#'   oder \code{"month"}. Mit Datum (bei \code{SimLevParamSearch} immer, bei
#'   Matrizen ueber \code{dates}) werden die Renditen geometrisch zu
#'   ISO-Wochen bzw. Kalendermonaten verkettet; ohne Datum wird nicht
#'   aggregiert, die Zeilen gelten dann als Perioden.
#' @param dates Datum je Zeile von \code{x} (Date oder umwandelbar), nur bei
#'   Matrix-Eingabe fuer die Aggregation; \code{NULL} (Standard) = keine
#'   Aggregation. Bei \code{SimLevParamSearch} wird \code{x$dates} verwendet.
#' @param seed Startwert (Standard \code{NULL}). Mit Startwert (ganze Zahl, \eqn{|seed| < 2^{53}}) ist das Ergebnis reproduzierbar und der
#'   Zufallszustand von SimLev bleibt unveraendert; mit \code{NULL} wird genau einmal ein
#'   Startwert aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]), wiederholte
#'   Aufrufe liefern dann verschiedene Ergebnisse. \code{set.seed()} wirkt nicht.
#' @return Objekt der Klasse \code{SimLevRealityCheck}, eine Liste mit
#'   \code{p_rc} (p-Wert Reality Check), \code{p_spa} (p-Wert SPA,
#'   konsistente Variante), \code{p_spa_lower}, \code{p_spa_upper} (untere
#'   und obere SPA-Variante), \code{best} (Name der Spalte mit der hoechsten
#'   mittleren Ueberrendite), \code{mean_excess} (benannter Vektor:
#'   mittlere Ueberrendite je Periode gegenueber \code{benchmark}, Anteil,
#'   nicht annualisiert), \code{n} (Anzahl Perioden), \code{k} (Anzahl
#'   Kandidaten) und \code{B}. Kleiner p-Wert = die beste Strategie schlaegt
#'   die Benchmark auch nach Beruecksichtigung der Auswahl.
#' @seealso [param_search()], [overfit_pbo()], [sharpe_deflated()],
#'   [sharpe_test()] (Vergleich zweier Strategien)
#' @examples
#' set.seed(4)
#' R <- matrix(rnorm(800 * 10, 0, 0.01), 800)  # 10 Strategien, Tagesrenditen
#' R[, 2] <- R[, 2] + 0.003                     # eine mit echter Ueberrendite
#' overfit_reality_check(R, B = 200, frequency = "day", seed = 1)
#'
#' # Fertige Simulationen: Liste von SimLevResult -> Renditematrix
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' for (k in c("a", "b", "c")) d[[k]] <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' res <- list(a = simulation(d, create_strategy(a = asset_config("etf", "bnh"))),
#'             b = simulation(d, create_strategy(b = asset_config("etf", "bnh"))),
#'             c = simulation(d, create_strategy(c = asset_config("etf", "bnh"))))
#' Rr <- sapply(res, function(r) { v <- result_index(r)$value; v[-1] / v[-length(v)] - 1 })
#' overfit_reality_check(Rr, benchmark = "c", dates = result_index(res$a)$date[-1],
#'               B = 200, seed = 1)
#' @references White, H. (2000), A reality check for data snooping,
#'   Econometrica 68(5); Hansen, P. R. (2005), A test for superior
#'   predictive ability, Journal of Business & Economic Statistics 23(4).
#' @export
overfit_reality_check <- function(x, benchmark = NULL, B = 999L, block = NULL, frequency = c("week", "day", "month"),
                          dates = NULL, seed = NULL) {
  .e5_choice(frequency, c("week", "day", "month"), "overfit_reality_check", "frequency")   # seit 1.6.4 Pruefung vor match.arg (Meldung auswahl)
  frequency <- match.arg(frequency)
  # seit 1.6.4: benchmark nur Zahl(en) oder Name (vorher Faktor als Codes), Spaltennummer ganz; B, block, seed vorab
  chk_nofactor(benchmark, "overfit_reality_check", "benchmark")
  if (!is.null(benchmark) && (!length(benchmark) || !is.null(dim(benchmark)) ||
                              !(is.numeric(benchmark) || (is.character(benchmark) && length(benchmark) == 1L))))
    chk_stop("e2.benchmark", "overfit_reality_check")
  chk_int1(B, "overfit_reality_check", "B")
  chk_max(B, SL_MAX_N, "overfit_reality_check", "B")   # seit 1.6.4 (wie n)
  chk_num1(block, "overfit_reality_check", "block", lo = 1, null_ok = TRUE)
  if (!is.null(seed)) .sl_check_seed(seed, "overfit_reality_check")
  fn <- "overfit_reality_check"
  rr <- .of_returns(x, frequency, dates); R <- rr$R
  if (is.null(benchmark)) b <- rep(0, nrow(R))
  else if (length(benchmark) == 1L) {
    # seit 1.6.5: eine Nummer zaehlt die Spalten der Eingabe (bei einer Suche die id),
    # nicht die nach dem Verwerfen leerer Spalten verbliebenen; eine leere Spalte ist ein Fehler
    if (is.character(benchmark)) j <- match(benchmark, colnames(R))
    else {
      j0 <- if (is.finite(benchmark) && benchmark == trunc(benchmark)) benchmark else NA
      j <- if (is.na(j0)) NA_integer_ else match(j0, rr$cols)
      if (is.na(j) && !is.na(j0) && j0 >= 1 && j0 <= max(rr$cols)) chk_stop("b2.bench_leer", fn)
    }
    if (is.na(j)) chk_stop("b2.bench_spalte", fn)
    b <- R[, j]; R <- R[, -j, drop = FALSE]
  } else b <- as.numeric(benchmark)
  if (length(b) != nrow(R)) chk_stop("rs.benchmark_laenge", "overfit_reality_check")
  # seit 1.6.5: Vergleichsreihe mit Inf ist ein Fehler; Perioden mit NA/NaN in der
  # Vergleichsreihe entfallen fuer alle Strategien (bis 1.6.4: R NA, Python p-Werte 0, Julia Rohfehler)
  if (any(is.infinite(b))) chk_stop("b2.bench_inf", fn)
  if (anyNA(b)) { ok <- !is.na(b); R <- R[ok, , drop = FALSE]; b <- b[ok] }
  # seit 1.6.5: mindestens drei Perioden (bei zwei ist die SPA-Schwelle log(log(2)) < 0 nicht definiert)
  if (nrow(R) < 3L) chk_stop("b2.rc_perioden", fn)
  Tn <- nrow(R); K <- ncol(R)
  S <- .sl_main_stream(seed, "overfit_reality_check")                                    # Hauptstrom
  if (!K) {                       # kein Kandidat: Rohmeldungen von R wie bis 1.6.6 (max ohne Werte, pmax ohne Argumente)
    fbar <- numeric(0); V <- max(sqrt(Tn) * fbar); do.call(pmax, list())
  }
  # seit 1.7.0 im Kern (reality_check in core/slk_por_research.h; bis 1.6.6 hier mit einem Kernaufruf je Wiederholung):
  # D = R - b, fbar = colMeans(D), Standard-block max(2, round(T^(1/3))), je Wiederholung colMeans(D[idx, ]) einer
  # stationaeren Bootstrap-Stichprobe; Streuung fest aus den Daten mit dem Kernschaetzer zum stationaeren Bootstrap (wie
  # Python arch), Reality Check (White 2000) und SPA (Hansen 2005) mit Schwelle -sqrt(om^2 / T * 2 log(log(T)))
  storage.mode(R) <- "double"
  o <- .sl_draw(C_reality_check, S, R, as.double(b), c(if (is.null(block)) NA_real_ else as.double(block), B))
  fbar <- o$fbar; names(fbar) <- colnames(R)
  j <- if (o$best > 0L) o$best else integer(0)
  structure(list(p_rc = o$p[1], p_spa = o$p[2], p_spa_lower = o$p[3], p_spa_upper = o$p[4],
                 best = colnames(R)[j] %||% j, mean_excess = fbar, n = Tn, k = K, B = B),
            class = "SimLevRealityCheck")
}

#' @rdname overfit_reality_check
#' @param ... ungenutzt.
#' @export
print.SimLevRealityCheck <- function(x, ...) {
  # seit 1.6.5: "1 Strategie"
  cat(sprintf("Reality Check und SPA: %d %s, %d Perioden, B = %d\n", x$k, if (x$k == 1) "Strategie" else "Strategien", x$n, x$B))
  cat(sprintf("  Beste Strategie: %s (mittlere \u00dcberrendite %.4f je Periode)\n", x$best, max(x$mean_excess)))
  cat(sprintf("  p-Wert Reality Check (White):   %.3f\n  p-Wert SPA (Hansen, konsistent): %.3f  [untere %.3f, obere %.3f]\n",
              x$p_rc, x$p_spa, x$p_spa_lower, x$p_spa_upper))
  cat("  Lesart: kleiner p-Wert = die beste Strategie schl\u00e4gt die Benchmark auch nach Ber\u00fccksichtigung der Auswahl.\n")
  invisible(x)
}

#' Mindestlaenge einer Historie (Minimum Track Record Length)
#'
#' Wie viele Perioden braucht es, um mit Wahrscheinlichkeit \code{prob}
#' sagen zu koennen, dass die wahre Sharpe Ratio ueber \code{target} liegt?
#' \deqn{MinTRL = 1 + \left(1 - \gamma_3 \widehat{SR} + \frac{\gamma_4 - 1}{4}\widehat{SR}^2\right)
#'       \left(\frac{z_{prob}}{\widehat{SR} - SR^*}\right)^2}
#' Dabei sind \eqn{\widehat{SR}} und \eqn{SR^*} Sharpe Ratios je Periode
#' (Mittelwert / Standardabweichung, ohne Abzug eines risikolosen Zinses),
#' \eqn{\gamma_3} die Schiefe und \eqn{\gamma_4} die Woelbung (nicht
#' Exzess) der Renditen, geschaetzt als Mittel von \eqn{z^3} bzw. \eqn{z^4} mit
#' \eqn{z = (r - \bar r)/s} und der Standardabweichung \eqn{s} mit Teiler
#' \eqn{T - 1} (weder Populations- noch bereinigte Momente; der Unterschied zu
#' den Populationsmomenten ist gering). Eingabe ist ein Renditevektor oder eine fertige
#' Simulation bzw. Kursreihe.
#'
#' @param x Renditequelle: numerischer Vektor einfacher Periodenrenditen als
#'   Anteil (0.01 = 1 %; nicht endliche Werte werden entfernt),
#'   \code{SimLevResult} aus [simulation()] (bereinigter Wertindex aus
#'   [result_index()]) oder \code{data.frame} mit \code{date} und einer
#'   Wertspalte (\code{value}, sonst erste numerische Spalte; Niveaus). Die
#'   beiden letzten werden in Renditen der \code{frequency} umgerechnet.
#'   Seit 1.6.4 mindestens zwei endliche Renditen, die nicht alle gleich sind (sonst Fehler, in allen Sprachen wie
#'   bisher in R).
#' @param target Vergleichs-Sharpe-Ratio \eqn{SR^*} p. a. (Standard 0);
#'   intern durch \eqn{\sqrt{ppy}} geteilt.
#' @param prob Geforderte Sicherheit als Anteil (Standard 0.95 = 95 %).
#'   Seit 1.6.4 eine Zahl > 0 und < 1.
#' @param frequency Periodenlaenge \code{"week"} (Standard, ISO-Wochen),
#'   \code{"day"} oder \code{"month"}: bei \code{SimLevResult} und
#'   data.frame die Aggregation (Wert am Periodenende); bei Vektoren nur fuer
#'   den Standardwert von \code{ppy}.
#' @param ppy Perioden je Jahr. \code{NULL} (Standard) = bei Vektoren 252
#'   (\code{"day"}), 52 (\code{"week"}) bzw. 12 (\code{"month"}); sonst
#'   geschaetzt als (Anzahl Renditen - 1) / (Zeitspanne in Tagen / 365.25).
#'   Seit 1.6.4 eine Zahl > 0.
#' @return Benannter numerischer Vektor: \code{sharpe} (Sharpe Ratio p. a.),
#'   \code{periods} (vorhandene Perioden), \code{needed_periods} (MinTRL in
#'   Perioden; \code{Inf}, wenn die Sharpe Ratio nicht ueber \code{target}
#'   liegt), \code{needed_years} (\code{needed_periods / ppy}),
#'   \code{available_years} (\code{periods / ppy}) und \code{sufficient}
#'   (1 = \code{periods >= needed_periods}, sonst 0).
#' @seealso [sharpe_probabilistic()], [sharpe_test()], [sharpe_deflated()]
#' @examples
#' set.seed(1)
#' r <- rnorm(520, 0.002, 0.02)          # 10 Jahre Wochenrenditen
#' sharpe_min_track_record(r, target = 0, ppy = 52)
#' sharpe_min_track_record(r, target = 0.5, prob = 0.9, ppy = 52)
#' # Kursreihe als data.frame(date, value), Monatsrenditen
#' n <- 10 * 365
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n),
#'                 value = 100 * cumprod(1 + rnorm(n, 4e-4, 0.01)))
#' sharpe_min_track_record(d, frequency = "month")
#' @references Bailey, D. H. & Lopez de Prado, M. (2012), The Sharpe ratio
#'   efficient frontier, Journal of Risk 15(2).
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Eine Reihe mit Standardabweichung hoechstens 1e-10 je Periode gilt wie bei den uebrigen Sharpe-Funktionen als
#'   ohne Schwankung (Abbruch; bis 1.6.6 nur bei lauter gleichen Werten).
#' @section Bedeutung der Laenge (seit 1.7.1):
#'   \code{needed_periods} ist die Laenge, bei der die PSR zum Ziel \code{target} mit den eingesetzten Schaetzwerten gerade \code{prob}
#'   erreicht. Eine Historie dieser Laenge reicht deshalb nur mit etwa 50 Prozent Chance: in einer Studie mit
#'   simulierten Renditen (echte Maerkte nicht geprueft; Sharpe Ratio 0,06 bis 0,2 je Periode, \code{target} 0,
#'   \code{prob} 0,95) erreichte die Haelfte der Reihen \code{sufficient} bei 0,85 bis 1,03 dieser Laenge
#'   (unabhaengige Renditen), vier Fuenftel erst beim 1,9- bis 2,6-Fachen (bei Autokorrelation teils mehr). Bei
#'   GARCH-Renditen mit Sharpe Ratio 0,2 je Periode meldete die Funktion schon ab etwa 0,7 dieser Laenge in der
#'   Haelfte der Faelle \code{sufficient}, weil kurze Fenster die Sharpe Ratio ueberschaetzen. Aus einer Stichprobe
#'   geschaetzt schwankt die Laenge stark (250 Perioden bei wahrer Laenge 273: 5-Prozent-Punkt das 0,25-Fache,
#'   95-Prozent-Punkt unendlich).
#' @export
sharpe_min_track_record <- function(x, target = 0, prob = 0.95, frequency = c("week", "day", "month"), ppy = NULL) {
  .e5_choice(frequency, c("week", "day", "month"), "sharpe_min_track_record", "frequency")   # seit 1.6.4 Pruefung vor match.arg (Meldung auswahl)
  frequency <- match.arg(frequency)
  # seit 1.6.4: target endlich, prob in (0, 1), ppy > 0
  chk_num1(target, "sharpe_min_track_record", "target")
  chk_num1(prob, "sharpe_min_track_record", "prob", lo = 0, hi = 1, lo_open = TRUE, hi_open = TRUE)
  chk_num1(ppy, "sharpe_min_track_record", "ppy", lo = 0, lo_open = TRUE, null_ok = TRUE)
  a <- .ret_from(x, frequency); r <- a$r[is.finite(a$r)]
  # seit 1.6.4: entartete Renditen (weniger als zwei, alle gleich) sind ein Fehler in allen Sprachen
  # (bis 1.6.3 R "missing value where TRUE/FALSE needed" bzw. NaN, Python und Julia "nicht ausreichend")
  # (seit 1.7.0 prueft der Kern die Schwankung: Merker in o[1])
  if (length(r) < 2L) chk_stop("renditen_entartet", "sharpe_min_track_record")
  # (length(r) - 1) / Spanne der Daten in Jahren seit 1.7.0 im Kern (ueb_ppy_dates)
  ppy <- ppy %||% (if (!is.null(a$date)) .Call(C_ueb_ppy_dates, as.double(a$date), length(r), 1L)
                   else switch(frequency, day = 252, week = 52, month = 12))
  # seit 1.7.0 im Kern (ueb_sharpe_min_track): Momente, Mindestlaenge 1 + (1 - g3 sr + (g4 - 1)/4 sr^2) (z / (sr - sr0))^2
  o <- .Call(C_ueb_sharpe_min_track, as.numeric(r), target, prob, ppy, 1, 7L)   # seit 1.7.0 Schwelle 1e-10 (regel 1)
  if (o[1L] == 1) chk_stop("renditen_entartet", "sharpe_min_track_record")
  c(sharpe = o[2L], periods = o[3L], needed_periods = o[4L], needed_years = o[5L], available_years = o[6L],
    sufficient = o[7L])
}
