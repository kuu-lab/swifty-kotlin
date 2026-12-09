import ParserProofs.EnumLazyInitTriggers
import ParserProofs.Runtime.LeanBatch

set_option warningAsError true

namespace ParserProofs.Runtime.EnumLazyInitTriggers

open ParserProofs.EnumLazyInitTriggers
open ParserProofs.Runtime.LeanBatch

private def optionalSymbol (value : UInt64) : Option UInt64 :=
  if value == UInt64.ofNat (2 ^ 64 - 1) then none else some value

-- Input: function symbol, enum initializer flag, then (index, kind, enum, companion, block) rows.
-- Output: (index, initializer symbol) pairs, ordered by instruction and call order.
@[export kswiftk_lean_enum_lazy_init_triggers_compute]
def compute (context inputCount : USize) : IO Unit := do
  if inputCount < 2 || (inputCount - 2) % 5 != 0 then
    throw (IO.userError "Invalid enum lazy initializer input")
  let function ← read context 0
  let isEnumInitializer ← read context 1
  for row in [:((inputCount.toNat - 2) / 5)] do
    let offset := USize.ofNat (2 + 5 * row)
    let index ← read context offset
    let kind ← read context (offset + 1)
    let enumInit := optionalSymbol (← read context (offset + 2))
    let trigger ← match kind with
      | 0 =>
        let companionInit := optionalSymbol (← read context (offset + 3))
        let blockInit := optionalSymbol (← read context (offset + 4))
        pure (.entry enumInit companionInit blockInit)
      | 1 => pure (.companionCall enumInit)
      | _ => throw (IO.userError "Invalid enum lazy initializer trigger")
    for initializer in plan function (isEnumInitializer != 0) trigger do
      append context index
      append context initializer

end ParserProofs.Runtime.EnumLazyInitTriggers
