\name{indicator_adx}
\alias{indicator_adx}
\encoding{UTF-8}
\title{Directional Movement und ADX auf Schlusskursen (Indikatorbibliothek)}
\description{
Directional Movement Index und Average Directional Index nach Wilder (1978) auf Schlusskursen, für Vektoren und
Tabellen mit Datumsspalte. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_adx(x = NULL, n = NULL, trading = NULL, data = NULL, columns = NULL,
              trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}).}
\item{n}{Glättung in Handelstagen (ganze Zahl \eqn{\ge 1}); Standard 14 (Wilder).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Tabelle mit den Spalten \code{plus_di}, \code{minus_di}, \code{dx} und \code{adx} (je 0 bis 100); bei einer Tabelle als
Eingabe mit \code{date}, Spalten \code{<spalte>.<ausgabe>} und Attribut \code{filled}.
}
\details{
Mit Hoch = Tief = Schluss ist \eqn{\Delta_t = C_t - C_{t-1}}, \eqn{+DM = \max(\Delta, 0)},
\eqn{-DM = \max(-\Delta, 0)}, \eqn{TR = |\Delta|}. Wilder-Summen \eqn{W} (erster Wert = Summe der ersten \eqn{n}
Werte, danach \eqn{W - W/n + x}); \code{plus_di} = \eqn{100 W(+DM) / W(TR)}, \code{minus_di} = \eqn{100 W(-DM) /
W(TR)}, \code{dx} = \eqn{100 |W(+DM) - W(-DM)| / (W(+DM) + W(-DM))} (gleich \eqn{100 |+DI - -DI| / (+DI + -DI)},
ohne die Rundung der DI), \code{adx}: erster Wert = Mittel der ersten \eqn{n} DX, danach \eqn{(ADX (n - 1) + DX) / n}.
\code{NA} vorn \eqn{n} (DI, DX) bzw. \eqn{2n - 1} (ADX). Ohne jede Bewegung (\eqn{W(TR) = 0}) gilt \code{plus_di} =
\code{minus_di} = 50 und \code{dx} = 0 (Sonderfallliste 27.1).

Auf Schlusskursen ist \code{plus_di} der RSI nach Wilder, \code{minus_di} = 100 - RSI, \code{dx} =
\eqn{|2 RSI - 100|}; \code{adx} bringt gegenüber dem RSI nur eine zweite Glättung des Betrags. Die Fassung mit Hoch und
Tief (TTR \code{ADX}, TA-Lib \code{ADX}) ist nicht nachgebildet; mit H = L = C gleich TA-Lib erst nach dem Anlauf (ab
etwa 7 n Zeilen auf 0,01 Punkte), denn TA-Lib startet die Wilder-Summen mit n − 1 Werten (SimLev nach Wilder); TTR
startet die Wilder-Summen ebenfalls anders.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib):
% indikatoren.tsv: Beginn indicator_adx
\tabular{lll}{
  \strong{Methode} \tab \strong{n} \tab \strong{Quelle} \cr
  "wilder" \tab 14 (Erfinder) \tab Wilder 1978 \cr
}
Bereiche: n: ganze Zahl ≥ 1.
% indikatoren.tsv: Ende indicator_adx

Fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}.
}
\references{
Wilder, J. W. (1978): New Concepts in Technical Trading Systems. Trend Research.
}
\seealso{
\code{\link{indicator_ma}} (\code{method = "wilder"}), \code{\link{indicator_efficiency}}
}
\examples{
x <- c(10, 10.4, 10.2, 10.9, 11.3, 11.1, 11.8, 12.0, 11.6, 12.4, 12.9, 12.5)
indicator_adx(x, n = 3)
}
