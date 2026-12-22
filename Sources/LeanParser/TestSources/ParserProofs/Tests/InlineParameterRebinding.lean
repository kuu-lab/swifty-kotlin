import Batteries.Tactic.OpenPrivate
import ParserProofs.InlineLowering

namespace ParserProofs.Tests.InlineParameterRebinding

open ParserProofs.InlineParameterRebinding
open private recordWrite overwrite from ParserProofs.InlineLowering

private def chain (length : Nat) : ExprMap := Id.run do
  let mut edges : ExprMap := {}
  for i in [:length] do
    edges := edges.insert (i + 1).toUInt64 i.toUInt64
  return edges

example : copySource (chain 17) 16 16 = 0 ∧ copySource (chain 17) 17 16 = 1 := by
  simp [chain, copySource, List.range', Std.HashMap.getElem_insert]

example : (scan #[.symbolRef 0 20, .copy 1 0, .copy 0 1]).contains 20 = false := by
  simp [scan, storageSymbols, step, copySource, recordWrite]

example : (scan #[.symbolRef 0 20, .copy 1 0, .label, .copy 0 1]).contains 20 = true := by
  simp [scan, storageSymbols, step, copySource, recordWrite]

example : (scan #[.symbolRef 0 20, .copy 1 0, .write 1, .copy 0 1]).contains 20 = true := by
  simp [scan, storageSymbols, step, copySource, recordWrite, overwrite]

example : (scan #[.symbolRef 0 20, .symbolRef 0 21]).contains 21 = true := by
  simp [scan, storageSymbols, step, recordWrite, overwrite]

end ParserProofs.Tests.InlineParameterRebinding
