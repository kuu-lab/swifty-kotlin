import ParserProofs.Runtime.ClosureCapturePlan
import ParserProofs.Runtime.CharacterLiteralRecovery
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
  | 14222732957695217171 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.CharacterLiteralRecovery.run {
      bytes := byteArray
    }
    writeWord ctx (0 : UInt64) result.consumed
    writeWord ctx (1 : UInt64) result.closed.toUInt64
    return (2 : UInt64)
  | _ => return 0xffffffffffffffff
end ParserProofs.Runtime.TypedDispatch
