\name{indicator_ma}
\alias{indicator_ma}
\encoding{UTF-8}
\title{Gleitende Mittel (Indikatorbibliothek)}
\description{
Gleitende Mittel einer Reihe auf Handelstagen (einfach, gewichtet, ALMA, exponentiell, Wilder, DEMA, TEMA,
Tillson, Hull, ZLEMA, Median), für Vektoren und Tabellen mit Datumsspalte. Teil der Indikatorbibliothek (Familie \code{indicator_*}, seit 1.6.6).
}
\usage{
indicator_ma(x = NULL, n = NULL,
             method = c("sma", "wma", "alma", "ema", "wilder", "dema", "tema", "tillson_gd",
                        "tillson", "hma", "zlema", "median"),
             lambda = NULL, start = NULL, v = NULL, offset = NULL, sigma = NULL,
             zlema_form = NULL, trading = NULL, data = NULL, columns = NULL,
             trading_days = c("auto", "filled", "all"))
}
\arguments{
\item{x}{Numerischer Vektor (z. B. Schlusskurse \code{d$spx}) oder eine Tabelle (dann wie \code{data}).}
\item{n}{Fenster in Handelstagen (ganze Zahl \eqn{\ge 1}); Standard je Methode siehe Tabelle unten.
  Bei \code{"ema"} bestimmt \code{n} das Gewicht \eqn{a = 2/(n+1)}; mit \code{lambda} nur noch den Start
  (Mittel der ersten \code{n} Werte).}
\item{method}{\code{"sma"} (einfaches Mittel, Standard), \code{"wma"} (linear gewichtet), \code{"alma"} (Arnaud
  Legoux), \code{"ema"} (exponentiell), \code{"wilder"} (Glättung nach Wilder, Gewicht \eqn{1/n}), \code{"dema"},
  \code{"tema"} (Mulloy), \code{"tillson_gd"} (Tillsons Generalized DEMA), \code{"tillson"} (Tillsons T3),
  \code{"hma"} (Hull), \code{"zlema"} (Zero-Lag-EMA) oder \code{"median"} (gleitender Median, wie
  \code{\link{indicator_quantile}} mit \code{stat = "median"}).}
\item{lambda}{Nur \code{"ema"}: Gewicht des Vorwerts \eqn{0 < \lambda < 1} (RiskMetrics:
  \eqn{y_t = (1-\lambda) x_t + \lambda y_{t-1}}); \code{NULL} (Standard): Gewicht aus \code{n}.}
\item{start}{Methoden mit EMA (\code{"ema"}, \code{"wilder"}, \code{"dema"}, \code{"tema"},
  \code{"tillson_gd"}, \code{"tillson"}, \code{"zlema"}): \code{"sma"} (Standard; jede EMA startet mit dem Mittel
  der ersten \code{n} gültigen Werte ihrer Eingabe, davor \code{NA}) oder \code{"first"} (mit ihrem ersten Wert).
  Mit \code{lambda} und \code{start = "first"} entfällt \code{n} (auch sein Standard). \code{zlema_form =
  "fractional_lag"} startet nur mit \code{"sma"}.}
\item{v}{Nur \code{"tillson_gd"} (Standard 1, TTR; dann gleich \code{"dema"}) und \code{"tillson"} (Standard 0,7,
  Tillson): Volumenfaktor, jede endliche Zahl (üblich 0 bis 1).}
\item{offset, sigma}{Nur \code{"alma"}: Lage des Gewichtsgipfels \eqn{0 \le} \code{offset} \eqn{\le 1}
  (Standard 0,85) und Schärfe \code{sigma} \eqn{> 0} (Standard 6), beide nach Legoux und Kouzis-Loukas.}
\item{zlema_form}{Nur \code{"zlema"}: \code{"integer_lag"} (Standard) oder
  \code{"fractional_lag"} (Form von TTR), siehe Details.}
\item{trading}{Nur Vektor: logischer Vektor gleicher Länge (ohne \code{NA}), \code{TRUE} = Handelstag; z. B.
  aus \code{\link{series_trading_days}}. \code{NULL} (Standard): alle Zeilen sind Handelstage.}
\item{data}{Tabelle (\code{data.frame}) mit Datumsspalte \code{date} und Kursspalten; statt \code{x}.}
\item{columns}{Nur mit Tabelle (Pflicht): Namen der Kursspalten.}
\item{trading_days}{Nur mit Tabelle: \code{"auto"} (Standard), \code{"filled"} oder \code{"all"} (siehe
  Abschnitt Handelstage).}
}
\value{
Bei einem Vektor ein numerischer Vektor gleicher Länge (\code{NA} im Anlauf und in Lücken). Bei einer Tabelle
eine Tabelle mit \code{date} und je Kursspalte einer Spalte gleichen Namens; ihr Attribut \code{filled}
markiert die Zeilen, die keine Handelstage sind (dort steht der Vorwert), so dass ein weiterer Indikator auf der
Ausgabe dieselben Handelstage nutzt.
}
\details{
\strong{Formeln.} \code{"sma"}: \eqn{S_t = \frac{1}{n}\sum_{i=t-n+1}^{t} x_i} (kompensierte Summe, wie
\code{\link{signal_sma}}). \code{"ema"}: \eqn{y_t = (a x_t) + (b y_{t-1})} mit \eqn{a = 2/(n+1)},
\eqn{b = 1 - a}, oder \eqn{b = \lambda}, \eqn{a = 1 - \lambda}; Rechenfolge wie \code{\link{signal_ema}}.
\code{"wilder"}: dieselbe Rekursion mit \eqn{b = 1 - 1/n}, \eqn{a = 1 - b} (Wilder 1978); damit ist
\code{indicator_ma(x, n, "wilder")} Bit für Bit gleich \code{indicator_ma(x, method = "ema", lambda = 1 - 1/n,
n = n)}. TTR rechnet mit \eqn{a = 1/n} (Abweichung höchstens in der letzten Stelle).

\code{"wma"}: \eqn{\sum_{j=1}^{n} j\,x_{t-n+j} / (n(n+1)/2)}. \code{"alma"}: \eqn{m = \lfloor
\mathrm{offset}\,(n-1)\rfloor}, \eqn{s = n/\sigma}, \eqn{g_j = \exp(-(j-m)^2/(2s^2))},
\eqn{\sum_j g_j x_{t-n+1+j} / \sum_j g_j} (Legoux und Kouzis-Loukas 2009). Mit \eqn{E_1 = \mathrm{EMA}_n(x)},
\eqn{E_k = \mathrm{EMA}_n(E_{k-1})} (\eqn{a = 2/(n+1)}): \code{"dema"} \eqn{2E_1 - E_2}, \code{"tema"}
\eqn{3E_1 - 3E_2 + E_3} (Mulloy 1994), \code{"tillson_gd"} \eqn{(1+v)E_1 - vE_2} (\code{"dema"} ist Bit für Bit
\code{"tillson_gd"} mit \eqn{v = 1}), \code{"tillson"} (T3) in Tillsons Koeffizientenform mit sechs EMAs
\eqn{c_1E_6 + c_2E_5 + c_3E_4 + c_4E_3}, \eqn{c_1 = -v^3}, \eqn{c_2 = 3v^2 + 3v^3}, \eqn{c_3 = -6v^2 - 3v - 3v^3},
\eqn{c_4 = 1 + 3v + v^3 + 3v^2} (Tillson 1998; TTR \code{T3} rechnet dreimal GD und weicht im Anlauf ab, TA-Lib
\code{T3} rechnet dieselbe Form). Anlauf mit \code{start = "sma"}: \eqn{2n-2}, \eqn{3n-3} bzw. \eqn{6n-6} Werte
\code{NA}; bei \eqn{n = 1} liefern \code{"tillson_gd"} und \code{"tillson"} \code{x} unverändert.
\code{"hma"}: \eqn{\mathrm{WMA}(2\,\mathrm{WMA}(x, \lfloor n/2\rfloor) - \mathrm{WMA}(x, n), \lfloor\sqrt
n\rfloor)} (Hull 2005; \eqn{n \ge 2}). \code{"zlema"} mit \code{"integer_lag"}: \eqn{L = \lfloor (n-1)/2\rfloor},
\eqn{\mathrm{EMA}_n(2x_t - x_{t-L})}, Start über die ersten \code{n} Werte von \eqn{2x_t - x_{t-L}} (Form von TA-Lib,
Tulip, pandas-ta); mit \code{"fractional_lag"}: Verzögerung \eqn{\ell = (n+1)/2} genau, \eqn{x_{t-\ell}} linear
zwischen den Nachbarzeilen, Start mit dem Mittel der ersten \code{n} Kurse (Form von TTR \code{ZLEMA}, das
\eqn{\ell} als \eqn{1/a} in Gleitkomma rechnet). Für keine der beiden Formen ist eine Erstquelle belegt
(Ehlers und Way 2010 beschreiben ein anderes Filter). \code{"median"}: Median der letzten
\code{n} Werte wie R \code{median()}.
\strong{Standards je Methode} (Wert des Erfinders, sonst TTR, sonst TA-Lib; ohne alle drei
Pflicht):
% indikatoren.tsv: Beginn indicator_ma
\tabular{lllllllll}{
  \strong{method} \tab \strong{n} \tab \strong{lambda} \tab \strong{start} \tab \strong{v} \tab \strong{offset} \tab \strong{sigma} \tab \strong{zlema_form} \tab \strong{Quelle} \cr
  "sma" \tab 10 (TTR) \tab – \tab – \tab – \tab – \tab – \tab – \tab Bestand roll_mean_core \cr
  "wma" \tab 10 (TTR) \tab – \tab – \tab – \tab – \tab – \tab – \tab – \cr
  "alma" \tab 9 (Erfinder) \tab – \tab – \tab – \tab 0.85 (Erfinder) \tab 6 (Erfinder) \tab – \tab Legoux & Kouzis-Loukas 2009 \cr
  "ema" \tab 10 (TTR) \tab NULL \tab "sma" (eigene Festlegung) \tab – \tab – \tab – \tab – \tab Rechenfolge wie signal_ema \cr
  "wilder" \tab 10 (TTR) \tab – \tab "sma" (eigene Festlegung) \tab – \tab – \tab – \tab – \tab Wilder 1978; = ema mit lambda = 1 − 1/n \cr
  "dema" \tab 10 (TTR) \tab – \tab "sma" (eigene Festlegung) \tab – \tab – \tab – \tab – \tab Mulloy 1994 \cr
  "tema" \tab 30 (TA-Lib) \tab – \tab "sma" (eigene Festlegung) \tab – \tab – \tab – \tab – \tab Mulloy 1994 \cr
  "tillson_gd" \tab 10 (TTR) \tab – \tab "sma" (eigene Festlegung) \tab 1 (TTR) \tab – \tab – \tab – \tab Tillson 1998 \cr
  "tillson" \tab 5 (Erfinder) \tab – \tab "sma" (eigene Festlegung) \tab 0.7 (Erfinder) \tab – \tab – \tab – \tab Tillson 1998 (Koeffizientenform) \cr
  "hma" \tab 20 (TTR) \tab – \tab – \tab – \tab – \tab – \tab – \tab Hull 2005 \cr
  "zlema" \tab 10 (eigene Festlegung) \tab – \tab "sma" (eigene Festlegung) \tab – \tab – \tab – \tab "integer_lag" (eigene Festlegung) \tab – \cr
  "median" \tab 10 (TTR) \tab – \tab – \tab – \tab – \tab – \tab – \tab Kernweg von indicator_quantile \cr
}
Bereiche: n: ganze Zahl ≥ 1 (sma, wma, alma, ema, wilder, dema, tema, tillson_gd, tillson, zlema, median); ganze Zahl ≥ 2 (hma); lambda: Zahl > 0 und < 1; start: einer von "sma", "first"; v: Zahl; offset: Zahl ≥ 0 und ≤ 1; sigma: Zahl > 0; zlema_form: einer von "integer_lag", "fractional_lag".
% indikatoren.tsv: Ende indicator_ma

\strong{Handelstage.} Gerechnet wird nur auf Handelstagen; Fenster zählen Handelstage; an den übrigen Zeilen
steht der Vorwert (vor dem ersten Handelstag \code{NA}). Bei einem Vektor zählen alle Zeilen, außer
\code{trading} sagt anderes; sieht der Vektor nach Kalendertagsdaten aus (Wochenendmuster: mindestens 4 Wochen, in
mindestens 80 \% davon zwei unveränderte Kurse im Wochenrhythmus), kommt ein Hinweis.
Für abgeleitete Reihen (Indikator eines Indikators) dieselbe Maske übergeben. Bei einer Tabelle mit
\code{trading_days = "auto"}: (1) Attribut \code{filled} der Tabelle (aus \code{\link{series_align}}), sonst
(2) bei Kalendertagsdaten (mindestens eine Zeile auf einem Sonntag) Wochenendtage mit unverändertem Kurs und
(3) Werktage mit unverändertem Kurs (vermutlich Feiertage); je Stufe ein Hinweis mit der Zahl der Zeilen, bei mehr als
5 \% der Werktage ein eigener Hinweis auf eine ruhige Reihe (Zins, Geldmarkt, gerundeter Kurs; seit 1.7.0 mit Verweis
auf \code{\link{series_roles}}, nur für eine Spalte ohne Rolle). Daten
ohne Sonntagszeilen gelten ganz als Handelstage, auch mit Samstagen (Handelstagskalender mit Samstagshandel, etwa
historische Börsen). \code{"filled"} verlangt das Attribut, \code{"all"} nimmt alle
Zeilen. Seit 1.7.0 ist bei einer Tabelle in allen drei Fällen eine Zeile ohne Kurs (\code{NA}, \code{NaN}) kein
Handelstag (etwa der eigene Feiertag einer Börse in einer Tabelle über mehrere Börsenkalender); dort steht der
Vorwert, mit Hinweis auf Spalte und Zahl dieser Zeilen nach dem ersten Kurs.
Seit 1.7.0 zählt eine Spalte mit der Rolle \code{"stufe"} (\code{\link{series_roles}}, z. B. ein Zins) unabhängig
von \code{trading_days} alle Kalendertage: der Wert gilt bis zum nächsten (auch zwischen den Zeilen einer
Handelstagstabelle und in Zeilen ohne Wert), Fenster zählen Kalendertage (gerechnet auf allen Kalendertagen von der
ersten bis zur letzten Zeile, Ergebnis an den Zeilen; ebenso, wenn eine zweite Reihe \code{y} dieselbe Rolle hat),
ohne Hinweise zu Handelstagen. Zusammen mit einer Kursspalte ohne diese Rolle (\code{y}) zählen deren Handelstage.

\strong{Fehlende Werte.} Bei einem Vektor beendet jeder nicht endliche Wert (\code{NA}, \code{NaN}, \code{Inf})
einen Abschnitt, bei einer Tabelle \code{Inf} und \code{-Inf} (Zeilen ohne Kurs sind dort keine Handelstage, siehe
oben); dort steht \code{NA}, danach läuft die Rechnung neu an (Start wieder nach \code{start}). Kein Abschnitt lang
genug: nur \code{NA} mit Hinweis. \code{n} größer als die Reihe ist kein Fehler.

\strong{Laufzeit.} Die meisten Kerne rechnen je Zeile in fester Zeit (gleitende Summe und Mittel, EMA-Arten,
Minimum und Maximum über eine monotone Schlange, Quantile in O(log n)). Einige Kennzahlen rechnen jedes Fenster neu,
ihr Aufwand wächst mit Zeilen mal Fenster: \code{indicator_ma} mit \code{"wma"}, \code{"hma"} und \code{"alma"},
\code{\link{indicator_rolling}} mit \code{"var"}, \code{"sd"} und \code{"zscore"}, \code{\link{indicator_sharpe}},
\code{\link{indicator_variance_ratio}}, \code{\link{indicator_drawdown}} mit \code{"max"} und \code{"ulcer"},
\code{\link{indicator_regression}}, \code{\link{indicator_correlation}}, \code{\link{indicator_volatility}} mit
\code{"close"}, \code{\link{indicator_bands}} mit \code{"bollinger"}, \code{\link{indicator_cci}} und
\code{\link{indicator_cog}}. Das ist gewollt:
So summieren sich keine Rundungsfehler über die Reihe auf, und ein konstantes Fenster ergibt z. B. genau die
Streuung 0 (zwei Durchgänge je Fenster). Zehn Jahre Tagesdaten (2 520 Zeilen) mit \code{n = 252} kosten 1 bis 5 ms
je Reihe; bei 100 000 Zeilen und \code{n = 2500} sind es bis rund 2 s (z. B. \code{indicator_sharpe} 1,9 s,
\code{indicator_rolling(stat = "sd")} 0,4 s; gemessen auf einem Rechner mit zwei Kernen).

\strong{Verhältnis zu \code{signal_*}.} \code{\link{signal_sma}} und \code{\link{signal_ema}} rechnen ihre
Mittel mit demselben Kern auf denselben Handelstagen: mit einer Tabelle (\code{data}, \code{column}) wie hier, mit
einem Vektor auf allen Zeilen bzw. den Handelstagen aus \code{trading}. \code{signal_sma(data = d, column = "x",
n = 200)} vergleicht den Kurs also mit \code{indicator_ma(d, n = 200, columns = "x")}.
}
\references{
Wilder, J. W. (1978). \emph{New Concepts in Technical Trading Systems}. Trend Research.

J.P. Morgan/Reuters (1996). \emph{RiskMetrics -- Technical Document}, 4. Aufl., Tab. 5.1, Gl. 5.3.

Mulloy, P. G. (1994). Smoothing Data with Faster Moving Averages. \emph{Technical Analysis of Stocks &
Commodities} 12(1).

Tillson, T. (1998). Smoothing Techniques for More Accurate Signals. \emph{Technical Analysis of Stocks &
Commodities} 16(1).

Legoux, A. und Kouzis-Loukas, D. (2009). Arnaud Legoux Moving Average (ALMA).

Hull, A. (2005). Hull Moving Average (HMA).
}
\seealso{
\code{\link{indicator_rolling}}, \code{\link{indicator_quantile}}, \code{\link{series_trading_days}},
\code{\link{signal_sma}}
}
\examples{
x <- 100 * cumprod(1 + c(0, 0.01, -0.02, 0.015, 0.005, -0.01, 0.02, 0.01))
indicator_ma(x, n = 3)
indicator_ma(x, n = 3, method = "wilder")
identical(indicator_ma(x, n = 3, method = "wilder"),
          indicator_ma(x, n = 3, method = "ema", lambda = 1 - 1/3))
identical(indicator_ma(x, n = 2, method = "dema"),
          indicator_ma(x, n = 2, method = "tillson_gd", v = 1))
indicator_ma(x, n = 4, method = "hma")
d <- data.frame(date = as.Date("2024-01-01") + 0:7, spx = x)
indicator_ma(d, columns = "spx", n = 3, method = "ema")
}
