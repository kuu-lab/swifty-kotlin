import ParserProofs.ConstructorCallPlans

section


namespace ParserProofs.Runtime.ClassConstructorCandidates

open ParserProofs.ClassConstructorCandidates

structure ScanInput where
  words : Array UInt64
  existingCount : UInt64

structure ScanResult where
  words : Array UInt64

private def signature (word : UInt64) : Option UInt64 :=
  if word == 0 then none else some word

/-
Two words per existing candidate: signature key, then flags (other owner, hidden, low priority,
companion invoke, in bits 0 through 3). Each visible constructor contributes one signature key.
Zero represents a missing signature. Output is the retained count followed by retained
existing positions and then appended constructor positions, each relative to its input list.
-/
-- @describe word ParserProofs.Runtime.ClassConstructorCandidates.run
def run (input : ScanInput) : ScanResult := Id.run do
  let existingCount := input.existingCount.toNat
  if 2 * existingCount > input.words.size then return ⟨#[]⟩
  let mut existing := #[]
  for i in [:existingCount] do
    let flags := input.words[2 * i + 1]!
    if flags > 15 then return ⟨#[]⟩
    existing := existing.push {
      signature := signature input.words[2 * i]!
      otherClassConstructor := flags &&& 1 != 0
      hidden := flags &&& 2 != 0
      lowPriority := flags &&& 4 != 0
      companionInvoke := flags &&& 8 != 0
    }
  let constructors := (input.words.extract (2 * existingCount) input.words.size).map signature
  let (retained, appended) := select existing constructors
  return ⟨#[retained.size.toUInt64] ++ retained.map Nat.toUInt64 ++ appended.map Nat.toUInt64⟩

end ParserProofs.Runtime.ClassConstructorCandidates

end

section


namespace ParserProofs.Runtime.ConstructorFunctionConflict

open ParserProofs.ConstructorFunctionConflict

structure Input where
  isConstructor : UInt8
  isSynthetic : UInt8
  hasSource : UInt8
  isBundledStdlib : UInt8
  isLowPriority : UInt8
  isHidden : UInt8
  isExpect : UInt8
  isActual : UInt8
  hasParent : UInt8
  hasReceiver : UInt8
  hasContextReceivers : UInt8
  hasContextParameters : UInt8
  isJVMTarget : UInt8

structure Result where
  comparison : UInt8

-- @describe scalar ParserProofs.Runtime.ConstructorFunctionConflict.run
def run (input : Input) : Result :=
  ⟨match comparison {
    isConstructor := input.isConstructor != 0
    isSynthetic := input.isSynthetic != 0
    hasSource := input.hasSource != 0
    isBundledStdlib := input.isBundledStdlib != 0
    isLowPriority := input.isLowPriority != 0
    isHidden := input.isHidden != 0
    isExpect := input.isExpect != 0
    isActual := input.isActual != 0
    hasParent := input.hasParent != 0
    hasReceiver := input.hasReceiver != 0
    hasContextReceivers := input.hasContextReceivers != 0
    hasContextParameters := input.hasContextParameters != 0
    isJVMTarget := input.isJVMTarget != 0
  } with
    | .excluded => 0
    | .constructor => 1
    | .source => 2
    | .sourceThenJVMErased => 3⟩

end ParserProofs.Runtime.ConstructorFunctionConflict

end

section


set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.ConstructorThisReceiverSelection

structure ScanInput where
  compatibility : ByteArray

structure ScanResult where
  offset : UInt64

-- @describe word ParserProofs.Runtime.ConstructorThisReceiverSelection.run
def run (input : ScanInput) : ScanResult :=
  let selected := ParserProofs.ConstructorThisReceivers.firstCompatible input.compatibility.toList
  ⟨UInt64.ofNat (selected.getD input.compatibility.size)⟩

end ParserProofs.Runtime.ConstructorThisReceiverSelection
end

section
namespace ParserProofs.Runtime.ConstructorThisReceiverTower

open ParserProofs.ConstructorThisReceivers

structure ScanInput where
  types : Array UInt64
  errorType : UInt64
  implicitStackCount : UInt64

structure ScanResult where
  offsets : Array UInt64

private def absent : UInt64 := 0xffffffffffffffff

private def sourceAt (types : Array UInt64) (row : Nat) : Option ReceiverSource := do
  let offset := row * 2
  let type ← types[offset]?
  if type == absent then none
  else
    let companion := types.getD (offset + 1) absent
    some ⟨offset, type, if companion == absent then none else some companion⟩

-- @describe word ParserProofs.Runtime.ConstructorThisReceiverTower.run
def run (input : ScanInput) : ScanResult :=
  let source := sourceAt input.types
  let stackEnd := 2 + input.implicitStackCount.toNat
  let rowCount := input.types.size / 2
  if input.types.size % 2 != 0 || stackEnd > rowCount then ⟨#[]⟩
  else
    let thisReceiver := source 0
    let implicitReceiver := source 1
    let implicitStack := (List.range' 2 input.implicitStackCount.toNat).filterMap source
    let outerReceivers := (List.range' stackEnd (rowCount - stackEnd)).filterMap source
    ⟨(tower input.errorType thisReceiver implicitReceiver implicitStack outerReceivers).map UInt64.ofNat⟩

end ParserProofs.Runtime.ConstructorThisReceiverTower
end

end

section


namespace ParserProofs.Runtime.InheritedConstructorFallback

open ParserProofs.ClassConstructorCandidates

structure ScanInput where
  words : Array UInt64
  hasViableInherited : Bool

structure ScanResult where
  words : Array UInt64

/-
One membership flag per candidate, in resolution order. Output contains the positions
that remain eligible after probing the inherited constructor tier.
-/
-- @describe word ParserProofs.Runtime.InheritedConstructorFallback.run
def run (input : ScanInput) : ScanResult := Id.run do
  let mut retained := #[]
  for i in [:input.words.size] do
    if keepOuterFallback input.hasViableInherited (input.words[i]! != 0) then
      retained := retained.push i.toUInt64
  return ⟨retained⟩

end ParserProofs.Runtime.InheritedConstructorFallback

end

section


namespace ParserProofs.Runtime.NoArgSuperConstructor

open ParserProofs.NoArgSuperConstructor

structure Input where
  candidates : Array UInt64
  candidateCount : UInt64
  isEnum : Bool

structure Result where
  kind : UInt8
  index : UInt64

/- Constructor rows contain arity, supplied flag count, and one word per supplied flag. -/
private def decodeCandidates (words : Array UInt64) (count : Nat) : Option (List Candidate) := do
  let mut offset := 0
  let mut candidates := #[]
  for _ in [:count] do
    let arity ← words[offset]?
    let flagCount ← words[offset + 1]?
    let endOffset := offset + 2 + flagCount.toNat
    if endOffset > words.size then
      return ← none
    let flags := (words.extract (offset + 2) endOffset).toList.map (· == 1)
    candidates := candidates.push ⟨arity.toNat, flags⟩
    offset := endOffset
  if offset == words.size then some candidates.toList else none

-- @describe word ParserProofs.Runtime.NoArgSuperConstructor.run
def run (input : Input) : Result :=
  match decodeCandidates input.candidates input.candidateCount.toNat with
  | none => ⟨0, 0⟩
  | some candidates =>
    match plan candidates input.isEnum with
    | .delegate index => ⟨1, index.toUInt64⟩
    | .implicitEnumSuper => ⟨2, 0⟩
    | .missingSuper => ⟨3, 0⟩

end ParserProofs.Runtime.NoArgSuperConstructor

end

section


namespace ParserProofs.Runtime.ObjectSuperConstructor

open ParserProofs.ObjectSuperConstructor

structure ScanInput where
  words : Array UInt64
  argumentCount : Nat

structure ScanResult where
  valid : Bool
  candidatePlusOne : Nat

private def readSignatures (words : Array UInt64) (index : Nat) :
    Nat → List Signature → Option (List Signature)
  | 0, signatures => if index == words.size then some signatures.reverse else none
  | fuel + 1, signatures =>
    if index == words.size then some signatures.reverse
    else do
      let size ← words[index]?
      if size == 0 then
        readSignatures words (index + 1) fuel (none :: signatures)
      else
        let endIndex := index + size.toNat
        if endIndex > words.size then none
        else
          let parameters := (words.extract (index + 1) endIndex).toList
          readSignatures words endIndex fuel (some parameters :: signatures)

-- @describe word ParserProofs.Runtime.ObjectSuperConstructor.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := input.argumentCount
  if count > words.size then ⟨false, 0⟩
  else
    match readSignatures words count (words.size - count) [] with
    | none => ⟨false, 0⟩
    | some signatures =>
      let arguments := (words.extract 0 count).toList
      let candidate := select arguments signatures
      ⟨true, candidate.elim 0 (· + 1)⟩

end ParserProofs.Runtime.ObjectSuperConstructor

end
