\name{SimLevSensitivity-methods}
\alias{SimLevSensitivity-methods}
\alias{print.SimLevSensitivity}
\alias{plot.SimLevSensitivity}
\alias{print.SimLevLumpSum}
\encoding{UTF-8}
\title{Methoden für Sensitivitätstabellen und Lump Sum gegen DCA}
\usage{
\method{print}{SimLevSensitivity}(x, ...)

\method{plot}{SimLevSensitivity}(x, metric = "cagr", ...)

\method{print}{SimLevLumpSum}(x, ...)
}
\arguments{
\item{x}{Eine Tabelle der Klasse \code{SimLevSensitivity} aus
\code{\link[=sensitivity_rebalancing]{sensitivity_rebalancing()}} oder
\code{\link[=sensitivity_leverage]{sensitivity_leverage()}} bzw. der Klasse
\code{SimLevLumpSum} aus \code{\link[=planning_lumpsum_vs_dca]{planning_lumpsum_vs_dca()}}.}

\item{metric}{Spalte der Tabelle, die \code{plot()} zeichnet (Standard \code{"cagr"}): eine
Kennzahl-Spalte (Standardkennzahlen und eigene Kennzahlen aus \code{metrics}); ein anderer Name
ist seit 1.7.0 ein Fehler, der die möglichen Namen nennt.}

\item{...}{\code{plot()}: weitere Grafikargumente an \code{plot()} bzw. \code{barplot()};
\code{print()}: nicht verwendet.}
}
\value{
Das Objekt (unsichtbar).
}
\description{
Tabellen von \code{sensitivity_rebalancing()} und \code{sensitivity_leverage()}:
\code{print()} zeigt die wichtigsten Kennzahlen und seit 1.7.0 auch eigene Kennzahlen aus
\code{metrics} (vier gültige Stellen); den optimalen Hebel rechnet es seit 1.7.0 aus den
vorhandenen Zeilen (auch nach einer Auswahl von Zeilen).

\code{plot()} zeichnet \code{metric}: bei Hebeltabellen als Linie mit Punkten über dem Hebel,
bei Rebalancing-Tabellen als waagrechte Balken je Variante (Rhythmus, Band, Versatz).
\code{cagr}, \code{ttwror}, \code{max_drawdown} und \code{avg_drawdown} stehen in Prozent (mal
100), alle anderen Spalten in ihrer eigenen Einheit. Bei Hebeltabellen zieht es seit 1.7.0 die
gepunktete Linie nur bei Kennzahlen mit Richtung: beim größten Wert, wenn ein größerer Wert
besser ist (z. B. \code{cagr}, \code{ttwror}, \code{sharpe}, \code{sortino}, \code{calmar},
\code{omega}), beim kleinsten bei Risikokennzahlen (z. B. \code{max_drawdown},
\code{ulcer_index}), beschriftet mit \dQuote{Maximum} bzw. \dQuote{Minimum}; ohne feste
Richtung (z. B. \code{skewness}, eigene Kennzahlen) keine Linie (bis 1.6.6 immer beim größten
Wert).

\code{print()} einer Tabelle aus \code{planning_lumpsum_vs_dca()} zeigt die Zahl der
Starttermine, Betrag, Monatsraten und Horizont, den Anteil der Starttermine, an denen die
Einmalanlage vorn liegt, Mittel und Median des Vorsprungs sowie MLSA und MLSD in Prozent; die
Kennzahlen kommen aus den vorhandenen Zeilen.
}
\seealso{
\code{\link[=sensitivity_rebalancing]{sensitivity_rebalancing()}},
\code{\link[=sensitivity_leverage]{sensitivity_leverage()}},
\code{\link[=planning_lumpsum_vs_dca]{planning_lumpsum_vs_dca()}}
}
\keyword{internal}
