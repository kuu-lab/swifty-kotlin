/-!
# Test inheritance method application (KUU-4949)

Models one application step of `inheritedMethods` in
`CompilerCore/Driver/TestRunnerGenerator.swift`: applying the current
suite's declaration to the ordered inherited method list.

Tags are bitmasks over host-interned tag names. Inputs per inherited method:
its ID, name ID, privacy flag, and tag mask. Inputs for the declaration:
name ID, override flag, parameter/receiver emptiness, and tag mask. The
lifecycle-mask input decides whether the effective annotations keep the
method at all.

Outputs: the IDs to remove from the inherited list (the overridden set),
the effective tag mask, and whether the method is kept.
-/

namespace ParserProofs

structure TIMethod where
  id : Nat
  nameId : Nat
  isPrivate : Bool
  tags : Nat
  deriving Repr, DecidableEq

structure TIDecl where
  nameId : Nat
  isOverride : Bool
  paramsEmpty : Bool
  receiverNil : Bool
  contextEmpty : Bool
  tags : Nat
  deriving Repr, DecidableEq

structure TIOutcome where
  /-- IDs of overridden methods to remove from the result list. -/
  removeIds : List Nat
  /-- Effective annotation mask for the appended method. -/
  annotations : Nat
  /-- Whether the method is kept (annotations intersect the lifecycle mask). -/
  kept : Bool
  deriving Repr, DecidableEq

/-- Bit `testBit` is the host-interned bit for `Test`, `ignoreBit` for
    `Ignore`; both are inputs so the model stays tag-name agnostic.
    `ignoreBit` must be a single bit so subtraction clears it. -/
def tiApply (inherited : List TIMethod) (decl : TIDecl)
    (testBit ignoreBit lifecycleMask : Nat) : TIOutcome :=
  let isMatch := fun (m : TIMethod) =>
    m.nameId == decl.nameId && !m.isPrivate && decl.isOverride &&
      decl.paramsEmpty && decl.receiverNil && decl.contextEmpty
  let overridden := inherited.filter isMatch
  let unionTags := overridden.foldl (fun acc m => acc ||| m.tags) decl.tags
  let testTags :=
    if decl.tags &&& testBit != 0 then some decl.tags
    else (overridden.find? (fun m => m.tags &&& testBit != 0)).map TIMethod.tags
  let annotations :=
    match testTags with
    | none => unionTags
    | some t =>
      if t &&& ignoreBit != 0 then unionTags ||| ignoreBit
      else unionTags - (unionTags &&& ignoreBit)
  { removeIds := overridden.map TIMethod.id
    annotations := annotations
    kept := annotations &&& lifecycleMask != 0 }

end ParserProofs
