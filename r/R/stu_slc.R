# Huellen der C-Bibliothek slc (SimLev core) fuer Zufallszustand, Stroeme, Threads und Speicher (Teil).
#
# Die Rechnung steht in src/slc*.cpp (Kopien von core/, core/sync.py), die .Call-Huellen in
# src/b_gpa.cpp (Registrierung in src/init.cpp, in R als C_sl_*). Kein Code hier ruft R's
# Zufallszahlen auf; set.seed() und .Random.seed wirken auf diese Funktionen nicht.
#
#   - innerhalb einer parallelen Einheit (.sl_in_unit) darf G nicht benutzt werden.
#
# Diese Datei enthaelt:
#   .sl_par_plan()
#   .sl_load_running()
#   .sl_mem_self()
#   .sl_par_probe()
#   .sl_unit_threads()


# expr als parallele Einheit auswerten (G gesperrt)
.sl_in_unit <- function(expr) {
  old <- .sl_state$in_unit
  .sl_state$in_unit <- TRUE
  on.exit(.sl_state$in_unit <- old, add = TRUE)
  expr
}

# Planer fuer cores = "auto" (seit 1.6.4, Kern sl_par_plan in core/slc_gpa_prep.cpp; gleiche Regel in Python und Julia):
# c(Laeufe, Kern-Threads je Lauf) fuer n weitere Einheiten mit Rechenzeit unit_s (Sekunden) und Ergebnisgroesse
# unit_bytes je Einheit. sys 0 = R (Fork). nprocs, mem, self, running und env lassen sich fuer Proben der Regel vorgeben
# (Testschalter fuer andere Rechnergroessen und Fremdlast, nicht oeffentlich); sonst Zahl der Prozessoren, freier
# Speicher laut System, Speicher des eigenen Prozesses, laufende Prozesse und SIMLEV_THREADS.
.sl_par_plan <- function(n, unit_s, unit_bytes = 0, sys = 0L, nprocs = .sl_nprocs(), max_runs = nprocs,
                         env = .sl_env_threads(), mem = .sl_mem_avail(), self = .sl_mem_self(),
                         running = .sl_load_running())
  .Call(C_sl_par_plan, as.integer(sys), as.integer(nprocs), as.integer(max_runs), as.integer(env), as.double(n),
        as.double(unit_s), as.double(unit_bytes), as.double(mem), as.double(self), as.double(running))

# laufende Prozesse laut System einschliesslich des eigenen (-1 unbekannt; Kern sl_load_running)
.sl_load_running <- function() .Call(C_sl_load_running)
.sl_mem_self <- function() .Call(C_sl_mem_self)

# Messzeit vor dem Plan (Kern sl_par_probe): Start eines weiteren Laufs des Systems sys in Sekunden
.sl_par_probe <- function(sys = 0L, self = .sl_mem_self()) .Call(C_sl_par_probe, as.integer(sys), as.double(self))

# Threads je Einheit bei w gleichzeitigen Einheiten (seit 1.6.4): Zahl der Prozessoren %/% w,
# mindestens 1; die Gesamtzahl der Rechenstraenge bleibt damit hoechstens bei der Zahl der Prozessoren
.sl_unit_threads <- function(w) max(1L, .sl_nprocs() %/% as.integer(w))
