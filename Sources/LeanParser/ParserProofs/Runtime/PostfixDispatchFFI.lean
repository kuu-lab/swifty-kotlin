import ParserProofs.PostfixDispatch

set_option warningAsError true

namespace ParserProofs.Runtime.PostfixDispatchFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

open ParserProofs

def inputAt (context : USize) (index : Nat) : UInt64 :=
  readInput context (UInt64.ofNat index)

/-- Input: exactly three encoded lookahead words `[current, next, third]`.
    Output: the encoded `PFAction` and the legacy suffix-start predicate as
    zero/one in the second word. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount != 3 then
    return (18446744073709551615 : UInt64)
  let current := (inputAt context 0).toNat
  let next := (inputAt context 1).toNat
  let third := (inputAt context 2).toNat
  let action := pfDispatchWords current next third
  writeOutput context 0 (UInt64.ofNat (pfEncodeAction action))
  writeOutput context 1 (if pfIsSuffixStart action then 1 else 0)
  return 2

@[export kswiftk_lean_postfix_dispatch_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.PostfixDispatchFFI
