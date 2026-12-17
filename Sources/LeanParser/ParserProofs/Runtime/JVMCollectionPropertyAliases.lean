import Std.Data.HashSet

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

-- @describe word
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
