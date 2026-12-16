# =============================================================================
#  ind_analysis_tests.R  —  Signal-Analyse, statistische Tests, Heatmaps
# -----------------------------------------------------------------------------
#  signal_analysis()    Vorwaertsrenditen je Signalbereich (Regressogramm),
#                       optional fuer zwei Signale und je Zeitabschnitt
#
# Diese Datei enthaelt:
#   print.SimLevSignalAnalysis()
#   plot.SimLevSignalAnalysis()
#   .SA_TEST
#   .SA_TEST_TEXT
#   .sa_lrv()
#   .oa_rv()
# .Call-Huellen: src/b_gka.cpp (C_gka_mask); src/b_ind.cpp (C_sl_ana_bins, C_sl_ana_forward, C_sl_ana_group_mean),
#   registriert in src/init.cpp; Rechnung in slc_ind_ana.cpp, slc_ind_ana.h, slk_gka_handel.h (Kopien von core/).
# =============================================================================


#' Signal-Analyse: Vorwaertsrenditen je Signalbereich
#'
#' Beantwortet die Frage "Wenn das Signal auf diesem Niveau steht, was
#' passiert danach typischerweise?" - unabhaengig von einer konkreten
#' Handelsregel. Fuer jeden Stichtag (Zeile 1, dann alle \code{step} Zeilen)
#' wird die Rendite der Zielreihe ueber die folgenden \code{horizon} Zeilen
#' gemessen (\eqn{P_{t+h} / P_t - 1}, als Anteil) und nach dem Signalwert
#' am Stichtag in Bereiche eingeteilt (Regressogramm). Splits
#' pruefen, ob der Zusammenhang ueber die Zeit stabil ist. Das ist eine
#' Beschreibung vergangener Muster, kein Nachweis einer handelbaren
#' Ueberrendite.
#'
#' Eingabe ist ein data.frame mit Datum, Kursspalte und Signal (Spalte oder
#' Vektor). Stichtage mit fehlendem Signal (bzw. fehlendem zweiten Signal)
#' oder fehlender Vorwaertsrendite entfallen; es muessen mindestens 20
#' Stichtage bleiben.
#' Bleiben weniger, bricht die Funktion ab ("zu wenige Stichtage"), z. B.
#' bei \code{horizon = step = 63} und 1250 Tagen (19 Stichtage).
#'
#' @param data data.frame mit Spalte \code{date} (Klasse Date oder
#'   umwandelbar) und der Kursspalte \code{target}; optional Signalspalten.
#'   Die Zeilen werden nach Datum sortiert (Signalvektoren mit), bei
#'   doppeltem Datum gilt die letzte Zeile (mit Hinweis).
#' @param signal Spaltenname in \code{data} oder numerischer Vektor der
#'   Laenge \code{nrow(data)}. Der Wert in Zeile t muss nur mit Daten bis
#'   einschliesslich Zeile t berechnet sein (sonst Zukunftsinformation).
#'   Seit 1.6.4 keine Faktoren (Spalte oder Vektor).
#' @param target Name der Kursspalte (Niveaus, keine Renditen). Fehlende
#'   Kurse werden mit dem letzten bekannten Wert fortgeschrieben.
#' @param horizon Vorwaertshorizont in Zeilen der Daten (ganze Zahl von 1
#'   bis \code{nrow(data) - 1}, Standard 21), z. B. 21 Handelstage oder 30
#'   Kalendertage.
#'   Seit 1.6.6: \code{horizon} und \code{step} zaehlen Handelstage der Zielreihe (Attribut \code{filled} von \code{data}, ohne \code{filled} die Regel der Indikatoren; Tage ohne Kurs zaehlen nicht), die Annualisierung kommt aus diesen Tagen; bis 1.6.5 Zeilen.
#' @param step Abstand der Stichtage in Zeilen. \code{NULL} (Standard) =
#'   \code{horizon}, die Vorwaertsrenditen ueberlappen dann nicht. Bei
#'   \code{step < horizon} ueberlappen sie: t-Werte und Standardfehler
#'   (\code{se}) je Bereich und ueber alle Stichtage rechnen dann seit 1.7.0
#'   mit Hansen-Hodrick-Gewichten (alle Kreuzprodukte von Stichtagen im
#'   Abstand bis \code{ceiling(horizon / step) - 1} mit Gewicht 1; ist eine
#'   Varianz nicht positiv, mit Bartlett-Gewichten nach Newey-West). Liegen
#'   alle Stichtage eines Bereichs innerhalb dieses Abstands, ist die
#'   Varianz des Mittels 0; \code{se} und \code{t} sind dann seit 1.7.1
#'   \code{NA} (mit Warnung). Der Spread-Test rechnet seit 1.7.1 mit der
#'   Varianz der Differenz aus den Tagesrenditen der Zielreihe (Abschnitt
#'   "Spread-Test bei Ueberlappung") und p aus der Normalverteilung. Bis
#'   1.6.6 immer Bartlett-Gewichte, die die Streuung ueberlappender Renditen
#'   unterschaetzen (Fehlalarm in 12 bis 16 statt 5 % der Laeufe).
#' @param bins Anzahl Bereiche nach Quantilen des Signals (ganze Zahl >= 2,
#'   Standard 5). Gleiche Quantilsgrenzen werden zusammengefasst (dann
#'   weniger Bereiche). Hat das Signal hoechstens \code{bins} verschiedene
#'   Werte (z. B. 0/1), erhaelt jeder Wert einen eigenen Bereich. Wird
#'   ignoriert, wenn \code{breaks} angegeben ist. Die Grenzen sind seit
#'   1.7.1 die Quantile (Typ 7) zu den Wahrscheinlichkeiten i / bins, i = 0,
#'   ..., bins (bis 1.7.0 \code{seq(0, 1, length.out = bins + 1)}, das z. B.
#'   0.6000000000000001 statt 0.6 ergab, sodass ein umgerechnetes Signal wie
#'   \code{3 * x + 7} mitunter anders eingeteilt wurde als \code{x}).
#' @param breaks Numerischer Vektor (mindestens 3) streng aufsteigender
#'   Bereichsgrenzen in der Einheit des Signals; \code{NULL} (Standard) =
#'   Quantile (\code{bins}).
#'   Die erste und letzte Grenze werden durch \code{-Inf} und \code{Inf}
#'   ersetzt; Bereiche sind links geschlossen, \code{[a, b)}.
#' @param signal2,bins2 Optional zweites Signal (Spaltenname oder Vektor wie
#'   \code{signal}) und die Anzahl seiner Quantilsbereiche (Standard 3) fuer
#'   eine 2D-Tabelle. \code{NULL} (Standard) = keine 2D-Tabelle.
#' @param splits Anzahl gleich grosser Gruppen aufeinanderfolgender
#'   Stichtage fuer die Stabilitaetspruefung (ganze Zahl, Standard 1 = keine
#'   Aufteilung).
#'   Seit 1.6.4 eine ganze Zahl >= 1.
#' @param degree Grad der Polynom-Regression \code{forward ~ poly(signal,
#'     degree)} (ganze Zahl, Standard 2; 0 = keine). Wird nur geschaetzt, wenn
#'   es mehr als \code{degree + 1} verschiedene Signalwerte gibt.
#'   Seit 1.6.4 eine ganze Zahl >= 0.
#' @return Objekt der Klasse \code{SimLevSignalAnalysis}, eine Liste mit
#'   \describe{
#'     \item{\code{bins}}{data.frame je (nicht leerem) Bereich: \code{bin}
#'       (Intervall als Text), \code{from}, \code{to} (kleinster und groesster
#'       Signalwert im Bereich), \code{n}, \code{mean}, \code{median}
#'       (Vorwaertsrendite als Anteil), \code{win_rate} (Anteil positiver
#'       Renditen), \code{sd}, \code{t} (\code{mean / (sd / sqrt(n))}, bei
#'       \code{step < horizon} \code{mean / se}),
#'       \code{annualized} (\eqn{(1 + mean)^{ppy / horizon} - 1}, Anteil p. a.;
#'       \code{ppy} = Zeilen je Jahr, geschaetzt als
#'       \code{(nrow(data) - 1)} / Zeitspanne in Jahren zu 365.25 Tagen) und
#'       seit 1.7.0 \code{se} (Standardfehler des Mittels zum Verfahren von
#'       \code{t}; Fehlerbalken von \code{plot()}).}
#'     \item{\code{overall}}{benannter Vektor \code{n}, \code{mean},
#'       \code{median}, \code{win_rate}, \code{sd}, \code{t} ueber alle
#'       Stichtage.}
#'     \item{\code{spread}}{benannter Vektor \code{difference} (Mittel
#'       oberster minus unterster Bereich, Anteil), \code{t} und \code{p}
#'       (bei \code{step >= horizon} Welch-t-Test mit Freiheitsgraden nach
#'       Welch-Satterthwaite, bei \code{step < horizon} t mit
#'       der Varianz der Differenz aus den Tagesrenditen (seit 1.7.1) und p
#'       aus der Normalverteilung, siehe Abschnitt "Spread-Test bei
#'       Ueberlappung"; \code{NA}, wenn einer der beiden Bereiche
#'       hoechstens 2 Werte hat oder beide konstant sind).}
#'     \item{\code{test}}{gerechnetes Verfahren des Spread-Tests (seit
#'       1.7.0): \code{"welch"}, \code{"hansen_hodrick"} (bei
#'       \code{step < horizon}; seit 1.7.1 Varianz der Differenz aus den
#'       Tagesrenditen), \code{"newey_west"} (Rueckfall) oder
#'       \code{"keiner"}; \code{print()} nennt es.}
#'     \item{\code{splits}}{Matrix Bereiche x Zeitabschnitte mit der
#'       mittleren Vorwaertsrendite (Anteil), Spaltennamen "Jahr-Jahr";
#'       \code{NULL} bei \code{splits = 1}.}
#'     \item{\code{table2d}}{Liste mit \code{mean} (Matrix Bereich
#'       \code{signal} x Bereich \code{signal2}, mittlere Vorwaertsrendite
#'       als Anteil) und \code{n} (Haeufigkeiten); \code{NULL} ohne
#'       \code{signal2}.}
#'     \item{\code{fit}}{Liste mit \code{model} und \code{r_squared}
#'       (\eqn{R^2 = 1 - RSS/TSS}); \code{NULL} ohne Polynom-Glaettung.
#'       \code{model} ist eine Liste mit \code{coefficients} (Basis 1, z, z^2, ...
#'       mit z = (signal - Mittel) / Standardabweichung), \code{fitted}
#'       (angepasste Werte), \code{degree} (seit 1.7.0 der tatsaechliche Grad:
#'       fallen Terme wegen linearer Abhaengigkeit aus, kommt eine Warnung, und
#'       \code{degree} und \code{r_squared} gehoeren zum kleineren Modell) und
#'       \code{basis} (\code{center},
#'       \code{scale}); bis 0.10.0 war es ein \code{lm}-Objekt mit
#'       orthogonalen Polynomen (angepasste Werte und \eqn{R^2} sind gleich).}
#'     \item{\code{data}}{data.frame der Stichtage mit \code{date},
#'       \code{signal}, \code{forward} (Anteil), ggf. \code{signal2},
#'       \code{bin}, ggf. \code{bin2}.}
#'     \item{\code{horizon}, \code{step}, \code{target},
#'       \code{signal_name}}{Einstellungen.}
#'   }
#'   \code{print()} zeigt die Bereichstabelle in Prozent, \code{plot()}
#'   Balken je Bereich (mit +/- 2 Standardfehlern) und ein Streudiagramm
#'   Signal gegen Vorwaertsrendite.
#' @references Newey, W. K. & West, K. D. (1987), A simple, positive semi-definite, heteroskedasticity and
#'   autocorrelation consistent covariance matrix, Econometrica 55(3), 703-708 (Bartlett-Gewichte); Welch, B. L.
#'   (1947), The generalization of \dQuote{Student's} problem when several different population variances are
#'   involved, Biometrika 34(1-2), 28-35 (Welch-Test); Satterthwaite, F. E. (1946), An approximate distribution of
#'   estimates of variance components, Biometrics Bulletin 2(6), 110-114 (Freiheitsgrade). Hansen, L. P. & Hodrick,
#'   R. J. (1980), Forward exchange rates as optimal predictors of future spot rates: An econometric analysis,
#'   Journal of Political Economy 88(5), 829-853 (Hansen-Hodrick-Gewichte); Hodrick, R. J. (1992), Dividend yields
#'   and expected stock returns: Alternative procedures for inference and measurement, Review of Financial Studies
#'   5(3), 357-386 (Standardfehler 1B; die Uebertragung auf die Differenz zweier Bereichsmittel ist eigene
#'   Herleitung).
#' @seealso [momentum_score()] und [regime_states()] (numerische Signale),
#'   [sharpe_test()], [simulation()] (Handelsregel pruefen)
#' @examples
#' set.seed(1); n <- 3 * 365
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' # Signal: 60-Tage-Rendite, nur mit Daten bis zum Stichtag berechnet
#' d$mom <- c(rep(NA, 60), d$aktien[-(1:60)] / d$aktien[1:(n - 60)] - 1)
#' sa <- signal_analysis(d, "mom", "aktien", horizon = 21, bins = 4, splits = 2)
#' sa
#' sa$bins[, c("bin", "n", "mean", "annualized")]
#' plot(sa)
#' @section Reihen ohne Schwankung (seit 1.7.0):
#'   Eine Zielreihe ohne Schwankung (Standardabweichung der Renditen hoechstens 1e-10 je Periode, z. B. konstanter
#'   Kurs oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.
#' @section Spread-Test bei Ueberlappung (seit 1.7.1):
#'   Bei \code{step < horizon} ist die Differenz der Bereichsmittel mit einfachen Renditen bis auf den Zinseszins eine
#'   gewichtete Summe der Tagesrenditen r_j der Zielreihe: \code{Differenz = sum_j W_j * r_j}, W_j = Summe der
#'   Gewichte \code{1 / n_oben} (oberster Bereich) bzw. \code{-1 / n_unten} (unterster Bereich) aller Stichtage, deren
#'   Horizont den Tag j enthaelt. Ohne Zusammenhang zwischen Signal und Rendite (Nullhypothese) und bei Tagesrenditen
#'   ohne Autokorrelation ist ihre Varianz die Summe von W_j^2 * Var(r_j); geschaetzt wird sie mit
#'   \code{sum_j W_j^2 * (r_j - rq)^2} (rq: Mittel der Tagesrenditen der Tage, die in einem Horizont liegen). Das ist
#'   der Standardfehler 1B von Hodrick (1992), uebertragen auf die Differenz zweier Bereichsmittel; er stuetzt sich
#'   auf die Tagesrenditen statt auf die wenigen unabhaengigen Horizonte der Daten (bis 1.7.0 Hansen-Hodrick-Varianz
#'   der ueberlappenden Vorwaertsrenditen: Fehlalarm 6,3 bis 11,5 % bei 1250 Tagen). Ist die Varianz nicht positiv
#'   oder nicht endlich, rechnet der Test mit Bartlett-Gewichten (\code{test = "newey_west"}). Gemessen mit
#'   simulierten Daten (1250 Tage, \code{horizon = 21}, \code{step} 5 und 1, 4000 Laeufe je Fall, ohne Zusammenhang):
#'   Fehlalarm bei 5 % mit Signalen unabhaengig von den Renditen 4,8 bis 5,9 % (normale Renditen) bzw. 4,7 bis 6,3
#'   % (GARCH), mit Signalen aus vergangenen Renditen (Bewertungssignal, 60-Tage-Momentum, Kurs ueber dem
#'   200-Tage-Mittel) 5,7 bis 7,1 %
#'   (Welch-Test bei \code{step = horizon} auf denselben Daten 4,7 bis 5,9 %), bei
#'   \code{horizon = 63} 4,0 bis 8,4 % (500 Laeufe). Mit Zusammenhang: Ueberdeckung der wahren Differenz durch das
#'   95-%-Intervall 93,3 bis 97,0 %, Trennschaerfe 0,3 Punkte unter bis 3,3 Punkte ueber einem Test mit genau 5 %
#'   Fehlalarm. Annahme sind Tagesrenditen ohne Autokorrelation: Mit einer Autokorrelation von +0,1 steigt der
#'   Fehlalarm auf 7,2 bis 8,0 %, mit -0,1 sinkt er auf 2,2 bis 3,1 % (2000 Laeufe). Nur simulierte Daten, keine
#'   echten Maerkte.
#' @section Grenzen der Differenz (seit 1.7.1):
#'   Bei Signalen, die unabhaengig von den Renditen entstehen, trifft die Differenz im Mittel die wahre. Entsteht das
#'   Signal aus vergangenen Renditen (Bewertungs- oder Momentum-Signal, Kurs ueber einem gleitenden Mittel), ist die
#'   Differenz auch ohne jeden Zusammenhang verschoben (in der Studie mit 1250 Tagen um 0,2 bis 0,4 Streuungen, bei
#'   einem sehr traegen Bewertungssignal um 1,0 bis 1,3); das trifft jeden Test, auch den Welch-Test (dort Fehlalarm
#'   bis 12 %).
#'   Bei Vorzeichenwechsel des Signals (\code{-x} statt \code{x}) ist die Einteilung nicht
#'   spiegelbildlich, wenn eine Quantilsgrenze genau auf einen Signalwert faellt (der Wert liegt im oberen, links
#'   geschlossenen Bereich); Differenz und p sind dann nicht genau das -1-Fache bzw. gleich.
#' @export
signal_analysis <- function(data, signal, target, horizon = 21L, step = NULL, bins = 5L, breaks = NULL,
                            signal2 = NULL, bins2 = 3L, splits = 1L, degree = 2L) {
  if (!is.data.frame(data) || !"date" %in% names(data)) stop(chk_msg("b2b.m_signal_analysis"))
  chk_col_nofactor(data, "date", "signal_analysis")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
  n <- nrow(data); d <- .to_date(data$date, "signal_analysis: data$date")
  # seit 1.6.4: Spalten logisch oder numerisch (target numerisch; vorher Faktor-Codes bzw. Text als NA), Vektoren
  # numerisch oder logisch (kein Faktor, keine Liste)
  getcol <- function(v, what, type = "logisch_oder_numerisch") {
    if (is.character(v)) {
      if (length(v) != 1L || !v %in% names(data))
        stop(chk_msg("b2b.m_getcol", what, v[1], paste(names(data), collapse = ", ")))
      chk_col_nofactor(data, v, "signal_analysis")
      chk_col_type(data, v, "signal_analysis", type)
      return(as.numeric(data[[v]]))
    }
    chk_nofactor(v, "signal_analysis", what)
    if (!(is.numeric(v) || is.logical(v)) || !is.null(dim(v)))
      chk_stop("e2.spalte_oder_vektor", "signal_analysis", what)
    if (length(v) != n) stop(chk_msg("m.getcol", what, length(v), n))
    as.numeric(v)
  }
  sig <- getcol(signal, "signal")
  if (!is.character(target) || length(target) != 1L) stop(chk_msg("b2b.m_getcol_2"))
  px <- getcol(target, "target", "numerisch")
  s2all <- if (!is.null(signal2)) getcol(signal2, "signal2") else NULL
  fl <- .ind_filled(data, target, as.numeric(d))   # vor dem Sortieren (Zeilen von data)
  # zeitlich sortieren, doppelte Daten (letzter Wert) entfernen
  o <- order(d); o <- o[!is.na(d[o])]; dup <- duplicated(d[o], fromLast = TRUE)
  if (any(dup)) message(sprintf("Hinweis: signal_analysis: %d doppelte Daten; der letzte Wert je Datum wird verwendet.", sum(dup)))
  o <- o[!dup]; d <- d[o]; sig <- sig[o]; px <- px[o]; if (!is.null(s2all)) s2all <- s2all[o]; n <- length(o)
  .flach_stop("signal_analysis", px, target, kurse = TRUE)   # seit 1.7.0: Zielreihe ohne Schwankung -> Abbruch
  # seit 1.6.6: nur Handelstage der Zielreihe (Kern trading_mask, Modus "auto": Attribut filled,
  # sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag) mit Kurs; horizon und step zaehlen Handelstage, ppy aus den Handelstagen (bis 1.6.5 Zeilen)
  if (!is.null(fl)) fl <- fl[o]
  if (n) {
    td <- .Call(C_gka_mask, px, fl, as.numeric(d), .IND_MASK[["auto"]], .HANDEL[["wert"]])$mask
    d <- d[td]; sig <- sig[td]; px <- px[td]; if (!is.null(s2all)) s2all <- s2all[td]; n <- length(d)
  }
  px <- .fill_na(px, "locf", keep_leading = TRUE)
  # seit 1.6.4: ganze Zahlen (vorher z. B. 2.5 und "21" still mit as.integer), Meldung ohne Eingabewert
  int1 <- function(v) is.numeric(v) && length(v) == 1L && is.finite(v) && v == trunc(v)
  if (!int1(horizon)) chk_stop("ganz", "signal_analysis", "horizon", "1")
  if (!is.null(step) && !(int1(step) && step >= 1)) stop(chk_msg("b2b.m_int1"))
  if (!(int1(bins) && bins >= 2)) stop(chk_msg("b2b.m_int1_2"))
  chk_int1(bins2, "signal_analysis", "bins2", lo = 2)
  chk_int1(splits, "signal_analysis", "splits")
  chk_int1(degree, "signal_analysis", "degree", lo = 0)
  horizon <- as.integer(horizon); step <- as.integer(step %||% horizon)
  if (length(horizon) != 1L || is.na(horizon) || horizon < 1L || horizon >= n)
    stop(chk_msg("m.int1", n - 1L))
  if (length(step) != 1L || is.na(step) || step < 1L) stop(chk_msg("b2b.m_int1"))
  if (!is.null(breaks) && (!is.numeric(breaks) || length(breaks) < 3L || anyNA(breaks) || is.unsorted(breaks, strictly = TRUE)))
    stop(chk_msg("b2b.m_int1_3"))
  if (is.null(breaks) && (length(bins) != 1L || is.na(bins) || bins < 2)) stop(chk_msg("b2b.m_int1_2"))
  fw <- .Call(C_sl_ana_forward, as.double(px), horizon, step)   # seit 1.7.0 im Kern (core/slc_ind_ana.cpp)
  t0 <- fw$t0; fwd <- fw$fwd
  s2 <- if (!is.null(s2all)) s2all[t0] else NULL
  df <- data.frame(date = d[t0], signal = sig[t0], forward = fwd)
  if (!is.null(s2)) df$signal2 <- s2
  ok <- stats::complete.cases(df); df <- df[ok, , drop = FALSE]; t0 <- t0[ok]   # seit 1.7.1 Stichtage der Zeilen fuer den Kern
  if (nrow(df) < 20) stop(chk_msg("m.int1_2", nrow(df)))
  if (length(unique(df$signal)) < 2L)
    stop(chk_msg("b2b.m_int1_4"))
  # seit 1.7.0 im Kern (research_vec op 60 Art 1): Grenzen (wenige Werte, z. B. 0/1: ein Bereich je Wert, sonst
  # Quantile; erste -Inf, letzte Inf) und Bereiche wie cut(include.lowest = TRUE, right = FALSE); Beschriftungen wie cut
  cutb <- function(v, k, br) {
    n <- length(v); nb <- length(br)
    o <- .oa_rv(1, c(v, br), c(n, k, nb), 3 + 2 * n + nb)
    b <- o[2L + seq_len(o[2L])]
    if (o[1L] == 1) cut(v, b, include.lowest = TRUE, right = FALSE)              # Fehler von cut wie bisher
    factor(o[3L + n + nb + seq_len(n)], seq_len(length(b) - 1L), levels(cut(numeric(0), b, include.lowest = TRUE, right = FALSE)))
  }
  df$bin <- cutb(df$signal, bins, breaks)
  # seit 1.7.0 im Kern (sl_ana_bins, core/slc_ind_ana.cpp): Kennzahlen je Bereich und aller Stichtage, Spread mit Welch-Test
  # bzw. bei step < horizon Newey-West (Bartlett, Lag ceiling(horizon / step) - 1; Hansen & Hodrick 1980, Newey & West
  # 1987, p aus der Normalverteilung), ppy aus den Handelstagen (sl_kal_ppy)
  # seit 1.7.0 (Regel 1 des Kerns) bei step < horizon Hansen-Hodrick-Gewichte (Gewicht 1 bis zum Lag), je Varianz
  # Rueckfall auf Bartlett, wenn sie nicht positiv ist; seit 1.7.1 (Regeln 4 und 8) Spread-Varianz aus den Tagesrenditen
  # (Kurse px der Handelstage, Stichtage t0) und Varianz eines Mittels relativ 0 -> se und t NA mit Warnung
  lv <- levels(df$bin)
  b <- .Call(C_sl_ana_bins, as.double(df$signal), as.double(df$forward), as.integer(df$bin), length(lv), horizon, step,
             as.numeric(d), as.double(px), as.integer(t0), NA_real_, 13L)
  for (i in seq_len(b$n_nan[1])) warning(simpleWarning("NaNs produced", quote(sqrt(.sa_lrv(z, z, L)/tab$n[r]^2))))
  if (b$n_nan[2] > 0) warning(simpleWarning("NaNs produced", quote(sqrt(.sa_lrv(z0, z0, L)/nrow(df)^2))))
  if (b$n_nan[3] > 0) warning(simpleWarning("NaNs produced", quote(sqrt(v))))
  if (b$n_nan[4] > 0) warning(chk_msg("c.sa_se_null", "signal_analysis", as.integer(b$n_nan[4])), call. = FALSE)
  k <- b$used; bt <- b$tab
  tab <- data.frame(bin = lv[k], from = bt[k, 1], to = bt[k, 2], n = bt[k, 3], mean = bt[k, 4], median = bt[k, 5],
                    win_rate = bt[k, 6], sd = bt[k, 7], t = bt[k, 8], annualized = bt[k, 9], se = bt[k, 10],
                    check.names = FALSE)                    # se seit 1.7.0
  ov <- stats::setNames(b$overall, c("n", "mean", "median", "win_rate", "sd", "t"))
  spread <- stats::setNames(b$spread, c("difference", "t", "p"))
  test <- unname(.SA_TEST[as.character(b$verfahren)])            # seit 1.7.0: gerechnetes Verfahren des Spreads
  fit <- NULL
  if (degree > 0 && length(unique(df$signal)) > degree + 1) {
    m <- .sl_poly_fit(df$signal, df$forward, degree)         # kleinste Quadrate, r^2 aus den Residuen
    # seit 1.7.0: ausfallende Terme mit Warnung und tatsaechlichem Grad (bis 1.6.6 still, degree nannte weiter d)
    if (m$degree < degree) warning(chk_msg("c.sa_polygrad", "signal_analysis", degree, m$degree), call. = FALSE)
    fit <- list(model = m[c("coefficients", "fitted", "degree", "basis")], r_squared = m$r_squared)
  }
  spl <- NULL
  if (splits > 1) {
    seg <- .dep_rv(11, numeric(0), c(nrow(df), splits), nrow(df) + 1)   # seit 1.7.0 im Kern (op 58 Art 11)
    if (seg[nrow(df) + 1] != 0) cut(seq_len(nrow(df)), splits, labels = FALSE)   # Fehler von cut wie bisher
    seg <- seg[seq_len(nrow(df))]
    spl <- .Call(C_sl_ana_group_mean, as.double(df$forward), as.integer(df$bin), length(lv), as.integer(seg),
                 as.integer(splits))$mean
    dimnames(spl) <- list(lv, vapply(seq_len(splits), function(k) paste(format(range(df$date[seg == k]), "%Y"), collapse = "-"), ""))
  }
  t2 <- NULL
  if (!is.null(s2)) {
    df$bin2 <- cutb(df$signal2, bins2, NULL)
    lv2 <- levels(df$bin2)
    gm <- .Call(C_sl_ana_group_mean, as.double(df$forward), as.integer(df$bin), length(lv), as.integer(df$bin2), length(lv2))
    t2 <- list(mean = structure(gm$mean, dimnames = list(lv, lv2)),
               n = structure(gm$n, dimnames = structure(list(lv, lv2), names = c("", "")), class = "table"))
  }
  structure(list(bins = tab, overall = ov, spread = spread, test = test, splits = spl, table2d = t2, fit = fit,
                 data = df, horizon = horizon, step = step, target = target,
                 signal_name = if (is.character(signal)) signal else "signal"), class = "SimLevSignalAnalysis")
}

#' @rdname signal_analysis
#' @param x Objekt der Klasse \code{SimLevSignalAnalysis}.
#' @param ... ungenutzt.
#' @export
print.SimLevSignalAnalysis <- function(x, ...) {
  cat(sprintf("Signal-Analyse: %s -> Rendite von '%s' \u00fcber %d Zeilen (%d Stichtage, Abstand %d)\n\n",
              x$signal_name, x$target, x$horizon, nrow(x$data), x$step))
  b <- x$bins
  print(data.frame(Bereich = b$bin, n = b$n, Mittel = sprintf("%.2f %%", 100 * b$mean), Median = sprintf("%.2f %%", 100 * b$median),
                   Treffer = sprintf("%.0f %%", 100 * b$win_rate), t = sprintf("%.2f", b$t),
                   `p. a.` = sprintf("%.1f %%", 100 * b$annualized), check.names = FALSE), row.names = FALSE)
  o <- x$overall
  cat(sprintf("\nAlle Stichtage: Mittel %.2f %%, Trefferquote %.0f %%\n", 100 * o["mean"], 100 * o["win_rate"]))
  # seit 1.7.0 mit dem Namen des gerechneten Tests (bis 1.6.6 immer "Welch-t")
  lab <- if (is.null(x$test)) "Welch-t" else .SA_TEST_TEXT[[x$test]]
  cat(sprintf("Oberster minus unterster Bereich: %+.2f %% (%s %.2f, p = %.3f)\n", 100 * x$spread["difference"],
              lab, x$spread["t"], x$spread["p"]))
  if (!is.null(x$fit)) cat(sprintf("Polynom-Gl\u00e4ttung: R^2 = %.3f\n", x$fit$r_squared))
  if (!is.null(x$splits)) { cat("\nMittelwerte je Zeitabschnitt (Stabilit\u00e4t)\n"); print(round(100 * x$splits, 2)) }
  if (!is.null(x$table2d)) { cat("\nMittelwerte je Bereich beider Signale\n"); print(round(100 * x$table2d$mean, 2)) }
  invisible(x)
}

#' @rdname signal_analysis
#' @export
plot.SimLevSignalAnalysis <- function(x, ...) {
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mfrow = c(1, 2), mar = c(4.4, 4.4, 2.6, 1), mgp = c(2.5, 0.6, 0), las = 1, cex.axis = 0.75)
  b <- x$bins
  se <- if (!is.null(b$se)) b$se else b$sd / sqrt(b$n)     # seit 1.7.0 Standardfehler des gerechneten Verfahrens
  yl <- range(100 * c(b$mean - 2 * se, b$mean + 2 * se, 0), finite = TRUE)   # seit 1.6.5: n = 1 ohne sd
  mids <- graphics::barplot(100 * b$mean, names.arg = seq_len(nrow(b)), col = "#2C6E9B", border = NA, ylim = yl,
                            xlab = "Signalbereich (niedrig -> hoch)", ylab = "Mittlere Vorw\u00e4rtsrendite (%)", main = "Je Signalbereich")
  graphics::arrows(mids, 100 * (b$mean - 2 * se), mids, 100 * (b$mean + 2 * se), angle = 90, code = 3, length = 0.03)
  graphics::abline(h = 100 * x$overall["mean"], lty = 2, col = "#B5562B")
  graphics::plot(x$data$signal, 100 * x$data$forward, pch = 16, cex = 0.4, col = grDevices::adjustcolor("#2C6E9B", 0.4),
                 xlab = x$signal_name, ylab = "Vorw\u00e4rtsrendite (%)", main = "Streudiagramm")
  if (!is.null(x$fit)) { o <- order(x$data$signal); graphics::lines(x$data$signal[o], 100 * x$fit$model$fitted[o], col = "#B5562B", lwd = 2) }
  graphics::abline(h = 0, col = "grey50", lty = 3)
  invisible(x)
}

# Verfahren des Spread-Tests (Code des Kerns sl_ana_bins) und Beschriftung im Druck (seit 1.7.0)
.SA_TEST <- c("0" = "keiner", "1" = "welch", "2" = "newey_west", "3" = "hansen_hodrick")
.SA_TEST_TEXT <- list(keiner = "t", welch = "Welch-t", newey_west = "t nach Newey-West",
                      hansen_hodrick = "t nach Hansen-Hodrick")

# Langfristige Kovarianz zweier Reihen mit Bartlett-Gewichten (seit 1.6.5):
# sum(a * b) + sum_l (1 - l / (L + 1)) * (sum(a_t b_{t-l}) + sum(b_t a_{t-l})); seit 1.7.0 im Kern (research_vec
# op 11, sl_num_lrv in core/slc_gnu_num.h), seq_len(L) prueft L wie bisher
.sa_lrv <- function(a, b, L) {
  invisible(seq_len(L))
  .research_vec(11L, c(a, b), c(length(a), L), 1L)
}

# uebrige Rechnungen von analysis_tests und optimize im Kern (seit 1.7.0, research_vec op 60; Arten in
# core/slk_iba_verteiler.h)
.oa_rv <- function(art, x, par, nout) .research_vec(60L, as.double(x), c(art, par), nout)
