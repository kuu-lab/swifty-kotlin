import ParserProofs.FrontendExpressionsClosures

/-!
Record-shaped implicit-`it` graph scan for the generated typed word binding.

Wire format: node count, then for each node `kind, flags, childCount` followed
by that many child node ids. Node 0 is the root. Malformed rows, unknown kinds,
wrong child counts, out-of-range children, and trailing input are rejected with
`valid = 0` rather than being interpreted permissively.
-/

namespace ParserProofs.Runtime.ImplicitItUsage

open ParserProofs.ImplicitItUsage

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt8
  usesImplicitIt : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : Nat :=
  (words.getD index 0).toNat

private def decodeRows (words : Array UInt64) (nodeCount cursor : Nat)
    (nodes : ParserProofs.ImplicitItUsage.Graph) : Option (ParserProofs.ImplicitItUsage.Graph × Nat) :=
  if _h : nodes.size >= nodeCount then
    some (nodes, cursor)
  else if cursor + 2 >= words.size then
    none
  else
    let kind := wordAt words cursor
    let flags := wordAt words (cursor + 1)
    let childCount := wordAt words (cursor + 2)
    let childStart := cursor + 3
    if childCount > words.size - childStart then
      none
    else if !validChildCount kind childCount then
      none
    else
      let rec readChildren (remaining cursor : Nat) (children : List Nat) : Option (List Nat × Nat) :=
        match remaining with
        | 0 => some (children, cursor)
        | remaining + 1 =>
          let child := wordAt words cursor
          if child >= nodeCount then none
          else readChildren remaining (cursor + 1) (child :: children)
      do
        let (children, cursor') ← readChildren childCount childStart []
        decodeRows words nodeCount cursor' (nodes.push ⟨kind, flags, children.reverse⟩)
termination_by nodeCount - nodes.size
decreasing_by simp; omega

private def decode (words : Array UInt64) : Option ParserProofs.ImplicitItUsage.Graph := do
  if words.size == 0 then none
  let nodeCount := wordAt words 0
  if nodeCount == 0 || nodeCount >= words.size then none
  do
    let (nodes, cursor) ← decodeRows words nodeCount 1 #[]
    if cursor == words.size then some nodes else none

-- @describe word
def run (input : Input) : Result :=
  match decode input.words with
  | none => ⟨0, 0⟩
  | some nodes => ⟨1, if ParserProofs.ImplicitItUsage.usesImplicitIt nodes then 1 else 0⟩

end ParserProofs.Runtime.ImplicitItUsage
