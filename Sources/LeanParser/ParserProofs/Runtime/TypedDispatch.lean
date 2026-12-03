import ParserProofs.Runtime.BoxingDecision
namespace ParserProofs.Runtime.TypedDispatch
@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (ctx : USize) (index : UInt64) : UInt64
@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (ctx : USize) (index value : UInt64) : IO Unit
@[export kswiftk_typed_compute]
def compute (ctx : USize) (size : UInt64) : IO UInt64 := do
  match readWord ctx 0 with
  | 16804026629742304917 =>
    if (size.toNat - 1) % 6 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 6
    for i in [0:count] do
      let result := ParserProofs.Runtime.BoxingDecision.run {
        sourceCategory := (readWord ctx (1 + i * 6 + 0).toUInt64).toNat
        sourcePrimitive := (readWord ctx (1 + i * 6 + 1).toUInt64).toNat
        targetIsPrimitiveNonNull := ((readWord ctx (1 + i * 6 + 2).toUInt64) == 1)
        targetPrimitive := (readWord ctx (1 + i * 6 + 3).toUInt64).toNat
        targetIsPrimitiveNullable := ((readWord ctx (1 + i * 6 + 4).toUInt64) == 1)
        targetIsNonNullStringStruct := ((readWord ctx (1 + i * 6 + 5).toUInt64) == 1)
      }
      writeWord ctx (i * 2 + 0).toUInt64 (if result.unbox then 1 else 0)
      writeWord ctx (i * 2 + 1).toUInt64 (if result.boxForCopy then 1 else 0)
    return (count * 2).toUInt64
  | _ => return 0xffffffffffffffff
end ParserProofs.Runtime.TypedDispatch
