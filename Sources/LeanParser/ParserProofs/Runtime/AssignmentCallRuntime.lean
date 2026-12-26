import ParserProofs.AssignmentCallPlans
import ParserProofs.Runtime.CoroutineGCRuntime

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section

/- Original module: CompoundAssignmentPlanningRuntime. -/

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

end

section

/- Original module: IncrementDecrementCallToDesugaring. -/


section
namespace ParserProofs.Runtime.IncrementDecrementCall

open ParserProofs.IncrementDecrementCall

structure Input where
  hasDispatchReceiver : Bool
  hasOmittedDefaults : Bool
  hasExternalCallee : Bool
  hasExternalStub : Bool

structure Result where
  usesDefaultStub : Bool
  virtualUsesDispatchReceiver : Bool
  argumentGroupCount : UInt64
  words : Array UInt64

private def argumentCode : ArgumentGroup → UInt64
  | .captures => 0
  | .dispatchReceiver => 1
  | .target => 2
  | .context => 3
  | .normalized => 4
  | .reified => 5
  | .defaultMasks => 6

private def dispatchCode : Dispatch → UInt64
  | .runtimeCollection => 0
  | .virtual => 1
  | .direct => 2

-- @describe word ParserProofs.Runtime.IncrementDecrementCall.run
def run (input : Input) : Result :=
  let result := plan input.hasDispatchReceiver input.hasOmittedDefaults input.hasExternalCallee input.hasExternalStub
  { usesDefaultStub := result.usesDefaultStub
    virtualUsesDispatchReceiver := result.virtualUsesDispatchReceiver
    argumentGroupCount := result.arguments.length.toUInt64
    words := (result.arguments.map argumentCode ++ result.ordinaryDispatches.map dispatchCode).toArray }

end ParserProofs.Runtime.IncrementDecrementCall
end

section
namespace ParserProofs.Runtime.IncrementDecrementDesugaring

open ParserProofs.IncrementDecrementDesugaring

structure Input where
  components : Array UInt64
  target : Target
  isPrefix : Bool

structure Result where
  order : EvaluationOrder
  captures : Array UInt64

def decodeComponent : UInt64 → Component
  | 0 => .name
  | 1 => .thisReference
  | 2 => .integerLiteral
  | _ => .expression

-- @describe word ParserProofs.Runtime.IncrementDecrementDesugaring.run
def run (input : Input) : Result :=
  let result := plan input.target input.isPrefix (input.components.toList.map decodeComponent)
  ⟨result.order, (result.captures.map fun capture => if capture then 1 else 0).toArray⟩

end ParserProofs.Runtime.IncrementDecrementDesugaring
end

end

section
namespace ParserProofs.Runtime.AssignmentOverloadEligibility

open ParserProofs.AssignmentOverloadEligibility (hasReachableMark)

structure Input where
  graphWords : Array UInt64

structure Result where
  valid : Bool
  eligible : Bool

-- @describe word ParserProofs.Runtime.AssignmentOverloadEligibility.run
def run (input : Input) : Result :=
  match CoroutineReachabilityScan.decodeGraph input.graphWords with
  | none => ⟨false, false⟩
  | some graph => ⟨true, hasReachableMark graph⟩

end ParserProofs.Runtime.AssignmentOverloadEligibility

namespace ParserProofs.Runtime.AssignmentOverloadGate

open ParserProofs.AssignmentOverloadEligibility (Gate checkProperty)

structure Input where
  markedProperties : Array UInt64
  targetProperty : Option UInt64
  hasMarkedTypes : Bool

structure Result where
  gate : Gate

-- @describe word ParserProofs.Runtime.AssignmentOverloadGate.run
def run (input : Input) : Result :=
  match input.targetProperty with
  | some prop => ⟨checkProperty input.markedProperties prop input.hasMarkedTypes⟩
  | none => ⟨if input.hasMarkedTypes then .needsGraph else .reject⟩

end ParserProofs.Runtime.AssignmentOverloadGate
end
