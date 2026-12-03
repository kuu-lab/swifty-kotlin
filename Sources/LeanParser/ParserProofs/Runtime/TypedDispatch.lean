import ParserProofs.Runtime.ClosureCapturePlan
namespace ParserProofs.Runtime.TypedDispatch
@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (ctx : USize) (index : UInt64) : UInt64
@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (ctx : USize) (index value : UInt64) : IO Unit
@[export kswiftk_typed_compute]
def compute (ctx : USize) (size : UInt64) : IO UInt64 := do
  match readWord ctx 0 with
  | 9763072383163148525 =>
    if (size.toNat - 1) % 2 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 2
    for i in [0:count] do
      let result := ParserProofs.Runtime.ClosureCapturePlan.run {
        captureCount := (readWord ctx (1 + i * 2 + 0).toUInt64).toUInt16
        captureIndex := (readWord ctx (1 + i * 2 + 1).toUInt64).toUInt16
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.encoded
    return (count * 1).toUInt64
  | _ => return 0xffffffffffffffff
end ParserProofs.Runtime.TypedDispatch
