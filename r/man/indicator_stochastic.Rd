\name{indicator_stochastic}
\alias{indicator_stochastic}
\encoding{UTF-8}
\title{Stochastik und Williams \%R (Indikatorbibliothek)}
\description{
Stochastik nach Lane (\%K, \%D) und Williams \%R auf Schlusskursen, auch auf dem RSI (StochRSI). Teil der
Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_stochastic(x = NULL, n = NULL, scale = c("percent", "williams"), smooth_k = NULL,
                     smooth_d = NULL, source = NULL, rsi_n = NULL, trading = NULL, data = NULL,
                     columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Fenster für Hoch und Tief in Handelstagen (ganze Zahl ≥ 2; Standard 14, TTR).}
\item{scale}{\code{"percent"} (Standard; Ausgabe \code{k}, \code{d} von 0 bis 100) oder \code{"williams"} (\%R von
  −100 bis 0, ungeglättet, Vektor).}
\item{smooth_k}{Glättung von \%K (einfaches Mittel; Standard 3, TTR); bei \code{"williams"} nur 1.}
\item{smooth_d}{Nur \code{"percent"}: Glättung von \%D (Standard 3, TTR).}
\item{source}{\code{"price"} (Standard) oder \code{"rsi"} (Stochastik des Wilder-RSI, Chande und Kroll).}
\item{rsi_n}{Nur mit \code{source = "rsi"}: Fenster des RSI; \code{NULL} (Standard) = \code{n}.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Bei \code{"percent"} wie \code{\link{indicator_ma}}, aber mit mehreren Ausgaben: bei einem Vektor eine Tabelle mit
den Spalten \code{k}, \code{d}, bei einer Tabelle je Kursspalte die Spalten \code{<spalte>.<ausgabe>} und Attribut
\code{filled}. Bei \code{"williams"} wie \code{\link{indicator_ma}}.
}
\details{
K_t = 100 (s_t − min_n s) / (max_n s − min_n s) über die letzten \code{n} Werte von s (Kurs bzw. RSI); \code{k} =
einfaches Mittel von K über \code{smooth_k}, \code{d} = einfaches Mittel von \code{k} über \code{smooth_d} (mit
14/3/3 die langsame Stochastik: \code{k} entspricht \code{slowK}/\code{fastD}, \code{d} \code{slowD} von TTR). Spanne
0: K = 50 (TTR bricht ab, TA-Lib liefert 0). \code{"williams"}: \%R = K − 100 (Definition; die
übliche Formel −100 (max − x) / (max − min) ist algebraisch gleich), Spanne 0: −50. Skala 0 bis 100 (TTR: 0 bis 1).
Mit \code{source = "rsi"} gleich der Verkettung \code{indicator_stochastic(indicator_rsi(x, n = rsi_n), …)}.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_stochastic
\tabular{lllllll}{
  \strong{scale} \tab \strong{n} \tab \strong{smooth_k} \tab \strong{smooth_d} \tab \strong{source} \tab \strong{rsi_n} \tab \strong{Quelle} \cr
  "percent" \tab 14 (TTR) \tab 3 (TTR) \tab 3 (TTR) \tab "price" (Skizze) \tab NULL \tab Lane (Katalog §5.C) \cr
  "williams" \tab 14 (TTR) \tab 1 (TTR) \tab – \tab "price" (Skizze) \tab NULL \tab Williams (Katalog §5.C) \cr
}
Bereiche: n: ganze Zahl ≥ 2; smooth_k: ganze Zahl ≥ 1; smooth_d: ganze Zahl ≥ 1; source: einer von "price", "rsi"; rsi_n: ganze Zahl ≥ 1.
% indikatoren.tsv: Ende indicator_stochastic

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_rsi}}, \code{\link{indicator_bands}}
}
\examples{
set.seed(1); x <- 100 * cumprod(1 + rnorm(60, 0, 0.01))
tail(indicator_stochastic(x), 3)
tail(indicator_stochastic(x, scale = "williams"), 3)
tail(indicator_stochastic(x, source = "rsi"), 3)
}
