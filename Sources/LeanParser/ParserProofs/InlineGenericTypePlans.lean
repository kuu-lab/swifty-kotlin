import Init.Omega
import Std.Data.HashSet.Basic
import Std.Data.HashSet

section

/- Original module: ReifiedTypePlans. -/

/- Original module: ReifiedCallArguments. -/

namespace ParserProofs.ReifiedCallArguments

structure Intersection where
  partCount : Nat
  anyCount : Nat
  uncapturedParameterCount : Nat

structure Argument where
  containsCapture : Bool
  intersection : Option Intersection

structure Parameter where
  isReified : Bool
  argument : Option Argument

inductive Diagnostic where
  | capture
  | intersection
  deriving DecidableEq

def diagnose (isKotlinArrayOf : Bool) (index : Nat) (parameter : Parameter) : Option Diagnostic := do
  if !(parameter.isReified || (isKotlinArrayOf && index == 0)) then
    none
  else
    let argument ← parameter.argument
    if argument.containsCapture then
      some .capture
    else
      let parts ← argument.intersection
      if parts.partCount == 2 && parts.anyCount == 1 && parts.uncapturedParameterCount == 1 then
        none
      else
        some .intersection

def plan (isKotlinArrayOf : Bool) (parameters : List Parameter) : List (Option Diagnostic) :=
  parameters.zipIdx.map fun (parameter, index) => diagnose isKotlinArrayOf index parameter

theorem capture_first (isKotlinArrayOf : Bool) (index : Nat) (parts : Option Intersection) :
    diagnose isKotlinArrayOf index ⟨true, some ⟨true, parts⟩⟩ = some .capture := by
  simp [diagnose]

theorem accepts_definitely_non_null (isKotlinArrayOf : Bool) (index : Nat) :
    diagnose isKotlinArrayOf index ⟨true, some ⟨false, some ⟨2, 1, 1⟩⟩⟩ = none := by
  rfl

theorem ignores_missing_argument (isKotlinArrayOf : Bool) (index : Nat) :
    diagnose isKotlinArrayOf index ⟨true, none⟩ = none := by
  simp [diagnose]

end ParserProofs.ReifiedCallArguments

/- Original module: ReifiedTypeTokenCapture. -/

namespace ParserProofs.ReifiedTypeTokenCapture

inductive TypeShape where
  | other
  | typeParameter
  | classType
  | functionType
  | kClassType
  | intersection
  deriving DecidableEq

inductive EdgeShape where
  | invariant
  | out
  | in
  | star
  | contextReceiver
  | receiver
  | parameter
  | result
  | kClassArgument
  | intersectionMember
  deriving DecidableEq

structure TypeEdge where
  shape : EdgeShape
  target : Option Nat
  deriving DecidableEq

structure TypeNode where
  shape : TypeShape
  symbol : UInt32
  reified : Bool
  edges : Array TypeEdge
  deriving DecidableEq

private structure WalkState where
  visited : Std.HashSet Nat
  seenSymbols : Std.HashSet UInt32
  reversedSymbols : List UInt32

private def traversedChildren (node : TypeNode) : List Nat :=
  let targets := node.edges.toList.filterMap fun edge => edge.target
  match node.shape with
  | .other | .typeParameter => []
  | .classType =>
    node.edges.toList.filterMap fun edge =>
      match edge.shape, edge.target with
      | .invariant, some target
      | .out, some target
      | .in, some target => some target
      | _, _ => none
  | .functionType => targets
  | .kClassType => targets
  | .intersection => targets

private def visit (nodes : Array TypeNode) : List Nat → WalkState → Nat → WalkState
  | _, state, 0 => state
  | [], state, _ + 1 => state
  | index :: pending, state, fuel + 1 =>
    if state.visited.contains index then
      visit nodes pending state fuel
    else
      match nodes[index]? with
      | none => visit nodes pending state fuel
      | some node =>
        let visited := state.visited.insert index
        let (seenSymbols, reversedSymbols) :=
          match node.shape with
          | .typeParameter =>
            if node.reified && !state.seenSymbols.contains node.symbol then
              (state.seenSymbols.insert node.symbol, node.symbol :: state.reversedSymbols)
            else
              (state.seenSymbols, state.reversedSymbols)
          | _ => (state.seenSymbols, state.reversedSymbols)
        let nextState : WalkState := { visited, seenSymbols, reversedSymbols }
        visit nodes (traversedChildren node ++ pending) nextState fuel

def collect (nodes : Array TypeNode) (roots : List Nat) : Array UInt32 :=
  let fuel := roots.length + nodes.foldl (fun total node => total + node.edges.size) 0
  let initial : WalkState := { visited := {}, seenSymbols := {}, reversedSymbols := [] }
  (visit nodes roots initial fuel).reversedSymbols.reverse.toArray

end ParserProofs.ReifiedTypeTokenCapture

end

section

/- Original module: InlineTypeSubstitution. -/

namespace ParserProofs.InlineTypeSubstitution

inductive Shape where
  | other
  | variable (index : Nat)
  | nominal (symbol : UInt64) (arguments : List (Option Nat))
  | function (receiver : Option Nat) (parameters : List Nat) (result : Nat)
  | kClass (argument : Nat)
  | normalizedActual (shape : Nat)

private def projectedPairs (expected actual : List (Option Nat)) : List (Nat × Nat) :=
  (expected.zip actual).filterMap fun (lhs, rhs) => do
    return (← lhs, ← rhs)

private def functionPairs (expectedReceiver actualReceiver : Option Nat)
    (expectedParams actualParams : List Nat) (expectedResult actualResult : Nat) :
    List (Nat × Nat) :=
  projectedPairs [expectedReceiver] [actualReceiver] ++
    expectedParams.zip actualParams ++ [(expectedResult, actualResult)]

private def firstBinding (existing : Option Nat) (actual : Nat) : Option Nat :=
  existing.or (some actual)

def collect (shapes : Array Shape) (roots : List (Nat × Nat))
    (variableCount : Nat) : Array (Option Nat) := Id.run do
  let mut bindings := Array.replicate variableCount none
  let mut pending := roots
  let mut visited : Std.HashSet (Nat × Nat) := {}
  while !pending.isEmpty do
    let pair :: rest := pending | break
    pending := rest
    if visited.contains pair then continue
    visited := visited.insert pair
    let (expected, actual) := pair
    if let .variable slot := shapes.getD expected .other then
      bindings := bindings.set! slot (firstBinding (bindings[slot]?.join) actual)
      continue
    let actualShape := match shapes.getD actual .other with
      | .normalizedActual shape => shapes.getD shape .other
      | shape => shape
    let children := match shapes.getD expected .other, actualShape with
      | .nominal expectedSymbol expectedArgs, .nominal actualSymbol actualArgs =>
        if expectedSymbol == actualSymbol then projectedPairs expectedArgs actualArgs else []
      | .function expectedReceiver expectedParams expectedResult,
        .function actualReceiver actualParams actualResult =>
        functionPairs expectedReceiver actualReceiver expectedParams actualParams expectedResult actualResult
      | .kClass expectedArgument, .kClass actualArgument => [(expectedArgument, actualArgument)]
      | _, _ => []
    pending := children ++ pending
  return bindings

theorem first_binding_wins (first later : Nat) :
    firstBinding (some first) later = some first := rfl

theorem star_skips_its_position (expected actual : List (Option Nat)) (argument : Option Nat) :
    projectedPairs (none :: expected) (argument :: actual) = projectedPairs expected actual := rfl

theorem receiver_precedes_parameters_and_result
    (expectedReceiver actualReceiver : Nat) (expectedParams actualParams : List Nat)
    (expectedResult actualResult : Nat) :
    functionPairs (some expectedReceiver) (some actualReceiver)
      expectedParams actualParams expectedResult actualResult =
      (expectedReceiver, actualReceiver) :: (expectedParams.zip actualParams ++ [(expectedResult, actualResult)]) := rfl

end ParserProofs.InlineTypeSubstitution

end

section

/- Original module: IntroducedAtWrapper. -/

set_option warningAsError true

namespace ParserProofs.IntroducedAtWrapper

structure Layout where
  prefixCount : Nat
  valueEnd : Nat
  deriving Repr, DecidableEq

def tokenCount (reifiedCount : Nat) (isInline : Bool) : Nat :=
  if isInline then reifiedCount * 2 else 0

def layout (parameterCount valueCount reifiedCount : Nat) (isInline : Bool) : Option Layout :=
  let tokens := tokenCount reifiedCount isInline
  if valueCount + tokens ≤ parameterCount then
    some ⟨parameterCount - tokens - valueCount, parameterCount - tokens⟩
  else
    none

structure Metadata where
  defaults : Array Bool
  varargs : Array Bool
  nonLocalReturns : Array Bool
  unsafeVarianceCount : Nat

structure ParameterMetadata where
  hasDefault : Bool
  isVararg : Bool
  allowsNonLocalReturn : Bool
  hasUnsafeVarianceEntry : Bool
  deriving Repr, DecidableEq

def projectParameter (metadata : Metadata) (preservesDefaults : Bool)
    (sourceIndex : Nat) : ParameterMetadata :=
  ⟨preservesDefaults && metadata.defaults.getD sourceIndex false,
   metadata.varargs.getD sourceIndex false,
   metadata.nonLocalReturns.getD sourceIndex false,
   sourceIndex < metadata.unsafeVarianceCount⟩

def project (metadata : Metadata) (preservesDefaults : Bool)
    (retainedIndices : Array Nat) : Array ParameterMetadata :=
  retainedIndices.map (projectParameter metadata preservesDefaults)

theorem layout_covers_parameters {parameterCount valueCount reifiedCount : Nat}
    {isInline : Bool} {result : Layout}
    (h : layout parameterCount valueCount reifiedCount isInline = some result) :
    result.prefixCount + valueCount = result.valueEnd ∧
      result.valueEnd + tokenCount reifiedCount isInline = parameterCount := by
  by_cases fits : valueCount + tokenCount reifiedCount isInline ≤ parameterCount
  · simp [layout, fits] at h
    subst result
    dsimp
    omega
  · simp [layout, fits] at h

theorem non_preserving_wrappers_drop_defaults
    (metadata : Metadata) (sourceIndex : Nat) :
    (projectParameter metadata false sourceIndex).hasDefault = false := rfl

theorem projected_metadata_keeps_wrapper_arity
    (metadata : Metadata) (preservesDefaults : Bool) (retainedIndices : Array Nat) :
    (project metadata preservesDefaults retainedIndices).size = retainedIndices.size := by
  simp [project]

theorem mixed_metadata_lengths_follow_retained_indices :
    project ⟨#[true, true], #[false, false, true, false, true], #[false, false, true], 1⟩
      true #[0, 2, 3] =
      #[⟨true, false, false, true⟩, ⟨false, true, true, false⟩, ⟨false, false, false, false⟩] := by
  decide +kernel

end ParserProofs.IntroducedAtWrapper

end
