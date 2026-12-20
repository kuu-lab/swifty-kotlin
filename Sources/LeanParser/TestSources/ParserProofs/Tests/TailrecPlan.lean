import ParserProofs.KIRCore
import Std.Data.HashSet.Lemmas

set_option warningAsError true

namespace ParserProofs.Tests.TailrecPlan

open ParserProofs.TailrecPlan

private def site : CallSite :=
  ⟨0, some 12, 3, some 1, some 4, false, []⟩

private def body : Array Instruction :=
  #[.other, .checkThrown 4 5, .copy 1 2, .jump 6, .other, .rethrow 4, .returnValue 2 false]

-- Simplify hash-set membership through its public lemmas rather than
-- asking decidable equality to reduce the hash table implementation.
example : planCall body 12 13 3 site = some ⟨[0, 1, 2], [0, 1, 2]⟩ := by
  simp (config := { autoUnfold := true }) [planCall, canReenter, isTailContinuation,
    planArguments, body, site, Std.HashSet.contains_insert]
  decide

example : planCall body 12 13 3 { site with callee := some 99 } = none := by decide

example : planCall (body.set! 5 (.rethrow 9)) 12 13 3 site = none := by decide

example : planCall (body.set! 3 (.jump 3)) 12 13 3 site = none := by
  simp (config := { autoUnfold := true }) [planCall, canReenter, isTailContinuation,
    body, site, Std.HashSet.contains_insert]

example : planCall (body.set! 2 .other) 12 13 3 site = none := by decide

example : planCall body 12 13 3 { site with callee := some 13 } = none := by decide

example :
    planCall body 12 13 3 { site with callee := some 13, defaultMasks := [0, 4294967296] } =
      none := by decide

example :
    planCall body 12 13 3
        { site with callee := some 13, argumentCount := 5, defaultMasks := [0, 0] } =
      some ⟨[0, 1, 2], [0, 1, 2]⟩ := by
  simp (config := { autoUnfold := true }) [planCall, canReenter, isTailContinuation,
    planArguments, body, site, Std.HashSet.contains_insert]
  decide

end ParserProofs.Tests.TailrecPlan
