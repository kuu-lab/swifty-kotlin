import ParserProofs.Runtime.SemaLookupImportRuntime

namespace ParserProofs.Tests.AdaptedReferenceTarget

open ParserProofs.Runtime.AdaptedReferenceTarget

private def inputOf (sourcePresent collectionPresent collectionSupported foreignPresent textPresent
    hasReference extensionInProgram extensionInImports textExtensionReceiver unbound : Bool)
    (sourceConstructor sourceStatic sourceOwnerInner : Bool) : Input :=
  { sourcePresent := sourcePresent
    sourceConstructor := sourceConstructor
    sourceStatic := sourceStatic
    sourceOwnerInner := sourceOwnerInner
    collectionPresent := collectionPresent
    collectionConstructor := false
    collectionStatic := false
    collectionOwnerInner := false
    collectionSupported := collectionSupported
    foreignPresent := foreignPresent
    foreignConstructor := false
    foreignStatic := false
    foreignOwnerInner := false
    textPresent := textPresent
    textConstructor := false
    textStatic := false
    textOwnerInner := false
    hasReference := hasReference
    extensionInProgram := extensionInProgram
    extensionInImports := extensionInImports
    textExtensionReceiver := textExtensionReceiver
    unbound := unbound }

/-- The runtime adapter encodes the source target as tag 1 and captures the
    bound receiver for a plain member method. -/
example :
    let result := run (inputOf true true true false false false false false false false false false false)
    result.target = 1 ∧ result.needsBound = true ∧ result.needsDispatch = false
    ∧ result.member = true ∧ result.missingTarget = false := by
  native_decide

/-- An unbound reference never captures the bound receiver, even for a
    member target, and the foreign tag is encoded as 3. -/
example :
    let result := run (inputOf false false false true false false false false false true false true false)
    result.target = 3 ∧ result.needsBound = false ∧ result.missingTarget = false := by
  native_decide

/-- The restricted collection substitute only wins when supported; without
    the support flag the foreign candidate takes over. -/
example :
    (run (inputOf false true true true true false false false false false false false false)).target = 2
    ∧ (run (inputOf false true false true true false false false false false false false false)).target = 3 := by
  native_decide

/-- The missing-target diagnostic fires exactly when no method and no plain
    reference exists; a plain reference alone suppresses it. -/
example :
    (run (inputOf false false false false false false false false false false false false false)).missingTarget = true
    ∧ (run (inputOf false false false false false true false false false false false false false)).missingTarget = false := by
  native_decide

/-- An inner-class constructor captures the enclosing instance even though
    constructors are never members. -/
example :
    let result := run (inputOf true false false false false false false false false false true false true)
    result.constructor = true ∧ result.innerConstructor = true ∧ result.needsBound = true
    ∧ result.member = false := by
  native_decide

/-- A member extension captures both the bound and the dispatch receiver. -/
example :
    let result := run (inputOf true false false false false false true false false false false false false)
    result.needsBound = true ∧ result.needsDispatch = true ∧ result.extensionMember = true := by
  native_decide

end ParserProofs.Tests.AdaptedReferenceTarget
