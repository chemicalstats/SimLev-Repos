# tests/werkzeuge/precompile_check.jl – Vorkompilier-Arbeitslast von SimLev.jl mit sichtbaren Fehlern (seit 1.6.4).
# Beim Vorkompilieren läuft jeder Schritt in `try` und verschluckt Fehler (das Laden darf nie scheitern);
# bis 1.6.3 brachen so 13 von 21 Schritten unbemerkt ab. Dieses Werkzeug führt dieselbe Arbeitslast im laufenden
# Prozess aus (`SimLev._precompile_check()`), nennt jeden gescheiterten Schritt mit Meldung und endet dann mit 1.
#
# Seit 1.6.6 läuft die Arbeitslast für alle Exporte; ihre Hinweise und Ausgaben (z. B. bootstrap_validate)
# gehen wie beim Vorkompilieren nach devnull, damit nur das Ergebnis der Prüfung erscheint.
# Dazu gehört der Schritt "vine" (precompile_vine.jl: Vine-Copulas und neue Copula-Familien).
#
#   julia --project=julia tests/werkzeuge/precompile_check.jl
using SimLev

t = @elapsed errs = Base.CoreLogging.with_logger(Base.CoreLogging.NullLogger()) do
    redirect_stdio(stdout = devnull, stderr = devnull) do
        SimLev._precompile_check()
    end
end
for (k, m) in errs
    println("Schritt '", k, "' gescheitert: ", first(split(m, '\n')))
end
println(isempty(errs) ? "Arbeitslast: alle Schritte ohne Fehler" : "Arbeitslast: $(length(errs)) Schritt(e) gescheitert",
        " (", round(t; digits = 1), " s)")
exit(isempty(errs) ? 0 : 1)
