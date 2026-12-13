#!/bin/sh
set -eu
run_lean_check '^CompilerCoreTests\.(DeflateHuffmanDecodeLeanParityTests|DeflateHuffmanTests)/' "$@"
