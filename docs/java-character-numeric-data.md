# Java Character numeric data
The Java Character.getNumericValue bridge is pinned to Unicode 15.0.0 (the
JDK 21 Unicode version), for reproducible outputs across Native and Wasm host
Unicode versions. The Kotlin Char digit bridge is intentionally unchanged.

The generated table is derived from UnicodeData.txt field 8 (numeric value),
with non-negative integral values up to Int32.max represented exactly;
fractions, negative and unrepresentable values become -2; absent values
become -1. Java's additional ASCII and fullwidth Latin letters map to 10..35.
Only the official UnicodeData numeric field is used, not extra Unihan
ideograph numeric values. This preserves compatibility ideographs that have
an explicit numeric value.

Source: https://www.unicode.org/Public/15.0.0/ucd/UnicodeData.txt
SHA-256: 806e9aed65037197f1ec85e12be6e8cd870fc5608b4de0fffd990f689f376a73
License: [Unicode License v3](licenses/unicode-LICENSE.txt).

Reproduce with:
```sh
python3 Scripts/generate_java_character_numeric.py UnicodeData.txt Sources/RuntimeABI/JavaCharacterNumericData.swift
```

The shared compact table (309 ranges, 1,943 non-default code points) is used by
both the Native lookup and Wasm static binary-search data. Updating Unicode
must intentionally regenerate and compare the entire scalar domain against
the selected Java reference. The baseline data above was exhaustively
verified against JDK 21 Character.getNumericValue for 0..0x10FFFF.
