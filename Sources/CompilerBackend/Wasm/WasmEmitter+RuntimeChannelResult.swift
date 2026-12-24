import CompilerCore
import Foundation

extension WasmRuntimeHelpers {
  static let channelResultHelperArities = [
    "__kk_channel_result_create": 3,
    "__kk_channel_result_status": 1,
    "__kk_channel_result_value_or_null": 1,
    "__kk_channel_result_cause": 1,
    "__kk_channel_result_get_or_throw": 1,
  ]

  private static var channelResultTypeID: Int64 {
    stableNominalTypeID("kotlinx.coroutines.channels.ChannelResult")
  }

  // ChannelOperationStatus: success=0, closed=1, cancelled=2, failed=3.
  // The pure result box contains the already-boxed element and a retained
  // close cause, not a Channel handle, queue or scheduler state.
  static func emitChannelResultCreateBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
    let raw = 3
    code.i64Const(5)
    code.i64Const(channelResultTypeID)
    emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
    code.localSet(raw)
    code.localGet(0)
    code.i64Const(3)
    code.op(WasmOpcode.i64GtU)
    code.openIf()
    emitStoreAtConst(&code, baseLocal: raw, byteOffset: 16, value: 3)
    code.elseBranch()
    emitStoreAt(&code, baseLocal: raw, byteOffset: 16, valueLocal: 0)
    code.end()
    emitStoreAt(&code, baseLocal: raw, byteOffset: 24, valueLocal: 1)
    code.localGet(2)
    code.i64Const(L.nullSentinel)
    code.op(WasmOpcode.i64Eq)
    code.openIf()
    emitStoreAtConst(&code, baseLocal: raw, byteOffset: 32, value: 0)
    code.elseBranch()
    emitStoreAt(&code, baseLocal: raw, byteOffset: 32, valueLocal: 2)
    code.end()
    code.localGet(raw)
  }

  static func emitChannelResultQueryBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, name: String
  ) {
    let throwing = name == "__kk_channel_result_get_or_throw"
    if throwing {
      code.i64Const(0)
      code.globalSet(ctx.thrownGlobal)
    }
    // The source wrappers may pass an erased value to status/cause.
    // Do not inspect an unrelated object's payload.
    code.localGet(0)
    code.globalGet(ctx.dataEndGlobal)
    code.i64Const(16)
    code.op(WasmOpcode.i64Add)
    code.op(WasmOpcode.i64LtU)
    code.localGet(0)
    code.globalGet(ctx.heapGlobal)
    code.i64Const(40)
    code.op(WasmOpcode.i64Sub)
    code.op(WasmOpcode.i64GtU)
    code.op(WasmOpcode.i32Or)
    code.openIf()
    emitInvalidChannelResult(&code, ctx: ctx, name: name)
    code.end()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
    code.i64Const(channelResultTypeID)
    code.op(WasmOpcode.i64Ne)
    code.openIf()
    emitInvalidChannelResult(&code, ctx: ctx, name: name)
    code.end()

    switch name {
    case "__kk_channel_result_status":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
    case "__kk_channel_result_value_or_null":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.op(WasmOpcode.i64Eqz)
      code.openIf(result: .i64)
      emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
      code.elseBranch()
      code.i64Const(L.nullSentinel)
      code.end()
    case "__kk_channel_result_cause":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
      code.i64Truthy()
      code.openIf(result: .i64)
      emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
      code.elseBranch()
      code.i64Const(L.nullSentinel)
      code.end()
    case "__kk_channel_result_get_or_throw":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.op(WasmOpcode.i64Eqz)
      code.openIf()
      emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
      code.op(WasmOpcode.return)
      code.end()
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.i64Const(1)
      code.op(WasmOpcode.i64Eq)
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.i64Const(2)
      code.op(WasmOpcode.i64Eq)
      code.op(WasmOpcode.i32Or)
      code.openIf()
      emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
      code.i64Truthy()
      code.openIf()
      emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
      code.globalSet(ctx.thrownGlobal)
      code.i64Const(0)
      code.op(WasmOpcode.return)
      code.end()
      emitLiteralString(
        &code, ctx: ctx, "Trying to call 'getOrThrow' on a channel closed without a cause")
      emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_state_exception_new_message")
      code.end()
      emitLiteralString(
        &code, ctx: ctx, "Trying to call 'getOrThrow' on a failed result of a non-closed channel")
      emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_state_exception_new_message")
    default:
      preconditionFailure("Unknown ChannelResult query")
    }
  }

  private static func emitInvalidChannelResult(
    _ code: inout WasmCode, ctx: WasmModuleContext, name: String
  ) {
    if name == "__kk_channel_result_get_or_throw" {
      emitLiteralString(&code, ctx: ctx, "ChannelResult is null")
      emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_state_exception_new_message")
    } else {
      code.i64Const(name == "__kk_channel_result_status" ? 3 : L.nullSentinel)
      code.op(WasmOpcode.return)
    }
  }
}
