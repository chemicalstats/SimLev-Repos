# Huellen der C-Bibliothek slc (SimLev core) fuer Zufallszustand, Stroeme, Threads und Speicher (Teil).
#
# Die Rechnung steht in src/slc*.cpp (Kopien von core/, core/sync.py), die .Call-Huellen in
# src/b_gzu.cpp (Registrierung in src/init.cpp, in R als C_sl_*). Kein Code hier ruft R's
# Zufallszahlen auf; set.seed() und .Random.seed wirken auf diese Funktionen nicht.
#
# Diese Datei enthaelt:
#   .bcs_rv()
#   .sl_sample()  Stichprobe aus 1 ... n (wie sample.int); Ergebnis integer

# Rechnungen von backcast und scenarios und der Bindungshuellen im Kern (seit 1.7.0, research_vec op 63; Arten in
# core/slk_por_research.h bei research_vec)
.bcs_rv <- function(art, x, par = numeric(0), nout = length(x)) .research_vec(63L, x, c(art, par), nout)

# Stichprobe aus 1 ... n (wie sample.int); Ergebnis integer
.sl_sample <- function(n, size = n, replace = FALSE, prob = NULL, stream = NULL)
  .sl_draw(C_sl_sample, stream, as.double(n), as.double(size), as.logical(replace),
           if (is.null(prob)) NULL else as.double(prob))
