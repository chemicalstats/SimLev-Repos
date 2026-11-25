\name{SimLev-methods}
\alias{SimLev-methods}
\alias{$.SimLevResult}
\alias{[.SimLevRoles}
\alias{print.SimLevCoVaR}
\alias{plot.SimLevCoVaR}
\alias{print.SimLevFrontier}
\alias{plot.SimLevFrontier}
\alias{print.SimLevOptimization}
\alias{plot.SimLevOptimization}
\alias{print.SimLevTailRegression}
\alias{plot.SimLevTailRegression}
\alias{print.SimLevWeights}
\alias{plot.SimLevWeights}
\alias{print.SimLevCPCV}
\alias{print.SimLevDataCheck}
\alias{print.SimLevDependence}
\alias{print.SimLevScenarios}
\alias{print.summary.SimLevParamSearch}
\encoding{UTF-8}
\title{Ausgabe-, Grafik- und Zugriffsmethoden der Ergebnisklassen}
\usage{
\method{$}{SimLevResult}(x, name)

\method{[}{SimLevRoles}(x, ...)

\method{print}{SimLevCoVaR}(x, ...)

\method{plot}{SimLevCoVaR}(x, ...)

\method{print}{SimLevFrontier}(x, ...)

\method{plot}{SimLevFrontier}(x, ...)

\method{print}{SimLevOptimization}(x, ...)

\method{plot}{SimLevOptimization}(x, ...)

\method{print}{SimLevTailRegression}(x, ...)

\method{plot}{SimLevTailRegression}(x, ...)

\method{print}{SimLevWeights}(x, ...)

\method{plot}{SimLevWeights}(x, main = "Zielgewichte", ...)

\method{print}{SimLevCPCV}(x, ...)

\method{print}{SimLevDataCheck}(x, max_issues = 25L, ...)

\method{print}{SimLevDependence}(x, ...)

\method{print}{SimLevScenarios}(x, ...)

\method{print}{summary.SimLevParamSearch}(x, ...)
}
\arguments{
\item{x}{Ein Ergebnisobjekt der jeweiligen Klasse: \code{SimLevResult} aus \code{\link{simulation}},
\code{SimLevRoles} (Tabelle mit Spaltenrollen aus \code{\link{series_roles}}), \code{SimLevCoVaR} aus
\code{\link{tail_covar}}, \code{SimLevFrontier} aus \code{\link{portfolio_frontier}},
\code{SimLevOptimization} aus \code{\link{portfolio_optimize}}, \code{SimLevTailRegression} aus
\code{\link{tail_regression}}, \code{SimLevWeights} aus den Gewichts-Erzeugern (\code{\link{tactical_rotation}},
\code{\link{tactical_rules}}, \code{\link{tactical_target_volatility}} u. a.), \code{SimLevCPCV} aus
\code{\link{portfolio_cpcv}}, \code{SimLevDataCheck} aus \code{\link{series_check}}, \code{SimLevDependence} aus
\code{\link{dependence_analysis}}, \code{SimLevScenarios} aus \code{\link{scenario_copula}} bzw.
\code{\link{scenario_entropy_pooling}} und \code{summary.SimLevParamSearch} aus \code{summary()} eines Ergebnisses
von \code{\link{param_search}}.}

\item{name}{\code{$.SimLevResult}: Name eines Felds. \code{res$trades} liefert die Liste der Lots, Verkäufe und
Steuern (aus dem Attribut \code{trades}); andere Namen wie bei einer Liste.}

\item{main}{\code{plot.SimLevWeights}: Titel der Grafik (Standard \code{"Zielgewichte"}).}

\item{max_issues}{\code{print.SimLevDataCheck}: höchstens so viele Funde werden einzeln gedruckt (ganze Zahl
\eqn{\ge 0}, Standard 25).}

\item{...}{\code{[.SimLevRoles}: Zeilen- und Spaltenauswahl wie bei einem \code{data.frame}; sonst weitere
Grafikargumente (\code{plot}) bzw. nicht verwendet (\code{print}).}
}
\value{
\code{print()} und \code{plot()}: das Objekt (unsichtbar). \code{$.SimLevResult}: das Feld.
\code{[.SimLevRoles}: die Auswahl mit den Rollen der verbleibenden Spalten (auch nach \code{subset()}).
}
\description{
Methoden der Ergebnisklassen, deren Inhalt die Hilfeseite der erzeugenden Funktion beschreibt (siehe
\code{x}). \code{print()} druckt die wichtigsten Felder des Ergebnisses (Kennzahlen, Gewichte, Funde),
\code{plot()} zeichnet das Ergebnis mit Basisgrafik. \code{[.SimLevRoles} erhält bei einer Auswahl die Rollen
der verbleibenden Spalten; \code{merge()} verliert sie (in allen drei Sprachen).
}
\keyword{internal}
