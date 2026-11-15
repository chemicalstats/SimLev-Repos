\name{indicator_aroon}
\alias{indicator_aroon}
\encoding{UTF-8}
\title{Aroon auf Schlusskursen (Indikatorbibliothek)}
\description{
Aroon Up, Down und Oszillator nach Chande (1995) auf Schlusskursen, für Vektoren und Tabellen mit Datumsspalte. Teil
der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_aroon(x = NULL, n = NULL, trading = NULL, data = NULL, columns = NULL,
                trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}).}
\item{n}{Rückblick in Handelstagen (ganze Zahl \eqn{\ge 1}); das Fenster umfasst \eqn{n + 1} Zeilen. Standard 20
  (TTR; TA-Lib 14).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Tabelle mit den Spalten \code{up}, \code{down} und \code{oscillator}; bei einer Tabelle als Eingabe mit \code{date},
Spalten \code{<spalte>.<ausgabe>} und Attribut \code{filled}.
}
\details{
\code{up} = \eqn{100 (n - d_H) / n}, \code{down} = \eqn{100 (n - d_L) / n} mit \eqn{d_H}, \eqn{d_L} = Handelstage seit
dem höchsten bzw. tiefsten Kurs der letzten \eqn{n + 1} Zeilen (Katalog §5.B); \code{oscillator} = \code{up} -
\code{down}. Bei mehreren gleichen Höchst- oder Tiefstwerten zählt die jüngste Zeile (wie TTR und TA-Lib;
Sonderfallliste A10, 26.1); ein konstantes Fenster ergibt 100, 100 und 0. Werte in \eqn{[0, 100]} bzw.
\eqn{[-100, 100]}; \code{NA} vorn \eqn{n}.
Standard \code{n = 20} wie TTR. Als Wert von Chande wird verbreitet 25 genannt (etwa bei StockCharts; der
Originalartikel war nicht einzusehen), TA-Lib nimmt 14; wer dem folgen will, gibt \code{n} an.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib):
% indikatoren.tsv: Beginn indicator_aroon
\tabular{lll}{
  \strong{Methode} \tab \strong{n} \tab \strong{Quelle} \cr
  "chande" \tab 20 (TTR) \tab Chande 1995 \cr
}
Bereiche: n: ganze Zahl ≥ 1.
% indikatoren.tsv: Ende indicator_aroon

Fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}.
}
\references{
Chande, T. S. (1995): Aroon (Jahr nach TTR; Zeitschrift nicht belegt, Formel nach ta-lib.org und dem Katalog).
}
\seealso{
\code{\link{indicator_rolling}}, \code{\link{indicator_adx}}
}
\examples{
x <- c(10, 11, 12, 11, 10, 9, 10, 12, 13, 12)
indicator_aroon(x, n = 5)
}
