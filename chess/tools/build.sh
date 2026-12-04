#!/bin/sh
# Join the sources into Chess-source.s, make the compact Chess.txt for the
# calculator, and assemble on the PC as a check (needs arm-none-eabi-as).
set -e
D=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$D/build"
for f in head engine ui players history save data; do cat "$D/src/$f.s"; echo; done > "$D/Chess-source.s"
python3 "$D/tools/minify.py" "$D/Chess-source.s" "$D/Chess.txt"
python3 "$D/tools/gnuprep.py" "$D/Chess-source.s" "$D/build/chess.s"
arm-none-eabi-as -mthumb -o "$D/build/chess.o" "$D/build/chess.s"
arm-none-eabi-objcopy -O binary "$D/build/chess.o" "$D/build/chess.bin"
python3 "$D/tools/gnuprep.py" "$D/Chess.txt" "$D/build/compact.s"
arm-none-eabi-as -mthumb -o "$D/build/compact.o" "$D/build/compact.s"
arm-none-eabi-objcopy -O binary "$D/build/compact.o" "$D/build/compact.bin"
cmp "$D/build/chess.bin" "$D/build/compact.bin"
echo "code bytes: $(wc -c < "$D/build/chess.bin") (Chess.txt assembles to the same bytes)"
