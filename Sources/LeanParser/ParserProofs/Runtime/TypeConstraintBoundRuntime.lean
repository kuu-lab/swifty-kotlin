import SemaProofs.TypeConstraintBoundPlans

set_option warningAsError true

section

/- Original module: BuilderReceiverConstraintToVariable. -/

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.BuilderReceiverConstraintSelection

open BuilderReceiverConstraints

structure ScanInput where
  words : Array UInt64
  sessionSymbolCount : UInt64
  sessionVariableCount : UInt64
  constraintCount : UInt64

structure ScanResult where
  valid : Bool
  indices : Array UInt64

private def decodeRows (words : Array UInt64) (start count : Nat) :
    Option (List ConstraintFacts) := do
  let mut offset := start
  let mut rows := #[]
  for _ in [0:count] do
    let variableCount ← words[offset]?
    let parameterCount ← words[offset + 1]?
    let variableStart := offset + 2
    let parameterStart := variableStart + variableCount.toNat
    offset := parameterStart + parameterCount.toNat
    if offset > words.size then return ← none
    rows := rows.push ⟨words.extract variableStart parameterStart, words.extract parameterStart offset⟩
  if offset != words.size then return ← none
  return rows.toList

-- @describe word ParserProofs.Runtime.BuilderReceiverConstraintSelection.run
def run (input : ScanInput) : ScanResult :=
  let symbolEnd := input.sessionSymbolCount.toNat
  let variableEnd := symbolEnd + input.sessionVariableCount.toNat
  match decodeRows input.words variableEnd input.constraintCount.toNat with
  | none => ⟨false, #[]⟩
  | some rows =>
    let indices := select (input.words.extract 0 symbolEnd)
      (input.words.extract symbolEnd variableEnd) rows
    ⟨true, (indices.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.BuilderReceiverConstraintSelection
end

section
namespace ParserProofs.Runtime.BuilderReceiverSession

structure Input where
  finalized : Bool
  memberExtension : Bool
  classParameters : UInt64

structure Result where
  isOpen : Bool

-- @describe scalar ParserProofs.Runtime.BuilderReceiverSession.run
def run (input : Input) : Result :=
  ⟨BuilderReceiverConstraints.sessionIsOpen input.finalized
    input.memberExtension input.classParameters⟩

end ParserProofs.Runtime.BuilderReceiverSession
end

section
namespace ParserProofs.Runtime.BuilderReceiverVariableReferences

structure ScanInput where
  symbols : Array UInt64
  sessionSymbolCount : UInt64

structure ScanResult where
  referenced : Bool

-- @describe word ParserProofs.Runtime.BuilderReceiverVariableReferences.run
def run (input : ScanInput) : ScanResult :=
  let split := input.sessionSymbolCount.toNat
  ⟨BuilderReceiverConstraints.referencesSession
    (input.symbols.extract 0 split) (input.symbols.extract split input.symbols.size)⟩

end ParserProofs.Runtime.BuilderReceiverVariableReferences
end

end

section

/- Original module: PrimitiveUpperBound. -/

open ParserProofs.PrimitiveUpperBound

namespace ParserProofs.Runtime.PrimitiveUpperBound

structure ScanInput where
  words : Array UInt64
  arithmetic : Bool

structure ScanResult where
  status : UInt8
  identity : UInt64
  nullability : Nullability

private def decodeNullability : UInt64 → Option Nullability
  | 0 => some .nonNull
  | 1 => some .nullable
  | 2 => some .platform
  | _ => none

/- The first word is the node count. Each node has a shape tag followed by its
   fields. Child references are node indices. Variable child lists start with
   their length. Node zero is the root. -/
private def decode (words : Array UInt64) : Option (Array Node) := do
  let count := (← words[0]?).toNat
  if count == 0 || count >= words.size then none
  let readIndex (position : Nat) := do
    let index := (← words[position]?).toNat
    if index < count then some index else none
  let readChildren (position : Nat) := do
    let length := (← words[position]?).toNat
    let stop := position + 1 + length
    if stop > words.size then none
    let mut children := #[]
    for i in [position + 1:stop] do
      children := children.push (← readIndex i)
    return (children, stop)
  let readNode (cursor : Nat) : Option (Node × Nat) := do
    match ← words[cursor]? with
    | 0 => some (.other, cursor + 1)
    | 1 => some (.nonNullAny, cursor + 1)
    | 2 => do
      let identity ← words[cursor + 1]?
      let nullability ← decodeNullability (← words[cursor + 2]?)
      return (.primitive ⟨identity, nullability⟩, cursor + 3)
    | 3 => do
      let (parts, next) ← readChildren (cursor + 1)
      return (.intersection parts, next)
    | 4 => do
      let nullability ← decodeNullability (← words[cursor + 1]?)
      let upper ← readIndex (cursor + 2)
      return (.capture nullability upper, cursor + 3)
    | 5 => do
      let nullability ← decodeNullability (← words[cursor + 1]?)
      let symbol ← words[cursor + 2]?
      let (bounds, next) ← readChildren (cursor + 3)
      return (.parameter nullability symbol bounds, next)
    | _ => none
  let mut graph := #[]
  let mut cursor := 1
  for _ in [:count] do
    let (node, next) ← readNode cursor
    graph := graph.push node
    cursor := next
  if cursor == words.size then some graph else none

-- @describe word ParserProofs.Runtime.PrimitiveUpperBound.run
def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨0, 0, .nonNull⟩
  | some graph =>
    match resolve graph (if input.arithmetic then .arithmetic else .value) with
    | none => ⟨1, 0, .nonNull⟩
    | some value => ⟨2, value.identity, value.nullability⟩

end ParserProofs.Runtime.PrimitiveUpperBound

end

section

/- Original module: ReceiverConstraintComparison. -/

namespace ParserProofs.Runtime.ReceiverConstraintComparison

structure DecisionInput where
  unresolvedBound : UInt8
  actualHead : UInt64
  targetHead : UInt64

structure DecisionResult where
  comparison : UInt8

private def decodeHead (word : UInt64) : Option UInt32 :=
  if word.toNat < 2^32 then some word.toUInt32 else none

-- @describe scalar ParserProofs.Runtime.ReceiverConstraintComparison.run
def run (input : DecisionInput) : DecisionResult :=
  match ReceiverConstraintFeasibility.comparison
    (input.unresolvedBound != 0) (decodeHead input.actualHead) (decodeHead input.targetHead) with
  | .accept => ⟨0⟩
  | .nominal => ⟨1⟩
  | .structural => ⟨2⟩

end ParserProofs.Runtime.ReceiverConstraintComparison

end
