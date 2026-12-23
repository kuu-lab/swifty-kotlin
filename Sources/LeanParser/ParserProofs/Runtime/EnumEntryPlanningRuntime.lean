import ParserProofs.EnumEntryOverrideToStorage

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.EnumEntryOverride

open ParserProofs.EnumEntryOverride

structure Input where
  check : UInt8
  answer : UInt8

structure Result where
  action : UInt8

private def decode (input : Input) : Option Observation :=
  match input.check, input.answer with
  | 6, 0 => some (.parentIsOverridable (some false))
  | 6, 1 => some (.parentIsOverridable (some true))
  | 6, 2 => some (.parentIsOverridable none)
  | check, answer =>
    if answer > 1 then none
    else
      let value := answer == 1
      match check with
      | 0 => some (.hasCandidates value)
      | 1 => some (.isFunction value)
      | 2 => some (.hasSourceBackedFunction value)
      | 3 => some (.hasCompleteFunctionIndex value)
      | 4 => some (.hasCompleteOtherMemberIndex value)
      | 5 => some (.hasFunctionNamesake value)
      | _ => none

private def encode : Action → UInt8
  | .checkParent => 0
  | .checkMemberKind => 1
  | .checkSourceBackedFunction => 2
  | .checkFunctionIndex => 3
  | .checkOtherMemberIndex => 4
  | .checkFunctionNamesake => 5
  | .reportOverrideNothing => 6
  | .reportFinalParent => 7
  | .finish => 8

-- @describe scalar ParserProofs.Runtime.EnumEntryOverride.run
def run (input : Input) : Result :=
  match decode input with
  | some observation => ⟨encode (next observation)⟩
  | none => ⟨255⟩

end ParserProofs.Runtime.EnumEntryOverride
end

section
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

-- @describe word ParserProofs.Runtime.EnumEntryStorageDecision.run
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
end

namespace ParserProofs.Runtime.ImportedEnumEnsureInit

open ParserProofs.ImportedEnumEnsureInitPlan

inductive Route where
  | none
  | importedEnsureInit
  | legacyCompanionInit
  deriving DecidableEq

structure Input where
  enumEnsureInit : Option UInt32
  companionLazyInit : Option UInt32

structure Result where
  route : Route
  symbol : UInt32

-- @describe scalar ParserProofs.Runtime.ImportedEnumEnsureInit.run
def run (input : Input) : Result :=
  match resolve input.enumEnsureInit input.companionLazyInit with
  | .importedEnsureInit symbol => ⟨.importedEnsureInit, symbol⟩
  | .legacyCompanionInit symbol => ⟨.legacyCompanionInit, symbol⟩
  | .none => ⟨.none, 0⟩

end ParserProofs.Runtime.ImportedEnumEnsureInit
