import Init.Data.Array.Lemmas
import ParserProofs.CoroutineGC
import ParserProofs.NullabilitySubtype
import Std.Data.HashMap
import Std.Data.HashSet
import ParserProofs.GeneratedEnumCodes

namespace ParserProofs.ActualTypeAlias

open ParserProofs.GeneratedEnumCodes

def classKind : UInt8 := UInt8.ofNat symbolKindClass
def aliasKind : UInt8 := UInt8.ofNat symbolKindTypeAlias

structure SymbolInfo where
  kind : UInt8
  isExpect : Bool := false

structure Lookup (m : Type → Type) where
  underlyingClass : UInt32 → m (Option (UInt32 × Bool))
  symbol : UInt32 → m (Option SymbolInfo)
  actual : UInt32 → m (Option UInt32)
  parent : UInt32 → m (Option UInt32)

def targetClass [Monad m] (lookup : Lookup m) (alias : UInt32) : m (Option UInt32) := do
  let mut current := alias
  let mut visited : Std.HashSet UInt32 := {}
  -- Bound the walk by the number of distinct ABI symbol IDs, including IDs loaded on demand.
  for _ in [:4294967296] do
    if visited.contains current then return none
    visited := visited.insert current
    let some (id, true) ← lookup.underlyingClass current | return none
    let some target ← lookup.symbol id | return none
    if target.kind == aliasKind then
      current := id
    else
      if target.isExpect then
        if let some actual ← lookup.actual id then
          if let some actualTarget ← lookup.symbol actual then
            if actualTarget.kind == classKind then return some actual
      return if target.kind == classKind then some id else none
  return none

def memberOwner [Monad m] (lookup : Lookup m) (expectOwner : UInt32) : m (Option UInt32) := do
  let some owner ← lookup.symbol expectOwner | return none
  if !owner.isExpect then return none
  let some actual ← lookup.actual expectOwner | return none
  let some alias ← lookup.symbol actual | return none
  if alias.kind != aliasKind then return none
  targetClass lookup actual

def memberMatches [Monad m] (lookup : Lookup m) (owner : UInt32) (expectedKind : UInt8)
    (member : UInt32) (kind : UInt8) : m Bool := do
  if expectedKind != kind then return false
  return decide ((← lookup.parent member) = some owner)

theorem memberMatches_rejects_different_kind (lookup : Lookup Id) (owner member : UInt32)
    (expectedKind kind : UInt8) (different : expectedKind ≠ kind) :
    memberMatches lookup owner expectedKind member kind = false := by
  simp [memberMatches, bne_iff_ne, different]

theorem memberMatches_checks_parent (lookup : Lookup Id) (owner member : UInt32) (kind : UInt8) :
    memberMatches lookup owner kind member kind = true ↔ lookup.parent member = some owner := by
  simp [memberMatches]
  let parent : Option UInt32 := lookup.parent member
  change decide (parent = some owner) = true ↔ parent = some owner
  exact decide_eq_true_iff

end ParserProofs.ActualTypeAlias

namespace ParserProofs.TypeAliasConstructorPlan

inductive OwnerArgument where
  | star
  | concrete
  | parameter (symbol : UInt32)
  deriving Repr, DecidableEq

private def isStar : OwnerArgument → Bool
  | .star => true
  | _ => false

structure Plan where
  aliasBoundTargets : Array (Option Nat)
  constructorIndices : Array Nat
  reifiedIndices : Array Nat
  deriving Repr, DecidableEq

def aliasBoundTarget (aliasSymbols : Array UInt32) : OwnerArgument → Option Nat
  | .parameter symbol => aliasSymbols.idxOf? symbol
  | .star | .concrete => none

def remapReified (classCount aliasCount index : Nat) : Option Nat :=
  if index < classCount then none else some (aliasCount + (index - classCount))

def specialize (classCount parameterCount : Nat) (aliasSymbols : Array UInt32)
    (ownerArguments : Array OwnerArgument) (reified : Array Nat) : Option Plan :=
  if ownerArguments.size ≠ classCount || classCount > parameterCount
      || ownerArguments.any isStar then
    none
  else
    some {
      aliasBoundTargets := ownerArguments.map (aliasBoundTarget aliasSymbols)
      constructorIndices := Array.range' classCount (parameterCount - classCount)
      reifiedIndices := reified.filterMap (remapReified classCount aliasSymbols.size)
    }

theorem wrongOwnerArityRejected (classCount parameterCount : Nat) (aliasSymbols : Array UInt32)
    (ownerArguments : Array OwnerArgument) (reified : Array Nat)
    (wrongArity : ownerArguments.size ≠ classCount) :
    specialize classCount parameterCount aliasSymbols ownerArguments reified = none := by
  simp [specialize, wrongArity]

theorem starRejected (classCount parameterCount : Nat) (aliasSymbols : Array UInt32)
    (ownerArguments : Array OwnerArgument) (reified : Array Nat)
    (hasStar : OwnerArgument.star ∈ ownerArguments) :
    specialize classCount parameterCount aliasSymbols ownerArguments reified = none := by
  obtain ⟨index, within, star⟩ := Array.mem_iff_getElem.mp hasStar
  have found : ownerArguments.any isStar = true :=
    Array.any_eq_true.mpr ⟨index, within, by simp [star, isStar]⟩
  simp [specialize, found]

theorem aliasBoundTargetsInOwnerOrder (classCount parameterCount : Nat) (aliasSymbols : Array UInt32)
    (ownerArguments : Array OwnerArgument) (reified : Array Nat) (plan : Plan)
    (planned : specialize classCount parameterCount aliasSymbols ownerArguments reified = some plan)
    (index : Nat) :
    plan.aliasBoundTargets[index]? = ownerArguments[index]?.map (aliasBoundTarget aliasSymbols) := by
  unfold specialize at planned
  split at planned
  · contradiction
  · cases planned
    simp

theorem constructorIndicesInOrder (classCount parameterCount : Nat) (aliasSymbols : Array UInt32)
    (ownerArguments : Array OwnerArgument) (reified : Array Nat) (plan : Plan)
    (planned : specialize classCount parameterCount aliasSymbols ownerArguments reified = some plan)
    (index : Nat) :
    plan.constructorIndices[index]? =
      if index < parameterCount - classCount then some (classCount + index) else none := by
  unfold specialize at planned
  split at planned
  · contradiction
  · cases planned
    simp [Array.getElem?_range']

theorem classReifiedRemoved (classCount aliasCount index : Nat) (classIndex : index < classCount) :
    remapReified classCount aliasCount index = none := by
  simp [remapReified, classIndex]

theorem constructorReifiedPreservesOffset (classCount aliasCount offset : Nat) :
    remapReified classCount aliasCount (classCount + offset) = some (aliasCount + offset) := by
  simp [remapReified, Nat.not_lt.mpr (Nat.le_add_right classCount offset), Nat.add_sub_cancel_left]

end ParserProofs.TypeAliasConstructorPlan

namespace ParserProofs.TypeAnnotationParameterScope

inductive OwnerKind where
  | other
  | nominal
  | typeAlias
  deriving DecidableEq

structure Owner where
  kind : OwnerKind
  inner : Bool
  localSynthetic : Bool

def Owner.capturesParent (owner : Owner) : Bool :=
  owner.kind == .other || owner.inner || owner.localSynthetic

inductive ParameterSource where
  | nominal
  | typeAlias
  | signature
  deriving DecidableEq

def Owner.sources (owner : Owner) : List ParameterSource :=
  if owner.kind == .typeAlias then [.nominal, .typeAlias, .signature] else [.nominal, .signature]

abbrev Bindings := Std.HashMap UInt32 UInt32

def bind (bindings : Bindings) (name symbol : UInt32) : Bindings :=
  bindings.insert name symbol

structure Metadata (m : Type → Type) where
  owner : UInt32 → m Owner
  parent : UInt32 → m (Option UInt32)
  parameters : UInt32 → ParameterSource → Bindings → m Bindings

def collect [Monad m] (metadata : Metadata m) (first : UInt32) : m (Option Bindings) := do
  let mut current := first
  let mut visited : Std.HashSet UInt32 := {}
  let mut bindings : Bindings := {}
  for _ in [:UInt32.size] do
    if visited.contains current then return none
    visited := visited.insert current
    let owner ← metadata.owner current
    for source in owner.sources do
      bindings ← metadata.parameters current source bindings
    if !owner.capturesParent then return some bindings
    match ← metadata.parent current with
    | none => return some bindings
    | some parent => current := parent
  return none

theorem staticNominalStops : (Owner.mk .nominal false false).capturesParent = false := rfl
theorem staticAliasStops : (Owner.mk .typeAlias false false).capturesParent = false := rfl
theorem innerNominalCaptures (localSynthetic : Bool) :
    (Owner.mk .nominal true localSynthetic).capturesParent = true := rfl
theorem localSyntheticCaptures (kind : OwnerKind) (inner : Bool) :
    (Owner.mk kind inner true).capturesParent = true := by cases kind <;> cases inner <;> rfl

theorem laterBindingWins (bindings : Bindings) (name symbol : UInt32) :
    (bind bindings name symbol)[name]? = some symbol := by
  simp [bind]

end ParserProofs.TypeAnnotationParameterScope

namespace ParserProofs.ClassRefReceiverNullability

inductive Node where
  | leaf (nullable : Bool)
  | parameter (nullable : Bool) (bounds : List Nat)
  | intersection (parts : List Nat)

def Node.dependencies : Node → List Nat
  | .leaf _ | .parameter true _ => []
  | .parameter false bounds | .intersection bounds => bounds

def Node.forcesNonNull : Node → Bool
  | .leaf nullable => !nullable
  | _ => false

def dependencies (nodes : Array Node) : CoroutineReachability.Graph :=
  nodes.map Node.dependencies

def forcesNonNullAt (nodes : Array Node) (index : Nat) : Bool :=
  (nodes[index]?.map Node.forcesNonNull).getD false

def canBeNull (nodes : Array Node) (stable flowNonNull : Bool) : Bool :=
  !(stable && flowNonNull) &&
    !(CoroutineReachability.blockOrder (dependencies nodes)).any (forcesNonNullAt nodes)

theorem canBeNull_iff (nodes : Array Node) (stable flowNonNull : Bool) :
    canBeNull nodes stable flowNonNull = true ↔
      (stable && flowNonNull) = false ∧
        ∀ index, CoroutineReachability.Reachable (dependencies nodes) index →
          forcesNonNullAt nodes index = false := by
  cases stable <;> cases flowNonNull <;>
    simp [canBeNull, List.any_eq_true, CoroutineReachability.mem_blockOrder]

end ParserProofs.ClassRefReceiverNullability

set_option warningAsError true

/-!
# Implicit-receiver nullability policy

This module models the pure decision logic of
`implicitReceiverEntryNullabilityCompatible` and
`isUnsafeNullableImplicitReceiverCall` from
`CallTypeChecker+ImplicitReceiverExtensionFallback.swift`.

The Swift host owns the type system. Expensive queries stay lazy because the
policy never consumes them directly: it returns an action telling the host
which oracle to evaluate next.

* `isSubtype` runs only when the call-site receiver is nullable.
* The type-parameter shape and its upper bounds are requested only after the
  subtype oracle answered negatively.
* Upper-bound nullabilities stream one at a time. Exhaustion — including the
  empty bound list — means every bound accepted, mirroring `allSatisfy`.
* The `toString` / `hashCode` / `equals` arity exceptions of `Any` members
  are decided from the host-encoded name class and argument count.
-/

namespace ParserProofs.ImplicitReceiverNullability

/-- Oracle stage whose facts are available in this compatibility request. -/
inductive CompatStage where
  | initial
  | subtype
  | typeParamShape
  | bounds
  deriving DecidableEq, Repr

/-- What the host must do next for the compatibility question. -/
inductive CompatAction where
  | compatible
  | incompatible
  | needSubtype
  | needTypeParamShape
  | needBoundNullability
  deriving DecidableEq, Repr

/-- Typed facts for one receiver-compatibility question. Oracle fields are
meaningful only at the corresponding stage; the action function never
consumes them earlier. -/
structure CompatFacts where
  callSiteNullability : ParserProofs.Nullability
  subtypeMatch : Bool
  declaredIsTypeParam : Bool
  boundsExhausted : Bool
  boundNullability : ParserProofs.Nullability
  deriving DecidableEq

/-- Compatibility decision at the oracle stage supplied by the host.

A non-nullable call-site receiver is trivially compatible, so the subtype
oracle is never requested for it. A failed subtype match falls through to
the type-parameter shape; only a type parameter opens the upper-bound
stream. Each accepted bound requests the next one, and exhaustion answers
compatible — the `allSatisfy` empty-and-short-circuit semantics. -/
def compatActionAtStage (stage : CompatStage) (facts : CompatFacts) : CompatAction :=
  match stage with
  | .initial =>
      if facts.callSiteNullability == .nullable then .needSubtype else .compatible
  | .subtype =>
      if facts.subtypeMatch then .compatible else .needTypeParamShape
  | .typeParamShape =>
      if facts.declaredIsTypeParam then .needBoundNullability else .incompatible
  | .bounds =>
      if facts.boundsExhausted then
        .compatible
      else if ParserProofs.nullabilitySubtype facts.callSiteNullability facts.boundNullability then
        .needBoundNullability
      else
        .incompatible

/-- Oracle stage whose facts are available in this unsafe-call request. -/
inductive UnsafeStage where
  | initial
  | afterSignature
  | afterCompat
  deriving DecidableEq, Repr

/-- What the host must do next for the unsafe-call question. -/
inductive UnsafeAction where
  | safe
  | unsafeCall
  | needSignature
  | needCompatibility
  deriving DecidableEq, Repr

/-- Host-encoded name class of the candidate. `toString`, `hashCode` and
`equals` are the `Any` members that stay callable on a nullable receiver
when their arity matches the member shape. -/
inductive NameClass where
  | other
  | toString
  | hashCode
  | equals
  deriving DecidableEq, Repr

/-- Typed facts for one unsafe-call question. The member-extension, name and
arity fields are consumed only after the compatibility oracle answered, so
the host may fill them lazily inside the compatibility branch. -/
structure UnsafeFacts where
  supplyingNullability : ParserProofs.Nullability
  hasSignature : Bool
  hasDeclaredReceiver : Bool
  compatible : Bool
  isMemberExtension : Bool
  hasName : Bool
  nameClass : NameClass
  argCount : Nat
  deriving DecidableEq

/-- The `Any`-member arity exception table. `toString` and `hashCode` take no
arguments, `equals` takes exactly one; any other shape — and any other
name — is unsafe through a nullable implicit receiver. -/
def anyMemberUnsafe (nameClass : NameClass) (argCount : Nat) : Bool :=
  match nameClass with
  | .toString => argCount != 0
  | .hashCode => argCount != 0
  | .equals => argCount != 1
  | .other => true

/-- Unsafe-call decision at the oracle stage supplied by the host. The cheap
nullability guard runs before signature lookup; the compatibility oracle —
which transitively drives subtype and upper-bound queries — is requested only
after the host confirms a nullable receiver has an extension signature. -/
def unsafeActionAtStage (stage : UnsafeStage) (facts : UnsafeFacts) : UnsafeAction :=
  match stage with
  | .initial =>
      if facts.supplyingNullability != .nullable then
        .safe
      else
        .needSignature
  | .afterSignature =>
      if !facts.hasSignature then
        .safe
      else if !facts.hasDeclaredReceiver then
        .safe
      else
        .needCompatibility
  | .afterCompat =>
      if facts.compatible then
        .safe
      else if facts.isMemberExtension then
        .unsafeCall
      else if !facts.hasName then
        .unsafeCall
      else if anyMemberUnsafe facts.nameClass facts.argCount then
        .unsafeCall
      else
        .safe

/-! ## Compatibility theorems -/

/-- A non-nullable receiver never triggers the subtype oracle. -/
theorem nonnull_receiver_compatible_without_subtype
    (facts : CompatFacts) (h : facts.callSiteNullability ≠ .nullable) :
    compatActionAtStage .initial facts = .compatible := by
  simp [compatActionAtStage, h]

/-- A nullable receiver always asks for the subtype oracle first. -/
theorem nullable_receiver_demands_subtype
    (facts : CompatFacts) (h : facts.callSiteNullability = .nullable) :
    compatActionAtStage .initial facts = .needSubtype := by
  simp [compatActionAtStage, h]

/-- A successful subtype match is compatible without opening the
type-parameter branch. -/
theorem subtype_match_compatible
    (facts : CompatFacts) (h : facts.subtypeMatch = true) :
    compatActionAtStage .subtype facts = .compatible := by
  simp [compatActionAtStage, h]

/-- A failed subtype match demands the type-parameter shape. -/
theorem subtype_miss_demands_type_param_shape
    (facts : CompatFacts) (h : facts.subtypeMatch = false) :
    compatActionAtStage .subtype facts = .needTypeParamShape := by
  simp [compatActionAtStage, h]

/-- A non-type-parameter declared receiver is incompatible: production
reaches the `guard case .typeParam` failure and never queries bounds. -/
theorem non_type_param_incompatible
    (facts : CompatFacts) (h : facts.declaredIsTypeParam = false) :
    compatActionAtStage .typeParamShape facts = .incompatible := by
  simp [compatActionAtStage, h]

/-- A type parameter opens the upper-bound stream. -/
theorem type_param_demands_bounds
    (facts : CompatFacts) (h : facts.declaredIsTypeParam = true) :
    compatActionAtStage .typeParamShape facts = .needBoundNullability := by
  simp [compatActionAtStage, h]

/-- Exhausted bounds — including the empty bound list, which exhausts
immediately — answer compatible: `allSatisfy` over an empty collection is
true. -/
theorem exhausted_bounds_compatible
    (facts : CompatFacts) (h : facts.boundsExhausted = true) :
    compatActionAtStage .bounds facts = .compatible := by
  simp [compatActionAtStage, h]

/-- An accepted bound keeps the stream open. -/
theorem accepted_bound_continues
    (facts : CompatFacts)
    (hexhausted : facts.boundsExhausted = false)
    (haccept : ParserProofs.nullabilitySubtype facts.callSiteNullability facts.boundNullability = true) :
    compatActionAtStage .bounds facts = .needBoundNullability := by
  simp [compatActionAtStage, hexhausted, haccept]

/-- A rejected bound short-circuits to incompatible. -/
theorem rejected_bound_incompatible
    (facts : CompatFacts)
    (hexhausted : facts.boundsExhausted = false)
    (hreject : ParserProofs.nullabilitySubtype facts.callSiteNullability facts.boundNullability = false) :
    compatActionAtStage .bounds facts = .incompatible := by
  simp [compatActionAtStage, hexhausted, hreject]

/-- A nullable receiver against a non-null bound is the rejected pair of the
nullability lattice: the bound demands a non-null witness the nullable
receiver cannot provide. -/
theorem nullable_receiver_rejected_by_nonnull_bound
    (facts : CompatFacts)
    (hexhausted : facts.boundsExhausted = false)
    (hcall : facts.callSiteNullability = .nullable)
    (hbound : facts.boundNullability = .nonNull) :
    compatActionAtStage .bounds facts = .incompatible := by
  simp [compatActionAtStage, hexhausted, hcall, hbound,
    ParserProofs.nullable_not_subtype_of_nonnull]

/-! ## Unsafe-call theorems -/

/-- A non-nullable supplying receiver is safe without any further query. -/
theorem nonnull_receiver_safe
    (facts : UnsafeFacts) (h : facts.supplyingNullability ≠ .nullable) :
    unsafeActionAtStage .initial facts = .safe := by
  simp [unsafeActionAtStage, h]

/-- A candidate without a signature is safe. -/
theorem missing_signature_safe
    (facts : UnsafeFacts)
    (hsig : facts.hasSignature = false) :
    unsafeActionAtStage .afterSignature facts = .safe := by
  simp [unsafeActionAtStage, hsig]

/-- A nullable receiver asks for its signature only after passing the first
guard. -/
theorem nullable_receiver_demands_signature
    (facts : UnsafeFacts) (h : facts.supplyingNullability = .nullable) :
    unsafeActionAtStage .initial facts = .needSignature := by
  simp [unsafeActionAtStage, h]

/-- A candidate without a declared receiver is safe. -/
theorem missing_receiver_safe
    (facts : UnsafeFacts)
    (hsig : facts.hasSignature = true)
    (hrecv : facts.hasDeclaredReceiver = false) :
    unsafeActionAtStage .afterSignature facts = .safe := by
  simp [unsafeActionAtStage, hsig, hrecv]

/-- Only a nullable receiver with an extension signature reaches the
compatibility oracle. -/
theorem extension_shape_demands_compatibility
    (facts : UnsafeFacts)
    (hsig : facts.hasSignature = true)
    (hrecv : facts.hasDeclaredReceiver = true) :
    unsafeActionAtStage .afterSignature facts = .needCompatibility := by
  simp [unsafeActionAtStage, hsig, hrecv]

/-- A compatible receiver is safe. -/
theorem compatible_receiver_safe
    (facts : UnsafeFacts) (h : facts.compatible = true) :
    unsafeActionAtStage .afterCompat facts = .safe := by
  simp [unsafeActionAtStage, h]

/-- Member extensions are unsafe regardless of name and arity. -/
theorem member_extension_unsafe
    (facts : UnsafeFacts)
    (hcompat : facts.compatible = false) (hmember : facts.isMemberExtension = true) :
    unsafeActionAtStage .afterCompat facts = .unsafeCall := by
  simp [unsafeActionAtStage, hcompat, hmember]

/-- A nameless candidate is unsafe. -/
theorem nameless_candidate_unsafe
    (facts : UnsafeFacts)
    (hcompat : facts.compatible = false) (hmember : facts.isMemberExtension = false)
    (hname : facts.hasName = false) :
    unsafeActionAtStage .afterCompat facts = .unsafeCall := by
  simp [unsafeActionAtStage, hcompat, hmember, hname]

/-- `toString` with zero arguments is the `Any` member shape: safe. -/
theorem toString_zero_args_safe :
    anyMemberUnsafe .toString 0 = false := rfl

/-- `hashCode` with zero arguments is the `Any` member shape: safe. -/
theorem hashCode_zero_args_safe :
    anyMemberUnsafe .hashCode 0 = false := rfl

/-- `equals` with exactly one argument is the `Any` member shape: safe. -/
theorem equals_one_arg_safe :
    anyMemberUnsafe .equals 1 = false := rfl

/-- `toString` with any argument is unsafe. -/
theorem toString_with_args_unsafe (n : Nat) (h : n != 0) :
    anyMemberUnsafe .toString n = true := by
  simp [anyMemberUnsafe, h]

/-- `equals` with a wrong arity is unsafe. -/
theorem equals_wrong_arity_unsafe (n : Nat) (h : n != 1) :
    anyMemberUnsafe .equals n = true := by
  simp [anyMemberUnsafe, h]

/-- Any other name is unsafe regardless of arity. -/
theorem other_name_unsafe (n : Nat) :
    anyMemberUnsafe .other n = true := rfl

end ParserProofs.ImplicitReceiverNullability

namespace ParserProofs

inductive ProbeRoute where
  | skipProbe
  | notnull
  | notnullMsg
  deriving DecidableEq, Repr

inductive NullAssertResultRoute where
  | copyOperand
  | primitiveUnbox
  | valueClassUnbox
  deriving DecidableEq, Repr

structure NullAssertInput where
  probeCannotBeNull : Bool
  hasMessage : Bool
  hasPrimitiveUnbox : Bool
  hasValueClassUnbox : Bool
  deriving DecidableEq, Repr

def probeRoute (input : NullAssertInput) : ProbeRoute :=
  if input.probeCannotBeNull then
    .skipProbe
  else if input.hasMessage then
    .notnullMsg
  else
    .notnull

def resultRoute (input : NullAssertInput) : NullAssertResultRoute :=
  if input.hasPrimitiveUnbox then
    .primitiveUnbox
  else if input.hasValueClassUnbox then
    .valueClassUnbox
  else
    .copyOperand

def encodeNullAssertInput (input : NullAssertInput) : UInt64 :=
  (if input.probeCannotBeNull then 1 else 0) +
  (if input.hasMessage then 2 else 0) +
  (if input.hasPrimitiveUnbox then 4 else 0) +
  (if input.hasValueClassUnbox then 8 else 0)

def decodeNullAssertInput (flags : UInt64) : NullAssertInput := {
  probeCannotBeNull := flags &&& 1 != 0
  hasMessage := flags &&& 2 != 0
  hasPrimitiveUnbox := flags &&& 4 != 0
  hasValueClassUnbox := flags &&& 8 != 0
}

def encodeProbeRoute : ProbeRoute → UInt64
  | .skipProbe => 0
  | .notnull => 1
  | .notnullMsg => 2

def encodeResultRoute : NullAssertResultRoute → UInt64
  | .copyOperand => 0
  | .primitiveUnbox => 1
  | .valueClassUnbox => 2

def encodeNullAssertDecision (input : NullAssertInput) : UInt64 :=
  encodeProbeRoute (probeRoute input) +
  encodeResultRoute (resultRoute input) * 4

theorem non_nullable_operand_skips_probe (input : NullAssertInput)
    (h : input.probeCannotBeNull = true) :
    probeRoute input = .skipProbe := by
  simp [probeRoute, h]

theorem nullable_operand_emits_throwing_probe (input : NullAssertInput)
    (h : input.probeCannotBeNull = false) :
    probeRoute input = .notnull ∨ probeRoute input = .notnullMsg := by
  cases hm : input.hasMessage with
  | true => simp [probeRoute, h, hm]
  | false => simp [probeRoute, h, hm]

theorem message_probe_includes_message (input : NullAssertInput)
    (hp : input.probeCannotBeNull = false) (hm : input.hasMessage = true) :
    probeRoute input = .notnullMsg := by
  simp [probeRoute, hp, hm]

theorem plain_probe_without_message (input : NullAssertInput)
    (hp : input.probeCannotBeNull = false) (hm : input.hasMessage = false) :
    probeRoute input = .notnull := by
  simp [probeRoute, hp, hm]

theorem primitive_unbox_wins (input : NullAssertInput)
    (h : input.hasPrimitiveUnbox = true) :
    resultRoute input = .primitiveUnbox := by
  simp [resultRoute, h]

theorem value_class_unbox_without_primitive (input : NullAssertInput)
    (hp : input.hasPrimitiveUnbox = false) (hv : input.hasValueClassUnbox = true) :
    resultRoute input = .valueClassUnbox := by
  simp [resultRoute, hp, hv]

theorem plain_copy_without_unboxes (input : NullAssertInput)
    (hp : input.hasPrimitiveUnbox = false) (hv : input.hasValueClassUnbox = false) :
    resultRoute input = .copyOperand := by
  simp [resultRoute, hp, hv]

theorem encode_decode_input_roundtrip (input : NullAssertInput) :
    decodeNullAssertInput (encodeNullAssertInput input) = input := by
  cases input with
  | mk c m p v =>
    cases c <;> cases m <;> cases p <;> cases v <;>
      native_decide

end ParserProofs

namespace ParserProofs.CatchTypeResolution

inductive Lookup where
  | exact
  | scopeRoot
  | member (index : Nat)
  deriving BEq, DecidableEq

inductive Resolution where
  | missingType
  | unresolved
  | resolved
  deriving DecidableEq

def followMembers [Monad m] (lookup : Lookup → m Bool) (index : Nat) : Nat → m Bool
  | 0 => pure true
  | remaining + 1 => do
    if ← lookup (.member index) then
      followMembers lookup (index + 1) remaining
    else
      pure false

def resolve [Monad m] (lookup : Lookup → m Bool) (hasType typeResolved : Bool)
    (pathLength : Nat) : m Resolution :=
  if !hasType then
    pure .missingType
  else if !typeResolved then
    pure .unresolved
  else if pathLength ≤ 1 then
    pure .resolved
  else do
    if ← lookup .exact then
      return .resolved
    if ← lookup .scopeRoot then
      if ← followMembers lookup 1 (pathLength - 1) then
        return .resolved
    return .unresolved

theorem missingTypeSkipsLookup [Monad m] (lookup : Lookup → m Bool) (typeResolved : Bool)
    (pathLength : Nat) : resolve lookup false typeResolved pathLength = pure .missingType := by
  rfl

theorem unresolvedTypeSkipsLookup [Monad m] (lookup : Lookup → m Bool) (pathLength : Nat) :
    resolve lookup true false pathLength = pure .unresolved := by
  rfl

theorem shortNameSkipsLookup [Monad m] (lookup : Lookup → m Bool) :
    resolve lookup true true 1 = pure .resolved := by
  rfl

private def trace (respond : Lookup → Bool) (lookup : Lookup) : StateM (List Lookup) Bool :=
  fun queries => (respond lookup, queries ++ [lookup])

theorem exactMatchSkipsScope :
    (resolve (trace (· == .exact)) true true 3).run [] = (.resolved, [.exact]) := by
  rfl

theorem scopeWalkFindsQualifiedType :
    (resolve (trace (· != .exact)) true true 3).run [] =
      (.resolved, [.exact, .scopeRoot, .member 1, .member 2]) := by
  rfl

theorem missingScopeRejectsShortNameFallback :
    (resolve (trace (fun _ => false)) true true 3).run [] =
      (.unresolved, [.exact, .scopeRoot]) := by
  rfl

theorem missingMemberRejectsShortNameFallback :
    (resolve (trace (· == .scopeRoot)) true true 3).run [] =
      (.unresolved, [.exact, .scopeRoot, .member 1]) := by
  rfl

end ParserProofs.CatchTypeResolution

set_option warningAsError true

namespace ParserProofs.ReifiedCallTokenPlan

inductive SourceShape where
  | concrete
  | typeParameter
  | anyIntersection
  deriving DecidableEq, Repr

inductive TokenAction where
  | encodeArgument
  | forwardParameter
  | forwardNullableParameter
  | encodeAny
  deriving DecidableEq, Repr

inductive ComponentAction where
  | omit
  | argument
  | typeParameter
  | any
  deriving DecidableEq, Repr

structure ArgumentFacts where
  shape : SourceShape
  parameterReified : Bool
  parameterNullable : Bool
  deriving DecidableEq, Repr

structure ArgumentPlan where
  token : TokenAction
  component : ComponentAction
  deriving DecidableEq, Repr

def planArgument (facts : ArgumentFacts) (carriesComponent : Bool) : ArgumentPlan :=
  let hasParameter := facts.shape != .concrete
  let erasesIntersection := facts.shape == .anyIntersection && !facts.parameterReified
  let token :=
    if erasesIntersection then .encodeAny
    else if hasParameter && facts.parameterReified then
      if facts.parameterNullable then .forwardNullableParameter else .forwardParameter
    else .encodeArgument
  let component :=
    if !carriesComponent then .omit
    else if erasesIntersection then .any
    else if hasParameter then .typeParameter
    else .argument
  ⟨token, component⟩

def plan (runtimeBridge legacyABI : Bool) (arguments : Array ArgumentFacts) : Array ArgumentPlan :=
  arguments.map fun facts => planArgument facts (!runtimeBridge && !legacyABI)

theorem nullable_reified_parameter_forwards_nullable_token :
    planArgument ⟨.typeParameter, true, true⟩ true =
      ⟨.forwardNullableParameter, .typeParameter⟩ := by
  native_decide

theorem reified_definitely_non_null_parameter_forwards_parameter :
    planArgument ⟨.anyIntersection, true, false⟩ true =
      ⟨.forwardParameter, .typeParameter⟩ := by
  native_decide

theorem unreified_definitely_non_null_parameter_erases_to_any :
    planArgument ⟨.anyIntersection, false, false⟩ true =
      ⟨.encodeAny, .any⟩ := by
  native_decide

theorem concrete_argument_keeps_its_component :
    planArgument ⟨.concrete, false, false⟩ true =
      ⟨.encodeArgument, .argument⟩ := by
  native_decide

theorem legacy_abi_omits_component :
    plan false true #[⟨.typeParameter, true, false⟩] =
      #[⟨.forwardParameter, .omit⟩] := by
  native_decide

theorem runtime_bridge_omits_component :
    plan true false #[⟨.typeParameter, true, false⟩] =
      #[⟨.forwardParameter, .omit⟩] := by
  native_decide

end ParserProofs.ReifiedCallTokenPlan

set_option warningAsError true

namespace ParserProofs.ReifiedEnumValuesLowering

inductive CalleeKind where
  | other
  | captureLoad
  | pairFirst
  deriving DecidableEq, Repr

structure CallFacts where
  argument : UInt64
  result : UInt64
  callee : CalleeKind
  argumentCount : Nat
  argumentPresent : Bool
  resultPresent : Bool
  symbolPresent : Bool
  enumValuesIntrinsic : Bool
  directLiteralPresent : Bool
  directLiteralValue : UInt64
  deriving DecidableEq, Repr

inductive InstructionFacts where
  | other
  | constInt (result value : UInt64)
  | constSymbol (result : UInt64) (isParameter : Bool)
  | copy (source destination : UInt64)
  | call (facts : CallFacts)
  deriving DecidableEq, Repr

inductive LoweringAction where
  | passThrough
  | concreteEnum
  | runtimeToken
  | keepWithDiagnostic
  | keepWithoutDiagnostic
  deriving DecidableEq, Repr

structure ActionRow where
  action : LoweringAction
  token : Option UInt64
  deriving DecidableEq, Repr

/--
Observable constant-map state. The map is represented extensionally because
only lookups participate in the lowering decision; this also makes the copy
overwrite/remove rule part of the model rather than a Swift-side invariant.
-/
structure ScanState where
  constants : UInt64 → Option UInt64
  parameterTokens : UInt64 → Bool
  parameterCaptures : UInt64 → Bool

def initialState : ScanState :=
  ⟨fun _ => none, fun _ => false, fun _ => false⟩

def writeConstant (constants : UInt64 → Option UInt64) (key value : UInt64) :
    UInt64 → Option UInt64 :=
  fun query => if query = key then some value else constants query

def eraseConstant (constants : UInt64 → Option UInt64) (key : UInt64) :
    UInt64 → Option UInt64 :=
  fun query => if query = key then none else constants query

def mark (values : UInt64 → Bool) (key : UInt64) : UInt64 → Bool :=
  fun query => if query = key then true else values query

/--
Apply the state propagation that occurs before each instruction is considered
as an enumValues call. Copies overwrite constants (or erase absent ones), but
provenance bits are only ever propagated forward and are never cleared.
-/
def propagate (state : ScanState) (instruction : InstructionFacts) : ScanState :=
  match instruction with
  | .other => state
  | .constInt result value =>
      { state with constants := writeConstant state.constants result value }
  | .constSymbol result isParameter =>
      if isParameter then
        { state with
          parameterTokens := mark state.parameterTokens result
          parameterCaptures := mark state.parameterCaptures result }
      else state
  | .copy source destination =>
      { state with
        constants :=
          match state.constants source with
          | some value => writeConstant state.constants destination value
          | none => eraseConstant state.constants destination
        parameterTokens :=
          if state.parameterTokens source then mark state.parameterTokens destination
          else state.parameterTokens
        parameterCaptures :=
          if state.parameterCaptures source then mark state.parameterCaptures destination
          else state.parameterCaptures }
  | .call facts =>
      if !facts.symbolPresent && facts.resultPresent && facts.argumentPresent &&
          state.parameterCaptures facts.argument then
        if facts.callee = .captureLoad && facts.argumentCount = 2 then
          { state with parameterCaptures := mark state.parameterCaptures facts.result }
        else if facts.callee = .pairFirst && facts.argumentCount = 1 then
          { state with parameterTokens := mark state.parameterTokens facts.result }
        else state
      else state

def isEnumValuesTarget (facts : CallFacts) : Bool :=
  facts.symbolPresent && facts.enumValuesIntrinsic &&
    facts.argumentCount = 1 && facts.argumentPresent && facts.resultPresent

/-- A constant recorded for the token expression shadows the expression's own
literal. This ordering is load-bearing for copied reified tokens. -/
def tokenFor (state : ScanState) (facts : CallFacts) : Option UInt64 :=
  match state.constants facts.argument with
  | some value => some value
  | none =>
      if facts.directLiteralPresent then some facts.directLiteralValue else none

def unresolvedAction (state : ScanState) (isInline : Bool) (facts : CallFacts)
    (token : Option UInt64) : ActionRow :=
  if state.parameterTokens facts.argument then
    if isInline then
      ⟨.keepWithoutDiagnostic, token⟩
    else
      ⟨.runtimeToken, token⟩
  else
    ⟨.keepWithDiagnostic, token⟩

def actionFor (state : ScanState) (concreteTokens : List UInt64) (isInline : Bool)
    (instruction : InstructionFacts) : ActionRow :=
  match instruction with
  | .call facts =>
      if !isEnumValuesTarget facts then
        ⟨.passThrough, none⟩
      else
        let token := tokenFor state facts
        match token with
        | some value =>
            if concreteTokens.contains value then
              ⟨.concreteEnum, token⟩
            else
              unresolvedAction state isInline facts token
        | none => unresolvedAction state isInline facts token
  | _ => ⟨.passThrough, none⟩

def scanFacts (concreteTokens : List UInt64) (isInline : Bool) :
    List InstructionFacts → ScanState → List ActionRow
  | [], _ => []
  | instruction :: rest, state =>
      let next := propagate state instruction
      actionFor next concreteTokens isInline instruction ::
        scanFacts concreteTokens isInline rest next

def scan (instructions : List InstructionFacts) (concreteTokens : List UInt64)
    (isInline : Bool) : List ActionRow :=
  scanFacts concreteTokens isInline instructions initialState

def diagnosticCount (rows : List ActionRow) : Nat :=
  (rows.filter fun row => row.action = .keepWithDiagnostic).length

theorem scanFacts_length (concreteTokens : List UInt64) (isInline : Bool)
    (instructions : List InstructionFacts) (state : ScanState) :
    (scanFacts concreteTokens isInline instructions state).length = instructions.length := by
  induction instructions generalizing state with
  | nil => rfl
  | cons instruction rest ih =>
      simp [scanFacts, ih]

theorem scan_length (instructions : List InstructionFacts) (concreteTokens : List UInt64)
    (isInline : Bool) :
    (scan instructions concreteTokens isInline).length = instructions.length := by
  simp [scan, scanFacts_length]

theorem copy_constant_observation (state : ScanState) (source destination : UInt64) :
    (propagate state (.copy source destination)).constants destination =
      state.constants source := by
  cases constantState : state.constants source <;>
    simp [propagate, writeConstant, eraseConstant, constantState]

theorem copy_preserves_existing_token_provenance (state : ScanState)
    (source destination : UInt64) (existing : state.parameterTokens destination = true) :
    (propagate state (.copy source destination)).parameterTokens destination = true := by
  by_cases sourceMarked : state.parameterTokens source = true
  · simp [propagate, sourceMarked, mark]
  · simp [propagate, sourceMarked, existing]

theorem copy_transfers_token_provenance (state : ScanState)
    (source destination : UInt64) (sourceMarked : state.parameterTokens source = true) :
    (propagate state (.copy source destination)).parameterTokens destination = true := by
  simp [propagate, sourceMarked, mark]

theorem copy_transfers_capture_provenance (state : ScanState)
    (source destination : UInt64) (sourceMarked : state.parameterCaptures source = true) :
    (propagate state (.copy source destination)).parameterCaptures destination = true := by
  simp [propagate, sourceMarked, mark]

theorem capture_load_extends_only_capture_provenance (state : ScanState)
    (argument result : UInt64) (captured : state.parameterCaptures argument = true) :
    (propagate state (.call ⟨argument, result, .captureLoad, 2, true, true, false, false, false, 0⟩)).parameterCaptures result = true := by
  simp [propagate, captured, mark]

theorem pair_first_extends_token_provenance (state : ScanState)
    (argument result : UInt64) (captured : state.parameterCaptures argument = true) :
    (propagate state (.call ⟨argument, result, .pairFirst, 1, true, true, false, false, false, 0⟩)).parameterTokens result = true := by
  simp [propagate, captured, mark]

theorem wrong_capture_arity_does_not_propagate (state : ScanState)
    (argument result : UInt64) (captured : state.parameterCaptures argument = true)
    (unmarked : state.parameterCaptures result = false) :
    (propagate state (.call ⟨argument, result, .captureLoad, 1, true, true, false, false, false, 0⟩)).parameterCaptures result = false := by
  simp [propagate, captured, unmarked]

theorem constants_shadow_direct_literal (state : ScanState) (facts : CallFacts)
    (stored : UInt64) (present : state.constants facts.argument = some stored) :
    tokenFor state facts = some stored := by
  simp [tokenFor, present]

theorem concrete_token_selects_concrete_action (state : ScanState)
    (concreteTokens : List UInt64) (isInline : Bool) (facts : CallFacts)
    (token : UInt64)
    (target : isEnumValuesTarget facts = true)
    (resolved : tokenFor state facts = some token)
    (concrete : token ∈ concreteTokens) :
    actionFor state concreteTokens isInline (.call facts) = ⟨.concreteEnum, some token⟩ := by
  simp [actionFor, target, resolved, concrete]

theorem noninline_parameter_selects_runtime_token (state : ScanState)
    (facts : CallFacts) (token : Option UInt64)
    (marked : state.parameterTokens facts.argument = true) :
    unresolvedAction state false facts token = ⟨.runtimeToken, token⟩ := by
  simp [unresolvedAction, marked]

theorem inline_parameter_keeps_call_without_diagnostic (state : ScanState)
    (facts : CallFacts) (token : Option UInt64)
    (marked : state.parameterTokens facts.argument = true) :
    unresolvedAction state true facts token = ⟨.keepWithoutDiagnostic, token⟩ := by
  simp [unresolvedAction, marked]

theorem unproven_token_keeps_call_with_diagnostic (state : ScanState)
    (isInline : Bool) (facts : CallFacts) (token : Option UInt64)
    (unmarked : state.parameterTokens facts.argument = false) :
    unresolvedAction state isInline facts token = ⟨.keepWithDiagnostic, token⟩ := by
  simp [unresolvedAction, unmarked]

end ParserProofs.ReifiedEnumValuesLowering

set_option warningAsError true

namespace ParserProofs.ReifiedPatchPlan

inductive PatchAction where
  | anewarray
  | checkcast
  | checkcastNotNull
  | safeCastHelper
  | instanceOf
  | isOrNullHelper
  | ldcClass
  | typeOfHelper
  | rejectMissingTypeArgument
  | rejectTypeOfArray
  | rejectTypeOfNullStackMap
  | rejectUnsupportedForm
  | rejectUnsupportedClassType
  deriving DecidableEq, Repr

structure PatchInput where
  operation : UInt8
  placeholderOpcode : UInt8
  dimensions : UInt8
  hasTypeArgument : Bool
  typeNullable : Bool
  markerNullable : Bool
  classCheckSupported : Bool
  stackMapHasNull : Bool
  deriving DecidableEq, Repr

def nullable (input : PatchInput) : Bool :=
  input.markerNullable || (input.dimensions == 0 && input.typeNullable)

/-- Classpath reified marker replacement decision. The type-classification
    bits are inputs extracted by Swift; operation/opcode dispatch, array and
    null stack-map constraints, cast/safe-cast distinction, and helper choice
    are decided here. -/
def decide (input : PatchInput) : PatchAction :=
  if !input.hasTypeArgument then
    .rejectMissingTypeArgument
  else if input.operation == 6 && input.placeholderOpcode == 0x01 then
    if input.dimensions != 0 then .rejectTypeOfArray
    else if input.stackMapHasNull then .rejectTypeOfNullStackMap
    else .typeOfHelper
  else if !input.classCheckSupported then
    .rejectUnsupportedClassType
  else if input.operation == 0 && input.placeholderOpcode == 0xBD then
    .anewarray
  else if input.operation == 1 && input.placeholderOpcode == 0xC0 then
    if nullable input then .checkcast else .checkcastNotNull
  else if input.operation == 2 && input.placeholderOpcode == 0xC0 then
    .safeCastHelper
  else if input.operation == 3 && input.placeholderOpcode == 0xC1 then
    if nullable input then .isOrNullHelper else .instanceOf
  else if input.operation == 4 && (input.placeholderOpcode == 0x12 || input.placeholderOpcode == 0x13) then
    .ldcClass
  else
    .rejectUnsupportedForm

theorem same_checkcast_opcode_distinguishes_cast_and_safe_cast (nullableType marker : Bool) :
    decide ⟨1, 0xC0, 0, true, nullableType, marker, true, false⟩ ≠
      decide ⟨2, 0xC0, 0, true, nullableType, marker, true, false⟩ := by
  cases nullableType <;> cases marker <;> native_decide

theorem unsupported_operation_rejected :
    decide ⟨5, 0xC0, 0, true, false, false, true, false⟩ = .rejectUnsupportedForm := by
  native_decide

theorem typeOf_preserves_array_and_null_stack_rejections :
    decide ⟨6, 0x01, 1, true, false, false, true, false⟩ = .rejectTypeOfArray ∧
    decide ⟨6, 0x01, 0, true, false, false, true, true⟩ = .rejectTypeOfNullStackMap := by
  native_decide

end ParserProofs.ReifiedPatchPlan
