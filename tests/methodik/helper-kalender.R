# helper-kalender.R
# Seit 1.6.7 zählt in simulation() ohne Attribut filled ein Tag, an dem kein Asset einen neuen Kurs
# hat, nicht als Handelstag (Regel auto der Indikatoren). Die Handrechnungen der Engine-, Steuer- und Entnahmetests
# setzen stilisierte Kurse (Stufen, Konstanten) auf Kalendertagen voraus, an denen jeder Tag ein Handelstag ist:
# .en_alle setzt dafür das Attribut filled (alle FALSE) wie series_align() ohne Lücken; eine Tabelle mit filled bleibt.
.en_alle <- function(df) {
  if (!is.data.frame(df) || !is.null(attr(df, "filled"))) return(df)
  sp <- setdiff(names(df), "date")
  attr(df, "filled") <- matrix(FALSE, nrow(df), length(sp), dimnames = list(NULL, sp))
  df
}
