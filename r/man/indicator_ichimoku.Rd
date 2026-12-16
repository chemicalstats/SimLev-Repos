\name{indicator_ichimoku}
\alias{indicator_ichimoku}
\encoding{UTF-8}
\title{Ichimoku auf Schlusskursen, kausal (Indikatorbibliothek)}
\description{
Linien des Ichimoku Kinko Hyo nach Hosoda auf Schlusskursen, ohne Vorverschiebung und ohne Chikou-Linie, für Vektoren
und Tabellen mit Datumsspalte. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_ichimoku(x = NULL, tenkan = NULL, kijun = NULL, senkou = NULL, trading = NULL, data = NULL,
                   columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}).}
\item{tenkan, kijun, senkou}{Fenster der drei Mittelpunktlinien in Handelstagen (ganze Zahlen \eqn{\ge 1}); Standard
  9, 26 und 52 (verbreitete Werte, Hosoda zugeschrieben; nicht an der Quelle geprüft, daher in der Tabelle
  \dQuote{eigene Festlegung}).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Tabelle mit den Spalten \code{tenkan}, \code{kijun}, \code{senkou_a}, \code{senkou_b}; bei einer Tabelle als Eingabe
mit \code{date}, Spalten \code{<spalte>.<linie>} und Attribut \code{filled}.
}
\details{
\eqn{MID_k = (\max_k C + \min_k C) / 2} über die letzten \eqn{k} Handelstage einschließlich des aktuellen:
\code{tenkan} = \eqn{MID_{tenkan}}, \code{kijun} = \eqn{MID_{kijun}}, \code{senkou_a} = (\code{tenkan} +
\code{kijun}) / 2, \code{senkou_b} = \eqn{MID_{senkou}}. Die übliche Darstellung verschiebt
\code{senkou_a} und \code{senkou_b} um 26 Tage nach vorn und \code{chikou} um 26 Tage zurück; das ist reine Anzeige.
Die Rückverschiebung von \code{chikou} würde im Backtest künftige Kurse nutzen, die nach vorn verschobene Wolke nicht. Hier steht jede Linie an dem Tag, an dem sie bekannt ist. Für die
verschobene Wolke \code{senkou_a} und \code{senkou_b} der Zeile \eqn{t - 26} mit dem Kurs der Zeile \eqn{t}
vergleichen. \code{NA} vorn \eqn{k - 1} je Linie, bei \code{senkou_a} nach der längeren der beiden Linien.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib):
% indikatoren.tsv: Beginn indicator_ichimoku
\tabular{lllll}{
  \strong{Methode} \tab \strong{tenkan} \tab \strong{kijun} \tab \strong{senkou} \tab \strong{Quelle} \cr
  "hosoda" \tab 9 (eigene Festlegung) \tab 26 (eigene Festlegung) \tab 52 (eigene Festlegung) \tab Hosoda \cr
}
Bereiche: tenkan: ganze Zahl ≥ 1; kijun: ganze Zahl ≥ 1; senkou: ganze Zahl ≥ 1.
% indikatoren.tsv: Ende indicator_ichimoku

Fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}.
}
\references{
Hosoda, G. (1969): Ichimoku Kinko Hyo.
}
\seealso{
\code{\link{indicator_rolling}}
}
\examples{
x <- c(10, 11, 12, 11, 10, 9, 10, 12, 13, 12)
indicator_ichimoku(x, tenkan = 3, kijun = 5, senkou = 8)
}
