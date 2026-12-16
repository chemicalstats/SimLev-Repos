#!/bin/bash
# Baut julia/deps/usr/lib/libslc.so wie deps/build.jl, aber mit --coverage und bleibenden Objekten (nur Laufzähler)
set -e
[ $# -eq 2 ] || { echo "Aufruf: jl_cov_build.sh <julia/deps> <objektordner>" >&2; exit 2; }
R=$1; O=$2; mkdir -p "$O"
FL="-std=gnu++17 -O0 -g --coverage -fPIC -ffp-contract=off -fno-fast-math -DSIMLEV_FP_CONTRACT_BY_FLAG=1 -DSLC_THREADS -pthread"
srcs=$(ls $R/core/slc*.cpp; echo $R/core/cabi_*.cpp)
echo "$srcs" | xargs -P 2 -I{} sh -c 'g++ '"$FL"' -c {} -o '"$O"'/$(basename {} .cpp).o'
mkdir -p $R/usr/lib
g++ -shared --coverage $O/*.o -pthread -lm -o $R/usr/lib/libslc.so
printf '# erzeugt von deps/build.jl – nicht von Hand ändern\nconst LIBSLC = "%s"\n' $R/usr/lib/libslc.so > $R/deps.jl
