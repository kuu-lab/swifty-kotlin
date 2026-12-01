import ParserProofs.ValueClassCarrier

set_option warningAsError true

namespace ParserProofs.Runtime.ValueClassCarrierFFI

@[extern "kswiftk_lean_value_class_carrier_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_value_class_carrier_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount.toNat != 3 then
    return (18446744073709551615 : UInt64)
  let nullable := readInput context 0 != 0
  let underlyingIsReference := readInput context 1 != 0
  let underlyingIsNullable := readInput context 2 != 0
  let choice := ParserProofs.carrierStep nullable underlyingIsReference underlyingIsNullable
  let code : UInt64 := match choice with
    | .eraseUnderlying => 0
    | .nullableReferenceUnderlying => 1
    | .keepBoxed => 2
  writeOutput context 0 code
  return 1

@[export kswiftk_lean_value_class_carrier_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.ValueClassCarrierFFI
