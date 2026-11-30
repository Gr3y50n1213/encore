#!/bin/sh
# Regenerates the sound analysis fixtures: twelve seconds of clicks at 120 beats a minute
# in each compressed format the analysis reads besides MP3, made here with ffmpeg, so they
# carry no one's music and no licence terms.
set -e
cd "$(dirname "$0")"
make() {
  ffmpeg -v error -y -f lavfi \
    -i "aevalsrc=if(lt(mod(t\,0.5)\,0.03)\,0.8*sin(2*PI*1000*t)\,0):s=$3:d=12" \
    -ac 1 -c:a "$2" -map_metadata -1 -fflags +bitexact -flags:a +bitexact "$1"
}
make clicks-flac.flac flac 22050
make clicks-aac.m4a aac 22050
make clicks-alac.m4a alac 11025
make clicks-vorbis.ogg libvorbis 22050
