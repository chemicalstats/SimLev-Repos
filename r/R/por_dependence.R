# =============================================================================
#  por_dependence.R  —  Abhaengigkeiten, Tail-Risiko und Drittvariablen
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .dep_trading()
#   .dep_sort_naht()
#   .dep_inputs()
# =============================================================================


# Gemeinsame Handelstage mehrerer Kursspalten (seit 1.6.6): eine Zeile zaehlt, wenn sie fuer jede
# Anlage ein Handelstag ist (Kern der Indikatoren, trading_mask Modus "auto": Attribut filled der Tabelle, sonst Regel
# 216/217) und jede Anlage dort einen Kurs hat (seit 1.7.0 beides im Kern, Mehrspaltenmaske mit Regel "wert").
# .dep_sort_dates sortiert filled mit den Zeilen (seit 1.6.6).
.dep_trading <- function(data, assets, day)
  .ind_mask_gemeinsam(length(day), lapply(assets, function(a) as.numeric(data[[a]])),
                      lapply(assets, function(a) .ind_filled(data, a, day)), day, "auto", "wert")

# Nach Datum sortieren mit den Nahtstellen der Episoden von regime_subset() (seit 1.7.0; die Episode je Zeile wird mit
# den Zeilen sortiert): list(data, grenze = Nahtstellen nach dem Sortieren oder NULL)
.dep_sort_naht <- function(data, what = "data") {
  ab <- .sl_abschnitt(data)
  if (!is.null(ab)) data$.sl_episode <- ab
  data <- .dep_sort_dates(data, what)
  g <- NULL
  if (!is.null(ab)) { g <- .sl_grenze(data$.sl_episode); data$.sl_episode <- NULL }
  list(data = data, grenze = g)
}

# Eingaben der Periodenrenditen (seit 1.7.0 eine Stelle fuer .dep_returns und .opt_returns): Tabelle nach Datum
# sortiert, bei "day" die gemeinsamen Handelstage, Kurse je Anlage geprueft (Meldung), Zustandsspalten, Nahtstellen der
# Episoden (seit 1.7.0: keine Rendite ueber eine Nahtstelle)
.dep_inputs <- function(data, assets, conditions, frequency) {
  sn <- .dep_sort_naht(data); data <- sn$data
  d <- data$date
  # seit 1.6.6: bei "day" nur gemeinsame Handelstage (bis 1.6.5 jede Zeile, nur ganz unbewegte
  # Tage fielen weg; bei verschiedenen Kalendern blieben Nullrenditen an den Feiertagen einer Anlage)
  hd <- if (frequency == "day") .dep_trading(data, assets, as.numeric(d))
  V <- vapply(assets, function(a) .dep_check_prices(as.numeric(data[[a]]), a, d), numeric(nrow(data)))
  if (!is.matrix(V)) V <- matrix(V, ncol = length(assets))
  # seit 1.7.0 (Lueckenregel): aufgefuellte Tage (Attribut filled) zaehlen nicht als eigener Kurs
  fm <- attr(data, "filled")
  if (is.matrix(fm) && nrow(fm) == nrow(V))
    for (j in seq_along(assets)) if (assets[j] %in% colnames(fm)) V[fm[, assets[j]] %in% TRUE, j] <- NA_real_
  Z <- if (length(conditions)) matrix(vapply(conditions, function(cn) as.numeric(data[[cn]]), numeric(nrow(data))),
                                      ncol = length(conditions))
  list(d = d, hd = hd, V = V, Z = Z, grenze = sn$grenze)
}
