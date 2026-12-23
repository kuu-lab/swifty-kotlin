import ParserProofs.CompoundAssignmentPlanning

namespace ParserProofs.Runtime.BuiltinCompoundAssignment

open ParserProofs.BuiltinCompoundAssignment

structure Input where
  operation : Operation
  lhs : Operand
  rhs : Operand
  rhsApproximated : Bool

structure Result where
  availability : Availability
  invalidCharArithmetic : Bool

-- @describe scalar ParserProofs.Runtime.BuiltinCompoundAssignment.run
def run (input : Input) : Result :=
  ⟨availability input.operation input.lhs input.rhs input.rhsApproximated,
    invalidCharArithmetic input.operation input.lhs input.rhs⟩

end ParserProofs.Runtime.BuiltinCompoundAssignment

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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

-- @describe scalar ParserProofs.Runtime.CompoundScopeCandidate.run
def run (input : Input) : Result :=
  let kind := candidateKind input.kind
  let owner := decodeOwner input.ownerKind
  ⟨encodeRole (scopeRole kind owner (input.hasReceiver != 0) (input.explicitlyImported != 0)),
    if isObjectProperty kind owner then 1 else 0⟩

end ParserProofs.Runtime.CompoundScopeCandidate
end

section
namespace ParserProofs.Runtime.CompoundScopeImport

open ParserProofs.CompoundAssignmentScope

structure Input where
  wildcard : UInt8
  hasAlias : UInt8
  aliasMatches : UInt8
  pathNameMatches : UInt8

structure Result where
  eligible : UInt8

-- @describe scalar ParserProofs.Runtime.CompoundScopeImport.run
def run (input : Input) : Result :=
  ⟨if matchesExplicitImport (input.wildcard != 0) (input.hasAlias != 0)
      (input.aliasMatches != 0) (input.pathNameMatches != 0) then 1 else 0⟩

end ParserProofs.Runtime.CompoundScopeImport
end

section
namespace ParserProofs.Runtime.CompoundScopeReceiver

open ParserProofs.CompoundAssignmentScope

structure Input where
  blocked : UInt8
  nullable : UInt8
  alreadyRemembered : UInt8

structure Result where
  action : UInt8

-- @describe scalar ParserProofs.Runtime.CompoundScopeReceiver.run
def run (input : Input) : Result :=
  ⟨match receiverAction (input.blocked != 0) (input.nullable != 0) (input.alreadyRemembered != 0) with
   | .skip => 0
   | .blocked => 1
   | .rememberNullable => 2
   | .select => 3⟩

end ParserProofs.Runtime.CompoundScopeReceiver
end

section
namespace ParserProofs.Runtime.CompoundScopeTarget

open ParserProofs.CompoundAssignmentScope

structure Input where
  hasImplicit : UInt8
  hasProperty : UInt8
  hasSingleton : UInt8
  dslBlocked : UInt8
  backingField : UInt8

structure Result where
  chosenTarget : UInt8
  diagnostic : UInt8

-- @describe scalar ParserProofs.Runtime.CompoundScopeTarget.run
def run (input : Input) : Result :=
  let chosen := match target (input.hasImplicit != 0) (input.hasProperty != 0) (input.hasSingleton != 0) with
    | .none => 0
    | .implicitProperty => 1
    | .lexicalProperty => 2
    | .singleton => 3
  let diagnostic := match missingDiagnostic (input.dslBlocked != 0) (input.backingField != 0) with
    | .unresolved => 0
    | .dslMarker => 1
    | .backingField => 2
  ⟨chosen, diagnostic⟩

end ParserProofs.Runtime.CompoundScopeTarget
end
