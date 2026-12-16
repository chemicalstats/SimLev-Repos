# =============================================================================
#  ueb_bootstrap.R  —  Bootstrap-Pfade fuer Indizes, Hebelprodukte und Signale
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .hinweise_sammeln()
#   .hinweise_ausgeben()
#   .warnungen_ausgeben()
# =============================================================================



#' Parallele Ausfuehrung (fork auf Unix, PSOCK auf Windows)
#'
#' Jede Einheit laeuft als parallele Einheit (Merker \code{.sl_state$in_unit}): der globale
#' Zufallszustand von SimLev ist darin gesperrt, auch bei \code{cores = 1}. Zufaellige Einheiten
#' bekommen ihren Strom als Argument (Stroeme je Einheit, R/boo_slc.R); damit
#' haengt das Ergebnis nicht von \code{cores} ab. R's Zufallszustand (\code{.Random.seed})
#' wird weder gelesen noch gesetzt.
#' \itemize{
#'   \item \code{cores = "auto"}: [.par_lapply_auto()].
#'   \item Feste Zahl >= 2 auf Unix: seit 1.6.5 der Hoechstwert der automatischen Wahl
#'     ([.par_lapply_auto()] mit hoechstens \code{cores} Laeufen; misst und plant wie \code{"auto"}). 1.6.4:
#'     [.par_auto_fork()] ueber alle Einheiten mit min(cores, Einheiten) Forks ohne Messung. Ergebnis, Ausgaben, Meldungen, Warnungen und Fehler wie \code{cores = 1}; endet ein Kind
#'     ohne Ergebnis: Fehler. Bis dahin \code{mclapply} ueber hoechstens 4 cores Pakete
#'     (\code{.par_lapply_fork}): Ausgaben und Warnungen der Einheiten gingen verloren, Fehler kamen als
#'     \code{try-error}-Elemente mit Warnung "k function calls resulted in an error" zurueck (Folgefehler oder still
#'     fehlende Zeilen in den Aufrufern), ein abgestuerztes Kind lieferte \code{NULL}.
#'   \item Windows: feste Zahl ueber einen PSOCK-Cluster (\code{parLapplyLB}) wie bis 1.6.3.
#' }
#' @keywords internal
#' @noRd
# Hinweise (message) einer Einheit einer Studie sammeln statt ausgeben (seit 1.6.6): Ergebnis die Liste der Einheit mit
# dem Element hinweise (Texte in der Reihenfolge des Auftretens; eine Einheit ohne Ergebnisliste bleibt unveraendert)
# Mit warnungen = TRUE (seit 1.7.0, Studien ueber simulation()) auch die Warnungen der Einheit: Element warnungen
# (Texte in der Reihenfolge des Auftretens), auch wenn die Einheit danach mit einem Fehler endet
.hinweise_sammeln <- function(expr, warnungen = FALSE) {
  h <- character(); w <- character()
  r <- withCallingHandlers(expr, message = function(m) {
    h <<- c(h, sub("\n$", "", conditionMessage(m))); invokeRestart("muffleMessage") },
    warning = function(cnd) if (warnungen) { w <<- c(w, conditionMessage(cnd)); invokeRestart("muffleWarning") })
  if (is.list(r)) { r$hinweise <- h; if (warnungen) r$warnungen <- w }
  r
}
# gesammelte Hinweise der Einheiten ausgeben: jeder Text einmal in der Reihenfolge des ersten Auftretens, bei mehr als
# einem Auftreten mit der Anzahl
.hinweise_ausgeben <- function(hs) {
  a <- unlist(hs, use.names = FALSE)
  if (!length(a)) return(invisible(NULL))
  u <- unique(a); k <- tabulate(match(a, u), length(u))
  for (j in seq_along(u)) message(if (k[j] > 1L) chk_msg("bs.mehrfach", u[j], k[j]) else u[j])
  invisible(NULL)
}
# gesammelte Warnungen der Einheiten (seit 1.7.0): jeder Text einmal in der Reihenfolge des ersten Auftretens, bei mehr
# als einem Auftreten mit der Anzahl; Ergebnis die Tabelle fuer das Attribut warnings (warning, count) oder NULL
.warnungen_ausgeben <- function(ws) {
  a <- unlist(ws, use.names = FALSE)
  if (!length(a)) return(NULL)
  u <- unique(a); k <- tabulate(match(a, u), length(u))
  for (j in seq_along(u)) warning(if (k[j] > 1L) chk_msg("bs.mehrfach", u[j], k[j]) else u[j], call. = FALSE)
  data.frame(warning = u, count = k, stringsAsFactors = FALSE)
}
