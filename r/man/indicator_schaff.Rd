\name{indicator_schaff}
\alias{indicator_schaff}
\encoding{UTF-8}
\title{Schaff Trend Cycle (Indikatorbibliothek)}
\description{
Schaff Trend Cycle (Schaff 2008): doppelte Stochastik des MACD mit Glättung, 0 bis 100. Teil der Indikatorbibliothek
(Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_schaff(x = NULL, fast = NULL, slow = NULL, cycle = NULL, factor = NULL, trading = NULL,
                 data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{fast, slow}{Fenster der exponentiellen Mittel des MACD (Standard 23 und 50, Schaff); \code{fast < slow}.}
\item{cycle}{Fenster der beiden Stochastik-Stufen (Standard 10, Schaff).}
\item{factor}{Glättungsfaktor 0 < f ≤ 1 (Standard 0,5, Schaff).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge (\code{NA} im Anlauf und in Lücken) bzw. Tabelle mit
\code{date}, einer Spalte je Kursspalte und Attribut \code{filled}.
}
\details{
MACD = EMA_fast − EMA_slow; Frac1 = 100 (MACD − min) / (max − min) über \code{cycle} Werte, bei Spanne 0 der Vorwert
(Start 0; Schaff); PF = PF + f (Frac1 − PF), Start mit dem ersten Frac1; dieselbe Stufe auf PF ergibt den STC
(Formelblatt §1.15). Die exponentiellen Mittel starten wie alle der Bibliothek mit dem Mittel der ersten Werte (wie
TA-Lib; Schaffs EasyLanguage-Code startet mit dem ersten Kurs); der Unterschied klingt ab. Erster Wert in Zeile
\code{slow + 2 (cycle − 1)} eines Abschnitts.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_schaff
\tabular{llllll}{
  \strong{Methode} \tab \strong{fast} \tab \strong{slow} \tab \strong{cycle} \tab \strong{factor} \tab \strong{Quelle} \cr
  "schaff" \tab 23 (Erfinder) \tab 50 (Erfinder) \tab 10 (Erfinder) \tab 0.5 (Erfinder) \tab Schaff 2008 (Formelblatt §1.15) \cr
}
Bereiche: fast: ganze Zahl ≥ 1; slow: ganze Zahl ≥ 1; cycle: ganze Zahl ≥ 1; factor: Zahl > 0 und ≤ 1.
% indikatoren.tsv: Ende indicator_schaff

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_macd}}, \code{\link{indicator_stochastic}}
}
\examples{
set.seed(1); x <- 100 * cumprod(1 + rnorm(120, 0, 0.01))
tail(indicator_schaff(x), 3)
}
