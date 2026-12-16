# Huellen der C-Bibliothek slc (SimLev core) fuer Zufallszustand, Stroeme, Threads und Speicher (Teil).
#
# Die Rechnung steht in src/slc*.cpp (Kopien von core/, core/sync.py), die .Call-Huellen in
# src/b_gzu.cpp (Registrierung in src/init.cpp, in R als C_sl_*). Kein Code hier ruft R's
# Zufallszahlen auf; set.seed() und .Random.seed wirken auf diese Funktionen nicht.
#
# Zufallszustand:
#   - globaler Zustand G: .sl_state$rng (raw(32), Host-Bytereihenfolge von uint64_t[4]);
#     beim Laden des Pakets und mit simlev_seed(NULL) aus Uhrzeit, Prozessnummer und Zaehler;
#   - Kindprozess (seit 1.7.0): G merkt sich die Prozessnummer, unter der er gesetzt wurde (.sl_state$pid), und ob er aus
#     einem festen Startwert stammt (.sl_state$fest, simlev_seed(s)). Wird G in einem anderen Prozess benutzt (Fork,
#     z. B. parallel::mclapply) und stammt er nicht aus einem festen Startwert, setzt .sl_global_check dort zuerst einen
#     neuen Zustand wie simlev_seed(NULL); nach simlev_seed(s) bleiben alle Kinder gleich und wiederholbar;
#
# Diese Datei enthaelt:
#   .sl_next_seed()
#   .bcs_rv()
#   .research_vec()


.sl_state <- new.env(parent = emptyenv())

# naechster Startwert aus G (0 ... 2^31 - 1, integer); G rueckt um eine Ausgabe vor
.sl_next_seed <- function() {
  .sl_global_check()
  res <- .Call(C_sl_rng_seed31, .sl_state$rng)
  .sl_state$rng <- res[[2L]]
  res[[1L]]
}

# Rechnungen von backcast und scenarios und der Bindungshuellen im Kern (seit 1.7.0, research_vec op 63; Arten in
# core/slk_iba_verteiler.h bei research_vec)
.bcs_rv <- function(art, x, par = numeric(0), nout = length(x)) .research_vec(63L, x, c(art, par), nout)

# Hilfskerne seit 1.6.5 (core/slk_iba_verteiler.h, research_vec; Python _signals_core.research_vec, Julia
# SignalsCore.research_vec): 1 erwartetes Maximum von N Standardnormalen, 2 sum(1 / (1:n)) wie R, 3 Risikozustand der
# Zielvolatilitaet, 4 expandierender Median, 5 Drawdown-Polster; seit 1.7.0 die Statistik-Helfer (ops 11-22, 39; Liste
# im Kern). Warnungen der Verteilungsbausteine gibt die Huelle wie bei .sl_pt aus.
.research_vec <- function(op, x, par, nout)
  .Call(C_research_vec, as.integer(op), as.numeric(x), as.numeric(par), as.numeric(nout))
