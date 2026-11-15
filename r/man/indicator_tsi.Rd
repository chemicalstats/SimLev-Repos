\name{indicator_tsi}
\alias{indicator_tsi}
\encoding{UTF-8}
\title{True Strength Index (Indikatorbibliothek)}
\description{
True Strength Index nach Blau (1991): doppelt geglättete Kursänderung relativ zur doppelt geglätteten absoluten
Änderung, mit Signallinie. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_tsi(x = NULL, long = NULL, short = NULL, signal = NULL, trading = NULL, data = NULL,
              columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{long}{Fenster der ersten Glättung (Standard 25, Blau).}
\item{short}{Fenster der zweiten Glättung (Standard 13, Blau).}
\item{signal}{Pflicht: Fenster der Signallinie (exponentielles Mittel der TSI-Werte; ohne Erfinderwert).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}, aber mit mehreren Ausgaben: bei einem Vektor eine Tabelle mit den Spalten \code{tsi},
\code{signal}, bei einer Tabelle je Kursspalte die Spalten \code{<spalte>.<ausgabe>} und Attribut \code{filled}.
}
\details{
TSI = 100 EMA_short(EMA_long(Δ)) / EMA_short(EMA_long(|Δ|)) mit Gewicht 2 / (n + 1) und Start jeder Stufe mit dem
Mittel ihrer ersten Werte; −100 bis 100. Nenner 0 (keine Bewegung): 0. Erster Wert in Zeile \code{long + short} eines
Abschnitts (38 bei 25/13).

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_tsi
\tabular{lllll}{
  \strong{Methode} \tab \strong{long} \tab \strong{short} \tab \strong{signal} \tab \strong{Quelle} \cr
  "blau" \tab 25 (Erfinder) \tab 13 (Erfinder) \tab Pflicht \tab Blau 1991 \cr
}
Bereiche: long: ganze Zahl ≥ 1; short: ganze Zahl ≥ 1; signal: ganze Zahl ≥ 1.
% indikatoren.tsv: Ende indicator_tsi

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_rsi}}, \code{\link{indicator_macd}}
}
\examples{
set.seed(1); x <- 100 * cumprod(1 + rnorm(80, 0, 0.01))
tail(indicator_tsi(x, signal = 7), 3)
}
