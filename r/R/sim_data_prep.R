# =============================================================================
#  sim_data_prep.R  —  Daten- und Portfolio-Aufbereitung
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   strategy_from_weights()
#   .sfw_wrappers()
# =============================================================================


#' Strategie aus Gewichten
#'
#' Baut aus einem benannten Gewichtsvektor eine statische Strategie fuer
#' [simulation()], ohne jedes Asset einzeln mit [asset_config()] anlegen zu
#' muessen. Die Namen muessen den Kursspalten des Datensatzes entsprechen
#' (z. B. aus [series_align()]). Jedes Asset erhaelt
#' \code{share = Gewicht}; alle weiteren Einstellungen kommen aus
#' \code{...} oder den Standardwerten von [asset_config()] (ETF, Buy and
#' Hold, ohne Spread).
#'
#' @param weights Benannter numerischer Vektor Spaltenname -> Gewicht als
#'   Anteil (0.6 = 60 %),
#'   z. B. \code{c(world = 0.6, bonds = 0.4)}. Alle
#'   Gewichte muessen positiv sein (Assets mit Gewicht 0 weglassen), die
#'   Namen eindeutig, und die Summe muss 1 sein (wie in [simulation()];
#'   sonst Fehler schon hier).
#' @param ... Weitere Argumente fuer \code{\link[=asset_config]{asset_config()}} (z. B.
#'   \code{asset_class}, \code{spread} in Prozent, \code{partial_exemption}
#'   in Prozent). Ein unbenannter einzelner Wert gilt fuer alle Assets;
#'   benannte Vektoren werden je Asset zugeordnet, auch mit einem einzigen
#'   Element wie \code{partial_exemption = c(aktien = 30)} (fehlende Assets
#'   behalten den Standardwert). Seit 1.6.5 sind Namen, die kein Asset sind,
#'   und doppelte Namen ein Fehler (bis 1.6.4 still uebergangen; ein einzelner
#'   benannter Wert mit fremdem Namen galt fuer alle Assets).
#'
#'   \code{wrapper} (Fonds-Wrapper, \code{\link{wrapper_config}}) ist eine
#'   Ausnahme, weil ein \code{SimLevWrapperConfig} selbst eine benannte Liste
#'   ist: Ein einzelnes \code{SimLevWrapperConfig} gilt fuer alle Assets; eine
#'   benannte Liste solcher Objekte (Name = Asset, z. B.
#'   \code{wrapper = list(world = w)}) gilt je Asset, Assets ohne Eintrag
#'   bleiben ohne Wrapper. Fehler: Namen, die kein Asset sind, Elemente, die
#'   kein \code{SimLevWrapperConfig} sind, eine Liste ohne Namen, und
#'   \code{wrapper} zusammen mit \code{trading = "signal"} fuer dasselbe Asset
#'   (die Meldung nennt das Asset).
#'   Seit 1.6.4 ist ein unbekanntes Argument oder share (setzt die Funktion aus weights) ein Fehler mit
#'   einheitlicher Meldung.
#' @return Objekt der Klasse \code{strategy} (wie [create_strategy()]).
#' @seealso [portfolio_template()], [create_strategy()], [simulation()],
#'   [tactical_simulation()]
#' @examples
#' strategy_from_weights(c(world = 0.6, bonds = 0.4), spread = c(world = 0.1, bonds = 0.05))
#' st <- strategy_from_weights(c(aktien = 0.7, gold = 0.3),
#'                             asset_class = c(aktien = "etf", gold = "etc"),
#'                             partial_exemption = c(aktien = 30, gold = 0))
#' sapply(st, `[[`, "asset_class")
#'
#' # Fonds-Wrapper je Asset: 'fonds' ist ein Wrapper, 'gold' bleibt ein Einzelpapier
#' w <- wrapper_config(create_strategy(A = asset_config("etf", share = 0.6),
#'                                     B = asset_config("etf", share = 0.4)),
#'                     costs = funds_costs(fee = 0.5))
#' st <- strategy_from_weights(c(fonds = 0.8, gold = 0.2), asset_class = c(fonds = "certificate", gold = "etc"),
#'                             wrapper = list(fonds = w))
#' sapply(st, function(a) !is.null(a$wrapper))
#' @export
strategy_from_weights <- function(weights, ...) {
  if (is.null(names(weights)) || any(is.na(names(weights)) | names(weights) == "")) stop(chk_msg("a.m_strategy_from_weights"))
  if (anyDuplicated(names(weights)))
    stop(chk_msg("m.strategy_from_weights", paste0("'", unique(names(weights)[duplicated(names(weights))]), "'", collapse = ", ")))
  chk_numvec(weights, "strategy_from_weights", "weights")   # seit 1.6.4 (bis 1.6.3: Text in Python als Zahl, in R Rohfehler)
  if (anyNA(weights) || any(weights <= 0)) stop(chk_msg("a.m_strategy_from_weights_2"))
  # seit 1.6.5 mit 8 Stellen (bis 1.6.4 %.4f: "1.0000" bei einer Abweichung von 2e-06)
  if (abs(sum(weights) - 1) > 1e-6)
    stop(chk_msg("m.strategy_from_weights_2", sum(weights)))
  extra <- list(...)
  # seit 1.6.4: Argumente fuer asset_config() vor dem Aufruf pruefen (bis 1.6.3 Meldung des
  # R-Interpreters "unused argument" bzw. "matched by multiple actual arguments"); share setzt die Funktion selbst
  chk_dots(names(extra) %||% character(0), setdiff(names(formals(asset_config)), "share"), "strategy_from_weights",
           taken = "share")
  # Fonds-Wrapper: ein SimLevWrapperConfig gilt fuer alle Assets, eine benannte Liste je Asset
  wmap <- list()
  iw <- match("wrapper", names(extra))
  if (!is.na(iw)) {
    wmap <- .sfw_wrappers(extra[[iw]], names(weights))
    extra <- extra[-iw]
  }
  # Benannt -> je Asset (auch bei einem Element); unbenannt ein Wert fuer alle. Seit 1.6.5
  # sind Namen, die kein Asset sind, und doppelte Namen ein Fehler (bis 1.6.4 still uebergangen bzw. der
  # erste; ein einzelner benannter Wert mit fremdem Namen galt fuer alle)
  per_asset <- function(v) !is.null(names(v))
  for (k in names(extra)) {
    v <- extra[[k]]
    if (!per_asset(v)) next
    nv <- names(v); nv[is.na(nv)] <- "NA"
    if (anyDuplicated(nv))
      chk_stop("a.sfw_doppelt", "strategy_from_weights", k, paste0("'", unique(nv[duplicated(nv)]), "'", collapse = ", "))
    unk <- setdiff(nv, names(weights))
    if (length(unk))
      chk_stop("a.sfw_fremd", "strategy_from_weights", k, paste0("'", unk, "'", collapse = ", "),
               paste(names(weights), collapse = ", "))
  }
  assets <- lapply(names(weights), function(nm) {
    a <- lapply(extra, function(v) if (per_asset(v)) unname(v[nm]) else v)
    a <- a[!vapply(a, function(v) length(v) == 1 && is.na(v), TRUE)]
    # seit 1.7.0: fuer alle Assets angegebene Signalspalten nur bei trading = "signal" weitergeben (bei "bnh" ohne
    # Wirkung; asset_config() warnt sonst)
    if (identical(a$trading %||% "bnh", "bnh"))
      for (k in c("signal_buy", "signal_sell")) if (!is.null(extra[[k]]) && !per_asset(extra[[k]])) a[[k]] <- NULL
    w <- wmap[[nm]]
    if (is.null(w)) return(do.call(asset_config, c(list(share = unname(weights[nm])), a)))
    tryCatch(do.call(asset_config, c(list(share = unname(weights[nm])), a, list(wrapper = w))),
             error = function(e) {
               if (identical(conditionMessage(e), .ac_msg_wrapper_signal))
                 stop(chk_msg("a.m_scalar", nm),
                      call. = FALSE)
               stop(e)
             })
  })
  names(assets) <- names(weights)
  create_strategy(assets = assets)
}

#' Argument wrapper von strategy_from_weights() je Asset
#'
#' Zweck: NULL oder leere Liste -> ohne Wrapper; ein SimLevWrapperConfig -> fuer alle Assets; eine benannte
#' Liste von SimLevWrapperConfig (Name = Asset) -> je Asset, Assets ohne Eintrag ohne Wrapper. Sonst Fehler
#' (Reihenfolge der Pruefungen: Art, Namen vorhanden, doppelte Namen, unbekannte Namen, Elemente).
#' Ausgabe: benannte Liste Asset -> SimLevWrapperConfig.
#' @keywords internal
#' @noRd
.sfw_wrappers <- function(w, assets) {
  if (is.null(w)) return(list())
  if (inherits(w, "SimLevWrapperConfig")) return(stats::setNames(rep(list(w), length(assets)), assets))
  if (!is.list(w) || is.data.frame(w))
    stop(chk_msg("a.m_sfw_wrappers_2"), call. = FALSE)   # seit 1.6.4 ohne Klasse
  if (!length(w)) return(list())
  nm <- names(w)
  if (is.null(nm) || anyNA(nm) || any(nm == ""))
    stop(chk_msg("m.sfw_wrappers", assets[1]), call. = FALSE)
  if (anyDuplicated(nm))
    stop(chk_msg("m.sfw_wrappers_2", paste0("'", unique(nm[duplicated(nm)]), "'", collapse = ", ")), call. = FALSE)
  unk <- setdiff(nm, assets)
  if (length(unk))
    stop(sprintf("wrapper: %s %s (Assets: %s).", paste0("'", unk, "'", collapse = ", "),
                 if (length(unk) == 1L) "ist kein Asset der Strategie" else "sind keine Assets der Strategie",
                 paste(assets, collapse = ", ")), call. = FALSE)
  for (k in nm)
    if (!inherits(w[[k]], "SimLevWrapperConfig"))
      chk_stop("a.m_sfw_wrappers", k)
  w
}
