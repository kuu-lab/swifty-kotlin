namespace ParserProofs.FlowHandleConsumePlan

structure Input where
  isSymbolBacked : Bool
  remainingConsumes : Option Nat
  isLiveAfter : Bool
deriving DecidableEq, Repr

structure Decision where
  retainForConsume : Bool
  updatedRemainingConsumes : Option Nat
  releaseAfterConsume : Bool
deriving DecidableEq, Repr

def plan (input : Input) : Decision :=
  if input.isSymbolBacked then
    { retainForConsume := true
      updatedRemainingConsumes := none
      releaseAfterConsume := true }
  else
    match input.remainingConsumes with
    | some count =>
      if count == 0 then
        { retainForConsume := false
          updatedRemainingConsumes := none
          releaseAfterConsume := false }
      else
        let remaining := count - 1
        { retainForConsume := false
          updatedRemainingConsumes := some remaining
          releaseAfterConsume := remaining == 0 && !input.isLiveAfter }
    | none =>
      { retainForConsume := false
        updatedRemainingConsumes := none
        releaseAfterConsume := false }

end ParserProofs.FlowHandleConsumePlan
