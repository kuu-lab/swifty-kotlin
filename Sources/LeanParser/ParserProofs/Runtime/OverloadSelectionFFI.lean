import SemaProofs.OverloadResolutionPlans

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
section

/- Original module: LambdaReturnTypeProbe. -/

namespace ParserProofs.Runtime.LambdaReturnTypeProbe

structure Input where
  viableCount : UInt64
  literalCount : UInt64
  literalIsInputOnly : UInt8
  allExternal : UInt8
  annotated : UInt8

structure Result where
  action : UInt8

-- @describe scalar ParserProofs.Runtime.LambdaReturnTypeProbe.run
def run (input : Input) : Result :=
  match LambdaReturnTypeOverload.afterProbe input.viableCount.toNat input.literalCount.toNat
    (input.literalIsInputOnly != 0) (input.allExternal != 0) (input.annotated != 0) with
  | .resolveOriginal => ⟨0⟩
  | .resolveViableContextually => ⟨1⟩
  | .ambiguous => ⟨2⟩
  | .refine => ⟨3⟩

end ParserProofs.Runtime.LambdaReturnTypeProbe

end

section

/- Original module: LambdaReturnTypeRefinement. -/

namespace ParserProofs.Runtime.LambdaReturnTypeRefinement

structure Input where
  mappedReturns : ByteArray
  hasFunctionArgument : Bool

structure Result where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.LambdaReturnTypeRefinement.run
def run (input : Input) : Result :=
  let mappedReturns := input.mappedReturns.toList.map fun value =>
    if value == 0 then none else some (value == 2)
  match LambdaReturnTypeOverload.refine input.hasFunctionArgument mappedReturns with
  | .resolveOriginal => ⟨#[0]⟩
  | .resolveCandidate index => ⟨#[1, UInt64.ofNat index]⟩
  | .ambiguous indices => ⟨#[2] ++ (indices.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.LambdaReturnTypeRefinement

end

section

/- Original module: LambdaReturnTypeStart. -/

namespace ParserProofs.Runtime.LambdaReturnTypeStart

structure Input where
  blocked : UInt8
  annotated : UInt8
  unresolvedImplicitParameter : UInt8
  inputOnly : UInt8
  functionParameterCount : UInt64
  functionArgumentCount : UInt64

structure Result where
  action : UInt8

-- @describe scalar ParserProofs.Runtime.LambdaReturnTypeStart.run
def run (input : Input) : Result :=
  match LambdaReturnTypeOverload.start (input.blocked != 0) (input.annotated != 0)
    (input.unresolvedImplicitParameter != 0) (input.inputOnly != 0)
    input.functionParameterCount.toNat input.functionArgumentCount.toNat with
  | .resolveContextually => ⟨0⟩
  | .ambiguous => ⟨1⟩
  | .probe => ⟨2⟩

end ParserProofs.Runtime.LambdaReturnTypeStart

end
end

section
namespace ParserProofs.Runtime.OnlyInputTypes

open ParserProofs.OnlyInputTypes

structure ScanInput where
  words : Array UInt64
  requiredCount : UInt64

structure ScanResult where
  valid : Bool
  accepted : Bool

/-- Required variable/type ID pairs precede the constraint operand pairs.
    Operand bit 32 tags a variable, while the low 32 bits carry its ID. -/
-- @describe word ParserProofs.Runtime.OnlyInputTypes.run
def run (input : ScanInput) : ScanResult := Id.run do
  let count := input.requiredCount.toNat
  let size := input.words.size
  if size % 2 != 0 || count > size / 2 then return ⟨false, false⟩
  let word index := input.words.getD index 0
  let operand index :=
    let raw := word index
    if raw >>> 32 == 1 then Operand.variable raw.toUInt32 else Operand.type raw.toUInt32
  let required := (List.range count).map fun i => ((word (2 * i)).toUInt32, (word (2 * i + 1)).toUInt32)
  let constraints := (List.range (size / 2 - count)).map fun i =>
    let offset := 2 * (count + i)
    (operand offset, operand (offset + 1))
  return ⟨true, satisfies required constraints⟩

end ParserProofs.Runtime.OnlyInputTypes
end

section
namespace ParserProofs.Runtime.OverloadSelectionFFI

open ParserProofs.OverloadSelection

@[extern "kswiftk_lean_overload_selection_query"]
opaque query (context : USize) (kind : UInt8) (left right position : USize) : UInt64

private def parameterKind (word : UInt64) : ParameterKind :=
  match word &&& 3 with
  | 1 => .typeParameter
  | 2 => .function
  | _ => .other

private def compare (context argumentCount : USize) (left right : Nat) : Bool :=
  let probe := fun kind position => query context kind (USize.ofNat left) (USize.ofNat right) position
  atLeastAsSpecific {
    adaptation := fun _ =>
      match probe 1 0 with
      | 1 => some true
      | 2 => some false
      | _ => none
    strictlyBetterParameters := fun _ => probe 5 0 != 0
    equivalentParameters := fun _ => probe 4 0 != 0
    equivalentParameterTieBreak := fun _ => probe 6 0 != 0
    declaredParameters := fun _ =>
      parameterPreference (probe 7 0).toNat fun position =>
        let word := probe 8 (USize.ofNat position)
        declaredParameterPreference (word &&& 16 != 0) (parameterKind word) (parameterKind (word >>> 2))
    functionArguments := fun _ =>
      parameterPreference argumentCount.toNat fun position =>
        let word := probe 9 (USize.ofNat position)
        functionArgumentPreference (parameterKind word) (parameterKind (word >>> 2))
  }

@[export kswiftk_lean_overload_selection_compute]
def compute (context candidateCount argumentCount : USize) : UInt64 :=
  let candidates := (List.range candidateCount.toNat).map fun index =>
    let word := query context 0 (USize.ofNat index) 0 0
    { index, symbol := (word >>> 2).toUInt32,
      lowPriority := word &&& 1 != 0, synthetic := word &&& 2 != 0 : Candidate }
  let test := fun kind left right =>
    query context kind (USize.ofNat left) (USize.ofNat right) 0 != 0
  match select {
    atLeastAsSpecific := fun left right => compare context argumentCount left.index right.index
    naturallySatisfied := fun candidate => test 2 candidate.index 0
    collapsibleMember := fun candidate => test 3 candidate.index 0
    equivalentParameters := fun left right => test 4 left.index right.index
  } candidates with
  | .noCandidates => 0
  | .ambiguous => 1
  | .winner candidate => UInt64.ofNat (candidate.index + 2)

end ParserProofs.Runtime.OverloadSelectionFFI
end
