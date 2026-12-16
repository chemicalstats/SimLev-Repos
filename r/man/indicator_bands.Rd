\name{indicator_bands}
\alias{indicator_bands}
\encoding{UTF-8}
\title{Bänder und Kanäle (Indikatorbibliothek)}
\description{
Bollinger-Bänder, Keltner- und Donchian-Kanal und Hüllkurven mit \%B und Bandbreite. Teil der Indikatorbibliothek
(Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_bands(x = NULL, n = NULL, type = NULL, k = NULL, atr_n = NULL, ma = NULL, lag = NULL,
                trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled",
                "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Fenster in Handelstagen; Standard je Typ siehe Tabelle (Bollinger ≥ 2).}
\item{type}{Pflicht: \code{"bollinger"}, \code{"keltner"}, \code{"donchian"} oder \code{"envelope"}.}
\item{k}{Breite: Bollinger in Standardabweichungen (Standard 2), Keltner in ATR (Standard 2, TTR), Hüllkurve als
  Anteil der Mitte (Pflicht, z. B. 0,05); k ≥ 0; nicht für Donchian.}
\item{atr_n}{Nur Keltner: Fenster der ATR; \code{NULL} (Standard) = \code{n}.}
\item{ma}{Art der Mitte wie \code{method} in \code{\link{indicator_ma}}: Bollinger \code{"sma"} (Standard), Keltner
  \code{"ema"} (Standard), Hüllkurve Pflicht; nicht für Donchian.}
\item{lag}{Band aus den Zeilen bis t − \code{lag} (Handelstage, Standard 0); mit \code{lag = 1} kann der Kurs das
  Band (z. B. das Donchian-Hoch) überschreiten.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}, aber mit mehreren Ausgaben: bei einem Vektor eine Tabelle mit den Spalten
\code{lower}, \code{middle}, \code{upper}, \code{pctb}, \code{width}, bei einer Tabelle je Kursspalte die Spalten
\code{<spalte>.<ausgabe>} und Attribut \code{filled}.
}
\details{
Bollinger (2001): Mitte MA_n, Band ± k SD_n (Standardabweichung der Population wie TTR). Keltner (moderne Form):
Mitte MA_n, Band ± k ATR (ATR auf Schlusskursen wie \code{\link{indicator_atr}}, etwa halb so groß wie mit Hoch und
Tief; für eine vergleichbare Breite k etwa verdoppeln). Donchian: oben max_n x, unten min_n x, Mitte (oben + unten) /
2. Hüllkurve: Mitte (1 ± k), Kurse > 0.

\code{pctb} = (x_t − unten) / (oben − unten) (Breite 0: 0,5), \code{width} = (oben − unten) / Mitte (Mitte ≤ 0:
\code{NA}), beide mit dem Kurs der Zeile t und dem Band aus Zeile t − \code{lag}.
Keltner: an Tagen ohne Kursänderung rechnet SimLev seit 1.7.1 \code{pctb} = 0,5 + (x_t − Mitte) / (2 k ATR) mit x_t −
Mitte = −MA(x − x_t), dem Mittel der um x_t verschobenen Kurse (mathematisch gleich); so bleibt \%B in einem langen
flachen Abschnitt, in dem die ATR abklingt, ohne Rundungsrauschen (bis 1.7.0 Abweichungen bis etwa 3e-5 oder fest
0,5).
Die Mitte nutzt die Standards von
\code{\link{indicator_ma}} für die übrigen Argumente. Bei \code{"bollinger"} wächst der Aufwand mit Zeilen mal Fenster (Laufzeit bei \code{\link{indicator_ma}}).

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_bands
\tabular{lllllll}{
  \strong{type} \tab \strong{n} \tab \strong{k} \tab \strong{atr_n} \tab \strong{ma} \tab \strong{lag} \tab \strong{Quelle} \cr
  "bollinger" \tab 20 (Erfinder) \tab 2 (Erfinder) \tab – \tab "sma" (Erfinder) \tab 0 (eigene Festlegung) \tab Bollinger 2001 \cr
  "keltner" \tab 20 (TTR) \tab 2 (TTR) \tab NULL \tab "ema" (TTR) \tab 0 (eigene Festlegung) \tab Keltner 1960 (moderne Form) \cr
  "donchian" \tab 10 (TTR) \tab – \tab – \tab – \tab 0 (eigene Festlegung) \tab – \cr
  "envelope" \tab Pflicht \tab Pflicht \tab – \tab Pflicht \tab 0 (eigene Festlegung) \tab – \cr
}
Bereiche: n: ganze Zahl ≥ 2 (bollinger); ganze Zahl ≥ 1 (keltner, donchian, envelope); k: Zahl ≥ 0; atr_n: ganze Zahl ≥ 1; ma: einer von "sma", "wma", "alma", "ema", "wilder", "dema", "tema", "tillson_gd", "tillson", "hma", "zlema", "median"; lag: ganze Zahl ≥ 0.
% indikatoren.tsv: Ende indicator_bands

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_atr}}, \code{\link{indicator_ma}}, \code{\link{indicator_stop}}
}
\examples{
set.seed(1); x <- 100 * cumprod(1 + rnorm(60, 0, 0.01))
tail(indicator_bands(x, type = "bollinger"), 2)
tail(indicator_bands(x, type = "donchian", lag = 1), 2)
}
