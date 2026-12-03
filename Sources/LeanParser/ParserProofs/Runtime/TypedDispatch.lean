namespace ParserProofs.Runtime.TypedDispatch
@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (ctx : USize) (index : UInt64) : UInt64
@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (ctx : USize) (index value : UInt64) : IO Unit
@[export kswiftk_typed_compute]
def compute (ctx : USize) (_size : UInt64) : IO UInt64 := do
  match readWord ctx 0 with
  | _ => return 0xffffffffffffffff
end ParserProofs.Runtime.TypedDispatch
