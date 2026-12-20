import ParserProofs.Runtime.ManifestMergeFFI

namespace ParserProofs.Tests.ManifestMergeOutput

open ParserProofs Runtime.ManifestMergeFFI

-- A wide Nat ID must wrap at the UInt64 boundary exactly as before.
private def tree : MMNode :=
  ⟨1, 10, [(20, 21), (22, 23)],
    [⟨2, 18446744073709551617, [], [⟨3, 30, [(31, 32)], []⟩]⟩,
      ⟨4, 40, [], []⟩]⟩

example : treeWords tree = 22 := by native_decide

#eval show IO Unit from do
  let buffer ← IO.mkRef (#[] : Array UInt64)
  writeTree (fun word => buffer.modify (·.push word)) tree
  let actual ← buffer.get
  let expected : Array UInt64 := #[
    1, 10, 2, 20, 21, 22, 23, 2,
    2, 1, 0, 1,
    3, 30, 1, 31, 32, 0,
    4, 40, 0, 0
  ]
  unless actual == expected && actual.size == treeWords tree do
    throw (IO.userError s!"Unexpected manifest encoding: {actual}")

end ParserProofs.Tests.ManifestMergeOutput
