import ParserProofs.KlibFunctionTypeShape

set_option warningAsError true

namespace ParserProofs.Runtime.KlibFunctionTypeShapeFFI

open ParserProofs.KlibFunctionTypeShape

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

/-- Input words are the UTF-16 units of a fully qualified classifier name.
    Output is `[1, arity, isSuspend]` for an accepted shape, or `[0]` when the
    name is not one of the two supported classifier families. -/
@[export kswiftk_lean_klib_function_type_shape_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let mut units := []
  for index in List.range inputCount.toNat do
    let word := readInput context (UInt64.ofNat index)
    if word > 65535 then
      throw (IO.userError "klib function type shape input is not UTF-16")
    units := word.toNat :: units
  match parseShape units.reverse with
  | some shape => writeAll context [1, UInt64.ofNat shape.arity, if shape.isSuspend then 1 else 0]
  | none => writeAll context [0]

end ParserProofs.Runtime.KlibFunctionTypeShapeFFI
