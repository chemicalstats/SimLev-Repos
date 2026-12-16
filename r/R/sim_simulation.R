# =============================================================================
# SimLev - Paket zur Portfolio-Simulation
# =============================================================================
#
# @author ChemicalStats von der Mauerstrasse
# @license GPL-3
#
# @description
# Simuliert die Wertentwicklung eines Portfolios nach deutschen Steuerregeln, u. a.:
# - Abgeltungsteuer (pauschale Steuer auf Kapitalertraege, § 20 EStG)
# - Vorabpauschale (jaehrliche Vorabbesteuerung von Fonds, § 18 InvStG)
# - Teilfreistellung (teilweise Steuerfreiheit von Fondsertraegen, § 20 InvStG)
# - § 23 EStG (private Veraeusserungsgeschaefte, lieferbare ETN/ETC)
# - Sparer-Pauschbetrag (Freibetrag, § 20 Abs. 9 EStG)
# - Guenstigerpruefung (§ 32d Abs. 6 EStG) - optional
#
# @section Steuerregime:
# Das Paket unterscheidet drei Steuerregime:
#
# \describe{
#   \item{investment_fund}{
#     ETFs und Investmentfonds nach InvStG.
#     - Teilfreistellung: 30 % bei Aktienfonds, 15 % bei Mischfonds
#       (je Asset als \code{partial_exemption} in Prozent, z. B. 30)
#     - Vorabpauschale: jaehrliche Vorabbesteuerung auf Basis des Basiszinses
#     - Einstandskosten nach FIFO
#   }
#   \item{capital_gains}{
#     Normale Besteuerung von Kapitalertraegen nach § 20 EStG.
#     - Keine Teilfreistellung
#     - Keine Vorabpauschale
#     - Einstandskosten nach FIFO
#     - Verwendet fuer: ETN (nicht lieferbar), Zertifikate
#   }
#   \item{private_sale}{
#     Private Veraeusserungsgeschaefte nach § 23 EStG.
#     - Haltefrist: steuerfrei nach mehr als 1 Jahr
#     - Freigrenze: 1.000 EUR je Jahr (seit 2024)
#     - Es gilt der persoenliche Einkommensteuersatz (nicht die Abgeltungsteuer)
#     - Eigener Verlusttopf (nur mit § 23-Gewinnen verrechenbar)
#     - Verwendet fuer: lieferbare ETN/ETC (physische Lieferung)
#   }
# }
#
# @section Guenstigerpruefung (I3):
# Bei \code{use_guenstigerpruefung = TRUE} wird statt der Abgeltungsteuer (\code{tax_rate},
# Standard 26,375 %, mit Kirchensteuer nach § 32d Abs. 1) der persoenliche Steuersatz angewandt,
# wenn die Belastung einschliesslich Zuschlagsteuern niedriger ist (§ 32d Abs. 6 Satz 1 EStG).
#
# Formel (intern, Saetze nach Division durch 100 als Anteil):
# \code{personal = marginal_tax_rate * (soli_factor + church_tax / 100)} mit soli_factor =
# 1 + soli_rate_income_tax bei \code{include_soli_on_income_tax = TRUE}, sonst 1;
# \code{effective_rate = personal}, wenn \code{personal < tax_rate}, sonst \code{tax_rate}.
#
# @section Tarifweg (taxable_income, tax_tariff):
# Mit \code{taxable_income} (zvE je Kalenderjahr ohne die Ertraege der Simulation) rechnet die Engine
# mit dem Einkommensteuertarif aus einer Datei (tax_tariff(), § 32a Abs. 1 EStG, Soli §§ 3, 4
# SolZG; mitgeliefert VZ 2000 bis 2026, Einzelveranlagung). § 23: ESt-Zuwachs T(zvE + G23) - T(zvE),
# Soli-Zuwachs exakt, KiSt church_tax Prozent des ESt-Zuwachses. Guenstigerpruefung: unterjaehrig
# Abgeltungsteuer, im Jahresabschluss Vergleich der Gesamtbelastung mit und ohne Tarif fuer K,
# Abrechnung (Nachzahlung/Erstattung) am Abrechnungstag. Kirchensteuer als Sonderausgabe im
# Zahlungsjahr (§ 10 Abs. 1 Nr. 4, Abs. 4b Satz 2/3, § 11 EStG): Saldo des KiSt-Bescheids des Vorjahres
# (Zahlung abziehbar, Erstattung verrechnet bzw. hinzugerechnet), bei guenstigerer Tarifbesteuerung
# auch die im Jahr auf K einbehaltene KiSt. Die Rechnung steht im Tarifkern (core/slk_sim_tariff.h, close); die
# R-Fassung .tariff_close() bis 1.6.6 liegt als Orakel in tests/werkzeuge/gleichlauf/tariff_ref.R.
#
# @section Berechnung der Vorabpauschale (T-1):
# Die Vorabpauschale wird je am 31.12. gehaltenem Lot berechnet als (§ 18 Abs. 1-2 InvStG):
# \deqn{VP = max(0, min(Basisertrag, Wertzuwachs)) x Monatsfaktor}
# mit:
# \itemize{
#   \item Basisertrag = Bestand x Kurs zu Jahresbeginn x Basiszins x 0,7
#   \item Wertzuwachs = Bestand x (Kurs am 31.12. - Kurs zu Jahresbeginn)
# }
# Bezug ist fuer jedes Lot der erste im Jahr festgesetzte Kurs (erster nicht aufgefuellter Tag; auch bei Kauf im laufenden
# Jahr; der Kaufkurs spielt keine Rolle). Monatsfaktor = 1 bei Erwerb vor dem
# Jahr, sonst (13 - Kaufmonat) / 12 (Zwoelftelung nach dem Deckel, T-1).
# Basiszins vom ersten Handelstag des Jahres (§ 18 Abs. 4). Zufluss und Steuer
# am ersten Handelstag des Folgejahres mit dessen Toepfen (§ 18 Abs. 3).
#
# Besonderheiten:
# \itemize{
#   \item Ein negativer Basiszins ergibt VP = 0 (nicht negativ).
#   \item Eigene Funktion .calculate_vorabpauschale_tax(). Die VP wird mit dem
#     allgemeinen § 20-Verlusttopf verrechnet (vor dem Sparer-Pauschbetrag),
#     erzeugt aber selbst keinen Verlust.
#   \item Nur Lots, die zum Jahresende noch gehalten werden, zaehlen.
# }
#
# @section Verlustbehandlung nach § 23 EStG:
# Verluste aus privaten Veraeusserungsgeschaeften (Haltedauer bis 1 Jahr) werden
# getrennt gefuehrt:
# \itemize{
#   \item Verluste werden NICHT sofort bei jedem Verkauf verrechnet
#   \item Jahresabrechnung beim Jahreswechsel (Tagesengine, core/slk_sim_engine.h)
#   \item Verlustvortrag nur mit kuenftigen § 23-Gewinnen verrechenbar
#   \item Jahressaldo unter 1.000 EUR (Freigrenze) ist steuerfrei, der Vortrag bleibt
#   \item Ab Erreichen ist der GESAMTE Saldo abzueglich Verlustvortrag steuerpflichtig
#     (nicht nur der Mehrbetrag; BFH IX R 27/04)
# }
#
# @changelog
# 2.1.0 (2025-02-05):
#   - I3: Guenstigerpruefung (§ 32d Abs. 6 EStG) ergaenzt
#   - Behandlung negativer Basiszinsen bei der Vorabpauschale korrigiert
#   - Zeitpunkt der § 23-Verlustverrechnung korrigiert (Jahresende, nicht je Verkauf)
#   - Eigene Funktion .calculate_vorabpauschale_tax() ohne Verlustverrechnung
#     (inzwischen geaendert: Verrechnung mit dem § 20-Verlusttopf)
#   - Vorabpauschale nur fuer Lots, die zum Jahresende gehalten werden
#   - effective_tax_rate fuer die Guenstigerpruefung durchgaengig ergaenzt
#   - Ausfuehrliche Dokumentation ergaenzt
#
# 2.0.0 (2025-01-26):
#   - Unterstuetzung fuer ETN/Zertifikate ergaenzt (Parameter tax_regime)
#   - Sparer-Pauschbetrag eingebunden
#   - Getrennte Verlusttoepfe fuer § 20 und § 23 EStG
#   - marginal_tax_rate fuer den persoenlichen Einkommensteuersatz ergaenzt
#
# 1.x.x (frueher):
#   - Erste Version mit ETF-Unterstuetzung
# =============================================================================

# Hilfe zu simulation(): man/simulation.Rd (von Hand gepflegt, massgeblich fuer Argumente, Rueckgabe und
# Beispiele). Die flachen Argumente der frueheren Schnittstelle (dca_mode, tax_mode, spread als Argument, ...)
# gibt es nicht mehr; ihre Uebersetzung in die Bausteine steht in .simulation_flat und in sim_blocks.Rd.
#' @export
#' @noRd
simulation <- function(data, strategy, start_value = 10000,
                       costs = sim_costs(), dca = NULL, rebalance = NULL, splits = NULL,
                       tax = NULL,
                       risk_free = 0, fractions = TRUE, liquidate = FALSE, details = FALSE, cash_rate = 0) {
  # Bausteine pruefen und in die Argumente der Engine uebersetzen (.sim_from_blocks); die Engine
  # (.simulation_flat) rechnet unveraendert. Bedingungen tragen den Aufruf von simulation().
  sim_call <- sys.call()
  flat <- .sim_from_blocks(costs, dca, rebalance, splits, tax)
  args <- c(if (!missing(data)) list(data = data), if (!missing(strategy)) list(strategy = strategy),
            list(start_value = start_value, risk_free = risk_free, fractions = fractions, liquidate = liquidate,
                 details = details, cash_rate = cash_rate),
            flat, list(.call = sim_call))
  do.call(.simulation_flat, args, quote = TRUE)   # quote: .call ist ein Aufruf und darf nicht ausgewertet werden
}

#' Engine von simulation() mit den internen (flachen) Argumenten
#'
#' Zweck: die Rechnung von simulation(); simulation() ruft sie mit den aus den Bausteinen uebersetzten Werten
#' auf (die Bausteine haben ihre Argumente schon geprueft, Meldungen nennen die Bausteine; einziger
#' Aufrufer, der flache Weg ohne Bausteine mit eigenen Pruefungen ist entfallen).
#' Die Aufrufer mit sim_args (bootstrap_study, param_search, sensitivity_*, planning_lumpsum_vs_dca,
#' tactical_simulation) gehen seit 0.9.0 ueber simulation() (.sim_args_set, .sim_call in sim_blocks.R).
#' @keywords internal
#' @noRd
.simulation_flat <- function(
    data,
    strategy,
    start_value = 10000,
    details = FALSE,
    liquidate = FALSE,
    # DCA
    dca_mode = FALSE,
    dca_value = NULL,
    dca_span = NULL,
    dca_days = NULL,
    dca_unit = c("month", "quarter", "year"),
    dca_anchor = c("start", "end"),
    dca_start = NULL,
    dca_skip = FALSE,
    dca_drawdown = "twr_index",             # seit 1.7.0: Grundlage der Drawdowns mit Sparplan ("twr_index" oder "worth")
    dca_extra = 0,                          # seit 1.7.0: Betrag zusaetzlich zur letzten Rate (planning_lumpsum_vs_dca)
    # Rebalancing
    balance_mode = FALSE,
    balance_span = NULL,
    balance_days = NULL,
    balance_unit = c("month", "quarter", "year"),
    balance_anchor = c("start", "end"),
    balance_start = NULL,
    balance_skip = FALSE,
    balance_dca = FALSE,
    balance_thresh = NULL,
    balance_thresh_type = c("absolute", "relative"),
    # =========================================
    # STEUERN (mit I3: Günstigerprüfung)
    # =========================================
    tax_mode = c("none", "person"),
    tax_rate = 26.375,
    marginal_tax_rate = NULL,
    use_guenstigerpruefung = FALSE,  # <-- NEU: I3
    private_sale_threshold = 1000,
    sparer_pauschbetrag = 1000,
    use_sparer_pauschbetrag = TRUE,
    include_soli_on_income_tax = FALSE,  # Default FALSE (Soli-Freigrenze greift bei den meisten Steuerpflichtigen)
    soli_rate_income_tax = 5.5,          # Soli-Satz in Prozent (5.5 = 5,5 %), nur relevant wenn include_soli_on_income_tax = TRUE
    # Basiszins
    base_rate = NULL,
    base_rate_flex = FALSE,
    base_rate_data = NULL,
    # Sonstiges
    fractions = TRUE,
    risk_free = 0,                # Risk-Free-Jahresrate in Prozent (3 = 3 %) ODER Spaltenname in data
    cash_rate = 0,                # seit 1.7.0: Zins auf Geld im Depot in Prozent p. a. (0 = kein Zins)
    split_mode = FALSE,
    split_thresh = NULL,
    # === Ereignisbasiertes Rebalancing (vorberechnete Trigger-Spalte) ===
    event_col = NULL,                       # Name der TRUE/FALSE-Spalte in 'data'; NULL => rein datumsgetrieben
    event_mode = c("additional", "replace"), # 'additional' = zusaetzlich (OR) zum Kalender; 'replace' = ersetzt ihn
    event_weight = NULL,                    # benannter Vektor Asset->Spaltenname mit Ziel-Gewicht je Event-Tag (optional)
    # === Deutsche Praxis (alle Standardwerte = bisheriges Verhalten) ===
    church_tax = 0,                         # Kirchensteuersatz in Prozent (8 oder 9); passt tax_rate an
    order_fee = NULL,                       # Ordergebuehr: Zahl (fix, EUR) oder list(fixed, percent, min, max)
    dca_fee = NULL,                         # Gebuehr fuer Kaeufe an Sparplantagen (Standard: order_fee)
    custody_fee = NULL,                     # seit 1.6.5: jaehrliche Depotgebuehr (Zahl EUR je Jahr oder list(fixed, percent, min, max))
    harvest_mode = FALSE,                   # jaehrlich Gewinne bis zum Freibetrag realisieren und wieder kaufen
    harvest_day = "12-15",                  # Termin (MM-TT, naechster Handelstag)
    harvest_loss_pot = TRUE,                # Verlusttopf zusaetzlich zum Freibetrag nutzen
    harvest_cost_check = TRUE,              # seit 1.7.0: nur ernten, wenn die Ersparnis Spread und Gebuehren uebersteigt
    # === Einkommensteuertarif (Datei) statt marginal_tax_rate ===
    taxable_income = NULL,                  # zvE je Kalenderjahr OHNE die Ertraege dieser Simulation (EUR)
    tax_tariff = NULL,                      # NULL = mitgelieferte Tarifdatei, Dateipfad oder tax_tariff()-Objekt
    .call                                   # Aufruf fuer Bedingungen (aus simulation())
) {
  # Ablauf in Phasen (interne Funktionen, Uebersicht in sim_validate.R). Fehler und Warnungen, die
  # direkt in einer Phase entstehen, tragen wie bisher den Aufruf von simulation() (.sim_restore_call).
  sim_call <- .call
  # seit 1.6.5 (Studienkern R/sim_prepared.R): in einer Studie merkt sich .sim_call_study einen Lauf, dessen
  # Phasen 1 und 2 ohne Meldung blieben; die Rechnung selbst bleibt unveraendert
  cap <- .sim_prep_cap_take()
  quiet <- TRUE
  seen <- function(cond) if (cap) quiet <<- FALSE
  withCallingHandlers({
   withCallingHandlers({
    # seit 1.7.0: Geldzins (Prozent p. a., Prozent-Konvention wie risk_free); 0 wie bisher kein Zins
    if (is.null(cash_rate)) cash_rate <- 0
    chk_num1(cash_rate, "simulation", "cash_rate", lo = -100, lo_open = TRUE)
    if (cash_rate > 0 && cash_rate < 0.05)
      warning(chk_msg("e.prozent_anteil", "simulation", "cash_rate", format(cash_rate), format(cash_rate),
                      format(cash_rate * 100)), call. = FALSE)
    # 1. Eingabepruefung, Steuer- und Gebuehreneinstellungen
    cfg <- .sim_check_inputs(
      data = data, strategy = strategy, start_value = start_value, details = details,
      dca_mode = dca_mode, dca_value = dca_value, dca_days = dca_days,
      balance_mode = balance_mode, balance_days = balance_days, balance_thresh = balance_thresh,
      balance_thresh_type = balance_thresh_type, tax_mode = tax_mode, tax_rate = tax_rate,
      marginal_tax_rate = marginal_tax_rate, use_guenstigerpruefung = use_guenstigerpruefung,
      private_sale_threshold = private_sale_threshold, sparer_pauschbetrag = sparer_pauschbetrag,
      use_sparer_pauschbetrag = use_sparer_pauschbetrag, include_soli_on_income_tax = include_soli_on_income_tax,
      soli_rate_income_tax = soli_rate_income_tax, base_rate = base_rate,
      fractions = fractions, risk_free = risk_free, split_mode = split_mode,
      split_thresh = split_thresh, event_col = event_col, church_tax = church_tax, order_fee = order_fee,
      dca_fee = dca_fee, harvest_mode = harvest_mode,
      taxable_income = taxable_income, tariff = tax_tariff, liquidate = liquidate)
    cfg$fee_cust <- .fee_spec(custody_fee, "simulation", "custody_fee")   # seit 1.6.5
    # seit 1.7.0: Grundlage der Drawdowns (Kern: 1 Depotwert, 2 twr_index); mit Sparplan nach dca_plan(drawdown),
    # ohne Sparplan der Depotwert (bis 1.6.6 nach dem ersten Zufluss in den Daten)
    cfg$dd_basis <- if (isTRUE(cfg$dca_mode) && !identical(dca_drawdown, "worth")) 2L else 1L

    # 2. Daten, Zentralstruktur sim_mem, Termine und Flags
    cfg$cash_rate <- as.numeric(cash_rate)
    cfg$harvest_cost_check <- !isFALSE(harvest_cost_check)   # seit 1.7.0
    cfg$dca_extra <- as.numeric(dca_extra)                    # seit 1.7.0
    prep <- .sim_prepare_data(cfg$data, cfg$pre_filled, base_rate_flex, base_rate_data)
    sim_mem <- .sim_build_state(prep$data, cfg$strategy, prep$start_date, prep$stopp_date,
                                cfg$sparer_pauschbetrag, cfg$use_sparer_pauschbetrag, cfg$base_rate,
                                base_rate_flex, base_rate_data)
    cal <- .sim_build_calendar(
      data = prep$data, sim_mem = sim_mem, strategy = cfg$strategy, start_date = prep$start_date,
      stopp_date = prep$stopp_date, dca_mode = cfg$dca_mode, dca_span = dca_span,
      dca_unit = dca_unit, dca_days = cfg$dca_days, dca_value = cfg$dca_value, dca_anchor = dca_anchor,
      dca_start = dca_start, dca_skip = dca_skip, balance_mode = cfg$balance_mode, balance_span = balance_span,
      balance_unit = balance_unit, balance_days = cfg$balance_days, balance_anchor = balance_anchor,
      balance_start = balance_start, balance_skip = balance_skip, event_col = cfg$event_col,
      event_mode = event_mode, event_weight = event_weight)
    data <- cal$data
    fl <- cal$flags
    if (!is.null(cfg$event_col)) event_weight <- cal$event_weight
   }, message = seen, warning = seen)

    # 3.-5. Termine, Tages-Flags und Startgewichte, Tagesschleife und Abschluss des letzten
    # Jahres im C++-Kern (sim_engine.R)
    ei <- .sim_engine_input(sim_mem, fl, cfg, data, event_weight, split_thresh, balance_dca, harvest_loss_pot,
                            liquidate, prep$stopp_date, details, harvest_day)
    es <- if (cap && quiet) .sim_prep_capture(sim_call, cfg, prep, sim_mem, fl, data, ei, details, base_rate_flex,
                                               base_rate_data, event_weight)
    eng <- .sim_engine_finish(.Call(C_sim_engine_run, ei$inp), sim_mem, ei, ei$env, fl)
    sim_mem <- eng$sim_mem
    tax_unpaid <- eng$tax_unpaid
    fl$flag_harvest <- eng$flag_harvest
    fl$tax_regimes <- eng$tax_regimes
    .sim_hint_base_rate(cfg, base_rate_flex, fl$tax_regimes, fl$flag_assets)

    # 6. Auswertung im C++-Kern (sim_evaluate.R) und Ergebnisobjekt
    ev <- .sim_evaluate(sim_mem, fl, cfg, data, prep, tax_unpaid, st = es)
    .sim_result(sim_mem, fl, cfg, ev)
  },
  warning = function(w) .sim_restore_call(w, sim_call),
  error = function(e) .sim_restore_call(e, sim_call))
}



#' Anzahl Tage mit Singular/Plural: "1 Tag", "n Tage"
#' @keywords internal
#' @noRd
.n_tage <- function(n) {
  s <- if (is.character(n)) n else sprintf("%d", as.integer(n))   # Text: bereits formatiert (z. B. "%.0f")
  if (identical(s, "1")) "1 Tag" else paste(s, "Tage")
}

#' Text fuer eine nicht definierte Kennzahl (B): "nicht definiert (<Ursache>)" aus undefined_metrics
#' @keywords internal
#' @noRd
.undef_text <- function(x, metric) {
  um <- x$undefined_metrics
  d <- if (is.data.frame(um) && metric %in% um$metric) um$detail[match(metric, um$metric)] else NA_character_
  if (is.na(d)) "nicht definiert" else sprintf("nicht definiert (%s)", d)
}

#' SimLev-Ergebnisse ausgeben
#'
#' Gibt Performance-, Risiko-, Kennzahlen- und Verteilungswerte sowie (wenn mit
#' tax_profile() gerechnet wurde, seit 1.7.0 auch bei 0 EUR) eine Steuerzusammenfassung auf der Konsole aus.
#'
#' @param x Ein Objekt der Klasse SimLevResult
#' @param ... Weitere Argumente (ignoriert)
#'
#' @return x, unsichtbar
#' @export
#' @noRd
print.SimLevResult <- function(x, ...) {
  s <- x$statistics
  cat("\n")
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  cat("                 SimLev Simulationsergebnisse                 \n")
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n\n")
  
  cat("  Wertentwicklung\n")
  cat("  \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\n")
  ext <- isTRUE(x$external_flows)   # Sparplan: CAGR geldgewichtet, Drawdowns zeitgewichtet
  # B: nicht definierte Kennzahl mit Ursache statt "NA"
  pct <- function(v, metric, suffix = "") if (is.na(v)) .undef_text(x, metric) else sprintf("%+.2f%%%s", v * 100, suffix)
  if (ext) {
    cat(sprintf("  CAGR:             %s\n", pct(x$cagr, "cagr", " (geldgewichtet, XIRR)")))
    cat(sprintf("  TTWROR:           %s\n", pct(x$ttwror, "ttwror", " (zeitgewichtet)")))
  } else {
    cat(sprintf("  CAGR:             %s\n", pct(x$cagr, "cagr")))
    cat(sprintf("  TTWROR:           %s\n", pct(x$ttwror, "ttwror")))
  }
  cat(sprintf("  Endwert:          %.2f EUR\n", tail(x$worth, 1)))
  if (ext) cat(sprintf("  Eingezahlt:       %.2f EUR (Start + Sparraten)\n", tail(x$invested, 1)))
  cat("\n")

  cat(if (ext) "  Risiko (zeitgewichtet, ohne Einzahlungseffekte)\n" else "  Risiko\n")
  cat("  \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\n")
  cat(sprintf("  Max. Drawdown:    %.2f%%\n", s$max_drawdown * 100))
  # seit 1.7.0 "je Tag" und "unter dem Hoch" (result_analysis zeigt den mittleren Drawdown je Phase und den
  # laengsten vom Hoch bis zum neuen Hoch)
  cat(sprintf("  Mittl. DD je Tag: %.2f%%\n", s$average_drawdown * 100))
  cat(sprintf("  Ulcer Index:      %.4f\n", s$ulcer_index))
  cat(sprintf("  L\u00e4ngster DD:      %s unter dem Hoch\n", .n_tage(s$longest_drawdown)))
  cat(sprintf("  Mittl. Erholung:  %s\n",   # ohne Wert nur "\u2013"
              if (is.na(s$avg_recovery_time)) "\u2013" else .n_tage(sprintf("%.0f", s$avg_recovery_time))))
  cat("\n")

  cat("  Kennzahlen\n")
  cat("  \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\n")
  fmt_ratio <- function(val) if (is.na(val)) "\u2013" else sprintf("%+.3f", val)
  cat(sprintf("  Sharpe:           %s\n", fmt_ratio(s$sharpe)))
  cat(sprintf("  Sortino:          %s\n", fmt_ratio(s$sortino)))
  cat(sprintf("  Calmar:           %s\n", fmt_ratio(s$calmar)))
  cat(sprintf("  Omega:            %s\n", fmt_ratio(s$omega)))
  cat(sprintf("  Gain/Pain:        %s\n", fmt_ratio(s$gain_to_pain)))
  cat(sprintf("  Serenity:         %s\n", fmt_ratio(s$serenity)))
  cat(sprintf("  Martin Ratio:     %s\n", fmt_ratio(s$martin_ratio)))
  if (ext) cat("  (Calmar, Serenity, Martin mit TTWROR)\n")
  # seit 1.6.5: Hinweis bei Auswertungen ueber weniger als ein Jahr
  if (length(x$worth) < 365) cat("  ", chk_msg("e.kurz_jahr", .n_tage(length(x$worth))), "\n", sep = "")
  cat("\n")

  cat("  Verteilung\n")
  cat("  \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\n")
  cat(sprintf("  Mittel je Tag:    %+.4f%%\n", s$mean * 100))
  cat(sprintf("  Std.-Abw. je Tag: %.4f%%\n", s$sd * 100))
  num3 <- function(v, metric) if (is.na(v)) .undef_text(x, metric) else sprintf("%.3f", v)
  cat(sprintf("  Schiefe:          %s\n", num3(s$skewness, "skewness")))
  cat(sprintf("  W\u00f6lbung:          %s\n", num3(s$kurtosis, "kurtosis")))
  cat("\n")
  
  # seit 1.7.0 sobald mit tax_profile() gerechnet wurde (open_lots vorhanden), auch bei 0 EUR (bis 1.6.6 nur bei
  # gezahlten Steuern)
  if (!is.null(x$tax_report) && (!is.null(x$open_lots) || isTRUE(x$tax_report$total_taxes_paid > 0))) {
    cat("  Steuern\n")
    cat("  \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\n")
    cat(sprintf("  Gezahlte Steuern: %.2f EUR\n", x$tax_report$total_taxes_paid))
    cat(sprintf("  Verlustvortrag:   %.2f EUR (\u00a7 20) / %.2f EUR (\u00a7 23)\n", 
                x$tax_report$loss_carryforward_capital,
                x$tax_report$loss_carryforward_private))
    if (isTRUE(x$tax_report$open_tax_debt > 0))
      cat(sprintf("  Steuerschuld:     %.2f EUR (offen, nicht gedeckt)\n", x$tax_report$open_tax_debt))
    
    if (x$tax_report$sparer_pauschbetrag_annual > 0) {
      cat(sprintf("  SPB genutzt:      %.2f EUR (Ersparnis: %.2f EUR)\n",
                  x$tax_report$sparer_pauschbetrag_used,
                  x$tax_report$sparer_pauschbetrag_tax_saved))
    }
    cat("\n")
  }

  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  
  invisible(x)
}


#' Zusammenfassung von SimLev-Ergebnissen
#'
#' @param object Ein Objekt der Klasse SimLevResult
#' @param ... Weitere Argumente (ignoriert)
#'
#' @return Liste der Klasse summary.SimLevResult mit Kennzahlen (sichtbar; die Ausgabe uebernimmt
#'   print.summary.SimLevResult); Renditen und
#'   Drawdowns als Anteil, invested in EUR:
#'   \describe{
#'     \item{total_return_twr}{zeitgewichtete Gesamtrendite: mit Einzahlungen (Sparplan) letzter Wert
#'       von twr_index minus 1, sonst Endwert / (start_value plus Rate des Starttags) - 1; Kaufkosten am
#'       Starttag zaehlen (seit 1.6.5)}
#'     \item{return_on_invested}{Gewinn je eingezahltem EUR: (Endwert - Eingezahlt) / Eingezahlt mit
#'       Eingezahlt = letzter Wert von invested (Startwert plus Einzahlungen, brutto)}
#'     \item{total_return}{gleichwertiger Alias fuer total_return_twr (aeltere Skripte)}
#'     \item{n_years}{n_days / 365.25, auf zwei Stellen gerundet, mit n_days = Zahl der Zeilen
#'       einschliesslich beider Enden (also bis zu einen Tag mehr als die Spanne vom ersten zum letzten
#'       Datum, mit der cagr rechnet)}
#'     \item{cagr, ttwror}{wie im Ergebnis (mit Einzahlungen cagr geldgewichtet); NA mit Ursache
#'       in undefined_metrics}
#'   }
#'   Die Ausgabe zeigt mit Einzahlungen beide Gesamtrenditen; nicht definierte Kennzahlen als
#'   "nicht definiert (Ursache)".
#' @export
#' @noRd
summary.SimLevResult <- function(object, ...) {
  n_days <- length(object$worth)
  s <- object$statistics
  ext <- isTRUE(object$external_flows)   # Sparplan: Gesamtrendite zeitgewichtet, CAGR geldgewichtet
  # Kennzahlen im Kern (seit 1.7.0, sim_summary): Jahre, Startkapital (eingezahlt am Starttag ohne die
  # Sparraten des Starttags), Gesamtrendite (seit 1.6.5 (M4) Bezug start_value plus Rate des Starttags: Kaufkosten am
  # Starttag zaehlen) und Rendite auf das Eingezahlte; ohne Endwert wie bisher leer
  inv <- !is.null(object$invested)
  fl1 <- if (inv) vapply(object$report, function(r) r[["flows"]][1], numeric(1)) else numeric(0)
  we <- tail(object$worth, 1); tw <- tail(object$twr_index, 1)
  iv <- if (inv) tail(object$invested, 1) else object$worth[1]
  v1 <- function(v) if (length(v)) v[1L] else NA_real_   # erster Wert, leer bzw. NULL als NA (wie v[1])
  z <- .Call(C_sim_summary, as.double(c(fl1, v1(object$worth), v1(we), v1(tw), if (inv) v1(object$invested) else NA_real_,
                                         v1(iv))), length(fl1), n_days, ext, inv, 4L)

  summary_list <- list(
    n_days = n_days,
    n_years = z[1L],
    start_value = object$worth[1],         # Depotwert am Starttag (nach Kaufkosten, mit Rate des Starttags)
    start_capital = z[2L],
    end_value = we,
    total_return_twr = if (length(if (ext) tw else we)) z[3L] else numeric(0),
    return_on_invested = NA_real_,
    total_return = NA_real_,             # Alias fuer total_return_twr (unten gesetzt)
    invested = iv,
    cagr = object$cagr,
    ttwror = object$ttwror,
    # Alle Metriken direkt aus statistics übernehmen (nicht neu berechnen)
    sharpe = s$sharpe,
    sortino = s$sortino,
    calmar = s$calmar,
    omega = s$omega,
    gain_to_pain = s$gain_to_pain,
    serenity = s$serenity,
    martin_ratio = s$martin_ratio,
    max_drawdown = s$max_drawdown,
    average_drawdown = s$average_drawdown,
    ulcer_index = s$ulcer_index,
    longest_drawdown = s$longest_drawdown,
    avg_recovery_time = s$avg_recovery_time,
    statistics = s,
    tax_report = object$tax_report,
    tax_profile = !is.null(object$open_lots),   # seit 1.7.0: mit tax_profile() gerechnet
    undefined_metrics = object$undefined_metrics,
    external_flows = ext
  )
  summary_list$total_return <- summary_list$total_return_twr
  summary_list$return_on_invested <- if (length(we) && length(iv)) z[4L] else numeric(0)
  
  class(summary_list) <- "summary.SimLevResult"
  # summary() druckt nicht mehr selbst; die Ausgabe uebernimmt print.summary.SimLevResult
  # (Konsole: summary(x) zeigt die Zusammenfassung wie bisher, s <- summary(x) bleibt still)
  summary_list
}

#' Zusammenfassung von SimLev-Ergebnissen ausgeben
#'
#' @param x Ein Objekt der Klasse summary.SimLevResult (aus summary())
#' @param ... Weitere Argumente (ignoriert)
#' @return x, unsichtbar
#' @export
#' @noRd
print.summary.SimLevResult <- function(x, ...) {
  summary_list <- x; object <- x; s <- x$statistics; n_days <- x$n_days
  ext <- isTRUE(x$external_flows)
  # Eigene kompakte Ausgabe
  cat("\n")
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  cat("                    SimLev Zusammenfassung                    \n")
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n\n")
  
  cat(sprintf("  Zeitraum:         %s (%.1f Jahre)\n", .n_tage(n_days), summary_list$n_years))
  # Startkapital (start_value) und Depotwert am Starttag (nach Kaufkosten, ggf. mit Sparrate) getrennt
  if (!is.null(summary_list$start_capital) && !is.na(summary_list$start_capital))
    cat(sprintf("  Startkapital:     %.2f EUR\n", summary_list$start_capital))
  cat(sprintf("  Depotwert Starttag: %.2f EUR\n", summary_list$start_value))
  cat(sprintf("  Ende:             %.2f EUR\n", summary_list$end_value))
  pct <- function(v, metric, suffix = "") if (is.na(v)) .undef_text(object, metric) else sprintf("%+.2f%%%s", v * 100, suffix)
  if (ext) {
    cat(sprintf("  Eingezahlt:       %.2f EUR (Start + Sparraten)\n", summary_list$invested))
    cat(sprintf("  Gesamtrendite (zeitgewichtet): %+.2f %%\n", summary_list$total_return_twr * 100))
    cat(sprintf("  Gewinn je eingezahltem EUR:    %+.2f %% (Endwert %.2f EUR / Eingezahlt %.2f EUR - 1)\n",
                summary_list$return_on_invested * 100, summary_list$end_value, summary_list$invested))
    cat(sprintf("  CAGR:             %s\n", pct(summary_list$cagr, "cagr", " (geldgewichtet, XIRR)")))
    cat(sprintf("  TTWROR:           %s\n", pct(summary_list$ttwror, "ttwror", " (zeitgewichtet)")))
  } else {
    cat(sprintf("  Gesamtrendite:    %+.2f%%\n", summary_list$total_return * 100))
    cat(sprintf("  CAGR:             %s\n", pct(summary_list$cagr, "cagr")))
    cat(sprintf("  TTWROR:           %s\n", pct(summary_list$ttwror, "ttwror")))
  }
  cat("\n")
  
  fmt <- function(val, pct = FALSE) {
    if (is.na(val)) return("\u2013")
    if (pct) sprintf("%.2f%%", val * 100) else sprintf("%.3f", val)
  }
  
  metrics <- data.frame(
    Metrik = c("Sharpe", "Sortino", "Calmar", "Omega", "Gain/Pain", 
               "Serenity", "Martin", "Max. DD", "Mittl. DD/Tag", "Ulcer", 
               "L\u00e4ngster DD", "Mittl. Erholung"),
    Wert = c(
      fmt(s$sharpe), fmt(s$sortino), fmt(s$calmar), fmt(s$omega),
      fmt(s$gain_to_pain), fmt(s$serenity), fmt(s$martin_ratio),
      fmt(s$max_drawdown, TRUE), fmt(s$average_drawdown, TRUE), fmt(s$ulcer_index),
      sprintf("%d d", s$longest_drawdown),
      if (is.na(s$avg_recovery_time)) "\u2013" else sprintf("%.0f d", s$avg_recovery_time)
    ),
    stringsAsFactors = FALSE
  )
  
  for (i in seq_len(nrow(metrics))) {
    cat(sprintf("  %s %s\n", format(metrics$Metrik[i], width = 16), metrics$Wert[i]))   # Breite in Zeichen (Umlaute)
  }
  if (ext) cat("  (Drawdowns zeitgewichtet; Calmar, Serenity, Martin mit TTWROR)\n")
  if (n_days < 365) cat("  ", chk_msg("e.kurz_jahr", .n_tage(n_days)), "\n", sep = "")   # seit 1.6.5
  # seit 1.7.0: gezahlte Steuern, sobald mit tax_profile() gerechnet wurde (auch 0 EUR)
  if (isTRUE(x$tax_profile) || isTRUE(x$tax_report$total_taxes_paid > 0))
    cat(sprintf("  %s %.2f EUR\n", format("Gezahlte Steuern", width = 16), x$tax_report$total_taxes_paid))

  cat("\n\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  
  invisible(x)
}
