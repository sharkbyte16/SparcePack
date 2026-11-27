What is SparcePack?
===================
SparcePack is a small command line utility to pack/unpack sparce files. It's primary use is to 'unsparce' large sparce file such as disk image to a packed file ready for upload to cloud storage services that refuse sparce files. As an added benefit, depending on how sparce a file is, it can significantly reduce the file size. 

Features
--------
- Fast! As no data processing is involved beyond null value removal, sparce packing should be much faster than file compression.
- Packed files store a hash to verify unpacking
- Automatic selection of packing/unpacking based on input file 

Usage
-----
```
sparce [options] <inputfile> [options]

Options:
       -o, --outfile <FILE>            Write output to FILE
       -b, --blocksize <SIZE>          Use blocks of SIZE bytes for packing
       -f, --force                     Overwrite an existing output file
       -n, --no_hash                   Omit hashing. Faster, no check possible!
       -c, --check                     Validate that packed file unpacks to original
       -v, --verbose                   Print additional information
       -h, --help                      Show this help message and exit
```

Warning alpha stage
--------------------
This is a new tool, still in alpha stage. Data integrity not guaranteed and file format may still change. 
**Don't use for backup!**

Build
-----
SparcePack is witten for Odin. To build run the `build.sh` script.

