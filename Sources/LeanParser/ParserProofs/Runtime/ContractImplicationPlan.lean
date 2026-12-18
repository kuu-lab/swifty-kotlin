import ParserProofs.ContractImplicationPlan

namespace ParserProofs.Runtime.ContractImplicationPlan

open ParserProofs.ContractImplicationPlan

structure ScanInput where
  words : Array UInt64
  effectCount : UInt64
  argumentCount : UInt64
  hasReceiverType : Bool
  hasMemberReceiver : Bool
  result : UInt64

structure ScanResult where
  valid : Bool
  words : Array UInt64

private def decodeReturn : UInt64 → Option ReturnCondition
  | 0 => some .normally
  | 1 => some .returnsTrue
  | 2 => some .returnsFalse
  | 3 => some .returnsNull
  | 4 => some .returnsNotNull
  | _ => none

private def decodeNarrowing : UInt64 → Option Narrowing
  | 0 => some .nonNull
  | 1 => some .booleanTrue
  | 2 => some .booleanFalse
  | 3 => some .isType
  | _ => none

private def encodeNarrowing : Narrowing → UInt64
  | .nonNull => 0
  | .booleanTrue => 1
  | .booleanFalse => 2
  | .isType => 3

private def decodeEffect (words : Array UInt64) (index : Nat) : Option (Effect × Nat) := do
  let offset := 5 * index
  let condition ← decodeReturn words[offset]!
  let target ← match words[offset + 1]! with
    | 0 => some (.valueParameter words[offset + 2]!)
    | 1 => some .extensionReceiver
    | _ => none
  let narrowing ← decodeNarrowing words[offset + 3]!
  return (⟨condition, target, narrowing, words[offset + 4]! == 1⟩, index)

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let effectCount := input.effectCount.toNat
  let mappingStart := 5 * effectCount
  let mappingWords := input.words.size - mappingStart
  if mappingStart > input.words.size || mappingWords % 2 != 0 then return ⟨false, #[]⟩
  let some result := decodeReturn input.result | return ⟨false, #[]⟩
  let mapping := (List.range (mappingWords / 2)).map fun index =>
    let offset := mappingStart + 2 * index
    (input.words[offset]!, input.words[offset + 1]!)
  let some effects := (List.range effectCount).mapM (decodeEffect input.words)
    | return ⟨false, #[]⟩
  let operations := plan ⟨result, input.argumentCount, input.hasReceiverType,
    input.hasMemberReceiver, mapping⟩ effects
  let mut words := #[]
  for op in operations do
    words := ((words.push (encodeNarrowing op.narrowing)).push op.argumentSlot).push op.effectIndex.toUInt64
  return ⟨true, words⟩

end ParserProofs.Runtime.ContractImplicationPlan
