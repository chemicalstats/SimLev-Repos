\name{indicator_drawdown}
\alias{indicator_drawdown}
\encoding{UTF-8}
\title{Drawdown-Kennzahlen (Indikatorbibliothek)}
\description{
Abstand zum Hoch, Zeit seit dem Hoch, rollierender größter Drawdown, Ulcer Index und Williams' VIX Fix auf
Schlusskursen, für Vektoren und Tabellen mit Datumsspalte. Teil der Indikatorbibliothek (Familie \code{indicator_*},
seit 1.6.6).
}
\usage{
indicator_drawdown(x = NULL, window = NULL, output = c("depth", "duration", "max", "ulcer", "vix_fix"),
                   n = NULL, trading = NULL, data = NULL, columns = NULL,
                   trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor oder eine Tabelle (dann wie \code{data}); Kurse \eqn{\ge 0}.}
\item{window}{Herkunft des Hochs: \code{NULL} oder ein Fenster in Handelstagen (ganze Zahl \eqn{\ge 1}, Hoch der
  letzten \code{window} Tage je Punkt). Ohne Angabe bei \code{"depth"} und \code{"duration"} das laufende Hoch, bei
  \code{"max"} und \code{"ulcer"} das Hoch ab Beginn des Kennzahlfensters, bei \code{"vix_fix"} 22 (Williams).}
\item{output}{\code{"depth"} (Standard), \code{"duration"}, \code{"max"}, \code{"ulcer"} oder \code{"vix_fix"}.}
\item{n}{Kennzahlfenster in Handelstagen für \code{"max"} (Standard 756, rund drei Jahre) und
  \code{"ulcer"} (Pflicht).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor bzw. Tabelle mit \code{date}, einer Spalte je Kursspalte und Attribut
\code{filled}.
}
\details{
Mit dem Hoch \eqn{M} (siehe \code{window}):
\itemize{
\item \code{"depth"}: \eqn{C / M - 1}, negativ als Anteil, am Hoch 0.
\item \code{"duration"}: Handelstage seit dem letzten Hoch; ein Kurs gleich dem Hoch gilt als neues Hoch, im Fenster
  zählt die jüngste Zeile des Höchstwerts.
\item \code{"max"}: größter Drawdown der letzten \code{n} Handelstage, negativ wie \code{"depth"}. Ohne
  \code{window} \eqn{\min_j (C_j / \max(C_{t-n+1}, \dots, C_j) - 1)}, das Hoch also nur aus dem Fenster (Formelblatt
  §1.23); mit \code{window} der kleinste \code{"depth"}-Wert der letzten \code{n} Tage.
\item \code{"ulcer"}: \eqn{\sqrt{mean(R_j^2)}} über die letzten \code{n} Tage (Martin und McCann 1989), als Anteil wie
  \code{result_analysis()} (Martin rechnet in Prozent). Ohne \code{window} \eqn{R_j = C_j / M_j - 1} mit dem Hoch ab
  Fensterbeginn (Martins Original), mit \code{window = n} das Hoch der letzten \code{n} Tage je Punkt (StockCharts).
\item \code{"vix_fix"}: \eqn{100 (1 - C / \max_{22} C)}, positiv in Prozent (Williams 2007; auf Schlusskursen mit
  dem Schluss statt des Tiefs). Gleich \eqn{-100} mal \code{"depth"} mit demselben \code{window}, Bit für Bit
  (am Hoch +0).
}
Ohne \code{window} sind \code{"depth"} und \code{"duration"} laufende Größen: ein fehlender Wert macht nur seine Zeile
\code{NA}, das Hoch läuft weiter, und die Zeit seit dem Hoch zählt den Tag mit. In allen übrigen
Fällen beendet ein nicht endlicher Wert den Abschnitt, die Fenster laufen neu an. \code{NA} vorn: \code{window} - 1
(Hoch aus dem Fenster), bei \code{"max"} und \code{"ulcer"} zusätzlich \code{n} - 1. Kurs 0 ist als Totalverlust
erlaubt (\code{depth} = -1); ein Hoch 0 (bisher nur Kurse 0) ergibt \code{NA}; Kurse < 0 sind ein Fehler.

\code{signal_drawdown()} bleibt unverändert: es nimmt am Anfang Teilfenster und behandelt \code{NA} im Fenster anders;
gleich ist nur die Formel \eqn{1 - C/M}.

\strong{Standards} (Wert des Erfinders, sonst TTR, sonst TA-Lib):
% indikatoren.tsv: Beginn indicator_drawdown
\tabular{llll}{
  \strong{output} \tab \strong{window} \tab \strong{n} \tab \strong{Quelle} \cr
  "depth" \tab NULL \tab – \tab Katalog §5.F \cr
  "duration" \tab NULL \tab – \tab Katalog §5.F \cr
  "max" \tab NULL \tab 756 (eigene Festlegung) \tab Formelblatt §1.23 \cr
  "ulcer" \tab NULL \tab Pflicht \tab Martin & McCann 1989 \cr
  "vix_fix" \tab 22 (Erfinder) \tab – \tab Larry Williams 2007 \cr
}
Bereiche: window: ganze Zahl ≥ 1; n: ganze Zahl ≥ 1.
% indikatoren.tsv: Ende indicator_drawdown

Hinweise wie bei \code{\link{indicator_ma}}. Bei \code{"max"} und \code{"ulcer"} wächst der Aufwand mit Zeilen mal Fenster (Laufzeit bei \code{\link{indicator_ma}}).
}
\references{
Martin, P. G., McCann, B. (1989): The Investor's Guide to Fidelity Funds. Wiley.
Williams, L. (2007): The VIX Fix. Active Trader, Dezember 2007 (nicht eingesehen).
}
\seealso{
\code{\link{signal_drawdown}}, \code{\link{result_analysis}}, \code{\link{indicator_sharpe}}
}
\examples{
x <- c(100, 104, 101, 98, 102, 106, 103, 99, 97, 105)
indicator_drawdown(x)
indicator_drawdown(x, output = "duration")
indicator_drawdown(x, output = "max", n = 5)
indicator_drawdown(x, output = "ulcer", n = 5)
indicator_drawdown(x, output = "vix_fix", window = 4)
}
