# =============================================================================
#  idx_bonds.R  —  Synthetische Anleihe-, Geldmarkt- und gesicherte Reihen
# -----------------------------------------------------------------------------
#  index_bond()  Total-Return-Index einer Anleihe konstanter
#                            Laufzeit aus einer Renditereihe (Swinkels 2019):
#                            Kupon-Ertrag plus Kursaenderung durch
#                            Neubewertung (exakt) oder Duration/Konvexitaet
#  index_money_market()      Geldmarkt-Index aus einem Tageszins (Act/360)
#  index_currency_hedged()   waehrungsgesicherte Reihe: lokale Rendite plus
#                            Zinsdifferenz (gedeckte Zinsparitaet), minus Kosten
#
#  Alle Zinsen in Prozent p. a.; Eingaben als Spaltenname, Vektor, Skalar oder
#  data.frame(date, value) (Stufenfunktion), wie im restlichen Paket.
# =============================================================================

#' Eingaben der index_*-Bausteine pruefen (seit 1.6.4)
#'
#' data nur als Tabelle mit Spalte date; eine Zinsangabe als Spaltenname (numerische Spalte; eine
#' Spalte nur aus NA zaehlt als Zahlenspalte) oder als einzelne Zahl endlich, NULL fehlt; die uebrigen Formen
#' (Vektor der Laenge nrow(data), data.frame(date, value), benannter Vektor mit Datumsnamen) prueft .resolve_series.
#' @keywords internal
#' @noRd
# Tabellenangaben (z. B. data.frame(date, value)) ohne Faktorspalte
.no_factor_df <- function(x, fn) {
  if (is.data.frame(x)) for (k in names(x)) if (is.factor(x[[k]])) chk_stop("spalte_faktor", fn, k)
  invisible(x)
}
.idx_data <- function(data, fn) {
  chk_df(data, fn, "data")
  chk_cols(data, "date", fn)
  chk_col_nofactor(data, "date", fn)   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
  if (!nrow(data)) chk_stop("zeilen_keine", fn, "data")   # seit 1.6.4 Fehler (bis 1.6.3 R 100)
  # seit 1.6.5: Datum aufsteigend und ohne NA (bis 1.6.4 gingen negative Tageszahlen still in
  # Kupon- und Zinsanteil ein)
  d <- .to_date(data$date, "data$date")
  if (anyNA(d) || is.unsorted(d)) chk_stop("e3.datum", fn)
  invisible(data)
}

#' Stufentabelle (data.frame(date, Wert) oder benannter Vektor mit Datumsnamen), die erst nach dem ersten Datentag
#' beginnt: mit vorher = FALSE (so rufen alle Funktionen) ein Hinweis, mit vorher = TRUE eine Warnung; wie die
#' Zeilen davor gerechnet werden, entscheidet der Aufrufer (mit vorher = FALSE ohne Rueckwaertsfuellen).
#' Ungueltige Tabellen meldet danach .resolve_series wie bisher.
#' @keywords internal
#' @noRd
# seit 1.7.0 vorher = FALSE: Hinweis (kein Rueckwaertsfuellen, Ergebnis davor NA) statt Warnung
.step_start_warn <- function(x, data, fn, arg, vorher = TRUE) {
  first <- tryCatch({
    if (is.data.frame(x) && ncol(x) >= 2L) {
      dcol <- if ("date" %in% names(x)) "date" else names(x)[1]
      fd <- .to_date(x[[dcol]], "x")
      if (length(fd) && !anyNA(fd)) min(fd) else NULL
    } else if (is.numeric(x) && !is.null(names(x)) && length(x) >= 1L) {
      nd <- suppressWarnings(as.Date(names(x), optional = TRUE))
      if (!anyNA(nd)) min(nd) else NULL
    } else NULL
  }, error = function(e) NULL)
  if (is.null(first)) return(invisible(NULL))
  d <- tryCatch(.to_date(data$date, "x"), error = function(e) NULL)
  if (is.null(d) || all(is.na(d))) return(invisible(NULL))
  d0 <- min(d, na.rm = TRUE)
  if (first > d0) {
    if (vorher) warning(chk_msg("a.stufe_spaet", fn, arg, format(first), format(d0)), call. = FALSE)
    else message(chk_msg("kal.stufe_vor", fn, arg, format(first), format(d0)))
  }
  invisible(NULL)
}

# seit 1.7.0 (Lueckenregel): Indexreihe erst ab der ersten Zeile k0 mit allen Angaben (davor NA, Startwert in k0);
# rechne(z) rechnet auf den Zeilen z
.idx_ab <- function(n, k0, rechne) {
  if (is.na(k0)) return(rep(NA_real_, n))
  if (k0 == 1L) return(rechne(seq_len(n)))
  c(rep(NA_real_, k0 - 1L), rechne(k0:n))
}
.idx_rate <- function(x, data, fn, arg) {
  if (is.null(x)) chk_stop("fehlt", fn, arg)   # bis 1.6.3: NULL still als 0
  .no_factor_df(x, fn)
  chk_nofactor(x, fn, arg)
  if (is.character(x) && length(x) == 1L) {
    chk_name1(x, fn, arg)
    if (x %in% names(data)) {
      v <- data[[x]]
      if (is.factor(v)) chk_stop("spalte_faktor", fn, x)
      if (!(is.numeric(v) || (is.logical(v) && all(is.na(v)))))
        chk_stop("spalte_typ", fn, x, chk_msg("typ.numerisch"))
    }
  } else if (is.numeric(x) && length(x) == 1L && is.null(names(x)) && !is.data.frame(x)) {
    chk_num1(x, fn, arg)
  }
  invisible(x)
}

#' Anleihe-Index aus Renditen (konstante Laufzeit)
#'
#' Bildet einen Total-Return-Index einer Staatsanleihe mit konstanter
#' Restlaufzeit aus einer Renditereihe. An jedem Tag wird eine neue
#' Par-Anleihe (Kupon = Rendite des Vortags) gekauft und am Folgetag zur neuen
#' Rendite bewertet:
#' \deqn{r_t = P(y_t; c = y_{t-1}, M) - 1 + (1 + y_{t-1}/m)^{m\,\Delta t} - 1}
#' mit \eqn{m} = \code{coupon_frequency} und \eqn{\Delta t} = Kalendertage seit der Vorzeile / 365.25
#' (seit 1.7.0 Kupon geometrisch: bei unveraenderter Rendite waechst der Index mit der
#' effektiven Rendite der Anleihe, unabhaengig von der Zeilendichte; bis 1.6.6 linear
#' \eqn{y_{t-1}\,\Delta t}).
#' Mit \code{method = "duration"} wird die Kursaenderung ueber modifizierte
#' Duration und Konvexitaet angenaehert,
#' \eqn{-D\,\Delta y + \tfrac12 C\,\Delta y^2} (wie bei Swinkels 2019) mit \eqn{D} und \eqn{C} zur Rendite
#' des Vortags; \eqn{D} und
#' \eqn{C = 2 (a - n v^{n+1}) / (i m^2)} der Par-Anleihe (\eqn{v = 1/(1+i)},
#' \eqn{a = (1 - v^n)/i}) seit 1.6.4 geschlossen (nahe \eqn{i = 0} ueber die Reihe), bis
#' 1.6.3 ueber zentrale Differenzen.
#' Eine nicht ganzzahlige Kuponzahl \eqn{n = M m} geht unveraendert als
#' Exponent in Kurs, Duration und Konvexitaet ein (ohne Restperiode und Stueckzins).
#' Roll-down-Effekte entlang der Zinskurve und Kosten sind nicht enthalten.
#' Das Ergebnis kann als Kursspalte (Niveau) in [simulation()] oder
#' [bootstrap_config()] verwendet werden.
#'
#' @param data data.frame mit Spalte \code{date} (Date oder umwandelbar, eine
#'   Zeile je Tag des gewuenschten Index).
#' @param yield Rendite in Prozent p. a. (2.5 = 2,5 Prozent): Spaltenname, Vektor
#'   der Laenge \code{nrow(data)}, Skalar, \code{data.frame(date, value)}
#'   (z. B. Monatswerte, Stufenfunktion ab Datum) oder benannter Vektor mit
#'   Datumsnamen. Je Kuponperiode muss die Rendite groesser als -100 Prozent sein
#'   (\code{yield / coupon_frequency > -100}; seit 1.6.4 geprueft, bis dahin ergaben solche
#'   Werte still Inf, NaN oder Indexwerte mit wechselndem Vorzeichen).
#' @param maturity Konstante Restlaufzeit in Jahren (Standard 10; eine endliche Zahl > 0).
#' @param coupon_frequency Kupons je Jahr (eine endliche Zahl > 0; Standard 1 = jaehrlich wie
#'   Bundesanleihen; 2 = halbjaehrlich wie US-Treasuries).
#' @param method \code{"exact"} (Standard, Neubewertung) oder
#'   \code{"duration"} (Duration-/Konvexitaetsnaeherung).
#' @param start Startwert des Index in der ersten Zeile (Standard 100; > 0). Seit
#'   1.6.4 geprueft: \code{data} nur als data.frame mit Spalte \code{date} (mindestens eine
#'   Datenzeile; seit 1.6.4 ist 0 Zeilen ein Fehler), eine Spalte als Zinsangabe numerisch, eine Zahl endlich,
#'   \code{NULL} fehlt.
#' @return Numerischer Indexvektor (Niveau, Laenge \code{nrow(data)}) mit
#'   Attribut \code{duration} (modifizierte Duration der Par-Anleihe zur
#'   Rendite des jeweiligen Tages, in Jahren). Seit 1.6.4 geschlossen gerechnet,
#'   \eqn{D = -\mathrm{expm1}(-n \log(1 + i)) / (i m)} mit \eqn{i = y/m}, \eqn{n = M m}
#'   (bei \eqn{i = 0} die Laufzeit), auf alle Stellen genau; bis 1.6.3 ueber zentrale
#'   Differenzen (relativer Fehler bis etwa 2e-6 bei 30 Jahren).
#'   Seit 1.6.5 zusaetzlich Attribut \code{convexity} (Konvexitaet der Par-Anleihe
#'   zur Rendite des jeweiligen Tages, in Jahren^2), geschlossen
#'   \eqn{C = 2 (a - n v^{n+1}) / (i m^2)} mit \eqn{a = -\mathrm{expm1}(-n L) / i},
#'   \eqn{v^{n+1} = \exp(-(n+1) L)}, \eqn{L = \log(1 + i)}, fuer kleine
#'   \eqn{|i| (n + 1) < 0.05} ueber eine Reihe (wie beim Verfahren "duration").
#'   Seit 1.6.5 muss \code{date} ohne NA sein (sonst Fehler); seit 1.7.0 werden nicht aufsteigend sortierte Zeilen mit
#'   Hinweis sortiert (1.6.5 und 1.6.6: Fehler); der
#'   Kurs wird ueber \eqn{L} ohne Ausloeschung bei sehr kleinen Renditen gerechnet
#'   (Abzinsung \eqn{\exp(-n L)}, Rentenbarwert \eqn{-\mathrm{expm1}(-n L) / i};
#'   Aenderung in den letzten Stellen); eine Stufentabelle als \code{yield}, die erst
#'   nach dem ersten Datentag beginnt, ergibt einen Hinweis; davor ist der Index NA, er beginnt an der ersten
#'   Zeile mit Wert.
#' @references Swinkels, L. (2019), Treasury Bond Return Data Starting in
#'   1962, Data 4(3), 91.
#' @examples
#' set.seed(1)
#' d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = 400))
#' d$y10 <- 2 + cumsum(rnorm(400, 0, 0.03))
#' b <- index_bond(d, "y10", maturity = 10, coupon_frequency = 1)
#' tail(b, 1)
#' head(attr(b, "duration"), 3)
#' head(attr(b, "convexity"), 3)
#' b2 <- index_bond(d, "y10", method = "duration")
#' tail(b2, 1)
#' @seealso [index_money_market()], [index_currency_hedged()], [simulation()]
#' @export
index_bond <- function(data, yield, maturity = 10, coupon_frequency = 1, method = c("exact", "duration"),
                                   start = 100) {
  fn <- "index_bond"
  # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
  s <- .sl_sort_rows(data, fn)
  if (!is.null(s$o)) return(.sl_zurueck(index_bond(s$data, yield, maturity, coupon_frequency, method, start), s$o))
  .idx_data(data, fn)
  if (missing(yield)) chk_stop("fehlt", fn, "yield")
  .idx_rate(yield, data, fn, "yield")
  chk_num1(maturity, fn, "maturity", lo = 0, lo_open = TRUE)
  chk_num1(coupon_frequency, fn, "coupon_frequency", lo = 0, lo_open = TRUE)
  chk_num1(start, fn, "start", lo = 0, lo_open = TRUE)
  method <- .sl_arg(method, "index_bond")
  # seit 1.7.0 Lueckenregel: Rendite vor ihrem ersten Datum bzw. Wert NA (bis 1.6.6 der erste Wert, mit Warnung), in
  # Luecken der Vorwert (Spalte und Tabelle gleich); Index ab der ersten Zeile mit Rendite
  .step_start_warn(yield, data, fn, "yield", vorher = FALSE)
  y <- .resolve_series(yield, data, "yield", vorher = FALSE)
  d <- .to_date(data$date, "data$date")
  k0 <- which(!is.na(y))[1L]; n <- length(y)
  dur <- cvx <- rep(NA_real_, n)
  # seit 1.7.0 im Kern (sl_idx_bond, core/slc_idx_idx.cpp): Kurs exakt bzw. ueber Duration und Konvexitaet (seit 1.6.4
  # geschlossen), Kupon, Index, Duration und Konvexitaet je Tag
  out <- .idx_ab(n, k0, function(z0) {
    z <- .Call(C_sl_idx_bond, as.double(y[z0]), as.numeric(d[z0]), as.double(maturity), as.double(coupon_frequency),
               method == "exact", as.double(start))
    # seit 1.6.4: Renditen von -100 % je Kuponperiode oder weniger ergaben Inf/NaN bzw. Indexwerte mit
    # wechselndem Vorzeichen; Werte zwischen -100 % * coupon_frequency und 0 bleiben erlaubt
    if (z$bad > 0) chk_stop("ut1.rendite", fn)
    dur[z0] <<- z$duration; cvx[z0] <<- z$convexity
    z$index
  })
  attr(out, "duration") <- dur
  attr(out, "convexity") <- cvx   # seit 1.6.5: Konvexitaet je Tag
  out
}

#' Geldmarkt-Index aus einem Tageszins
#'
#' Bildet einen Geldmarkt- bzw. Tagesgeld-Index (Niveau) aus einem Zinssatz,
#' z. B. ESTR oder EFFR, als Kursspalte fuer [simulation()]:
#' \deqn{I_t = I_{t-1}\left(1 + \frac{i_{t-1} - s}{100}\cdot\frac{\Delta t}{B}\right)}
#' mit Zins \eqn{i} des Vortags, Abschlag \eqn{s} (z. B. Fondskosten),
#' Kalendertagen \eqn{\Delta t} seit der Vorzeile und Tagesbasis \eqn{B}
#' (Act/360).
#'
#' @param data data.frame mit Spalte \code{date} (eine Zeile je Indextag).
#' @param rate Zins in Prozent p. a. (3 = 3 Prozent): Spaltenname, Vektor der Laenge
#'   \code{nrow(data)}, Skalar, \code{data.frame(date, value)} (Stufenfunktion
#'   ab Datum) oder benannter Vektor mit Datumsnamen.
#' @param spread Abschlag in Prozent p. a. (Standard 0; endlich), auf derselben
#'   Tagesbasis wie der Zins.
#' @param basis Tagesbasis (Standard 360; ueblich 360 oder 365; > 0).
#' @param start Startwert des Index in der ersten Zeile (Standard 100; > 0). Seit
#'   1.6.4 geprueft: \code{data} nur als data.frame mit Spalte \code{date} (mindestens eine
#'   Datenzeile; seit 1.6.4 ist 0 Zeilen ein Fehler), eine Spalte als Zinsangabe numerisch, eine Zahl endlich,
#'   \code{NULL} fehlt.
#' @return Numerischer Indexvektor (Niveau, Laenge \code{nrow(data)}).
#'   Seit 1.6.5 muss \code{date} ohne NA sein (sonst Fehler); seit 1.7.0 werden nicht aufsteigend sortierte Zeilen mit
#'   Hinweis sortiert (1.6.5 und 1.6.6: Fehler); eine Stufentabelle als \code{rate}, die erst nach dem ersten Datentag beginnt, ergibt einen Hinweis; davor ist der Index NA, er beginnt an der ersten Zeile mit Wert.
#' @examples
#' d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = 730))
#' d$estr <- 3
#' mm <- index_money_market(d, "estr", spread = 0.1)
#' tail(mm, 1)
#' # Zinsstufen: 0 Prozent bis Ende 2020, danach 2 Prozent
#' mm2 <- index_money_market(d, c("2020-01-01" = 0, "2021-01-01" = 2))
#' mm2[c(366, 368, 730)]
#' @seealso [index_bond()], [index_currency_hedged()],
#'   [series_leverage()]
#' @export
index_money_market <- function(data, rate, spread = 0, basis = 360, start = 100) {
  fn <- "index_money_market"
  # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
  s <- .sl_sort_rows(data, fn)
  if (!is.null(s$o)) return(.sl_zurueck(index_money_market(s$data, rate, spread, basis, start), s$o))
  .idx_data(data, fn)
  if (missing(rate)) chk_stop("fehlt", fn, "rate")
  .idx_rate(rate, data, fn, "rate")
  chk_num1(spread, fn, "spread")
  chk_num1(basis, fn, "basis", lo = 0, lo_open = TRUE)
  chk_num1(start, fn, "start", lo = 0, lo_open = TRUE)
  # seit 1.7.0 Lueckenregel: Zins vor seinem ersten Datum bzw. Wert NA (bis 1.6.6 der erste Wert, mit Warnung); Index ab
  # der ersten Zeile mit Zins (davor NA)
  .step_start_warn(rate, data, fn, "rate", vorher = FALSE)
  i <- .resolve_series(rate, data, "rate", vorher = FALSE)
  d <- .to_date(data$date, "data$date")
  # seit 1.6.5: Zinsreihe ohne Luecken (als Spalte bis 1.6.4 still mit dem
  # Vorwert gefuellt, als Vektor NA bis zum Ende), Tagesfaktor > 0 (bis 1.6.4 negativer Index)
  raw <- if (is.character(rate) && length(rate) == 1L && rate %in% names(data)) data[[rate]] else i
  k0 <- which(!is.na(i))[1L]
  k <- which(is.na(raw) & seq_along(raw) >= (if (is.na(k0)) 1L else k0))
  if (length(k)) chk_stop("a.mm_luecke", fn, "rate", format(d[k[1L]]))
  # seit 1.7.0 im Kern (sl_idx_money_market, core/slc_idx_idx.cpp)
  .idx_ab(length(i), k0, function(z0) {
    z <- .Call(C_sl_idx_money_market, as.double(i[z0]), as.numeric(d[z0]), as.double(spread), as.double(basis),
               as.double(start))
    if (z$bad > 0) chk_stop("a.mm_faktor", fn, format(d[z0][z$bad]))
    z$index
  })
}

#' Waehrungsgesicherte Reihe
#'
#' Naeherung einer rollierend per Devisentermingeschaeft gesicherten Anlage:
#' Die Rendite in Lokalwaehrung plus die Zinsdifferenz zwischen Heimat- und
#' Fremdwaehrung (gedeckte Zinsparitaet), abzueglich Sicherungskosten:
#' \deqn{r^{h}_t = r^{lokal}_t + \frac{i^{heim}_{t-1} - i^{fremd}_{t-1}}{100}\cdot\frac{\Delta t}{B} - \frac{k}{100}\cdot\frac{\Delta t}{365}}
#' mit Zinsen des Vortags und Kalendertagen \eqn{\Delta t} seit der Vorzeile.
#' Effekte aus der Absicherung nur des Anfangswerts einer Rollperiode
#' (Restrisiko auf Kursgewinne) sind nicht enthalten.
#'
#' @param data data.frame mit Spalte \code{date}.
#' @param local Kursreihe in Lokalwaehrung (Niveau): Spaltenname in
#'   \code{data} oder numerischer Vektor der Laenge \code{nrow(data)};
#'   Luecken werden mit dem letzten Wert gefuellt.
#' @param domestic_rate,foreign_rate Zinsen der Heimat- bzw. Fremdwaehrung in
#'   Prozent p. a. (Spaltenname, Vektor, Skalar, \code{data.frame(date, value)}
#'   oder benannter Vektor mit Datumsnamen).
#' @param cost Sicherungskosten in Prozent p. a. (Standard 0; Tagesbasis 365; endlich).
#' @param basis Tagesbasis der Zinsdifferenz (Standard 360; > 0).
#' @param start Startwert; \code{NULL} (Standard) = erster Wert der lokalen
#'   Reihe; sonst > 0. \code{local} als Vektor muss die Laenge \code{nrow(data)}
#'   haben (seit 1.6.4; vorher wiederholte R einen kuerzeren Vektor).
#' @return Numerischer Indexvektor (Niveau, Laenge \code{nrow(data)}).
#'   Seit 1.6.5 muss \code{date} ohne NA sein (seit 1.7.0 werden nicht aufsteigend sortierte Zeilen mit Hinweis
#'   sortiert; 1.6.5 und 1.6.6: Fehler) und \code{local} (nach dem Fuellen) endliche Werte > 0 haben (sonst Fehler); eine Stufentabelle als Zins, die erst nach dem ersten Datentag beginnt, ergibt einen Hinweis; davor ist der Index NA, er beginnt an der ersten Zeile mit Wert.
#' @examples
#' set.seed(1)
#' d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = 730))
#' d$sp500 <- 100 * cumprod(1 + rnorm(730, 3e-4, 0.01))
#' # EUR-Anleger: Heimatzins 3, US-Zins 5, Kosten 0.1 (Prozent p. a.)
#' h <- index_currency_hedged(d, "sp500", domestic_rate = 3, foreign_rate = 5, cost = 0.1)
#' c(ungesichert = tail(d$sp500, 1), gesichert = tail(h, 1))
#' @seealso [index_money_market()], [series_convert_currency()], [simulation()]
#' @export
index_currency_hedged <- function(data, local, domestic_rate, foreign_rate, cost = 0, basis = 360, start = NULL) {
  fn <- "index_currency_hedged"
  # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
  s <- .sl_sort_rows(data, fn)
  if (!is.null(s$o)) return(.sl_zurueck(index_currency_hedged(s$data, local, domestic_rate, foreign_rate, cost, basis, start), s$o))
  .idx_data(data, fn)
  if (missing(local)) chk_stop("fehlt", fn, "local")
  if (missing(domestic_rate)) chk_stop("fehlt", fn, "domestic_rate")
  if (missing(foreign_rate)) chk_stop("fehlt", fn, "foreign_rate")
  # local: Spaltenname einer numerischen Spalte oder numerischer Vektor der Laenge nrow(data) (bis 1.6.3 wiederholte
  # R einen kuerzeren Vektor reihum)
  if (is.character(local)) {
    chk_name1(local, fn, "local")
    chk_cols(data, local, fn)
    .idx_rate(local, data, fn, "local")
  } else {
    chk_nofactor(local, fn, "local")
    if (!is.null(dim(local))) chk_stop("zahlen", fn, "local")
    chk_numvec(local, fn, "local")
    chk_len(local, nrow(data), fn, "local")
  }
  .idx_rate(domestic_rate, data, fn, "domestic_rate"); .idx_rate(foreign_rate, data, fn, "foreign_rate")
  chk_num1(cost, fn, "cost")
  chk_num1(basis, fn, "basis", lo = 0, lo_open = TRUE)
  chk_num1(start, fn, "start", lo = 0, lo_open = TRUE, null_ok = TRUE)
  x <- if (is.character(local)) as.numeric(data[[local]]) else as.numeric(local)
  x <- .fill_na(x, "locf", keep_leading = TRUE)   # seit 1.7.0 ohne Rueckwaertsfuellen
  # seit 1.6.5: Kurse endlich und > 0 (bis 1.6.4 still -Inf bzw. sinnlose Werte)
  bad <- which(!is.na(x) & (is.infinite(x) | x <= 0))
  if (length(bad)) chk_stop("a.werte_positiv", fn, "local", bad[1])
  # seit 1.7.0 Lueckenregel: Zinsen vor ihrem ersten Datum bzw. Wert NA (bis 1.6.6 der erste Wert, mit Warnung); Reihe
  # ab der ersten Zeile mit Kurs und beiden Zinsen (davor NA)
  .step_start_warn(domestic_rate, data, fn, "domestic_rate", vorher = FALSE)
  .step_start_warn(foreign_rate, data, fn, "foreign_rate", vorher = FALSE)
  id <- .resolve_series(domestic_rate, data, "domestic_rate", vorher = FALSE)
  ifr <- .resolve_series(foreign_rate, data, "foreign_rate", vorher = FALSE)
  d <- .to_date(data$date, "data$date")
  k0 <- which(!is.na(x) & !is.na(id) & !is.na(ifr))[1L]
  # seit 1.7.0 im Kern (sl_idx_hedged, core/slc_idx_idx.cpp); start NULL = erster Kurs
  .idx_ab(length(x), k0, function(z0)
    .Call(C_sl_idx_hedged, as.double(x[z0]), as.double(id[z0]), as.double(ifr[z0]), as.numeric(d[z0]), as.double(cost),
          as.double(basis), if (is.null(start)) NULL else as.double(start)))
}
