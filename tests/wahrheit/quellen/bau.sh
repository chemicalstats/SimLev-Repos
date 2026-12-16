#!/bin/bash
# Baut die Gegenrechnungen dieses Ordners. Aufruf: bash bau.sh <core-ordner des Repos> <ausgabeordner>
# Alle Bauten mit -O2 -ffp-contract=off -fno-fast-math (wie der Kern); Ausgaben nur im Ausgabeordner.
set -e
[ $# -eq 2 ] || { echo "Aufruf: bau.sh <core> <ausgabeordner>" >&2; exit 2; }
C=$(cd "$1" && pwd); O=$2; mkdir -p "$O"; O=$(cd "$O" && pwd)
Q=$(cd "$(dirname "$0")" && pwd)
FL="-O2 -ffp-contract=off -fno-fast-math"
g++ $FL -I"$C" "$Q/summe/r1b_mittel.cpp" -lquadmath -o "$O/r1b_mittel"
g++ $FL -I"$C" "$Q/summe/r1_summe.cpp" -lquadmath -o "$O/r1_summe"
g++ $FL -I"$C" "$Q/summe/summe.cpp" -lquadmath -o "$O/summe"
g++ $FL -I"$C" "$Q/verkauf/vorsumme.cpp" -lquadmath -o "$O/vorsumme"
g++ $FL -I"$C" "$Q/gleitend/roll.cpp" -lquadmath -o "$O/roll"
gcc $FL -shared -fPIC "$Q/gleitend/b8_roll.c" -lquadmath -o "$O/b8_roll.so"
gcc $FL -shared -fPIC "$Q/gleitend/r2_alt.c" -lm -o "$O/r2_alt.so"
gcc $FL -shared -fPIC "$Q/rueckrechnung/llgls.c" -lm -o "$O/llgls.so"
g++ $FL -I"$C" "$Q/elementar/m_elem.cpp" "$C/slc_gel_elem.cpp" -lquadmath -o "$O/m_elem"
g++ $FL -I"$C" "$Q/elementar/m_mittel.cpp" -lquadmath -o "$O/m_mittel"
g++ $FL -I"$C" "$Q/elementar/m_elem14.cpp" "$C/slc_gel_elem.cpp" /usr/lib/x86_64-linux-gnu/libmpfr.so.6 -o "$O/m_elem14"
echo "gebaut: $(ls "$O" | tr '\n' ' ')"
