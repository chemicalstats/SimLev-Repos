# =============================================================================
# SimLev - Grundfunktionen der Engine (aus simulation.R ausgelagert)
# =============================================================================
# Terminangaben (Termine rechnet core/prepare_core_impl.h), Tarifweg (Jahresrechnung in R, Referenz des Tarifkerns
# core/tariff_core_impl.h), Kennzahlen und Gebuehrenangaben, die simulation()
# (simulation.R) und die Phasen in sim_*.R nutzen. Die Handels- und Steuerfunktionen
# der Tagesschleife rechnet der C++-Kern (sim_engine.R).
# Gegenstuecke: python/simlev/_sim_base.py und julia/src/engine.jl.
# =============================================================================

# ═══════════════════════════════════════════════════════════════════════════════
# HILFSFUNKTIONEN UND HAUPTSIMULATION
# ═══════════════════════════════════════════════════════════════════════════════
# Funktionen fuer Asset-Konfiguration und Strategie stehen in eigenen Dateien:
# - asset_config.R
# - strategy.R
# ═══════════════════════════════════════════════════════════════════════════════

#--------> Hilfsfunktion zur Erstellung von Rebalance- und DCA-Flags:
# die Termine rechnet der Kern core/prepare_core_impl.h (dates_flags, Monatsarithmetik wie seq.Date);
# R prueft und wandelt die Angaben (.sched_spec) wie bisher calculate_dates_flags.
calculate_dates_flags <- function(mode, span, unit, days, dates, value = NULL, anchor, start_date, skip_start, liquidate){
  sc <- .sched_spec(mode, span, unit, days, dates, value, anchor, start_date, skip_start)
  .Call(C_sim_dates_flags, list(dates = as.numeric(dates), si = sc$si, start = sc$start, days = sc$days,
                                dcode = sc$dcode, liquidate = if (sc$si[1L] && liquidate) 1L else 0L))
}

#' Angaben eines Terminplans fuer den Kern
#'
#' Zweck: die Pruefungen und Umwandlungen von calculate_dates_flags (bis 1.3.0 in R gerechnet): ohne
#' Termine (mode, unit, value), span-Vorgabe, match.arg, Startdatum; den Schritt liest R aus
#' "<span> months" bzw. "<span> years" wie seq.Date, und was seq() dort ablehnt (span ohne ganze Zahl >= 1,
#' Start nach dem letzten Tag), meldet seq() selbst. Den Tag von days fuer anchor = "start" liest
#' as.Date("2000-1-<days>", "%Y-%m-%d") (gleiche Regeln wie as.Date(paste(Jahr, Monat, days)); 0 = NA).
#' Ausgabe: list(si = c(on, years, quarter, end, skip, has_days, step), start, days, dcode).
#' @keywords internal
#' @noRd
.sched_spec <- function(mode, span, unit, days, dates, value, anchor, start_date, skip_start) {
  if(!mode || is.null(unit) || (!is.null(value) && value <= 0)){
    return(list(si = integer(7), start = 0, days = NULL, dcode = NULL))
  }
  if (is.null(span)) span <- 1   # sinnvoller Default statt stillem No-Op
  unit   <- match.arg(unit,   c("month", "quarter", "year"))
  anchor <- match.arg(anchor, c("start", "end"))
  # seit 1.6.7 nach der Regel von .to_date() wie die Pruefung in dca_plan()/rebalance_plan(): Datum-Uhrzeit als
  # Kalendertag der eigenen Zeitzone (bis 1.6.6 as.Date: oestlich von UTC einen Tag zu frueh)
  start_date <- if(is.null(start_date)) min(dates) else .to_date(start_date, "start")
  first <- as.Date(format(start_date, if (unit == "year") "%Y-01-01" else "%Y-%m-01"))
  by <- if (unit == "year") paste(span, "years") else paste(if (unit == "month") span else span * 3, "months")
  step <- if (length(by) == 1L) suppressWarnings(as.integer(strsplit(by, " ", fixed = TRUE)[[1L]][1L])) else NA
  on <- 1L
  if (is.na(step) || step < 1L || first > max(dates)) {   # seq() meldet den Fehler (Aufruf wie bis 1.3.0) bzw. liefert hoechstens first
    base_seq <- if (unit == "year") seq(from = as.Date(format(start_date, "%Y-01-01")), to = max(dates), by = paste(span, "years"))
                else seq(from = as.Date(format(start_date, "%Y-%m-01")), to = max(dates),
                         by = paste(if (unit == "month") span else span * 3, "months"))
    on <- as.integer(length(base_seq) > 0L)
    step <- 1L
  }
  dcode <- if (!is.null(days)) {
    z <- as.integer(unclass(as.Date(paste0("2000-1-", days), format = "%Y-%m-%d")) - 10956)
    z[is.na(z)] <- 0L
    z
  }
  list(si = c(on, unit == "year", unit == "quarter", anchor == "end", if (skip_start) 1L else 0L, !is.null(days), step),
       start = as.numeric(start_date), days = if (!is.null(days)) as.numeric(days), dcode = dcode)
}

#--------> Tarifweg (income_tariff()): Hilfsfunktionen zur Jahresrechnung
# rechnet die Tagesengine den Jahresabschluss im Kern (tariff_core_impl.h); die R-Referenz .tariff_close mit
# .tariff_base/.tariff_full/.tariff_diff liegt seit 1.6.7 als Orakel in tests/werkzeuge/gleichlauf/tariff_ref.R.
#' taxable_income pruefen: eine Zahl (alle Jahre), nach Jahr benannter Vektor oder data.frame (Jahr, Betrag)
#' @param x Eingabe taxable_income
#' @param years Ganzzahlen. Kalenderjahre der Simulation (jedes muss vorkommen)
#' @param plan_ok Logisch. ein Vektor ohne Namen (ein Wert je Planjahr von withdrawal_simulation()) ist
#'   zulaessig (income_tariff()); simulation() prueft ohne (Fehler: nach Kalenderjahren benennen)
#' @return Liste all (Zahl fuer alle Jahre oder NULL) und by_year (benannter Vektor oder NULL); mit plan_ok
#'   und einem Vektor ohne Namen beide NULL
#' @keywords internal
#' @noRd
.check_taxable_income <- function(x, years, who = "simulation", plan_ok = FALSE) {
  form <- "eine Zahl (zvE in EUR f\u00fcr alle Jahre), ein nach Kalenderjahren benannter Zahlenvektor (z. B. c(\"2024\" = 50000, \"2025\" = 52000)) oder ein data.frame mit den Spalten year und taxable_income"
  if (is.data.frame(x)) {
    nm <- tolower(names(x))
    yc <- match(c("year", "jahr"), nm); yc <- yc[!is.na(yc)][1]
    vc <- match(c("taxable_income", "betrag", "amount", "zve"), nm); vc <- vc[!is.na(vc)][1]
    if (is.na(yc) || is.na(vc)) {
      if (ncol(x) != 2L) chk_stop("a.m_check_taxable_income", who, paste(names(x), collapse = ", "))
      yc <- 1L; vc <- 2L
    }
    for (j in c(yc, vc)) if (is.factor(x[[j]])) chk_stop("spalte_faktor", who, names(x)[j])   # bis 1.6.3 Jahr still als Text
    if (!is.numeric(x[[vc]])) chk_stop("a.m_check_taxable_income_2", who, names(x)[vc])
    # seit 1.6.5: fehlendes Jahr mit eigener Meldung, in allen drei Sprachen gleich
    if (anyNA(x[[yc]])) chk_stop("a.zve_jahr_na", who, which(is.na(x[[yc]]))[1], names(x)[yc])
    x <- stats::setNames(as.numeric(x[[vc]]), as.character(x[[yc]]))
  }
  if (!is.numeric(x) || !length(x) || is.matrix(x))
    chk_stop("a.m_check_taxable_income_3", who, form)   # seit 1.6.4 ohne Eingabewert
  if (any(!is.finite(x))) {
    i <- which(!is.finite(x))[1]
    chk_stop("a.m_check_taxable_income_4", who, if (!is.null(names(x))) sprintf(" (f\u00fcr %s)", names(x)[i]) else "")   # seit 1.6.4 ohne den Wert
  }
  if (length(x) == 1L && is.null(names(x))) return(list(all = unname(as.numeric(x)), by_year = NULL))
  if (plan_ok && is.null(names(x))) return(list(all = NULL, by_year = NULL))
  if (is.null(names(x)) || any(is.na(names(x)) | names(x) == ""))
    stop(chk_msg("m.check_taxable_income", who, length(x), form, if (is.null(names(x))) " (ein Vektor ohne Namen, ein Wert je Planjahr, gilt nur in withdrawal_simulation())" else ""),
         call. = FALSE)
  yy <- suppressWarnings(as.integer(trimws(names(x))))
  if (anyNA(yy) || any(as.character(yy) != trimws(names(x))))
    chk_stop("a.m_check_taxable_income_5", who, names(x)[which(is.na(yy) | as.character(yy) != trimws(names(x)))[1]])
  if (anyDuplicated(yy)) stop(chk_msg("m.check_taxable_income_2", who, yy[anyDuplicated(yy)]), call. = FALSE)
  miss <- setdiff(years, yy)
  if (length(miss))
    stop(chk_msg("m.check_taxable_income_3", who, if (length(miss) == 1L) "Simulationsjahr" else "Simulationsjahre", paste(miss, collapse = ", "), paste(sort(yy), collapse = ", "), min(years), max(years)), call. = FALSE)
  list(all = NULL, by_year = stats::setNames(unname(as.numeric(x)), as.character(yy)))
}

# Spalten einer Jahreszeile des Tarifwegs (Folge TR_* in core/tariff_core_impl.h): tax_report$tariff_years von
# simulation(), tariff_years von withdrawal_simulation() (dort mit Spalte path davor), .tariff_close
.TARIFF_YEAR_COLS <- c("year", "taxable_income", "church_tax_paid_deductible", "church_tax_refunded",
                       "church_tax_net_deduction", "taxable_income_net", "deduction_effect", "gain_p23",
                       "income_tax_p23", "soli_p23", "church_tax_p23", "tax_p23", "capital_income", "abgeltung_burden",
                       "church_tax_withheld_k", "tariff_income_tax_k", "tariff_soli_k", "tariff_church_tax_k",
                       "tariff_burden", "burden_without_gp", "burden_with_gp", "guenstiger", "settlement", "refund",
                       "church_tax_settlement_next_year")

#' Jahreszeilen des Tarifwegs als data.frame (seit 1.6.3 Spalte fuer Spalte statt data.frame() je Jahr und rbind;
#' gleiches Objekt: year ganzzahlig, guenstiger logisch, sonst Zahlen, Zeilennamen 1..k)
#' @param rw Matrix mit einer Spalte je Jahr und den Zeilen in der Folge .TARIFF_YEAR_COLS (Ausgabe des Kerns)
#' @return data.frame, NULL ohne Jahr
#' @keywords internal
#' @noRd
.tariff_years_frame <- function(rw) {
  if (!ncol(rw)) return(NULL)
  d <- lapply(seq_len(nrow(rw)), function(j) rw[j, ])
  names(d) <- .TARIFF_YEAR_COLS
  d$year <- as.integer(d$year); d$guenstiger <- d$guenstiger != 0
  structure(d, row.names = .set_row_names(ncol(rw)), class = "data.frame")
}

#--------> Hilfsfunktion: geldgewichtete Jahresrendite (interner Zinsfuss, XIRR):
#' Interner Zinsfuss p. a. aus datierten Einzahlungen und Endwert
#'
#' Loest \eqn{\sum_j a_j (1 + r)^{T - t_j} = V} (Einzahlungen \eqn{a_j} zu den Zeitpunkten
#' \eqn{t_j} in Jahren ab Start, Kalendertage / 365.25 wie die CAGR, Endwert \eqn{V} bei \eqn{T}).
#' Nur mit dem Startwert bei \eqn{t = 0} ist die Loesung \eqn{(V / a_1)^{1/T} - 1}, die CAGR.
#' Brent-Verfahren (wie stats::uniroot, im Kern core/evaluate_core_impl.h) in \eqn{u = T \log(1 + r)}; die Klammer wird auf einem Raster
#' \eqn{u \in [-200, 200]} gesucht (erste Vorzeichenwende; bei reinen Einzahlungen ist die
#' Funktion monoton und die Nullstelle eindeutig). Liegt die Nullstelle unter -200
#' (Beinahe-Totalverlust), wird die untere Grenze verdoppelt, bis ein Vorzeichenwechsel
#' vorliegt oder \eqn{\exp(u e)} fuer alle Restlaufzeitanteile \eqn{e > 0} unterlaeuft.
#' @param t Zahlenvektor. Zeitpunkte der Einzahlungen in Jahren ab Start (0 = Startwert)
#' @param amount Zahlenvektor. Einzahlungen in EUR (positiv)
#' @param end_value Zahl. Endwert in EUR
#' @param horizon Zahl. Laufzeit T in Jahren
#' @return Rendite p. a. als Anteil; -1 bei Endwert 0, NA ohne Loesung
#' @keywords internal
#' @noRd
.xirr_rate <- function(t, amount, end_value, horizon) {
  # Rechnung im Kern (core/evaluate_core_impl.h, xirr; Brent ueber sl_r_zeroin2 wie
  # stats::uniroot); Warnungen von uniroot mit Text wie bis R 1.3.0, ohne Aufruf
  r <- .Call(C_sim_xirr, as.double(t), as.double(amount),
             if (length(end_value) == 1L) as.double(end_value) else NA_real_,
             if (length(horizon) == 1L) as.double(horizon) else NA_real_)
  for (code in r[[2L]]) .sim_eval_warn(code, numeric(4))
  r[[1L]]
}

#--------> Schiefe und Kurtosis (seit 1.6.7 im Kern: research_vec op 38, sl_num_moments in core/slc_num.h, dieselbe
# Rechnung wie die Auswertung von simulation() und result_analysis()): Summanden (d * d) * d bzw. (d * d) * (d * d),
# Mittel und Streuung wie mean() und sd(); zu wenige Werte, Streuung 0 oder nicht endlich (auch NA mit na.rm = FALSE,
# Inf) ergeben ein logisches NA wie bis 1.6.6
# seit 1.6.7 mit der Rauschschwelle der Auswertung (regel 1 wie simulation() und result_analysis(): eine Streuung im
# Rundungsrauschen gilt als 0, Ergebnis NA; bis 1.6.6 nur Streuung genau 0)
.skew_kurt <- function(x, na.rm, excess) {
  o <- .Call(C_research_vec, 38L, as.double(x), c(if (isTRUE(na.rm)) 1 else 0, if (isTRUE(excess)) 1 else 0, 1), 4)
  o
}

#--------> Uebrige Rechnungen der Engine-Schicht im Kern (seit 1.6.7, research_vec op 64; Arten in
# core/research_core_impl.h bei research_vec): 0 Zahlen des Steuerberichts, 1 summary.SimLevResult, 2 offene Lots
.eng_rv <- function(art, x, par, nout) .research_vec(64L, as.double(x), c(art, par), nout)

#--------> Hilfsfunktion zur Berechnung der Skewness:
calculate_skewness <- function(x, na.rm = TRUE){
  o <- .skew_kurt(x, na.rm, TRUE)
  if (o[3] != 0) return(NA)
  o[1]
}

#--------> Hilfsfunktion zur Berechnung der Kurtosis:
calculate_kurtosis <- function(x, na.rm = TRUE, excess = TRUE){
  o <- .skew_kurt(x, na.rm, excess)
  if (o[4] != 0) return(NA)
  o[2]
}

#--------> Ordergebuehren (Paket-Umgebung; NULL = keine Gebuehr, Engine unveraendert)
.fee_env <- new.env(parent = emptyenv())

#' Gebuehrenangabe normalisieren
#' @param fn,arg Funktion und Argument fuer Meldungen (seit 1.6.4; bis dahin "order_fee/dca_fee" bzw.
#'   ganz ohne Funktionsnamen)
#' @keywords internal
#' @noRd
.fee_spec <- function(x, fn, arg) {
  if (is.null(x)) return(NULL)
  if (is.numeric(x) && length(x) == 1L) x <- list(fixed = x)
  if (!is.list(x)) chk_stop("ut1.gebuehr", fn, arg)
  nm <- names(x)
  # Tippfehler nicht still ignorieren; je Fall eine Meldung aus der Tabelle (bis dahin eine Sammelmeldung)
  if (length(x) && (is.null(nm) || any(nm == ""))) chk_stop("e2.benannt", fn, arg)
  unk <- setdiff(nm, c("fixed", "percent", "min", "max"))
  if (length(unk)) chk_stop("ut1.gebuehr_feld", fn, unk[1L], arg)
  if (anyDuplicated(nm)) chk_stop("e2.doppelt", fn, arg)   # (bis dahin galt still das erste Feld)
  # seit 1.6.4: je Feld eine einzelne Zahl, nicht NA, endlich (max auch Inf); bis 1.6.3 liefen NA, Text
  # und TRUE je Sprache verschieden durch. Negative Werte und min > max meldet die Pruefung danach.
  for (k in nm) {
    v <- x[[k]]
    if (is.null(v)) next
    if (!(is.numeric(v) && length(v) == 1L && !is.na(v) && (is.finite(v) || (k == "max" && v == Inf))))
      chk_stop(if (k == "max") "e1.zahl_inf" else "zahl", fn, paste0(arg, "$", k))
  }
  s <- list(fixed = x$fixed %||% 0, percent = (x$percent %||% 0) / 100, min = x$min %||% 0, max = x$max %||% Inf)
  if (s$fixed < 0 || s$percent < 0 || s$min < 0 || s$max < s$min) chk_stop("ut1.gebuehr_negativ", fn, arg)
  if (s$fixed == 0 && s$percent == 0 && s$min == 0) return(NULL)
  s
}

