# Huellen der C-Bibliothek slc (SimLev core) fuer Zufallszustand, Stroeme, Threads und Speicher (Teil).
#
# Die Rechnung steht in src/slc*.cpp (Kopien von core/, core/sync.py), die .Call-Huellen in
# src/b_gzu.cpp (Registrierung in src/init.cpp, in R als C_sl_*). Kein Code hier ruft R's
# Zufallszahlen auf; set.seed() und .Random.seed wirken auf diese Funktionen nicht.
#
# Diese Datei enthaelt:
#   .sl_nthreads()
#   .sl_env_threads()


# Threads der elementweisen Kerne (seit 1.6.0): Umgebungsvariable SIMLEV_THREADS (ASCII-Ziffern, >= 1), sonst 0 =
# Hoechstwert (Zahl der Prozessoren; bis 1.6.3 hoechstens 8). Seit 1.6.4 wird mehr als der
# Hoechstwert mit einem Hinweis (einmal je Sitzung) begrenzt; wie python/simlev/_gpa_lib.py und julia/src/gpa_slib.jl.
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
