import ParserProofs.NullabilitySubtype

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
