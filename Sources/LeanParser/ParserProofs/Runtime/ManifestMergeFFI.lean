import ParserProofs.ArchivePackagingPlans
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

-- A successful tree consumes its header and leaves an in-bounds cursor.
-- Forest parsing may consume zero words. The phase distinguishes a forest's
-- call into its first tree at the same cursor. The bridge already reports
-- out-of-bounds accesses as failure; reject them before reading instead.
mutual
private def parseChildren (limit : Nat) (read : Fin limit → UInt64) (start count : Nat)
    (within : start ≤ limit) (acc : List MMNode) :
    Option (List MMNode × { next : Nat // start ≤ next ∧ next ≤ limit }) :=
  match count with
  | 0 => some (acc.reverse, ⟨start, Nat.le_refl _, within⟩)
  | n + 1 => do
    let (node, ⟨next, progressed, nextInBounds⟩) ← parseTree limit read start
    let (nodes, ⟨stop, advanced, stopInBounds⟩) ←
      parseChildren limit read next n nextInBounds (node :: acc)
    some (nodes, ⟨stop, Nat.le_trans (Nat.le_of_lt progressed) advanced, stopInBounds⟩)
termination_by (limit - start, (1 : Nat))
decreasing_by all_goals simp_wf <;> omega

/-- Parse one bounded input tree, reporting the index just past it. -/
def parseTree (limit : Nat) (read : Fin limit → UInt64) (start : Nat) :
    Option (MMNode × { next : Nat // start < next ∧ next ≤ limit }) := do
  if headerFits : start + 4 ≤ limit then
    let keyId := (read ⟨start, by omega⟩).toNat
    let nameId := (read ⟨start + 1, by omega⟩).toNat
    let attrCount := (read ⟨start + 2, by omega⟩).toNat
    let childrenStart := start + 4 + 2 * attrCount
    if attrsFit : childrenStart ≤ limit then
      let childCount := (read ⟨start + 3 + 2 * attrCount, by omega⟩).toNat
      let attrs := (List.range attrCount).attach.map (fun i =>
        have hi := List.mem_range.mp i.property
        ((read ⟨start + 3 + 2 * i.val, by omega⟩).toNat,
          (read ⟨start + 4 + 2 * i.val, by omega⟩).toNat))
      let (children, ⟨next, advanced, nextInBounds⟩) ←
        parseChildren limit read childrenStart childCount attrsFit []
      some (⟨keyId, nameId, attrs, children⟩, ⟨next, by omega, nextInBounds⟩)
    else none
  else none
termination_by (limit - start, (0 : Nat))
decreasing_by simp_wf; omega
end

/-- Serialize a tree pre-order into the output. -/
def writeTree {m : Type → Type} [Monad m] (write : UInt64 → m Unit) (node : MMNode) : m Unit := do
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

private def merge (words : Array UInt64) : Option MMNode := do
  if words.size < 8 then return ← none
  let readF := fun (i : Fin words.size) => words[i]
  let fuel := words[0]!.toNat
  let removalCount := words[1]!.toNat
  let mut idx := 2
  let mut removals : List (List Nat) := []
  -- The old callback flagged out-of-bounds reads; reject before iterating
  -- over untrusted length fields instead of walking past the end.
  if removalCount > words.size - idx then return ← none
  for _ in [0:removalCount] do
    let len := (← words[idx]?).toNat
    idx := idx + 1
    if len > words.size - idx then return ← none
    let path := (words.extract idx (idx + len)).toList.map UInt64.toNat
    idx := idx + len
    removals := path :: removals
  let (child, afterChild) ← parseTree words.size readF idx
  let (parent, _) ← parseTree words.size readF afterChild.val
  return mmMergeChild fuel child parent [] removals.reverse

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  output : Array UInt64

-- @describe word ParserProofs.Runtime.ManifestMergeFFI.run
def run (input : Input) : Result :=
  match merge input.words with
  | none => ⟨false, #[]⟩
  | some merged =>
    let (_, output) := (writeTree (m := StateM (Array UInt64))
      (fun word => modify (·.push word)) merged).run #[]
    ⟨true, output⟩

end ParserProofs.Runtime.ManifestMergeFFI
