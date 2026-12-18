import ParserProofs.ManifestMerge
import Init.Omega

/-!
FFI wrapper for the Android manifest merge.

Trees are encoded pre-order with explicit child counts:
`[keyId, nameId, attrCount, (attrKey, attrValue)×, childCount, children...]`.

Input words: `[fuel, removalCount, (pathLen, keyIds...)×, childTree..., parentTree...]`
where each removal path is length-prefixed. The child tree is parsed first,
then the parent tree — both at top level of their own sequence, with the
consumed counts validated.

Output words: the merged parent tree in the same encoding. The return
value reports the number of words written.
-/
namespace ParserProofs.Runtime.ManifestMergeFFI

open ParserProofs

@[extern "kswiftk_lean_manifest_merge_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_manifest_merge_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

mutual
partial def parseChildren (read : Nat → UInt64) (idx count : Nat) (acc : List MMNode) : Option (List MMNode × Nat) :=
  match count with
  | 0 => some (acc.reverse, idx)
  | n + 1 => do
    let (node, next) ← parseTree read idx
    parseChildren read next n (node :: acc)

/-- Parse one tree from the input starting at `start`. Returns the node and
    the index just past it, or none on malformed input. -/
partial def parseTree (read : Nat → UInt64) (start : Nat) : Option (MMNode × Nat) :=
  let keyId := (read start).toNat
  let nameId := (read (start + 1)).toNat
  let attrCount := (read (start + 2)).toNat
  let childCount := (read (start + 3 + 2 * attrCount)).toNat
  let attrs := (List.range attrCount).map (fun i =>
    ((read (start + 3 + 2 * i)).toNat, (read (start + 4 + 2 * i)).toNat))
  do
    let (children, next) ← parseChildren read (start + 4 + 2 * attrCount) childCount []
    some (⟨keyId, nameId, attrs, children⟩, next)
end

/-- Serialize a tree pre-order into the output. -/
def writeTree (write : UInt64 → IO Unit) (node : MMNode) : IO Unit := do
  write (UInt64.ofNat node.keyId)
  write (UInt64.ofNat node.nameId)
  write (UInt64.ofNat node.attrs.length)
  for (k, v) in node.attrs do
    write (UInt64.ofNat k)
    write (UInt64.ofNat v)
  write (UInt64.ofNat node.children.length)
  for c in node.children.attach do
    writeTree write c.val
termination_by sizeOf node
decreasing_by
  have h := List.sizeOf_lt_of_mem c.property
  cases node
  simp_all
  omega

def treeWords (node : MMNode) : Nat :=
  4 + 2 * node.attrs.length + (node.children.attach.map (fun c => treeWords c.val)).sum
termination_by sizeOf node
decreasing_by
  have h := List.sizeOf_lt_of_mem c.property
  cases node
  simp_all
  omega

@[export kswiftk_lean_manifest_merge_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 8 then
    return failure
  let readF := fun (i : Nat) => readWord context (UInt64.ofNat i)
  let fuel := (readWord context 0).toNat
  let removalCount := (readWord context 1).toNat
  let mut idx := 2
  let mut removals : List (List Nat) := []
  for _ in [0:removalCount] do
    let len := (readWord context (UInt64.ofNat idx)).toNat
    idx := idx + 1
    let mut path : List Nat := []
    for _ in [0:len] do
      path := (readWord context (UInt64.ofNat idx)).toNat :: path
      idx := idx + 1
    removals := path.reverse :: removals
  if inputCount < UInt64.ofNat (idx + 3) then
    return failure
  match parseTree readF idx with
  | none => return failure
  | some (child, afterChild) =>
    match parseTree readF afterChild with
    | none => return failure
    | some (parent, _) =>
      let merged := mmMergeChild fuel child parent [] removals.reverse
      writeTree (fun w => writeWord context w) merged
      return UInt64.ofNat (treeWords merged)

end ParserProofs.Runtime.ManifestMergeFFI
