\name{indicator_macd}
\alias{indicator_macd}
\encoding{UTF-8}
\title{MACD, APO und PPO (Indikatorbibliothek)}
\description{
Moving Average Convergence/Divergence nach Appel: Differenz zweier gleitender Mittel (APO) bzw. ihr Verhältnis in
Prozent (PPO), mit Signallinie und Histogramm. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_macd(x = NULL, fast = NULL, scale = c("price", "percent"), slow = NULL, signal = NULL,
               ma = NULL, trading = NULL, data = NULL, columns = NULL, trading_days = c("auto",
               "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{fast, slow}{Fenster des schnellen und des langsamen Mittels (Standard 12 und 26, TTR); \code{fast < slow}.}
\item{scale}{\code{"price"} (Standard; M = MA_fast − MA_slow in Kurseinheiten, APO) oder \code{"percent"} (PPO: M =
  100 (MA_fast / MA_slow − 1), Kurse > 0).}
\item{signal}{Fenster der Signallinie (Standard 9, TTR).}
\item{ma}{Art der Mittel: \code{"ema"} (Standard, Appel), \code{"sma"} oder \code{"wilder"}; gilt für alle drei
  Mittel.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}, aber mit mehreren Ausgaben: bei einem Vektor eine Tabelle mit den Spalten
\code{macd}, \code{signal}, \code{hist}, bei einer Tabelle je Kursspalte die Spalten \code{<spalte>.<ausgabe>} und
Attribut \code{filled}.
}
\details{
Signallinie = Mittel der Art \code{ma} über die MACD-Werte (Start mit dem Mittel der ersten \code{signal} gültigen
Werte), Histogramm \code{hist = macd − signal}. Jedes exponentielle Mittel startet mit dem Mittel seiner ersten
Werte; \code{macd} beginnt in Zeile \code{slow} eines Abschnitts, \code{signal} und \code{hist} in Zeile \code{slow +
signal − 1}.

Abweichung zu TTR: \code{TTR::MACD} liefert standardmäßig den PPO (\code{percent = TRUE}); hier ist \code{scale =
"price"} der Standard.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_macd
\tabular{llllll}{
  \strong{scale} \tab \strong{fast} \tab \strong{slow} \tab \strong{signal} \tab \strong{ma} \tab \strong{Quelle} \cr
  "price" \tab 12 (TTR) \tab 26 (TTR) \tab 9 (TTR) \tab "ema" (Erfinder) \tab Appel 1979 (Katalog §5.B) \cr
  "percent" \tab 12 (TTR) \tab 26 (TTR) \tab 9 (TTR) \tab "ema" (Erfinder) \tab Katalog §5.B (PPO) \cr
}
Bereiche: fast: ganze Zahl ≥ 1; slow: ganze Zahl ≥ 1; signal: ganze Zahl ≥ 1; ma: einer von "ema", "sma", "wilder".
% indikatoren.tsv: Ende indicator_macd

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_ma}}, \code{\link{signal_cross}}, \code{\link{indicator_trix}}
}
\examples{
set.seed(1); x <- 100 * cumprod(1 + rnorm(80, 0, 0.01))
tail(indicator_macd(x), 3)
tail(indicator_macd(x, scale = "percent"), 3)
}
