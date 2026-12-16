# Copula- und Vine-Wahl gegen rvinecopulib 1.0.0.1.0 und VineCopula 2.6.1 in Julia (seit 1.7.1): feste Fälle mit
# criterion = "aic" (Paketwahl) und die Wahl bis 1.7.0 (Gegenstück zu tests/methodik/test-copula-pakete.R; Daten,
# Sollwerte und Grenzen dort).
@testset "fehler: Copula-Wahl wie die Pakete" begin
    cpm = joinpath(@__DIR__, "..", "methodik")
    function cp_still(f)
        p = Pipe()
        r = redirect_stderr(p) do
            with_logger(Test.TestLogger()) do
                f()
            end
        end
        close(p.in); read(p, String)
        return r
    end
    cpd = Dict{String,Dict{Int,Vector{Float64}}}()
    kopf = true
    gz_zeilen(joinpath(cpm, "copula_pakete_daten.tsv.gz")) do z
        if kopf
            kopf = false
        else
            fall, sp, w = split(z, '\t')
            get!(cpd, String(fall), Dict{Int,Vector{Float64}}())[parse(Int, sp)] = parse.(Float64, split(w, ' '))
        end
    end
    zl = readlines(joinpath(cpm, "copula_pakete_soll.tsv"))
    kn = split(zl[1], '\t')
    cps = [Dict(String(k) => String(v) for (k, v) in zip(kn, split(z, '\t'; keepempty = true))) for z in zl[2:end]]
    zahl(x) = x == "NA" ? NaN : parse(Float64, x)
    cp_par(a, b) = (isnan(a) && isnan(b)) || (!isnan(a) && !isnan(b) && abs(a / b - 1) <= 2e-4)
    cp_ll(ll, soll) = all(ll .>= soll .- 1e-3) && minimum(abs.(ll .- soll)) <= 1e-3
    function cp_alt15(tau)
        a = ["clayton", "gumbel", "joe", "galambos", "tawn1", "tawn2"]
        tau >= 0 ? vcat(["gaussian", "t", "frank"], a, a .* "_180") : vcat(["gaussian", "t", "frank"], a .* "_90", a .* "_270")
    end
    cc(t, k) = collect(t[k])

    # Paare: Familie, Parameter, Log-Likelihood wie die Pakete; Wahl bis 1.7.0 wie SimLev 1.7.0
    paar = filter(r -> r["art"] == "paar", cps)
    falsch = String[]
    faelle = unique([r["fall"] for r in paar])
    for fall in faelle
        u = cpd[fall]; q = filter(r -> r["fall"] == fall, paar)
        f = cp_still(() -> copula_fit(u[1], u[2]; criterion = "aic"))
        o = cp_still(() -> copula_fit(u[1], u[2]; families = cp_alt15(SimLev.attrs(f)["tau"]), criterion = "aic"))
        for pk in ("RV", "VC", "bis170")
            r = only(filter(x -> x["paket"] == pk, q)); g = pk == "bis170" ? o : f
            ok = cc(g, "family")[1] == r["wahl"] && cp_par(abs(cc(g, "par1")[1]), zahl(r["par1"])) &&
                 cp_par(cc(g, "par2")[1], zahl(r["par2"]))
            ok || push!(falsch, "$fall $pk: $(cc(g, "family")[1]) statt $(r["wahl"])")
        end
        cp_ll(cc(f, "loglik")[1], [zahl(r["loglik"]) for r in q if r["paket"] != "bis170"]) || push!(falsch, "$fall: loglik")
        cp_ll(cc(o, "loglik")[1], [zahl(r["loglik"]) for r in q if r["paket"] == "bis170"]) || push!(falsch, "$fall: loglik bis 1.7.0")
    end
    @test isempty(falsch) || (println("FAIL Copula-Paare: ", join(falsch, "; ")); false)
    @test length(faelle) == 93

    # Vine: Struktur und Familie je Kante (Schreibweise "Baum:i,j|Bedingung", i < j; vertauscht 90 <-> 270)
    function cp_kanten(v)
        p = v["pairs"]; out = Dict{String,Tuple{String,Float64,Float64}}()
        for i in eachindex(cc(p, "tree"))
            x = parse(Int, cc(p, "var1")[i][2:end]); y = parse(Int, cc(p, "var2")[i][2:end]); gv = cc(p, "given")[i]
            g = gv == "" ? "" : join(sort([parse(Int, t[2:end]) for t in split(gv, ", ")]), ",")
            f = cc(p, "family")[i]; f = f == "independence" ? "indep" : f
            if x > y && endswith(f, "_90")
                f = f[1:end-3] * "_270"
            elseif x > y && endswith(f, "_270")
                f = f[1:end-4] * "_90"
            end
            out["$(Int(cc(p, "tree")[i])):$(min(x, y)),$(max(x, y))|$g"] =
                (f, f == "indep" ? NaN : abs(Float64(cc(p, "par1")[i])), split(f, "_")[1] == "t" ? Float64(cc(p, "par2")[i]) : NaN)
        end
        out
    end
    vs = filter(r -> r["art"] == "vine", cps); ks = filter(r -> r["art"] == "kante", cps)
    falsch = String[]; n_kanten = 0
    for fm in unique([(r["fall"], r["modus"]) for r in vs])
        q = filter(r -> (r["fall"], r["modus"]) == fm, vs); u = cpd[fm[1]]
        X = RFrame(["V$j" => u[j] for j in sort(collect(keys(u)))]...)
        v = fm[2] == "sel" ? cp_still(() -> copula_vine_fit(X; structure = q[1]["struktur"], criterion = "aic")) :
            cp_still(() -> copula_vine_fit(X; structure = q[1]["struktur"], order = String.(split(q[1]["reihenfolge"], ",")),
                                           criterion = "aic"))
        E = cp_kanten(v)
        for r in q
            e = filter(k -> (k["fall"], k["modus"], k["paket"]) == (fm..., r["paket"]), ks)
            ok = length(e) == length(E) && v["npar"] == parse(Int, r["npar"])
            for k in e
                g = get(E, k["kante"], nothing)
                ok = ok && g !== nothing && g[1] == k["wahl"] && cp_par(g[2], zahl(k["par1"])) && cp_par(g[3], zahl(k["par2"]))
            end
            ok || push!(falsch, "$(fm[1]) $(fm[2]) $(r["paket"])")
            n_kanten += length(e)
        end
        cp_ll(v["loglik"], [zahl(r["loglik"]) for r in q]) || push!(falsch, "$(fm[1]) $(fm[2]): loglik")
    end
    @test isempty(falsch) || (println("FAIL Copula-Vine: ", join(falsch, "; ")); false)
    @test (length(vs), n_kanten) == (30, 202)
end
