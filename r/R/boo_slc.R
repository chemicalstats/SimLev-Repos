# Huellen der C-Bibliothek slc (SimLev core) fuer Zufallszustand, Stroeme, Threads und Speicher (Teil).
#
# Die Rechnung steht in src/slc*.cpp (Kopien von core/, core/sync.py), die .Call-Huellen in
# src/b_gpa.cpp und src/b_gzu.cpp (Registrierung in src/init.cpp, in R als C_sl_*). Kein Code hier ruft R's
# Zufallszahlen auf; set.seed() und .Random.seed wirken auf diese Funktionen nicht.
#
# Diese Datei enthaelt:
#   .onLoad()
#   .sl_stream_from_state()
#   .sl_streams()  Stroeme je Einheit U_i = J^i(S_0), i = 1 ... n (Liste von Stroemen)
#   .sl_draw()  Ziehung ausfuehren und Zustand ersetzen
#   .sl_nprocs()
#   .sl_auto_threads()
#   .sl_mem_avail()

.sl_state$rng <- NULL
.sl_state$counter <- 0
.sl_state$in_unit <- FALSE
.sl_state$pid <- NA_integer_
.sl_state$fest <- FALSE

.onLoad <- function(libname, pkgname) {
  .sl_state$rng <- .sl_entropy_state()
  invisible(NULL)
}

.sl_stream_from_state <- function(state) {
  s <- new.env(parent = emptyenv())
  s$state <- state
  s
}

# Stroeme je Einheit U_i = J^i(S_0), i = 1 ... n (Liste von Stroemen)
.sl_streams <- function(stream, n) {
  st <- if (is.environment(stream)) stream$state else .Call(C_sl_rng_seed, .sl_check_seed(stream))
  lapply(.Call(C_sl_rng_streams, st, as.double(n)), .sl_stream_from_state)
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

# Hoechstwert fuer Parallelitaet (seit 1.6.4; cores und Kern-Threads): Zahl der nutzbaren Prozessoren,
# mindestens 1, aus dem Kern (sl_nprocs, core/slc_gpa_prep.cpp; eine Quelle fuer R, Python und Julia; unter Linux seit
# 1.7.0 hoechstens die dem Prozess erlaubten: Affinitaet und aufgerundetes CPU-Kontingent der cgroup)
.sl_nprocs <- function() .Call(C_sl_nprocs)

# Kern-Threads ausserhalb paralleler Einheiten als Zahl >= 1 (cores = "auto" fuer die Starts des MS-GARCH-Fits, seit
# 1.6.4): .sl_nthreads(), 0 = Zahl der Prozessoren
.sl_auto_threads <- function() {
  v <- .sl_nthreads()
  if (v == 0L) .sl_nprocs() else v
}

# freier Arbeitsspeicher bzw. Speicher des eigenen Prozesses in Bytes laut System (-1 unbekannt; Kern sl_mem_avail,
# sl_mem_self)
.sl_mem_avail <- function() .Call(C_sl_mem_avail)
