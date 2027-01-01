# Unicode directionality data (Native)

`Stdlib/kotlin/text/CharDirectionalityData.kt` is generated from the official
[Unicode 15.0.0 Character Database](https://www.unicode.org/Public/15.0.0/ucd/UnicodeData.txt)
([release notice](https://www.unicode.org/Public/15.0.0/ucd/ReadMe.txt)).
The data is © 2022 Unicode, Inc.; see [Unicode license](licenses/unicode-LICENSE.txt).

This internal lookup uses the JDK 21 `Character.getDirectionality(Char)` code
contract for all UTF-16 code units, **not** the old approximate enum ordinal
bridge. It returns -1 for unassigned or out-of-range inputs and the distinct
isolate codes 19, 20, 21 and 22. The public Kotlin directionality API must
handle the unsupported isolate codes separately (not silently map them to an
existing enum). No existing ABI or public declaration changes in this data-only
prerequisite.

## Reproduce and verify

Download the exact UCD file cited above, then run this snippet from the repo
root. It validates the source checksum, regenerates the transition data and
checks the checked-in Kotlin constant without invoking a data generator at
compiler build time.

```sh
python3 - UnicodeData.txt <<'PY'
import hashlib, pathlib, re, sys

raw = pathlib.Path(sys.argv[1]).read_bytes()
assert hashlib.sha256(raw).hexdigest() == "806e9aed65037197f1ec85e12be6e8cd870fc5608b4de0fffd990f689f376a73"
# In Java Character constant order; -1 means unassigned.
classes = "L R AL EN ES ET AN CS NSM BN B S WS ON LRE LRO RLE RLO PDF LRI RLI FSI PDI".split()
values = [-1] * 65536
first = None
for line in raw.decode("utf-8").splitlines():
    fields = line.split(";")
    cp, name, bidi = int(fields[0], 16), fields[1], fields[4]
    if cp > 0xFFFF:
        break
    if name.endswith(", First>"):
        first = (cp, bidi)
        continue
    start = cp
    if name.endswith(", Last>"):
        assert first is not None and first[1] == bidi
        start, first = first[0], None
    value = classes.index(bidi) if bidi else -1
    values[start:cp + 1] = [value] * (cp - start + 1)

packed = [(i << 5) | (v + 1) for i, v in enumerate(values)
          if i == 0 or v != values[i - 1]]
assert len(packed) == 1260
chunks = ["".join(chr(0x100 + ((v >> shift) & 255))
                  for v in packed[i:i + 6] for shift in (16, 8, 0))
          for i in range(0, len(packed), 6)]
source = pathlib.Path("Sources/CompilerCore/Stdlib/kotlin/text/CharDirectionalityData.kt").read_text()
constant = source.split("private const val packedDirectionalityBoundaries =", 1)[1]
constant = constant.split("private fun unpackDirectionalityBoundaries", 1)[0]
actual = re.findall(r"\\u([0-9A-F]{4})", constant)
assert "".join(chr(int(x, 16)) for x in actual) == "".join(chunks)

# Reconstruct the full JDK21 directionality stream and verify the oracle.
text = "".join(f"{v}\n" for v in values).encode()
assert hashlib.sha256(text).hexdigest() == "728622bfc80776723152e82360c038471c511c65b7aee5665fc095b7b1259fa7"
print("Verified 1260 boundaries and all 65536 UTF-16 code units.")
PY
```

To regenerate the Kotlin constant from the verified `chunks` list, escape
each character as `\\u%04X` and render six packed boundaries per line,
joining lines with `+`. A packed boundary contains the first code unit in
the high bits and the directionality value + 1 in the low five bits. Each
packed value is stored as three bytes offset by U+0100; no NUL or surrogate
characters occur in the string. The runtime decodes it once into an
`IntArray`, then binary searches the preceding boundary. This avoids a
large generated literal array initializer and repeated string indexing on
every query.
