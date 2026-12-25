import Std.Data.HashSet.Basic
import SemaProofs.ArrayConstructorPlanning

namespace ParserProofs.Runtime.ArraySourceBackedCandidatesScan

open ParserProofs.ArraySourceBackedCandidates

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

private structure SignatureKey where
  isSuspend : Bool
  receiverType : UInt64
  contextReceiverTypes : Array UInt64
  parameterTypes : Array UInt64
  deriving BEq

private def mixHash (hash value : UInt64) : UInt64 :=
  (hash ^^^ value) * 1099511628211

private def hashWords (seed : UInt64) (values : Array UInt64) : UInt64 :=
  values.foldl mixHash seed

private instance : Hashable SignatureKey where
  hash key :=
    let base : UInt64 := 14695981039346656037
    let withSuspend := mixHash base (if key.isSuspend then 1 else 0)
    let withReceiver := mixHash withSuspend key.receiverType
    let contextSeed := mixHash withReceiver (UInt64.ofNat key.contextReceiverTypes.size)
    let withContexts := hashWords contextSeed key.contextReceiverTypes
    let parameterSeed := mixHash withContexts (UInt64.ofNat key.parameterTypes.size)
    hashWords parameterSeed key.parameterTypes

private def signatureKey (candidate : Candidate) : SignatureKey := {
  isSuspend := candidate.isSuspend,
  receiverType := candidate.receiverType,
  contextReceiverTypes := candidate.contextReceiverTypes,
  parameterTypes := candidate.parameterTypes
}

private def collectFast (request : Request) : Array UInt64 := Id.run do
  let mut userSymbols : Std.HashSet UInt64 := {}
  let mut matchingSignatures : Std.HashSet SignatureKey := {}
  let mut output : Array UInt64 :=
    Array.mkEmpty (request.userCandidates.length + request.sourceCandidates.length)
  for user in request.userCandidates do
    userSymbols := userSymbols.insert user.symbol
    if !user.hasTypeParameters && !user.hasVararg && user.labelMatches then
      matchingSignatures := matchingSignatures.insert (signatureKey user)
    output := output.push user.symbol
  for source in request.sourceCandidates do
    let signatureSuppressed :=
      ParserProofs.ArraySourceBackedCandidates.signatureArityCanShadow
        request.shadowedSignatureArity source.parameterTypes.size &&
        source.labelMatches &&
        !source.hasTypeParameters &&
        !source.hasVararg &&
        matchingSignatures.contains (signatureKey source)
    if !userSymbols.contains source.symbol && !signatureSuppressed then
      output := output.push source.symbol
  return output

private def readValues (values : Array UInt64) (start count : Nat) : Array UInt64 :=
  (List.range count).map (fun offset => inputAt values (start + offset)) |>.toArray

private def decodeCandidate (values : Array UInt64) (offset : Nat) :
    Option (ParserProofs.ArraySourceBackedCandidates.Candidate × Nat) := do
  if offset > values.size || values.size - offset < 6 then none
  let symbol := inputAt values offset
  let hasTypeParameters := inputAt values (offset + 1) != 0
  let hasVararg := inputAt values (offset + 2) != 0
  let isSuspend := inputAt values (offset + 3) != 0
  let receiverType := inputAt values (offset + 4)
  let contextCount := (inputAt values (offset + 5)).toNat
  let contextStart := offset + 6
  if contextCount > values.size - contextStart then none
  let parameterCountIndex := contextStart + contextCount
  if parameterCountIndex >= values.size then none
  let parameterCount := (inputAt values parameterCountIndex).toNat
  let parameterStart := parameterCountIndex + 1
  if parameterCount > values.size - parameterStart then none
  let labelIndex := parameterStart + parameterCount
  if labelIndex >= values.size then none
  let labelMatches := inputAt values labelIndex != 0
  let candidate : ParserProofs.ArraySourceBackedCandidates.Candidate := {
    symbol := symbol,
    hasTypeParameters := hasTypeParameters,
    hasVararg := hasVararg,
    isSuspend := isSuspend,
    receiverType := receiverType,
    contextReceiverTypes := readValues values contextStart contextCount,
    parameterTypes := readValues values parameterStart parameterCount,
    labelMatches := labelMatches
  }
  pure (candidate, labelIndex + 1)

private def decodeCandidates (values : Array UInt64) : Nat → Nat →
    Option (List ParserProofs.ArraySourceBackedCandidates.Candidate × Nat)
  | 0, offset => some ([], offset)
  | count + 1, offset => do
      let (candidate, afterCandidate) ← decodeCandidate values offset
      let (rest, afterRest) ← decodeCandidates values count afterCandidate
      pure (candidate :: rest, afterRest)

private def decodeRequest (values : Array UInt64) :
    Option ParserProofs.ArraySourceBackedCandidates.Request := do
  if values.size < 3 then none
  let userCount := (inputAt values 0).toNat
  let sourceCount := (inputAt values 1).toNat
  let shadowedSignatureArity := (inputAt values 2).toNat
  let (userCandidates, afterUsers) ← decodeCandidates values userCount 3
  let (sourceCandidates, afterSources) ← decodeCandidates values sourceCount afterUsers
  if afterSources != values.size then none
  pure {
    userCandidates := userCandidates,
    sourceCandidates := sourceCandidates,
    shadowedSignatureArity := shadowedSignatureArity
  }

-- @describe word
def run (input : Input) : Result :=
  match decodeRequest input.values with
  | none => ⟨0, #[]⟩
  | some request =>
      ⟨1, collectFast request⟩

end ParserProofs.Runtime.ArraySourceBackedCandidatesScan
