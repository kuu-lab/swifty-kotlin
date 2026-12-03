import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace TypeArguments.FFI

structure BracketResult where
  accepted : Bool
  endIndex : Nat
  deriving DecidableEq

inductive BracketStep where
  | parseElement (index : Nat)
  | continueAt (index : Nat)
  | closedAt (endIndex : Nat)
  | rejectedAt (endIndex : Nat)

def bracketStart (input : Input) (index : Nat) : BracketStep :=
  match (input.get index).kind with
  | .closeBracket => .closedAt (index + 1)
  | .eof => .rejectedAt index
  | _ => .parseElement index

def bracketAfterElement (input : Input) (element : BracketResult) : BracketStep :=
  if !element.accepted then .rejectedAt element.endIndex
  else
    match (input.get element.endIndex).kind with
    | .comma => .continueAt (element.endIndex + 1)
    | .closeBracket => .closedAt (element.endIndex + 1)
    | _ => .rejectedAt element.endIndex

def scanBracketModel (input : Input) (parseElement : Nat → BracketResult) (index : Nat) : Nat → BracketResult
  | 0 => ⟨false, index⟩
  | fuel + 1 =>
    match bracketStart input index with
    | .closedAt endIndex => ⟨true, endIndex⟩
    | .rejectedAt endIndex => ⟨false, endIndex⟩
    | .continueAt stopIndex => ⟨false, stopIndex⟩
    | .parseElement elementIndex =>
      match bracketAfterElement input (parseElement elementIndex) with
      | .continueAt nextIndex => scanBracketModel input parseElement nextIndex fuel
      | .closedAt endIndex => ⟨true, endIndex⟩
      | .rejectedAt endIndex => ⟨false, endIndex⟩
      | .parseElement stopIndex => ⟨false, stopIndex⟩

def scanBracket (input : Input) (parseElement : Nat → IO BracketResult) (index : Nat) : Nat → IO BracketResult
  | 0 => pure ⟨false, index⟩
  | fuel + 1 => do
    match bracketStart input index with
    | .closedAt endIndex => return ⟨true, endIndex⟩
    | .rejectedAt endIndex => return ⟨false, endIndex⟩
    | .continueAt stopIndex => return ⟨false, stopIndex⟩
    | .parseElement elementIndex =>
      let element ← parseElement elementIndex
      match bracketAfterElement input element with
      | .continueAt nextIndex => scanBracket input parseElement nextIndex fuel
      | .closedAt endIndex => return ⟨true, endIndex⟩
      | .rejectedAt endIndex => return ⟨false, endIndex⟩
      | .parseElement stopIndex => return ⟨false, stopIndex⟩

def scanBracketLiteral (input : Input) (parseElement : Nat → IO BracketResult) (start : Nat) : IO BracketResult :=
  scanBracket input parseElement start (input.count - start + 1)

def bracketInput (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index =>
    match kinds[index]? with
    | some kind => { kind := kind }
    | none => {}⟩

def identifierElement (input : Input) (index : Nat) : BracketResult :=
  if (input.get index).kind == .identifier then ⟨true, index + 1⟩ else ⟨false, index⟩

theorem bracketScanAcceptsEmpty :
    scanBracketModel (bracketInput [.closeBracket]) (fun _ => ⟨false, 0⟩) 0 2 = ⟨true, 1⟩ := by
  decide

theorem bracketScanAcceptsElementsAndTrailingComma :
    scanBracketModel (bracketInput [.identifier, .comma, .identifier, .comma, .closeBracket])
      (identifierElement (bracketInput [.identifier, .comma, .identifier, .comma, .closeBracket])) 0 6 = ⟨true, 5⟩ := by
  decide

theorem bracketScanRejectsEmptyElement :
    scanBracketModel (bracketInput [.comma, .closeBracket])
      (identifierElement (bracketInput [.comma, .closeBracket])) 0 3 = ⟨false, 0⟩ := by
  decide

theorem bracketScanRejectsAdjacentElementsAtSecondElement :
    scanBracketModel (bracketInput [.identifier, .identifier, .closeBracket])
      (identifierElement (bracketInput [.identifier, .identifier, .closeBracket])) 0 4 = ⟨false, 1⟩ := by
  decide

theorem bracketScanStopsAtEOFAfterComma :
    scanBracketModel (bracketInput [.identifier, .comma])
      (identifierElement (bracketInput [.identifier, .comma])) 0 3 = ⟨false, 2⟩ := by
  decide

theorem bracketScanStopsAtMissingCloseAfterElement :
    scanBracketModel (bracketInput [.identifier])
      (identifierElement (bracketInput [.identifier])) 0 2 = ⟨false, 1⟩ := by
  decide

theorem bracketScanConsumesCloseAfterElement :
    scanBracketModel (bracketInput [.identifier, .closeBracket])
      (identifierElement (bracketInput [.identifier, .closeBracket])) 0 3 = ⟨true, 2⟩ := by
  decide

@[extern "kswiftk_lean_parse_bracket_element"]
opaque parseBracketElement (context index : USize) : IO UInt64

def parseBracketElementAt (context : USize) (input : Input) (index : Nat) : IO BracketResult := do
  let raw ← parseBracketElement context index.toUSize
  let endIndex := (raw >>> 1).toNat
  if index ≤ endIndex && endIndex ≤ input.count then
    return ⟨raw &&& 1 != 0, endIndex⟩
  return ⟨false, index⟩

/-- Scan a bracket literal starting at `start` (the token after `[`).
Encodes `(endIndex - start) * 2 + accepted`. -/
@[export kswiftk_lean_scan_bracket_literal]
def scanBracketLiteralFrom (context count start : USize) : IO UInt64 := do
  let input := callbackInput context count
  let result ← scanBracketLiteral input (parseBracketElementAt context input) start.toNat
  return ((result.endIndex - start.toNat) * 2 + (if result.accepted then 1 else 0)).toUInt64

end TypeArguments.FFI
