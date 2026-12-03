set_option warningAsError true

namespace ParserProofs.MangledTypeParameterIDs

def tByte : UInt8 := 0x54
def minusByte : UInt8 := 0x2D
def zeroByte : UInt8 := 0x30

def isDigit (byte : UInt8) : Bool :=
  0x30 ≤ byte && byte ≤ 0x39

def digitByte (digit : Nat) : UInt8 :=
  UInt8.ofNat (0x30 + digit)

/-- Decimal spelling of a natural number in reverse digit order. -/
def decimalDigitsRev : Nat → List UInt8
  | 0 => [zeroByte]
  | n + 1 =>
    let rec loop (value : Nat) : List UInt8 :=
      if value < 10 then [digitByte value]
      else digitByte (value % 10) :: loop (value / 10)
    loop (n + 1)

def decimalDigits (value : Nat) : List UInt8 :=
  (decimalDigitsRev value).reverse

structure CanonState where
  output : List UInt8
  mappings : List (List UInt8 × Nat)
  nextIndex : Nat
  deriving Repr

def lookupMapping (rawID : List UInt8) : List (List UInt8 × Nat) → Option Nat
  | [] => none
  | (key, value) :: rest => if key == rawID then some value else lookupMapping rawID rest

def scanDigits (bytes : List UInt8) (pos finish : Nat) : Nat → Nat
  | 0 => finish
  | fuel + 1 =>
    if pos < finish && isDigit (bytes.getD pos 0) then
      scanDigits bytes (pos + 1) finish fuel
    else
      pos

/-- Canonicalize every `T` followed by an optional minus and at least one ASCII
    digit. Raw spellings are compared exactly, so signs and leading zeros are
    significant; first occurrences receive indices in input order. -/
def canonicalizeLoop (bytes : List UInt8) (pos : Nat) (state : CanonState) : Nat → CanonState
  | 0 => state
  | fuel + 1 =>
    if h : pos < bytes.length then
      let byte := bytes[pos]
      if byte != tByte || pos + 1 ≥ bytes.length then
        canonicalizeLoop bytes (pos + 1) { state with output := state.output ++ [byte] } fuel
      else
        let digitStart := if bytes.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1
        if digitStart ≥ bytes.length || !isDigit (bytes.getD digitStart 0) then
          canonicalizeLoop bytes (pos + 1) { state with output := state.output ++ [byte] } fuel
        else
          let tokenEnd := scanDigits bytes (digitStart + 1) bytes.length (bytes.length - digitStart)
          let rawID := (bytes.drop (pos + 1)).take (tokenEnd - pos - 1)
          let (canonicalIndex, mappings, nextIndex) :=
            match lookupMapping rawID state.mappings with
            | some existing => (existing, state.mappings, state.nextIndex)
            | none => (state.nextIndex, state.mappings ++ [(rawID, state.nextIndex)], state.nextIndex + 1)
          canonicalizeLoop bytes tokenEnd {
            output := state.output ++ [tByte] ++ decimalDigits canonicalIndex
            mappings := mappings
            nextIndex := nextIndex
          } fuel
    else
      state

def canonicalizeBytes (bytes : List UInt8) : List UInt8 :=
  (canonicalizeLoop bytes 0 ⟨[], [], 0⟩ (bytes.length + 1)).output

end ParserProofs.MangledTypeParameterIDs
