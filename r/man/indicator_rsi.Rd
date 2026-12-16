\name{indicator_rsi}
\alias{indicator_rsi}
\encoding{UTF-8}
\title{Relative Strength Index und Verwandte (Indikatorbibliothek)}
\description{
Relative Strength Index nach Wilder, Cutler, Chande (CMO) und Ehlers (Laguerre-RSI), auf Handelstagen. Teil der
Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_rsi(x = NULL, n = NULL, method = c("wilder", "cutler", "chande", "ehlers"), gamma = NULL,
              trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled",
              "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Fenster in Änderungen (Standard 14, Wilder und Chande); nicht für \code{"ehlers"}.}
\item{method}{\code{"wilder"} (Standard), \code{"cutler"} (einfache Summen), \code{"chande"} (Chande Momentum
  Oscillator, −100 bis 100) oder \code{"ehlers"} (Laguerre-RSI).}
\item{gamma}{Nur \code{"ehlers"}: Dämpfung 0 ≤ γ < 1 (Standard 0,5, Ehlers 2004).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge (\code{NA} im Anlauf und in Lücken) bzw. Tabelle mit
\code{date}, einer Spalte je Kursspalte und Attribut \code{filled}.
}
\details{
U_t = max(Δ_t, 0), D_t = max(−Δ_t, 0) mit Δ_t = x_t − x_(t−1). \code{"wilder"}: Ū, D̄ nach Wilder geglättet (wie
\code{\link{indicator_ma}} mit \code{method = "wilder"}, Start mit dem Mittel der ersten \code{n} Änderungen), RSI =
100 Ū / (Ū + D̄), erster Wert in Zeile n + 1. \code{"cutler"}: dieselbe Formel mit den Summen der letzten \code{n}
Änderungen. \code{"chande"}: CMO = 100 (ΣU − ΣD) / (ΣU + ΣD); algebraisch gilt CMO = 2 RSI_Cutler − 100 (in
Gleitkomma bis auf Rundung). Ohne jede Änderung im Fenster: RSI 50, CMO 0 (wie TA-Lib; TTR liefert \code{NaN}).

\code{"ehlers"}: vier Laguerre-Stufen L0 … L3 mit γ (Ehlers, Time Warp, Abb. 9), CU und CD aus den Differenzen
benachbarter Stufen, RSI = 100 CU / (CU + CD). Die Stufen starten im Gleichgewicht mit dem ersten Kurs des Abschnitts
(eigene Festlegung; Ehlers startet mit 0). Bei CU + CD = 0 bleibt der Vorwert stehen (Ehlers), ohne
Vorwert \code{NA}.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_rsi
\tabular{llll}{
  \strong{method} \tab \strong{n} \tab \strong{gamma} \tab \strong{Quelle} \cr
  "wilder" \tab 14 (Erfinder) \tab – \tab Wilder 1978 \cr
  "cutler" \tab 14 (Erfinder) \tab – \tab Cutler \cr
  "chande" \tab 14 (Erfinder) \tab – \tab Chande & Kroll 1994 (CMO) \cr
  "ehlers" \tab – \tab 0.5 (Erfinder) \tab Ehlers 2004 (Laguerre-RSI) \cr
}
Bereiche: n: ganze Zahl ≥ 1; gamma: Zahl ≥ 0 und < 1.
% indikatoren.tsv: Ende indicator_rsi

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{indicator_stochastic}}, \code{\link{indicator_connors_rsi}}, \code{\link{signal_threshold}}
}
\section{Reihen ohne Schwankung (seit 1.7.0)}{
Ohne Kursänderung (Wilder) übernimmt der RSI den Vortageswert (mathematisch gleich; bis 1.6.6 Rundungsrauschen, das
die Stochastik auf dem RSI zwischen 0 und 100 springen ließ); auf einem flachen Abschnitt ist die Stochastik auf dem
RSI damit 50.
Nach Ehlers gilt ein Abstand zweier Stufen, der relativ zur Stufe höchstens 1e-13 beträgt, als 0, also der Vorwert;
ohne Vorwert (Kurs seit Beginn ohne Bewegung) NA mit Hinweis. Seit 1.7.1 schreibt SimLev die Abstände der Stufen
direkt fort, statt sie als Differenz fast gleicher Stufen zu bilden (mathematisch gleich, ohne Auslöschung bei kleinem
CU oder CD; die Werte ändern sich in den letzten Stellen).
}
\examples{
set.seed(1); x <- 100 * cumprod(1 + rnorm(60, 0, 0.01))
tail(indicator_rsi(x), 3)
tail(indicator_rsi(x, method = "chande"), 3)
tail(indicator_rsi(x, method = "ehlers"), 3)
}
