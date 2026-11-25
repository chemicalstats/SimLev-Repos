# =============================================================================
#  sensitivity.R  —  Parameterstudien um simulation()
# -----------------------------------------------------------------------------
#  sensitivity_grid()         beliebige simulation()-Argumente im Raster
#  sensitivity_rebalancing()  Rebalancing-Frequenz, Versatz und Baender
#  planning_lumpsum_vs_dca()           Einmalanlage gegen gestreckten Einstieg
#  series_leverage()         Hebelreihe aus einem Index (MSCI-Formel)
#  sensitivity_leverage()     Kennzahlen ueber den Hebel, optimaler Hebel
# =============================================================================


# Einheitliche Eingabepruefung (seit 1.6.4): data und strategy, die an simulation() gehen, frueh mit den Meldungen
# von simulation() (sim_validate.R) pruefen; sim_args als Liste, metrics als Funktion, cores als ganze Zahl >= 1.
.sens_check_sim <- function(data, strategy) {
  if (!is.data.frame(data))
    stop(chk_msg("a.m_sim_check_inputs", chk_msg("tabelle.formen")))
  .e2_check_strategy(strategy)
  invisible(NULL)
}
# strategy wie simulation() (sim_validate.R): nicht leer, alle Assets benannt; gleiche Meldungen
.e2_check_strategy <- function(strategy) {
  if (length(strategy) == 0)
    stop(chk_msg("a.m_sim_check_inputs_2"))
  if (is.null(names(strategy)) || any(is.na(names(strategy)) | names(strategy) == ""))
    stop(chk_msg("a.m_sim_check_inputs_3"))
  invisible(NULL)
}
.sens_check_common <- function(fn, sim_args, cores, metrics = mean, check_metrics = TRUE) {
  if (!is.null(sim_args) && !is.list(sim_args)) chk_stop("liste", fn, "sim_args")
  if (check_metrics && !is.function(metrics)) chk_stop("e2.funktion", fn, "metrics")
  chk_cores(cores, fn)   # seit 1.6.4 hoechstens Zahl der Prozessoren, mit Hinweis; Ergebnis: cores
}
# Hebelreihe: data mit date und Indexspalte, Hebel, Zins, Kosten (series_leverage, sensitivity_leverage)
.lev_check <- function(fn, data, index, rate, expense, spread) {
  chk_df(data, fn, "data")
  chk_name1(index, fn, "index")
  chk_cols(data, c("date", index), fn)
  chk_col_nofactor(data, "date", fn)   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
  chk_col_nofactor(data, index, fn)
  chk_col_type(data, index, fn, "numerisch")
  if (is.numeric(rate) && length(rate) == 1L) chk_num1(rate, fn, "rate")
  else if (is.character(rate) && length(rate) == 1L && !is.na(rate) && rate %in% names(data)) {
    chk_col_nofactor(data, rate, fn); chk_col_type(data, rate, fn, "numerisch") }
  else chk_nofactor(rate, fn, "rate")
  chk_num1(expense, fn, "expense")
  chk_num1(spread, fn, "spread")
  # seit 1.6.5: Datum ohne NA und aufsteigend, Index nach dem Auffuellen endlich und > 0, Zinsreihe ohne
  # Luecke (bis 1.6.4 still NA, 0 bzw. negative Tagesabstaende; fuer Zinsreihen)
  if (nrow(data)) {
    dd <- .to_date(data$date, "data$date")
    if (anyNA(dd) || is.unsorted(dd)) chk_stop("e3.datum", fn)
    idx <- .fill_na(as.numeric(data[[index]]), "locf")
    bad <- which(!(is.finite(idx) & idx > 0))
    if (length(bad)) chk_stop("b2b.index_positiv", fn, index, bad[1])
    # seit 1.6.7 ohne Rueckwaertsfuellen: vor dem ersten Datum bzw. Wert des Zinses kein Wert (Reihe dort NA, Hinweis);
    # danach keine Luecke (bis 1.6.6 galt davor der erste Wert)
    rt <- .resolve_series(rate, data, "rate", vorher = FALSE)
    k0 <- which(!is.na(rt))[1L]
    if (is.na(k0)) chk_stop("a.mm_luecke", fn, "rate", format(dd[1L]))
    k <- which(is.na(rt) & seq_along(rt) > k0)
    if (length(k)) chk_stop("a.mm_luecke", fn, "rate", format(dd[k[1L]]))
    if (k0 > 1L) message(chk_msg("kal.stufe_vor", fn, "rate", format(dd[k0]), format(dd[1L])))
  }
  invisible(NULL)
}

# erste Zeile mit Zins (seit 1.6.7; davor rechnet die Hebelreihe nicht)
.lev_k0 <- function(data, rate) {
  k0 <- which(!is.na(.resolve_series(rate, data, "rate", vorher = FALSE)))[1L]
  if (is.na(k0)) 1L else k0
}

# Fehlgeschlagene Laeufe der Studien (seit 1.6.5): alle
# fehlgeschlagen = Fehler, sonst Warnung mit Anzahl und Meldungen (je Meldung mit Zahl der Laeufe, Form wie beim Fehler)
.sens_failed <- function(fn, err, n) {
  tab <- table(err)
  txt <- paste(sprintf("%s (%d x)", names(tab), as.integer(tab)), collapse = "; ")
  if (length(err) == n) chk_stop("b2b.alle_fehl", fn, n, txt)
  if (length(err)) warning(chk_msg("b2b.teil_fehl", fn, length(err), n, txt), call. = FALSE)
  invisible(NULL)
}

#' simulation() ueber ein Parameterraster
#'
#' Ruft [simulation()] fuer jede Kombination von \code{grid} auf denselben
#' Daten und derselben Strategie auf und sammelt die Kennzahlen in einem
#' data.frame (eine Zeile je Lauf). Grundlage der speziellen Studien in
#' diesem Abschnitt ([sensitivity_rebalancing()], [sensitivity_leverage()]).
#'
#' @param data,strategy Wie in [simulation()]: data.frame mit Spalte
#'   \code{date} und Kursspalten (Niveaus) bzw. Strategie aus
#'   [create_strategy()].
#' @param grid Benannte Liste von Argumentwerten fuer \code{\link[=simulation]{simulation()}}; alle
#'   Kombinationen werden gerechnet. Parameter der Bausteine werden mit Pfad
#'   \code{"<Baustein>.<Parameter>"} angesprochen, z. B.
#'   \code{list(rebalance.unit = c("month", "year"), rebalance.thresh = c(5, 10))},
#'   \code{"dca.value"}, \code{"tax.rate"}, \code{"tax.church_tax"}; Teilbausteine von
#'   \code{tax_profile()} mit drei Teilen (\code{"tax.income.marginal_rate"},
#'   \code{"tax.income.taxable_income"}, \code{"tax.harvest.day"}). Ein Pfad baut den
#'   Baustein fuer jeden Lauf neu: Grundwerte aus dem gleichnamigen Baustein in
#'   \code{sim_args} (ohne ihn die Standardwerte des Konstruktors, z. B.
#'   \code{dca_plan(value, span)} braucht dann beide Pfade); mehrere Pfade eines Bausteins
#'   gelten zusammen. Ohne Punkt sind es Argumente von \code{simulation()}
#'   (\code{start_value}, \code{risk_free}, \code{fractions}, \code{liquidate},
#'   \code{details} oder ein ganzer Baustein als Listen-Spalte). Unbekannte Pfade und die
#'   alten Einzelargumente (z. B. \code{balance_unit}) ergeben einen Fehler mit den
#'   moeglichen Bausteinen und Parametern. Alternativ ein data.frame mit einer Zeile je
#'   Lauf. Listen-Spalten (z. B. \code{splits.thresh}) sind erlaubt. \code{NA} laesst das
#'   Argument weg (Standardwert bzw. Wert aus \code{sim_args}).
#' @param sim_args Benannte Liste gemeinsamer Argumente fuer alle Laeufe
#'   (Standard \code{list()}); Werte aus \code{grid} haben Vorrang. Argumente von \code{\link[=simulation]{simulation()}} ausser \code{data} und \code{strategy},
#'   also auch Bausteine (z. B. \code{dca = dca_plan(100, 1)}, \code{tax = tax_profile()}) und
#'   Pfade zu Parametern der Bausteine (\code{"dca.value"}, siehe
#'   \code{\link{sensitivity_grid}}). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B.
#'   \code{dca_value}) ergeben einen Fehler, der den Baustein nennt.
#' @param metrics Funktion \code{SimLevResult -> benannter numerischer Vektor}
#'   (Standard [bootstrap_study_metrics()]).
#'   Seit 1.6.4 muessen die Namen der Kennzahlen eindeutig und nicht leer sein und duerfen keiner festen Spalte des
#'   Ergebnisses gleichen (sonst Fehler nach dem Rechnen).
#' @param cores Anzahl Prozesse (Fork auf Unix, PSOCK auf Windows):
#'   \code{"auto"} (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl >= 1.
#'   Mit \code{"auto"} rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und waehlt
#'   dann die Zahl der Prozesse und der Kern-Threads je Prozess selbst (Planer, gleiche Regel in R,
#'   Python und Julia): hoechstens Zahl der freien Prozessoren (Prozessoren minus andere laufende Prozesse gleicher oder hoeherer Prioritaet), so
#'   viele, wie der freie Speicher traegt, und
#'   nur, wenn die Startkosten der Prozesse kleiner sind als der Gewinn (kleine Rechnungen bleiben bei
#'   einem Prozess; unter Windows immer einer). Ausgaben, Meldungen, Warnungen und Fehler der Einheiten
#'   erscheinen dabei wie mit \code{cores = 1}, in Einheitenreihenfolge.
#'   Eine feste Zahl rechnet wie bis 1.6.3; hoechstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis
#'   begrenzt.
#'   Das Ergebnis haengt nicht von cores ab.
#'   Je paralleler Einheit rechnen die Kerne mit hoechstens Zahl der Prozessoren / Prozesse Threads (mindestens 1).
#' @param keep_results Logisch (Standard \code{FALSE}): Ergebnisse der Laeufe
#'   zusaetzlich als Attribut \code{results} zurueckgeben.
#' @return data.frame: Rasterspalten (Listen-Spalten als Text "a/b"), die
#'   Kennzahlen aus \code{metrics} (bei [bootstrap_study_metrics()] z. B. \code{cagr}
#'   als Anteil; mit Sparplan geldgewichtet, XIRR) und, falls ein Lauf
#'   fehlschlug, eine Spalte \code{error} (Fehlermeldung, Kennzahlen dann \code{NA}); schlagen alle Laeufe fehl,
#'   ein Fehler mit den Meldungen der Laeufe. Bei
#'   \code{keep_results = TRUE} Attribut \code{results} (Liste der
#'   \code{SimLevResult}).
#'
#' Warnungen und Hinweise der einzelnen Laeufe (z. B. von \code{simulation()}) erscheinen seit 1.7.0 nach der
#'   Studie je Text einmal, bei mehreren Laeufen mit der Anzahl (z. B. \dQuote{(3-mal)}); die Warnungen stehen
#'   zusaetzlich im Attribut \code{warnings} (data.frame mit \code{warning} und \code{count}; fehlt ohne
#'   Warnung).
#' @examples
#' set.seed(1)
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = 1500))
#' d$A <- 100 * cumprod(1 + rnorm(1500, 3e-4, 0.01)); d$B <- 100 * cumprod(1 + rnorm(1500, 1e-4, 0.004))
#' st <- create_strategy(A = asset_config("etf", "bnh", 0.6), B = asset_config("etf", "bnh", 0.4))
#' sensitivity_grid(d, st, list(rebalance.unit = c("month", "year")),
#'                  sim_args = list(rebalance = rebalance_plan(span = 1)))[, c("rebalance.unit", "cagr", "trades")]
#' sensitivity_grid(d, st, list(dca.value = c(100, 200), tax.rate = c(20, 26.375)),
#'                  sim_args = list(dca = dca_plan(50, 1), tax = tax_profile()))[, c("dca.value", "tax.rate", "cagr")]
#' @seealso [sensitivity_rebalancing()], [sensitivity_leverage()],
#'   [bootstrap_study_metrics()], [simulation()]
#' @export
sensitivity_grid <- function(data, strategy, grid, sim_args = list(), metrics = bootstrap_study_metrics,
                             keep_results = FALSE, cores = "auto") {
  own_cache <- .sim_study(); on.exit(.sim_study_end(own_cache), add = TRUE)   # Pruef-Cache je Studie (seit 1.5.1)
  .sens_check_sim(data, strategy)
  # grid: data.frame oder benannte Liste (vorher nannte R bei unbenannten Elementen "Var1")
  if (!is.data.frame(grid) && (!is.list(grid) || !length(grid) || is.null(names(grid)) || anyNA(names(grid)) ||
                               any(names(grid) == "")))
    chk_stop("e2.benannt", "sensitivity_grid", "grid")
  if (anyDuplicated(names(grid))) chk_stop("e2.doppelt", "sensitivity_grid", "grid")
  if (is.data.frame(grid)) for (k in names(grid)) chk_col_nofactor(grid, k, "sensitivity_grid")
  else for (k in names(grid)) if (is.factor(grid[[k]])) chk_stop("faktor", "sensitivity_grid", sprintf("grid$%s", k))
  cores <- .sens_check_common("sensitivity_grid", sim_args, cores, metrics)
  chk_bool1(keep_results, "sensitivity_grid", "keep_results")
  design <- if (is.data.frame(grid)) grid else expand.grid(grid, stringsAsFactors = FALSE, KEEP.OUT.ATTRS = FALSE)
  if (!nrow(design)) chk_stop("rs.raster_leer", "sensitivity_grid")
  .sim_check_names(names(design), "sensitivity_grid")   # Argumente von simulation() bzw. Pfade wie "dca.value"
  sim_args <- .sim_args_set(list(), sim_args, "sensitivity_grid")
  run <- function(i) {
    a <- lapply(design[i, , drop = FALSE], function(v) if (is.list(v)) v[[1]] else v)
    a <- a[!vapply(a, function(v) length(v) == 1L && is.atomic(v) && is.na(v), TRUE)]   # NA = Argument weglassen
    res <- tryCatch(.sim_call(data, strategy, .sim_args_set(sim_args, a, "sensitivity_grid")), error = function(e) e)
    if (inherits(res, "error")) return(list(m = NULL, err = conditionMessage(res), res = NULL))
    list(m = metrics(res), err = NA_character_, res = if (keep_results) res else NULL)
  }
  # seit 1.6.7: Hinweise und Warnungen der Laeufe gesammelt, jeder Text einmal mit Anzahl (bis 1.6.6 verworfen)
  out <- .par_lapply(seq_len(nrow(design)), function(i) .lauf_sammeln(run(i)), cores)
  ww <- .laeufe_ausgeben(out); out <- lapply(out, `[[`, "v")
  okm <- Filter(Negate(is.null), lapply(out, `[[`, "m"))
  if (!length(okm)) .sens_failed("sensitivity_grid", vapply(out, `[[`, "", "err"), length(out))   # Fehler (Tabelle seit 1.6.5)
  # seit 1.6.4 (wie bootstrap_study): Namen der Kennzahlen eindeutig, nicht leer und keine
  # Spalte des Rasters bzw. error; geprueft nach dem Rechnen, bei jedem cores gleich
  for (m in okm) chk_kennzahlen(names(m), length(m), c(names(design), "error"), "sensitivity_grid")
  mnames <- names(okm[[1]])
  M <- t(vapply(out, function(o) if (is.null(o$m)) rep(NA_real_, length(mnames)) else o$m[mnames], numeric(length(mnames))))
  if (length(mnames) == 1) M <- t(M)
  colnames(M) <- mnames
  disp <- design
  for (k in names(disp)) if (is.list(disp[[k]])) disp[[k]] <- vapply(disp[[k]], function(v) paste(v, collapse = "/"), "")
  tab <- data.frame(disp, M, error = vapply(out, `[[`, "", "err"), check.names = FALSE, stringsAsFactors = FALSE)
  if (all(is.na(tab$error))) tab$error <- NULL
  if (keep_results) attr(tab, "results") <- lapply(out, `[[`, "res")
  attr(tab, "warnings") <- ww
  tab
}

#' Rebalancing-Sensitivitaet
#'
#' Vergleicht Rebalancing-Frequenzen, Versatz vor dem Periodenende und
#' Toleranzbaender (absolut oder relativ) fuer eine Strategie, wie die
#' Rebalancing-Sensitivity von testfol.io. Jede Kombination aus
#' \code{frequencies}, \code{offsets} und \code{bands} wird mit [simulation()]
#' (\code{rebalance = rebalance_plan(...)}) gerechnet. Baender werden an den
#' Kalenderterminen der jeweiligen Frequenz geprueft. Termine an Tagen ohne
#' Handel (bei Handelstagsdaten z. B. Wochenenden) gelten wie in [simulation()]
#' am naechsten Handelstag (am Monatsende am vorigen); handelt eine Anlage am
#' Termin nicht, handelt sie an ihrem naechsten eigenen Handelstag.
#'
#' @inheritParams sensitivity_grid
#' @param frequencies Benannte Liste von \code{c(unit, span)} mit
#'   \code{unit} "month", "quarter" oder "year" und \code{span} = Anzahl
#'   Einheiten zwischen den Terminen (\code{unit} und
#'   \code{span} von \code{\link{rebalance_plan}()}). Standard: monatlich,
#'   zweimonatlich, quartalsweise, viermonatlich, halbjaehrlich, jaehrlich
#'   (Namen monthly, bimonthly, quarterly, four_monthly, semiannual, yearly).
#' @param offsets Numerischer Vektor: Kalendertage vor dem Ende des Monats,
#'   Dreimonatsblocks bzw. Jahres, in dem der Termin liegt (0 = letzter Tag;
#'   \code{rebalance_plan(anchor = "end", days = offset + 1)}).
#'   \code{NULL} (Standard) rebalanciert am Periodenanfang.
#' @param bands Toleranzbaender in Prozent (5 = 5 Prozent); \code{NA} (Standard) =
#'   an jedem Termin rebalancieren. Mehrere Werte, auch gemischt mit \code{NA},
#'   sind moeglich.
#' @param band_type "absolute" (Standard; Prozentpunkte Abweichung vom
#'   Zielgewicht) oder "relative" (Prozent des Zielgewichts), siehe
#'   \code{thresh_type} von \code{\link{rebalance_plan}()}.
#' @param include_none Logisch (Standard \code{TRUE}): zusaetzlich einen Lauf
#'   ohne Rebalancing (Zeile \code{frequency = "none"}).
#' @param sim_args Benannte Liste gemeinsamer Argumente fuer alle Laeufe
#'   (Standard \code{list()}): Argumente von \code{\link[=simulation]{simulation()}} ausser \code{data} und \code{strategy},
#'   also auch Bausteine (z. B. \code{dca = dca_plan(100, 1)}, \code{tax = tax_profile()}) und
#'   Pfade zu Parametern der Bausteine (\code{"dca.value"}, siehe
#'   \code{\link{sensitivity_grid}}). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B.
#'   \code{dca_value}) ergeben einen Fehler, der den Baustein nennt. Ein \code{rebalance = rebalance_plan(...)} in
#'   \code{sim_args} liefert die Grundwerte (z. B. \code{start}, \code{event_col}); Frequenz,
#'   Versatz und Band setzt die Funktion je Lauf ueber die Pfade \code{"rebalance.unit"},
#'   \code{"rebalance.span"}, \code{"rebalance.anchor"}, \code{"rebalance.days"},
#'   \code{"rebalance.thresh"} und \code{"rebalance.thresh_type"}; der Lauf ohne Rebalancing
#'   setzt \code{rebalance = NULL}.
#' @return data.frame der Klasse \code{SimLevSensitivity} mit den Spalten
#'   \code{frequency}, \code{offset}, \code{band}, \code{band_type} und den
#'   Kennzahlen aus \code{metrics}; fehlgeschlagene Laeufe fehlen. Attribut
#'   \code{kind = "rebalancing"}. Ausgabe und Grafik ueber \code{print()} und
#'   \code{plot()}. Mit Sparplan (\code{sim_args}) ist \code{cagr}
#'   geldgewichtet (XIRR); \code{print()} weist darauf hin.
#'
#' Warnungen und Hinweise der einzelnen Laeufe (z. B. von \code{simulation()}) erscheinen seit 1.7.0 nach der
#'   Studie je Text einmal, bei mehreren Laeufen mit der Anzahl (z. B. \dQuote{(3-mal)}); die Warnungen stehen
#'   zusaetzlich im Attribut \code{warnings} (data.frame mit \code{warning} und \code{count}; fehlt ohne
#'   Warnung).
#' @examples
#' set.seed(1)
#' d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = 1500))
#' d$A <- 100 * cumprod(1 + rnorm(1500, 3e-4, 0.01)); d$B <- 100 * cumprod(1 + rnorm(1500, 1e-4, 0.004))
#' st <- create_strategy(A = asset_config("etf", "bnh", 0.6), B = asset_config("etf", "bnh", 0.4))
#' sensitivity_rebalancing(d, st,
#'   frequencies = list(monthly = c("month", 1), yearly = c("year", 1)), bands = c(NA, 5))
#' sensitivity_rebalancing(d, st, frequencies = list(quarterly = c("quarter", 1)),
#'   offsets = c(0, 5), include_none = FALSE)
#' @seealso [sensitivity_grid()], [simulation()]
#' @export
sensitivity_rebalancing <- function(data, strategy,
                                    frequencies = list(monthly = c("month", 1), bimonthly = c("month", 2),
                                                       quarterly = c("quarter", 1), four_monthly = c("month", 4),
                                                       semiannual = c("month", 6), yearly = c("year", 1)),
                                    offsets = NULL, bands = NA, band_type = c("absolute", "relative"),
                                    include_none = TRUE, sim_args = list(), metrics = bootstrap_study_metrics, cores = "auto") {
  own_cache <- .sim_study(); on.exit(.sim_study_end(own_cache), add = TRUE)   # Pruef-Cache je Studie (seit 1.5.1)
  .e5_choice(band_type, c("absolute", "relative"), "sensitivity_rebalancing", "band_type")   # seit 1.6.4 Pruefung vor match.arg (Meldung auswahl)
  band_type <- match.arg(band_type)
  fn <- "sensitivity_rebalancing"
  .sens_check_sim(data, strategy)
  if (!is.list(frequencies) || !length(frequencies) || is.null(names(frequencies)) || anyNA(names(frequencies)) ||
      any(names(frequencies) == ""))
    chk_stop("e2.benannt", fn, "frequencies")
  for (k in names(frequencies)) if (length(frequencies[[k]]) != 2L) chk_stop("e2.frequenz", fn, k)
  # seit 1.6.5: Einheit und Abstand vorab (bis 1.6.4 fehlten solche Laeufe still bzw.
  # R warnte "NAs introduced by coercion", Python und Julia brachen mit Rohfehler ab)
  for (k in names(frequencies)) {
    u <- frequencies[[k]][[1]]; sp <- suppressWarnings(as.numeric(frequencies[[k]][[2]]))
    uok <- is.character(u) && length(u) == 1L && !is.na(u) && u %in% c("month", "quarter", "year")
    hi <- if (uok) .blk_span_max(u) else 2147483647
    if (!uok || length(sp) != 1L || !is.finite(sp) || sp != trunc(sp) || sp < 1 || sp > hi)
      chk_stop("b2b.frequenz_wert", fn, k, chk_fmt(hi))
  }
  if (!is.null(offsets) && !(is.numeric(offsets) && length(offsets) >= 1L && all(is.finite(offsets)) &&
                             all(offsets == trunc(offsets)) && all(offsets >= 0)))
    chk_stop("ganz_vektor", fn, "offsets", chk_range_text(lo = 0))
  if (!((is.numeric(bands) || (is.logical(bands) && all(is.na(bands)))) && length(bands) >= 1L &&
        all(is.na(bands) | (is.finite(bands) & bands >= 0))))
    chk_stop("e2.zahlen_na", fn, "bands", chk_range_text(lo = 0))
  chk_bool1(include_none, fn, "include_none")
  cores <- .sens_check_common(fn, sim_args, cores, metrics)
  sim_args <- .sim_args_set(list(), sim_args, "sensitivity_rebalancing")
  rows <- list()
  for (fn in names(frequencies)) {
    f <- frequencies[[fn]]
    for (off in (if (is.null(offsets)) NA else offsets)) for (b in bands) {
      # Rebalancing ueber Pfade: weitere Angaben eines rebalance_plan() aus sim_args bleiben erhalten
      a <- list(rebalance.unit = f[[1]], rebalance.span = as.numeric(f[[2]]), rebalance.thresh_type = band_type)
      if (!is.na(off)) { a$rebalance.anchor <- "end"; a$rebalance.days <- off + 1 }
      if (!is.na(b)) a$rebalance.thresh <- b
      rows[[length(rows) + 1L]] <- list(label = data.frame(frequency = fn, offset = off, band = b, band_type = band_type),
                                         args = a)
    }
  }
  if (include_none) rows[[length(rows) + 1L]] <- list(label = data.frame(frequency = "none", offset = NA, band = NA, band_type = NA),
                                                      args = list(rebalance = NULL))
  run <- function(i) {
    res <- tryCatch(.sim_call(data, strategy, .sim_args_set(sim_args, rows[[i]]$args, "sensitivity_rebalancing")),
                    error = function(e) e)
    if (inherits(res, "error")) return(conditionMessage(res))
    metrics(res)
  }
  out <- .par_lapply(seq_along(rows), function(i) .lauf_sammeln(run(i)), cores)   # seit 1.6.7 gesammelt
  ww <- .laeufe_ausgeben(out); out <- lapply(out, `[[`, "v")
  ok <- !vapply(out, is.character, TRUE)
  # seit 1.6.5 (b): einzelne fehlgeschlagene Laeufe mit Warnung (bis 1.6.4 fehlten sie still)
  .sens_failed("sensitivity_rebalancing", unlist(out[!ok]), length(out))
  # seit 1.6.4: Namen der Kennzahlen eindeutig, nicht leer und keine feste Spalte
  for (m in out[ok]) chk_kennzahlen(names(m), length(m), c("frequency", "offset", "band", "band_type"),
                                    "sensitivity_rebalancing")
  M <- do.call(rbind, out[ok])
  tab <- data.frame(do.call(rbind, lapply(rows[ok], `[[`, "label")), M, check.names = FALSE, stringsAsFactors = FALSE)
  rownames(tab) <- NULL
  class(tab) <- c("SimLevSensitivity", "data.frame")
  attr(tab, "kind") <- "rebalancing"
  attr(tab, "warnings") <- ww
  tab
}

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
#'     Jedes Asset behaelt so seine eigenen Gewichte.}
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
#' @param months Anzahl Monatsraten des gestreckten Einstiegs (Standard 12).
#'   Seit 1.6.4 hoechstens 1200.
#' @param horizon Vergleichshorizont in Jahren ab Start (Standard 10).
#'   Seit 1.6.4 hoechstens 100.
#' @param step Jeder wievielte moegliche Starttermin verwendet wird (Standard
#'   1 = jeder Monat; 12 = jaehrlich).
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
#' @return data.frame der Klasse \code{SimLevLumpSum} mit einer Zeile je
#'   Start: \code{start} (Datum), \code{lump_sum} und \code{dca}
#'   (Endvermoegen nach \code{horizon} Jahren in Waehrungseinheiten),
#'   \code{advantage} (Lump Sum / DCA - 1, als Anteil) und \code{exact}
#'   (logisch: DCA-Depot exakt ueber Stueckzahlen fortgeschrieben, siehe
#'   oben). Attribut
#'   \code{summary}: \code{win_rate} (Anteil der Starttermine mit Vorsprung
#'   der Einmalanlage), \code{mean_advantage}, \code{median_advantage},
#'   \code{mlsa} (mittlerer Vorsprung bei Gewinn) und \code{mlsd} (mittlerer
#'   Rueckstand bei Verlust), alle als Anteil; Attribut \code{settings}.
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
  # seit 1.6.7: Zins auf den noch nicht gezahlten Betrag des Sparplans (Prozent p. a., Konvention wie simulation())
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
  # seit 1.6.7: jeder Monatserste des Kalenders ist ein Starttermin; der Lauf beginnt am ersten Handelstag ab diesem
  # Tag im selben Monat (Zeile mit mindestens einem Kurs der Strategie). Bis 1.6.6 nur Monatserste, die eine
  # Datenzeile sind (auf Handelstagsdaten nie im Januar oder Mai; mit Zeilen ohne Kurs am Ersten ein Abbruch)
  # seit 1.6.5: ein Start zaehlt, wenn sein Fenster s + horizon Jahre - 1 Tag am
  # letzten Datentag endet (bis 1.6.4 ab max(d) gerechnet: genau horizon Jahre Daten ergaben "Historie zu kurz")
  last_ok <- seq.Date(max(d) + 1, by = paste0("-", horizon, " years"), length.out = 2)[2]
  kcols <- intersect(.strategy_columns(strategy), names(data))
  o <- .of_rv(13, c(as.numeric(d), unlist(lapply(kcols, function(a) as.numeric(data[[a]])), use.names = FALSE)),
              c(length(d), length(kcols), as.numeric(last_ok)), 2L * length(d) + 1L)
  starts <- structure(utils::head(o[-1L], o[1L]), class = "Date")
  s0 <- structure(utils::head(utils::tail(o, length(d)), o[1L]), class = "Date")
  if (!length(starts)) chk_stop("rs.horizont_kurz", fn)   # seit 1.6.4 vor seq() (vorher "wrong sign in 'by' argument")
  pick <- seq(1, length(starts), by = step)
  starts <- starts[pick]; s0 <- s0[pick]
  # seit 1.6.7: mit liquidate = TRUE exakt, wenn die Liquidation nichts kostet (ohne Steuer, Ordergebuehr und Spread):
  # der Tag der Liquidation zaehlt dann nicht zur Pruefung der Stueckzahlen (bis 1.6.6 stets die Naeherung)
  liq_frei <- isTRUE(sim_args$liquidate) && is.null(sim_args$tax) && is.null(sim_args$costs$order_fee) &&
    all(vapply(strategy, function(a) isTRUE(is.null(a$spread) || a$spread == 0), NA))
  # seit 1.6.5: gefuellte Kursspalten und Tageszahlen einmal vor den Starts (bis 1.6.4 je Start und Asset
  # bis zu dreimal ueber alle Zeilen); gleiche Werte
  dnum <- as.numeric(d)
  pfill <- lapply(stats::setNames(nm = setdiff(intersect(names(strategy), names(data)), wraps)),
                  function(a) .fill_na(as.numeric(data[[a]]), "locf"))
  rate_m <- .of_rv(10, c(amount, months), 0, 1L)   # amount / months (seit 1.6.7 im Kern, research_vec op 61 Art 10)
  run <- function(s, s1) {
    e <- seq.Date(s, by = paste(horizon, "years"), length.out = 2)[2] - 1
    e_dca <- seq.Date(s, by = paste(months, "months"), length.out = 2)[2] - 1
    w <- data[d >= s1 & d <= e, , drop = FALSE]
    ls <- .sim_call(w, strategy, c(list(start_value = amount), sim_args))
    wd <- data[d >= s1 & d <= e_dca, , drop = FALSE]
    dp <- dca_plan(value = rate_m, span = 1, unit = "month", skip = TRUE)
    # seit 1.6.7: das DCA-Depot liquidiert nie schon am Ende der Einstiegsphase (es wird bis zum Horizont
    # fortgeschrieben; in der Naeherung enthaelt der Index der Einmalanlage deren Liquidation am Horizont, die Kosten
    # zaehlten sonst doppelt)
    dargs <- if (isTRUE(sim_args$liquidate)) utils::modifyList(sim_args, list(liquidate = FALSE)) else sim_args
    dca <- .sim_call(wd, strategy, c(list(start_value = rate_m, dca = dp), dargs))
    if (cash_rate != 0) {
      # seit 1.6.7: Zinsen des noch nicht gezahlten Betrags (Kern op 61 Art 12), mit der letzten Rate angelegt
      dp$extra <- .of_rv(12, c(amount, rate_m, dca$invested, as.numeric(dca$dates)),
                         c(length(dca$dates), cash_rate, months), 1L)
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
    # seit 1.6.7 im Kern (research_vec op 61 Art 9): Stueckzahlen der Einmalanlage ab Zeile k konstant (u = worth / Kurs,
    # |u - u[1]| <= 1e-9 max(1, |u[1]|)), dann haelt das DCA-Depot seine Stueckzahlen (Summe ueber die Anlagen), sonst
    # letzter DCA-Wert mal Indexentwicklung der Einmalanlage ab Zeile k
    xs <- c(unlist(lapply(assets, function(a) c(ls$report[[a]]$worth[rows], px(a, ix$date[rows]))), use.names = FALSE),
            unlist(lapply(assets, function(a) c(dca$report[[a]]$worth[nd], px(a, dca$dates[nd]), px(a, ix$date[nrow(ix)]),
                                                dca$report[[a]]$money[nd])), use.names = FALSE),
            utils::tail(dca$worth, 1), ix$value[nrow(ix)], ix$value[k])
    # seit 1.6.7: Liquidation mit Kosten (nicht frei) stets ueber die Naeherung (die Stueckzahlen der Einmalanlage zeigen
    # die Kosten am Horizont nicht; der Sparplan-Lauf liquidiert nicht)
    o <- .of_rv(9, xs, c(length(assets), length(rows), isTRUE(sim_args$liquidate) && !liq_frei), 2L)
    c(lump_sum = utils::tail(ls$worth, 1), dca = o[2L], exact = o[1L] == 1)
  }
  # seit 1.6.7: Hinweise und Warnungen der Laeufe gesammelt, jeder Text einmal mit Anzahl (bis 1.6.6 verworfen)
  res <- .par_lapply(Map(c, starts, s0), function(s) .lauf_sammeln(run(s[1], s[2])), cores)
  ww <- .laeufe_ausgeben(res); res <- lapply(res, `[[`, "v")
  tab <- data.frame(start = starts, do.call(rbind, res))
  tab$exact <- as.logical(tab$exact)
  tab$advantage <- .of_rv(10, c(tab$lump_sum, tab$dca), 1, nrow(tab))   # lump_sum / dca - 1 im Kern (op 61 Art 10)
  tab <- tab[c("start", "lump_sum", "dca", "advantage", "exact")]
  # seit 1.6.5: Fast-Gleichstand |advantage| <= 1e-12 (Regel .near_eq) zaehlt weder als
  # vorn noch als hinten (bis 1.6.4 entschied das Rundungsrauschen, z. B. bei months = 1); win_rate ueber "vorn"
  structure(tab, class = c("SimLevLumpSum", "data.frame"), summary = .ls_summary(tab$advantage),
            settings = list(amount = amount, months = months, horizon = horizon), warnings = ww)
}

# Kennzahlen von planning_lumpsum_vs_dca aus den Vorspruengen (seit 1.6.5 eigene Funktion: print rechnet
# sie aus den vorhandenen Zeilen, damit eine Teilmenge ihre eigenen Werte zeigt)
.ls_summary <- function(adv) {
  # seit 1.6.7 im Kern (research_vec op 40; Gleichstand wie .near_eq mit 1e-12)
  o <- .research_vec(40L, adv, c(length(adv), 1e-12), 6L)
  if (o[6] != 0) stop(simpleError("missing value where TRUE/FALSE needed",
                                  if (o[6] == 1) quote(if (any(win)) mean(adv[win]) else NA_real_)
                                  else quote(if (any(lose)) mean(adv[lose]) else NA_real_)))
  c(win_rate = o[1], mean_advantage = o[2], median_advantage = o[3], mlsa = o[4], mlsd = o[5])
}

# Bester Hebel (seit 1.6.7 im Kern, research_vec op 61 Art 7): which.max (0 = kein Wert) und 1 = mehrere Werte
# gleichauf mit dem besten (Regel .near_eq, NA zaehlt nicht)
.lev_best <- function(v) .of_rv(7, v, 1e-12, 2L)

# Vergleich mit Toleranz (seit 1.6.5): a und b gelten als gleich, wenn
# |a - b| <= 1e-12 * max(1, |a|, |b|) (relativ 1e-12, fuer Werte unter 1 absolut 1e-12); NA ergibt NA
# (seit 1.6.7 im Kern, core/slc_num.h sl_near_eq3 ueber research_vec op 39: TRUE, FALSE oder NA wie bisher)
.near_eq <- function(a, b, tol = 1e-12) {
  o <- as.logical(.research_vec(39L, c(a, b), c(6, length(a), length(b), tol), .num_n(a, b)))
  if (length(a) == length(o) && !is.null(at <- attributes(a))) attributes(o) <- at
  o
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

#' Gehebelte Reihe aus einem Index erzeugen
#'
#' Bildet eine taeglich zurueckgesetzte Hebelreihe (Niveau) nach der
#' MSCI-Formel plus Fondskosten (wie die Ticker-Parameter L, E, SP und FR bei
#' testfol.io):
#' \deqn{r = L x + (1 - L) i T/360 - TER\cdot T/365 - s\cdot m(L) T/360}
#' mit Indexrendite \eqn{x}, Kalendertagen \eqn{T} seit der Vorzeile,
#' \eqn{m(L) = \max(L-1, 0) + \max(-L, 0)} und \eqn{i}, \eqn{TER}, \eqn{s}
#' als Anteil (Prozentangabe / 100); der Zins gilt fuer den Tag der Rendite.
#' Das Ergebnis kann als Kursspalte in [simulation()] dienen; fuer die
#' Anpassung an ein echtes Produkt siehe [backcast_fit()].
#'
#' @param data data.frame mit Spalte \code{date} und der Indexspalte.
#'   Seit 1.6.4 mindestens eine Datenzeile (vorher ergab R bei 0 Zeilen still 100).
#' @param index Spaltenname des Index (Niveau, nicht Rendite; Luecken werden
#'   mit dem letzten Wert gefuellt). Seit 1.7.0 rechnet die Reihe nur an den
#'   Handelstagen des Index (Attribut \code{filled} der Spalte bzw. Regel
#'   \code{auto} der Indikatoren): an Tagen ohne Handel steht der Vorwert,
#'   Zins und Kosten laufen ueber die Kalendertage seit dem letzten
#'   Handelstag. [sensitivity_leverage()] uebergibt diese Handelstage als
#'   \code{filled} an [simulation()]; ein Knock-out aendert den Kalender nicht.
#' @param leverage Hebel L als Zahl (Standard 2; negativ fuer Short).
#' @param rate Finanzierungszins in Prozent p. a. (Standard 0): Skalar,
#'   Spaltenname, Vektor der Laenge \code{nrow(data)},
#'   \code{data.frame(date, value)} oder benannter Vektor mit Datumsnamen.
#'   Seit 1.7.0 gilt der Zins erst ab seinem ersten Datum bzw. Wert (kein Rueckwaertsfuellen, Hinweis): davor
#'   ist die Reihe NA, der Startwert steht in der ersten Zeile mit Zins; bis 1.6.6 galt davor der erste Wert.
#' @param expense TER in Prozent p. a. (Standard 0).
#' @param spread Spread auf den finanzierten bzw. leerverkauften Anteil
#'   \eqn{m(L)} in Prozent p. a. (Standard 0).
#' @param start Startwert der Reihe in der ersten Zeile (Standard 100).
#' @return Numerischer Vektor (Niveau, Laenge \code{nrow(data)}); faellt eine
#'   Tagesrendite auf -100 Prozent oder darunter, bleibt die Reihe ab dort bei 0.
#' @examples
#' set.seed(1)
#' x <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = 1500))
#' x$idx <- 100 * cumprod(1 + rnorm(1500, 3e-4, 0.01))
#' x$zins <- 2                                    # Prozent p. a.
#' x$l2 <- series_leverage(x, "idx", leverage = 2, rate = "zins", expense = 0.6, spread = 0.3)
#' x$short <- series_leverage(x, "idx", leverage = -1, rate = "zins", expense = 0.6)
#' tail(x, 2)
#' @seealso [sensitivity_leverage()], [backcast_fit()], [bootstrap_config()]
#' @export
series_leverage <- function(data, index, leverage = 2, rate = 0, expense = 0, spread = 0, start = 100) {
  fn <- "series_leverage"
  # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
  s <- .sl_sort_rows(data, fn)
  if (!is.null(s$o)) return(.sl_zurueck(series_leverage(s$data, index, leverage, rate, expense, spread, start), s$o))
  .lev_check("series_leverage", data, index, rate, expense, spread)   # seit 1.6.4
  if (!nrow(data)) chk_stop("zeilen_keine", "series_leverage", "data")   # seit 1.6.4 (bis 1.6.3 R 100)
  chk_num1(leverage, "series_leverage", "leverage")
  chk_num1(start, "series_leverage", "start", lo = 0, lo_open = TRUE)
  .lev_reihe(data, index, leverage, rate, expense, spread, start, .lev_handel("series_leverage", data, index))
}

# Handelstage des Index (seit 1.6.7): Attribut filled der Spalte bzw. Regel auto der Indikatoren (Hinweise wie dort)
.lev_handel <- function(fn, data, index)
  as.logical(.ind_spalte_maske(fn, index, as.numeric(data[[index]]), data, as.numeric(.to_date(data$date, "data$date")),
                               "auto")$mask)

# Hebelreihe im Kern (sl_idx_leverage, core/slc_idx.cpp): Luecken des Index per LOCF, Tagesrendite, Knock-out; seit
# 1.6.7 nur an den Handelstagen hd des Index (dazwischen der Vorwert, Kosten ueber die Kalendertage seit dem letzten)
.lev_reihe <- function(data, index, leverage, rate, expense, spread, start, hd) {
  d <- as.numeric(.to_date(data$date, "data$date"))
  # seit 1.6.7 ohne Rueckwaertsfuellen: Reihe erst ab der ersten Zeile mit Zins (davor NA, Startwert dort)
  rt <- .resolve_series(rate, data, "rate", vorher = FALSE)
  x <- as.numeric(data[[index]])
  .idx_ab(length(rt), which(!is.na(rt))[1L], function(z)
    .Call(C_sl_idx_leverage, x[z], d[z], as.double(rt[z]), hd[z], as.double(leverage), as.double(expense),
          as.double(spread), as.double(start)))
}

#' Kennzahlen ueber den Hebel
#'
#' Erzeugt fuer jeden Hebel eine Reihe mit [series_leverage()], simuliert
#' sie als Buy-and-Hold (oder mit einer eigenen Strategie fuer das Asset
#' \code{"LEV"}) und bestimmt den Hebel mit der hoechsten CAGR bzw. Sharpe
#' Ratio, wie die LETF-Analyse von testfol.io. An [simulation()] wird ein
#' data.frame mit den Spalten \code{date} und \code{LEV} uebergeben.
#'
#' @inheritParams series_leverage
#' @param leverages Numerischer Vektor der zu pruefenden Hebel (Standard
#'   \code{seq(0.5, 4, by = 0.25)}).
#' @param strategy Optional Strategie mit dem Asset \code{"LEV"}; \code{NULL}
#'   (Standard) = Buy-and-Hold-ETF mit 30 Prozent Teilfreistellung
#'   (\code{asset_config("etf", "bnh", partial_exemption = 30)}).
#' @inheritParams sensitivity_grid
#' @param sim_args Benannte Liste gemeinsamer Argumente fuer alle Laeufe
#'   (Standard \code{list()}): Argumente von \code{\link[=simulation]{simulation()}} ausser \code{data} und \code{strategy},
#'   also auch Bausteine (z. B. \code{dca = dca_plan(100, 1)}, \code{tax = tax_profile()}) und
#'   Pfade zu Parametern der Bausteine (\code{"dca.value"}, siehe
#'   \code{\link{sensitivity_grid}}). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B.
#'   \code{dca_value}) ergeben einen Fehler, der den Baustein nennt.
#' @return data.frame der Klasse \code{SimLevSensitivity} mit \code{leverage}
#'   und den Kennzahlen aus \code{metrics} (fehlgeschlagene Laeufe fehlen);
#'   Attribut \code{optimal} (benannter Vektor \code{cagr}, \code{sharpe}:
#'   Hebel mit maximaler CAGR bzw. Sharpe Ratio; seit 1.6.4 NA ohne diese Kennzahl bzw. ohne Wert) und \code{kind = "leverage"}.
#'   Mit Sparplan (\code{sim_args}) ist \code{cagr} geldgewichtet (XIRR).
#'   Ausgabe und Grafik ueber \code{print()} und \code{plot()}.
#'
#' Seit 1.7.0: Faellt eine Tagesrendite der Hebelreihe auf -100 % oder darunter (Knock-out), bleibt
#' die Reihe danach bei 0. Die Spalte \code{knockout} ist dann wahr, \code{cagr} ist -1 (statt einer
#' Rechnung mit dem Rest 1e-8), es erscheint eine Warnung, und der Hebel kann nicht optimal sein.
#' Der Sharpe-optimale Hebel liegt bei taeglich zurueckgesetztem Hebel rechnerisch am Rand des
#' Rasters: Mittel und Schwankung der Tagesrendite wachsen etwa linear mit dem Hebel L, die Sharpe
#' Ratio ist naeherungsweise a + b / L mit b proportional zu Zins minus TER minus risikolosem Zins
#' und damit monoton in L (b > 0: kleinster Hebel, etwa mit \code{rate = 3} und ohne risikolosen
#' Zins; b < 0: groesster Hebel, etwa mit \code{expense = 0.5}; b = 0: alle gleichauf, \code{NA}).
#' Liegt er am Rand, erscheint ein Hinweis.
#'
#' Warnungen und Hinweise der einzelnen Laeufe (z. B. von \code{simulation()}) erscheinen seit 1.7.0 nach der
#'   Studie je Text einmal, bei mehreren Laeufen mit der Anzahl (z. B. \dQuote{(3-mal)}); die Warnungen stehen
#'   zusaetzlich im Attribut \code{warnings} (data.frame mit \code{warning} und \code{count}; fehlt ohne
#'   Warnung).
#' @examples
#' set.seed(1)
#' x <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = 1500))
#' x$idx <- 100 * cumprod(1 + rnorm(1500, 3e-4, 0.01))
#' lv <- sensitivity_leverage(x, "idx", leverages = c(1, 1.5, 2, 3), rate = 2, expense = 0.5)
#' lv
#' attr(lv, "optimal")
#' @seealso [series_leverage()], [sensitivity_grid()], [simulation()]
#' @export
sensitivity_leverage <- function(data, index, leverages = seq(0.5, 4, by = 0.25), rate = 0, expense = 0,
                                 spread = 0, strategy = NULL, sim_args = list(), metrics = bootstrap_study_metrics, cores = "auto") {
  own_cache <- .sim_study(); on.exit(.sim_study_end(own_cache), add = TRUE)   # Pruef-Cache je Studie (seit 1.5.1)
  fn <- "sensitivity_leverage"
  data <- .sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
  .lev_check(fn, data, index, rate, expense, spread)   # seit 1.6.4
  if (!(is.numeric(leverages) && length(leverages) >= 1L && all(is.finite(leverages))))
    chk_stop("e2.zahlen_endlich", fn, "leverages")
  if (!is.null(strategy)) {
    .sens_check_sim(data, strategy)
    # seit 1.6.5: die Strategie muss das Asset LEV (die Hebelreihe) enthalten (bis 1.6.4 scheiterten alle
    # Laeufe still)
    if (!"LEV" %in% names(strategy)) chk_stop("b2b.lev_asset", fn)
  }
  # seit 1.6.5: alle Spalten von data gehen mit an simulation() (Signal- und
  # Ereignisspalten einer eigenen Strategie); eine Spalte LEV in data ist deshalb ein Fehler
  if ("LEV" %in% names(data)) chk_stop("b2b.lev_spalte", fn)
  cores <- .sens_check_common(fn, sim_args, cores, metrics)
  strategy <- strategy %||% create_strategy(LEV = asset_config("etf", "bnh", partial_exemption = 30))
  sim_args <- .sim_args_set(list(), sim_args, "sensitivity_leverage")
  dd <- .to_date(data$date, "data$date"); extra <- setdiff(names(data), "date")
  # seit 1.6.7: die Hebelreihe traegt die Handelstage des Index (Attribut filled an simulation(); ein Knock-out aendert
  # den Kalender nicht), Eintraege von filled fuer die uebrigen Spalten bleiben
  hd <- if (nrow(data)) .lev_handel(fn, data, index) else logical(0)
  fm <- attr(data, "filled")
  fl <- data.frame(LEV = !hd)
  if (is.matrix(fm) && nrow(fm) == nrow(data) && length(fx <- intersect(extra, colnames(fm))))
    fl <- cbind(fl, as.data.frame(fm[, fx, drop = FALSE]))
  fl <- as.matrix(fl)
  # seit 1.6.7: Laeufe ab der ersten Zeile mit Zins (davor hat die Hebelreihe keinen Wert)
  zr <- if (nrow(data)) .lev_k0(data, rate):nrow(data) else integer(0)
  fl <- fl[zr, , drop = FALSE]
  run <- function(L) {
    df <- data.frame(date = dd[zr], LEV = .lev_reihe(data, index, L, rate, expense, spread, 100, hd)[zr])
    # seit 1.6.7 im Kern (op 61 Art 8): Werte <= 0 als 1e-8, dazu 1 = Knock-out (ein Wert <= 0)
    lv <- .of_rv(8, df$LEV, NULL, nrow(df) + 2L)
    if (lv[nrow(df) + 1L] == 1)
      stop(simpleError("missing value where TRUE/FALSE needed", quote(if (any(df$LEV <= 0)) df$LEV[df$LEV <= 0] <- 1e-08)))
    ko <- lv[nrow(df) + 2L] == 1
    df$LEV <- lv[seq_len(nrow(df))]
    for (k in extra) df[[k]] <- data[[k]][zr]
    attr(df, "filled") <- fl
    res <- tryCatch(.sim_call(df, strategy, sim_args), error = function(e) e)
    if (inherits(res, "error")) return(conditionMessage(res))
    # seit 1.6.7: Knock-out als Attribut (unten Spalte knockout, cagr -1 statt der Rechnung mit dem Rest 1e-8)
    structure(metrics(res), knockout = ko)
  }
  out <- .par_lapply(as.list(leverages), function(L) .lauf_sammeln(run(L)), cores)   # seit 1.6.7 gesammelt
  ww <- .laeufe_ausgeben(out); out <- lapply(out, `[[`, "v")
  ok <- !vapply(out, is.character, TRUE)
  # seit 1.6.5: alle fehlgeschlagen = Fehler, einzelne = Warnung und Attribut failed (Hebel, Meldung); bis
  # 1.6.4 fehlten sie still (alle: leere Tabelle)
  .sens_failed(fn, unlist(out[!ok]), length(out))
  # seit 1.6.4: Namen der Kennzahlen eindeutig, nicht leer und nicht leverage
  for (m in out[ok]) chk_kennzahlen(names(m), length(m), "leverage", fn)
  kov <- vapply(out[ok], function(m) isTRUE(attr(m, "knockout")), NA)
  tab <- data.frame(leverage = leverages[ok], do.call(rbind, out[ok]), check.names = FALSE)
  if ("cagr" %in% names(tab)) tab$cagr[kov] <- -1
  tab$knockout <- kov
  # seit 1.6.7: Hebel mit Knock-out mit Warnung, von der Wahl des optimalen Hebels ausgenommen
  if (any(tab$knockout)) warning(chk_msg("k.lev_knockout", fn, paste(format(tab$leverage[tab$knockout]), collapse = ", ")),
                                 call. = FALSE)
  class(tab) <- c("SimLevSensitivity", "data.frame")
  attr(tab, "kind") <- "leverage"
  # seit 1.6.4 immer cagr und sharpe, NA ohne Spalte bzw. ohne Wert (bis dahin fehlte cagr ohne Spalte
  # oder bei lauter NA, der Druck las dann den Sharpe-Hebel als CAGR)
  # seit 1.6.5: liegen mehrere Hebel mit dem besten Wert gleichauf (Regel .near_eq,
  # relativ 1e-12), ist der optimale Hebel NA mit Hinweis (bis 1.6.4 entschied Rundungsrauschen, z. B. Sharpe ohne
  # Finanzierungskosten)
  best <- function(v, k) {
    v[tab$knockout] <- NA
    b <- .lev_best(v); if (b[1L] == 0) return(NA)
    if (b[2L] == 1) { message(chk_msg("b2b.lev_gleichauf", fn, k)); return(NA) }
    tab$leverage[b[1L]]
  }
  attr(tab, "optimal") <- c(cagr = best(tab$cagr, "cagr"), sharpe = best(tab$sharpe, "sharpe"))
  # seit 1.6.7: Hinweis, wenn der Sharpe-optimale Hebel am Rand des Rasters liegt (bei taeglich zurueckgesetztem
  # Hebel rechnerisch der Regelfall, siehe Hilfe)
  so <- attr(tab, "optimal")[["sharpe"]]
  if (!is.na(so) && length(unique(tab$leverage)) > 1L && (so == min(tab$leverage) || so == max(tab$leverage)))
    message(chk_msg("k.lev_rand", fn, format(so)))
  if (any(!ok)) attr(tab, "failed") <- data.frame(leverage = leverages[!ok], error = unlist(out[!ok]),
                                                  stringsAsFactors = FALSE)
  attr(tab, "warnings") <- ww
  tab
}

#' @rdname SimLevSensitivity-methods
#' @export
plot.SimLevSensitivity <- function(x, metric = "cagr", ...) {
  # seit 1.6.7: metric muss eine Kennzahl-Spalte sein (Paketmeldung mit den moeglichen Namen)
  .sens_metric_check(x, metric, "plot.SimLevSensitivity")
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(4, 4.6, 2.5, 1), mgp = c(2.9, 0.7, 0), las = 1)
  kind <- attr(x, "kind") %||% "grid"
  y <- x[[metric]] * (if (metric %in% c("cagr", "ttwror", "max_drawdown", "avg_drawdown")) 100 else 1)
  if (kind == "leverage") {
    plot(x$leverage, y, type = "b", pch = 19, col = "#2C6E9B", xlab = "Hebel", ylab = metric,
         main = sprintf("%s nach Hebel", metric), ...)
    # seit 1.6.7 nur bei Kennzahlen mit Richtung: groesser ist besser am Maximum, kleiner ist besser am Minimum, mit
    # Beschriftung (bis 1.6.6 immer beim groessten Wert)
    ln <- .sens_best_line(x[[metric]], metric)
    if (ln[1L] > 0) {
      graphics::abline(v = x$leverage[ln[1L]], lty = 3, col = "#B5562B")
      graphics::mtext(if (ln[2L] == 0) "Maximum" else "Minimum", side = 3, at = x$leverage[ln[1L]], line = 0.1,
                      cex = 0.8, col = "#B5562B")
    }
  } else {
    lab <- paste(x$frequency, ifelse(is.na(x$band), "", paste0("\u00B1", x$band)),
                 ifelse(is.na(x$offset), "", paste0("-", x$offset, "d")))
    graphics::par(mar = c(4, 9, 2.5, 1))
    graphics::barplot(rev(y), names.arg = rev(lab), horiz = TRUE, col = "#2C6E9B", border = NA,
                      xlab = metric, main = sprintf("Rebalancing-Varianten: %s", metric), cex.names = 0.7, ...)
  }
  invisible(x)
}

# Spalten einer Sensitivitaetstabelle (seit 1.6.7): Varianten bzw. Hebel und Knock-out; Kennzahlen von
# bootstrap_study_metrics(); alle uebrigen sind eigene Kennzahlen aus metrics
.SENS_STRUKTUR <- c("frequency", "offset", "band", "band_type", "leverage", "knockout")
.SENS_STANDARD <- c("cagr", "ttwror", "final_value", "max_drawdown", "avg_drawdown", "dd_q50", "dd_q90", "ulcer_index",
                    "longest_drawdown", "sharpe", "sortino", "calmar", "omega", "mean", "sd", "skewness", "kurtosis",
                    "lpm", "hpm", "taxes", "trades")
.sens_metric_check <- function(x, metric, fn) {
  mc <- setdiff(names(x), .SENS_STRUKTUR)
  mc <- mc[vapply(mc, function(k) is.numeric(x[[k]]) || is.logical(x[[k]]), TRUE)]
  if (!is.character(metric) || length(metric) != 1L || is.na(metric) || !metric %in% mc)
    chk_stop("b9.sens_metric", fn, if (length(metric)) as.character(metric)[1L] else "", paste(mc, collapse = ", "))
  invisible(metric)
}
# Linie beim besten Wert (seit 1.6.7): Richtung der Kennzahl aus dem Kern (Regel 1); c(Zeile, 0 Maximum / 1 Minimum),
# Zeile 0 ohne Linie (Kennzahl ohne Richtung oder ohne Wert)
.sens_best_line <- function(v, metric) {
  r <- .Call(C_sl_bst_richtung, metric, 1L)
  i <- .research_vec(55L, as.double(v), c(14, length(v), r), 1L)   # im Kern (op 55 Art 14)
  c(as.integer(i), if (i == 0) 0L else as.integer(r))
}
# optimaler Hebel einer Kennzahl aus den vorhandenen Zeilen (seit 1.6.7 auch im Druck): Knock-out zaehlt nicht,
# Gleichstand (.lev_best) ergibt NA
.lev_opt1 <- function(x, k) {
  if (!k %in% names(x)) return(NA_real_)
  v <- as.double(x[[k]]); if ("knockout" %in% names(x)) v[x$knockout %in% TRUE] <- NA
  b <- .lev_best(v)
  if (b[1L] == 0 || b[2L] == 1) NA_real_ else x$leverage[b[1L]]
}

#' @rdname SimLevSensitivity-methods
#' @export
print.SimLevSensitivity <- function(x, ...) {
  # seit 1.6.7 auch eigene Kennzahlen aus metrics (allgemeines Format, 4 gueltige Stellen)
  eigen <- setdiff(names(x), c(.SENS_STRUKTUR, .SENS_STANDARD))
  keep <- c(intersect(c("frequency", "offset", "band", "band_type", "leverage", "cagr", "ttwror", "max_drawdown",
                        "sharpe", "ulcer_index", "taxes", "trades"), names(x)), eigen)
  y <- as.data.frame(unclass(x))[, keep, drop = FALSE]
  for (k in eigen) if (is.numeric(y[[k]])) y[[k]] <- sprintf("%.4g", y[[k]])
  # Platz sparen: TTWROR nur zeigen, wenn sie von der CAGR abweicht; konstanten Bandtyp weglassen
  if (all(c("cagr", "ttwror") %in% names(y)) && isTRUE(all.equal(y$cagr, y$ttwror))) y$ttwror <- NULL
  bt <- if ("band_type" %in% names(y)) unique(y$band_type[!is.na(y$band)]) else character(0)
  if ("band_type" %in% names(y) && length(bt) <= 1) {
    y$band_type <- NULL
    if (length(bt) == 1) cat(sprintf("Toleranzb\u00e4nder: %s\n", if (bt == "relative") "relativ (% des Zielgewichts)" else "absolut (Prozentpunkte)"))
  }
  if ("band" %in% names(y)) y$band <- ifelse(is.na(y$band), "-", format(y$band))
  for (k in intersect(c("cagr", "ttwror", "max_drawdown"), names(y))) y[[k]] <- sprintf("%.2f %%", 100 * y[[k]])
  for (k in intersect(c("sharpe", "ulcer_index"), names(y))) y[[k]] <- sprintf("%.3f", y[[k]])
  for (k in intersect(c("taxes", "trades"), names(y))) y[[k]] <- sprintf("%.1f", y[[k]])
  print(y, row.names = FALSE)
  if ("cagr" %in% names(y)) cat("cagr: mit Sparplan geldgewichtet (XIRR), sonst CAGR des Depotwerts\n")
  # seit 1.6.7: Hebel mit Knock-out (Totalverlust, cagr -1)
  if (isTRUE(any(x$knockout))) cat(sprintf("Knock-out (Totalverlust, cagr -100 %%): Hebel %s\n",
                                           paste(format(x$leverage[x$knockout]), collapse = ", ")))
  if ("leverage" %in% names(x)) {
    # seit 1.6.7 aus den vorhandenen Zeilen (bis 1.6.6 der Wert beim Erzeugen, auch fuer eine Auswahl von Zeilen)
    cat(sprintf("Optimaler Hebel: CAGR %.2f, Sharpe %.2f\n", .lev_opt1(x, "cagr"), .lev_opt1(x, "sharpe")))
    # seit 1.6.5: Gleichstand benennen
    for (k in intersect(c("cagr", "sharpe"), names(x))) {
      if (.lev_best(x[[k]])[2L] == 1) cat(chk_msg("b2b.lev_gleichauf_druck", k), "\n", sep = "")
    }
  }
  invisible(x)
}
