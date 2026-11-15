\name{indicator_regression}
\alias{indicator_regression}
\encoding{UTF-8}
\title{Rollierende lineare Regression (Indikatorbibliothek)}
\description{
Lineare Regression einer Reihe gegen die Zeit oder gegen eine Vergleichsreihe über ein Fenster aus Handelstagen:
Regressionswert, Prognose, Winkel, Steigung, Achsenabschnitt, Bestimmtheitsmaß, t-Wert, Korrelation (CTI nach
Ehlers) und Clenows Momentum. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_regression(x = NULL, n = NULL, output = NULL, y = NULL, log = NULL, ppy = NULL,
                     trading = NULL, data = NULL, columns = NULL,
                     trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}).}
\item{n}{Fenster in Handelstagen (ganze Zahl \eqn{\ge 2}, bei \code{"t"} \eqn{\ge 3}); Standard je Ausgabe siehe
  Tabelle.}
\item{output}{Pflicht: \code{"value"} (Regressionswert am letzten Tag des Fensters), \code{"forecast"} (Prognose
  für den nächsten Tag), \code{"angle"} (Winkel der Steigung in Grad), \code{"t"} (t-Wert der Steigung),
  \code{"slope"}, \code{"intercept"}, \code{"r2"}, \code{"cor"} oder \code{"clenow"}.}
\item{y}{\code{NULL} (Standard): Regression gegen die Zeit \eqn{j = 0, \dots, n-1} (älteste Zeile 0). Sonst
  Vergleichsreihe (Vektor gleicher Länge bzw. Name einer Kursspalte von \code{data}); dann nur \code{"t"},
  \code{"slope"} (Beta), \code{"intercept"} (Alpha), \code{"r2"} und \code{"cor"}.}
\item{log}{\code{TRUE}: Regression der Logarithmen (\code{x} und \code{y} müssen Kurse \eqn{> 0} sein);
  \code{NULL} (Standard) bzw. \code{FALSE}: der Werte selbst. Nicht bei \code{"clenow"} (rechnet immer mit
  \eqn{\log x}).}
\item{ppy}{Nur \code{"clenow"}: Handelstage je Jahr; \code{NULL} (Standard) = aus den Daten (Zahl der
  Handelstage weniger eins durch die Jahre der Datumsspanne). Bei einem Vektor Pflicht.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}; mit
  \code{y} wie bei \code{\link{indicator_correlation}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte und Attribut
\code{filled}.
}
\details{
Kleinste Quadrate im Fenster mit zwei Durchgängen (Mittel, dann zentrierte Produkte mit Korrekturterm): Steigung
\eqn{b = S_{xr}/S_{rr}} mit dem Regressor \eqn{r} (Zeit bzw. \code{y}), Achsenabschnitt \eqn{a = \bar x - b\bar r}
(gegen die Zeit der Wert an der ältesten Zeile), \code{"value"} \eqn{= a + b(n-1)} (TA-Lib \code{LINEARREG}),
\code{"forecast"} \eqn{= a + bn} (TA-Lib \code{TSF}), \code{"angle"} \eqn{= \arctan(b)\cdot 180/\pi}
(\code{LINEARREG_ANGLE}), \code{"r2"} das Quadrat der Korrelation, \code{"t"} \eqn{= b/\sqrt{SSR/((n-2)S_{rr})}}
mit der Summe der quadrierten Reste \eqn{SSR} (dritter Durchgang).

\code{"cor"} gegen die Zeit ist der Correlation Trend Indicator von Ehlers (2020): Korrelation nach Pearson der
Kurse mit der Zeit; in einem flachen Fenster (alle Werte gleich) steht wie in Ehlers' Code der Vorwert, im ersten
Fenster eines Abschnitts 0 (Sonderfallliste 4.2). TTR \code{CTI} rechnet die Rangkorrelation (Spearman, Ausnahme
T-5). \code{"cor"} gegen \code{y} ist \code{\link{indicator_correlation}} (gleicher Rechenweg; flach \code{NA}).

\code{"clenow"}: Regression von \eqn{\log x} gegen die Zeit, Ergebnis \eqn{(e^{b\,\mathrm{ppy}} - 1)\,R^2} als Anteil
(gerechnet über \code{expm1}; Clenow 2015 nach Sekundärquellen, die mit 250, 252 oder 260 Tagen und mal 100
rechnen; Formelblatt §1.24). Flaches Fenster: 0.

Grenzfälle (Sonderfallliste 4.1 bis 4.7): flaches Fenster gegen die Zeit: Steigung 0, Achsenabschnitt, Wert und
Prognose gleich dem Kurs, Winkel 0, \code{"r2"} und \code{"t"} \code{NA}; perfekte Gerade: \code{"t"} \code{NA}
(unendlich); gegen \code{y} mit konstantem \code{y}: Steigung, Achsenabschnitt, \code{"r2"}, \code{"t"} und
\code{"cor"} \code{NA}; mit konstantem \code{x}: Steigung 0, Achsenabschnitt gleich \code{x}, \code{"r2"} und
\code{"t"} \code{NA}.

\strong{Standards je Ausgabe} (Wert des Erfinders, sonst TTR, sonst TA-Lib, 213 und 216; ohne
alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_regression
\tabular{llllll}{
  \strong{output} \tab \strong{n} \tab \strong{y} \tab \strong{log} \tab \strong{ppy} \tab \strong{Quelle} \cr
  "value" \tab 14 (TA-Lib) \tab – \tab NULL \tab – \tab Katalog §5.G (LINEARREG) \cr
  "forecast" \tab 14 (TA-Lib) \tab – \tab NULL \tab – \tab Katalog §5.G (TSF) \cr
  "angle" \tab 14 (TA-Lib) \tab – \tab NULL \tab – \tab Katalog §5.G (Grad) \cr
  "t" \tab Pflicht \tab NULL \tab NULL \tab – \tab Skizze §1.1 \cr
  "slope" \tab 14 (TA-Lib) \tab NULL \tab NULL \tab – \tab Skizze §1.1 \cr
  "intercept" \tab 14 (TA-Lib) \tab NULL \tab NULL \tab – \tab Skizze §1.1 \cr
  "r2" \tab Pflicht \tab NULL \tab NULL \tab – \tab Skizze §1.1 (Quadrat der Korrelation) \cr
  "cor" \tab 20 (TTR) \tab NULL \tab NULL \tab – \tab Ehlers 2020 (CTI, Vorwert bei flachem Fenster, 212) \cr
  "clenow" \tab 90 (eigene Festlegung) \tab – \tab – \tab NULL \tab Formelblatt §1.24 \cr
}
Bereiche: n: ganze Zahl ≥ 2 (value, forecast, angle, slope, intercept, r2, cor, clenow); ganze Zahl ≥ 3 (t); y: Zahlenreihe; log: TRUE oder FALSE; ppy: Zahl > 0.
% indikatoren.tsv: Ende indicator_regression

Handelstage, fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}. Der Aufwand wächst mit Zeilen mal Fenster (Laufzeit bei \code{\link{indicator_ma}}).
}
\references{
Ehlers, J. F. (2020). Correlation As A Trend Indicator. \emph{Technical Analysis of Stocks & Commodities}, Mai 2020
(Traders' Tips).

Clenow, A. F. (2015). \emph{Stocks on the Move}. Equilateral Capital Management.
}
\seealso{
\code{\link{indicator_correlation}}, \code{\link{indicator_ma}}
}
\examples{
x <- c(10, 11, 13, 12, 14, 16, 15, 17, 18, 18)
indicator_regression(x, n = 5, output = "value")
indicator_regression(x, n = 5, output = "slope")
indicator_regression(x, n = 5, output = "cor")
indicator_regression(x, n = 5, output = "clenow", ppy = 252)
y <- c(5, 6, 6, 7, 8, 9, 9, 10, 11, 12)
indicator_regression(x, y = y, n = 5, output = "slope")
}
