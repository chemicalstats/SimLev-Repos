# julia/src/ueb_slib_bst.jl – Richtung der Kennzahlen im Bootstrap-Vergleich (bst_richtung; seit 1.7.0; core/slc_ueb_bst.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Richtung einer Kennzahl im gepaarten Vergleich (bst_richtung); Aufrufer
# boo_bootstrap.jl. Gegenstücke: r/src/b_ueb.cpp, python/src/_ext_ueb.cpp.

"Richtung einer Kennzahl im gepaarten Vergleich: 1 = kleiner ist besser, 0 = größer ist besser, mit `regel = 1` (seit
1.7.0) 2 = neutral (`sl_bst_richtung`)."
bst_richtung(m::AbstractString; regel::Integer = 0) =
    Int(ccall((:sl_bst_richtung, LIBSLC), Cint, (Cstring, Cint), String(m), Cint(regel)))
