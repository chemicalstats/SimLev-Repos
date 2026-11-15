\name{indicator_sharpe}
\alias{indicator_sharpe}
\encoding{UTF-8}
\title{Rollierende Sharpe- und Sortino-Quote (Indikatorbibliothek)}
\description{
Sharpe- bzw. Sortino-Quote über die letzten \code{n} Renditen aus Kursen, annualisiert, für Vektoren und Tabellen mit
Datumsspalte. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_sharpe(x = NULL, n = NULL, method = c("sharpe", "sortino"), rf = NULL, ppy = NULL,
                 trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}); Kurse \eqn{> 0}.}
\item{n}{Pflicht: Zahl der Renditen im Fenster (ganze Zahl \eqn{\ge 2}; \eqn{n + 1} Kurse, Handelstage).}
\item{method}{\code{"sharpe"} (Standard) oder \code{"sortino"}.}
\item{rf}{Pflicht: risikoloser Zins p. a. als Anteil (0.02 = 2 \%), größer als -1.}
\item{ppy}{Perioden je Jahr; ohne Angabe bei einer Tabelle die Handelstage je Jahr aus den Daten, bei einem Vektor
  Pflicht.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte und Attribut
\code{filled}.
}
\details{
Renditen \eqn{r_t = C_t / C_{t-1} - 1} von Handelstag zu Handelstag, Überschuss \eqn{e = r - r_f} mit
\eqn{r_f = (1 + rf)^{1/ppy} - 1} (geometrisch). Formeln wie \code{result_analysis()} (Katalog §5.F):
\code{"sharpe"} = \eqn{mean(e) \cdot ppy / (sd(e) \sqrt{ppy})} mit der Stichproben-Standardabweichung,
\code{"sortino"} = \eqn{mean(e) \cdot ppy / (\sqrt{mean(\min(e, 0)^2)} \sqrt{ppy})}. Ein Fenster ohne Schwankung
(Standardabweichung im Rundungsrauschen, \eqn{sd \le 16 \sqrt{n}\,\epsilon (1 + \max|e|)})
bzw. ohne negative Überschussrendite hat keine Quote: \code{NA}, mit einem Hinweis und der Zahl dieser Zeilen
(Sonderfallliste 33.1, 33.2). \code{NA} vorn \eqn{n}.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib):
% indikatoren.tsv: Beginn indicator_sharpe
\tabular{lllll}{
  \strong{method} \tab \strong{n} \tab \strong{rf} \tab \strong{ppy} \tab \strong{Quelle} \cr
  "sharpe" \tab Pflicht \tab Pflicht \tab NULL \tab Sharpe 1966 \cr
  "sortino" \tab Pflicht \tab Pflicht \tab NULL \tab Sortino (Katalog §5.F) \cr
}
Bereiche: n: ganze Zahl ≥ 2; rf: Zahl > -1; ppy: Zahl > 0.
% indikatoren.tsv: Ende indicator_sharpe

Fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}. Der Aufwand wächst mit Zeilen mal Fenster (Laufzeit bei \code{\link{indicator_ma}}).
}
\references{
Sharpe, W. F. (1966): Mutual fund performance. The Journal of Business 39(S1), ab S. 119.
Sortino, F. A., Price, L. N. (1994): Performance measurement in a downside risk framework. The Journal of Investing
3(3), 59-64.
}
\seealso{
\code{\link{result_analysis}}, \code{\link{indicator_drawdown}}
}
\examples{
x <- c(100, 101, 100.5, 102, 103, 102.2, 104, 105.5, 104.8, 106)
indicator_sharpe(x, n = 5, rf = 0.02, ppy = 252)
indicator_sharpe(x, n = 5, method = "sortino", rf = 0, ppy = 252)
}
