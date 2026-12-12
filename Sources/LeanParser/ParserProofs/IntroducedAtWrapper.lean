import Init.Omega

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
