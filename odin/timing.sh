#!/bin/sh
echo ---------------
echo Timing sparce packing with hashing
time ./sparce disk.img -v -f -o disk.img.spp
rm -f disk.img.spp
echo ---------------
echo Timing sparce packing without hashing
time ./sparce disk.img -v -f -n -o disk.img.spp
rm -f disk.img.spp
echo ---------------

