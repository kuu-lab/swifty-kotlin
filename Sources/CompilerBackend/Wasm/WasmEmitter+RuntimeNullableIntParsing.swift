import CompilerCore
import Foundation

extension WasmRuntimeHelpers {
  /// The nullable decimal Int bridge has a concrete signed 32-bit result.
  /// Read Kotlin UTF-16 Char units, including non-ASCII decimal digits,
  /// without interpreting a minus sign as an unsigned magnitude.
  static func emitStringParseIntOrNull32Body(_ code: inout WasmCode, ctx: WasmModuleContext) {
    let index = 1
    let length = 2
    let digit = 3
    let negative = 4
    let magnitude = 5
    let limit = 6
    func fail() {
      code.i64Const(L.nullSentinel)
      code.op(WasmOpcode.return)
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

    code.i64Const(2_147_483_647)
    code.localGet(negative)
    code.op(WasmOpcode.i64Add)
    code.localSet(limit)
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
    code.i64Const(9)
    code.op(WasmOpcode.i64GtU)
    code.openIf()
    fail()
    code.end()
    // The previous magnitude was bounded by Int32.max+1; this
    // multiplication and addition cannot overflow the i64 carrier.
    code.localGet(magnitude)
    code.i64Const(10)
    code.op(WasmOpcode.i64Mul)
    code.localGet(digit)
    code.op(WasmOpcode.i64Add)
    code.localTee(magnitude)
    code.localGet(limit)
    code.op(WasmOpcode.i64GtU)
    code.openIf()
    fail()
    code.end()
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
    code.i64Const(0)
    code.localGet(magnitude)
    code.op(WasmOpcode.i64Sub)
    code.elseBranch()
    code.localGet(magnitude)
    code.end()
  }
}
