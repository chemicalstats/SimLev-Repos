\name{indicator_stop}
\alias{indicator_stop}
\encoding{UTF-8}
\title{Stopps: Chandelier Exit und Supertrend (Indikatorbibliothek)}
\description{
Nachlaufende Stopps auf Schlusskursen: Chandelier Exit (LeBeau) und Supertrend (Seban). Teil der Indikatorbibliothek
(Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_stop(x = NULL, n = NULL, type = NULL, k = NULL, trading = NULL, data = NULL,
               columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Fenster der ATR (und des Hochs beim Chandelier); Standard 22 (Chandelier) bzw. 10 (Supertrend).
  }
\item{type}{Pflicht: \code{"chandelier"} oder \code{"supertrend"}.}
\item{k}{Vielfaches der ATR, k > 0 (Standard 3).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Chandelier wie \code{\link{indicator_ma}} (Vektor bzw. eine Spalte je Kursspalte); Supertrend wie
\code{\link{indicator_ma}}, aber mit mehreren Ausgaben: bei einem Vektor eine Tabelle mit den Spalten \code{stop},
\code{direction}, bei einer Tabelle je Kursspalte die Spalten \code{<spalte>.<ausgabe>} und Attribut \code{filled}.
}
\details{
ATR auf Schlusskursen wie \code{\link{indicator_atr}} (etwa halb so groß wie mit Hoch und Tief; k bleibt beim
Erfinderwert 3, für eine vergleichbare Weite etwa verdoppeln). Chandelier: Stopp der langen Seite max_n x − k ATR_n
in jeder Zeile (rollierend; LeBeau verankert das Hoch beim Einstieg).

Supertrend: BU = x + k ATR, BL = x − k ATR; oberes Band U_t = BU_t, wenn BU_t < U_(t−1) oder x_(t−1) > U_(t−1), sonst
U_(t−1); unteres Band L_t = BL_t, wenn BL_t > L_(t−1) oder x_(t−1) < L_(t−1), sonst L_(t−1). Aufwärts
(\code{direction} 1) ist der Stopp L_t, Umkehr bei x_t < L_t; abwärts (−1) U_t, Umkehr bei x_t > U_t. Bei
Gleichheit von Kurs und Stopp kehrt der Supertrend nur um, wenn ATR_t > 0 ist (ändert 212 für den
Supertrend). Start in Zeile n + 1 mit ungeklemmten Bändern, Richtung aus der ersten Kursänderung ungleich 0 im
Abschnitt (ohne Änderung aufwärts). Auf einem konstanten Abschnitt (ATR 0) liegt der Stopp auf dem Kurs, und die
Richtung bleibt (wie TA-Lib).

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_stop
\tabular{llll}{
  \strong{type} \tab \strong{n} \tab \strong{k} \tab \strong{Quelle} \cr
  "chandelier" \tab 22 (eigene Festlegung) \tab 3 (eigene Festlegung) \tab LeBeau (Formelblatt §1.18) \cr
  "supertrend" \tab 10 (eigene Festlegung) \tab 3 (eigene Festlegung) \tab Seban (Formelblatt §1.11) \cr
}
Bereiche: n: ganze Zahl ≥ 1; k: Zahl > 0.
% indikatoren.tsv: Ende indicator_stop

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_atr}}, \code{\link{indicator_bands}}
}
\examples{
set.seed(1); x <- 100 * cumprod(1 + rnorm(60, 0, 0.01))
tail(indicator_stop(x, type = "chandelier"), 3)
tail(indicator_stop(x, type = "supertrend"), 3)
}
