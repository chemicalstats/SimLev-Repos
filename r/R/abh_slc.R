# Huellen der C-Bibliothek slc (SimLev core) fuer Zufallszustand, Stroeme, Threads und Speicher (Teil).
#
# Die Rechnung steht in src/slc*.cpp (Kopien von core/, core/sync.py), die .Call-Huellen in
# src/b_gzu.cpp (Registrierung in src/init.cpp, in R als C_sl_*). Kein Code hier ruft R's
# Zufallszahlen auf; set.seed() und .Random.seed wirken auf diese Funktionen nicht.
#
# Diese Datei enthaelt:
#   .sl_stream()  Strom aus einem Seed bzw. Zustand
#   .sl_resolve_seed()  seed = NULL -> .sl_next_seed(), sonst geprueft (G bleibt unberuehrt)
#   .sl_main_stream()
#   .sl_nthreads()
#   .sl_env_threads()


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

# Threads der elementweisen Kerne (seit 1.6.0): Umgebungsvariable SIMLEV_THREADS (ASCII-Ziffern, >= 1), sonst 0 =
# Hoechstwert (Zahl der Prozessoren; bis 1.6.3 hoechstens 8). Seit 1.6.4 wird mehr als der
# Hoechstwert mit einem Hinweis (einmal je Sitzung) begrenzt; wie python/simlev/_gzu_lib.py und julia/src/abh_slib.jl.
# Seit 1.6.4 zusaetzlich je parallele Einheit hoechstens .sl_state$thread_cap Threads (von
# .par_lapply gesetzt: Zahl der Prozessoren / Zahl der gleichzeitigen Einheiten, mindestens 1), auch bei gesetztem
# SIMLEV_THREADS (ohne Hinweis).
.sl_nthreads <- function() {
  v <- .sl_env_threads()
  if (v >= 1L) {
    mx <- .sl_nprocs()
    if (v > mx) {
      if (!isTRUE(.sl_state$threads_hint)) {
        assign("threads_hint", TRUE, envir = .sl_state)
        message(chk_msg("hinweis.prozessoren", "SIMLEV_THREADS", mx))
      }
      v <- mx
    }
  }
  cap <- .sl_state$thread_cap
  if (!is.null(cap)) v <- if (v == 0L) cap else min(v, cap)
  v
}

# SIMLEV_THREADS als ganze Zahl >= 1, sonst 0 (ohne Begrenzung und Hinweis; seit 1.6.4 nur ASCII-Ziffern;
# "2.7", "0x10", "+3" wie andere Fehlwerte: 0)
.sl_env_threads <- function() {
  v <- trimws(Sys.getenv("SIMLEV_THREADS", ""), whitespace = "[ \t\r\n]")
  v <- if (grepl("^[0-9]+$", v)) suppressWarnings(as.integer(v)) else NA_integer_
  if (is.na(v) || v < 1L) 0L else v
}
