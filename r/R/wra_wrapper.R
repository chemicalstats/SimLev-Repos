# =============================================================================
# Fonds-Wrapper: Anteilswert (NAV) aus einer inneren Strategie
# =============================================================================
#   wrapper_config(strategy, rebalance, costs, order_fee, volume)  -> SimLevWrapperConfig
#   wrapper_nav(data, wrapper, splits)                              -> SimLevWrapperNav (date, nav, ...)
#
# Diese Datei enthaelt:
#   print.SimLevWrapperConfig()
#   print.SimLevWrapperNav()


# (.wrapper_is_leap: bis 1.5.0; Schaltjahr seit 1.5.1 im Kern core/slk_sim_wrapper.h)

# ── wrapper_config ────────────────────────────────────────────────────────────

#' Fonds-Wrapper konfigurieren
#' @export
#' @noRd
wrapper_config <- function(strategy, rebalance = NULL, costs = funds_costs(), order_fee = NULL, volume = NULL) {
  if (missing(strategy) || is.null(strategy))
    chk_stop("a.m_wrapper_config")
  if (!inherits(strategy, "strategy")) {
    if (!is.list(strategy))   # seit 1.6.4 ohne Klasse
      chk_stop("a.m_wrapper_config_2")
    strategy <- create_strategy(assets = strategy)
  }
  strategy_validate(strategy)
  nested <- .strategy_wrappers(strategy)
  if (length(nested))
    chk_stop("a.m_wrapper_config_3", nested[1])
  total <- sum(vapply(strategy, function(a) a$share, numeric(1)))
  if (abs(total - 1) > 1e-6)
    stop(chk_msg("m.wrapper_config", total),
         call. = FALSE)
  if (!is.null(rebalance) && !inherits(rebalance, "SimLevRebalancePlan"))
    chk_stop("a.m_wrapper_config_4")
  if (!inherits(costs, "SimLevFundsCosts"))
    chk_stop("a.m_wrapper_config_5")
  fs <- .fee_spec(order_fee, "wrapper_config", "order_fee")
  if (!is.null(volume) && (!is.numeric(volume) || length(volume) != 1L || !is.finite(volume) || volume <= 0))
    chk_stop("a.m_wrapper_config_6")
  if (!is.null(fs) && is.null(volume) && (fs$fixed > 0 || fs$min > 0 || is.finite(fs$max)))
    stop(chk_msg("a.m_wrapper_config_7"), call. = FALSE)
  spr <- vapply(strategy, function(a) a$spread %||% 0, numeric(1))
  if (any(spr > 0))
    message(sprintf("Hinweis: wrapper_config: innere Assets mit Spread > 0: %s; der Spread gilt in der inneren Rechnung (Kauf und Umschichten).",
                    paste(sprintf("'%s' (%s %%)", names(spr)[spr > 0], vapply(spr[spr > 0], .blk_fmt, "")), collapse = ", ")))
  structure(list(strategy = strategy, rebalance = rebalance, costs = costs, order_fee = order_fee, volume = volume),
            class = "SimLevWrapperConfig")
}

#' @export
#' @noRd
print.SimLevWrapperConfig <- function(x, ...) {
  rb <- x$rebalance
  .blk_print("Fonds-Wrapper (wrapper_config)",
             list("Innere Assets" = .wrapper_assets_text(x$strategy),
                  "Umschichten" = if (is.null(rb)) "keines"
                                  else if (!is.null(rb$event_col) && identical(rb$event_mode, "replace")) sprintf("an Ereignissen (Spalte '%s')", rb$event_col)
                                  else .blk_sched_text(rb$span, rb$unit, rb$days, rb$anchor),
                  "Fondskosten" = sprintf("%s %% p. a. (t\u00e4glich je Kalendertag)", .blk_fmt(x$costs$fee)),
                  "Performancegeb\u00fchr" = sprintf("%s %% \u00fcber dem H\u00f6chststand (t\u00e4glich abgegrenzt, j\u00e4hrlich festgeschrieben)",
                                                    .blk_fmt(x$costs$performance_fee)),
                  "Ordergeb\u00fchr innen" = .blk_fee_text(x$order_fee),
                  "Fondsvolumen" = if (is.null(x$volume)) "nicht angegeben (Start mit 100)"
                                   else sprintf("%.2f EUR", x$volume)))
  invisible(x)
}

#' Anteilswert eines Fonds-Wrappers
#' @export
#' @noRd
wrapper_nav <- function(data, wrapper, splits = NULL) {
  # seit 1.6.4 Meldungen ohne Klasse; data nur als Tabelle, die Meldung nennt die Umwandlung
  # (wie simulation())
  if (missing(wrapper) || !inherits(wrapper, "SimLevWrapperConfig"))
    chk_stop("a.m_wrapper_nav")
  if (!is.null(splits) && !inherits(splits, "SimLevSplitRule"))
    chk_stop("a.m_wrapper_nav_2")
  if (missing(data) || !is.data.frame(data) || !"date" %in% names(data))
    chk_stop("e1.tabelle_spalten", "wrapper_nav", chk_msg("tabelle.formen"))
  fa <- attr(data, "filled")
  if (!identical(class(data), "data.frame")) data <- as.data.frame(data, stringsAsFactors = FALSE)
  chk_col_nofactor(data, "date", "wrapper_nav")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
  data$date <- .to_date(data$date, "wrapper_nav: data$date")
  if (anyNA(data$date)) stop(chk_msg("m.wrapper_nav", which(is.na(data$date))[1]),
                             call. = FALSE)
  if (is.unsorted(data$date)) {                  # nach Datum sortieren (wie simulation())
    o <- order(data$date)
    data <- data[o, , drop = FALSE]; rownames(data) <- NULL
    if (is.matrix(fa) && nrow(fa) == length(o)) fa <- fa[o, , drop = FALSE]
  }
  if (is.matrix(fa) && nrow(fa) == nrow(data)) attr(data, "filled") <- fa
  .wrapper_nav_calc(data, wrapper, splits, tag = "wrapper_nav", who = "wrapper_nav")
}

#' Auswahl aus einem SimLevWrapperNav
#'
#' Jede Auswahl von Zeilen oder Spalten (x\[i, \], x[j], x\[i, j\], x\[\], ueber `[` auch head(), tail() und
#' subset()) liefert einen gewoehnlichen data.frame ohne Klasse SimLevWrapperNav und ohne die Attribute
#' inner und wrapper: das innere Ergebnis passt nach einer Auswahl nicht mehr zum Ausschnitt. Gleich in
#' Python (pandas.DataFrame ohne attrs) und Julia (rows(): RFrame ohne Klasse und Attribute).
#' @export
#' @noRd
`[.SimLevWrapperNav` <- function(x, ...) {
  attr(x, "inner") <- NULL
  attr(x, "wrapper") <- NULL
  class(x) <- "data.frame"
  x[...]
}

#' @export
#' @noRd
print.SimLevWrapperNav <- function(x, ...) {
  w <- attr(x, "wrapper")
  if (!inherits(w, "SimLevWrapperConfig") || !nrow(x) || !all(c("date", "nav", "gross") %in% names(x))) {
    print(as.data.frame(unclass(x), stringsAsFactors = FALSE)); return(invisible(x))
  }
  n <- nrow(x)
  .blk_print("Anteilswert (wrapper_nav)",
             list("Zeitraum" = sprintf("%s bis %s (%d %s)", format(x$date[1]), format(x$date[n]), n,
                                       if (n == 1L) "Datentag" else "Datentage"),
                  "Fondskosten" = sprintf("%s %% p. a.", .blk_fmt(w$costs$fee)),
                  "Performancegeb\u00fchr" = sprintf("%s %% \u00fcber dem H\u00f6chststand", .blk_fmt(w$costs$performance_fee)),
                  "Endwert" = sprintf("%.4f (brutto %.4f, Start 100)", x$nav[n], x$gross[n])))
  invisible(x)
}
