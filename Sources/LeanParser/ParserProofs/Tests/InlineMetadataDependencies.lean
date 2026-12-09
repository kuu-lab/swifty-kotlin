import ParserProofs.InlineMetadataDependencies

namespace ParserProofs.Tests.InlineMetadataDependencies

open ParserProofs.InlineMetadataDependencies

private def row (node : UInt64) : StateM (Array UInt64) (Array UInt64) := do
  modify (·.push node)
  return match node with
  | 0 => #[1]
  | 2 => #[0, 3, 4, 1]
  | 4 => #[2, 3]
  | 1 => #[5, 6]
  | 3 => #[1]
  | 5 => #[1, 5]
  | _ => #[]

example : (Id.run ((collectM #[0, 2, 0] row).run #[]) ==
    ([0, 2, 4, 6], #[2, 4, 0, 1, 6, 5, 3])) = true := by native_decide

example : (Id.run ((collectM #[] row).run #[]) == ([], #[])) = true := by native_decide

end ParserProofs.Tests.InlineMetadataDependencies
