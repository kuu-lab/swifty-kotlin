/-!
# JAR manifest Main-Class wrapping (KUU-4951)

Models the manifest assembly in `JVMJarArchive.emit`: the constant
`Manifest-Version: 1.0` header, then the `Main-Class: <dotted name>` line
wrapped so no physical line exceeds 72 bytes including CRLF — first line
carries up to 70 content bytes, continuation lines a leading space plus up
to 69 content bytes — then a final empty line.

Bytes are modelled as `Nat`. Input: the `Main-Class: ...` content bytes and
whether a main class exists. Output: the full manifest byte sequence.
-/

namespace ParserProofs

/-- `Manifest-Version: 1.0\r\n` as bytes. -/
def mwVersionHeader : List Nat :=
  ("Manifest-Version: 1.0".toList.map Char.toNat) ++ [13, 10]

/-- Emit the wrapped Main-Class lines (no trailing empty line). Fuel is the
    input length; every iteration consumes at least one byte. -/
def mwWrapAux : Nat → List Nat → Nat → List Nat
  | _, [], _ => []
  | 0, _, _ => []
  | fuel + 1, bytes, offset =>
    if bytes.length ≤ offset then []
    else
      let isFirst := offset == 0
      let take := if isFirst then 70 else 69
      let chunk := (bytes.drop offset).take take
      let lineBytes := (if isFirst then [] else [32]) ++ chunk ++ [13, 10]
      lineBytes ++ mwWrapAux fuel bytes (offset + chunk.length)

/-- Full manifest bytes for the given Main-Class content and main flag. -/
def mwManifest (mainLine : List Nat) (hasMain : Bool) : List Nat :=
  let body := if hasMain then mwWrapAux mainLine.length mainLine 0 else []
  mwVersionHeader ++ body ++ [13, 10]

/-- Strip continuation spaces and line breaks: inverse used by the tests.
    Collects content bytes of the Main-Class section (everything between the
    version header and the final empty line, dropping CR/LF and the space at
    each continuation start). -/
def mwUnwrap : List Nat → Bool → List Nat
  | [], _ => []
  | 13 :: 10 :: rest, _ =>
    -- end of a physical line: the next byte (if any) starts a continuation
    mwUnwrap rest true
  | 32 :: rest, true =>
    -- continuation leading space: dropped
    mwUnwrap rest false
  | b :: rest, _ => b :: mwUnwrap rest false

end ParserProofs
