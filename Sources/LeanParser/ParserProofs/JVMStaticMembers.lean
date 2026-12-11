set_option warningAsError true

namespace ParserProofs.JVMStaticMembers

/-- Kotlin modifier bits used by the Swift AST representation. -/
def modifierPrivateBit : Nat := 1 <<< 2
def modifierProtectedBit : Nat := 1 <<< 3

/-- JVM access flag bits relevant to companion `@JvmStatic` bridges. -/
def publicAccessBit : Nat := 0x0001
def privateAccessBit : Nat := 0x0002
def protectedAccessBit : Nat := 0x0004
def staticAccessBit : Nat := 0x0008
def finalAccessBit : Nat := 0x0010
def syntheticAccessBit : Nat := 0x1000

structure Candidate where
  hasSymbol : Bool
  isPrivate : Bool
  isProtected : Bool
  isSuspend : Bool
  resultIsUnit : Bool
  annotations : List String
  deriving Repr, DecidableEq

structure Policy where
  generate : Bool
  access : Nat
  isSuspend : Bool
  resultIsUnit : Bool
  isJvmSynthetic : Bool
  isSynthetic : Bool
  isMetadataHidden : Bool
  checksParameters : Bool
  deriving Repr, DecidableEq

def isJvmStaticName (name : String) : Bool :=
  name == "JvmStatic" || name == "kotlin.jvm.JvmStatic"

def isJvmSyntheticName (name : String) : Bool :=
  name == "JvmSynthetic" || name == "kotlin.jvm.JvmSynthetic"

def hasJvmStatic (annotations : List String) : Bool :=
  annotations.any isJvmStaticName

def hasJvmSynthetic (annotations : List String) : Bool :=
  annotations.any isJvmSyntheticName

/-- Visibility follows the production order: private wins over protected,
    and otherwise the bridge is public. -/
def visibilityAccess (isPrivate isProtected : Bool) : Nat :=
  if isPrivate then privateAccessBit
  else if isProtected then protectedAccessBit
  else publicAccessBit

/-- The owner bridge is always static. It is final outside interfaces because
    interface method flags must not contain ACC_FINAL. A user `@JvmSynthetic`
    annotation adds ACC_SYNTHETIC but does not make the function a compiler
    synthetic member for metadata purposes. -/
def accessBitsFromFlags (ownerIsInterface isPrivate isProtected isSynthetic : Bool) : Nat :=
  visibilityAccess isPrivate isProtected |||
    (if ownerIsInterface then 0 else finalAccessBit) |||
    staticAccessBit |||
    (if isSynthetic then syntheticAccessBit else 0)

def accessBits (ownerIsInterface : Bool) (candidate : Candidate) : Nat :=
  accessBitsFromFlags ownerIsInterface candidate.isPrivate candidate.isProtected
    (hasJvmSynthetic candidate.annotations)

def policyFor (ownerIsInterface : Bool) (candidate : Candidate) : Policy :=
  { generate := candidate.hasSymbol && hasJvmStatic candidate.annotations
    access := accessBits ownerIsInterface candidate
    isSuspend := candidate.isSuspend
    resultIsUnit := candidate.resultIsUnit
    isJvmSynthetic := hasJvmSynthetic candidate.annotations
    isSynthetic := false
    isMetadataHidden := true
    checksParameters := false }

/-- Candidate order is declaration order; `map` is the ordering contract. -/
def policiesFor (ownerIsInterface : Bool) (candidates : List Candidate) : List Policy :=
  candidates.map (policyFor ownerIsInterface)

theorem annotation_names_accept_only_short_or_qualified_forms :
    isJvmStaticName "JvmStatic" = true ∧
    isJvmStaticName "kotlin.jvm.JvmStatic" = true ∧
    isJvmStaticName "kotlin.JvmStatic" = false ∧
    isJvmStaticName "example.JvmStatic" = false ∧
    isJvmSyntheticName "JvmSynthetic" = true ∧
    isJvmSyntheticName "kotlin.jvm.JvmSynthetic" = true ∧
    isJvmSyntheticName "kotlin.JvmSynthetic" = false := by
  native_decide

theorem generation_is_symbol_lookup_plus_static_annotation
    (ownerIsInterface : Bool) (candidate : Candidate) :
    (policyFor ownerIsInterface candidate).generate =
      (candidate.hasSymbol && hasJvmStatic candidate.annotations) := by
  rfl

theorem suspend_and_unit_shapes_are_preserved
    (ownerIsInterface : Bool) (candidate : Candidate) :
    (policyFor ownerIsInterface candidate).isSuspend = candidate.isSuspend ∧
      (policyFor ownerIsInterface candidate).resultIsUnit = candidate.resultIsUnit := by
  constructor <;> rfl

theorem metadata_and_body_policies_are_fixed
    (ownerIsInterface : Bool) (candidate : Candidate) :
    (policyFor ownerIsInterface candidate).isSynthetic = false ∧
      (policyFor ownerIsInterface candidate).isMetadataHidden = true ∧
      (policyFor ownerIsInterface candidate).checksParameters = false := by
  constructor
  · rfl
  · constructor <;> rfl

theorem policies_preserve_candidate_count
    (ownerIsInterface : Bool) (candidates : List Candidate) :
    (policiesFor ownerIsInterface candidates).length = candidates.length := by
  simp [policiesFor]

theorem access_truth_table :
    ∀ ownerIsInterface isPrivate isProtected isSynthetic : Bool,
      accessBitsFromFlags ownerIsInterface isPrivate isProtected isSynthetic &&&
          staticAccessBit = staticAccessBit ∧
      (if ownerIsInterface then
        accessBitsFromFlags ownerIsInterface isPrivate isProtected isSynthetic &&&
          finalAccessBit = 0
      else
        accessBitsFromFlags ownerIsInterface isPrivate isProtected isSynthetic &&&
          finalAccessBit = finalAccessBit) ∧
      (if isSynthetic then
        accessBitsFromFlags ownerIsInterface isPrivate isProtected isSynthetic &&&
          syntheticAccessBit = syntheticAccessBit
      else
        accessBitsFromFlags ownerIsInterface isPrivate isProtected isSynthetic &&&
          syntheticAccessBit = 0) := by
  native_decide

theorem policy_access_uses_access_flags
    (ownerIsInterface : Bool) (candidate : Candidate) :
    (policyFor ownerIsInterface candidate).access =
      accessBitsFromFlags ownerIsInterface candidate.isPrivate candidate.isProtected
        (hasJvmSynthetic candidate.annotations) := by
  rfl

theorem synthetic_annotation_marks_only_user_synthetic
    (ownerIsInterface : Bool) (candidate : Candidate)
    (synthetic : hasJvmSynthetic candidate.annotations = true) :
    (policyFor ownerIsInterface candidate).isJvmSynthetic = true ∧
      (policyFor ownerIsInterface candidate).isSynthetic = false := by
  simp [policyFor, synthetic]

theorem suspend_unit_order_and_annotation_policy_instance :
    policiesFor false [
      ⟨true, false, false, false, false, ["JvmStatic"]⟩,
      ⟨true, false, true, true, false, ["kotlin.jvm.JvmStatic", "kotlin.jvm.JvmSynthetic"]⟩,
      ⟨false, false, false, true, true, ["kotlin.jvm.JvmStatic"]⟩
    ] = [
      ⟨true, 0x0019, false, false, false, false, true, false⟩,
      ⟨true, 0x101C, true, false, true, false, true, false⟩,
      ⟨false, 0x0019, true, true, false, false, true, false⟩
    ] := by
  native_decide

theorem interface_access_order_instance :
    policiesFor true [
      ⟨true, false, false, false, true, ["JvmStatic"]⟩,
      ⟨true, true, false, false, false, ["kotlin.jvm.JvmStatic", "JvmSynthetic"]⟩
    ] = [
      ⟨true, 0x0009, false, true, false, false, true, false⟩,
      ⟨true, 0x100A, false, false, true, false, true, false⟩
    ] := by
  native_decide

end ParserProofs.JVMStaticMembers
