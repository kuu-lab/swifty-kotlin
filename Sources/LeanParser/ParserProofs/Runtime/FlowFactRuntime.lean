import SemaProofs.FlowFactPlans

set_option warningAsError true

section

/- Original module: ContractImplicationPlan. -/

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

-- @describe word ParserProofs.Runtime.ContractImplicationPlan.run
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

end

section

/- Original module: LocalFunctionFlowFacts. -/

namespace ParserProofs.Runtime.LocalFunctionFlowFacts

open ParserProofs.LocalFunctionFlowFacts

structure ScanInput where
  words : Array UInt64
  factCount : UInt64

structure ScanResult where
  inherited : Array UInt64

private def decodeRoot (kind : UInt64) (flag : Bool) : Option Root :=
  match kind with
  | 0 => some (.mutableLocal flag)
  | 1 => some (.immutableLocal flag)
  | 2 => some (.property flag)
  | 3 => some .receiver
  | 4 => some .unsupported
  | _ => none

/-
Each row contains fact stability, root kind, root flag, property count, and one stability
word per property. A malformed row yields an empty plan.
-/
-- @describe word ParserProofs.Runtime.LocalFunctionFlowFacts.run
def run (input : ScanInput) : ScanResult := Id.run do
  let count := input.factCount.toNat
  let words := input.words
  if count > words.size / 4 then return ⟨#[]⟩
  let mut result : Array UInt64 := #[]
  let mut offset := 0
  for _ in [0:count] do
    if offset + 4 > words.size then return ⟨#[]⟩
    let factStable := words.getD offset 0 == 1
    let some root := decodeRoot (words.getD (offset + 1) 0) (words.getD (offset + 2) 0 == 1)
      | return ⟨#[]⟩
    let start := offset + 4
    let stop := start + (words.getD (offset + 3) 0).toNat
    if stop > words.size then return ⟨#[]⟩
    let properties := (words.extract start stop).toList.map (· == 1)
    result := result.push (if inherits factStable root properties then 1 else 0)
    offset := stop
  return ⟨if offset == words.size then result else #[]⟩

end ParserProofs.Runtime.LocalFunctionFlowFacts

end
