import CompilerCore
import Foundation

extension WasmRuntimeHelpers {
  /// Parse nullable signed integers from Kotlin UTF-16 Char units.
  /// Int uses a bounded positive magnitude; explicit-radix Long uses the
  /// negative range so Long.MIN_VALUE never needs to be negated.
  static func emitStringParseNullableSignedBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int = 1,
    wide: Bool = false
  ) {
    let index = argumentCount
    let length = argumentCount + 1
    let digit = argumentCount + 2
    let negative = argumentCount + 3
    let magnitude = argumentCount + 4
    let limit = argumentCount + 5
    let multiplyLimit = argumentCount + 6
    func fail() {
      code.i64Const(L.nullSentinel)
      code.op(WasmOpcode.return)
    }
    if argumentCount == 2 {
      // Source checkRadix runs before inspecting the string, even for empty input.
      code.localGet(1)
      code.i64Const(2)
      code.op(WasmOpcode.i64Sub)
      code.i64Const(34)
      code.op(WasmOpcode.i64GtU)
      code.openIf()
      emitLiteralString(&code, ctx: ctx, "radix ")
      code.localGet(1)
      code.i64Const(14) // Int
      emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
      emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
      emitLiteralString(&code, ctx: ctx, " was not in valid range 2..36")
      emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
      emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
      code.end()
    }
    code.localGet(0)
    emitHelperCall(&code, ctx: ctx, "kk_string_length", 1)
    code.localTee(length)
    code.op(WasmOpcode.i64Eqz)
    code.openIf()
    fail()
    code.end()

    code.i64Const(0)
    code.localSet(index)
    code.i64Const(0)
    code.localSet(negative)
    code.localGet(0)
    code.i64Const(0)
    emitHelperCall(&code, ctx: ctx, "kk_string_get", 2)
    code.localSet(digit)
    code.localGet(digit)
    code.i64Const(0x2D)
    code.op(WasmOpcode.i64Eq)
    code.openIf()
    code.i64Const(1)
    code.localSet(negative)
    code.i64Const(1)
    code.localSet(index)
    code.elseBranch()
    code.localGet(digit)
    code.i64Const(0x2B)
    code.op(WasmOpcode.i64Eq)
    code.openIf()
    code.i64Const(1)
    code.localSet(index)
    code.end()
    code.end()
    code.localGet(index)
    code.localGet(length)
    code.op(WasmOpcode.i64GeS)
    code.openIf()
    fail()
    code.end()

    if wide {
      code.localGet(negative)
      code.i64Truthy()
      code.openIf(result: .i64)
      code.i64Const(Int64.min)
      code.elseBranch()
      code.i64Const(-Int64.max)
      code.end()
      code.localTee(limit)
      code.localGet(1)
      code.op(WasmOpcode.i64DivS)
      code.localSet(multiplyLimit)
    } else {
      code.i64Const(2_147_483_647)
      code.localGet(negative)
      code.op(WasmOpcode.i64Add)
      code.localSet(limit)
    }
    code.i64Const(0)
    code.localSet(magnitude)
    code.openBlock()
    code.openLoop()
    code.localGet(index)
    code.localGet(length)
    code.op(WasmOpcode.i64GeS)
    code.brIf(1)
    code.localGet(0)
    code.localGet(index)
    emitHelperCall(&code, ctx: ctx, "kk_string_get", 2)
    emitHelperCall(&code, ctx: ctx, "__kk_char_digit_value", 1)
    code.localTee(digit)
    if argumentCount == 2 {
      code.localGet(1)
      code.op(WasmOpcode.i64GeU)
    } else {
      code.i64Const(9)
      code.op(WasmOpcode.i64GtU)
    }
    code.openIf()
    fail()
    code.end()
    if wide {
      // Reject before both arithmetic operations; the validated radix is positive.
      code.localGet(magnitude)
      code.localGet(multiplyLimit)
      code.op(WasmOpcode.i64LtS)
      code.openIf()
      fail()
      code.end()
      code.localGet(magnitude)
      code.localGet(1)
      code.op(WasmOpcode.i64Mul)
      code.localSet(magnitude)
      code.localGet(magnitude)
      code.localGet(limit)
      code.localGet(digit)
      code.op(WasmOpcode.i64Add)
      code.op(WasmOpcode.i64LtS)
      code.openIf()
      fail()
      code.end()
      code.localGet(magnitude)
      code.localGet(digit)
      code.op(WasmOpcode.i64Sub)
      code.localSet(magnitude)
    } else {
      // The previous magnitude was bounded by Int32.max+1; this
      // multiplication and addition cannot overflow the i64 carrier.
      code.localGet(magnitude)
      if argumentCount == 2 {
        code.localGet(1)
      } else {
        code.i64Const(10)
      }
      code.op(WasmOpcode.i64Mul)
      code.localGet(digit)
      code.op(WasmOpcode.i64Add)
      code.localTee(magnitude)
      code.localGet(limit)
      code.op(WasmOpcode.i64GtU)
      code.openIf()
      fail()
      code.end()
    }
    code.localGet(index)
    code.i64Const(1)
    code.op(WasmOpcode.i64Add)
    code.localSet(index)
    code.br(0)
    code.end()
    code.end()
    code.localGet(negative)
    code.i64Truthy()
    code.openIf(result: .i64)
    if wide {
      code.localGet(magnitude)
    } else {
      code.i64Const(0)
      code.localGet(magnitude)
      code.op(WasmOpcode.i64Sub)
    }
    code.elseBranch()
    if wide {
      code.i64Const(0)
      code.localGet(magnitude)
      code.op(WasmOpcode.i64Sub)
    } else {
      code.localGet(magnitude)
    }
    code.end()
    if wide {
      // Only a successful Long.MIN_VALUE collides with the nullable sentinel.
      emitHelperCall(&code, ctx: ctx, "__kk_wasm_box_long_sentinel", 1)
    }
  }
}
