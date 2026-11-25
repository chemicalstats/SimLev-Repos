\name{indicator_quantile}
\alias{indicator_quantile}
\encoding{UTF-8}
\title{Rollierende Ordnungsstatistik (Indikatorbibliothek)}
\description{
Gleitender Median, gleitendes Quantil, MAD (Median der absoluten Abweichungen vom Median) und Perzentilrang über ein
Fenster aus Handelstagen, für Vektoren und Tabellen mit Datumsspalte. Teil der Indikatorbibliothek (Familie
\code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_quantile(x = NULL, n = NULL, stat = NULL, prob = NULL, constant = NULL, ties = NULL,
                   current = NULL, trading = NULL, data = NULL, columns = NULL,
                   trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}); beliebige Reihen, auch negative Werte.}
\item{n}{Fenster in Handelstagen (ganze Zahl \eqn{\ge 1}); Standard je Statistik siehe Tabelle.}
\item{stat}{Pflicht: \code{"median"}, \code{"quantile"}, \code{"mad"} oder \code{"percent_rank"}.}
\item{prob}{Nur \code{"quantile"}: Wahrscheinlichkeit \eqn{0 \le p \le 1} (Standard 0,5, TA-Lib).}
\item{constant}{Nur \code{"mad"}: Faktor \eqn{> 0} (Standard 1,4826 wie R \code{mad()} und TTR).}
\item{ties}{Nur \code{"percent_rank"}: \code{"half"} (Standard; gleiche Werte zählen halb) oder \code{"below"}
  (nur echt kleinere zählen, wie Connors).}
\item{current}{Nur \code{"percent_rank"}: \code{"include"} (Standard; Fenster der letzten \code{n} Werte mit dem
  aktuellen) oder \code{"exclude"} (die \code{n} Werte davor, wie Connors).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte und Attribut
\code{filled}.
}
\details{
\code{"median"} wie R \code{median()} (gerades \code{n}: Mittel der beiden mittleren Werte, wie R \code{mean()});
\code{"quantile"} nur Art 7 wie R \code{quantile(type = 7)}; die Standards \code{n = 100} und \code{prob = 0.5} stammen
aus TA-Lib, die Rechenart nicht (TA-Lib \code{PERCENTILE} nimmt den nächsten Rang), die Werte stimmen daher nicht mit
TA-Lib überein; \code{"mad"} wie R \code{mad(x, constant = constant)}: \code{constant} mal Median der Abstände
\eqn{|x_i - \mathrm{Median}|}. \code{"percent_rank"} in Prozent (0 bis 100):
\eqn{100\,(k + h\,g)/n} mit \eqn{k} Werten echt kleiner und \eqn{g} Werten gleich dem aktuellen Wert, \eqn{h = 0{,}5}
bei \code{ties = "half"} (Lehrbuchdefinition, Roscoe 1975; wie TTR \code{runPercentRank}, das als Anteil 0 bis 1
rechnet und Werte innerhalb \eqn{10^{-8}} als gleich zählt) bzw. \eqn{h = 0} bei \code{"below"}; mit
\code{current = "include"} zählt der aktuelle Wert selbst mit (bei \code{"half"} also mindestens \eqn{50/n}), mit
\code{"exclude"} wird er mit den \code{n} Werten davor verglichen (Connors 2012: \code{ties = "below"},
\code{current = "exclude"}). Eine konstante Reihe ergibt 50 bzw. 0.

Anlauf: \code{n - 1} Werte \code{NA}, bei \code{current = "exclude"} \code{n}. Rechnung über eine Ordnungsstruktur
(Fenwick-Baum über die Ränge der Werte des Abschnitts), je Schritt O(log m); \eqn{-0} und \eqn{+0} gelten als
gleich (Ergebnis \eqn{+0}).

\strong{Standards je Statistik} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle
drei Pflicht):
% indikatoren.tsv: Beginn indicator_quantile
\tabular{lllllll}{
  \strong{stat} \tab \strong{n} \tab \strong{prob} \tab \strong{constant} \tab \strong{ties} \tab \strong{current} \tab \strong{Quelle} \cr
  "median" \tab 10 (TTR) \tab – \tab – \tab – \tab – \tab Katalog G1.4 \cr
  "quantile" \tab 100 (TA-Lib) \tab 0.5 (TA-Lib) \tab – \tab – \tab – \tab Katalog G5; Art 7 \cr
  "mad" \tab 10 (TTR) \tab – \tab 1.4826 (TTR) \tab – \tab – \tab Katalog G1.4 \cr
  "percent_rank" \tab 260 (TTR) \tab – \tab – \tab "half" (Lehrbuch) \tab "include" (Lehrbuch) \tab Katalog G4 \cr
}
Bereiche: n: ganze Zahl ≥ 1; prob: Zahl ≥ 0 und ≤ 1; constant: Zahl > 0; ties: einer von "half", "below"; current: einer von "include", "exclude".
% indikatoren.tsv: Ende indicator_quantile

Handelstage, fehlende Werte und Hinweise wie bei \code{\link{indicator_ma}}.
}
\references{
Hyndman, R. J. und Fan, Y. (1996). Sample Quantiles in Statistical Packages. \emph{The American Statistician}
50(4), 361--365.

Connors Research (2012). \emph{An Introduction to ConnorsRSI}.

Fenwick, P. M. (1994). A New Data Structure for Cumulative Frequency Tables. \emph{Software -- Practice and
Experience} 24(3), 327--336.
}
\seealso{
\code{\link{indicator_rolling}}, \code{\link{indicator_ma}}
}
\examples{
x <- c(1, 5, 3, 5, 2, 1, 1, 1, 1, 1)
indicator_quantile(x, n = 4, stat = "median")
indicator_quantile(x, n = 4, stat = "quantile", prob = 0.25)
indicator_quantile(x, n = 4, stat = "mad")
indicator_quantile(x, n = 4, stat = "percent_rank")
indicator_quantile(x, n = 3, stat = "percent_rank", ties = "below", current = "exclude")
}
