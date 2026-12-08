review_dir=/tmp/imagery-watershed-core-review
inc=(-I="$review_dir/snapshot/source")
for pv in raster-d/0.5.5/raster-d color-d/0.4.0/color-d error-d/0.4.2/error-d mir-algorithm/3.22.5/mir-algorithm mir-core/1.7.4/mir-core; do inc+=(-I="/home/alexander/.dub/packages/$pv/source"); done
