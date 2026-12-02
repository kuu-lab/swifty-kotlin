import ParserProofs.OverloadSelection

set_option warningAsError true

namespace ParserProofs.Runtime.OverloadSelectionFFI

open ParserProofs.OverloadSelection

@[extern "kswiftk_lean_overload_selection_query"]
opaque query (context : USize) (kind : UInt8) (left right : USize) : UInt64

@[export kswiftk_lean_overload_selection_compute]
def compute (context candidateCount : USize) : UInt64 :=
  let candidates := (List.range candidateCount.toNat).map fun index =>
    let word := query context 0 (USize.ofNat index) 0
    { index, symbol := (word >>> 2).toUInt32,
      lowPriority := word &&& 1 != 0, synthetic := word &&& 2 != 0 : Candidate }
  let test := fun kind left right =>
    query context kind (USize.ofNat left) (USize.ofNat right) != 0
  match select {
    atLeastAsSpecific := fun left right => test 1 left.index right.index
    naturallySatisfied := fun candidate => test 2 candidate.index 0
    collapsibleMember := fun candidate => test 3 candidate.index 0
    equivalentParameters := fun left right => test 4 left.index right.index
  } candidates with
  | .noCandidates => 0
  | .ambiguous => 1
  | .winner candidate => UInt64.ofNat (candidate.index + 2)

end ParserProofs.Runtime.OverloadSelectionFFI
