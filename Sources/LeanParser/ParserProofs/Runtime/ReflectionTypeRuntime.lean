import ParserProofs.ReflectionTypePlanning

set_option warningAsError true

section

/- Original module: ArrayClassLiteralFFI. -/

namespace ParserProofs.Runtime.ArrayClassLiteralFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (context : USize) (index : UInt64) (word : UInt64) : IO Unit

structure Input where
  words : Array UInt64

structure Result where
  accepted : UInt64

private def classify (words : List UInt64) : Result :=
  ⟨if ParserProofs.ArrayClassLiteral.accepts words then 1 else 0⟩

-- @describe word ParserProofs.Runtime.ArrayClassLiteralFFI.run
def run (input : Input) : Result :=
  classify input.words.toList

@[export kswiftk_lean_array_class_literal_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let mut words : List UInt64 := []
  for i in [0:inputCount.toNat] do
    words := readWord context (UInt64.ofNat (inputCount.toNat - 1 - i)) :: words
  writeWord context 0 (classify words).accepted
  return 1

end ParserProofs.Runtime.ArrayClassLiteralFFI

end

section

/- Original module: KTypeEnclosingArgumentOrder. -/

/-
Record-shaped KType enclosing argument order plan for the generated word
binding. Input: the per-owner type parameter counts walking the enclosing
owners from the innermost outward, then the flattened enclosing type argument
count. Output: the storage positions in reflection order — one per storage
element, all in bounds and pairwise distinct by `indexPlan_perm`,
`indexPlan_length`, `indexPlan_mem_lt`, and `indexPlan_nodup`.
-/

namespace ParserProofs.Runtime.KTypeEnclosingArgumentOrder

open ParserProofs.KTypeEnclosingArgumentOrder

structure PlanInput where
  ownerArities : Array UInt64
  enclosingArgumentCount : UInt64

structure PlanResult where
  order : Array UInt64

-- @describe word ParserProofs.Runtime.KTypeEnclosingArgumentOrder.run
def run (input : PlanInput) : PlanResult :=
  let arities := input.ownerArities.toList.map UInt64.toNat
  let plan := indexPlan arities input.enclosingArgumentCount.toNat
  ⟨(plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.KTypeEnclosingArgumentOrder

end

section

/- Original module: LocalKClassCastName. -/

namespace ParserProofs.Runtime.LocalKClassCastName

open ParserProofs.LocalKClassCastName

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

private def declaration (words : Array UInt64) (offset : Nat) : Declaration :=
  let signed := fun index => words[offset + index]!.toInt64.toInt
  ⟨signed 0, signed 1, ⟨signed 2, signed 3, signed 4⟩,
    words[offset + 5]! != 0, words[offset + 6]! != 0⟩

private def readText (words : Array UInt64) (start : Nat) : Option (String × Nat) := do
  let length := (← words[start]?).toNat
  let finish := start + 1 + length
  if finish > words.size then none
  else
    let mut bytes := ByteArray.empty
    for index in [start + 1:finish] do
      let word := words[index]!
      if word > 255 then return ← none
      bytes := bytes.push word.toUInt8
    return (← String.fromUTF8? bytes, finish)

private def readName (words : Array UInt64) : Option (Option String) := do
  let ordinal := (← words[1]?).toNat
  let count := (← words[2]?).toNat
  if count > words.size - 3 then return ← none
  let mut offset := 3
  let mut components := []
  for _ in [:count] do
    let (component, next) ← readText words offset
    components := component :: components
    offset := next
  let (name, finish) ← readText words offset
  if finish != words.size then return ← none
  return render components.reverse name ordinal

-- @describe word ParserProofs.Runtime.LocalKClassCastName.run
def run (input : Input) : Result := Id.run do
  let words := input.words
  match (words[0]? : Option UInt64) with
  | some 0 =>
    if words.size < 8 || (words.size - 8) % 7 != 0 then return ⟨#[2]⟩
    let mut declarations := []
    for index in [:((words.size - 8) / 7)] do
      declarations := declaration words (8 + index * 7) :: declarations
    match plan (declaration words 1) declarations.reverse with
    | none => return ⟨#[1]⟩
    | some (owner, ordinal) => return ⟨#[0, owner.toInt64.toUInt64, UInt64.ofNat ordinal]⟩
  | some 1 =>
    match readName words with
    | none => return ⟨#[2]⟩
    | some none => return ⟨#[1]⟩
    | some (some name) =>
      return ⟨name.toUTF8.data.foldl (fun output byte => output.push byte.toUInt64) #[0]⟩
  | _ => return ⟨#[2]⟩

end ParserProofs.Runtime.LocalKClassCastName

end

section

/- Original module: KClassMemberCall. -/

namespace ParserProofs.Runtime.KClassMemberCall

open ParserProofs.KClassMemberCall

structure Input where
  receiver : UInt8
  member : UInt8
  argumentCount : UInt8
  projection : UInt8
  receiverNonNull : UInt8

structure Result where
  action : UInt8
  argumentType : UInt8

private def decodeReceiver : UInt8 → Option Receiver
  | 0 => some .classLiteral
  | 1 => some .value
  | _ => none

private def decodeMember : UInt8 → Option Member
  | 0 => some .other
  | 1 => some .java
  | 2 => some .js
  | 3 => some .javaClass
  | 4 => some .properties
  | 5 => some .objectInstance
  | 6 => some .sealedSubclasses
  | 7 => some .constructors
  | 8 => some .isInstance
  | _ => none

private def decodeProjection : UInt8 → Option Projection
  | 0 => some .invariant
  | 1 => some .out
  | 2 => some .contravariant
  | 3 => some .star
  | 4 => some .unknown
  | _ => none

private def decodeFlag : UInt8 → Option Bool
  | 0 => some false
  | 1 => some true
  | _ => none

private def actionTag : Action → UInt8
  | .ordinary => 0
  | .java => 1
  | .js => 2
  | .javaClass => 3
  | .properties => 4
  | .objectInstance => 5
  | .sealedSubclasses => 6
  | .constructors => 7
  | .isInstance => 8

private def argumentTypeTag : ArgumentType → UInt8
  | .receiverArgument => 0
  | .any => 1

-- @describe scalar ParserProofs.Runtime.KClassMemberCall.run
def run (input : Input) : Result :=
  match decodeReceiver input.receiver, decodeMember input.member,
      decodeProjection input.projection, decodeFlag input.receiverNonNull with
  | some receiver, some member, some projection, some receiverNonNull =>
      let result := plan receiver member input.argumentCount receiverNonNull projection
      ⟨actionTag result.action, argumentTypeTag result.argumentType⟩
  | _, _, _, _ => ⟨255, 255⟩

end ParserProofs.Runtime.KClassMemberCall

end
