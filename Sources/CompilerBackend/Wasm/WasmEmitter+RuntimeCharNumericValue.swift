import CompilerCore
import RuntimeABI

extension WasmRuntimeHelpers {
  /// Java numeric values use the same versioned table as Native, not the
  /// host Swift/ICU Unicode version. Binary search the inclusive ranges.
  static func emitCharNumericValueBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
    let offset = ctx.dataOffset(for: JavaCharacterNumericData.littleEndianBytes)
    code.localGet(0)
    code.i64Const(0x10FFFF)
    code.op(WasmOpcode.i64GtU)
    code.openIf()
    code.i64Const(-1)
    code.op(WasmOpcode.return)
    code.end()
    emitCharRangeLookup(
      &code, offset: offset, recordCount: JavaCharacterNumericData.records.count / 4,
      emitHit: { code, address, lower in
        code.localGet(address)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Load(offset: 8, align: 2)
        code.op(WasmOpcode.i64ExtendI32S)
        code.localGet(0)
        code.localGet(lower)
        code.op(WasmOpcode.i64Sub)
        code.localGet(address)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Load(offset: 12, align: 2)
        code.op(WasmOpcode.i64ExtendI32S)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
      },
      emitMiss: { $0.i64Const(-1) }
    )
  }

  /// Canonical Char code bridges mirror the Native single-scalar mapping
  /// policy, including its -1 sentinel for invalid or absent simple mappings.
  static func emitCharSimpleCaseBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, kind: UnicodeSimpleCaseData.Kind
  ) {
    code.localGet(0)
    code.i64Const(0x80)
    code.op(WasmOpcode.i64LtU)
    code.openIf()
    switch kind {
    case .upper, .title: emitCharCaseBody(&code, upper: true)
    case .lower: emitCharCaseBody(&code, upper: false)
    }
    code.op(WasmOpcode.return)
    code.end()

    code.localGet(0)
    code.i64Const(0x10FFFF)
    code.op(WasmOpcode.i64GtU)
    code.localGet(0)
    code.i64Const(0xD800)
    code.op(WasmOpcode.i64Sub)
    code.i64Const(0x7FF)
    code.op(WasmOpcode.i64LeU)
    code.op(WasmOpcode.i32Or)
    code.openIf()
    code.i64Const(-1)
    code.op(WasmOpcode.return)
    code.end()

    let offset = ctx.dataOffset(for: UnicodeSimpleCaseData.littleEndianBytes(for: kind))
    emitCharRangeLookup(
      &code, offset: offset, recordCount: UnicodeSimpleCaseData.records(for: kind).count / 4,
      emitHit: { code, address, lower in
        code.localGet(0)
        code.localGet(lower)
        code.op(WasmOpcode.i64Sub)
        code.localGet(address)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Load(offset: 8, align: 2)
        code.op(WasmOpcode.i64ExtendI32U)
        code.op(WasmOpcode.i64RemU)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.localGet(address)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Load(offset: 12, align: 2)
        code.op(WasmOpcode.i64ExtendI32S)
        code.localTee(lower)
        code.i64Const(Int64(Int32.min))
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.i64Const(-1)
        code.elseBranch()
        code.localGet(0)
        code.localGet(lower)
        code.op(WasmOpcode.i64Add)
        code.end()
        code.elseBranch()
        code.localGet(0)
        code.end()
      },
      emitMiss: { $0.localGet(0) }
    )
  }

  /// Public Char aliases return the original UTF-16 unit when the canonical
  /// bridge has no simple mapping. Keep non-Char raw words unchanged.
  static func emitCharSimpleCaseAliasBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int,
    kind: UnicodeSimpleCaseData.Kind
  ) {
    code.localGet(0)
    code.i64Const(0xFFFF)
    code.op(WasmOpcode.i64GtU)
    code.openIf()
    code.localGet(0)
    code.op(WasmOpcode.return)
    code.end()
    code.localGet(0)
    let bridge: String
    switch kind {
    case .upper: bridge = "__kk_char_uppercase_code"
    case .lower: bridge = "__kk_char_lowercase_code"
    case .title: bridge = "__kk_char_titlecase_code"
    }
    emitHelperCall(&code, ctx: ctx, bridge, 1)
    code.localTee(argumentCount)
    code.i64Const(0)
    code.op(WasmOpcode.i64LtS)
    code.openIf(result: .i64)
    code.localGet(0)
    if case .title = kind {
      emitHelperCall(&code, ctx: ctx, "__kk_wasm_char_upper", 1)
    }
    code.elseBranch()
    code.localGet(argumentCount)
    code.end()
  }

  /// Search sorted, non-overlapping 16-byte records. Both emitters use
  /// the same inclusive bounds and preserve their own hit/miss semantics.
  private static func emitCharRangeLookup(
    _ code: inout WasmCode, offset: Int64, recordCount: Int,
    emitHit: (inout WasmCode, Int, Int) -> Void,
    emitMiss: (inout WasmCode) -> Void
  ) {
    let low = 1
    let high = 2
    let middle = 3
    let address = 4
    let lower = 5
    code.i64Const(0)
    code.localSet(low)
    code.i64Const(Int64(recordCount))
    code.localSet(high)
    code.openBlock()
    code.openLoop()
    code.localGet(low)
    code.localGet(high)
    code.op(WasmOpcode.i64GeU)
    code.brIf(1)
    code.localGet(low)
    code.localGet(high)
    code.op(WasmOpcode.i64Add)
    code.i64Const(1)
    code.op(WasmOpcode.i64ShrU)
    code.localTee(middle)
    code.i64Const(16)
    code.op(WasmOpcode.i64Mul)
    code.i64Const(offset)
    code.op(WasmOpcode.i64Add)
    code.localTee(address)
    code.op(WasmOpcode.i32WrapI64)
    code.i32Load(offset: 0, align: 2)
    code.op(WasmOpcode.i64ExtendI32U)
    code.localTee(lower)
    code.localGet(0)
    code.op(WasmOpcode.i64GtU)
    code.openIf()
    code.localGet(middle)
    code.localSet(high)
    code.elseBranch()
    code.localGet(address)
    code.op(WasmOpcode.i32WrapI64)
    code.i32Load(offset: 4, align: 2)
    code.op(WasmOpcode.i64ExtendI32U)
    code.localGet(0)
    code.op(WasmOpcode.i64LtU)
    code.openIf()
    code.localGet(middle)
    code.i64Const(1)
    code.op(WasmOpcode.i64Add)
    code.localSet(low)
    code.elseBranch()
    emitHit(&code, address, lower)
    code.op(WasmOpcode.return)
    code.end()
    code.end()
    code.br(0)
    code.end()
    code.end()
    emitMiss(&code)
  }
}
