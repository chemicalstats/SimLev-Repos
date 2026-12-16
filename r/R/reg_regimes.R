# =============================================================================
#  reg_regimes.R  —  Regime-Erkennung mit einem Gauss'schen Hidden-Markov-Modell
# -----------------------------------------------------------------------------
#  regime_hmm()     schaetzt K Marktphasen (z. B. ruhig / turbulent) aus den
#                   Periodenrenditen einer oder mehrerer Reihen (Baum-Welch,
#                   mehrere Startwerte); liefert gefilterte (nur Vergangenheit)
#                   und geglaettete Wahrscheinlichkeiten sowie den Viterbi-Pfad
#  regime_states()  legt die Regime auf einen Tageskalender - standardmaessig
#                   die gefilterten Zustaende mit Verzoegerung (Parameter aus
#                   der ganzen Schaetzhistorie; fuer Signale, dependence_analysis(),
#                   regime_subset())
# =============================================================================


#' Korrelationsmatrix einer Kovarianzmatrix wie stats::cov2cor (seit 1.7.0 im Kern, reg_cov2cor ueber
#' sl_r_cov2cor wie Python und Julia; Attribute von V und die Warnung von cov2cor bei Diagonale <= 0 oder NA bleiben,
#' Ort der Warnung wie im Aufruf ueber lapply)
#' @keywords internal
#' @noRd
.reg_cov2cor <- function(V) {
  p <- nrow(V)
  o <- .Call(C_reg_cov2cor, as.double(V), p, p * p + 1L)
  if (o[p * p + 1L] == 1)
    warning(simpleWarning(.R_C2C_WARN(), quote(FUN(X[[i]], ...))))
  r <- V
  r[] <- o[seq_len(p * p)]
  r
}

#' Baum-Welch-EM des Gauss'schen HMM aus einem Startwert
#'
#' @param X Matrix Perioden x Spalten.
#' @param k Anzahl Zustaende.
#' @param init list(mu = Matrix k x Spalten, S = Liste k Kovarianzmatrizen,
#'   A = Uebergangsmatrix k x k); Startverteilung gleichverteilt.
#' @param max_iter,tol Hoechstzahl Iterationen und relative Abbruchschranke
#'   (Abbruch, wenn sich die Log-Likelihood um weniger als tol * (1 + |logL|)
#'   aendert).
#' @param ridge Matrix, die jeder Kovarianzmatrix im M-Schritt zugeschlagen wird.
#' @return list(mu, S, A, p0, ll, filtered, smoothed, lB, iter, abbruch); ll,
#'   filtered, smoothed und lB zu den gelieferten (zuletzt geschaetzten)
#'   Parametern.
#' @keywords internal
#' @noRd
.hmm_em <- function(X, k, init, max_iter, tol, ridge) {
  # E- und M-Schritte im Kern (core/slk_reg_research.h, hmm_em; bis 1.4.3 hier in R); ein Fehler dort (Matrix nicht
  # positiv definit, NA im Abbruchtest) verwirft wie bisher den Startwert (tryCatch in regime_hmm)
  ni <- length(seq_len(max_iter))                                   # max_iter = 0: nur der E-Schritt zum Startwert
  r <- .hmm_em_core(X, k, init$mu, unlist(init$S), init$A, ni, tol, ridge)
  if (is.null(r)) stop(chk_msg("m.hmm_em"))
  d <- ncol(X); dn <- if (!is.null(colnames(X))) list(colnames(X), colnames(X))   # wie .sl_crossprod
  S <- lapply(seq_len(k), function(j) { s <- matrix(r$S[(j - 1L) * d * d + seq_len(d * d)], d, d); dimnames(s) <- dn; s })
  list(mu = r$mu, S = S, A = r$A, p0 = r$p0, ll = r$ll, filtered = r$filtered, smoothed = r$smoothed, lB = r$lB, iter = r$iter,
       abbruch = r$abbruch)
}

#' HMM-Startwert aus einer Einteilung der Perioden in k Gruppen: Mittelwert
#' und Kovarianz (plus ridge) je Gruppe, Uebergangsmatrix 0.9 auf der
#' Diagonale, Rest gleich verteilt
#' @keywords internal
#' @noRd
.hmm_init_cl <- function(X, cl, k, ridge) .hmm_init_kern(X, cl, k, 0L, ridge)

# Startwert im Kern (core/slk_reg_research.h, hmm_init, reg_hmm_init; bis 1.6.6 hier): Mittelwert (leere
# Klasse NaN) und Kovarianz (unter zwei Zeilen NA) plus ridge je Klasse, Uebergangsmatrix; cl = NULL: Klassen aus
# der Rangeinteilung von .hmm_init_rank. NULL, wenn die Einteilung scheitert (keine Volatilitaet, k < 2)
.hmm_init_kern <- function(X, cl, k, win, ridge) {
  Tn <- nrow(X); d <- ncol(X); k <- as.integer(k)
  ridge <- rep_len(as.double(ridge), d * d)                                       # wie cov + ridge (Zahl oder Matrix)
  o <- .Call(C_reg_hmm_init, as.numeric(c(X, if (!is.null(cl)) as.double(cl), ridge)), Tn, d, k, win,
             if (is.null(cl)) 1 else 0, k * d + d * d * k + k * k + 1L)
  if (o[k * d + d * d * k + k * k + 1L] != 0) return(NULL)
  dn <- if (!is.null(colnames(X))) list(colnames(X), colnames(X))                  # wie .sl_cov
  list(mu = matrix(o[seq_len(k * d)], k, d),
       S = lapply(seq_len(k), function(j) matrix(o[k * d + (j - 1L) * d * d + seq_len(d * d)], d, d, dimnames = dn)),
       A = matrix(o[k * d + d * d * k + seq_len(k * k)], k, k))
}

#' Deterministischer HMM-Startwert: Rangeinteilung einer rollierenden
#' Volatilitaet sqrt(gleitender Mittelwert von rowSums(X^2) ueber win
#' Perioden; fehlende Anfangswerte = Median) in k gleich grosse Gruppen
#' (cut(rank(vol), k)), daraus .hmm_init_cl
#' @keywords internal
#' @noRd
.hmm_init_rank <- function(X, k, win, ridge) {
  # ohne endliche Volatilitaet ranken alle Perioden in ihrer Reihenfolge (rank mit na.last); Klassen cut(seq_len(T), k)
  # seit 1.7.0 im Kern (ind_cut_seq); scheitert cut (k < 2), kommt die Meldung von cut wie bisher
  r <- .hmm_init_kern(X, NULL, k, win, ridge)
  if (!is.null(r)) return(r)
  Tn <- nrow(X)
  cl <- .Call(C_ind_cut_seq, Tn, k, Tn + 1L)
  if (cl[Tn + 1L] != 0) cut(rank(rep(NA_real_, nrow(X))), k, labels = FALSE)
  .hmm_init_cl(X, cl[seq_len(Tn)], k, ridge)
}

#' Hidden-Markov-Modell fuer Marktregime
#'
#' Gauss'sches HMM mit \code{k} Zustaenden (eigener Mittelwert und eigene
#' Kovarianzmatrix je Zustand) auf den Periodenrenditen der Spalten,
#' geschaetzt mit dem Baum-Welch-Algorithmus aus mehreren Startwerten. Die
#' Zustaende werden nach Volatilitaet sortiert (Zustand 1 = ruhigster); bei
#' mehreren Spalten nach der Wurzel der mittleren Varianz ueber die Spalten,
#' bei Gleichstand in der Reihenfolge der Schaetzung.
#' Fuer Handelsregeln und bedingte Analysen sind die \strong{gefilterten}
#' Wahrscheinlichkeiten massgeblich - sie nutzen bei gegebenen Parametern nur
#' Daten bis zum jeweiligen Zeitpunkt (die Parameter selbst sind auf der ganzen
#' Historie geschaetzt); geglaettete Wahrscheinlichkeiten und der Viterbi-Pfad
#' verwenden die ganze Historie und dienen nur der Beschreibung.
#'
#' Eingabe ist ein data.frame mit Kursniveaus; geschaetzt wird auf den
#' Log-Renditen von Periodenende zu Periodenende. Die Zustaende werden
#' danach mit [regime_states()] auf einen Tageskalender gelegt, z. B. als
#' Signal oder als Bedingung fuer [regime_subset()] und
#' [dependence_analysis()].
#'
#' @param data data.frame mit Spalte \code{date} (Date oder umwandelbar) und
#'   den Kursspalten (Niveaus, keine Renditen); fehlende Kurse werden
#'   fortgeschrieben. Das Argument \code{data} von \code{plot()} wird nicht
#'   verwendet.
#' @param columns Zeichenvektor der Kursspalten (eine oder mehrere; bei
#'   mehreren ein multivariates Modell mit Kovarianzmatrix je Zustand).
#' @param k Anzahl Zustaende (ganze Zahl >= 2, Standard 2); es werden
#'   mindestens \code{k * max(50, 5 * d)} Perioden benoetigt (d = Zahl der Spalten; seit 1.7.0, bis 1.6.6
#'   \code{50 * k}), sonst Abbruch. Kommen weniger als 10 Datenwerte (Perioden mal Spalten) auf einen
#'   Parameter, erscheint eine Warnung. Spalten ohne Schwankung
#'   (z. B. konstante Kurse) sind ein Fehler.
#'   Seit 1.6.4 hoechstens 10^8.
#' @param frequency Periodenlaenge der Renditen: \code{"week"} (Standard,
#'   ISO-Wochen), \code{"day"} oder \code{"month"}. Bei \code{"day"} entfallen
#'   Tage, an denen alle Renditen 0 sind (z. B. fortgeschriebene
#'   Wochenenden).
#'   Seit 1.6.6: bei \code{"day"} nur gemeinsame Handelstage aller Anlagen (Attribut \code{filled} aus \code{series_align}, ohne \code{filled} die Regel der Indikatoren; fehlende Kurse zaehlen nicht); die Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie \code{calendar = "intersect"}). Bis 1.6.5 jede Zeile mit Nullrenditen an den Feiertagen einzelner Anlagen.
#' @param n_start Anzahl Startwerte (ganze Zahl, Standard 5): der erste aus
#'   Quantilen einer rollierenden Volatilitaet (ist sie nirgends bestimmbar, aus \code{k} gleich langen
#'   aufeinanderfolgenden Zeitabschnitten), die uebrigen zufaellig; es
#'   zaehlt das Ergebnis mit der hoechsten Log-Likelihood.
#'   Seit 1.6.4 hoechstens 10^8.
#' @param max_iter,tol Hoechstzahl Baum-Welch-Iterationen je Start (Standard
#'   5000, bis 1.7.0 300) und relative Abbruchschranke: Abbruch, wenn sich die
#'   Log-Likelihood um weniger als \code{tol * (1 + |logL|)} aendert (Standard
#'   1e-7). Seit 1.6.4 max_iter eine ganze Zahl von 0 bis 10^8, tol eine Zahl >= 0.
#' @param seed Startwert (Standard 1) fuer die zufaelligen Startzuordnungen (nur bei
#'   \code{n_start > 1}). Mit Startwert (ganze Zahl, \eqn{|seed| < 2^{53}}) ist das Ergebnis reproduzierbar und der
#'   Zufallszustand von SimLev bleibt unveraendert; mit \code{NULL} wird genau einmal ein
#'   Startwert aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]), wiederholte
#'   Aufrufe liefern dann verschiedene Ergebnisse. \code{set.seed()} wirkt nicht.
#' @return Objekt der Klasse \code{SimLevHMM}, eine Liste mit
#'   \describe{
#'     \item{\code{transition}}{Uebergangsmatrix k x k (Zeile = von, Spalte =
#'       nach; Namen \code{Z1}, ..., \code{Zk}).}
#'     \item{\code{means}}{Matrix Zustand x Spalte: mittlere Log-Rendite,
#'       annualisiert (mal \code{ppy}), in Prozent p. a.}
#'     \item{\code{volatility}}{Matrix Zustand x Spalte: Volatilitaet,
#'       annualisiert (mal \eqn{\sqrt{ppy}}), in Prozent p. a.}
#'     \item{\code{correlation}}{Liste der Korrelationsmatrizen je Zustand.}
#'     \item{\code{filtered}, \code{smoothed}}{Matrizen Perioden x Zustand
#'       der gefilterten bzw. geglaetteten Wahrscheinlichkeiten (Anteil).}
#'     \item{\code{viterbi}}{wahrscheinlichster Zustandspfad (ganze Zahlen 1
#'       bis k).}
#'     \item{\code{dates}}{Perioden-Enddaten (eine je Zeile von
#'       \code{filtered}).}
#'     \item{\code{columns}, \code{k}, \code{frequency}}{Einstellungen.}
#'     \item{\code{loglik}, \code{bic}}{Log-Likelihood und BIC zu den
#'       gelieferten Parametern (nach dem letzten M-Schritt neu berechnet,
#'       ebenso \code{filtered} und \code{smoothed}).}
#'     \item{\code{loglik_1}, \code{bic_1}}{Log-Likelihood und BIC des Modells mit einem Zustand (seit 1.7.0):
#'       eine Normalverteilung mit Mittelwert und Kovarianz der Daten (plus Ridge-Zuschlag), \eqn{d + d(d + 1)/2}
#'       Parameter. Ist \code{bic_1} kleiner als \code{bic}, erscheint ein Hinweis: nach BIC zeigen die Daten dann
#'       keine Regime, die Zustaende koennen Scheinphasen sein.}
#'     \item{\code{iterations}, \code{converged}, \code{n_failed}}{Baum-Welch-Schritte des gewaehlten Starts, ob die
#'       Abbruchschranke erreicht wurde (seit 1.7.0 auch, wenn sie genau im letzten erlaubten Schritt erfuellt war;
#'       sonst Warnung) und Zahl der verworfenen Startwerte. Mit dem Standard max_iter = 5000 (seit 1.7.1) erreichten
#'       in einer Simulationsstudie (nur simulierte Daten, 250 bis 2 500 Perioden, Reihen mit und ohne Regime) alle
#'       Schaetzungen die Schranke, mit 300 bei Reihen ohne Regime nur rund 60 bis 85 %.}
#'     \item{\code{initial}}{Startverteilung der Zustaende (Anteile).}
#'     \item{\code{duration}}{erwartete Dauer je Zustand in Perioden,
#'       \eqn{1 / (1 - p_{jj})}.}
#'     \item{\code{ppy}}{Perioden je Jahr, geschaetzt als (Anzahl Perioden -
#'       1) / (Zeitspanne in Tagen / 365.25).}
#'     \item{\code{share}}{mittlere geglaettete Wahrscheinlichkeit je Zustand
#'       (Anteil).}
#'   }
#'   \code{print()} fasst die Zustaende zusammen, \code{plot()} zeichnet die
#'   gefilterte Wahrscheinlichkeit des unruhigsten Zustands.
#' @seealso [regime_states()], [regime_subset()], [dependence_analysis()]
#' @examples
#' set.seed(1); n <- 8 * 365
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n))
#' vol <- rep(rep(c(0.006, 0.02), c(500, 200)), length.out = n)  # ruhig / turbulent
#' d$aktien <- 100 * exp(cumsum(rnorm(n, 2e-4, vol)))
#' hmm <- regime_hmm(d, "aktien", k = 2)
#' hmm
#' hmm$volatility          # Prozent p. a. je Zustand
#' plot(hmm)
#' @section Quellen und Abweichungen:
#' Angelehnt an Hamilton (1989): gefilterte Wahrscheinlichkeiten wie im
#' Hamilton-Filter; abweichend: Gauss'sches HMM ohne autoregressiven Teil
#' (eigener Mittelwert und eigene Kovarianzmatrix je Zustand), geschaetzt
#' mit dem EM-Verfahren nach Baum u. a. (1970) statt durch numerische
#' Maximierung der Likelihood. Vorwaerts-Rueckwaerts-Rekursion mit
#' Skalierung, Neuschaetzung der Startverteilung und Viterbi-Pfad nach
#' Rabiner (1989) bzw. Viterbi (1967); BIC nach Schwarz (1978) mit
#' \eqn{k - 1 + k(k - 1) + kd + kd(d + 1)/2} Parametern. Eigene Festlegungen
#' von SimLev: Ridge-Zuschlag auf die Kovarianzmatrizen, Startwerte aus einer
#' Rangeinteilung der rollierenden Volatilitaet und zufaelligen Zuordnungen,
#' Sortierung der Zustaende nach Volatilitaet. Anwendung auf
#' Regime-Allokation wie bei Nystrup u. a. (2015); abweichend werden die
#' Parameter einmal auf der ganzen Historie geschaetzt (dort adaptiv), die
#' gefilterten Wahrscheinlichkeiten sind also nur bei gegebenen Parametern
#' frei von Zukunftsinformation.
#' @references Hamilton, J. D. (1989), A new approach to the economic analysis
#'   of nonstationary time series and the business cycle, Econometrica 57(2),
#'   357-384, \doi{10.2307/1912559}; Baum, L. E., Petrie, T., Soules, G. &
#'   Weiss, N. (1970), Annals of Mathematical Statistics 41(1), 164-171,
#'   \doi{10.1214/aoms/1177697196}; Rabiner, L. R. (1989), A tutorial on
#'   hidden Markov models and selected applications in speech recognition,
#'   Proceedings of the IEEE 77(2), 257-286, \doi{10.1109/5.18626}; Viterbi,
#'   A. J. (1967), IEEE Transactions on Information Theory 13(2), 260-269,
#'   \doi{10.1109/TIT.1967.1054010}; Schwarz, G. (1978), Estimating the
#'   dimension of a model, Annals of Statistics 6(2), 461-464,
#'   \doi{10.1214/aos/1176344136}; Nystrup, P., Hansen, B. W., Madsen, H. &
#'   Lindstroem, E. (2015), Regime-based versus static asset allocation:
#'   Letting the data speak, Journal of Portfolio Management 42(1), 103-109,
#'   \doi{10.3905/jpm.2015.42.1.103}.
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Eine Spalte ohne Schwankung (Standardabweichung der Renditen hoechstens 1e-10 je Periode, z. B. konstanter Kurs
#'   oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.
#' @section Grenzen (seit 1.7.1):
#'   Zeigen die Daten keine Regime, ist die Likelihood flach: \code{loglik} und die Zustaende haengen dann vom Start
#'   ab; massgeblich ist der Vergleich mit \code{bic_1}. Seit 1.7.1 wird ein Zustand, der in einem Schritt weniger
#'   Gewicht als d + 1 Perioden traegt, in diesem Schritt nicht neu geschaetzt, und jede Varianz eines Zustands ist
#'   mindestens 1/1000 der Varianz der Daten (Volatilitaet mindestens rund 3 % der Daten); bis 1.7.0 konnte ein
#'   Zustand auf eine einzelne Periode zusammenfallen, und ein Ausreisser in der letzten Periode fuehrte oft zum
#'   Abbruch ("Schaetzung fehlgeschlagen"). Ein einzelner Ausreisser kann weiterhin als eigener Zustand erscheinen und
#'   den BIC zu Regimen kippen. Ausreisser-Grenze in einer Simulationsstudie (nur simulierte Daten; normalverteilte
#'   Renditen ohne Regime, ein Wert auf Mittelwert plus m Standardabweichungen gesetzt): Bei 250 Perioden meldet der
#'   BIC ab m = 7 fast immer Regime, darunter in keinem Lauf; bei 1 250 Perioden ab m = 8. In der ersten Periode liegt
#'   die Grenze eine Stufe tiefer (m = 6 bzw. 7), und der zweite Zustand umfasst dort oft nur diese Periode (Anteil
#'   1/T), auch unterhalb der Grenze. Bei dicken Raendern (t-Verteilung mit 5 Freiheitsgraden) oder
#'   GARCH(1,1)-Volatilitaet ohne Regime meldet der BIC-Vergleich meist Phasen, bei 250 / 500 / 1 250 / 2 500 Perioden
#'   in 34 / 71 / 100 / 100 % (t) bzw. 23 / 56 / 98 / 100 % (GARCH) der Laeufe; die Zustaende sind dann Phasen hoher
#'   und niedriger Schwankung, keine getrennten Regime. Schwache Regime (Volatilitaet 2 % und 3 % je Periode) erkennt
#'   der BIC erst mit vielen Perioden: in 1 / 5 / 38 / 91 % der Laeufe.
#' @export
regime_hmm <- function(data, columns, k = 2L, frequency = c("week", "day", "month"), n_start = 5L,
                       max_iter = 5000L, tol = 1e-7, seed = 1L) {
  frequency <- .sl_arg(frequency, "regime_hmm")
  fn <- "regime_hmm"                                              # seit 1.6.4 vor der Rechnung
  if (is.factor(k) || !is.numeric(k) || length(k) != 1 || !is.finite(k) || k != round(k) || k < 2)   # seit 1.6.4 ohne Wert
    stop(chk_msg("c.m_regime_hmm"))
  chk_max(k, SL_MAX_N, fn, "k")                   # bis 1.6.3 R: sprintf-Fehler bei k = 1e9
  .e4_names(columns, fn, "columns")
  .e4_data(data, columns, fn)
  .e4_count(n_start, fn, "n_start")
  .e4_count(max_iter, fn, "max_iter", lo = 0)
  chk_num1(tol, fn, "tol", lo = 0)
  k <- as.integer(k)
  rd <- .dep_returns(data, columns, NULL, frequency)
  X <- as.matrix(rd[, columns, drop = FALSE]); Tn <- nrow(X); d <- ncol(X)
  # seit 1.7.0 Mindestzahl k * max(50, 5 * Spalten) Perioden (bis 1.6.6 50 * k), Zahl der Parameter und Merker
  # "weniger als 10 Datenwerte je Parameter" im Kern (hmm_mindest, reg_hmm_mindest)
  mz <- .Call(C_reg_hmm_mindest, Tn, d, k, 3L)
  if (Tn < mz[1]) stop(chk_msg("m.regime_hmm", Tn, as.integer(mz[1])))
  .flach_stop(fn, X, columns)                    # seit 1.7.0 die eine Pruefung (Standardabweichung <= 1e-10)
  if (mz[3] == 1) warning(chk_msg("c.hmm_parameter", fn, as.integer(mz[2]), Tn, d), call. = FALSE)
  ppy <- .Call(C_sl_kal_ppy, as.double(rd$date), NULL, 0L)   # seit 1.7.0 im Kern: (Tn - 1) / Spanne in Jahren
  # ridge diag(1e-10 + 1e-6 mittlere Varianz) und Fenster max(4, round(ppy / 12)) im Kern (hmm_prep, reg_hmm_prep;
  # bis 1.6.6 hier); seit 1.7.0 dazu loglik und BIC des Modells mit einem Zustand (Vergleich ohne Regime)
  pr <- .Call(C_reg_hmm_prep, as.numeric(X), Tn, d, ppy, d * d + 3L)
  ridge <- matrix(pr[seq_len(d * d)], d, d)
  rs <- if (isTRUE(n_start >= 2)) .sl_main_stream(seed, "regime_hmm") else NULL   # Hauptstrom, nur bei Zufallsstarts
  inits <- lapply(seq_len(n_start), function(s) {
    if (s == 1) .hmm_init_rank(X, k, pr[d * d + 1L], ridge)
    else .hmm_init_cl(X, .sl_sample(k, Tn, replace = TRUE, stream = rs), k, ridge)
  })
  fits <- lapply(inits, function(i) tryCatch(.hmm_em(X, k, i, max_iter, tol, ridge), error = function(e) NULL))
  n_failed <- sum(vapply(fits, is.null, TRUE))                    # seit 1.6.5
  fits <- Filter(Negate(is.null), fits)
  if (!length(fits)) stop(chk_msg("c.m_regime_hmm_3"))
  # bester Start (which.max) im Kern seit 1.7.0
  j <- .Call(C_reg_which_max, as.double(vapply(fits, `[[`, 0, "ll")), 1L)
  f <- fits[[if (j > 0) j else integer(0)]]
  converged <- f$abbruch == 1L                    # seit 1.7.0 aus dem Abbruchmerker (bis 1.6.6 iter < max_iter)
  if (!converged) warning(chk_msg("c.hmm_grenze", fn, max_iter), call. = FALSE)
  # Ordnung nach Volatilitaet (stabil) und Kennzahlen im Kern (hmm_order, reg_hmm_order; bis 1.6.6 hier)
  ho <- .Call(C_reg_hmm_order, as.numeric(c(f$mu, unlist(f$S), f$A, f$p0, f$smoothed)), Tn, d, k, ppy, f$ll,
              k + k * k + 2 * k * d + 3 * k + 1L)
  o <- as.integer(ho[seq_len(k)]); zn <- paste0("Z", seq_len(k)); h <- k + k * k
  A <- matrix(ho[k + seq_len(k * k)], k, k)
  # Viterbi-Pfad aus lB, log(A) und log(p0) im Kern (seit 1.7.0, reg_viterbi; NA/NaN: rs.viterbi_na)
  vo <- .Call(C_reg_viterbi, as.double(c(f$lB[, o, drop = FALSE], A, f$p0[o])), Tn, k, Tn + 1L)
  if (vo[Tn + 1L] != 0) stop(chk_msg("rs.viterbi_na", fn))
  path <- as.integer(vo[seq_len(Tn)])
  dimnames(A) <- list(zn, zn)
  bic <- ho[h + 2 * k * d + 2 * k + 1L]
  # seit 1.7.0: Hinweis, wenn das Modell mit einem Zustand nach BIC besser ist
  if (isTRUE(pr[d * d + 3L] < bic)) message(chk_msg("c.hmm_ein_zustand", fn, pr[d * d + 3L], bic, k))
  structure(list(transition = A, means = matrix(ho[h + seq_len(k * d)], k, d, dimnames = list(zn, columns)),
                 volatility = matrix(ho[h + k * d + seq_len(k * d)], k, d, dimnames = list(zn, columns)),
                 correlation = lapply(f$S[o], .reg_cov2cor),
                 filtered = f$filtered[, o, drop = FALSE], smoothed = f$smoothed[, o, drop = FALSE], viterbi = path,
                 dates = rd$date, columns = columns, k = k, loglik = f$ll, bic = bic,
                 loglik_1 = pr[d * d + 2L], bic_1 = pr[d * d + 3L],                                       # seit 1.7.0
                 initial = stats::setNames(ho[h + 2 * k * d + k + seq_len(k)], zn),
                 duration = stats::setNames(ho[h + 2 * k * d + seq_len(k)], zn), frequency = frequency, ppy = ppy,
                 share = ho[h + 2 * k * d + 2 * k + 1L + seq_len(k)],
                 iterations = as.integer(f$iter), converged = converged, n_failed = as.integer(n_failed)),   # seit 1.6.5
            class = "SimLevHMM")
}

#' @rdname regime_hmm
#' @param x Objekt der Klasse \code{SimLevHMM}.
#' @param ... Bei \code{print()} ungenutzt; bei \code{plot()} an
#'   [graphics::plot()] weitergereicht.
#' @export
print.SimLevHMM <- function(x, ...) {
  cat(sprintf("Hidden-Markov-Modell: %d Zust\u00e4nde auf %s (%s), %d Perioden, logL %.1f, BIC %.1f\n\n", x$k,
              paste(x$columns, collapse = ", "), x$frequency, length(x$dates), x$loglik, x$bic))
  for (j in seq_len(x$k)) cat(sprintf("  Z%d: Anteil %.0f %%, erwartete Dauer %.1f Perioden, Rendite %s %% p. a., Vola %s %%\n",
                                      j, 100 * x$share[j], x$duration[j], paste(sprintf("%.1f", x$means[j, ]), collapse = "/"),
                                      paste(sprintf("%.1f", x$volatility[j, ]), collapse = "/")))
  # seit 1.6.5: Schritte der Schaetzung (aeltere Objekte ohne das Feld: keine Zeile)
  if (!is.null(x$iterations)) cat(sprintf("  Schritte: %d%s%s\n", x$iterations, if (isTRUE(x$converged)) "" else " (Grenze erreicht)",
                                          if (isTRUE(x$n_failed > 0)) sprintf(", %d Startwert(e) verworfen", x$n_failed) else ""))
  # seit 1.7.0: Vergleich mit dem Modell ohne Regime (aeltere Objekte ohne das Feld: keine Zeile)
  if (!is.null(x$bic_1)) cat(sprintf("  Ohne Regime (ein Zustand): logL %.1f, BIC %.1f%s\n", x$loglik_1, x$bic_1,
                                     if (isTRUE(x$bic_1 < x$bic)) " - nach BIC besser" else ""))
  cat("\n\u00dcbergangsmatrix\n"); print(round(x$transition, 3))
  cat(sprintf("\nAktueller Zustand (gefiltert): Z%d mit %.0f %%\n", which.max(x$filtered[nrow(x$filtered), ]), 100 * max(x$filtered[nrow(x$filtered), ])))
  invisible(x)
}

#' @rdname regime_hmm
#' @export
plot.SimLevHMM <- function(x, data = NULL, ...) {
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(3.4, 4.4, 2.6, 1), mgp = c(2.4, 0.6, 0), las = 1, cex.axis = 0.8)
  P <- x$filtered; top <- P[, x$k]
  graphics::plot(x$dates, top, type = "l", col = "#B5562B", ylim = c(0, 1), xlab = "",
                 ylab = sprintf("P(Z%d | bis t)", x$k), main = sprintf("Gefilterte Wahrscheinlichkeit des unruhigsten Zustands (Z%d)", x$k), ...)
  graphics::polygon(c(x$dates, rev(x$dates)), c(top, rep(0, length(top))), col = grDevices::adjustcolor("#B5562B", 0.25), border = NA)
  graphics::abline(h = 0.5, lty = 3, col = "grey40")
  invisible(x)
}

#' Regime auf einen Tageskalender legen
#'
#' Ordnet jedem Tag den Zustand bzw. die Wahrscheinlichkeit zu, die zum Ende
#' der letzten abgeschlossenen Periode (plus \code{lag} Tage) bekannt war.
#' Mit \code{type = "filtered"} (Standard) nutzt jeder Wert nur Renditen bis
#' zum jeweiligen Periodenende. Die Parameter des Modells (Mittelwerte,
#' Kovarianzen, Uebergangsmatrix) schaetzt [regime_hmm()] aber aus der ganzen
#' Historie: frei von Zukunftsinformation ist das Ergebnis nur fuer Tage nach
#' dem Ende der Schaetzdaten (fuer einen Backtest das Modell auf einem
#' frueheren Abschnitt schaetzen). Bis 1.6.6 versprach die Hilfe das ohne
#' Einschraenkung.
#'
#' @param x Objekt der Klasse \code{SimLevHMM} aus [regime_hmm()].
#' @param dates Zieldaten: Date-Vektor (oder umwandelbar) oder data.frame mit
#'   Spalte \code{date}, z. B. derselbe Datensatz wie in [regime_hmm()].
#' @param type \code{"filtered"} (Standard), \code{"smoothed"} oder
#'   \code{"viterbi"} (die beiden letzten nutzen die ganze Historie - nur zur
#'   Beschreibung; es erscheint eine Warnung).
#' @param output \code{"state"} (Standard: Nummer 1 bis k des
#'   wahrscheinlichsten Zustands bzw. Viterbi-Zustand) oder
#'   \code{"probability"} (Wahrscheinlichkeit von \code{state_prob} als
#'   Anteil; nicht mit \code{type = "viterbi"}).
#' @param state_prob Zustandsnummer (1 bis k) fuer \code{output =
#'   "probability"}; Standard \code{x$k}, der unruhigste Zustand.
#'   Seit 1.6.4 eine ganze Zahl von 1 bis k.
#' @param lag Verzoegerung in Kalendertagen (Standard 1): Der Wert einer
#'   Periode gilt ab Periodenende + \code{lag} Tage; 0 = schon am
#'   Periodenende.
#'   Seit 1.6.4 eine ganze Zahl >= 0.
#' @return Vektor mit einem Wert je Datum in \code{dates}: ganze Zahlen
#'   (Zustand) bzw. Wahrscheinlichkeiten als Anteil; \code{NA} vor dem ersten
#'   Periodenende + \code{lag}.
#' @seealso [regime_hmm()], [regime_subset()], [dependence_analysis()],
#'   [simulation()]
#' @examples
#' set.seed(1); n <- 8 * 365
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n))
#' vol <- rep(rep(c(0.006, 0.02), c(500, 200)), length.out = n)
#' d$aktien <- 100 * exp(cumsum(rnorm(n, 2e-4, vol)))
#' hmm <- regime_hmm(d, "aktien", k = 2)
#' d$regime <- regime_states(hmm, d)             # 1 = ruhig, 2 = turbulent
#' table(d$regime, useNA = "ifany")
#' d$p_turbulent <- regime_states(hmm, d$date, output = "probability")
#' summary(d$p_turbulent)
#' @export
regime_states <- function(x, dates, type = c("filtered", "smoothed", "viterbi"), output = c("state", "probability"),
                          state_prob = x$k, lag = 1L) {
  type <- .sl_arg(type, "regime_states"); output <- .sl_arg(output, "regime_states")
  fn <- "regime_states"                                           # seit 1.6.4 vor der Rechnung
  if (!inherits(x, "SimLevHMM")) chk_stop("klasse", fn, "x", "regime_hmm()")
  if (is.data.frame(dates)) { chk_cols(dates, "date", fn); dv <- dates$date } else dv <- dates
  if (is.factor(dv) || is.list(dv) || !is.null(dim(dv)) || !(inherits(dv, c("Date", "POSIXt")) || is.character(dv)) || !length(dv))
    chk_stop("e4.daten", fn)                                      # keine Zahl, kein Faktor
  chk_int1(state_prob, fn, "state_prob", lo = 1, hi = x$k)
  chk_int1(lag, fn, "lag", lo = 0)
  if (type != "filtered") warning(chk_msg("c.m_regime_states"))
  d <- .to_date(dv, "regime_states: dates")
  P <- switch(type, filtered = x$filtered, smoothed = x$smoothed, viterbi = NULL)
  if (output == "probability" && is.null(P)) stop(chk_msg("c.m_regime_states_2"))
  # Auswahl im Kern (regime_pick, reg_regime_pick; bis 1.6.6 hier): Wert der letzten Periode mit Ende + lag <= Tag
  # (findInterval), Zustand als erstes Maximum der Zeile (max.col "first"); NA davor und bei fehlendem Datum
  M <- if (is.null(P)) as.double(x$viterbi) else P
  Tn <- length(x$dates); nd <- length(d)
  art <- if (output == "state" && !is.null(P)) 1 else 0
  r <- .Call(C_reg_regime_pick, as.numeric(c(M, as.numeric(x$dates), as.numeric(d))), Tn, length(M) / max(Tn, 1L), nd,
             art, if (output == "probability") state_prob else 1, lag, nd + 1L)
  if (r[nd + 1L] == 0) return(rep(NA, nd))                         # wie ifelse ohne Treffer: logisch
  v <- r[seq_len(nd)]
  if (output == "state" && (!is.null(P) || is.integer(x$viterbi))) as.integer(v) else v
}
