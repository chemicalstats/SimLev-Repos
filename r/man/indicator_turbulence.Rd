\name{indicator_turbulence}
\alias{indicator_turbulence}
\encoding{UTF-8}
\title{Finanzielle Turbulenz nach Kritzman und Li (Indikatorbibliothek)}
\description{
Wie ungewöhnlich die Renditen eines Tages über mehrere Anlagen zusammen sind: quadrierte Mahalanobis-Distanz der
Renditen des Tages zu Mittel und Kovarianz der \code{n} Tage davor. Teil der Indikatorbibliothek (Familie
\code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_turbulence(x = NULL, n = NULL, per_asset = NULL, trading = NULL, data = NULL, columns = NULL,
                     trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Tabelle (dann wie \code{data}) oder numerischer Vektor (eine Anlage); Kurse \eqn{> 0}.}
\item{n}{Zahl der Renditen vor dem Tag, aus denen Mittel und Kovarianz kommen (ganze Zahl \eqn{\ge 2}, größer als die
  Zahl der Spalten; Handelstage); Standard 2520.}
\item{per_asset}{\code{TRUE}: geteilt durch die Zahl der Anlagen (Kinlaw und Turkington 2014); Standard \code{FALSE}.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}; bei einer
  Tabelle zählen alle Spalten in \code{columns} zusammen.}
}
\value{
Bei einer Tabelle eine Tabelle mit \code{date} und der Spalte \code{turbulence} und Attribut \code{filled} (Zeilen, die
nicht für alle Spalten Handelstag sind), bei einem Vektor ein Vektor.
}
\details{
\deqn{d_t = (r_t - \mu)^\top \Sigma^{-1} (r_t - \mu)}
(Kritzman und Li 2010, Gl. 2): \eqn{r_t} sind die Log-Renditen der
\eqn{k} Kursspalten am Tag \eqn{t}, \eqn{\mu} und \eqn{\Sigma} (Stichprobe, Divisor \eqn{n - 1}) kommen aus den
\eqn{n} Renditen \eqn{t - n, \dots, t - 1}, ohne den Tag selbst (sonst wäre \eqn{d_t} durch \eqn{(n-1)^2/n} gedeckelt
und gerade extreme Tage würden gestaucht). Die Mahalanobis-Distanz ist \eqn{\sqrt{d_t}}; bei normalverteilten
Renditen und \eqn{n} groß gegenüber \eqn{k} liegt \eqn{d_t} im Mittel etwa bei \eqn{k} (bei kleinerem \eqn{n} darüber). \code{NA} vorn \eqn{n + 1}.

Mehrere Spalten zählen nur an gemeinsamen Handelstagen (ein Tag zählt, wenn er für jede Spalte Handelstag ist;
Renditen bis zum vorigen solchen Tag); ein nicht endlicher Wert in einer Spalte beendet den Abschnitt
für alle. Gerechnet wird über die Cholesky-Zerlegung der Korrelationsmatrix (keine Inverse); Mittel und Kovarianz
laufen als kompensierte gleitende Summen mit Neuaufbau alle 4096 Schritte (je Zeile \eqn{O(k^2 + k^3)}); verliert die
Differenz Stellen (Mittel einer Spalte über 9,9 Standardabweichungen, praktisch nur bei fast konstanter Rendite),
rechnet die Zeile mit zwei Durchgängen. Gemessen gegen 200 Bit: höchstens \eqn{3 \cdot 10^{-13}} relativ (fast
gleichlaufende Spalten), sonst unter \eqn{10^{-14}}.

Eine Spalte ohne Schwankung im Fenster (Standardabweichung im Rundungsrauschen, auch 0) oder eine numerisch singuläre
Kovarianz (kleinstes Pivot der Zerlegung, \eqn{1 - R^2} einer Spalte gegen die vorigen, unter \eqn{(k + 1)\,2^{-47}})
ergibt \code{NA}, mit einem Hinweis und der Zahl dieser Zeilen (Sonderfallliste 31.1, 31.3; wie
\code{\link{indicator_sharpe}}). Fehler bei \eqn{n \le k} (31.2).

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; Fenster zehn Jahre nach
Kinlaw und Turkington):
% indikatoren.tsv: Beginn indicator_turbulence
\tabular{llll}{
  \strong{Methode} \tab \strong{n} \tab \strong{per_asset} \tab \strong{Quelle} \cr
  "kritzman" \tab 2520 (eigene Festlegung) \tab FALSE (eigene Festlegung) \tab Kritzman & Li 2010 \cr
}
Bereiche: n: ganze Zahl ≥ 2; per_asset: TRUE oder FALSE.
% indikatoren.tsv: Ende indicator_turbulence

Fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}.
}
\references{
Kritzman, M., Li, Y. (2010): Skulls, financial turbulence, and risk management. Financial Analysts Journal 66(5), 30-41.
Kinlaw, W., Turkington, D. (2014): Correlation surprise. Journal of Asset Management 14(6), 385-399.
Chow, G., Jacquier, E., Kritzman, M., Lowry, K. (1999): Optimal portfolios in good times and bad. Financial Analysts
Journal 55(3), 65-73.
}
\seealso{
\code{\link{indicator_correlation}}, \code{\link{dependence_analysis}}
}
\examples{
set.seed(1)
d <- data.frame(date = as.Date("2020-01-01") + 0:299,
                a = 100 * exp(cumsum(rnorm(300, 0, 0.01))), b = 50 * exp(cumsum(rnorm(300, 0, 0.02))))
tail(indicator_turbulence(d, n = 100, columns = c("a", "b")))
}
