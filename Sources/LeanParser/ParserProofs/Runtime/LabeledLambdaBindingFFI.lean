import ParserProofs.LabeledLambdaBinding

set_option warningAsError true

namespace ParserProofs.Runtime.LabeledLambdaBindingFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64
@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def inputAt (context : USize) (index : Nat) : UInt64 := readInput context (UInt64.ofNat index)

def decode (word : UInt64) : ParserProofs.LabeledLambdaBinding.Kind :=
  if word == 1001 || word == 1002 then .postfixSuffix
  else match word.toUInt8 with
    | 10 => .openBrace
    | 1 | 4 | 6 | 8 | 24 | 25 | 31 => .postfixSuffix
    | 11 => .closeBrace
    | _ => .other

/-- Input `[count, token₀, …]` using the normal low-byte token code; 1001/1002
    are Swift's feature-local codes for `++`/`--`. Output: 1 when the labeled
    lambda belongs to the postfix expression, otherwise 0. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount.toNat < 1 then return (18446744073709551615 : UInt64)
  let count := (inputAt context 0).toNat
  if inputCount.toNat != 1 + count then return (18446744073709551615 : UInt64)
  let tokens := (List.range count).map fun index => decode (inputAt context (1 + index))
  writeOutput context 0 (if ParserProofs.LabeledLambdaBinding.bindsToPostfix tokens then 1 else 0)
  return 1

@[export kswiftk_lean_labeled_lambda_binding_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := run context inputCount

end ParserProofs.Runtime.LabeledLambdaBindingFFI
