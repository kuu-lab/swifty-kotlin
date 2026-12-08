import ParserProofs.EnumEntryStorageDecision

namespace ParserProofs.Runtime.EnumEntryStorageDecision

open ParserProofs.EnumEntryStorageDecision

structure ScanInput where
  expressionShapes : ByteArray
  hasVararg : Bool
  hasMutableStoredProperty : Bool
  hasNonPrimaryConstructorBinding : Bool
  hasClassInitBlock : Bool
  hasEntryInitBlock : Bool
  hasEnumBodyStoredProperty : Bool
  hasEntryBodyProperty : Bool
  hasEntryBodyGetter : Bool
  expressionCount : UInt64

structure ScanResult where
  words : Array UInt64

def readU64 (bytes : List UInt8) (position : Nat) : Nat :=
  (List.range 8).foldl (fun acc index =>
    acc + (bytes.getD (position + index) 0).toNat * 256 ^ index) 0

def readU64At (bytes : List UInt8) (position : Nat) : Option (Nat × Nat) :=
  if position + 8 > bytes.length then none else some (readU64 bytes position, position + 8)

def parseShapesLoop (bytes : List UInt8) (position remaining : Nat)
    (reversed : List (List ExpressionKind)) : Nat → Option (List (List ExpressionKind) × Nat)
  | 0 => none
  | fuel + 1 =>
    if remaining == 0 then
      some (reversed.reverse, position)
    else
      match readU64At bytes position with
      | none => none
      | some (length, start) =>
        if length == 0 || length > bytes.length - start then
          none
        else
          let encoded := (bytes.drop start).take length
          let decoded := encoded.map fun tag =>
            match tag with
            | 1 => some ExpressionKind.literal
            | 2 => some ExpressionKind.unary
            | 0 => some ExpressionKind.other
            | _ => none
          if decoded.any Option.isNone then
            none
          else
            let shape := decoded.filterMap id
            parseShapesLoop bytes (start + length) (remaining - 1) (shape :: reversed) fuel

def parseShapes (bytes : List UInt8) (count : Nat) : Option (List (List ExpressionKind)) :=
  if count > bytes.length / 9 then
    none
  else
    match parseShapesLoop bytes 0 count [] (count + 1) with
    | some (shapes, position) => if position == bytes.length then some shapes else none
    | none => none

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseShapes input.expressionShapes.toList input.expressionCount.toNat with
  | none => ⟨#[]⟩
  | some shapes =>
    let decision : Input := {
      hasVararg := input.hasVararg
      hasMutableStoredProperty := input.hasMutableStoredProperty
      hasNonPrimaryConstructorBinding := input.hasNonPrimaryConstructorBinding
      hasClassInitBlock := input.hasClassInitBlock
      hasEntryInitBlock := input.hasEntryInitBlock
      hasEnumBodyStoredProperty := input.hasEnumBodyStoredProperty
      hasEntryBodyProperty := input.hasEntryBodyProperty
      hasEntryBodyGetter := input.hasEntryBodyGetter
      expressionShapes := shapes
    }
    ⟨#[if needsStorage decision then 1 else 0]⟩

end ParserProofs.Runtime.EnumEntryStorageDecision
