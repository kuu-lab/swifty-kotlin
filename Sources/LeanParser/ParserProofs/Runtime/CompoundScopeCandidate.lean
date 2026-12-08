import ParserProofs.CompoundAssignmentScope

namespace ParserProofs.Runtime.CompoundScopeCandidate

open ParserProofs.CompoundAssignmentScope

structure Input where
  kind : UInt8
  ownerKind : UInt8
  hasReceiver : UInt8
  explicitlyImported : UInt8

structure Result where
  role : UInt8
  objectProperty : UInt8

private def candidateKind : UInt8 → CandidateKind
  | 1 => .property
  | 2 => .singleton
  | _ => .other

private def decodeOwner : UInt8 → OwnerKind
  | 0 => .missing
  | 1 => .package
  | 2 => .singleton
  | 3 => .nominal
  | _ => .other

private def encodeRole : ScopeRole → UInt8
  | .excluded => 0
  | .shadows => 1
  | .property => 2
  | .singleton => 3

-- @describe scalar
def run (input : Input) : Result :=
  let kind := candidateKind input.kind
  let owner := decodeOwner input.ownerKind
  ⟨encodeRole (scopeRole kind owner (input.hasReceiver != 0) (input.explicitlyImported != 0)),
    if isObjectProperty kind owner then 1 else 0⟩

end ParserProofs.Runtime.CompoundScopeCandidate
