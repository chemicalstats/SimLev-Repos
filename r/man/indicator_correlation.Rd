\name{indicator_correlation}
\alias{indicator_correlation}
\encoding{UTF-8}
\title{Rollierende Korrelation und Kovarianz (Indikatorbibliothek)}
\description{
Korrelation nach Pearson bzw. Kovarianz zweier Reihen über ein Fenster aus gemeinsamen Handelstagen, für Vektoren und
Tabellen mit Datumsspalte. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_correlation(x = NULL, y = NULL, output = c("cor", "cov"), n = NULL, trading = NULL,
                      data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}).}
\item{y}{Pflicht: Vergleichsreihe. Bei einem Vektor \code{x} ein Zahlenvektor gleicher Länge, bei einer Tabelle der
  Name einer Kursspalte von \code{data}.}
\item{output}{\code{"cor"} (Korrelation, Standard) oder \code{"cov"} (Kovarianz als Stichprobe, Teiler
  \eqn{n - 1}, wie R \code{cov()} und TTR \code{runCov}).}
\item{n}{Fenster in Handelstagen (ganze Zahl \eqn{\ge 2}); Standard 10 (TTR).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}; ein
  \code{trading} gilt für beide Reihen.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte (jede gegen
\code{y}) und Attribut \code{filled}.
}
\details{
Zwei Durchgänge je Fenster (Mittel, dann zentrierte Produkte mit Korrekturterm, wie die Varianz von
\code{\link{indicator_rolling}}); die Kovarianz ist die Populationskovarianz mal \eqn{n/(n-1)}, mit \code{y = x}
also gleich \code{indicator_rolling(x, stat = "var")} (bis auf die Begrenzung der Varianz auf \eqn{\ge 0}). Die
Korrelation ist \eqn{S_{xy}/(\sqrt{S_{xx}}\sqrt{S_{yy}})}, auf \eqn{[-1, 1]} begrenzt. Ist eine Reihe im Fenster
konstant, ist die Korrelation nicht definiert: \code{NA} (wie R \code{cor()}; TA-Lib liefert 0, TTR \code{NaN});
die Kovarianz ist dann 0.

Handelstage: bei einer Tabelle der Schnitt der Handelstage von Kursspalte und \code{y}; das Attribut \code{filled}
der Ausgabe markiert die Zeilen, die für eines von beiden keine Handelstage sind. Ein nicht endlicher Wert in einer
der beiden Reihen beendet den Abschnitt für beide. Der Aufwand wächst mit Zeilen mal Fenster (Laufzeit bei \code{\link{indicator_ma}}).

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib):
% indikatoren.tsv: Beginn indicator_correlation
\tabular{llll}{
  \strong{output} \tab \strong{y} \tab \strong{n} \tab \strong{Quelle} \cr
  "cor" \tab Pflicht \tab 10 (TTR) \tab Katalog G1.3 \cr
  "cov" \tab Pflicht \tab 10 (TTR) \tab Katalog G1.3 \cr
}
Bereiche: y: Zahlenreihe; n: ganze Zahl ≥ 2.
% indikatoren.tsv: Ende indicator_correlation

Fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_regression}}, \code{\link{indicator_rolling}}
}
\examples{
x <- c(1, 2, 4, 3, 5, 7, 6, 8)
y <- c(2, 1, 3, 5, 4, 6, 8, 7)
indicator_correlation(x, y, n = 4)
indicator_correlation(x, y, output = "cov", n = 4)
}
