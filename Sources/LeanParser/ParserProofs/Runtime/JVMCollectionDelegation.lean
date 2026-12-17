import Std.Data.HashSet

namespace ParserProofs.Runtime.JVMCollectionDelegation

inductive Action where
  | skip
  | unsupported
  | forward
  | arrayHelper
  | typedArrayHelper
  deriving DecidableEq

structure Candidate where
  signature : UInt64
  mutable : Bool
  mutating : Bool
  readOnlyOnly : Bool
  mapOwner : Bool
  getOrDefault : Bool
  toArray : Bool
  hasParameters : Bool

def action (candidate : Candidate) (alreadyPresent : Bool) : Action :=
  if (candidate.mutable && candidate.readOnlyOnly) ||
      (candidate.mapOwner && candidate.getOrDefault) || alreadyPresent then
    .skip
  else if candidate.mutating && !candidate.mutable then
    .unsupported
  else if candidate.toArray then
    if candidate.hasParameters then .typedArrayHelper else .arrayHelper
  else
    .forward

def Action.encode : Action → UInt64
  | .skip => 0
  | .unsupported => 1
  | .forward => 2
  | .arrayHelper => 3
  | .typedArrayHelper => 4

def Candidate.decode (signature flags : UInt64) : Candidate :=
  let flag := fun (mask : UInt64) => flags &&& mask != 0
  ⟨signature, flag 1, flag 2, flag 4, flag 8, flag 16, flag 32, flag 64⟩

structure Input where
  words : Array UInt64
  existingCount : UInt64

structure Result where
  actions : Array UInt64

-- @describe word
def run (input : Input) : Result := Id.run do
  let existingCount := input.existingCount.toNat
  if input.words.size < existingCount || (input.words.size - existingCount) % 2 != 0 then
    return ⟨#[]⟩
  let mut signatures : Std.HashSet UInt64 := {}
  for i in [:existingCount] do
    signatures := signatures.insert input.words[i]!
  let mut actions := #[]
  for i in [existingCount:input.words.size:2] do
    let candidate := Candidate.decode input.words[i]! input.words[i + 1]!
    let selected := action candidate (signatures.contains candidate.signature)
    if selected != .skip then
      signatures := signatures.insert candidate.signature
    actions := actions.push selected.encode
  return ⟨actions⟩

theorem existingSignatureSkipped (candidate : Candidate) :
    action candidate true = .skip := by
  simp [action]

theorem mapDefaultSkipped (candidate : Candidate)
    (mapOwner : candidate.mapOwner = true) (getOrDefault : candidate.getOrDefault = true) :
    action candidate false = .skip := by
  simp [action, mapOwner, getOrDefault]

#guard (run ⟨#[10, 10, 0, 11, 5, 11, 2, 11, 1, 12, 32, 13, 96], 1⟩).actions ==
    #[0, 0, 1, 0, 3, 4]

end ParserProofs.Runtime.JVMCollectionDelegation
