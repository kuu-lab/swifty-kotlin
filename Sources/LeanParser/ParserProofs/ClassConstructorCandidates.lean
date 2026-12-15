import Std.Data.HashSet

namespace ParserProofs.ClassConstructorCandidates

structure ExistingCandidate where
  signature : Option UInt64
  otherClassConstructor : Bool
  hidden : Bool
  lowPriority : Bool
  companionInvoke : Bool
  deriving Inhabited

private abbrev Signatures := Std.HashSet UInt64

def keepExisting (constructorSignatures : Signatures) (candidate : ExistingCandidate) : Bool :=
  candidate.otherClassConstructor || !candidate.hidden ||
    !(candidate.signature.any constructorSignatures.contains)

def canSuppressConstructor (candidate : ExistingCandidate) : Bool :=
  !candidate.otherClassConstructor && !candidate.lowPriority && !candidate.companionInvoke

def keepConstructor (blockingSignatures : Signatures) (signature : Option UInt64) : Bool :=
  !(signature.any blockingSignatures.contains)

def select (existing : Array ExistingCandidate) (constructors : Array (Option UInt64)) :
    Array Nat × Array Nat := Id.run do
  let constructorSignatures : Signatures := constructors.foldl (init := {}) fun keys signature =>
    signature.elim keys keys.insert
  let mut retained := #[]
  let mut blockingSignatures : Signatures := {}
  for i in [:existing.size] do
    let candidate := existing[i]!
    if keepExisting constructorSignatures candidate then
      retained := retained.push i
      if canSuppressConstructor candidate then
        if let some signature := candidate.signature then
          blockingSignatures := blockingSignatures.insert signature
  let mut appended := #[]
  for i in [:constructors.size] do
    if keepConstructor blockingSignatures constructors[i]! then
      appended := appended.push i
  return (retained, appended)

def keepOuterFallback (hasViableInherited : Bool) (outerCandidate : Bool) : Bool :=
  !(hasViableInherited && outerCandidate)

theorem otherClassConstructor_isRetained (signatures : Signatures) (candidate : ExistingCandidate)
    (foreign : candidate.otherClassConstructor = true) :
    keepExisting signatures candidate = true := by
  simp [keepExisting, foreign]

theorem missingSignature_isRetained (signatures : Signatures) :
    keepConstructor signatures none = true := rfl

theorem lowPriority_cannotSuppress (candidate : ExistingCandidate)
    (low : candidate.lowPriority = true) : canSuppressConstructor candidate = false := by
  simp [canSuppressConstructor, low]

theorem companionInvoke_cannotSuppress (candidate : ExistingCandidate)
    (invoke : candidate.companionInvoke = true) : canSuppressConstructor candidate = false := by
  simp [canSuppressConstructor, invoke]

theorem outerFallback_withoutViableInherited (outerCandidate : Bool) :
    keepOuterFallback false outerCandidate = true := rfl

end ParserProofs.ClassConstructorCandidates
