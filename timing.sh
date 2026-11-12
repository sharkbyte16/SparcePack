#!/bin/sh
echo ---------------
echo Odin timing
time ./odin/sparce ./odin/disk.img -v -f -c -o disk.img.spp
rm -f disk.img.spp
echo ---------------
echo Pascal timing
time ./pascal/sparce ./pascal/disk.img -v -f -c -o disk.img.spp
rm -f disk.img.spp
echo ---------------
