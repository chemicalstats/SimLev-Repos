\name{indicator_roc}
\alias{indicator_roc}
\encoding{UTF-8}
\title{Änderungsrate (Momentum) (Indikatorbibliothek)}
\description{
Änderungsrate über einen Rückblick in Handelstagen oder Kalendermonaten: Rendite, Log-Rendite, Differenz oder
ihr Vorzeichen (Zeitreihen-Momentum). Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_roc(x = NULL, n = NULL, type = c("return", "log", "diff", "sign"), skip = NULL,
              unit = NULL, trading = NULL, data = NULL, columns = NULL, trading_days = c("auto",
              "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Rückblick (Standard 1, TTR), in der Einheit \code{unit}.}
\item{type}{\code{"return"} (Standard; (a − b) / b als Anteil), \code{"log"} (log(a / b)), \code{"diff"} (a − b) oder
  \code{"sign"} (Vorzeichen der Rendite: 1, 0, −1; Moskowitz, Ooi und Pedersen 2012).}
\item{skip}{Ausgelassene jüngste Zeit (0 ≤ \code{skip} < \code{n}; \code{NULL} = 0): a ist der Kurs \code{skip}
  Einheiten zurück (z. B. 12-1-Momentum nach Jegadeesh und Titman: \code{n = 12, skip = 1, unit = "months"}).}
\item{unit}{\code{"rows"} (Standard; Handelstage), \code{"days"} (ebenfalls Handelstage, wie
  \code{\link{momentum_score}}) oder \code{"months"} (Kalendermonate; nur mit Tabelle, Datum).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge (\code{NA} im Anlauf und in Lücken) bzw. Tabelle mit
\code{date}, einer Spalte je Kursspalte und Attribut \code{filled}.
}
\details{
Mit \code{unit = "rows"} und \code{"days"} ist b = x_(t−n) und a = x_(t−skip), gezählt in Handelstagen (Tabelle:
Attribut \code{filled}, sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag; Vektor: alle Zeilen bzw. Maske \code{trading}); beide
Einheiten rechnen gleich. Mit \code{"months"} ist b der Kurs des letzten Handelstags mit Datum am
oder vor dem Tag n Monate zuvor (wie \code{\link{momentum_score}}: gleicher Tag, auf das Monatsende begrenzt, 31.03.
minus 1 Monat = 29.02.), ebenso a mit \code{skip}. Liegt dieser Tag vor dem Beginn der Daten oder vor einer Lücke aus
fehlenden Werten, steht \code{NA}.
\code{indicator_roc(data = d, columns = "a", n = 1, unit = "months")} ist auf Handelstagsdaten gleich
\code{momentum_score(d, "a", lookbacks = 1)} bis auf die letzte Stelle (Rundung: \code{indicator_roc} rechnet
(a − b) / b, \code{momentum_score} a / b − 1).

\code{"return"}, \code{"log"} und \code{"sign"} brauchen Kurse > 0; \code{"diff"} gilt für jede Reihe. Abweichung zu
TTR: \code{TTR::ROC} rechnet standardmäßig stetig (\code{type = "continuous"}, hier \code{"log"}).

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei Pflicht):
% indikatoren.tsv: Beginn indicator_roc
\tabular{lllll}{
  \strong{type} \tab \strong{n} \tab \strong{skip} \tab \strong{unit} \tab \strong{Quelle} \cr
  "return" \tab 1 (TTR) \tab NULL \tab "rows" (eigene Festlegung) \tab – \cr
  "log" \tab 1 (TTR) \tab NULL \tab "rows" (eigene Festlegung) \tab – \cr
  "diff" \tab 1 (TTR) \tab NULL \tab "rows" (eigene Festlegung) \tab – \cr
  "sign" \tab 1 (TTR) \tab NULL \tab "rows" (eigene Festlegung) \tab Moskowitz, Ooi, Pedersen 2012 \cr
}
Bereiche: n: ganze Zahl ≥ 1; skip: ganze Zahl ≥ 0; unit: einer von "rows", "days", "months".
% indikatoren.tsv: Ende indicator_roc

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.
}
\seealso{
\code{\link{momentum_score}}, \code{\link{signal_momentum}}, \code{\link{signal_threshold}}
}
\examples{
x <- c(100, 101, 99, 102, 104, 103, 105)
indicator_roc(x, n = 2)
indicator_roc(x, n = 3, skip = 1, type = "sign")
}
