import ParserProofs.EnumEntryOverrideToStorage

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

def readU64LE : List UInt8 → Option (Nat × List UInt8)
  | bytes =>
    let head := bytes.take 8
    if head.length != 8 then
      none
    else
      let value := head.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0
      some (value, bytes.drop 8)

def decodeShape : Nat → List UInt8 → List ExpressionKind → Option (List ExpressionKind × List UInt8)
  | 0, bytes, reversed => some (reversed.reverse, bytes)
  | _ + 1, [], _ => none
  | size + 1, tag :: rest, reversed =>
    match tag with
    | 0 => decodeShape size rest (ExpressionKind.other :: reversed)
    | 1 => decodeShape size rest (ExpressionKind.literal :: reversed)
    | 2 => decodeShape size rest (ExpressionKind.unary :: reversed)
    | _ => none

def parseShapesLoop : Nat → List UInt8 → List (List ExpressionKind) → Option (List (List ExpressionKind) × List UInt8)
  | 0, bytes, reversed => some (reversed.reverse, bytes)
  | count + 1, bytes, reversed =>
    match readU64LE bytes with
    | none => none
    | some (0, _) => none
    | some (length, afterLength) =>
      match decodeShape length afterLength [] with
      | none => none
      | some (shape, rest) => parseShapesLoop count rest (shape :: reversed)

def parseShapes (bytes : List UInt8) (count : Nat) : Option (List (List ExpressionKind)) :=
  if count > bytes.length / 9 then
    none
  else
    match parseShapesLoop count bytes [] with
    | some (shapes, []) => some shapes
    | _ => none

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
