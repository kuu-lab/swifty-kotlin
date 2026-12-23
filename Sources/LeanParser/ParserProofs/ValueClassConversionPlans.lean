section

namespace ParserProofs.JVMValueClassConversion

inductive Plan where
  | identity
  | box (guardNull : Bool)
  | unbox (guardNull : Bool)
  | ordinary
  deriving DecidableEq, Repr

def plan (sameType sourceHasCarrier targetHasCarrier sourceNullable targetNullable : Bool) : Plan :=
  if sameType then .identity
  else if targetHasCarrier then .box targetNullable
  else if sourceHasCarrier then .unbox sourceNullable
  else .ordinary

theorem same_type (sourceHasCarrier targetHasCarrier sourceNullable targetNullable : Bool) :
    plan true sourceHasCarrier targetHasCarrier sourceNullable targetNullable = .identity := rfl

theorem target_carrier_first (sourceHasCarrier sourceNullable targetNullable : Bool) :
    plan false sourceHasCarrier true sourceNullable targetNullable = .box targetNullable := rfl

theorem source_carrier_without_target (sourceNullable targetNullable : Bool) :
    plan false true false sourceNullable targetNullable = .unbox sourceNullable := rfl

theorem no_carriers (sourceNullable targetNullable : Bool) :
    plan false false false sourceNullable targetNullable = .ordinary := rfl

end ParserProofs.JVMValueClassConversion

end

section

namespace ParserProofs.ValueClassABIConversion

inductive Representation where
  | missing
  | other
  | erased
  | nullableClass
  | referenceClass
  | valueClass
  | nullableUnderlying
  | referenceBacked
  deriving BEq

structure Shape where
  representation : Representation
  classSymbol : UInt32

inductive Direction where
  | box
  | unbox
  deriving DecidableEq

structure Conversion where
  direction : Direction
  classSymbol : UInt32
  deriving DecidableEq

inductive SignatureSource where
  | symbol
  | name
  | runtime
  deriving DecidableEq

def selectReturn (symbol name : Shape) (rawRuntimeResult : Bool) :
    Option (SignatureSource × Shape) :=
  if symbol.representation != .missing then some (.symbol, symbol)
  else if name.representation != .missing then some (.name, name)
  else if rawRuntimeResult then some (.runtime, ⟨.erased, 0⟩)
  else none

private def targetIsBoxed (target : Shape) : Bool :=
  match target.representation with
  | .erased | .nullableClass | .referenceClass => true
  | _ => false

private def sourceIsBoxed (source target : Shape) : Bool :=
  match source.representation with
  | .erased | .nullableClass => true
  | .referenceClass | .valueClass | .nullableUnderlying | .referenceBacked =>
    source.classSymbol != target.classSymbol
  | _ => false

private def box (source target : Shape) (includeReferenceBacked : Bool) : Option Conversion :=
  if (source.representation == .nullableUnderlying
      || (includeReferenceBacked && source.representation == .referenceBacked))
      && targetIsBoxed target then
    some ⟨.box, source.classSymbol⟩
  else none

private def unbox (source target : Shape) (isCopy : Bool) : Option Conversion :=
  let shouldUnbox : Bool :=
    match target.representation with
    | .nullableUnderlying => sourceIsBoxed source target
    | .referenceBacked =>
      if isCopy then sourceIsBoxed source target else source.representation == .erased
    | _ => false
  if shouldUnbox then some ⟨.unbox, target.classSymbol⟩ else none

def planCopy (source target : Shape) : Option Conversion :=
  (box source target true).orElse fun _ => unbox source target true

def planCallResult (symbol name target : Shape) (rawRuntimeResult boxedRuntimeResult : Bool) :
    Option (SignatureSource × Conversion) := do
  if boxedRuntimeResult then none
  else
    let (signature, source) ← selectReturn symbol name rawRuntimeResult
    let conversion ← (unbox source target false).orElse fun _ => box source target false
    return (signature, conversion)

theorem boxed_runtime_result_skips_conversion (symbol name target : Shape) (raw : Bool) :
    planCallResult symbol name target raw true = none := rfl

theorem symbol_signature_wins_even_without_conversion :
    planCallResult ⟨.other, 0⟩ ⟨.erased, 0⟩ ⟨.nullableUnderlying, 7⟩ true false = none := rfl

theorem name_signature_precedes_raw_runtime_fallback :
    planCallResult ⟨.missing, 0⟩ ⟨.nullableUnderlying, 7⟩ ⟨.erased, 0⟩ true false =
      some (.name, ⟨.box, 7⟩) := rfl

theorem raw_runtime_fallback_unboxes_to_the_target_class :
    planCallResult ⟨.missing, 0⟩ ⟨.missing, 0⟩ ⟨.referenceBacked, 8⟩ true false =
      some (.runtime, ⟨.unbox, 8⟩) := rfl

theorem nullable_underlying_reuses_the_copy_boxing_rule :
    planCopy ⟨.nullableUnderlying, 7⟩ ⟨.nullableClass, 7⟩ = some ⟨.box, 7⟩
    ∧ planCallResult ⟨.nullableUnderlying, 7⟩ ⟨.missing, 0⟩ ⟨.nullableClass, 7⟩ false false =
      some (.symbol, ⟨.box, 7⟩) := ⟨rfl, rfl⟩

theorem reference_backed_copy_wraps_its_payload :
    planCopy ⟨.referenceBacked, 8⟩ ⟨.erased, 0⟩ = some ⟨.box, 8⟩ := rfl

theorem reference_backed_call_unboxes_only_erased_returns :
    planCallResult ⟨.erased, 0⟩ ⟨.missing, 0⟩ ⟨.referenceBacked, 8⟩ false false =
      some (.symbol, ⟨.unbox, 8⟩)
    ∧ planCallResult ⟨.nullableClass, 8⟩ ⟨.missing, 0⟩ ⟨.referenceBacked, 8⟩ false false =
      none := ⟨rfl, rfl⟩

theorem direct_raw_return_keeps_its_payload :
    planCallResult ⟨.nullableUnderlying, 7⟩ ⟨.missing, 0⟩ ⟨.nullableUnderlying, 7⟩
      false false = none := rfl

end ParserProofs.ValueClassABIConversion

end
