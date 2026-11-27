#!/bin/sh
./odin/sparce ./odin/disk.img -o odin.spp
./odin/sparce odin.spp -o odin.img
./pascal/sparce ./pascal/disk.img -o pascal.spp
./pascal/sparce pascal.spp -o pascal.img
md5sum odin.spp
md5sum pascal.spp
md5sum odin.img
md5sum pascal.img
rm -f odin.spp
rm -f odin.img
rm -f pascal.spp
rm -f pascal.img

