\name{indicator_distance}
\alias{indicator_distance}
\encoding{UTF-8}
\title{Abstand zum gleitenden Mittel (Indikatorbibliothek)}
\description{
Abstand des Kurses zu einem gleitenden Mittel (Disparity, BIAS) als Anteil, als Verhältnis oder in
Schwankungseinheiten, auf Handelstagen. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_distance(x = NULL, n = NULL, unit = NULL, ma = NULL, vol_n = NULL, v = NULL,
                   trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled",
                   "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Pflicht: Fenster des Mittels in Handelstagen (ganze Zahl ≥ 1; bei \code{ma = "hma"} ≥ 2).}
\item{unit}{Pflicht: \code{"return"} (x / MA − 1, Anteil), \code{"ratio"} (x / MA) oder \code{"vol"} ((x − MA) / σ).}
\item{ma}{Pflicht: Art des Mittels, ein Wert von \code{method} in \code{\link{indicator_ma}}; die übrigen Argumente
  von \code{\link{indicator_ma}} gelten mit ihren Standards.}
\item{vol_n}{Nur \code{"vol"}: Fenster der Schwankung σ; \code{NULL} (Standard) = \code{n}.}
\item{v}{Nur mit \code{ma = "tillson_gd"} oder \code{"tillson"}: Volumenfaktor wie in \code{\link{indicator_ma}}.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge (\code{NA} im Anlauf und in Lücken) bzw. Tabelle mit
\code{date}, einer Spalte je Kursspalte und Attribut \code{filled}.
}
\details{
\code{"return"}: D_t = x_t / MA_t − 1; \code{"ratio"}: x_t / MA_t (Kurse > 0, sonst Fehler; ein Mittel ≤ 0, möglich
bei überschießenden Mitteln wie HMA oder DEMA, ergibt \code{NA}). \code{"vol"}: (x_t − MA_t) / σ_t mit σ_t = EMA der
absoluten Kursänderungen |x_t − x_(t−1)| über \code{vol_n} Handelstage (Gewicht 2 / (vol_n + 1), Start mit dem Mittel
der ersten \code{vol_n} Änderungen; Trendsignal angelehnt an Lempérière u. a. 2014 mit drei Unterschieden: das Mittel enthält den aktuellen Kurs, σ ist ein EMA mit Gewicht 2 / (n + 1), und vol_n ist vom Fenster des Mittels getrennt; genau entspricht es der Quelle mit \code{ma = "wilder"}, \code{vol_n} = 2n − 1, dem Ergebnis mal n / (n − 1) und \code{lag = 1} (die Quelle handelt den Wert von t − 1); σ = 0 (keine Bewegung) ergibt 0. Werte ≤ 0 sind bei \code{"vol"} erlaubt.

Ohne Erfinderwert sind \code{n}, \code{unit} und \code{ma} Pflicht.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_distance
\tabular{llllll}{
  \strong{unit} \tab \strong{n} \tab \strong{ma} \tab \strong{vol_n} \tab \strong{v} \tab \strong{Quelle} \cr
  "return" \tab Pflicht \tab Pflicht \tab – \tab NULL \tab Abstand als Anteil \cr
  "ratio" \tab Pflicht \tab Pflicht \tab – \tab NULL \tab – \cr
  "vol" \tab Pflicht \tab Pflicht \tab NULL \tab NULL \tab angelehnt an Lempérière u. a. 2014 \cr
}
Bereiche: n: ganze Zahl ≥ 1; ma: einer von "sma", "wma", "alma", "ema", "wilder", "dema", "tema", "tillson_gd", "tillson", "hma", "zlema", "median"; vol_n: ganze Zahl ≥ 1; v: Zahl.
% indikatoren.tsv: Ende indicator_distance

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_ma}}, \code{\link{indicator_bands}}
}
\examples{
x <- 100 * cumprod(1 + c(0, 0.01, -0.02, 0.015, 0.005, -0.01, 0.02, 0.01, 0.004, -0.006))
indicator_distance(x, n = 4, unit = "return", ma = "sma")
indicator_distance(x, n = 3, unit = "vol", ma = "ema")
}
