# =============================================================================
#  por_data_prep.R  —  Daten- und Portfolio-Aufbereitung
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .portfolio_templates
#   portfolio_template()
# =============================================================================


#' Bekannte Portfolio-Vorlagen
#' @keywords internal
#' @noRd
.portfolio_templates <- list(
  "60_40"           = c(stocks = 0.60, bonds = 0.40),
  permanent         = c(stocks = 0.25, long_bonds = 0.25, cash = 0.25, gold = 0.25),
  all_weather       = c(stocks = 0.30, long_bonds = 0.40, inter_bonds = 0.15, gold = 0.075, commodities = 0.075),
  golden_butterfly  = c(stocks = 0.20, small_value = 0.20, long_bonds = 0.20, short_bonds = 0.20, gold = 0.20),
  three_fund        = c(stocks = 0.48, intl_stocks = 0.32, bonds = 0.20),
  hfea              = c(stocks_3x = 0.55, long_bonds_3x = 0.45),
  stocks_gold       = c(stocks = 0.80, gold = 0.20)
)

#' Portfolio-Vorlagen
#'
#' Bekannte statische Allokationen mit Rollen-Namen (z. B. \code{stocks},
#' \code{long_bonds}, \code{gold}). Ueber \code{map} werden die Rollen den
#' Spalten des Datensatzes zugeordnet. Die Vorlagen sind Ausgangspunkte zum
#' Vergleich, keine Empfehlungen.
#'
#' \tabular{ll}{
#'   \code{60_40} \tab Aktien 60, Anleihen 40 \cr
#'   \code{permanent} \tab Permanent Portfolio (H. Browne): je 25 Aktien, lange Anleihen, Geldmarkt, Gold \cr
#'   \code{all_weather} \tab vereinfachtes All Weather: 30/40/15/7.5/7.5 \cr
#'   \code{golden_butterfly} \tab je 20 Aktien, Small Value, lange und kurze Anleihen, Gold \cr
#'   \code{three_fund} \tab Aktien Heimat 48, international 32, Anleihen 20 \cr
#'   \code{hfea} \tab 55 3x-Aktien, 45 3x-lange Anleihen \cr
#'   \code{stocks_gold} \tab Aktien 80, Gold 20
#' }
#'
#' Gewichte in der Tabelle in Prozent; in der Strategie als Anteile.
#'
#' @param name Name der Vorlage als Zeichenkette (siehe Tabelle). Ohne
#'   \code{name} (Standard \code{NULL}) liefert \code{portfolio_template()}
#'   die Liste aller Vorlagen; \code{map} und \code{...} sind dann nicht
#'   erlaubt.
#' @param map Benannter Zeichenvektor Rolle -> Spaltenname im Datensatz,
#'   z. B. \code{c(stocks = "msci_world")}. Standard \code{NULL}; Rollen ohne
#'   Eintrag behalten ihren Namen und muessen dann als Spalte vorliegen.
#'   Unbekannte Rollen und mehrere Rollen auf derselben Spalte sind ein
#'   Fehler.
#' @param ... Weitere Argumente fuer \code{\link[=strategy_from_weights]{strategy_from_weights()}} bzw.
#'   \code{\link[=asset_config]{asset_config()}} (z. B. \code{spread}, \code{partial_exemption},
#'   \code{wrapper}). Benannte Werte je Asset, auch die Namen einer
#'   \code{wrapper}-Liste, beziehen sich auf die Namen nach \code{map}
#'   (Spaltennamen); Rollen ohne \code{map}-Eintrag behalten ihren Namen.
#' @return Mit \code{name}: Objekt der Klasse \code{strategy}
#'   fuer \code{\link[=simulation]{simulation()}}; ohne \code{name}: data.frame aller
#'   Vorlagen mit \code{template}, \code{role} und \code{weight} (Anteil, 0.6 = 60 %).
#' @seealso [strategy_from_weights()], [simulation()]
#' @examples
#' portfolio_template("permanent", map = c(stocks = "msci_world", long_bonds = "bund_10y",
#'                                         cash = "geldmarkt", gold = "gold_eur"))
#' head(portfolio_template())
#' # Aktienteil als Fonds-Wrapper (Name nach map), Anleihen direkt
#' w <- wrapper_config(create_strategy(A = asset_config("etf", share = 0.5),
#'                                     B = asset_config("etf", share = 0.5)))
#' portfolio_template("60_40", map = c(stocks = "aktienfonds"), wrapper = list(aktienfonds = w))
#' @export
portfolio_template <- function(name = NULL, map = NULL, ...) {
  if (is.null(name)) {
    if (!is.null(map) || ...length()) stop(chk_msg("a.m_portfolio_template"))
    return(do.call(rbind, lapply(names(.portfolio_templates), function(n)
      data.frame(template = n, role = names(.portfolio_templates[[n]]), weight = unname(.portfolio_templates[[n]])))))
  }
  chk_name1(name, "portfolio_template", "name")   # seit 1.6.4
  w <- .portfolio_templates[[name]]
  if (is.null(w)) stop(chk_msg("a.m_portfolio_template_2", name, paste(names(.portfolio_templates), collapse = ", ")))
  if (!is.null(map)) {
    if (!is.character(map) || anyNA(map) || any(map == "") || is.null(names(map)) || anyNA(names(map)) || any(names(map) == "")) stop(chk_msg("a.m_portfolio_template_3"))
    unk <- setdiff(names(map), names(w))
    if (length(unk)) stop(chk_msg("a.m_portfolio_template_4", paste0("'", unk, "'", collapse = ", "), name, paste(names(w), collapse = ", ")))
    names(w) <- ifelse(names(w) %in% names(map), map[names(w)], names(w))
    if (anyDuplicated(names(w))) {
      dup <- unique(names(w)[duplicated(names(w))])
      stop(chk_msg("a.m_portfolio_template_5", paste0("'", dup, "'", collapse = ", ")))
    }
  }
  strategy_from_weights(w, ...)
}
