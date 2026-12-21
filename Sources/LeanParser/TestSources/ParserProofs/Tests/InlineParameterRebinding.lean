import ParserProofs.InlineLowering

namespace ParserProofs.Tests.InlineParameterRebinding

open ParserProofs.InlineParameterRebinding

private def chain (length : Nat) : ExprMap := Id.run do
  let mut edges : ExprMap := {}
  for i in [:length] do
    edges := edges.insert (i + 1).toUInt64 i.toUInt64
  return edges

example : copySource (chain 17) 16 16 = 0 ∧ copySource (chain 17) 17 16 = 1 := by
  simp [chain, copySource, List.range', Std.HashMap.getElem_insert]

end ParserProofs.Tests.InlineParameterRebinding
