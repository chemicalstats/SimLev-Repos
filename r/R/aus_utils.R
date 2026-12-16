# aus_utils.R  —  interne Hilfen (Operator %||% fuer NULL-Ersatzwerte)


# Rechnungen von deep_analysis, data_prep und den gemeinsamen Hilfen im Kern (seit 1.7.0; research_vec op 59, Arten in
# core/slk_por_research.h)
.da_rv <- function(art, x, par, nout) .research_vec(59L, as.double(x), c(art, par), nout)

# Deutsche Monatsabkuerzungen fuer Grafikachsen (month.abb ist englisch)
.monate_kurz <- c("Jan", "Feb", "M\u00e4r", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez")
