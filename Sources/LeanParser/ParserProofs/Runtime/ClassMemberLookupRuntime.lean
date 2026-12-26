import ParserProofs.ClassMemberLookupPlans

set_option warningAsError true

section

/- Original module: MemberVisibilityAccessRuntime. -/

namespace ParserProofs.Runtime.PrivateInternalAccess

structure Input where
  privateVisibility : Bool
  localOrParameter : Bool
  importedLibrary : Bool
  hasParent : Bool
  companionAccess : Bool
  declaringScopeAccess : Bool
  hasPrivateDeclarationSite : Bool
  samePrivateDeclarationFile : Bool
  declarationIsBundledStdlib : Bool
  accessIsBundledStdlib : Bool
  invisibleAccessFile : Bool
  usageIsSuppressed : Bool

structure Result where
  accessible : Bool

-- @describe scalar ParserProofs.Runtime.PrivateInternalAccess.run
def run (input : Input) : Result :=
  let allowedBySuppression := input.invisibleAccessFile || input.usageIsSuppressed
  let accessible :=
    if input.privateVisibility then
      if input.localOrParameter then true
      else if input.importedLibrary then false
      else if input.hasParent then
        input.companionAccess || input.declaringScopeAccess
      else
        !input.hasPrivateDeclarationSite || input.samePrivateDeclarationFile
    else if input.importedLibrary then
      allowedBySuppression
    else if input.declarationIsBundledStdlib then
      input.accessIsBundledStdlib || allowedBySuppression
    else
      true
  ⟨accessible⟩

theorem localPrivateAlwaysAccessible (input : Input)
    (privateVisibility : input.privateVisibility = true) (isLocal : input.localOrParameter = true) :
    (run input).accessible = true := by
  simp [run, privateVisibility, isLocal]

theorem importedPrivateIsInaccessible (input : Input)
    (privateVisibility : input.privateVisibility = true) (notLocal : input.localOrParameter = false)
    (imported : input.importedLibrary = true) :
    (run input).accessible = false := by
  simp [run, privateVisibility, notLocal, imported]

theorem privateCompanionAccessIsAccessible (input : Input)
    (privateVisibility : input.privateVisibility = true) (notLocal : input.localOrParameter = false)
    (notImported : input.importedLibrary = false) (hasParent : input.hasParent = true)
    (companion : input.companionAccess = true) :
    (run input).accessible = true := by
  simp [run, privateVisibility, notLocal, notImported, hasParent, companion]

theorem importedInternalNeedsSuppression (input : Input)
    (internalVisibility : input.privateVisibility = false) (imported : input.importedLibrary = true)
    (notInvisible : input.invisibleAccessFile = false) (notSuppressed : input.usageIsSuppressed = false) :
    (run input).accessible = false := by
  simp [run, internalVisibility, imported, notInvisible, notSuppressed]

theorem bundledStdlibInternalNeedsAllowedBoundary (input : Input)
    (internalVisibility : input.privateVisibility = false) (notImported : input.importedLibrary = false)
    (bundledStdlib : input.declarationIsBundledStdlib = true)
    (notStdlibAccess : input.accessIsBundledStdlib = false)
    (notInvisible : input.invisibleAccessFile = false) (notSuppressed : input.usageIsSuppressed = false) :
    (run input).accessible = false := by
  simp [run, internalVisibility, notImported, bundledStdlib, notStdlibAccess, notInvisible, notSuppressed]

end ParserProofs.Runtime.PrivateInternalAccess

namespace ParserProofs.Runtime.ProtectedAccessDecision

open ParserProofs.ProtectedAccess

structure Input where
  facts : Array UInt64
  declaringOwner : UInt64
  companionContainer : UInt64
  ownerIsCompanion : Bool
  jvmStatic : Bool
  isClasspathStub : Bool
  receiverIsExplicit : Bool
  hasReceiverClass : Bool
  enclosingClass : UInt64
  receiverClass : UInt64

structure Result where
  accessible : Bool

-- @describe word ParserProofs.Runtime.ProtectedAccessDecision.run
def run (input : Input) : Result :=
  ⟨protectedAccess input.facts input.declaringOwner input.companionContainer
    input.ownerIsCompanion input.jvmStatic input.isClasspathStub input.receiverIsExplicit
    input.hasReceiverClass input.enclosingClass input.receiverClass⟩

end ParserProofs.Runtime.ProtectedAccessDecision

end

section

/- Original module: OuterChainResolution. -/

namespace ParserProofs.Runtime.OuterChainResolution

open ParserProofs.OuterChainResolution

structure ScanInput where
  words : Array UInt64
  allowSubtype : Bool

structure ScanResult where
  words : Array UInt64

private def decodeMatch : Nat → ReceiverMatch
  | 1 => .exact
  | 2 => .subtype
  | _ => .unrelated

private def decodeLoad (load : Nat) : Option Nat :=
  if load == 0 then none else some load

private def decodeNodes (words : Array UInt64) : Nat → Nat → Array Node → Option (Array Node)
  | 0, index, nodes => if index == words.size then some nodes else none
  | fuel + 1, index, nodes => do
    if index == words.size then return nodes
    let receiver ← words[index]?
    let kind ← words[index + 1]?
    let direct ← words[index + 2]?
    let outer ← words[index + 3]?
    let count ← words[index + 4]?
    let start := index + 5
    let endIndex := start + 2 * count.toNat
    if endIndex > words.size then none else
      let captures := (List.range count.toNat).map fun i =>
        Capture.mk words[start + 2 * i]!.toNat (decodeMatch words[start + 2 * i + 1]!.toNat)
      let node := Node.mk receiver.toNat (decodeMatch kind.toNat)
        (decodeLoad direct.toNat) (decodeLoad outer.toNat) captures
      decodeNodes words fuel endIndex (nodes.push node)

-- @describe word ParserProofs.Runtime.OuterChainResolution.run
def run (input : ScanInput) : ScanResult :=
  let plan := (decodeNodes input.words 65 0 #[]).bind fun nodes =>
    resolve input.allowSubtype [] nodes.toList
  match plan with
  | none => ⟨#[]⟩
  | some loads => ⟨#[1] ++ (loads.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.OuterChainResolution

end

section

/- Original module: StaticMethodTier. -/

/-!
Word transport for static-method tier selection. The fixed `phase` input
selects the operation:

* phase 0 — candidate filtering and lookup-tier fallback. Tokens are
  `[tier, owner, count, candidateRecords...]`, where tier is qualified = 0 or
  short-name = 1 and each fixed-width record is
  `[symbolPresent, isFunction, parentPresent, parent, hasSignature,
    receiverTypeAbsent]`.
* phase 1 — visibility ordering. Tokens are `[count, outcomes...]`, with
  elided = 0, visible = 1, and invisible = 2.

A malformed request returns `valid = 0`. Valid candidate output is one of
`[1, count, indices...]` (use this ordered tier), `[2]` (perform the lazy
short-name lookup), or `[3]` (no static candidates). Valid visibility output
is one of `[0]` (fall through), `[1, index]` (diagnose this invisible
candidate), or `[2, count, indices...]` (resolve this ordered visible tier).
-/

namespace ParserProofs.Runtime.StaticMethodTier

open ParserProofs.StaticMethodTier

structure ScanInput where
  tokens : Array UInt64
  phase : UInt64

structure ScanResult where
  valid : UInt64
  words : Array UInt64

private def decodeTier : UInt64 → Option LookupTier
  | 0 => some .qualified
  | 1 => some .shortName
  | _ => none

private def decodeOutcome : UInt64 → Option VisibilityOutcome
  | 0 => some .elided
  | 1 => some .visible
  | 2 => some .invisible
  | _ => none

private def parseCandidates : Nat → List UInt64 → Option (List CandidateFacts × List UInt64)
  | 0, rest => some ([], rest)
  | count + 1, symbolPresent :: isFunction :: parentPresent :: parent :: hasSignature :: receiverTypeAbsent :: rest => do
    let (candidates, remaining) ← parseCandidates count rest
    some (({
      symbolPresent := symbolPresent != 0
      isFunction := isFunction != 0
      parent := if parentPresent != 0 then some parent.toNat else none
      hasSignature := hasSignature != 0
      receiverTypeAbsent := receiverTypeAbsent != 0
    } : CandidateFacts) :: candidates, remaining)
  | _ + 1, _ => none

private def decodeCandidateRequest (words : Array UInt64) :
    Option (LookupTier × Nat × List CandidateFacts) :=
  match words.toList with
  | tierWord :: ownerWord :: countWord :: rest => do
    let tier ← decodeTier tierWord
    let (candidates, remaining) ← parseCandidates countWord.toNat rest
    if remaining.isEmpty then
      some (tier, ownerWord.toNat, candidates)
    else
      none
  | _ => none

private def decodeOutcomes : List UInt64 → Option (List VisibilityOutcome)
  | [] => some []
  | word :: rest => do
    let outcome ← decodeOutcome word
    let outcomes ← decodeOutcomes rest
    some (outcome :: outcomes)

private def decodeVisibilityRequest (words : Array UInt64) : Option (List VisibilityOutcome) :=
  match words.toList with
  | countWord :: rest =>
    if countWord.toNat != rest.length then
      none
    else
      decodeOutcomes rest
  | _ => none

private def encodeCandidatePlan : CandidatePlan → Array UInt64
  | .candidates indices =>
    ([(1 : UInt64), UInt64.ofNat indices.length] ++ indices.map UInt64.ofNat).toArray
  | .shortNameFallback => #[2]
  | .noCandidates => #[3]

private def encodeVisibilityPlan : VisibilityPlan → Array UInt64
  | .fallthrough => #[0]
  | .diagnoseInvisible index => #[1, UInt64.ofNat index]
  | .resolveVisible indices =>
    ([(2 : UInt64), UInt64.ofNat indices.length] ++ indices.map UInt64.ofNat).toArray

-- @describe word ParserProofs.Runtime.StaticMethodTier.run
def run (input : ScanInput) : ScanResult :=
  if input.phase == 0 then
    match decodeCandidateRequest input.tokens with
    | some (tier, owner, candidates) =>
      ⟨1, encodeCandidatePlan (ParserProofs.StaticMethodTier.candidatePlan tier owner candidates)⟩
    | none => ⟨0, #[]⟩
  else if input.phase == 1 then
    match decodeVisibilityRequest input.tokens with
    | some outcomes =>
      ⟨1, encodeVisibilityPlan (ParserProofs.StaticMethodTier.visibilityPlan outcomes)⟩
    | none => ⟨0, #[]⟩
  else
    ⟨0, #[]⟩

end ParserProofs.Runtime.StaticMethodTier

end
