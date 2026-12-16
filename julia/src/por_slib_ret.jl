# julia/src/por_slib_ret.jl – Handelstagsmaske als Zeiger (_hd_ptr; seit 1.7.0)
#
# Teil des Moduls SLib (eingebunden in slib.jl): _hd_ptr übergibt eine Handelstagsmaske an die Renditekerne
# (core/slc_gre_ret.h; Hüllen in gre_slib_ret.jl) oder einen Nullzeiger ohne Maske.

_hd_ptr(handel) = handel === nothing ? Ptr{Cint}(C_NULL) : Cint[h ? 1 : 0 for h in handel]
