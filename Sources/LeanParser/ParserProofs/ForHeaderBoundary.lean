/-!
KUU-4785: Lean port of the `for` header boundary scan.

Token bits: 0 `in`, 1 `(`, 2 `)`, 3 `[`, 4 `]`, 5 `<`, 6 `>`, 7 `>=`, 8 `,`.
Input is the token suffix after any already-consumed loop-variable prefix. The
scan reports the first outer `in` or `)` boundary and every outer comma. AST
construction, type parsing, diagnostics, and expression parsing remain in Swift.
-/
namespace ParserProofs

def fhBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def fhIn (w : Nat) : Bool := fhBit w 0
def fhLParen (w : Nat) : Bool := fhBit w 1
def fhRParen (w : Nat) : Bool := fhBit w 2
def fhLBracket (w : Nat) : Bool := fhBit w 3
def fhRBracket (w : Nat) : Bool := fhBit w 4
def fhLessThan (w : Nat) : Bool := fhBit w 5
def fhGreaterThan (w : Nat) : Bool := fhBit w 6
def fhGreaterOrEqual (w : Nat) : Bool := fhBit w 7
def fhComma (w : Nat) : Bool := fhBit w 8

inductive FHStop where
  | eof
  | inKeyword
  | rparen
deriving DecidableEq, Repr

structure FHScanResult where
  stop : FHStop
  stopOffset : Nat
  commaOffsets : List Nat
deriving DecidableEq, Repr

/-- Scan with signed delimiter depth. A negative depth is intentionally not
    saturated: unmatched closing delimiters must not make a later outer token
    appear nested. -/
def fhScanForHeader : List Nat → Int → Nat → List Nat → FHScanResult
  | [], _, offset, commas =>
    { stop := .eof, stopOffset := offset, commaOffsets := commas.reverse }
  | w :: rest, depth, offset, commas =>
    if fhIn w && depth == 0 then
      { stop := .inKeyword, stopOffset := offset, commaOffsets := commas.reverse }
    else if fhRParen w && depth == 0 then
      { stop := .rparen, stopOffset := offset, commaOffsets := commas.reverse }
    else
      let nextDepth :=
        if fhLParen w || fhLBracket w || fhLessThan w then depth + 1
        else if fhRParen w || fhRBracket w || fhGreaterThan w || fhGreaterOrEqual w then depth - 1
        else depth
      let nextCommas := if fhComma w && depth == 0 then offset :: commas else commas
      fhScanForHeader rest nextDepth (offset + 1) nextCommas

def fhScanForHeaderBoundary (suffix : List Nat) : FHScanResult :=
  fhScanForHeader suffix 0 0 []

theorem fh_empty_stops_at_eof :
    fhScanForHeaderBoundary [] = { stop := .eof, stopOffset := 0, commaOffsets := [] } := by
  native_decide

theorem fh_nested_in_is_not_outer_boundary :
    fhScanForHeaderBoundary [2 ^ 1, 2 ^ 0, 2 ^ 2, 2 ^ 0] =
      { stop := .inKeyword, stopOffset := 3, commaOffsets := [] } := by
  native_decide

theorem fh_nested_comma_is_not_reported :
    fhScanForHeaderBoundary [2 ^ 1, 2 ^ 8, 2 ^ 2, 2 ^ 0] =
      { stop := .inKeyword, stopOffset := 3, commaOffsets := [] } := by
  native_decide

theorem fh_outer_comma_position_is_preserved :
    fhScanForHeaderBoundary [2 ^ 8, 0, 2 ^ 0] =
      { stop := .inKeyword, stopOffset := 2, commaOffsets := [0] } := by
  native_decide

end ParserProofs
