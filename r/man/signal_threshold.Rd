\name{signal_threshold}
\alias{signal_threshold}
\alias{signal_cross}
\encoding{UTF-8}
\title{Schwellen- und Kreuzungssignale für Indikatoren}
\description{
Bindeglieder zwischen den Indikatoren (\code{indicator_*}) und den Signalen: \code{signal_threshold} vergleicht eine
Reihe mit einer Kauf- und einer Verkaufsschwelle, \code{signal_cross} vergleicht zwei Reihen. Ausgabe wie die übrigen
Signal-Bausteine (\code{\link{signals}}), seit 1.6.6.
}
\usage{
signal_threshold(x = NULL, buy = NULL, sell = NULL, band = 0, lag = 0, trading = NULL, data = NULL,
                 column = NULL)

signal_cross(x = NULL, y = NULL, band = 0, lag = 0, trading = NULL, data = NULL, column = NULL)
}
\arguments{
\item{x}{Numerischer Vektor, z. B. ein Indikator (\code{indicator_rsi(p)}) oder Kurse; \code{NA} erlaubt. Seit 1.6.6
  auch die Tabelle (wie \code{data}, Spalte über \code{column}).}
\item{buy, sell}{Nur \code{signal_threshold}, Pflicht: Kauf- und Verkaufsschwelle in Einheiten von \code{x}
  (verschieden). \code{buy < sell}: kaufen unterhalb (z. B. RSI 30/70); \code{buy > sell}: kaufen oberhalb (z. B.
  Momentum 0,05/−0,05).}
\item{y}{Nur \code{signal_cross}, Pflicht: Vergleichsreihe; bei einem Vektor \code{x} ein Zahlenvektor gleicher
  Länge, bei einer Tabelle der Name einer Kursspalte von \code{data}.}
\item{band}{Hysterese (Standard 0, \eqn{\ge 0}): bei \code{signal_threshold} in Einheiten von \code{x} um die
  Schwellen, bei \code{signal_cross} in Prozent von \eqn{|y|}.}
\item{lag}{Verzögerung der Signale in Handelstagen (Standard 0).}
\item{trading, data, column}{Eingabeform und Handelstage wie bei \code{\link{signal_sma}}; \code{signal_cross}
  vergleicht Zeile für Zeile (auch gegen eine Spalte \code{y}, die sich selten ändert, z. B. eine feste Schwelle oder
  einen Zins); nur \code{lag} zählt die Handelstage von \code{x} bzw. \code{column} (an den übrigen Zeilen gilt dann
  das Signal des vorigen Handelstags).}
}
\value{
\code{list(buy, sell)} mit logischen Vektoren der Länge von \code{x} (\code{NA} ergibt \code{FALSE}).
}
\details{
Beide Funktionen sind Pegel wie die übrigen \code{signal_*} (kein Zustandsautomat): das Kaufsignal gilt, solange der
Wert auf der Kaufseite liegt, das Verkaufssignal, solange er auf der Verkaufsseite liegt; dazwischen sind beide
\code{FALSE}, und der Zustand in \code{\link{simulation}} bzw. \code{\link{signal_state}} bleibt.

\code{signal_threshold}: mit \code{buy < sell} Kauf bei \eqn{x \le} \code{buy} \eqn{-} \code{band}, Verkauf bei
\eqn{x >} \code{sell} \eqn{+} \code{band}; mit \code{buy > sell} Kauf bei \eqn{x \ge} \code{buy} \eqn{+}
\code{band}, Verkauf bei \eqn{x <} \code{sell} \eqn{-} \code{band}. Gleichheit mit der Kaufschwelle kauft, mit der
Verkaufsschwelle verkauft nicht (wie \code{\link{signal_momentum}}). \code{buy = sell} ist ein Fehler.

\code{signal_cross}: Kauf bei \eqn{x \ge y + |y| \cdot band/100}, Verkauf bei \eqn{x < y - |y| \cdot band/100}
(Band relativ zu \eqn{|y|}; für \eqn{y \ge 0} gerechnet als \eqn{y (1 \pm band/100)} wie
\code{\link{signal_crossover}}). So funktioniert das Band auch für Reihen mit negativen Werten (MACD gegen seine
Signallinie); nahe \eqn{y = 0} wird es schmal. \code{signal_cross(x, y = indicator_ma(x, n))} ist auf endlichen
Werten gleich \code{signal_sma(x, n)}; bei \code{NA} in \code{x} unterscheiden sich die Mittel (die Indikatoren laufen
nach einer Lücke neu an).
}
\seealso{
\code{\link{signals}}, \code{\link{indicator_rsi}}, \code{\link{indicator_macd}}, \code{\link{signal_state}}
}
\examples{
set.seed(1); p <- 100 * cumprod(1 + rnorm(300, 0, 0.01))
s <- signal_threshold(indicator_rsi(p), buy = 30, sell = 70)
table(signal_state(s))
m <- indicator_macd(p)
s2 <- signal_cross(m$macd, y = m$signal)
identical(signal_cross(p, y = indicator_ma(p, 50)), signal_sma(p, 50))
}
