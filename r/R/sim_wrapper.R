# =============================================================================
# Fonds-Wrapper: Anteilswert (NAV) aus einer inneren Strategie
#
# Diese Datei enthaelt:
#   .strategy_columns()
#   .strategy_wrappers()  Namen der Wrapper-Assets einer Strategie
#   .wrapper_assets_text()
#   .wrapper_nav_calc()
# =============================================================================

# ── Hilfen ────────────────────────────────────────────────────────────────────

#' Kursspalten einer Strategie
#'
#' Zweck: die Datenspalten, die eine Strategie als Kurse braucht: je Asset sein Name, fuer Wrapper-Assets
#' (asset_config(wrapper = )) die Spalten der inneren Strategie. Reihenfolge wie in der Strategie, ohne
#' Doppelte. Fuer Strategien ohne Wrapper gleich names(strategy).
#' @keywords internal
#' @noRd
.strategy_columns <- function(strategy) {
  cols <- character(0)
  for (nm in names(strategy)) {
    w <- if (is.list(strategy[[nm]])) strategy[[nm]][["wrapper"]] else NULL
    cols <- c(cols, if (inherits(w, "SimLevWrapperConfig")) .strategy_columns(w$strategy) else nm)
  }
  unique(cols)
}

# Namen der Wrapper-Assets einer Strategie
.strategy_wrappers <- function(strategy)
  names(strategy)[vapply(strategy, function(a) is.list(a) && !is.null(a[["wrapper"]]), TRUE)]

.wrapper_assets_text <- function(strategy)
  paste(sprintf("%s %s %%", names(strategy), vapply(strategy, function(a) .blk_fmt(100 * a$share), "")), collapse = ", ")

# ── Anteilswert ───────────────────────────────────────────────────────────────

#' Anteilswert eines Wrappers rechnen (intern)
#'
#' Zweck: die Rechenregeln aus dem Dateikopf. data: data.frame mit Spalte date (Date, aufsteigend, ohne
#' Doppelte) und den inneren Kursspalten; ein Attribut 'filled' (Matrix wie aus series_align()) geht an die
#' innere Rechnung. splits: NULL oder SimLevSplitRule (fuer die inneren Spalten). tag/who: Kennung fuer
#' Meldungen bzw. Warnungen und Fehler. Meldungen der inneren Rechnung erscheinen als
#' "Hinweis: <tag> (innere Rechnung): ...", Warnungen und Fehler als "<who> (innere Rechnung): ...".
#' Paketzustand .fee_env wird gesichert und (auch bei Fehlern) wiederhergestellt.
#' Ausgabe: SimLevWrapperNav.
#' @keywords internal
#' @noRd
.wrapper_nav_calc <- function(data, wrapper, splits, tag, who) {
  st <- wrapper$strategy
  cols <- .strategy_columns(st)
  miss <- setdiff(cols, names(data))
  if (length(miss))
    stop(chk_msg("m.wrapper_nav_calc", who, if (length(miss) == 1L) "Kursspalte" else "Kursspalten", paste0("'", miss, "'", collapse = ", "), if (length(miss) == 1L) "fehlt" else "fehlen", paste(setdiff(names(data), "date"), collapse = ", ")),
         call. = FALSE)
  has <- Reduce(`|`, lapply(cols, function(cc) !is.na(data[[cc]])))
  if (!any(has))
    stop(chk_msg("m.wrapper_nav_calc_2", who, paste(cols, collapse = ", ")), call. = FALSE)
  r0 <- which(has)[1L]
  d <- data
  if (r0 > 1L) {
    fa <- attr(data, "filled")
    d <- data[r0:nrow(data), , drop = FALSE]; rownames(d) <- NULL
    if (is.matrix(fa) && nrow(fa) == nrow(data)) attr(d, "filled") <- fa[r0:nrow(fa), , drop = FALSE]
  }
  S <- wrapper$volume %||% 100

  # Paketzustand der Ordergebuehren sichern; die innere Rechnung setzt ihn zurueck
  fee_old <- as.list(.fee_env, all.names = TRUE)
  on.exit({
    rm(list = ls(.fee_env, all.names = TRUE), envir = .fee_env)
    for (k in names(fee_old)) assign(k, fee_old[[k]], envir = .fee_env)
  }, add = TRUE)
  res <- tryCatch(
    withCallingHandlers(
      simulation(d, st, start_value = S, costs = sim_costs(order_fee = wrapper$order_fee), rebalance = wrapper$rebalance,
                 splits = splits, tax = NULL, fractions = TRUE),
      message = function(m) {
        message(sprintf("Hinweis: %s (innere Rechnung): %s", tag, sub("^Hinweis: ", "", conditionMessage(m))), appendLF = FALSE)
        invokeRestart("muffleMessage")
      },
      warning = function(w) {
        warning(chk_msg("m.wrapper_nav_calc_3", who, conditionMessage(w)), call. = FALSE)
        invokeRestart("muffleWarning")
      }),
    error = function(e) stop(chk_msg("m.wrapper_nav_calc_3", who, conditionMessage(e)), call. = FALSE))

  idx <- .date_match(d$date, res$dates)          # seit 1.5.1 ueber die Tageszahl statt Texte je Tag
  idx <- idx[!res$filled[idx]]
  if (!length(idx))
    chk_stop("a.m_wrapper_nav_calc", who)
  dates <- res$dates[idx]; G <- res$worth[idx]
  ym <- .date_ym(dates)                            # seit 1.5.1 ganzzahlig statt format(dates, "%Y")
  yr <- if (is.null(ym)) as.integer(format(dates, "%Y")) else as.integer(ym$y)
  # Tagesschleife im Kern (core/slk_sim_wrapper.h, wrapper_nav_core; bis 1.5.0 hier in R): je Tag
  # a = U * (g / G_prev), Verwaltungsgebuehr fee / 100 * Tage / (365 bzw. 366), Performancegebuehr ueber der
  # High Water Mark, Auszahlung am letzten NAV-Tag des Kalenderjahres
  cr <- .wrapper_nav_core(G, as.numeric(dates), yr, wrapper$costs$fee, wrapper$costs$performance_fee, S,
                          as.numeric(res$dates[1L]))
  if (cr$bad > 0) {
    t <- cr$bad
    chk_stop("a.m_wrapper_nav_calc_2", who, format(dates[t]), format(G[t]), format(if (t > 1L) G[t - 1L] else S))
  }
  nav <- cr$nav; gross <- cr$gross; fee_t <- cr$fee; acc_t <- cr$perf_fee; paid_t <- cr$perf_paid; hwm <- cr$hwm
  out <- data.frame(date = dates, nav = nav, gross = gross, fee = fee_t, perf_fee = acc_t, perf_paid = paid_t, hwm = hwm)
  attr(out, "inner") <- res
  attr(out, "wrapper") <- wrapper
  class(out) <- c("SimLevWrapperNav", "data.frame")
  out
}
