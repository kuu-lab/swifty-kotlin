import Std.Data.HashSet

namespace ParserProofs.Runtime.DuplicateTypeParameterNames

structure Input where
  names : Array UInt64

structure Result where
  duplicates : Array UInt64

/-- Emit each name on its second occurrence, in declaration order. -/
def duplicates (names : Array UInt64) : Array UInt64 := Id.run do
  let mut seen : Std.HashSet UInt64 := {}
  let mut reported : Std.HashSet UInt64 := {}
  let mut result := #[]
  for name in names do
    if !seen.contains name then
      seen := seen.insert name
    else if !reported.contains name then
      reported := reported.insert name
      result := result.push name
  return result

-- @describe word
def run (input : Input) : Result :=
  ⟨duplicates input.names⟩

example : duplicates #[] = #[] := by native_decide
example : duplicates #[1, 2, 3] = #[] := by native_decide
example : duplicates #[1, 2, 2, 1, 2] = #[2, 1] := by native_decide

end ParserProofs.Runtime.DuplicateTypeParameterNames
