# julia/src/precompile_vine.jl – Vorkompilier-Arbeitslast der Vine-Copulas (seit 1.6.6: copula_vine_fit,
# print/summary, scenario_copula mit families, structure, copula und stress) und der Wege der neuen Copula-Familien
# (copula_fit mit criterion, "all" und Namen; interne Kernhüllen _cop_*). Eingebunden aus precompile.jl; läuft als
# Schritt "vine" in _precompile_alle (seit 1.6.6: mit registrierten Druck- und summary-Methoden, Ausgabe wie beim
# Anwender über `zeig`, Fehler meldet `_precompile_check()`, Terminal-Zwillinge danach).
# Die Wege von copula_fit ohne Optionen und scenario_copula mit Datum und `family` stehen in precompile.jl
# (Schritte "dependence", "scenarios") und precompile_alle.jl ("abhaengigkeit", "szenarien"); hier nur die neuen.

"""Arbeitslast der Copula-Familien und Vine-Copulas; `zeig(x)` druckt wie beim Anwender (Standard: nur `show` text/plain), `io` für summary.
Rückgabe: angepasste Vine und Szenario (für den Druck in eine Datei, Schritt "vine")."""
function _precompile_vine(zeig = x -> (sprint(show, MIME"text/plain"(), x); x), io::IO = IOBuffer())
    n = 120
    a = [sin(0.7 * i) + 0.3 * cos(1.3 * i) for i in 1:n]
    b = [0.6 * a[i] + 0.4 * sin(2.1 * i + 1) for i in 1:n]
    c = [-0.5 * a[i] + 0.5 * cos(0.37 * i * i) for i in 1:n]
    X = RFrame("a" => a, "b" => b, "c" => c)
    A3 = ["a", "b", "c"]
    D = Dependence
    # Copula-Familien: copula_fit mit criterion, "all", Namen; Kernhüllen
    zeig(D.copula_fit(a, b; criterion = "bic"))
    zeig(D.copula_fit(a, c; families = "all"))
    try                                                               # seit 1.7.1: Galambos/Tawn experimentell
        zeig(D.copula_fit(a, b, ["tawn1_90", "joe", "galambos_180", "tawn2"]))
        Vine.copula_vine_fit(X; families = ["gumbel", "galambos"])
    finally
        SimLev._experimentell_neu()                                   # der Hinweis bleibt für die Sitzung offen
    end
    u = D._pobs(a); v = D._pobs(b)
    for w in 0:5
        D._cop_eval("joe", [2.0], u, v, w)
        D._cop_eval("tawn1_270", [2.0, 0.5], u, v, w)
    end
    D._cop_eval("t", [0.5, 4.0], u, v, 3); D._cop_eval("gaussian", [0.5], u, v, 4)
    D._cop_fit_core("tawn1", u, v); D._cop_fit_core("galambos", u, v)
    D._cop_select(["gaussian", "t", "joe"], u, v, "aic"); D._cop_select(["frank", "gumbel_180"], u, v, "bic")
    D._cop_tau("galambos", [1.0]); D._cop_tau_par("gumbel", 0.3, 0); D._cop_tail("joe", [2.0]); D._cop_indep_test(100, 0.1)
    # Vine-Copulas: copula_vine_fit (alle Strukturen und Optionen), print, summary
    for s in ("rvine", "cvine", "dvine")
        vv = zeig(Vine.copula_vine_fit(X; structure = s, families = ["gaussian", "frank"]))
        r_summary(vv; io = io)
    end
    vf = zeig(Vine.copula_vine_fit(X))
    Vine.copula_vine_fit(X; truncation = 1, criterion = "bic", independence = 0.05, families = ["t", "clayton_0"])
    Vine.copula_vine_fit(X; structure = "dvine", order = ["c", "a", "b"], families = "all")
    Vine.copula_vine_fit(NamedMat(hcat(a, b, c); colnames = A3); families = ["gaussian"])
    Vine._vine_order_core(vf, ["a" => [0, 0.1], "c" => [0.5, 1.0]])
    # scenario_copula: neuer Weg (Vine, Paar, copula =, stress in den üblichen Formen), Druck
    s1 = zeig(Scenarios.scenario_copula(X, A3; n = 100, copula = vf, seed = 1))
    Scenarios.scenario_copula(X, A3; n = 100, families = "all", stress = (a = [0, 0.2],), seed = 1)
    Scenarios.scenario_copula(X, A3; n = 100, copula = vf, stress = ["a" => [0, 0.5], "b" => [0.5, 1.0]], seed = 1)
    Scenarios.scenario_copula(X, A3; n = 100, structure = "cvine", truncation = 1, stress = Dict("c" => [0.0, 0.3]), seed = 1)
    zeig(Scenarios.scenario_copula(X, ["a", "b"]; n = 100, families = ["t", "clayton"], seed = 1))
    # seit dem Einarbeiten: übliche Kombinationen der Schlüsselwörter. Die Rümpfe spezialisieren auf die Typen
    # aller Schlüsselwörter (z. B. families = nothing, String oder Vektor; criterion als Auswahl-Tupel oder String); jede
    # neue Kombination übersetzt sonst beim ersten Aufruf neu (Messung JV2: scenario_copula mit nur structure 1,2 s,
    # copula_fit mit families = "all" und criterion 0,5 s).
    fa = ["gaussian", "t", "clayton"]
    for kw in ((families = "all", criterion = "bic"), (families = fa, criterion = "bic"), (families = fa,), (criterion = "aic",))
        zeig(D.copula_fit(a, b; kw...))
    end
    for kw in ((structure = "cvine",), (families = "all",), (families = fa,), (criterion = "bic",), (truncation = 1,),
               (structure = "dvine", families = fa), (structure = "rvine", families = "all", criterion = "bic"))
        zeig(Vine.copula_vine_fit(X; kw...))
    end
    for kw in ((structure = "rvine",), (structure = "dvine",), (families = "all",), (families = fa,), (structure = "rvine", truncation = 1),
               (structure = "cvine", families = fa), (structure = "rvine", families = "all", criterion = "bic"),
               (structure = "rvine", stress = (a = [0, 0.2],)), (families = fa, stress = (a = [0, 0.2],)))
        zeig(Scenarios.scenario_copula(X, A3; n = 100, seed = 1, kw...))
    end
    return vf, s1
end
