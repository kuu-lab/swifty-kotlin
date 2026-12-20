import ParserProofs.Runtime.ManifestMergeFFI

namespace ParserProofs.Tests.ManifestMergeOutput

open ParserProofs Runtime.ManifestMergeFFI

-- A wide Nat ID must wrap at the UInt64 boundary exactly as before.
private def tree : MMNode :=
  ⟨1, 10, [(20, 21), (22, 23)],
    [⟨2, 18446744073709551617, [], [⟨3, 30, [(31, 32)], []⟩]⟩,
      ⟨4, 40, [], []⟩]⟩

example : treeWords tree = 22 := by native_decide

private def encodedTree : Array UInt64 := #[
  1, 10, 2, 20, 21, 22, 23, 2,
  2, 1, 0, 1,
  3, 30, 1, 31, 32, 0,
  4, 40, 0, 0
]

#eval show IO Unit from do
  let buffer ← IO.mkRef (#[] : Array UInt64)
  writeTree (fun word => buffer.modify (·.push word)) tree
  let actual ← buffer.get
  let expected := encodedTree
  unless actual == expected && actual.size == treeWords tree do
    throw (IO.userError s!"Unexpected manifest encoding: {actual}")
  let some (parsed, next) := parseTree actual.size (fun i => actual[i.val]'i.isLt) 0
    | throw (IO.userError "Unable to parse complete manifest tree")
  buffer.set #[]
  writeTree (fun word => buffer.modify (·.push word)) parsed
  unless next.val == actual.size && (← buffer.get) == actual do
    throw (IO.userError "Manifest tree parse did not round-trip")

private def parseWords (words : Array UInt64) (start : Nat) :
    Option (Nat × List (Nat × Nat) × List Nat × Nat) :=
  (parseTree words.size (fun i => words[i.val]'i.isLt) start).map
    (fun (node, next) => (node.nameId, node.attrs, node.children.map (·.keyId), next.val))

-- Preserve ordered attributes, nested trees, nonzero starts, and unused trailing words.
#guard parseWords (#[999] ++ encodedTree ++ #[555]) 1 ==
  some (10, [(20, 21), (22, 23)], [2, 4], 23)
#guard parseWords (#[1, 10, 0, 0, 2, 20, 0, 0] : Array UInt64) 4 ==
  some (20, [], [], 8)
#guard (List.range encodedTree.size).all (fun length =>
  (parseWords (encodedTree.extract 0 length) 0).isNone)
#guard (parseWords #[1, 10, 18446744073709551615, 0] 0).isNone
#guard (parseWords #[1, 10, 0, 18446744073709551615] 0).isNone

end ParserProofs.Tests.ManifestMergeOutput
