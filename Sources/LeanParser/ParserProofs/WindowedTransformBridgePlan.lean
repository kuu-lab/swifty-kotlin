namespace ParserProofs

structure WindowedTransformBridgePlan where
  callableIndex : Nat
  stepArgumentIndex : Option Nat
  partialWindowsArgumentIndex : Option Nat
  closureArgumentIndex : Option Nat
  deriving DecidableEq, Repr

def rightmostWindowedCallableIndex (callableFlags : Array Bool) : Option Nat :=
  (List.range callableFlags.size).reverse.find? fun index =>
    index > 0 && callableFlags.getD index false

def planWindowedTransformBridge (callableFlags : Array Bool) : Option WindowedTransformBridgePlan :=
  match rightmostWindowedCallableIndex callableFlags with
  | none => none
  | some callableIndex =>
      if callableIndex <= 3 then
        some {
          callableIndex := callableIndex
          stepArgumentIndex := if callableIndex >= 2 then some 1 else none
          partialWindowsArgumentIndex := if callableIndex >= 3 then some 2 else none
          closureArgumentIndex :=
            if callableIndex + 1 < callableFlags.size then some (callableIndex + 1) else none
        }
      else none

end ParserProofs
