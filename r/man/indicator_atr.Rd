\name{indicator_atr}
\alias{indicator_atr}
\encoding{UTF-8}
\title{Average True Range auf Schlusskursen (Indikatorbibliothek)}
\description{
True Range und Average True Range nach Wilder auf Schlusskursen. Teil der Indikatorbibliothek (Familie
\code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_atr(x = NULL, n = NULL, output = c("atr", "tr", "natr"), trading = NULL, data = NULL,
              columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Nur \code{"atr"} und \code{"natr"}: Fenster der Wilder-Glättung (Standard 14, Wilder).}
\item{output}{\code{"atr"} (Standard), \code{"tr"} (True Range) oder \code{"natr"} (ATR relativ zum Kurs, Anteil).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge (\code{NA} im Anlauf und in Lücken) bzw. Tabelle mit
\code{date}, einer Spalte je Kursspalte und Attribut \code{filled}.
}
\details{
Auf Schlusskursen ist die True Range TR_t = |x_t − x_(t−1)| (eine untere Schranke der echten True Range; die ATR ist
etwa halb so groß wie mit Hoch und Tief, Katalog §3.1). ATR = Wilder-Glättung der TR (wie \code{\link{indicator_ma}}
mit \code{method = "wilder"}, Start mit dem Mittel der ersten \code{n} Werte), erster Wert in Zeile n + 1.
\code{"natr"} = ATR / x als Anteil (TA-Lib \code{NATR} in Prozent), Kurse > 0. Konstanter Kurs: 0.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_atr
\tabular{lll}{
  \strong{output} \tab \strong{n} \tab \strong{Quelle} \cr
  "atr" \tab 14 (Erfinder) \tab Wilder 1978 \cr
  "tr" \tab – \tab Wilder 1978 \cr
  "natr" \tab 14 (Erfinder) \tab Katalog §5.D (TA-Lib) \cr
}
Bereiche: n: ganze Zahl ≥ 1.
% indikatoren.tsv: Ende indicator_atr

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_bands}}, \code{\link{indicator_stop}}, \code{\link{indicator_volatility}}
}
\examples{
x <- c(100, 101, 99, 102, 104, 103, 105, 104)
indicator_atr(x, n = 3)
indicator_atr(x, output = "tr")
}
