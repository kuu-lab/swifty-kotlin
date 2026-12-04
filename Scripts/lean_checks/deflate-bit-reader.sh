#!/bin/sh
set -eu
run_lean_check '^CompilerCoreTests\.(DeflateBitReaderLeanParityTests|DeflateHuffmanTests|InflateStoredBlockLeanParityTests|InflateDynamicCodeLengthsLeanParityTests|InflateOverlapCopyLeanParityTests|ZipArchiveTests)/' "$@"
