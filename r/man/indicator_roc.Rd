\name{indicator_roc}
\alias{indicator_roc}
\encoding{UTF-8}
\title{Änderungsrate (Momentum) (Indikatorbibliothek)}
\description{
Änderungsrate über einen Rückblick in Handelstagen oder Kalendermonaten: Rendite, Log-Rendite, Differenz oder
ihr Vorzeichen (Zeitreihen-Momentum). Mit \code{accel} (seit 1.7.1, experimentell) die Beschleunigung: die
Änderung dieser Änderungsrate über \code{accel} Einheiten. Teil der Indikatorbibliothek (Familie \code{indicator_*},
seit 1.6.6).
}
\usage{
indicator_roc(x = NULL, n = NULL, type = c("return", "log", "diff", "sign"), skip = NULL,
              unit = NULL, accel = NULL, smooth = NULL, ma = NULL, trading = NULL, data = NULL,
              columns = NULL, trading_days = c("auto", "filled", "all"))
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
\item{accel}{Experimentell (seit 1.7.1): Abstand k der beiden Werte der Änderungsrate, in der Einheit \code{unit}
  (ganze Zahl ≥ 1; \code{NULL} = aus, Ergebnis wie ohne das Argument). Ergebnis ist dann die Beschleunigung
  A(t) = M(t) − M(t − k), M die Änderungsrate ohne \code{accel}. Ohne Standard: k ist anzugeben; zwei
  aneinandergrenzende Fenster ohne Überlappung gibt \code{accel = n - skip}.}
\item{smooth}{Nur mit \code{accel}: Fenster eines gleitenden Mittels über A in Handelstagen (auch bei
  \code{unit = "months"}; ganze Zahl ≥ 1; \code{NULL} = ungeglättet).}
\item{ma}{Nur mit \code{smooth}: Art des Mittels, \code{"sma"} (Standard, eigene Festlegung), \code{"ema"} oder
  \code{"wilder"} wie bei \code{\link{indicator_macd}} (Start mit dem Mittel der ersten \code{smooth} Werte). Das Gewicht von \code{"ema"} ist 2 / (\code{smooth} + 1).}
\item{trading, data, columns, trading_days}{Eingabeform und Handelstage wie bei \code{\link{indicator_ma}}.}
}
\value{
Wie \code{\link{indicator_ma}}: Vektor gleicher Länge (\code{NA} im Anlauf und in Lücken) bzw. Tabelle mit
\code{date}, einer Spalte je Kursspalte und Attribut \code{filled}. Mit \code{accel} steht die Beschleunigung (bzw.
ihr Mittel) an der Stelle der Änderungsrate, in derselben Form; die Änderungsrate selbst gibt ein Aufruf ohne
\code{accel}.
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
\tabular{llllllll}{
  \strong{type} \tab \strong{n} \tab \strong{skip} \tab \strong{unit} \tab \strong{accel} \tab \strong{smooth} \tab \strong{ma} \tab \strong{Quelle} \cr
  "return" \tab 1 (TTR) \tab NULL \tab "rows" (eigene Festlegung) \tab NULL \tab NULL \tab "sma" (eigene Festlegung) \tab – \cr
  "log" \tab 1 (TTR) \tab NULL \tab "rows" (eigene Festlegung) \tab NULL \tab NULL \tab "sma" (eigene Festlegung) \tab – \cr
  "diff" \tab 1 (TTR) \tab NULL \tab "rows" (eigene Festlegung) \tab NULL \tab NULL \tab "sma" (eigene Festlegung) \tab – \cr
  "sign" \tab 1 (TTR) \tab NULL \tab "rows" (eigene Festlegung) \tab NULL \tab NULL \tab "sma" (eigene Festlegung) \tab Moskowitz, Ooi, Pedersen 2012 \cr
}
Bereiche: n: ganze Zahl ≥ 1; skip: ganze Zahl ≥ 0; unit: einer von "rows", "days", "months"; accel: ganze Zahl ≥ 1; smooth: ganze Zahl ≥ 1; ma: einer von "sma", "ema", "wilder".
% indikatoren.tsv: Ende indicator_roc

Fehlende Werte, Anlauf und Hinweise wie bei \code{\link{indicator_ma}}.

\strong{Beschleunigung} (\code{accel = k}, experimentell): A(t) = M(t) − M(t − k). Mit \code{unit = "rows"} und
\code{"days"} ist M(t − k) der Wert von M k Handelstage zuvor; erster Wert in Zeile n + k + 1 je Abschnitt, mit
\code{smooth = s} in Zeile n + k + s. Mit \code{"months"} sind die Kurse von M(t − k) die der letzten Handelstage am
oder vor dem Tag \code{skip} + k bzw. n + k Monate vor t, direkt von t aus gerechnet (31.03. minus 2 Monate = 31.01.,
nicht 29.02. minus 1 Monat); liegt der frühere davon vor dem Beginn der Daten oder vor einer Lücke, steht \code{NA}.
Bei \code{"log"} mit \code{skip = 0} und k = n ist A = log x_t − 2 log x_(t−n) + log x_(t−2n), bei \code{"diff"}
die zweite Differenz in Kurseinheiten, bei \code{"return"} die Differenz zweier Anteile (0,02 = 2 Prozentpunkte), bei
\code{"sign"} die Differenz zweier Vorzeichen (−2 bis 2, grob). Fehlende Werte beenden einen Abschnitt wie bei M; das
Mittel läuft je Abschnitt neu an. Tage ohne Handel tragen den Vorwert; \code{accel} und \code{smooth} zählen
dieselben Handelstage wie \code{n} (Spalte mit Rolle \code{"stufe"}: Kalendertage).

Eine Reihe ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode: konstanter Kurs, Geldmarkt
mit festem Zins, feste Wachstumsrate; dieselbe Prüfung wie überall in SimLev, über die Handelstage der ganzen Spalte)
hat bei \code{"return"}, \code{"log"} und \code{"sign"} die Beschleunigung genau 0 (an allen Zeilen mit Wert, statt
Rundungsrauschen mit zufälligem Vorzeichen), mit dem gemeinsamen Hinweis; \code{"diff"} rechnet weiter (bei fester
Wachstumsrate ist die zweite Differenz in Kurseinheiten nicht 0). Ein flaches Stück innerhalb einer sonst bewegten
Reihe erkennt die Prüfung nicht; dort bleibt Rundungsrauschen um 0.

\strong{Rauschen:} Bei unabhängigen Renditen mit Streuung σ je Periode (\code{"log"}, \code{skip = 0}) streut M mit
σ √n, A mit σ √(2 min(n, k)), bei k = n also √2-mal so stark wie M, mit Erwartungswert 0, solange die Drift gleich
bleibt. Ohne echte Beschleunigung ist A daher an etwa der Hälfte der Tage positiv (\eqn{A > 0} allein ist kein
Befund), A wechselt das Vorzeichen häufiger als M (mehr Umschichtungen), und kleine k bei Tagesdaten sind fast nur
Rauschen. Ein Mittel dämpft das Rauschen und verzögert (einfaches Mittel über s Tage im Mittel um (s − 1)/2 Tage).

\strong{Quelle} (Definition und Anstoß): Ardila-Alvarez, Forró und Sornette (2015), Gl. 1 (S. 3):
Γ_t(f) = r_t(f) − r_(t−f)(f) mit der einfachen Rendite r über f Monate, also \code{n = f, accel = f,
unit = "months", type = "return"}. Der Faktor dort nutzt die Beschleunigung von vor 6 Monaten (Gl. 3, S. 4):
\code{n = 12, skip = 6, accel = 6}. Die Quelle untersucht Aktien im Querschnitt (Gewichte relativ zum Markt, vor
Kosten) und misst die Beschleunigung nie frisch; Tageswerte, die Glättung und Regeln je einzelner Reihe wie
„Momentum > 0 und Beschleunigung > 0“ sind eigene Erweiterungen, die die Quelle nicht prüft.

Regeln: genau „M > 0 und A > 0“ als Regeltext in \code{\link{tactical_rules}} (Spalten an die Tabelle anhängen;
gehandelt wird mit \code{\link{tactical_simulation}} am Folgetag); mit Schwellen um 0 über
\code{\link{signal_threshold}} mit \code{lag = 1} und \code{\link{signal_combine}} (Beispiel).
}
\section{Experimentell}{
\code{accel} (mit \code{smooth} und \code{ma}) ist experimentell: In einer Studie nur mit simulierten Kursreihen
(echte Märkte sind nicht geprüft) erkannte die Beschleunigung eingebaute Phasen seltener als vorab gefordert und nicht
besser als das Momentum allein. Die Hilfe verspricht daher keinen Vorteil gegenüber dem Momentum, keinen Nutzen einer
Umkehr nach Überhitzung und keinen Ertragsvorteil einer Regel mit der Beschleunigung. Der erste Aufruf mit
\code{accel} in einer Sitzung gibt einen Hinweis; die Umgebungsvariable \code{SIMLEV_EXPERIMENTAL=0} schaltet ihn ab.
}
\seealso{
\code{\link{momentum_score}}, \code{\link{signal_momentum}}, \code{\link{signal_threshold}},
\code{\link{signal_combine}}, \code{\link{tactical_rules}}
}
\examples{
x <- c(100, 101, 99, 102, 104, 103, 105)
indicator_roc(x, n = 2)
indicator_roc(x, n = 3, skip = 1, type = "sign")
# Beschleunigung (experimentell): A(t) = M(t) - M(t - accel), geglättet über 21 Handelstage
set.seed(1)
p <- 100 * cumprod(1 + rnorm(600, 3e-4, 0.01))
tail(indicator_roc(p, n = 126, type = "log", accel = 126, smooth = 21))
# Momentum und Beschleunigung mit Schwellen um 0, gehandelt am Folgetag (lag = 1)
table(signal_state(signal_combine(
  signal_threshold(indicator_roc(p, n = 126, type = "log"), buy = 0.02, sell = -0.02, lag = 1),
  signal_threshold(indicator_roc(p, n = 126, type = "log", accel = 126, smooth = 21), buy = 0.02, sell = -0.02,
                   lag = 1),
  op = "and")))
# Fassung der Quelle in Monaten mit einfacher Rendite: Gl. 1 (6 gegen die 6 Monate davor) und Gl. 3 (dasselbe vor
# 6 Monaten)
d <- data.frame(date = as.Date("2020-01-01") + 0:899, aktien = 100 * cumprod(1 + rnorm(900, 3e-4, 0.01)))
tail(indicator_roc(d, columns = "aktien", n = 6, unit = "months", accel = 6))
tail(indicator_roc(d, columns = "aktien", n = 12, skip = 6, unit = "months", accel = 6))
}
