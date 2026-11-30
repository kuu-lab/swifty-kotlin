import ParserProofs.InlineExpansionBudget

set_option warningAsError true

namespace ParserProofs.Runtime.InlineExpansionBudgetFFI

@[extern "kswiftk_lean_inline_budget_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_inline_budget_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def inputAt (values : List UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

def natAt (values : List UInt64) (index : Nat) : Nat :=
  (inputAt values index).toNat

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

def boolWord (value : Bool) : UInt64 :=
  if value then 1 else 0

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 14 || natAt values 13 + 14 != inputCount.toNat then
    return (18446744073709551615 : UInt64)
  let limits : ParserProofs.InlineExpansionBudget.Limits := {
    work := natAt values 1
    instructions := natAt values 2
    expressions := natAt values 3
    nesting := natAt values 4
  }
  let ancestry := (values.drop 14).map UInt64.toNat
  let state : ParserProofs.InlineExpansionBudget.State := {
    work := natAt values 5
    nesting := natAt values 6
    ancestry := ancestry
    inlineSymbols := []
  }
  let expressionDelta := natAt values 7
  match natAt values 0 with
  | 0 =>
    let result := ParserProofs.InlineExpansionBudget.consumeWork limits state (natAt values 11) expressionDelta
    writeAll context [boolWord result.1, UInt64.ofNat result.2.work]
  | 1 =>
    let result := ParserProofs.InlineExpansionBudget.enter limits state (natAt values 8) (natAt values 9) (inputAt values 10 != 0) expressionDelta
    writeAll context [boolWord result.accepted, UInt64.ofNat result.state.work, UInt64.ofNat result.state.nesting]
  | 2 =>
    let result := ParserProofs.InlineExpansionBudget.leave state
    writeAll context [boolWord (natAt values 13 != 0), UInt64.ofNat result.nesting]
  | 3 =>
    writeAll context [boolWord (ParserProofs.InlineExpansionBudget.permitsOutput limits (natAt values 11) expressionDelta)]
  | 4 =>
    writeAll context [boolWord (ParserProofs.InlineExpansionBudget.permitsAdditional limits (natAt values 11) (natAt values 12) expressionDelta)]
  | _ =>
    return (18446744073709551615 : UInt64)

@[export kswiftk_lean_inline_budget_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.InlineExpansionBudgetFFI
