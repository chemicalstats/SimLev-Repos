\name{indicator_trix}
\alias{indicator_trix}
\encoding{UTF-8}
\title{TRIX (Indikatorbibliothek)}
\description{
Änderungsrate einer dreifach exponentiell geglätteten Reihe (Hutson 1983) mit Signallinie. Teil der
Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_trix(x = NULL, n = NULL, signal = NULL, trading = NULL, data = NULL, columns = NULL,
               trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Fenster der drei exponentiellen Mittel (Standard 20, TTR).}
\item{signal}{Fenster der Signallinie (exponentielles Mittel der TRIX-Werte; Standard 9, TTR).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}, aber mit mehreren Ausgaben: bei einem Vektor eine Tabelle mit den Spalten
\code{trix}, \code{signal}, bei einer Tabelle je Kursspalte die Spalten \code{<spalte>.<ausgabe>} und Attribut
\code{filled}.
}
\details{
E3 = EMA(EMA(EMA(x))) mit Gewicht 2 / (n + 1), jede Stufe mit dem Mittel ihrer ersten \code{n} Werte gestartet;
TRIX_t = E3_t / E3_(t−1) − 1 als Anteil (TTR und TA-Lib rechnen in Prozent, also mal 100). Kurse >
0. Erster Wert in Zeile 3 (n − 1) + 2 eines Abschnitts.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_trix
\tabular{llll}{
  \strong{Methode} \tab \strong{n} \tab \strong{signal} \tab \strong{Quelle} \cr
  "trix" \tab 20 (TTR) \tab 9 (TTR) \tab Hutson 1983 (Katalog §5.B) \cr
}
Bereiche: n: ganze Zahl ≥ 1; signal: ganze Zahl ≥ 1.
% indikatoren.tsv: Ende indicator_trix

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_macd}}, \code{\link{indicator_ma}}
}
\examples{
set.seed(1); x <- 100 * cumprod(1 + rnorm(80, 0, 0.01))
tail(indicator_trix(x, n = 5, signal = 3), 3)
}
