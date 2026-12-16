# =============================================================================
#  stu_sensitivity.R  —  Parameterstudien um simulation()
# -----------------------------------------------------------------------------
#  sensitivity_grid()         beliebige simulation()-Argumente im Raster
#  sensitivity_rebalancing()  Rebalancing-Frequenz, Versatz und Baender
#  sensitivity_leverage()     Kennzahlen ueber den Hebel, optimaler Hebel
#
# Diese Datei enthaelt: .sens_check_sim(), .e2_check_strategy(), .sens_check_common(), .lev_k0(), .sens_failed(),
#   .GRID_ERZEUGER, .GRID_PFLICHT, .grid_baustein(), .grid_wert(), .grid_kurztext(),
#   .lev_best(), plot.SimLevSensitivity(), .SENS_STRUKTUR, .SENS_STANDARD, .sens_metric_check(), .lev_opt1(),
#   print.SimLevSensitivity().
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

# erste Zeile mit Zins (seit 1.7.0; davor rechnet die Hebelreihe nicht)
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

# Bausteinspalte von sensitivity_grid() als Kurztext (seit 1.7.1; bis 1.7.0 die Felder ohne Namen mit "/" verbunden):
# Name des Erzeugers und in Klammern die Felder, deren Text von dem des Standardbausteins abweicht (Erzeuger ohne
# Argumente; mit Pflichtargumenten der Erzeuger mit den Pflichtfeldern des Bausteins, die dann immer erscheinen), als
# feld=wert, mit ", " getrennt, in der Reihenfolge der Felder. Gleiche Regel in Python und Julia.
.GRID_ERZEUGER <- c(SimLevSimCosts = "sim_costs", SimLevDcaPlan = "dca_plan", SimLevRebalancePlan = "rebalance_plan",
                    SimLevSplitRule = "split_rule", SimLevTaxProfile = "tax_profile", SimLevIncomeRate = "income_rate",
                    SimLevIncomeTariff = "income_tariff", SimLevHarvestRule = "harvest_rule")
.GRID_PFLICHT <- list(dca_plan = c("value", "span"), split_rule = "thresh", income_rate = "marginal_rate",
                      income_tariff = "taxable_income")

# Erzeuger eines Bausteins (NULL, wenn x kein Baustein ist)
.grid_baustein <- function(x) {
  if (!is.list(x) || is.null(oldClass(x))) return(NULL)
  e <- .GRID_ERZEUGER[oldClass(x)[1L]]
  if (is.na(e)) NULL else unname(e)
}

# Text eines Feldwerts: Zahlen wie as.character(), Texte in doppelten Anfuehrungszeichen (mit \" und \\), TRUE/FALSE,
# NA, NULL, Datum als Text "JJJJ-MM-TT", Vektoren und Listen als c(a, b) (mit Namen c(name=a)), ein Element ohne
# Namen als dieses Element, ein Baustein geschachtelt, ein Tarif als tax_tariff(file="<Dateiname>")
.grid_wert <- function(v) {
  if (is.null(v)) return("NULL")
  if (!is.null(.grid_baustein(v))) return(.grid_kurztext(v))
  if (inherits(v, "SimLevTaxTariff")) return(paste0("tax_tariff(file=", .grid_wert(basename(v$file)), ")"))
  if (inherits(v, "Date")) v <- format(v, "%Y-%m-%d")
  else if (inherits(v, "POSIXt"))
    v <- ifelse(format(v, "%H:%M:%S") == "00:00:00", format(v, "%Y-%m-%d"), format(v, "%Y-%m-%d %H:%M:%S"))
  else if (is.factor(v)) v <- as.character(v)
  nm <- names(v)
  if (is.list(v) || length(v) != 1L || !is.null(nm)) {
    if (is.null(nm) && length(v) == 1L) return(.grid_wert(v[[1L]]))
    el <- vapply(seq_along(v), function(i) .grid_wert(v[[i]]), "")
    if (!is.null(nm)) el <- paste0(ifelse(nzchar(nm), paste0(nm, "="), ""), el)
    return(paste0("c(", paste(el, collapse = ", "), ")"))
  }
  if (is.character(v)) return(if (is.na(v)) "NA" else paste0("\"", gsub("([\"\\\\])", "\\\\\\1", v), "\""))
  if (is.logical(v)) return(if (is.na(v)) "NA" else if (v) "TRUE" else "FALSE")
  if (is.numeric(v) && is.na(v) && !is.nan(v)) return("NA")
  as.character(v)
}

# Kurztext eines Bausteins, "" fuer NULL
.grid_kurztext <- function(x) {
  if (is.null(x)) return("")
  e <- .grid_baustein(x)
  pf <- .GRID_PFLICHT[[e]]
  std <- suppressWarnings(do.call(e, unclass(x)[pf]))
  teile <- character(0)
  for (k in names(x)) {
    w <- .grid_wert(x[[k]])
    if (k %in% pf || !(k %in% names(std)) || w != .grid_wert(std[[k]])) teile <- c(teile, paste0(k, "=", w))
  }
  paste0(e, "(", paste(teile, collapse = ", "), ")")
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
#'   \code{details} oder ein ganzer Baustein als Listen-Spalte, z. B.
#'   \code{list(tax = list(tax_profile(), tax_profile(church_tax = 9)))}; seit 1.7.1 auch ein einzelner
#'   Baustein ohne Liste, \code{list(tax = tax_profile())}, ein Rasterpunkt wie die Liste mit einem Element). Unbekannte Pfade und die
#'   alten Einzelargumente (z. B. \code{balance_unit}) ergeben einen Fehler mit den
#'   moeglichen Bausteinen und Parametern. Alternativ ein data.frame mit einer Zeile je
#'   Lauf. Listen-Spalten (z. B. \code{splits.thresh}) sind erlaubt. \code{NA} laesst das
#'   Argument weg (Standardwert bzw. Wert aus \code{sim_args}).
#'   Seit 1.6.4 geprueft: benannte Liste oder data.frame ohne Faktorspalten.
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
#'   Eine feste Zahl ist seit 1.6.5 der Hoechstwert der automatischen Wahl: SimLev misst und plant wie mit
#'   \code{"auto"}, nimmt aber hoechstens so viele Prozesse (bis 1.6.4 immer so viele Prozesse ohne Messung);
#'   unter Windows rechnet eine feste Zahl wie bis 1.6.3 ueber einen PSOCK-Cluster; hoechstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten):
#'   mehr wird mit einem Hinweis begrenzt.
#'   In Julia erscheinen Ausgaben, die eigene Funktionen (etwa
#'   \code{metrics}) direkt mit \code{println} schreiben, bei mehreren Aufgaben in der Reihenfolge, in
#'   der die Einheiten fertig werden (in R und Python in Einheitenreihenfolge).
#'   Das Ergebnis haengt nicht von cores ab.
#'   Je paralleler Einheit rechnen die Kerne mit hoechstens Zahl der Prozessoren / Prozesse Threads (mindestens 1).
#' @param keep_results Logisch (Standard \code{FALSE}): Ergebnisse der Laeufe
#'   zusaetzlich als Attribut \code{results} zurueckgeben.
#'   Seit 1.6.4 nur TRUE oder FALSE.
#' @return data.frame: Rasterspalten (Listen-Spalten als Text "a/b"; seit 1.7.1 eine Spalte mit Bausteinen als
#'   Kurztext, in R, Python und Julia gleich: Name des Erzeugers und in Klammern die Felder, deren Wert vom
#'   Standardbaustein abweicht (Erzeuger ohne Argumente; bei Pflichtargumenten stehen diese immer im Text), als
#'   \code{feld=wert} in der Reihenfolge der Felder, z. B. \code{"tax_profile()"},
#'   \code{"tax_profile(church_tax=9)"}, \code{"sim_costs(order_fee=5)"},
#'   \code{"split_rule(thresh=c(20, 110))"}; ohne Baustein \code{""}; bis 1.7.0 die Felder ohne Namen mit "/"), die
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
  # seit 1.7.1: ein einzelner Baustein ohne Liste gilt wie eine Liste mit einem Element (bis 1.7.0 zerlegte expand.grid
  # ihn in seine Felder, ein Lauf je Feld)
  if (!is.data.frame(grid)) grid <- lapply(grid, function(v) if (is.null(.grid_baustein(v))) v else list(v))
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
  # seit 1.7.0: Hinweise und Warnungen der Laeufe gesammelt, jeder Text einmal mit Anzahl (bis 1.6.6 verworfen)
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
  # Listen-Spalten als Text "a/b"; seit 1.7.1 Bausteine als Kurztext (.grid_kurztext), NULL wie bisher ""
  for (k in names(disp)) if (is.list(disp[[k]]))
    disp[[k]] <- vapply(disp[[k]], function(v) if (is.null(.grid_baustein(v))) paste(v, collapse = "/") else .grid_kurztext(v), "")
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
#'   Seit 1.6.4 geprueft: benannte Liste, je Eintrag Einheit und Abstand; seit 1.6.5 auch die Werte (Einheit
#'   aus den drei Namen, Abstand ganze Zahl >= 1 bis zur Obergrenze von \code{rebalance_plan()}).
#' @param offsets Numerischer Vektor: Kalendertage vor dem Ende des Monats,
#'   Dreimonatsblocks bzw. Jahres, in dem der Termin liegt (0 = letzter Tag;
#'   \code{rebalance_plan(anchor = "end", days = offset + 1)}). Ganze Zahlen von 0 bis 30, da \code{days} nur 1 bis 31 annimmt (sonst Fehler).
#'   \code{NULL} (Standard) rebalanciert am Periodenanfang.
#'   Seit 1.6.4 ganze Zahlen >= 0.
#' @param bands Toleranzbaender in Prozent (5 = 5 Prozent); \code{NA} (Standard) =
#'   an jedem Termin rebalancieren. Mehrere Werte, auch gemischt mit \code{NA},
#'   sind moeglich.
#'   Seit 1.6.4 Werte >= 0 oder NA.
#' @param band_type "absolute" (Standard; Prozentpunkte Abweichung vom
#'   Zielgewicht) oder "relative" (Prozent des Zielgewichts), siehe
#'   \code{thresh_type} von \code{\link{rebalance_plan}()}.
#' @param include_none Logisch (Standard \code{TRUE}): zusaetzlich einen Lauf
#'   ohne Rebalancing (Zeile \code{frequency = "none"}).
#'   Seit 1.6.4 nur TRUE oder FALSE.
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
#' @return data.frame der Klasse \code{SimLevSensitivity} mit den Spalten
#'   \code{frequency}, \code{offset}, \code{band}, \code{band_type} und den
#'   Kennzahlen aus \code{metrics}; fehlgeschlagene Laeufe fehlen (seit 1.6.5 mit einer Warnung mit Anzahl
#'   und Meldungen; schlagen alle fehl, ein Fehler). Attribut
#'   \code{kind = "rebalancing"}. Ausgabe und Grafik ueber \code{print()} und
#'   \code{plot()}. Mit Sparplan (\code{sim_args}) ist \code{cagr}
#'   geldgewichtet (XIRR); \code{print()} weist darauf hin.
#'
#'   Warnungen und Hinweise der einzelnen Laeufe (z. B. von \code{simulation()}) erscheinen seit 1.7.0 nach der Studie je Text einmal, bei mehreren Laeufen mit der Anzahl (z. B. \dQuote{(3-mal)}); die Warnungen stehen zusaetzlich im Attribut \code{warnings} (data.frame mit \code{warning} und \code{count}; fehlt ohne Warnung).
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
  out <- .par_lapply(seq_along(rows), function(i) .lauf_sammeln(run(i)), cores)   # seit 1.7.0 gesammelt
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

# Bester Hebel (seit 1.7.0 im Kern, stu_lev_best): which.max (0 = kein Wert) und 1 = mehrere Werte
# gleichauf mit dem besten (Regel .near_eq, NA zaehlt nicht)
.lev_best <- function(v) .Call(C_stu_lev_best, as.numeric(v), 1e-12, 2L)

#' Kennzahlen ueber den Hebel
#'
#' Erzeugt fuer jeden Hebel eine Reihe mit [series_leverage()], simuliert
#' sie als Buy-and-Hold (oder mit einer eigenen Strategie fuer das Asset
#' \code{"LEV"}) und bestimmt den Hebel mit der hoechsten CAGR bzw. Sharpe
#' Ratio, wie die LETF-Analyse von testfol.io. An [simulation()] wird ein
#' data.frame mit den Spalten \code{date} und \code{LEV} uebergeben, seit 1.6.5 dazu alle uebrigen Spalten von
#' \code{data} (Signal- und Ereignisspalten einer eigenen Strategie).
#'
#' @inheritParams series_leverage
#' @param leverages Numerischer Vektor der zu pruefenden Hebel (Standard
#'   \code{seq(0.5, 4, by = 0.25)}).
#'   Seit 1.6.4 endliche Zahlen.
#' @param strategy Optional Strategie mit dem Asset \code{"LEV"}; \code{NULL}
#'   (Standard) = Buy-and-Hold-ETF mit 30 Prozent Teilfreistellung
#'   (\code{asset_config("etf", "bnh", partial_exemption = 30)}).
#'   Seit 1.6.5 muss eine eigene Strategie das Asset \code{"LEV"} enthalten (sonst Fehler).
#' @inheritParams sensitivity_grid
#' @param sim_args Benannte Liste gemeinsamer Argumente fuer alle Laeufe
#'   (Standard \code{list()}): Argumente von \code{\link[=simulation]{simulation()}} ausser \code{data} und \code{strategy},
#'   also auch Bausteine (z. B. \code{dca = dca_plan(100, 1)}, \code{tax = tax_profile()}) und
#'   Pfade zu Parametern der Bausteine (\code{"dca.value"}, siehe
#'   \code{\link{sensitivity_grid}}). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B.
#'   \code{dca_value}) ergeben einen Fehler, der den Baustein nennt.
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
#' @param data data.frame mit Spalte \code{date} und der Indexspalte, mindestens eine Zeile.
#'   Seit 1.7.0 werden Zeilen, die nicht nach \code{date} sortiert sind, mit Hinweis aufsteigend sortiert.
#'   Seit 1.6.5 geprueft wie in \code{\link{series_leverage}}; eine Spalte \code{LEV} ist ein Fehler.
#' @param rate Finanzierungszins in Prozent p. a. (Standard 0): Skalar,
#'   Spaltenname, Vektor der Laenge \code{nrow(data)},
#'   \code{data.frame(date, value)} oder benannter Vektor mit Datumsnamen.
#'   Seit 1.7.0 gilt der Zins erst ab seinem ersten Datum bzw. Wert (kein Rueckwaertsfuellen, Hinweis); die Laeufe
#'   beginnen in der ersten Zeile mit Zins.
#' @return data.frame der Klasse \code{SimLevSensitivity} mit \code{leverage}
#'   und den Kennzahlen aus \code{metrics} (fehlgeschlagene Laeufe fehlen; seit 1.6.5 mit Warnung und
#'   Attribut \code{failed}, data.frame mit \code{leverage} und \code{error}; schlagen alle fehl, ein Fehler);
#'   Attribut \code{optimal} (benannter Vektor \code{cagr}, \code{sharpe}:
#'   Hebel mit maximaler CAGR bzw. Sharpe Ratio; seit 1.6.4 NA ohne diese Kennzahl bzw. ohne Wert; seit 1.6.5
#'   NA mit Hinweis, wenn mehrere Hebel mit dem besten Wert gleichauf liegen, Abstand hoechstens 1e-12 mal das Groessere aus 1 und den Betraegen der Werte, z. B. die
#'   Sharpe Ratio ohne Finanzierungskosten und ohne risikolosen Zins) und \code{kind = "leverage"}.
#'   Mit Sparplan (\code{sim_args}) ist \code{cagr} geldgewichtet (XIRR).
#'   Ausgabe und Grafik ueber \code{print()} und \code{plot()}.
#'
#'   Seit 1.7.0: Faellt eine Tagesrendite der Hebelreihe auf -100 % oder darunter (Knock-out), bleibt
#'   die Reihe danach bei 0. Die Spalte \code{knockout} ist dann wahr, \code{cagr} ist -1 (statt einer
#'   Rechnung mit dem Rest 1e-8), es erscheint eine Warnung, und der Hebel kann nicht optimal sein. Der
#'   Sharpe-optimale Hebel liegt bei taeglich zurueckgesetztem Hebel ohne Spread rechnerisch am Rand des Rasters:
#'   Mittel und Schwankung der Tagesrendite wachsen etwa linear mit dem Hebel L, die Sharpe Ratio ist
#'   naeherungsweise a + b / L mit b proportional zu Zins minus TER minus risikolosem Zins und damit
#'   monoton in L (b > 0: kleinster Hebel, etwa mit \code{rate = 3} und ohne risikolosen Zins; b < 0:
#'   groesster Hebel, etwa mit \code{expense = 0.5}; b = 0: alle gleichauf, \code{NA}). Mit Spread gilt das je Abschnitt mit eigenem b (der Spread wirkt nur auf den finanzierten bzw. leerverkauften Anteil): die Sharpe Ratio hat bei L = 1 einen Knick, und das Optimum kann dort im Inneren des Rasters liegen. Liegt er am Rand,
#'   erscheint ein Hinweis.
#'
#'   Warnungen und Hinweise der einzelnen Laeufe (z. B. von \code{simulation()}) erscheinen seit 1.7.0 nach der Studie je Text einmal, bei mehreren Laeufen mit der Anzahl (z. B. \dQuote{(3-mal)}); die Warnungen stehen zusaetzlich im Attribut \code{warnings} (data.frame mit \code{warning} und \code{count}; fehlt ohne Warnung).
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
  data <- .sl_sort_date(data, fn)   # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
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
  # seit 1.7.0: die Hebelreihe traegt die Handelstage des Index (Attribut filled an simulation(); ein Knock-out aendert
  # den Kalender nicht), Eintraege von filled fuer die uebrigen Spalten bleiben
  hd <- if (nrow(data)) .lev_handel(fn, data, index) else logical(0)
  fm <- attr(data, "filled")
  fl <- data.frame(LEV = !hd)
  if (is.matrix(fm) && nrow(fm) == nrow(data) && length(fx <- intersect(extra, colnames(fm))))
    fl <- cbind(fl, as.data.frame(fm[, fx, drop = FALSE]))
  fl <- as.matrix(fl)
  # seit 1.7.0: Laeufe ab der ersten Zeile mit Zins (davor hat die Hebelreihe keinen Wert)
  zr <- if (nrow(data)) .lev_k0(data, rate):nrow(data) else integer(0)
  fl <- fl[zr, , drop = FALSE]
  run <- function(L) {
    df <- data.frame(date = dd[zr], LEV = .lev_reihe(data, index, L, rate, expense, spread, 100, hd)[zr])
    # seit 1.7.0 im Kern (stu_lev_series): Werte <= 0 als 1e-8, dazu 1 = Knock-out (ein Wert <= 0)
    lv <- .Call(C_stu_lev_series, as.numeric(df$LEV), nrow(df) + 2L)
    if (lv[nrow(df) + 1L] == 1)
      stop(simpleError("missing value where TRUE/FALSE needed", quote(if (any(df$LEV <= 0)) df$LEV[df$LEV <= 0] <- 1e-08)))
    ko <- lv[nrow(df) + 2L] == 1
    df$LEV <- lv[seq_len(nrow(df))]
    for (k in extra) df[[k]] <- data[[k]][zr]
    attr(df, "filled") <- fl
    res <- tryCatch(.sim_call(df, strategy, sim_args), error = function(e) e)
    if (inherits(res, "error")) return(conditionMessage(res))
    # seit 1.7.0: Knock-out als Attribut (unten Spalte knockout, cagr -1 statt der Rechnung mit dem Rest 1e-8)
    structure(metrics(res), knockout = ko)
  }
  out <- .par_lapply(as.list(leverages), function(L) .lauf_sammeln(run(L)), cores)   # seit 1.7.0 gesammelt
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
  # seit 1.7.0: Hebel mit Knock-out mit Warnung, von der Wahl des optimalen Hebels ausgenommen
  if (any(tab$knockout)) warning(chk_msg("k.lev_knockout", fn, paste(format(tab$leverage[tab$knockout]), collapse = ", ")),
                                 call. = FALSE)
  class(tab) <- c("SimLevSensitivity", "data.frame")
  attr(tab, "kind") <- "leverage"
  # seit 1.6.4 immer cagr und sharpe, NA ohne Spalte bzw. ohne Wert (bis dahin fehlte cagr ohne Spalte
  # oder bei lauter NA, der Druck las dann den Sharpe-Hebel als CAGR)
  # seit 1.6.5: liegen mehrere Hebel mit dem besten Wert gleichauf (Regel .near_eq,
  # Abstand hoechstens 1e-12 mal das Groessere aus 1 und den Betraegen), ist der optimale Hebel NA mit Hinweis (bis 1.6.4 entschied Rundungsrauschen, z. B. Sharpe ohne
  # Finanzierungskosten)
  best <- function(v, k) {
    v[tab$knockout] <- NA
    b <- .lev_best(v); if (b[1L] == 0) return(NA)
    if (b[2L] == 1) { message(chk_msg("b2b.lev_gleichauf", fn, k)); return(NA) }
    tab$leverage[b[1L]]
  }
  attr(tab, "optimal") <- c(cagr = best(tab$cagr, "cagr"), sharpe = best(tab$sharpe, "sharpe"))
  # seit 1.7.0: Hinweis, wenn der Sharpe-optimale Hebel am Rand des Rasters liegt (bei taeglich zurueckgesetztem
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
  # seit 1.7.0: metric muss eine Kennzahl-Spalte sein (Paketmeldung mit den moeglichen Namen)
  .sens_metric_check(x, metric, "plot.SimLevSensitivity")
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(4, 4.6, 2.5, 1), mgp = c(2.9, 0.7, 0), las = 1)
  kind <- attr(x, "kind") %||% "grid"
  y <- x[[metric]] * (if (metric %in% c("cagr", "ttwror", "max_drawdown", "avg_drawdown")) 100 else 1)
  if (kind == "leverage") {
    plot(x$leverage, y, type = "b", pch = 19, col = "#2C6E9B", xlab = "Hebel", ylab = metric,
         main = sprintf("%s nach Hebel", metric), ...)
    # seit 1.7.0 nur bei Kennzahlen mit Richtung: groesser ist besser am Maximum, kleiner ist besser am Minimum, mit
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

# Spalten einer Sensitivitaetstabelle (seit 1.7.0): Varianten bzw. Hebel und Knock-out; Kennzahlen von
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
# optimaler Hebel einer Kennzahl aus den vorhandenen Zeilen (seit 1.7.0 auch im Druck): Knock-out zaehlt nicht,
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
  # seit 1.7.0 auch eigene Kennzahlen aus metrics (allgemeines Format, 4 gueltige Stellen)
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
  # seit 1.7.0: Hebel mit Knock-out (Totalverlust, cagr -1)
  if (isTRUE(any(x$knockout))) cat(sprintf("Knock-out (Totalverlust, cagr -100 %%): Hebel %s\n",
                                           paste(format(x$leverage[x$knockout]), collapse = ", ")))
  if ("leverage" %in% names(x)) {
    # seit 1.7.0 aus den vorhandenen Zeilen (bis 1.6.6 der Wert beim Erzeugen, auch fuer eine Auswahl von Zeilen)
    cat(sprintf("Optimaler Hebel: CAGR %.2f, Sharpe %.2f\n", .lev_opt1(x, "cagr"), .lev_opt1(x, "sharpe")))
    # seit 1.6.5: Gleichstand benennen
    for (k in intersect(c("cagr", "sharpe"), names(x))) {
      if (.lev_best(x[[k]])[2L] == 1) cat(chk_msg("b2b.lev_gleichauf_druck", k), "\n", sep = "")
    }
  }
  invisible(x)
}
