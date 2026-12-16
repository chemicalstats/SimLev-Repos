# =============================================================================
# Bausteine fuer simulation()
#
# Diese Datei enthaelt: .SIM_TOP, .SIM_BLOCKS, .SIM_BLOCK_CLASS, .SIM_BLOCK_PARAMS, .SIM_SUB, .SIM_CLASS_CTOR,
#   .SIM_FLAT, .sim_path_hint(), .sim_path_text(), .sim_path_ok(), .sim_check_names(), .sim_fields(), .sim_build(),
#   .sim_args_set().
# =============================================================================


# ── Aufrufer von simulation(): sim_args und Pfade ────────────────
#
# sim_args der Aufrufer (bootstrap_study, param_search, param_bootstrap, sensitivity_grid,
# sensitivity_leverage, sensitivity_rebalancing, planning_lumpsum_vs_dca, Zusatzargumente von
# tactical_simulation) sind Argumente von simulation(), also auch Bausteine (dca = dca_plan(...)).
# Raster und Suchraeume sprechen Parameter der Bausteine mit Pfad an: "dca.value",
# "rebalance.thresh", "tax.rate", "tax.income.marginal_rate", "tax.harvest.day". Ein Pfad baut den
# Baustein neu: Grundwerte aus dem vorhandenen Baustein (z. B. aus sim_args), sonst die Standardwerte des
# Konstruktors. Alte flache Namen (bis 0.8.0) ergeben einen Fehler mit dem neuen Baustein (keine Aliasse).

.SIM_TOP <- c("start_value", "costs", "dca", "rebalance", "splits", "tax", "risk_free", "fractions",
              "liquidate", "details", "cash_rate")
.SIM_BLOCKS <- c(costs = "sim_costs", dca = "dca_plan", rebalance = "rebalance_plan", splits = "split_rule",
                 tax = "tax_profile")
.SIM_BLOCK_CLASS <- c(costs = "SimLevSimCosts", dca = "SimLevDcaPlan", rebalance = "SimLevRebalancePlan",
                      splits = "SimLevSplitRule", tax = "SimLevTaxProfile")
.SIM_BLOCK_PARAMS <- list(
  sim_costs = c("order_fee", "dca_fee", "custody_fee"),
  dca_plan = c("value", "span", "days", "unit", "anchor", "start", "skip", "fill_deficits", "drawdown"),
  rebalance_plan = c("span", "days", "unit", "anchor", "start", "skip", "thresh", "thresh_type", "event_col",
                     "event_mode", "event_weight"),
  split_rule = "thresh",
  tax_profile = c("rate", "church_tax", "sparer_pauschbetrag", "private_sale_threshold", "base_rate",
                  "guenstigerpruefung", "income", "harvest"),
  income_rate = c("marginal_rate", "soli_rate"),
  income_tariff = c("taxable_income", "tariff"),
  harvest_rule = c("day", "loss_pot", "cost_check"))
.SIM_SUB <- list(income = c("income_rate", "income_tariff"), harvest = "harvest_rule")
.SIM_CLASS_CTOR <- c(SimLevIncomeRate = "income_rate", SimLevIncomeTariff = "income_tariff",
                     SimLevHarvestRule = "harvest_rule")
# alte flache Argumente: Pfad (leer = keiner) und Hinweis (leer = aus dem Pfad gebildet)
.SIM_FLAT <- matrix(c(
  "spread", "", "den Spread je Asset (asset_config(spread = \u2026))",
  "dca_mode", "", "dca = dca_plan(\u2026) (NULL = ohne Sparplan)",
  "dca_value", "dca.value", "", "dca_span", "dca.span", "", "dca_days", "dca.days", "",
  "dca_unit", "dca.unit", "", "dca_anchor", "dca.anchor", "", "dca_start", "dca.start", "",
  "dca_skip", "dca.skip", "", "balance_dca", "dca.fill_deficits", "",
  "balance_mode", "", "rebalance = rebalance_plan(\u2026) (NULL = ohne Rebalancing)",
  "balance_span", "rebalance.span", "", "balance_days", "rebalance.days", "",
  "balance_unit", "rebalance.unit", "", "balance_anchor", "rebalance.anchor", "",
  "balance_start", "rebalance.start", "", "balance_skip", "rebalance.skip", "",
  "balance_thresh", "rebalance.thresh", "", "balance_thresh_type", "rebalance.thresh_type", "",
  "event_col", "rebalance.event_col", "", "event_mode", "rebalance.event_mode", "",
  "event_weight", "rebalance.event_weight", "",
  "split_mode", "", "splits = split_rule(\u2026) (NULL = ohne Splits)",
  "split_thresh", "splits.thresh", "",
  "tax_mode", "", "tax = tax_profile(\u2026) (NULL = ohne)",
  "tax_rate", "tax.rate", "", "church_tax", "tax.church_tax", "",
  "sparer_pauschbetrag", "tax.sparer_pauschbetrag", "",
  "use_sparer_pauschbetrag", "", "tax = tax_profile(sparer_pauschbetrag = 0) (0 = ohne Pauschbetrag)",
  "private_sale_threshold", "tax.private_sale_threshold", "", "base_rate", "tax.base_rate", "",
  "base_rate_flex", "", "tax = tax_profile(base_rate = \"<Spalte>\")",
  "base_rate_data", "tax.base_rate", "tax = tax_profile(base_rate = \"<Spalte>\")",
  "use_guenstigerpruefung", "tax.guenstigerpruefung", "",
  "marginal_tax_rate", "tax.income.marginal_rate", "",
  "include_soli_on_income_tax", "", "tax = tax_profile(income = income_rate(marginal_rate, soli_rate = \u2026))",
  "soli_rate_income_tax", "tax.income.soli_rate", "",
  "taxable_income", "tax.income.taxable_income", "", "tax_tariff", "tax.income.tariff", "",
  "harvest_mode", "", "tax = tax_profile(harvest = harvest_rule(\u2026))",
  "harvest_day", "tax.harvest.day", "", "harvest_loss_pot", "tax.harvest.loss_pot", "",
  "order_fee", "costs.order_fee", "", "dca_fee", "costs.dca_fee", ""),
  ncol = 3, byrow = TRUE, dimnames = list(NULL, c("flat", "path", "hint")))

# Baustein-Aufruf zu einem Pfad, z. B. "dca = dca_plan(value = ...)"
.sim_path_hint <- function(path) {
  s <- strsplit(path, ".", fixed = TRUE)[[1]]
  ctor <- .SIM_BLOCKS[[s[1]]]
  if (length(s) == 2L) return(sprintf("%s = %s(%s = \u2026)", s[1], ctor, s[2]))
  sub <- Filter(function(cn) s[3] %in% .SIM_BLOCK_PARAMS[[cn]], .SIM_SUB[[s[2]]])[[1]]
  sprintf("%s = %s(%s = %s(%s = \u2026))", s[1], ctor, s[2], sub, s[3])
}

# Liste der Bausteine und Parameter fuer Meldungen
.sim_path_text <- function() {
  paste(vapply(names(.SIM_BLOCKS), function(b) {
    p <- .SIM_BLOCK_PARAMS[[.SIM_BLOCKS[[b]]]]
    sub <- unlist(lapply(intersect(p, names(.SIM_SUB)), function(s)
      paste0(s, ".", unique(unlist(.SIM_BLOCK_PARAMS[.SIM_SUB[[s]]])))))
    sprintf("%s (%s)", b, paste(c(p, sub), collapse = ", "))
  }, ""), collapse = "; ")
}

.sim_path_ok <- function(p) {
  s <- strsplit(p, ".", fixed = TRUE)[[1]]
  if (length(s) < 2L || length(s) > 3L || any(!nzchar(s)) || endsWith(p, ".") || !s[1] %in% names(.SIM_BLOCKS))
    return(FALSE)
  if (!s[2] %in% .SIM_BLOCK_PARAMS[[.SIM_BLOCKS[[s[1]]]]]) return(FALSE)
  length(s) == 2L || (!is.null(.SIM_SUB[[s[2]]]) && s[3] %in% unlist(.SIM_BLOCK_PARAMS[.SIM_SUB[[s[2]]]]))
}

#' Namen von sim_args, Raster oder Suchraum pruefen
#'
#' Zweck: erlaubt sind die Argumente von simulation() ausser data und strategy sowie Pfade zu Parametern der
#' Bausteine; alte flache Namen und unbekannte Namen ergeben einen Fehler mit dem Aufrufer who.
#' @keywords internal
#' @noRd
.sim_check_names <- function(nms, who) {
  for (k in nms) {
    if (k %in% .SIM_TOP) next
    i <- match(k, .SIM_FLAT[, "flat"])
    if (!is.na(i)) {
      path <- .SIM_FLAT[i, "path"]; hint <- .SIM_FLAT[i, "hint"]
      if (!nzchar(hint)) hint <- .sim_path_hint(path)
      chk_stop("a.m_sim_check_names", who, k, hint, if (nzchar(path)) sprintf(" (Pfad \"%s\")", path) else "")
    }
    if (grepl(".", k, fixed = TRUE)) {
      if (!.sim_path_ok(k))
        chk_stop("a.m_sim_check_names_2", who, k, .sim_path_text())
      next
    }
    chk_stop("a.m_sim_check_names_3", who, if (nzchar(k)) k else "ohne Namen", paste(.SIM_TOP, collapse = ", "))
  }
  invisible(NULL)
}

# Felder eines Bausteins als einfache Liste (NULL: keine)
.sim_fields <- function(obj) if (is.null(obj)) list() else stats::setNames(lapply(names(obj), function(k) obj[[k]]), names(obj))

# Baustein aus Feldern neu bauen; set = vom Pfad gesetzte Felder. Nicht gesetzte Felder, die der Konstruktor nur
# ohne ausdrueckliche Angabe annimmt (rate neben church_tax, event_mode ohne event_col), entfallen.
.sim_build <- function(ctor, f, set) {
  # seit 1.7.0: ein gespeicherter eigener Satz neben church_tax > 0 ist wie im direkten Aufruf ein Fehler (bis
  # 1.6.6 still durch den Satz nach Paragraph 32d ersetzt); nur der Standardsatz entfaellt
  if (ctor == "tax_profile" && !"rate" %in% set && isTRUE(f$church_tax > 0)) {
    if (!is.null(f$rate) && !identical(as.numeric(f$rate), formals(tax_profile)$rate)) chk_stop("a.m_tax_profile_2")
    f$rate <- NULL
  }
  if (ctor == "rebalance_plan" && !"event_mode" %in% set && is.null(f$event_col)) f$event_mode <- NULL
  do.call(get(ctor, mode = "function"), f)
}

#' Argumente fuer simulation() setzen
#'
#' Zweck: over (benannte Liste: Argumente von simulation() und Pfade) auf args anwenden, wie bisher
#' utils::modifyList auf der obersten Ebene (NULL entfernt das Argument, also Standardwert). Pfade bauen den
#' Baustein mit den Feldern des vorhandenen Bausteins neu; mehrere Pfade eines Bausteins gelten zusammen.
#' Eingabe: args (geprueft), over, who (Name fuer Meldungen).
#' Ausgabe: benannte Liste der Argumente von simulation().
#' @keywords internal
#' @noRd
.sim_args_set <- function(args, over, who) {
  if (!length(over)) return(args)
  nm <- names(over)
  if (is.null(nm)) nm <- rep("", length(over))
  .sim_check_names(nm, who)
  # seit 1.6.4: doppelte Namen sind ein Fehler (bis dahin galt still der erste)
  if (anyDuplicated(nm)) chk_stop("argument_doppelt", who, nm[anyDuplicated(nm)])
  is_path <- grepl(".", nm, fixed = TRUE)
  for (k in nm[!is_path]) args[[k]] <- over[[k]]
  paths <- nm[is_path]
  if (!length(paths)) return(args)
  parts <- strsplit(paths, ".", fixed = TRUE)
  blk <- vapply(parts, `[`, "", 1L)
  for (b in unique(blk)) {
    ctor <- .SIM_BLOCKS[[b]]
    # seit 1.6.5: ein Wert, der kein Baustein ist, ist ein Fehler (bis 1.6.4 in R still durch die
    # Standardwerte ersetzt, Python und Julia Rohfehler)
    if (!is.null(args[[b]]) && !inherits(args[[b]], .SIM_BLOCK_CLASS[[b]]))
      chk_stop("a.m_sim_args_set", who, b, ctor)
    f <- .sim_fields(args[[b]]); set <- character(0)
    idx <- which(blk == b)
    for (j in idx[lengths(parts[idx]) == 2L]) { k <- parts[[j]][2]; f[k] <- list(over[[paths[j]]]); set <- c(set, k) }
    j3 <- idx[lengths(parts[idx]) == 3L]
    for (s in unique(vapply(parts[j3], `[`, "", 2L))) {
      jj <- j3[vapply(parts[j3], `[`, "", 2L) == s]
      keys <- vapply(parts[jj], `[`, "", 3L)
      base <- f[[s]]
      bctor <- if (is.null(base)) NA_character_ else unname(.SIM_CLASS_CTOR[class(base)[1]])
      sctor <- if (!is.na(bctor) && all(keys %in% .SIM_BLOCK_PARAMS[[bctor]])) bctor
               else Filter(function(cn) all(keys %in% .SIM_BLOCK_PARAMS[[cn]]), .SIM_SUB[[s]])
      if (!length(sctor))
        chk_stop("a.m_sim_args_set_2", who, paste0("\"", paths[jj], "\"", collapse = ", "), s, paste0(.SIM_SUB[[s]], "()", collapse = ", "))
      sctor <- sctor[[1]]
      sf <- if (identical(sctor, bctor)) .sim_fields(base) else list()
      for (j in jj) sf[parts[[j]][3]] <- list(over[[paths[j]]])
      f[s] <- list(do.call(get(sctor, mode = "function"), sf)); set <- c(set, s)
    }
    args[[b]] <- .sim_build(ctor, f, set)
  }
  args
}
