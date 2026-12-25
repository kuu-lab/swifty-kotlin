import ParserProofs.OverloadResolutionPlans

set_option warningAsError true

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
