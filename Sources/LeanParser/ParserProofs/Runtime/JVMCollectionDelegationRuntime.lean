import Std.Data.HashSet.Basic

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

-- @describe word ParserProofs.Runtime.JVMCollectionDelegation.run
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

end ParserProofs.Runtime.JVMCollectionDelegation

namespace ParserProofs.Runtime.JVMCollectionPropertyAliases

private def runtimeSizeOwners : List String := [
  "kotlin/collections/AbstractMap", "kotlin/collections/AbstractMutableMap",
  "kotlin/collections/AbstractCollection", "kotlin/collections/AbstractMutableCollection",
  "kotlin/collections/AbstractMutableList", "kotlin/collections/AbstractSet",
  "kotlin/collections/AbstractMutableSet"
]

-- Name tags: 1 getSize, 2 size, 3 keySet, 4 getKeys, 5 values, 6 getValues,
-- 7 entrySet, 8 getEntries. Zero denotes an unrelated name or no alias.
def delegatedAliasName : UInt64 → UInt64
  | 2 => 1
  | 3 => 4
  | 5 => 6
  | 7 => 8
  | _ => 0

def mode (stdlibOnly hasDelegate : Bool) (owner : String) : Option (UInt16 × (UInt64 → UInt64)) :=
  if stdlibOnly then
    if runtimeSizeOwners.contains owner then some (0x11, fun getter => if getter == 1 then 2 else 0)
    else none
  else if hasDelegate then some (1, delegatedAliasName)
  else none

abbrev Signature := UInt64 × UInt64

def select (aliasFor : UInt64 → UInt64) (existing getters : Array Signature) : Array UInt64 := Id.run do
  let mut occupied := existing.foldl (fun (set : Std.HashSet Signature) sig => set.insert sig) {}
  let mut aliases := Array.mkEmpty getters.size
  for (getter, descriptor) in getters do
    let name := aliasFor getter
    let signature := (name, descriptor)
    if name == 0 || occupied.contains signature then
      aliases := aliases.push 0
    else
      occupied := occupied.insert signature
      aliases := aliases.push name
  return aliases

structure ScanInput where
  words : Array UInt64
  ownerLength : UInt64
  existingCount : UInt64
  stdlibOnly : Bool
  hasDelegate : Bool

structure ScanResult where
  access : UInt16
  aliases : Array UInt64

private def signatures (words : Array UInt64) (start count : Nat) : Array Signature := Id.run do
  let mut rows := Array.mkEmpty count
  for index in [:count] do
    rows := rows.push (words[start + 2 * index]!, words[start + 2 * index + 1]!)
  return rows

-- @describe word ParserProofs.Runtime.JVMCollectionPropertyAliases.run
def run (input : ScanInput) : ScanResult :=
  let ownerLength := input.ownerLength.toNat
  let existingCount := input.existingCount.toNat
  let gettersStart := ownerLength + 2 * existingCount
  let remaining := input.words.size - gettersStart
  if gettersStart > input.words.size || remaining % 2 != 0 then ⟨0, #[]⟩
  else
    let bytes := (input.words.extract 0 ownerLength).map UInt64.toUInt8
    match String.fromUTF8? (ByteArray.mk bytes) with
    | none => ⟨0, #[]⟩
    | some owner =>
      let getterCount := remaining / 2
      match mode input.stdlibOnly input.hasDelegate owner with
      | none => ⟨1, Array.replicate getterCount 0⟩
      | some (access, aliasFor) =>
        let existing := signatures input.words ownerLength existingCount
        let getters := signatures input.words gettersStart getterCount
        ⟨access, select aliasFor existing getters⟩

end ParserProofs.Runtime.JVMCollectionPropertyAliases
