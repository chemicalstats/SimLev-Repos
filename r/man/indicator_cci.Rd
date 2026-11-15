\name{indicator_cci}
\alias{indicator_cci}
\encoding{UTF-8}
\title{Commodity Channel Index (Indikatorbibliothek)}
\description{
Commodity Channel Index nach Lambert (1980) auf Schlusskursen. Teil der Indikatorbibliothek (Familie
\code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_cci(x = NULL, n = NULL, c = NULL, trading = NULL, data = NULL, columns = NULL,
              trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Fenster in Handelstagen (ganze Zahl ≥ 2; Standard 20, TTR).}
\item{c}{Skalenfaktor > 0 (Standard 0,015, Lambert).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge (\code{NA} im Anlauf und in Lücken) bzw. Tabelle mit
\code{date}, einer Spalte je Kursspalte und Attribut \code{filled}.
}
\details{
CCI_t = (x_t − SMA_t) / (c MD_t) mit MD_t = mittlere absolute Abweichung der \code{n} Werte des Fensters vom SMA. Der
typische Preis (H + L + C) / 3 ist auf Schlusskursen der Kurs (wie TTR mit einer Spalte). Konstantes Fenster: 0 (wie
TA-Lib; TTR liefert \code{NaN}).

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_cci
\tabular{llll}{
  \strong{Methode} \tab \strong{n} \tab \strong{c} \tab \strong{Quelle} \cr
  "lambert" \tab 20 (TTR) \tab 0.015 (Erfinder) \tab Lambert 1980 \cr
}
Bereiche: n: ganze Zahl ≥ 2; c: Zahl > 0.
% indikatoren.tsv: Ende indicator_cci

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}. Der Aufwand wächst mit Zeilen mal Fenster (Laufzeit bei \code{\link{indicator_ma}}).
}
\seealso{
\code{\link{indicator_bands}}, \code{\link{indicator_rolling}}
}
\examples{
set.seed(1); x <- 100 * cumprod(1 + rnorm(40, 0, 0.01))
tail(indicator_cci(x), 3)
}
