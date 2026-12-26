import ParserProofs.ClassInitializationAndFlowPlans
import Std.Data.HashSet.Basic

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
section

/- Original module: ClassBodyInitOrder. -/

namespace ParserProofs.Runtime.ClassBodyInitOrder

open ParserProofs.ClassBodyInitOrder

structure ScanInput where
  kinds : ByteArray
  constructorPropertyCount : UInt64

structure ScanResult where
  words : Array UInt64

private def decodeKind : UInt8 → MemberKind
  | 1 => .property
  | 2 => .initBlock
  | _ => .ignored

-- @describe word ParserProofs.Runtime.ClassBodyInitOrder.run
def run (input : ScanInput) : ScanResult :=
  let entries := plan (input.kinds.toList.map decodeKind) input.constructorPropertyCount.toNat
  ⟨entries.foldl (fun words entry => match entry with
    | .property index => (words.push 1).push index.toUInt64
    | .initBlock index => (words.push 2).push index.toUInt64) #[]⟩

end ParserProofs.Runtime.ClassBodyInitOrder

end

section

/- Original module: CompanionConstructorInitialization. -/

namespace ParserProofs.Runtime.CompanionConstructorInitialization

structure Input where
  inlineArguments : Array UInt64
  explicitCompanion : UInt32
  blockCompanion : UInt32

structure Result where
  companion : UInt32
  afterArguments : Bool

private def absentSymbol : UInt32 := 0xffffffff

private def candidate (symbol : UInt32) : Option UInt32 :=
  if symbol == absentSymbol then none else some symbol

-- @describe word ParserProofs.Runtime.CompanionConstructorInitialization.run
def run (input : Input) : Result :=
  match ParserProofs.CompanionConstructorInitialization.plan
      (candidate input.explicitCompanion) (candidate input.blockCompanion) input.inlineArguments with
  | none => ⟨absentSymbol, false⟩
  | some guardPlan => ⟨guardPlan.companion, guardPlan.afterArguments⟩

end ParserProofs.Runtime.CompanionConstructorInitialization

end

section

/- Original module: KIRDefaultFieldInitializer. -/

namespace ParserProofs.Runtime.KIRDefaultFieldInitializer

open ParserProofs.KIRDefaultFieldInitializer

structure Input where
  field : FieldKind
  nullability : Nullability
  literal : LiteralKind
  bits : UInt64

structure Result where
  shouldOmit : Bool

-- @describe scalar ParserProofs.Runtime.KIRDefaultFieldInitializer.run
def run (input : Input) : Result :=
  ⟨isDefaultValue input.field input.nullability input.literal input.bits⟩

end ParserProofs.Runtime.KIRDefaultFieldInitializer

end

section

/- Original module: SupertypeCompanionInit. -/

namespace ParserProofs.Runtime.SupertypeCompanionInit

open ParserProofs.SupertypeCompanionInit

structure ScanInput where
  words : Array UInt64
  anyIndex : UInt64
  nodeCount : UInt64

structure ScanResult where
  valid : UInt8
  order : Array UInt64

private def decode (input : ScanInput) : Option Graph := do
  let count := input.nodeCount.toNat
  guard (count ≤ input.words.size / 4)
  let mut graph := #[]
  let mut cursor := 0
  for _ in [:count] do
    guard (cursor + 4 ≤ input.words.size)
    let kind ← match input.words[cursor]! with
      | 0 => some Kind.other
      | 1 => some Kind.classLike
      | 2 => some Kind.interface
      | _ => none
    let companion := input.words[cursor + 1]!
    let memberCount := input.words[cursor + 2]!.toNat
    let supertypeCount := input.words[cursor + 3]!.toNat
    let memberStart := cursor + 4
    let supertypeStart := memberStart + memberCount
    cursor := supertypeStart + supertypeCount
    guard (cursor ≤ input.words.size && companion ≤ 1)
    let members := input.words.extract memberStart supertypeStart
    let supertypes := input.words.extract supertypeStart cursor
    guard (members.all (· ≤ 1) && supertypes.all (·.toNat < count))
    graph := graph.push ⟨kind, companion == 1, members.toList.map (· == 1),
      supertypes.toList.map UInt64.toNat⟩
  guard (cursor == input.words.size)
  return graph

-- @describe word ParserProofs.Runtime.SupertypeCompanionInit.run
def run (input : ScanInput) : ScanResult :=
  match decode input with
  | none => ⟨0, #[]⟩
  | some graph => ⟨1, ((plan graph input.anyIndex.toNat).map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.SupertypeCompanionInit

end
end

section
namespace ParserProofs.Runtime.InitializationFlow

open ParserProofs.InitializationFlow Std

structure ScanInput where
  words : Array UInt64
  catchEntry : Bool

structure ScanResult where
  valid : Bool
  states : Array UInt64

-- Input: left path count, followed by left then right records of
-- (exit key, possible block count, definite block count, possible blocks, definite blocks).
-- Each block is (symbol ID divided by 64, bit mask). Output states follow right input order
-- and omit the exit keys. Catch mode emits one state using the entry's definite fields.
private def readFields (words : Array UInt64) (start count : Nat) : Fields := Id.run do
  let mut fields : Fields := ∅
  for i in [0:count] do
    let offset := start + i * 2
    let mask := words.getD (offset + 1) 0
    if mask != 0 then
      fields := fields.insert (words.getD offset 0) mask
  return fields

private def readPath (words : Array UInt64) (start : Nat) : Option (UInt64 × State × Nat) := do
  let exit ← words[start]?
  let possibleCount ← words[start + 1]?
  let definiteCount ← words[start + 2]?
  let possibleStart := start + 3
  let definiteStart := possibleStart + 2 * possibleCount.toNat
  let stop := definiteStart + 2 * definiteCount.toNat
  if stop > words.size then
    none
  else
    some (exit, ⟨readFields words possibleStart possibleCount.toNat,
                readFields words definiteStart definiteCount.toNat⟩, stop)

private def writeState (words : Array UInt64) (state : State) : Array UInt64 :=
  let header := (words.push state.possible.size.toUInt64).push state.definite.size.toUInt64
  let possible := state.possible.fold (init := header) fun acc block mask => (acc.push block).push mask
  state.definite.fold (init := possible) fun acc block mask => (acc.push block).push mask

private def mergePaths (words : Array UInt64) (catchEntry : Bool) : Option (Array UInt64) := do
  let count ← words[0]?
  if count.toNat > (words.size - 1) / 3 then
    return ← none
  let mut left : Paths := ∅
  let mut offset := 1
  for _ in [0:count.toNat] do
    let (exit, state, next) ← readPath words offset
    left := left.insert exit state
    offset := next
  let mut result := #[]
  let entry ← if catchEntry then left[(0 : UInt64)]? else some ⟨∅, ∅⟩
  let mut caught := entry.possible
  let mut seen : HashSet UInt64 := ∅
  -- Every record consumes at least three words, including records for empty states.
  for _ in [0:(words.size - offset) / 3] do
    if offset == words.size then
      break
    let (exit, state, next) ← readPath words offset
    if catchEntry then
      caught := joinPossible caught state.possible
    else
      if seen.contains exit then
        return ← none
      seen := seen.insert exit
      result := writeState result (joinAt left exit state)
    offset := next
  if offset != words.size then
    none
  else
    some (if catchEntry then writeState #[] ⟨caught, entry.definite⟩ else result)

-- @describe word ParserProofs.Runtime.InitializationFlow.run
def run (input : ScanInput) : ScanResult :=
  match mergePaths input.words input.catchEntry with
  | some states => ⟨true, states⟩
  | none => ⟨false, #[]⟩

end ParserProofs.Runtime.InitializationFlow
end
