# Huellen der C-Bibliothek slc (SimLev core) fuer Zufallszustand, Stroeme, Threads und Speicher (Teil).
#
# Die Rechnung steht in src/slc*.cpp (Kopien von core/, core/sync.py), die .Call-Huellen in
# src/b_gzu.cpp (Registrierung in src/init.cpp, in R als C_sl_*). Kein Code hier ruft R's
# Zufallszahlen auf; set.seed() und .Random.seed wirken auf diese Funktionen nicht.
#
# Diese Datei enthaelt:
#   .sl_entropy_state()
#   simlev_seed()
#   .sl_check_seed()
#   .sl_stream()  Strom aus einem Seed bzw. Zustand
#   .sl_resolve_seed()  seed = NULL -> .sl_next_seed(), sonst geprueft (G bleibt unberuehrt)
#   .sl_main_stream()
#   .sl_global_check()  G benutzen (nie innerhalb einer parallelen Einheit)
#   .sl_draw()  Ziehung ausfuehren und Zustand ersetzen


# neuer Zustand aus Uhrzeit (ns), Prozessnummer und Zaehler (nicht reproduzierbar); merkt Prozessnummer, nicht fest
.sl_entropy_state <- function() {
  .sl_state$counter <- .sl_state$counter + 1
  pid <- Sys.getpid()
  .sl_state$pid <- pid
  .sl_state$fest <- FALSE
  .Call(C_sl_rng_seed_entropy, as.numeric(Sys.time()) * 1e9, as.numeric(pid),
        as.numeric(.sl_state$counter))
}

#' Zufallszustand von SimLev setzen
#'
#' Setzt den globalen Zufallszustand der C-Bibliothek von SimLev. Mit einer ganzen Zahl
#' entsteht ein reproduzierbarer Zustand; ohne Argument (oder mit `NULL`) ein neuer Zustand
#' aus Uhrzeit, Prozessnummer und einem Zähler, der nicht reproduzierbar ist (wie R ohne
#' `set.seed()`). Beim Laden des Pakets geschieht dasselbe.
#'
#' Der Zufallszustand von SimLev ist unabhängig von `set.seed()` und `.Random.seed`; er
#' wird in R, Python und Julia gleich gesetzt und liefert dort bei gleichem `seed` und
#' gleicher Aufruffolge bitgleiche Ziehungen. Generator ist xoshiro256** (Blackman, Vigna
#' 2021) mit SplitMix64-Seeding (Steele, Lea, Flood 2014); unabhängige Ströme je Einheit
#' entstehen durch Sprünge um 2^128 Schritte.
#'
#' Die zufälligen Funktionen von SimLev (Argument `seed`, z. B. [bootstrap()],
#' [bootstrap_study()], [scenario_copula()], [regime_hmm()]) ziehen aus diesem Zustand:
#' \itemize{
#'   \item Mit `seed = NULL` zieht ein Aufruf **genau einmal** einen Startwert k aus dem
#'     globalen Zustand (ganze Zahl von 0 bis \eqn{2^{31} - 1}) und rechnet dann wie mit
#'     `seed = k`. [bootstrap()] und [bootstrap_study()] legen k unter `$seed` ab; damit lässt
#'     sich das Ergebnis wiederholen. Nach `simlev_seed(s)` ist daher auch eine Folge von
#'     Aufrufen mit `seed = NULL` reproduzierbar. Ausnahmen: [regime_hmm()] mit `n_start < 2` und
#'     [param_search()] mit `method = "grid"` ziehen keinen Startwert; der globale Zustand bleibt
#'     dann unverändert.
#'   \item Mit `seed = s` bleibt der globale Zustand unberührt.
#'   \item Funktionen mit `cores` geben jedem Pfad einen eigenen Strom (Sprung um
#'     \eqn{2^{128}} je Pfad); das Ergebnis hängt nicht von `cores` oder `chunk_size` ab.
#'   \item `set.seed()`, `RNGkind()` und `.Random.seed` wirken auf SimLev nicht; SimLev liest,
#'     setzt und löscht `.Random.seed` nie.
#'   \item Kindprozesse (seit 1.7.0): Ein Fork (z. B. `parallel::mclapply()`, `parallel::mcparallel()`)
#'     kopiert den Zustand. SimLev erkennt das Kind an der Prozessnummer: Stammt der Zustand vom Laden des
#'     Pakets oder aus `simlev_seed()` ohne Argument, setzt das Kind vor dem ersten Zug einen eigenen neuen
#'     Zustand; Kinder ohne Startwert ziehen so verschiedene Zahlen. Nach `simlev_seed(s)` im Elternprozess
#'     bleiben alle Kinder gleich und wiederholbar (jedes zieht wie der Elternprozess). Verschiedene und
#'     wiederholbare Kinder: im i-ten Kind `seed = Basis + i` übergeben oder zu Beginn `simlev_seed(Basis + i)`
#'     rufen. Serielle Läufe ändert das nicht.
#' }
#'
#' @param seed ganze Zahl mit \eqn{|seed| < 2^{53}} oder `NULL` (neuer, nicht
#'   reproduzierbarer Zustand).
#' @return `seed`, unsichtbar.
#' @references
#' Blackman, D., Vigna, S. (2021). Scrambled linear pseudorandom number generators. *ACM
#' Transactions on Mathematical Software* 47(4), Art. 36.
#'
#' Steele, G. L., Lea, D., Flood, C. H. (2014). Fast splittable pseudorandom number
#' generators. *Proceedings OOPSLA 2014*, 453–472.
#' @seealso [bootstrap()], [bootstrap_study()], [scenario_copula()], [regime_hmm()]
#' @examples
#' simlev_seed(42)   # reproduzierbarer Zustand
#' x <- c(0.010, -0.020, 0.015, 0.003, -0.007, 0.012, -0.004, 0.009, 0.002, -0.011, 0.006, 0.001)
#' y <- c(0.004, -0.006, 0.011, -0.002, 0.001, 0.008, -0.009, 0.005, 0.003, -0.004, 0.002, 0.000)
#' s1 <- sharpe_test(x, y, method = "bootstrap", B = 50)   # seed = NULL: ein Zug aus dem Zustand
#' simlev_seed(42)
#' s2 <- sharpe_test(x, y, method = "bootstrap", B = 50)
#' identical(s1, s2)   # TRUE: dieselbe Aufruffolge nach demselben simlev_seed()
#' set.seed(1)         # wirkt auf SimLev nicht
#' simlev_seed()       # neuer Zustand aus Uhrzeit, Prozessnummer und Zähler
#' @encoding UTF-8
#' @export
simlev_seed <- function(seed = NULL) {
  if (is.null(seed)) .sl_state$rng <- .sl_entropy_state()
  else {
    .sl_state$rng <- .Call(C_sl_rng_seed, .sl_check_seed(seed))
    .sl_state$pid <- Sys.getpid()
    .sl_state$fest <- TRUE
  }
  invisible(seed)
}

# Seed pruefen: ganze Zahl mit |seed| < 2^53 (kein Faktor); liefert double. Seit 1.6.4 ohne Eingabewert in der
# Meldung (bis 1.6.3 "(erhalten: <Wert>)" in der Darstellung der Sprache);
# mit dem Namen fn der Funktion (Baustein ut1.seed; bis dahin "seed: ganze Zahl erwartet")
.sl_check_seed <- function(seed, fn = "simlev_seed") {
  ok <- is.numeric(seed) && !is.factor(seed) && length(seed) == 1L && !is.na(seed) && is.finite(seed) &&
    seed == trunc(seed) && abs(seed) < 2^53
  if (!ok) chk_stop("ut1.seed", fn)
  as.double(seed)
}

# Strom aus einem Seed bzw. Zustand
.sl_stream <- function(seed) {
  s <- new.env(parent = emptyenv())
  s$state <- .Call(C_sl_rng_seed, .sl_check_seed(seed))
  s
}

# seed = NULL -> .sl_next_seed(), sonst geprueft (G bleibt unberuehrt)
.sl_resolve_seed <- function(seed, fn = "simlev_seed") if (is.null(seed)) .sl_next_seed() else .sl_check_seed(seed, fn)

# Hauptstrom einer zufaelligen Funktion: S := Seeding(k bzw. s); fn fuer die Meldung eines ungueltigen seed
.sl_main_stream <- function(seed, fn = "simlev_seed") .sl_stream(.sl_resolve_seed(seed, fn))

# G benutzen (nie innerhalb einer parallelen Einheit)
.sl_global_check <- function() {
  if (isTRUE(.sl_state$in_unit))
    stop("interner Fehler: globaler Zufallszustand in paralleler Einheit", call. = FALSE)
  if (is.null(.sl_state$rng) || (!isTRUE(.sl_state$fest) && !identical(.sl_state$pid, Sys.getpid())))
    .sl_state$rng <- .sl_entropy_state()   # seit 1.7.0 auch im Kindprozess ohne festen Startwert
  invisible(TRUE)
}

# Ziehung ausfuehren und Zustand ersetzen
.sl_draw <- function(fun, stream, ...) {
  if (is.null(stream)) {
    .sl_global_check()
    res <- .Call(fun, .sl_state$rng, ...)
    .sl_state$rng <- res[[2L]]
  } else {
    res <- .Call(fun, stream$state, ...)
    stream$state <- res[[2L]]
  }
  res[[1L]]
}
