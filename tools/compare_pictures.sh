#!/bin/bash
# compare_pictures.sh A B: every .png under A against the same path under B, pixel by pixel (sizes first).
# Prints MISSING / SIZE / DIFF lines and a count; exits 1 if anything differs.
A=$1; B=$2; n=0; bad=0
while IFS= read -r f; do
  n=$((n+1)); g="$B/${f#$A/}"
  if [ ! -f "$g" ]; then echo "MISSING $g"; bad=$((bad+1)); continue; fi
  cmp -s "$f" "$g" && continue
  sa=$(file "$f" | grep -o '[0-9]* x [0-9]*'); sb=$(file "$g" | grep -o '[0-9]* x [0-9]*')
  if [ "$sa" != "$sb" ]; then echo "SIZE $f $sa vs $sb"; bad=$((bad+1)); continue; fi
  ma=$(ffmpeg -loglevel error -i "$f" -pix_fmt rgba -f md5 - 2>/dev/null); mb=$(ffmpeg -loglevel error -i "$g" -pix_fmt rgba -f md5 - 2>/dev/null)
  [ "$ma" = "$mb" ] || { echo "DIFF $f"; bad=$((bad+1)); }
done < <(find "$A" -name '*.png' | sort)
echo "$n compared, $bad different"
[ $bad -eq 0 ]
