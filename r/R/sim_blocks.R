# =============================================================================
# Bausteine fuer simulation()
# =============================================================================
# Jeder Baustein ist ein Konstruktor mit Pruefung der Argumente (deutsche Meldungen), einer Klasse und
# einer kurzen print-Methode. simulation() nimmt die Bausteine an und uebersetzt sie am Anfang mit
# .sim_from_blocks() in die internen Werte der Engine (dca_mode, balance_*, tax_mode ...); die Rechnung
# selbst ist unveraendert.
#
#   sim_costs(order_fee, dca_fee, custody_fee)                      -> costs
#   rebalance_plan(span, days, unit, anchor, start, skip, thresh, thresh_type,
#                  event_col, event_mode, event_weight)              -> rebalance
#   split_rule(thresh)                                              -> splits
#   tax_profile(rate, church_tax, sparer_pauschbetrag, private_sale_threshold, base_rate,
#               guenstigerpruefung, income, harvest)                -> tax
#     income_rate(marginal_rate, soli_rate), income_tariff(taxable_income, tariff), harvest_rule(day, loss_pot,
#     cost_check)
#
# NULL heisst aus (kein Sparplan, kein Rebalancing, keine Splits, keine Steuern).
# funds_costs(fee, performance_fee) ist der Kostenbaustein fuer den Fonds-Wrapper (wrapper_config(costs = ),
# wra_wrapper.R); der alte Fondsmodus simulation(funds = ) ist entfernt.
#
# Diese Datei enthaelt: .blk_num(), .blk_lgl(), .blk_frac_warn(), .blk_days(), .blk_start(), .blk_span_max(),
#   .blk_check(), .blk_print(), .blk_fmt(), .blk_fee_text(), .blk_custody_text(), .blk_sched_text(),
#   .blk_start_text(), print.SimLevSimCosts(), print.SimLevRebalancePlan(), print.SimLevSplitRule(),
#   .blk_income_text(), .blk_harvest_text(), print.SimLevIncomeRate(), print.SimLevIncomeTariff(),
#   print.SimLevHarvestRule(), print.SimLevTaxProfile(), print.SimLevFundsCosts(), .sim_call().

# ── Pruefhilfen ───────────────────────────────────────────────────────────────

# Meldungen seit 1.6.4 ohne Eingabewert (bis 1.6.3 ", nicht <Wert>")
.blk_num <- function(who, x, arg, what, min = 0, null_ok = FALSE) {
  if (is.null(x) && null_ok) return(invisible(NULL))
  if (!is.numeric(x) || length(x) != 1L || !is.finite(x) || (!is.null(min) && x < min))
    chk_stop("a.m_blk_num", who, arg, what)
  invisible(NULL)
}

.blk_lgl <- function(who, x, arg) {
  if (!is.logical(x) || length(x) != 1L || is.na(x))
    chk_stop("a.m_blk_lgl", who, arg)
  invisible(NULL)
}

# Anteil statt Prozent: Warnung wie in simulation()
.blk_frac_warn <- function(who, x, arg, hi = 1) {
  if (is.numeric(x) && length(x) == 1L && is.finite(x) && x > 0 && x < hi)
    warning(chk_msg("e.prozent_anteil", who, arg, format(x), format(x), format(x * 100)), call. = FALSE)
  invisible(NULL)
}

# Tage 1-31; doppelte Tage ergeben nur einen Termin (Warnung, Rueckgabe ohne Doppelte). Seit 1.6.4 nur ein Vektor
# (keine Matrix, mindestens ein Tag) und die Meldung ohne Eingabewert.
.blk_days <- function(who, x) {
  if (is.null(x)) return(NULL)
  if (!is.numeric(x) || !is.null(dim(x)) || !length(x) || anyNA(x) || any(x < 1 | x > 31 | x != round(x)))
    chk_stop("a.m_blk_days", who)
  if (anyDuplicated(x)) {
    warning(chk_msg("a.m_blk_days_2", who, paste(vapply(x, .blk_fmt, ""), collapse = ", "), paste(deparse(as.double(unique(x))), collapse = "")), call. = FALSE)   # seit 1.6.5 je Tag ohne Fuell-Leerzeichen; Tage als Zahl ohne "L"
    x <- unique(x)
  }
  x
}

# Bezugsdatum: Date, Datum-Uhrzeit oder Text "JJJJ-MM-TT" (seit 1.6.4 wie asset_config(start): keine Zahl, kein
# Faktor, Laenge 1 (bis 1.6.3 bei einem Vektor die Meldung je Element), Meldung ohne Eingabewert)
.blk_start <- function(who, x) {
  if (is.null(x)) return(invisible(NULL))
  # seit 1.6.5 Text nach der Regel von .to_date() (bis 1.6.4 as.Date: "05-01-2024" still als
  # Jahr 5, "2024-01-011" als 01.01.2024)
  d <- if (length(x) == 1L && (inherits(x, c("Date", "POSIXt")) || is.character(x)))
         tryCatch(.to_date(x, paste0(who, ": start"), strict = FALSE), error = function(e) NA) else NA
  if (length(d) != 1L || !is.finite(unclass(d)))
    chk_stop("a.m_blk_start", who)
  invisible(d)
}

# Obergrenze des Abstands: der Schritt in Monaten (span, bei unit = "quarter" 3 * span) muss eine
# R-Ganzzahl sein; bis 1.6.3 brach R dann mit "'by' is NA" ab, Python und Julia rechneten
.blk_span_max <- function(unit) if (unit == "quarter") 715827882 else 2147483647

.blk_check <- function(x, cls, arg, ctor) {
  if (!is.null(x) && !inherits(x, cls))
    chk_stop("a.m_blk_check", arg, ctor)   # seit 1.6.4 ohne Klasse
  invisible(NULL)
}

# ── Druckhilfen ───────────────────────────────────────────────────────────────

.blk_print <- function(title, rows) {
  cat(title, "\n", sep = "")
  w <- max(nchar(names(rows))) + 1L
  for (k in names(rows)) cat("  ", format(paste0(k, ":"), width = w), " ", rows[[k]], "\n", sep = "")
}

# seit 1.6.5 ohne Exponentenschreibweise bis 1e15 (bis 1.6.4 "1e+05 EUR")
.blk_fmt <- function(x) {
  if (length(x) == 1L && is.numeric(x) && is.finite(x) && (x == 0 || (abs(x) >= 1e-4 && abs(x) < 1e15)))
    format(x, digits = 15, scientific = FALSE)
  else format(x, digits = 15)
}

.blk_fee_text <- function(x) {
  if (is.null(x)) return("keine")
  if (is.numeric(x)) return(sprintf("%s EUR je Order", .blk_fmt(x)))
  # seit 1.6.5: Nullbetraege und max = Inf erscheinen nicht (bis 1.6.4 "0 EUR + 0.2 % (mindestens 0 EUR)",
  # "0.1 % (hoechstens Inf EUR)")
  p <- character(0)
  if (!is.null(x$fixed) && !identical(as.numeric(x$fixed), 0)) p <- c(p, sprintf("%s EUR", .blk_fmt(x$fixed)))
  if (!is.null(x$percent) && !identical(as.numeric(x$percent), 0)) p <- c(p, sprintf("%s %%", .blk_fmt(x$percent)))
  s <- if (length(p)) paste(p, collapse = " + ") else "0 EUR"
  g <- character(0)
  if (!is.null(x$min) && !identical(as.numeric(x$min), 0)) g <- c(g, sprintf("mindestens %s EUR", .blk_fmt(x$min)))
  if (!is.null(x$max) && !identical(as.numeric(x$max), Inf)) g <- c(g, sprintf("h\u00f6chstens %s EUR", .blk_fmt(x$max)))
  if (length(g)) s <- sprintf("%s (%s)", s, paste(g, collapse = ", "))
  s
}

# Depotgebuehr (seit 1.6.5): Zahl = fester Betrag je Jahr, sonst wie .blk_fee_text mit Prozent p. a. des Depotwerts
.blk_custody_text <- function(x) {
  s <- if (is.numeric(x)) sprintf("%s EUR", .blk_fmt(x)) else sub(" %", " % des Depotwerts", .blk_fee_text(x), fixed = TRUE)
  sprintf("%s je Jahr (am 31.12., im ersten und im letzten Jahr anteilig)", s)
}

.blk_sched_text <- function(span, unit, days, anchor) {
  span <- span %||% 1
  per <- switch(unit, month = c("jeden Monat", "Monate"), quarter = c("jedes Quartal", "Quartale"),
                year = c("jedes Jahr", "Jahre"))
  s <- if (span == 1) per[1] else sprintf("alle %s %s", .blk_fmt(span), per[2])
  d <- if (is.null(days)) "am ersten Tag der Periode"
       else sprintf("%s %s %s", if (length(days) == 1L) "an Tag" else "an den Tagen",
                    paste(vapply(days, .blk_fmt, ""), collapse = ", "),
                    if (anchor == "end") "vom Periodenende gez\u00e4hlt" else "der Periode")
  paste(s, d, sep = ", ")
}

.blk_start_text <- function(x) if (is.null(x)) "erster Datentag" else format(as.Date(x))

# ── sim_costs ─────────────────────────────────────────────────────────────────

#' Kosten fuer simulation()
#' @export
#' @noRd
sim_costs <- function(order_fee = NULL, dca_fee = NULL, custody_fee = NULL) {
  .fee_spec(order_fee, "sim_costs", "order_fee"); .fee_spec(dca_fee, "sim_costs", "dca_fee")
  .fee_spec(custody_fee, "sim_costs", "custody_fee")   # seit 1.6.5: jaehrliche Depotgebuehr
  # Feld custody_fee nur, wenn gesetzt (ohne Depotgebuehr derselbe Baustein wie bis 1.6.4)
  structure(c(list(order_fee = order_fee, dca_fee = dca_fee), if (!is.null(custody_fee)) list(custody_fee = custody_fee)),
            class = "SimLevSimCosts")
}

#' @export
#' @noRd
print.SimLevSimCosts <- function(x, ...) {
  .blk_print("Kosten (sim_costs)",
             c(list("Ordergeb\u00fchr" = .blk_fee_text(x$order_fee),
                    "Sparplan-Geb\u00fchr" = if (is.null(x$dca_fee)) "wie Ordergeb\u00fchr" else .blk_fee_text(x$dca_fee)),
               # seit 1.6.5: Depotgebuehr nur, wenn gesetzt (sonst Druck wie bisher)
               if (!is.null(x$custody_fee)) list("Depotgeb\u00fchr" = .blk_custody_text(x$custody_fee))))
  invisible(x)
}

# ── rebalance_plan ────────────────────────────────────────────────────────────

#' Rebalancing fuer simulation()
#' @export
#' @noRd
rebalance_plan <- function(span = NULL, days = NULL, unit = c("month", "quarter", "year"), anchor = c("start", "end"),
                           start = NULL, skip = FALSE, thresh = NULL, thresh_type = c("absolute", "relative"),
                           event_col = NULL, event_mode = c("additional", "replace"), event_weight = NULL) {
  who <- "rebalance_plan"
  days <- .blk_days(who, days)
  unit <- .sl_arg(unit, "rebalance_plan"); anchor <- .sl_arg(anchor, "rebalance_plan")
  # seit 1.6.4 (mildere Regel): NULL oder eine einzelne endliche Zahl >= 1 bis
  # zur Obergrenze; gebrochene Werte wie 1.5 laufen weiter wie bisher (Schritt wie seq(by = "<span> months"))
  # seit 1.6.4 ganze Zahl (bis 1.6.3 1.5 wie 1) bis zur Obergrenze; eine
  # Meldung (ganz_bis) statt zweier Formen
  chk_int1(span, who, "span", lo = 1, hi = .blk_span_max(unit), null_ok = TRUE)
  .blk_start(who, start)
  .blk_lgl(who, skip, "skip")
  .blk_num(who, thresh, "thresh", "NULL oder eine einzelne endliche Zahl >= 0 in Prozent (z. B. 5)", null_ok = TRUE)
  .blk_frac_warn(who, thresh, "thresh", hi = 0.2)
  thresh_type <- .sl_arg(thresh_type, "rebalance_plan")
  if (is.null(event_col) && !missing(event_mode))
    warning(chk_msg("a.m_rebalance_plan"), call. = FALSE)
  event_mode <- .sl_arg(event_mode, "rebalance_plan")
  if (!is.null(event_col) && (!is.character(event_col) || length(event_col) != 1L || is.na(event_col) || !nzchar(event_col)))
    chk_stop("a.m_rebalance_plan_2")
  if (is.null(event_col) && !is.null(event_weight))
    warning(chk_msg("a.m_rebalance_plan_3"), call. = FALSE)
  # seit 1.6.4: event_weight benannt, je Asset ein Spaltenname (die Spalten prueft simulation())
  if (!is.null(event_weight)) {
    ew <- if (is.list(event_weight) && !is.data.frame(event_weight)) event_weight
          else if (is.character(event_weight) && is.null(dim(event_weight))) as.list(event_weight) else NULL
    nm <- names(event_weight)
    if (is.null(ew) || !length(ew) || is.null(nm) || anyNA(nm) || any(!nzchar(nm)) || anyDuplicated(nm) ||
        !all(vapply(ew, function(v) is.character(v) && length(v) == 1L && !is.na(v) && nzchar(v), TRUE)))
      chk_stop("e1.event_weight", who)
  }
  structure(list(span = span, days = days, unit = unit, anchor = anchor, start = start, skip = skip, thresh = thresh,
                 thresh_type = thresh_type, event_col = event_col, event_mode = event_mode, event_weight = event_weight),
            class = "SimLevRebalancePlan")
}

#' @export
#' @noRd
print.SimLevRebalancePlan <- function(x, ...) {
  ev <- !is.null(x$event_col)
  repl <- ev && identical(x$event_mode, "replace")
  rows <- list("Termine" = if (repl) "keine (nur Ereignisse)" else .blk_sched_text(x$span, x$unit, x$days, x$anchor),
               "Ereignisse" = if (!ev) "keine"
                              else sprintf("Spalte '%s' (%s)", x$event_col,
                                           if (repl) "statt der Termine" else "zus\u00e4tzlich zu den Terminen"))
  if (ev && !is.null(x$event_weight)) {
    w <- x$event_weight
    rows[["Gewichte"]] <- paste(sprintf("%s = %s", names(w), vapply(w, as.character, "")), collapse = ", ")
  }
  rows[["Toleranzband"]] <- if (is.null(x$thresh)) "keines (an jedem Termin)"
                            else sprintf("%s %s", .blk_fmt(x$thresh),
                                         if (identical(x$thresh_type, "relative")) "% des Zielgewichts" else "Prozentpunkte")
  if (!repl) rows[["Bezugsdatum"]] <- .blk_start_text(x$start)
  rows[["Erster Simulationstag"]] <- if (isTRUE(x$skip)) "ausgelassen" else "mit Termin"
  .blk_print("Rebalancing (rebalance_plan)", rows)
  invisible(x)
}

# ── split_rule ────────────────────────────────────────────────────────────────

#' Splits fuer simulation()
#' @export
#' @noRd
split_rule <- function(thresh) {
  if (missing(thresh)) thresh <- NULL
  st <- unlist(thresh)
  if (!is.numeric(st) || length(st) != 2L || anyNA(st))
    chk_stop("a.m_split_rule")   # seit 1.6.4 ohne Eingabewert
  if (!(st[1] < 100 && 100 < st[2]))
    warning(chk_msg("a.m_split_rule_2", format(st[1]), format(st[2])), call. = FALSE)
  structure(list(thresh = st), class = "SimLevSplitRule")
}

#' @export
#' @noRd
print.SimLevSplitRule <- function(x, ...) {
  .blk_print("Splits (split_rule)",
             list("Split" = sprintf("\u00fcber %s auf Kurs 100", .blk_fmt(x$thresh[2])),
                  "Zusammenlegung" = sprintf("unter %s auf Kurs 100", .blk_fmt(x$thresh[1]))))
  invisible(x)
}

# ── tax_profile und Teile ─────────────────────────────────────────────────────

#' Einkommen mit festem Grenzsteuersatz (fuer tax_profile(income =))
#' @export
#' @noRd
income_rate <- function(marginal_rate, soli_rate = 0) {
  who <- "income_rate"
  if (missing(marginal_rate)) marginal_rate <- NULL
  .blk_num(who, marginal_rate, "marginal_rate", "eine einzelne Zahl in Prozent von 0 bis 50 (z. B. 42)")
  .blk_frac_warn(who, marginal_rate, "marginal_rate")
  if (marginal_rate > 50)
    chk_stop("e.grenzsteuersatz")
  .blk_num(who, soli_rate, "soli_rate", "eine einzelne endliche Zahl >= 0 in Prozent (z. B. 5.5; 0 = ohne Soli)")
  .blk_frac_warn(who, soli_rate, "soli_rate")   # seit 1.6.5
  structure(list(marginal_rate = marginal_rate, soli_rate = soli_rate), class = "SimLevIncomeRate")
}

#' Einkommen mit Einkommensteuertarif (fuer tax_profile(income =))
#' @export
#' @noRd
income_tariff <- function(taxable_income, tariff = NULL) {
  if (missing(taxable_income) || is.null(taxable_income))
    chk_stop("a.m_income_tariff")
  .check_taxable_income(taxable_income, integer(0), who = "income_tariff", plan_ok = TRUE)   # auch je Planjahr
  if (!is.null(tariff) && !inherits(tariff, "SimLevTaxTariff")) {
    if (is.character(tariff) && length(tariff) == 1L && !is.na(tariff)) tariff <- tax_tariff(tariff)
    else chk_stop("a.m_income_tariff_2")
  }
  structure(list(taxable_income = taxable_income, tariff = tariff), class = "SimLevIncomeTariff")
}

#' Freibetrag jaehrlich ausschoepfen (fuer tax_profile(harvest =))
#' @export
#' @noRd
harvest_rule <- function(day = "12-15", loss_pot = TRUE, cost_check = TRUE) {
  # seit 1.6.4 ausdruecklich nur Ziffern 0-9 (Python und Julia nahmen fremde Ziffern und ein Zeilenende an)
  # seit 1.6.4 Monat 01-12 und Tag 01-31 (bis 1.6.3 z. B. "00-15" = ab Jahresbeginn, "13-01" = nie)
  if (!is.character(day) || length(day) != 1L || is.na(day) ||
      !grepl("^(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$", day) || day >= "12-31")
    chk_stop("a.m_harvest_rule")   # seit 1.6.4 mit den Bereichen (F8)
  .blk_lgl("harvest_rule", loss_pot, "loss_pot")
  .blk_lgl("harvest_rule", cost_check, "cost_check")
  # seit 1.7.0: Pruefung der Kosten; Feld nur, wenn nicht der Standard (sonst derselbe Baustein wie bis 1.6.6)
  structure(c(list(day = day, loss_pot = loss_pot), if (!isTRUE(cost_check)) list(cost_check = FALSE)),
            class = "SimLevHarvestRule")
}

.blk_income_text <- function(x) {
  if (is.null(x)) return("nicht angegeben")
  if (inherits(x, "SimLevIncomeRate"))
    return(sprintf("Grenzsteuersatz %s %%%s", .blk_fmt(x$marginal_rate),
                   if (x$soli_rate != 0) sprintf(" mit Soli %s %%", .blk_fmt(x$soli_rate)) else ""))
  ti <- x$taxable_income
  sprintf("Tarif (%s, zvE %s)", if (is.null(x$tariff)) "mitgelieferte Tarifdatei" else "eigener Tarif",
          if (is.numeric(ti) && length(ti) == 1L && is.null(names(ti))) sprintf("%s EUR je Jahr", .blk_fmt(ti))
          else "je Kalenderjahr")
}

.blk_harvest_text <- function(x) {
  if (is.null(x)) return("nein")
  sprintf("j\u00e4hrlich ab %s, Verlusttopf %s%s", x$day, if (isTRUE(x$loss_pot)) "mitgenutzt" else "nicht genutzt",
          if (isFALSE(x$cost_check)) ", ohne Kostenpr\u00fcfung" else "")
}

#' @export
#' @noRd
print.SimLevIncomeRate <- function(x, ...) {
  .blk_print("Einkommen (income_rate)",
             list("Grenzsteuersatz" = sprintf("%s %%", .blk_fmt(x$marginal_rate)),
                  "Soli" = if (x$soli_rate != 0) sprintf("%s %%", .blk_fmt(x$soli_rate)) else "ohne"))
  invisible(x)
}

#' @export
#' @noRd
print.SimLevIncomeTariff <- function(x, ...) {
  ti <- x$taxable_income
  .blk_print("Einkommen (income_tariff)",
             list("zvE" = if (is.numeric(ti) && length(ti) == 1L && is.null(names(ti))) sprintf("%s EUR je Jahr", .blk_fmt(ti))
                          else "je Kalenderjahr",
                  "Tarif" = if (is.null(x$tariff)) "mitgelieferte Tarifdatei" else "eigener Tarif"))
  invisible(x)
}

#' @export
#' @noRd
print.SimLevHarvestRule <- function(x, ...) {
  .blk_print("Freibetrag nutzen (harvest_rule)",
             list("Termin" = sprintf("j\u00e4hrlich ab %s (MM-TT, n\u00e4chster Handelstag)", x$day),
                  "Verlusttopf" = if (isTRUE(x$loss_pot)) "mitgenutzt" else "nicht genutzt",
                  "Kosten" = if (isFALSE(x$cost_check)) "ohne Pr\u00fcfung"
                             else "nur ernten, wenn die Steuerersparnis Spread und Geb\u00fchren \u00fcbersteigt"))
  invisible(x)
}

#' Persoenliche Besteuerung fuer simulation()
#' @export
#' @noRd
tax_profile <- function(rate = 26.375, church_tax = 0, sparer_pauschbetrag = 1000, private_sale_threshold = 1000,
                        base_rate = NULL, guenstigerpruefung = FALSE, income = NULL, harvest = NULL) {
  who <- "tax_profile"
  if (!is.numeric(rate) || length(rate) != 1L || is.na(rate) || rate < 0 || rate > 100)
    chk_stop("e.steuersatz")
  .blk_frac_warn(who, rate, "rate")
  if (!is.null(church_tax)) {
    if (!is.numeric(church_tax) || length(church_tax) != 1L || is.na(church_tax) || church_tax < 0 || church_tax > 100)
      chk_stop("a.m_tax_profile")
    if (church_tax > 0 && church_tax < 1)
      warning(chk_msg("e.kirchensteuer_anteil", format(church_tax), format(church_tax), format(church_tax * 100)),
              call. = FALSE)
    else if (church_tax > 9)
      warning(chk_msg("e.kirchensteuer_hoch", format(church_tax)), call. = FALSE)
    if (church_tax > 0 && !missing(rate))
      chk_stop("a.m_tax_profile_2")
  }
  .blk_num(who, sparer_pauschbetrag, "sparer_pauschbetrag", "eine einzelne endliche Zahl >= 0 (EUR je Jahr, z. B. 1000; 0 = ohne)")
  .blk_num(who, private_sale_threshold, "private_sale_threshold", "eine einzelne endliche Zahl >= 0 (Freigrenze in EUR, z. B. 1000)")
  if (is.character(base_rate)) {
    if (length(base_rate) != 1L || is.na(base_rate) || !nzchar(base_rate))
      chk_stop("a.m_tax_profile_3")
  } else {
    if (!is.null(base_rate) && (!is.numeric(base_rate) || length(base_rate) != 1L || !is.finite(base_rate)))
      chk_stop("a.m_tax_profile_3")
    .blk_frac_warn(who, base_rate, "base_rate", hi = 0.05)
  }
  .blk_lgl(who, guenstigerpruefung, "guenstigerpruefung")
  if (!is.null(income) && !inherits(income, c("SimLevIncomeRate", "SimLevIncomeTariff")))
    chk_stop("a.m_tax_profile_4")
  if (!is.null(harvest) && !inherits(harvest, "SimLevHarvestRule"))
    chk_stop("a.m_tax_profile_5")
  structure(list(rate = rate, church_tax = church_tax, sparer_pauschbetrag = sparer_pauschbetrag,
                 private_sale_threshold = private_sale_threshold, base_rate = base_rate,
                 guenstigerpruefung = guenstigerpruefung, income = income, harvest = harvest),
            class = "SimLevTaxProfile")
}

#' @export
#' @noRd
print.SimLevTaxProfile <- function(x, ...) {
  ct <- x$church_tax %||% 0
  br <- x$base_rate
  .blk_print("Steuern (tax_profile)",
             list("Abgeltungsteuer" = if (ct > 0) sprintf("mit Kirchensteuer %s %% (Satz nach \u00a7 32d Abs. 1 EStG)", .blk_fmt(ct))
                                      else sprintf("%s %%", .blk_fmt(x$rate)),
                  "Sparer-Pauschbetrag" = if (x$sparer_pauschbetrag == 0) "keiner"
                                          else sprintf("%s EUR je Jahr", .blk_fmt(x$sparer_pauschbetrag)),
                  "Freigrenze \u00a7 23" = sprintf("%s EUR", .blk_fmt(x$private_sale_threshold)),
                  "Basiszins" = if (is.null(br)) "keiner (keine Vorabpauschale)"
                                else if (is.character(br)) sprintf("Spalte '%s'", br) else sprintf("%s %%", .blk_fmt(br)),
                  "G\u00fcnstigerpr\u00fcfung" = if (isTRUE(x$guenstigerpruefung)) "ja" else "nein",
                  "Einkommen" = .blk_income_text(x$income),
                  "Freibetrag nutzen" = .blk_harvest_text(x$harvest)))
  invisible(x)
}

# ── funds_costs ───────────────────────────────────────────────────────────────

#' Kostenbaustein fuer den Fonds-Wrapper (wrapper_config(costs = ))
#' @export
#' @noRd
funds_costs <- function(fee = 0.95, performance_fee = 5) {
  for (a in c("fee", "performance_fee")) {
    x <- get(a)
    if (!is.numeric(x) || length(x) != 1L || is.na(x) || x < 0 || x > 100)
      chk_stop("a.m_funds_costs", a, if (a == "fee") "0.95 f\u00fcr 0,95 % p. a." else "5 f\u00fcr 5 %")
  }
  .blk_frac_warn("funds_costs", performance_fee, "performance_fee")   # seit 1.6.5; fee nicht (0.95 ueblich)
  structure(list(fee = fee, performance_fee = performance_fee), class = "SimLevFundsCosts")
}

#' @export
#' @noRd
print.SimLevFundsCosts <- function(x, ...) {
  .blk_print("Fondskosten (funds_costs)",
             list("Fondskosten" = sprintf("%s %% p. a.", .blk_fmt(x$fee)),
                  "Performancegeb\u00fchr" = sprintf("%s %% des Wertzuwachses \u00fcber dem H\u00f6chststand", .blk_fmt(x$performance_fee))))
  invisible(x)
}

# ── Uebersetzer ───────────────────────────────────────────────────────────────

#' Bausteine in die internen Werte der Engine uebersetzen
#'
#' Zweck: simulation() prueft die Klassen der Bausteine und uebersetzt sie in die Argumente der Engine
#' (.simulation_flat), die unveraendert rechnet.
#' Eingabe: costs, dca, rebalance, splits, tax (Bausteine oder NULL).
#' Ausgabe: benannte Liste der Engine-Argumente.
#' Rebalancing: rebalance_plan() heisst balance_mode = TRUE; nur mit event_col, event_mode = "replace"
#' und skip = TRUE wird balance_mode = FALSE (kein Umschichten am ersten Tag, nur an Ereignistagen).
#' Sparer-Pauschbetrag: sparer_pauschbetrag = 0 heisst ohne Freibetrag (use_sparer_pauschbetrag = FALSE).
#' @keywords internal
#' @noRd
.sim_from_blocks <- function(costs, dca, rebalance, splits, tax) {
  .blk_check(costs, "SimLevSimCosts", "costs", "sim_costs")
  .blk_check(dca, "SimLevDcaPlan", "dca", "dca_plan")
  .blk_check(rebalance, "SimLevRebalancePlan", "rebalance", "rebalance_plan")
  .blk_check(splits, "SimLevSplitRule", "splits", "split_rule")
  .blk_check(tax, "SimLevTaxProfile", "tax", "tax_profile")
  a <- list(order_fee = costs$order_fee, dca_fee = costs$dca_fee)
  if (!is.null(costs$custody_fee)) a$custody_fee <- costs$custody_fee   # seit 1.6.5
  if (!is.null(dca))
    a <- c(a, list(dca_mode = TRUE, dca_value = dca$value, dca_span = dca$span, dca_days = dca$days,
                   dca_unit = dca$unit, dca_anchor = dca$anchor, dca_start = dca$start, dca_skip = dca$skip,
                   balance_dca = dca$fill_deficits, dca_drawdown = dca$drawdown %||% "twr_index",
                   dca_extra = dca$extra %||% 0))   # extra: intern (planning_lumpsum_vs_dca, seit 1.7.0)
  if (!is.null(rebalance)) {
    events_only <- !is.null(rebalance$event_col) && identical(rebalance$event_mode, "replace")
    a <- c(a, list(balance_mode = !(events_only && isTRUE(rebalance$skip)), balance_span = rebalance$span,
                   balance_days = rebalance$days, balance_unit = rebalance$unit, balance_anchor = rebalance$anchor,
                   balance_start = rebalance$start, balance_skip = rebalance$skip, balance_thresh = rebalance$thresh,
                   balance_thresh_type = rebalance$thresh_type, event_col = rebalance$event_col,
                   event_mode = rebalance$event_mode, event_weight = rebalance$event_weight))
  }
  if (!is.null(splits)) a <- c(a, list(split_mode = TRUE, split_thresh = splits$thresh))
  if (!is.null(tax)) {
    br <- tax$base_rate
    a <- c(a, list(tax_mode = "person", tax_rate = tax$rate, church_tax = tax$church_tax,
                   sparer_pauschbetrag = tax$sparer_pauschbetrag, use_sparer_pauschbetrag = tax$sparer_pauschbetrag > 0,
                   private_sale_threshold = tax$private_sale_threshold,
                   base_rate = if (is.character(br)) NULL else br, base_rate_flex = is.character(br),
                   base_rate_data = if (is.character(br)) br,
                   use_guenstigerpruefung = tax$guenstigerpruefung))
    inc <- tax$income
    if (inherits(inc, "SimLevIncomeRate"))
      a <- c(a, list(marginal_tax_rate = inc$marginal_rate, include_soli_on_income_tax = inc$soli_rate != 0,
                     soli_rate_income_tax = inc$soli_rate))
    else if (inherits(inc, "SimLevIncomeTariff"))
      a <- c(a, list(taxable_income = inc$taxable_income, tax_tariff = inc$tariff))
    if (!is.null(tax$harvest))
      a <- c(a, list(harvest_mode = TRUE, harvest_day = tax$harvest$day, harvest_loss_pot = tax$harvest$loss_pot,
                     harvest_cost_check = !isFALSE(tax$harvest$cost_check)))
  }
  a
}

#' simulation() mit sim_args aufrufen
#' @keywords internal
#' @noRd
.sim_call <- function(data, strategy, args) {
  # seit 1.6.5: in einer Studie ueber den Studienkern (R/sim_prepared.R), bitgleich
  if (isTRUE(.sim_study_env$on)) return(.sim_call_study(data, strategy, args))
  do.call(simulation, c(list(data = data, strategy = strategy), args))
}
