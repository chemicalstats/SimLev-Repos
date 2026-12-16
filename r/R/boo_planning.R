# =============================================================================
#  boo_planning.R  —  Renditeannahmen, Laender-Bootstrap und Zielplanung
# -----------------------------------------------------------------------------
#  bootstrap_pooled()     stationaerer Block-Bootstrap ueber mehrere Laender:
#                         je Block wird ein Land gezogen (Anarkulova,
#                         Cederburg & O'Doherty 2022); liefert Pfade fuer
#                         withdrawal_simulation()
#
# .Call-Huellen: src/b_gre.cpp (C_sl_ret_pooled, C_sl_ret_target); src/b_gzu.cpp (C_sl_pooled_draw), registriert in
#   src/init.cpp; Rechnung in slc_gre_ret.cpp, slc_gre_ret.h, slc_gzu_sample.cpp (Kopien von core/).
# =============================================================================


#' Laender-Bootstrap fuer lange Horizonte
#'
#' Stationaerer Block-Bootstrap ueber mehrere Laender: Jeder Block stammt aus
#' einem zufaellig gezogenen Land (Standard: gleich wahrscheinlich) und
#' beginnt an einer zufaelligen Stelle seiner Historie; Blockgrenzen sind
#' geometrisch verteilt (Politis & Romano 1994). Innerhalb eines Blocks
#' bleiben alle Spalten eines Landes gemeinsam (Aktien, Anleihen, Inflation).
#' So gehen auch Maerkte mit schlechten Phasen (Kriege, Hyperinflation,
#' lange Baissen) in die Planung ein - US-Daten allein ueberschaetzen
#' langfristige Renditen (Anarkulova, Cederburg & O'Doherty 2022).
#'
#' Die Kursreihen jedes Landes werden zuerst auf Periodenrenditen der
#' gewaehlten \code{frequency} verdichtet (Wert am letzten Datum jeder
#' Kalenderperiode; eine unvollstaendige letzte Periode zaehlt mit; nur
#' Perioden ohne fehlende Werte). Ein Block beginnt an einer zufaelligen
#' Periode und laeuft am Ende der Landeshistorie zyklisch am Anfang weiter.
#' Das Ergebnis ist ein \code{withdrawal_paths}-Objekt und kann direkt an
#' [withdrawal_simulation()], [withdrawal_max_rate()] oder
#' [withdrawal_perfect_rate()] uebergeben werden.
#'
#' @param datasets Benannte Liste von data.frames (Name = Land), jeweils mit
#'   Spalte \code{date} (Klasse Date oder umwandelbar), den Kursspalten aus
#'   \code{columns} (Total-Return-Niveaus, keine Renditen) und ggf. der
#'   Preisindex-Spalte aus \code{inflation}. Jedes Land braucht mindestens
#'   2 vollstaendige Periodenrenditen.
#'   Die Spalte \code{date} darf kein NA enthalten; unsortierte Zeilen werden (seit 1.7.0) mit Hinweis aufsteigend sortiert. Kurs- und Preisindex-Spalten sind Zahlenspalten.
#' @param columns Zeichenvektor der Kursspalten (in allen Laendern gleich benannt).
#' @param weights Vektor der Portfolio-Gewichte (>= 0) mit einem Eintrag je
#'   Spalte aus \code{columns}: benannt mit genau diesen Spaltennamen oder
#'   unbenannt in der Reihenfolge von \code{columns} (wird auf Summe 1
#'   normiert; Rebalancing auf die Gewichte in jeder Periode). \code{NULL}
#'   (Standard) = gleiche Gewichte. Die
#'   Portfoliorendite ist die Renditequelle fuer [withdrawal_simulation()].
#' @param inflation \code{NULL} (Standard; keine Inflation, Faktor 1) oder Name
#'   einer Preisindex-Spalte (Niveau, z. B. CPI), die in allen Laendern
#'   vorhanden ist. Sie wird im selben Block wie die Kurse gezogen.
#' @param frequency Periodenlaenge: \code{"year"} (Standard), \code{"quarter"}
#'   oder \code{"month"}.
#' @param n Anzahl simulierter Pfade (ganze Zahl >= 1, Standard 1000).
#'   Seit 1.6.4 hoechstens 10^8.
#' @param years Laenge jedes Pfads in Jahren (Standard 30); ergibt
#'   \code{years} x Perioden je Jahr (1, 4 bzw. 12) Perioden. Seit 1.6.4 eine ganze Zahl von 1 bis 100, auch bei
#'   \code{"quarter"} und \code{"month"} (vorher jede Zahl, die ganze Perioden ergab).
#' @param periods Seit 1.6.5: Pfadlaenge in Perioden der gewaehlten \code{frequency}
#'   (ganze Zahl von 1 bis 100 x Perioden je Jahr) statt \code{years}; erlaubt Laengen, die keine
#'   ganzen Jahre sind (z. B. 30 Monate). \code{years} muss dann beim Standard 30 bleiben, sonst
#'   Fehler. \code{NULL} (Standard) = \code{years} gilt.
#' @param L Mittlere Blocklaenge in Perioden der gewaehlten \code{frequency}
#'   (Blocklaenge = 1 + geometrisch verteilte Zahl mit Mittel \code{L} - 1).
#'   \code{NULL} (Standard) = 10 Jahre, also 10 Jahre, 40 Quartale bzw.
#'   120 Monate.
#'   Angegeben eine Zahl >= 1, seit 1.6.4 hoechstens 100 Jahre (100 Jahre, 400 Quartale bzw. 1200 Monate).
#' @param country_weights Numerischer Vektor der Ziehungswahrscheinlichkeiten
#'   je Land in der Reihenfolge von \code{datasets} (wird auf Summe 1
#'   normiert). \code{NULL} (Standard) = alle Laender gleich wahrscheinlich.
#'   Werte >= 0 mit Summe > 0; ein benannter Vektor wird den Laendern nach Namen zugeordnet.
#'   Gezogen wird je Block zuerst ein Land, dann eine Startzeile darin; ohne Angabe liefert daher ein
#'   Land mit kurzer Historie so viele Perioden wie eines mit langer. Anarkulova, Cederburg und
#'   O'Doherty ziehen aus allen Laender-Perioden (lange Historien zaehlen mehr); das bildet
#'   \code{country_weights} proportional zur Zahl der Perioden je Land nach.
#' @param target Optional Renditeannahmen in Prozent p. a. (geometrisch):
#'   Skalar fuer alle \code{columns} oder benannter Vektor je Spalte. Die
#'   Verschiebung wird fuer alle Laender gleich angewendet (wie [series_shift_return()]); seit 1.7.0
#'   so, dass die erwartete Log-Rendite der Ziehung das Ziel trifft (Mittel je Land, gewichtet mit den
#'   Ziehungswahrscheinlichkeiten der Laender; bis 1.6.6 das Mittel aller Zeilen, das bei ungleich langen
#'   Historien oder mit \code{country_weights} das Ziel verfehlte).
#'   \code{NULL} (Standard) = historische Renditen.
#'   Werte endlich und > -100; Namen nur aus \code{columns} (bzw. \code{inflation}).
#'   Benannt auch fuer die Spalte aus inflation (seit 1.6.4 dokumentiert).
#' @param seed Startwert der Ziehung (Standard \code{NULL}). Mit Startwert (ganze Zahl, \eqn{|seed| < 2^{53}}) ist das Ergebnis reproduzierbar und der
#'   Zufallszustand von SimLev bleibt unveraendert; mit \code{NULL} wird genau einmal ein
#'   Startwert aus dem Zufallszustand von SimLev gezogen (siehe [simlev_seed()]), wiederholte
#'   Aufrufe liefern dann verschiedene Ergebnisse. \code{set.seed()} wirkt nicht.
#' @return Objekt der Klasse \code{withdrawal_paths} (Liste) mit
#'   \code{returns} (Matrix Perioden x Pfade der Brutto-Portfoliorenditen),
#'   \code{inflation} (Matrix gleicher Form, Brutto-Inflation je Periode;
#'   ohne \code{inflation} ueberall 1), \code{frequency},
#'   \code{source = "pooled_bootstrap"}, \code{historical = FALSE},
#'   \code{cape}, \code{base_rate}, \code{start_dates}, \code{weights} (alle
#'   \code{NULL}) sowie den zusaetzlichen Elementen \code{assets} (benannte
#'   Liste der Brutto-Renditematrizen je Spalte aus \code{columns}),
#'   \code{countries} (Zeichenmatrix Perioden x Pfade: gezogenes Land) und
#'   \code{country_names}.
#' @seealso [withdrawal_simulation()], [withdrawal_max_rate()],
#'   [series_shift_return()], [portfolio_returns()]
#' @references Anarkulova, A., Cederburg, S. & O'Doherty, M. S. (2022), Stocks
#'   for the long run? Evidence from a broad sample of developed markets,
#'   Journal of Financial Economics 143(1), 409-433.
#' @examples
#' set.seed(1)
#' land <- function(mu) {
#'   d <- data.frame(date = seq.Date(as.Date("1950-12-31"), by = "year", length.out = 70))
#'   d$aktien <- 100 * cumprod(exp(rnorm(70, mu, 0.18)))
#'   d$anleihen <- 100 * cumprod(exp(rnorm(70, 0.02, 0.06)))
#'   d$cpi <- 100 * cumprod(exp(rnorm(70, 0.025, 0.02)))
#'   d
#' }
#' pb <- bootstrap_pooled(list(de = land(0.05), us = land(0.07)), c("aktien", "anleihen"),
#'                        weights = c(aktien = 0.6, anleihen = 0.4), inflation = "cpi",
#'                        n = 200, years = 30, L = 5, seed = 1)
#' dim(pb$returns)                 # 30 Jahre x 200 Pfade
#' table(pb$countries[, 1])        # Laender im ersten Pfad
#' ws <- withdrawal_simulation(pb, withdrawal_rule("constant", rate = 4))
#' mean(ws$paths$success)
#' @export
bootstrap_pooled <- function(datasets, columns, weights = NULL, inflation = NULL,
                             frequency = c("year", "quarter", "month"), n = 1000L, years = 30L, L = NULL,
                             country_weights = NULL, target = NULL, seed = NULL, periods = NULL) {
  fn <- "bootstrap_pooled"
  .e3_choice(frequency, c("year", "quarter", "month"), fn, "frequency")   # Pruefung (Meldung auswahl)
  frequency <- match.arg(frequency)
  if (!is.list(datasets) || is.data.frame(datasets) || is.null(names(datasets)) || any(names(datasets) == ""))
    chk_stop("ut2.datasets", fn)   # seit 1.6.4 auch ohne Liste bzw. als Tabelle
  # Eingaben vor der Rechnung pruefen (seit 1.6.4): je Land eine Tabelle mit date und den Spalten, Anzahlen,
  # Blocklaenge, Laendergewichte, Renditeannahmen
  .e3_names(columns, fn, "columns")
  chk_nofactor(inflation, fn, "inflation")
  chk_name1(inflation, fn, "inflation", null_ok = TRUE)
  for (k in names(datasets)) {
    df <- datasets[[k]]
    chk_df(df, fn, sprintf("datasets[['%s']]", k))
    miss <- setdiff(c("date", columns, inflation), names(df))
    if (length(miss)) chk_stop("e3.spalten_land", fn, paste0("'", miss, "'", collapse = ", "), k)
    for (cl in c(columns, inflation)) .e3_numcol(df, cl, fn)
    .e3_datecol(df, fn)
  }
  ppy <- .wd_ppy(frequency)
  chk_int1(n, fn, "n", lo = 1)
  chk_max(n, SL_MAX_N, fn, "n")        # seit 1.6.4
  # seit 1.6.4 ganze Jahre von 1 bis 100, auch bei frequency "quarter"/"month" (vorher
  # Baustein e3.jahre_perioden: jede Zahl > 0, die ganze Perioden ergab)
  chk_jahre(years, fn, "years")
  # seit 1.6.5: Pfadlaenge wahlweise in Perioden von frequency (periods; years dann nur 30)
  .chk_periods(years, periods, fn, ppy = ppy)
  chk_num1(L, fn, "L", lo = 1, null_ok = TRUE)
  if (!is.null(L)) chk_max(L, SL_MAX_JAHRE * ppy, fn, "L")   # seit 1.6.4 hoechstens 100 Jahre in Perioden
  if (!is.null(country_weights)) {
    nc0 <- length(datasets); cw0 <- country_weights
    if (!(is.numeric(cw0) && length(cw0) == nc0 && all(is.finite(cw0)) && all(cw0 >= 0) && sum(cw0) > 0))
      chk_stop("e3.gewichte", fn, "country_weights", sprintf("Land aus datasets (%d)", nc0))
    if (!is.null(names(cw0))) {                                   # benannt: nach den Namen der Laender (wie weights)
      if (anyDuplicated(names(cw0)) || !setequal(names(cw0), names(datasets)))
        chk_stop("e3.namen_passen", fn, "country_weights", "datasets")
      country_weights <- unname(cw0[names(datasets)])
    }
  }
  if (!is.null(target)) {
    if (!is.numeric(target) || !length(target)) chk_stop("zahlen", fn, "target")
    if (any(!is.finite(target) | target <= -100)) chk_stop("e3.werte_bereich", fn, "target", chk_range_text(lo = -100, lo_open = TRUE))
    tn <- names(target)
    if (if (is.null(tn)) length(target) != 1L else (anyDuplicated(tn) || !all(tn %in% c(columns, inflation)))) chk_stop("e3.ziel", fn)
  }
  if (!is.null(weights)) {
    if (!is.numeric(weights) || length(weights) != length(columns) || anyNA(weights) || any(weights < 0) || sum(weights) <= 0)
      chk_stop("e3.gewichte", fn, "weights", sprintf("Spalte aus columns (%d)", length(columns)))
    if (is.null(names(weights))) names(weights) <- columns
    else if (!setequal(names(weights), columns))
      chk_stop("rs.weights_namen", fn, paste(names(weights), collapse = ", "), paste(columns, collapse = ", "))
  }
  cols <- c(columns, inflation)
  G <- lapply(names(datasets), function(k) .period_gross(datasets[[k]], cols, frequency, fn, k))
  names(G) <- names(datasets)
  if (any(vapply(G, nrow, 0L) < 2)) chk_stop("rs.land_kurz", fn)
  Gall <- do.call(rbind, lapply(G, function(g) as.matrix(g[, cols, drop = FALSE])))   # alle Laender untereinander
  if (!is.null(target)) {
    tg <- if (length(target) == 1 && is.null(names(target))) stats::setNames(rep(target, length(columns)), columns) else target
    # seit 1.7.0 im Kern (sl_ret_target, Regel 1): Verschiebung um log1p(target / 100) / ppy - erwartete Log-Rendite der
    # Ziehung (Mittel je Land mit den Ziehungsgewichten der Laender; bis 1.6.6 Mittel aller Zeilen, das bei ungleich langen
    # Historien oder country_weights das Ziel verfehlte)
    for (k in names(tg)) Gall[, k] <- .Call(C_sl_ret_target, as.double(Gall[, k]), as.double(tg[[k]]), as.double(ppy),
                                            as.double(vapply(G, nrow, 0L)), if (!is.null(country_weights)) as.double(country_weights))
  }
  # seit 1.7.0 im Kern (boo_pooled_setup): L (Standard 10 ppy), Pfadlaenge, Laendergewichte / Summe
  nc <- length(G)
  lp <- .Call(C_boo_pooled_setup, as.double(country_weights), nc, years, ppy, periods %||% NaN, L %||% NaN, nc + 2L)
  L <- lp[1L]; nper <- as.integer(lp[2L]); cw <- lp[-(1:2)]
  S <- .sl_main_stream(seed, "bootstrap_pooled")                                    # Hauptstrom
  # seit 1.6.5 im Kern (sl_pooled_draw): je Pfad und Block Land (Gewichte cw), Laenge
  # 1 + rgeom(1 / L) und Startzeile, dieselben Zuege in derselben Reihenfolge wie bis 1.6.4 die Schleife hier (je Zug
  # ein Aufruf); Land und Zeile je Periode und Pfad als nper x n-Matrizen
  draw <- .sl_draw(C_sl_pooled_draw, S, as.double(vapply(G, nrow, 0L)), as.double(cw), as.double(L), as.double(nper),
                   as.double(n))
  off <- c(0L, cumsum(vapply(G, nrow, 0L)))[seq_len(nc)]
  # seit 1.7.0 im Kern (sl_ret_pooled): Zeile off[Land] + Zeile je Periode und Pfad, Mischung mit w / sum(w) (ohne
  # weights gleich) als Summe von links
  pm <- .Call(C_sl_ret_pooled, Gall, as.double(draw$c), as.double(draw$r), as.double(off),
              match(if (is.null(weights)) columns else names(weights), cols), if (!is.null(weights)) as.double(weights))
  A <- lapply(stats::setNames(seq_along(cols), cols), function(j) matrix(pm$A[, j], nper, n))
  Rp <- matrix(pm$Rp, nper, n)
  Inf_m <- if (!is.null(inflation)) A[[inflation]] else matrix(1, nper, n)
  structure(list(returns = Rp, inflation = Inf_m, cape = NULL, base_rate = NULL, frequency = frequency,
                 historical = FALSE, start_dates = NULL, weights = NULL, source = "pooled_bootstrap",
                 assets = A[columns], countries = matrix(names(datasets)[draw$c], nper),
                 country_names = names(datasets)),
            class = "withdrawal_paths")
}
