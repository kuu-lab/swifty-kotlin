import ParserProofs.ArraySourceBackedCandidates

namespace ParserProofs.Runtime.ArraySourceBackedCandidatesScan

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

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
  let suppressMatchingCharArraySumOf := inputAt values 2 != 0
  let (userCandidates, afterUsers) ← decodeCandidates values userCount 3
  let (sourceCandidates, afterSources) ← decodeCandidates values sourceCount afterUsers
  if afterSources != values.size then none
  pure {
    userCandidates := userCandidates,
    sourceCandidates := sourceCandidates,
    suppressMatchingCharArraySumOf := suppressMatchingCharArraySumOf
  }

-- @describe word
def run (input : Input) : Result :=
  match decodeRequest input.values with
  | none => ⟨0, #[]⟩
  | some request =>
      ⟨1, (ParserProofs.ArraySourceBackedCandidates.collect request).toArray⟩

end ParserProofs.Runtime.ArraySourceBackedCandidatesScan
