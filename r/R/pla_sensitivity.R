# =============================================================================
#  pla_sensitivity.R  —  Parameterstudien um simulation()
# -----------------------------------------------------------------------------
#  planning_lumpsum_vs_dca()           Einmalanlage gegen gestreckten Einstieg
#
# Diese Datei enthaelt:
#   .ls_summary()
#   print.SimLevLumpSum()
# =============================================================================



#' Einmalanlage gegen gestreckten Einstieg (Lump Sum vs. DCA)
#'
#' Vergleicht fuer rollierende Starttermine (jeweils am Monatsersten) die
#' sofortige Anlage eines Betrags mit einem Einstieg in \code{months} gleichen
#' Monatsraten. Verglichen wird das Vermoegen nach \code{horizon} Jahren.
#'
#' Die Einmalanlage wird ueber den ganzen Horizont mit [simulation()]
#' gerechnet, der gestreckte Einstieg ueber die \code{months} Monate der
#' Einstiegsphase (Sparplan). Danach wird das DCA-Depot fortgeschrieben:
#' \describe{
#'   \item{exakt}{Handelt die Strategie nach der Einstiegsphase nicht mehr
#'     (in der Einmalanlage bleibt die Stueckzahl jedes Assets bis zum
#'     Horizont gleich, z. B. Buy-and-Hold ohne Rebalancing, ohne Steuern),
#'     haelt auch das DCA-Depot seine Stueckzahlen: Endwert = Summe der
#'     Stueckzahlen am Ende der Einstiegsphase x Kurs am Horizont plus Cash.
#'     Jedes Asset behaelt so seine eigenen Gewichte.
#'     Gleich heisst: Abweichung hoechstens 1e-9 mal das Groessere aus 1 und
#'     der Stueckzahl am Ende der Einstiegsphase.}
#'   \item{Naeherung}{Sonst (Rebalancing, Signale, Steuern mit
#'     Vorabpauschale oder Kosten, die Stueck verkaufen) waechst das DCA-Depot
#'     mit dem zeitgewichteten Index der Einmalanlage ([result_index()]),
#'     als haette es ab dem Ende der Einstiegsphase deren Gewichte; mit
#'     Steuern (\code{tax = tax_profile()}) erscheint dazu eine Warnung.}
#' }
#' Welche Variante verwendet wurde, steht je Start in der Spalte
#' \code{exact}. Fuer Fonds-Wrapper (\code{asset_config(wrapper = )}) ist der Kurs der
#' Anteilswert aus [wrapper_nav()] im Fenster der Einmalanlage,
#' wie ihn \code{simulation()} rechnet.
#'
#' Mit \code{sim_args = list(liquidate = TRUE)} ohne Steuern, Ordergebuehr
#' und Spread kostet die Liquidation nichts; ihr Tag zaehlt dann nicht zur
#' Pruefung der Stueckzahlen, und das DCA-Depot wird exakt fortgeschrieben
#' (seit 1.7.0; bis 1.6.6 stets die Naeherung).
#'
#' Mit \code{liquidate = TRUE} und Kosten (Naeherung) liquidiert seit 1.7.0 nur die Einmalanlage am
#' Horizont; der Sparplan-Lauf liquidiert nicht schon am Ende der Einstiegsphase (bis 1.6.6 zaehlten
#' die Kosten der Liquidation fuer das DCA-Depot doppelt, einmal dort und einmal im Index der
#' Einmalanlage).
#'
#' Als Starttermine dienen alle Monatserste des Kalenders ab dem ersten
#' Datentag, nach denen noch \code{horizon} Jahre Daten folgen (seit 1.7.0;
#' bis 1.6.6 nur Monatserste, die als Zeile in \code{data} vorkommen, auf
#' Handelstagsdaten also nie im Januar oder Mai). Beide Laeufe beginnen am
#' ersten Handelstag ab dem Ersten (Zeile mit einem Kurs der Strategie, im
#' selben Monat); die Spalte \code{start} nennt den Monatsersten.
#'
#' @inheritParams sensitivity_grid
#' @param amount Anlagebetrag in Waehrungseinheiten (Standard 10000); bei DCA
#'   in \code{months} Raten von \code{amount / months} aufgeteilt.
#'   Seit 1.6.4 eine Zahl > 0.
#' @param months Anzahl Monatsraten des gestreckten Einstiegs (Standard 12).
#'   Seit 1.6.4 eine ganze Zahl >= 1.
#'   Seit 1.6.4 hoechstens 1200; seit 1.6.5 hoechstens 12 * \code{horizon}.
#' @param horizon Vergleichshorizont in Jahren ab Start (Standard 10).
#'   Seit 1.6.4 eine ganze Zahl >= 1.
#'   Seit 1.6.4 hoechstens 100.
#' @param step Jeder wievielte moegliche Starttermin verwendet wird (Standard
#'   1 = jeder Monat; 12 = jaehrlich).
#'   Seit 1.6.4 eine ganze Zahl >= 1.
#' @param sim_args Benannte Liste weiterer Argumente fuer \code{\link[=simulation]{simulation()}}
#'   (z. B. \code{tax = tax_profile()}): Argumente von \code{\link[=simulation]{simulation()}} ausser \code{data} und \code{strategy},
#'   also auch Bausteine (z. B. \code{dca = dca_plan(100, 1)}, \code{tax = tax_profile()}) und
#'   Pfade zu Parametern der Bausteine (\code{"dca.value"}, siehe
#'   \code{\link{sensitivity_grid}}). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B.
#'   \code{dca_value}) ergeben einen Fehler, der den Baustein nennt. \code{start_value} und \code{dca}
#'   (auch Pfade \code{"dca.*"} und die alten \code{dca_*}) setzt die Funktion selbst
#'   (in \code{sim_args} ein Fehler).
#' @param cash_rate Zins auf den noch nicht gezahlten Betrag des Sparplans
#'   in Prozent p. a. (seit 1.7.0; Prozent-Konvention wie in
#'   \code{simulation()}, Standard 0 = kein Zins). Der noch nicht angelegte
#'   Betrag waechst je Kalendertag mit (1 + cash_rate/100)^(1/365,25); die
#'   Zinsen werden mit der letzten Rate angelegt (danach ist alles angelegt
#'   wie bei der Einmalanlage), ohne Steuer. Zins auf Geld im Depot beider
#'   Laeufe: \code{sim_args = list(cash_rate = ...)}.
#' @param cores Anzahl Prozesse (Fork auf Unix, PSOCK auf Windows):
#'   \code{"auto"} (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl >= 1.
#'   Mit \code{"auto"} rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und waehlt
#'   dann die Zahl der Prozesse und der Kern-Threads je Prozess selbst (Planer, gleiche Regel in R,
#'   Python und Julia): hoechstens Zahl der freien Prozessoren (Prozessoren minus andere laufende Prozesse gleicher oder hoeherer Prioritaet), so
#'   viele, wie der freie Speicher traegt, und
#'   nur, wenn die Startkosten der Prozesse kleiner sind als der Gewinn (kleine Rechnungen bleiben bei
#'   einem Prozess; unter Windows immer einer). Ausgaben, Meldungen, Warnungen und Fehler der Einheiten
#'   erscheinen dabei wie mit \code{cores = 1}, in Einheitenreihenfolge.
#'   Eine feste Zahl ist seit 1.6.5 der Hoechstwert der automatischen Wahl: SimLev misst und plant wie mit
#'   \code{"auto"}, nimmt aber hoechstens so viele Prozesse (bis 1.6.4 immer so viele Prozesse ohne Messung);
#'   unter Windows rechnet eine feste Zahl wie bis 1.6.3 ueber einen PSOCK-Cluster; hoechstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten):
#'   mehr wird mit einem Hinweis begrenzt.
#'   In Julia erscheinen Ausgaben, die eigene Funktionen (etwa
#'   \code{metrics}) direkt mit \code{println} schreiben, bei mehreren Aufgaben in der Reihenfolge, in
#'   der die Einheiten fertig werden (in R und Python in Einheitenreihenfolge).
#'   Das Ergebnis haengt nicht von cores ab.
#'   Je paralleler Einheit rechnen die Kerne mit hoechstens Zahl der Prozessoren / Prozesse Threads (mindestens 1).
#' @return data.frame der Klasse \code{SimLevLumpSum} mit einer Zeile je
#'   Start: \code{start} (Datum), \code{lump_sum} und \code{dca}
#'   (Endvermoegen nach \code{horizon} Jahren in Waehrungseinheiten),
#'   \code{advantage} (Lump Sum / DCA - 1, als Anteil) und \code{exact}
#'   (logisch: DCA-Depot exakt ueber Stueckzahlen fortgeschrieben, siehe
#'   oben). Attribut
#'   \code{summary}: \code{win_rate} (Anteil der Starttermine mit Vorsprung
#'   der Einmalanlage), \code{mean_advantage}, \code{median_advantage},
#'   \code{mlsa} (mittlerer Vorsprung bei Gewinn) und \code{mlsd} (mittlerer
#'   Rueckstand bei Verlust), alle als Anteil; ein Start mit
#'   |\code{advantage}| hoechstens 1e-12 ist ein Gleichstand und zaehlt weder
#'   als Gewinn noch als Verlust (auch nicht in \code{win_rate}); Attribut \code{settings}.
#'
#' Warnungen und Hinweise der einzelnen Laeufe (z. B. von \code{simulation()}) erscheinen seit 1.7.0 nach der
#'   Studie je Text einmal, bei mehreren Laeufen mit der Anzahl (z. B. \dQuote{(3-mal)}); die Warnungen stehen
#'   zusaetzlich im Attribut \code{warnings} (data.frame mit \code{warning} und \code{count}; fehlt ohne
#'   Warnung).
#' @examples
#' set.seed(1); n <- 6 * 365
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n))
#' d$ETF <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' ld <- planning_lumpsum_vs_dca(d, create_strategy(ETF = asset_config("etf", "bnh")),
#'   amount = 12000, months = 12, horizon = 3, step = 6)
#' ld
#' attr(ld, "summary")
#' @seealso [simulation()], [sensitivity_grid()]
#' @export
planning_lumpsum_vs_dca <- function(data, strategy, amount = 10000, months = 12, horizon = 10, step = 1,
                           sim_args = list(), cores = "auto", cash_rate = 0) {
  own_cache <- .sim_study(); on.exit(.sim_study_end(own_cache), add = TRUE)   # Pruef-Cache je Studie (seit 1.5.1)
  fn <- "planning_lumpsum_vs_dca"
  .sens_check_sim(data, strategy)
  chk_num1(amount, fn, "amount", lo = 0, lo_open = TRUE)
  chk_int1(months, fn, "months")
  chk_int1(horizon, fn, "horizon")
  # seit 1.6.4 Obergrenzen: Laufzeiten bis 100 Jahre (months in Monaten)
  chk_max(months, SL_MAX_MONATE, fn, "months")
  chk_max(horizon, SL_MAX_JAHRE, fn, "horizon")
  # seit 1.6.5: Einstiegsphase hoechstens so lang wie der Horizont (bis 1.6.4 je Sprache ein anderer Rohfehler)
  if (months > 12 * horizon) chk_stop("b2b.months_horizont", fn, as.integer(months), as.integer(horizon))
  chk_int1(step, fn, "step")
  # seit 1.7.0: Zins auf den noch nicht gezahlten Betrag des Sparplans (Prozent p. a., Konvention wie simulation())
  if (is.null(cash_rate)) cash_rate <- 0
  chk_num1(cash_rate, fn, "cash_rate", lo = -100, lo_open = TRUE)
  if (cash_rate > 0 && cash_rate < 0.05)
    warning(chk_msg("e.prozent_anteil", fn, "cash_rate", format(cash_rate), format(cash_rate), format(cash_rate * 100)),
            call. = FALSE)
  cores <- .sens_check_common(fn, sim_args, cores, check_metrics = FALSE)
  nm <- names(sim_args) %||% character(0)
  own <- nm[nm %in% c("start_value", "dca", "dca_mode", "dca_value", "dca_span", "dca_unit", "dca_skip") | startsWith(nm, "dca.")]
  if (length(own)) chk_stop("rs.sim_args_eigen", fn, paste(own, collapse = ", "))
  sim_args <- .sim_args_set(list(), sim_args, "planning_lumpsum_vs_dca")
  chk_col_nofactor(data, "date", "planning_lumpsum_vs_dca")   # seit 1.6.4 (bis 1.6.3 still Text)
  data$date <- .to_date(data$date, "planning_lumpsum_vs_dca: data$date")
  data <- data[order(data$date), , drop = FALSE]
  d <- data$date
  if (!is.null(sim_args$tax))
    warning(chk_msg("b2b.m_planning_lumpsum_vs_dca"))
  wraps <- .strategy_wrappers(strategy)   # Fonds-Wrapper: Asset-Name ist keine Kursspalte (.strategy_columns)
  # seit 1.7.0: jeder Monatserste des Kalenders ist ein Starttermin; der Lauf beginnt am ersten Handelstag ab diesem
  # Tag im selben Monat (Zeile mit mindestens einem Kurs der Strategie). Bis 1.6.6 nur Monatserste, die eine
  # Datenzeile sind (auf Handelstagsdaten nie im Januar oder Mai; mit Zeilen ohne Kurs am Ersten ein Abbruch)
  # seit 1.6.5: ein Start zaehlt, wenn sein Fenster s + horizon Jahre - 1 Tag am
  # letzten Datentag endet (bis 1.6.4 ab max(d) gerechnet: genau horizon Jahre Daten ergaben "Historie zu kurz")
  last_ok <- seq.Date(max(d) + 1, by = paste0("-", horizon, " years"), length.out = 2)[2]
  kcols <- intersect(.strategy_columns(strategy), names(data))
  o <- .Call(C_pla_ls_start_dates,
             as.numeric(c(as.numeric(d), unlist(lapply(kcols, function(a) as.numeric(data[[a]])), use.names = FALSE))),
             length(d), length(kcols), as.numeric(last_ok), 2L * length(d) + 1L)
  starts <- structure(utils::head(o[-1L], o[1L]), class = "Date")
  s0 <- structure(utils::head(utils::tail(o, length(d)), o[1L]), class = "Date")
  if (!length(starts)) chk_stop("rs.horizont_kurz", fn)   # seit 1.6.4 vor seq() (vorher "wrong sign in 'by' argument")
  pick <- seq(1, length(starts), by = step)
  starts <- starts[pick]; s0 <- s0[pick]
  # seit 1.7.0: mit liquidate = TRUE exakt, wenn die Liquidation nichts kostet (ohne Steuer, Ordergebuehr und Spread):
  # der Tag der Liquidation zaehlt dann nicht zur Pruefung der Stueckzahlen (bis 1.6.6 stets die Naeherung)
  liq_frei <- isTRUE(sim_args$liquidate) && is.null(sim_args$tax) && is.null(sim_args$costs$order_fee) &&
    all(vapply(strategy, function(a) isTRUE(is.null(a$spread) || a$spread == 0), NA))
  # seit 1.6.5: gefuellte Kursspalten und Tageszahlen einmal vor den Starts (bis 1.6.4 je Start und Asset
  # bis zu dreimal ueber alle Zeilen); gleiche Werte
  dnum <- as.numeric(d)
  pfill <- lapply(stats::setNames(nm = setdiff(intersect(names(strategy), names(data)), wraps)),
                  function(a) .fill_na(as.numeric(data[[a]]), "locf"))
  rate_m <- .Call(C_pla_ratio, as.numeric(c(amount, months)), 0, 1L)   # amount / months (seit 1.7.0 im Kern, pla_ratio)
  run <- function(s, s1) {
    e <- seq.Date(s, by = paste(horizon, "years"), length.out = 2)[2] - 1
    e_dca <- seq.Date(s, by = paste(months, "months"), length.out = 2)[2] - 1
    w <- data[d >= s1 & d <= e, , drop = FALSE]
    ls <- .sim_call(w, strategy, c(list(start_value = amount), sim_args))
    wd <- data[d >= s1 & d <= e_dca, , drop = FALSE]
    dp <- dca_plan(value = rate_m, span = 1, unit = "month", skip = TRUE)
    # seit 1.7.0: das DCA-Depot liquidiert nie schon am Ende der Einstiegsphase (es wird bis zum Horizont
    # fortgeschrieben; in der Naeherung enthaelt der Index der Einmalanlage deren Liquidation am Horizont, die Kosten
    # zaehlten sonst doppelt)
    dargs <- if (isTRUE(sim_args$liquidate)) utils::modifyList(sim_args, list(liquidate = FALSE)) else sim_args
    dca <- .sim_call(wd, strategy, c(list(start_value = rate_m, dca = dp), dargs))
    if (cash_rate != 0) {
      # seit 1.7.0: Zinsen des noch nicht gezahlten Betrags (Kern pla_ls_open_interest), mit der letzten Rate angelegt
      dp$extra <- .Call(C_pla_ls_open_interest, as.numeric(c(amount, rate_m, dca$invested, as.numeric(dca$dates))),
                        length(dca$dates), cash_rate, months, 1L)
      dca <- .sim_call(wd, strategy, c(list(start_value = rate_m, dca = dp), dargs))
    }
    ix <- result_index(ls)
    k <- match(max(wd$date), ix$date)
    # Kurse der Assets an den Ergebnistagen (letzter Datenwert bis zum Tag), Stueck = Wert / Kurs
    assets <- names(dca$report)
    # Fonds-Wrapper: Kurs = Anteilswert im Fenster der Einmalanlage (wie in simulation() aus den inneren Spalten)
    navs <- lapply(stats::setNames(wraps, wraps), function(a)
      .wrapper_nav_calc(w, strategy[[a]][["wrapper"]], sim_args$splits, tag = sprintf("Wrapper '%s'", a),
                        who = sprintf("planning_lumpsum_vs_dca: Wrapper '%s'", a)))
    px <- function(a, dates) {
      if (a %in% wraps) {
        i <- findInterval(as.numeric(dates), as.numeric(navs[[a]]$date)); i[i == 0L] <- 1L
        return(navs[[a]]$nav[i])
      }
      v <- pfill[[a]] %||% .fill_na(as.numeric(data[[a]]), "locf"); v[findInterval(as.numeric(dates), dnum)] }
    rows <- if (liq_frei && nrow(ix) > k) k:(nrow(ix) - 1L) else k:nrow(ix)
    nd <- length(dca$worth)
    # seit 1.7.0 im Kern (pla_ls_dca_end): Stueckzahlen der Einmalanlage ab Zeile k konstant (u = worth / Kurs,
    # |u - u[1]| <= 1e-9 max(1, |u[1]|)), dann haelt das DCA-Depot seine Stueckzahlen (Summe ueber die Anlagen), sonst
    # letzter DCA-Wert mal Indexentwicklung der Einmalanlage ab Zeile k
    xs <- c(unlist(lapply(assets, function(a) c(ls$report[[a]]$worth[rows], px(a, ix$date[rows]))), use.names = FALSE),
            unlist(lapply(assets, function(a) c(dca$report[[a]]$worth[nd], px(a, dca$dates[nd]), px(a, ix$date[nrow(ix)]),
                                                dca$report[[a]]$money[nd])), use.names = FALSE),
            utils::tail(dca$worth, 1), ix$value[nrow(ix)], ix$value[k])
    # seit 1.7.0: Liquidation mit Kosten (nicht frei) stets ueber die Naeherung (die Stueckzahlen der Einmalanlage zeigen
    # die Kosten am Horizont nicht; der Sparplan-Lauf liquidiert nicht)
    o <- .Call(C_pla_ls_dca_end, as.numeric(xs), length(assets), length(rows), isTRUE(sim_args$liquidate) && !liq_frei,
               2L)
    c(lump_sum = utils::tail(ls$worth, 1), dca = o[2L], exact = o[1L] == 1)
  }
  # seit 1.7.0: Hinweise und Warnungen der Laeufe gesammelt, jeder Text einmal mit Anzahl (bis 1.6.6 verworfen)
  res <- .par_lapply(Map(c, starts, s0), function(s) .lauf_sammeln(run(s[1], s[2])), cores)
  ww <- .laeufe_ausgeben(res); res <- lapply(res, `[[`, "v")
  tab <- data.frame(start = starts, do.call(rbind, res))
  tab$exact <- as.logical(tab$exact)
  # lump_sum / dca - 1 im Kern (pla_ratio)
  tab$advantage <- .Call(C_pla_ratio, as.numeric(c(tab$lump_sum, tab$dca)), 1, nrow(tab))
  tab <- tab[c("start", "lump_sum", "dca", "advantage", "exact")]
  # seit 1.6.5: Fast-Gleichstand |advantage| <= 1e-12 (Regel .near_eq) zaehlt weder als
  # vorn noch als hinten (bis 1.6.4 entschied das Rundungsrauschen, z. B. bei months = 1); win_rate ueber "vorn"
  structure(tab, class = c("SimLevLumpSum", "data.frame"), summary = .ls_summary(tab$advantage),
            settings = list(amount = amount, months = months, horizon = horizon), warnings = ww)
}

# Kennzahlen von planning_lumpsum_vs_dca aus den Vorspruengen (seit 1.6.5 eigene Funktion: print rechnet
# sie aus den vorhandenen Zeilen, damit eine Teilmenge ihre eigenen Werte zeigt)
.ls_summary <- function(adv) {
  # seit 1.7.0 im Kern (kon_ls_summary; Gleichstand wie .near_eq mit 1e-12)
  o <- .Call(C_kon_ls_summary, as.numeric(adv), length(adv), 1e-12, 6L)
  if (o[6] != 0) stop(simpleError("missing value where TRUE/FALSE needed",
                                  if (o[6] == 1) quote(if (any(win)) mean(adv[win]) else NA_real_)
                                  else quote(if (any(lose)) mean(adv[lose]) else NA_real_)))
  c(win_rate = o[1], mean_advantage = o[2], median_advantage = o[3], mlsa = o[4], mlsd = o[5])
}

#' Methoden fuer Sensitivitaetstabellen und Lump Sum gegen DCA
#'
#' Ausgabe und Grafik der Tabellen von [sensitivity_rebalancing()],
#' [sensitivity_leverage()] (Klasse \code{SimLevSensitivity}) und
#' [planning_lumpsum_vs_dca()] (Klasse \code{SimLevLumpSum}); Beschreibung
#' auf der Hilfeseite \code{SimLevSensitivity-methods} (von Hand gepflegt).
#'
#' @param x Tabelle der Klasse \code{SimLevSensitivity} bzw. \code{SimLevLumpSum}.
#' @param metric Spalte der Tabelle, die \code{plot()} zeichnet (Standard \code{"cagr"}).
#' @param ... \code{plot()}: weitere Grafikargumente; \code{print()}: nicht verwendet.
#' @return Das Objekt (unsichtbar).
#' @name SimLevSensitivity-methods
#' @keywords internal
NULL

#' @rdname SimLevSensitivity-methods
#' @export
print.SimLevLumpSum <- function(x, ...) {
  # seit 1.6.5: Kennzahlen aus den vorhandenen Zeilen (bis 1.6.4 aus dem Attribut der ganzen Tabelle, auch
  # fuer x[1:3, ]); fuer das ungeteilte Ergebnis dieselben Werte
  s <- .ls_summary(x$advantage); st <- attr(x, "settings")
  # seit 1.6.5: Betrag unter 1 mit %.15g (bis 1.6.4 "0" fuer 0.5)
  amt <- if (st$amount < 1) sprintf("%.15g", st$amount) else formatC(st$amount, format = "f", digits = 0, big.mark = " ")
  cat(sprintf("Lump Sum vs. DCA: %d Starttermine, %s in %d Monatsraten, Horizont %g Jahre\n",
              nrow(x), amt, st$months, st$horizon))
  cat(sprintf("  Einmalanlage vorn:          %.1f %% der Starttermine\n", 100 * s["win_rate"]))
  cat(sprintf("  Vorsprung Mittel / Median:  %+.2f %% / %+.2f %%\n", 100 * s["mean_advantage"], 100 * s["median_advantage"]))
  cat(sprintf("  MLSA (wenn vorn):           %+.2f %%\n", 100 * s["mlsa"]))
  cat(sprintf("  MLSD (wenn hinten):         %+.2f %%\n", 100 * s["mlsd"]))
  invisible(x)
}
