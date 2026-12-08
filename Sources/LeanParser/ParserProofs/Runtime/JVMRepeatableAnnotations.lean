import ParserProofs.JVMRepeatableAnnotations

/-!
Word binding for repeatable annotation grouping (KUU-4980).

Input words: `[count, id0, ...] ++ [distinctCount, container0, ...]` where
annotation descriptor ids are 1-based interned indexes, `distinctCount` is the
number of distinct descriptor ids, and the container list is indexed by
descriptor id - 1 (0 = no container). Output: validity/error classification
plus a flat item encoding: per item either `[0, index]` for a pass-through
single or `[1, memberCount, indices...]` for a container group.
-/

namespace ParserProofs.Runtime.JVMRepeatableAnnotations

open ParserProofs.JVMRepeatableAnnotations

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  error : UInt8
  errorDescriptor : UInt64
  items : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private def encodeItems : List Item → Array UInt64 → Array UInt64
  | [], acc => acc
  | .single index :: rest, acc =>
    encodeItems rest ((acc.push 0).push (UInt64.ofNat index))
  | .container members :: rest, acc =>
    let acc := (acc.push 1).push (UInt64.ofNat members.length)
    encodeItems rest (members.foldl (fun acc member => acc.push (UInt64.ofNat member)) acc)

-- @describe word
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 2 then ⟨0, 0, 0, #[]⟩ else
  let count := (inputAt values 0).toNat
  if values.size < 1 + count + 1 then ⟨0, 0, 0, #[]⟩ else
  let ids := (List.range count).map fun index => (inputAt values (1 + index)).toNat
  let distinctCount := (inputAt values (1 + count)).toNat
  if values.size != 1 + count + 1 + distinctCount then ⟨0, 0, 0, #[]⟩ else
  if ids.any fun id => id == 0 || id > distinctCount then ⟨0, 0, 0, #[]⟩ else
  let containerOf := fun descriptor =>
    if 1 <= descriptor && descriptor <= distinctCount then
      (inputAt values (1 + count + 1 + (descriptor - 1))).toNat
    else
      0
  match plan ids containerOf with
  | .success items => ⟨1, 0, 0, encodeItems items #[]⟩
  | .failure (.missingContainer descriptor) => ⟨1, 1, UInt64.ofNat descriptor, #[]⟩
  | .failure (.explicitContainerMixed descriptor) => ⟨1, 2, UInt64.ofNat descriptor, #[]⟩

end ParserProofs.Runtime.JVMRepeatableAnnotations
