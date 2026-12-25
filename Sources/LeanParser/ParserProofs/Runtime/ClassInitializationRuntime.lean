import ParserProofs.ClassInitializationAndFlowPlans

set_option warningAsError true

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
