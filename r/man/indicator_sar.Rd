\name{indicator_sar}
\alias{indicator_sar}
\encoding{UTF-8}
\title{Parabolic SAR auf Schlusskursen (Indikatorbibliothek)}
\description{
Parabolic Stop and Reverse nach Wilder (1978) auf Schlusskursen, für Vektoren und Tabellen mit Datumsspalte. Teil der
Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_sar(x = NULL, af_start = NULL, af_step = NULL, af_max = NULL, trading = NULL, data = NULL,
              columns = NULL, trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}).}
\item{af_start}{Beschleunigungsfaktor zu Beginn eines Handels (\eqn{0 < } \code{af_start} \eqn{\le 1}); Standard 0.02
  (Wilder).}
\item{af_step}{Zuwachs des Faktors je neuem Extrem (\eqn{0 \le} \code{af_step} \eqn{\le 1}); Standard 0.02.}
\item{af_max}{Höchstwert des Faktors (\eqn{0 <} \code{af_max} \eqn{\le 1}, mindestens \code{af_start}); Standard
  0.2.}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Tabelle mit den Spalten \code{sar} (Stopp der Zeile) und \code{direction} (1 lang, -1 kurz nach der Zeile); bei einer
Tabelle als Eingabe mit \code{date}, Spalten \code{<spalte>.sar}, \code{<spalte>.direction} und Attribut
\code{filled}.
}
\details{
Rechnung mit Hoch = Tief = Schluss. Start nach TA-Lib/MetaStock (Wilders Start
aus dem Extrem des Vorhandels ist ohne Vorhandel nicht bestimmbar): Richtung aus der ersten Änderung (Rückgang: kurz,
sonst lang), SAR der zweiten Zeile = erster Kurs, Extrem = zweiter Kurs; die erste Zeile eines Abschnitts ist \code{NA}.
Danach \eqn{SAR_{t+1} = SAR_t + AF (EP - SAR_t)}, im Langhandel höchstens der kleinere der Kurse von \eqn{t-1} und
\eqn{t}, im Kurzhandel mindestens der größere. Erreicht der Kurs den SAR (auch bei Gleichheit, wie TTR und TA-Lib),
kehrt die Richtung: SAR = Extrem des alten Handels, Faktor zurück auf \code{af_start}. Bei gleichen ersten Kursen
kehrt der Indikator daher schon in der zweiten Zeile auf kurz (wie TA-Lib).

\strong{Flache Abschnitte.} Bleibt der Kurs gleich, liegt er nach jeder Umkehr wieder genau auf dem SAR; die Richtung
(\code{direction}) wechselt dann in jeder Zeile, der SAR bleibt beim Kurs (wie TTR). Der Supertrend in
\code{\link{indicator_stop}} hält auf solchen Abschnitten seine Richtung, weil er bei Gleichheit nur mit ATR > 0
umkehrt. Wer aus \code{direction} ein Signal bildet, weist aufgefüllte Tage am besten als Nicht-Handelstage aus
(\code{filled} bzw. \code{trading}); dort gilt der Wert des letzten Handelstags.

Der Faktor ist \code{min(af_start + k * af_step, af_max)} nach \eqn{k} neuen Extremen, korrekt gerundet (mit den
Standards erreicht er nach neun Stufen genau 0.2; aufsummiert wäre es 0.19999999999999998). Abweichungen: TA-Lib
\code{SAR} rechnet mit \code{fma} (letzte Stellen) und kennt nur einen Faktor für Start und Zuwachs; TTR \code{SAR}
startet immer lang mit \eqn{L_1 - sd(H_1, L_1)} und weicht auch nach der ersten Umkehr ab (mit H = L = C gemessen bis
rund 4 \%); ein Vergleich Zeile für Zeile ist daher nicht möglich.

Ein nicht endlicher Wert beendet den Abschnitt; danach startet der SAR neu. An Nicht-Handelstagen stehen die Werte des
letzten Handelstags (der Faktor wächst dort nicht).

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib):
% indikatoren.tsv: Beginn indicator_sar
\tabular{lllll}{
  \strong{Methode} \tab \strong{af_start} \tab \strong{af_step} \tab \strong{af_max} \tab \strong{Quelle} \cr
  "wilder" \tab 0.02 (Erfinder) \tab 0.02 (Erfinder) \tab 0.2 (Erfinder) \tab Wilder 1978 (Start nach TA-Lib/MetaStock) \cr
}
Bereiche: af_start: Zahl > 0 und ≤ 1; af_step: Zahl ≥ 0 und ≤ 1; af_max: Zahl > 0 und ≤ 1.
% indikatoren.tsv: Ende indicator_sar
}
\references{
Wilder, J. W. (1978): New Concepts in Technical Trading Systems. Trend Research.
}
\seealso{
\code{\link{indicator_ma}}, \code{\link{indicator_adx}}
}
\examples{
x <- c(10, 10.5, 11, 11.2, 10.8, 10.1, 9.8, 10.4, 11.1, 11.5)
indicator_sar(x)
}
