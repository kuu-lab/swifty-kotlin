@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import RuntimeABI
import Testing

@Suite
struct CoroutineExceptionHandlerDispatchTests {
    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI])
    func userAndFactoryHandlerUseExistingInterfaceContract(target: TargetTriple) throws {
        let path = "/virtual/exception-handler-dispatch.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, target: target)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import kotlin.coroutines.CoroutineContext
            import kotlinx.coroutines.CoroutineExceptionHandler

            class UserHandler : CoroutineExceptionHandler {
                override val key: CoroutineContext.Key<*> get() = CoroutineExceptionHandler
                var count: Int = 0
                override fun handleException(context: CoroutineContext, exception: Throwable) {
                    count += 1
                }
            }
            fun dispatch(handler: CoroutineExceptionHandler, context: CoroutineContext, e: Throwable) {
                handler.handleException(context, e)
            }
            fun safe(handler: CoroutineExceptionHandler?, context: CoroutineContext, e: Throwable) {
                handler?.handleException(context, e)
            }
            fun CoroutineExceptionHandler.implicit(context: CoroutineContext, e: Throwable) {
                handleException(context, e)
            }
            fun probe(context: CoroutineContext, e: Throwable): Int {
                val handler = UserHandler()
                dispatch(handler, context, e)
                var count = 0
                dispatch(CoroutineExceptionHandler { _, _ -> count += 1 }, context, e)
                return handler.count + count
            }
            """.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("kotlinx.coroutines.CoroutineExceptionHandler"))
        let member = try #require(ctx.symbol("kotlinx.coroutines.CoroutineExceptionHandler.handleException"))
        try LoweringPhase().run(ctx)
        let module = try #require(ctx.kir)
        let expectedID = RuntimeTypeCheckToken.stableNominalTypeID(symbol: owner, sema: sema, interner: ctx.interner)
        let slot = RuntimeCoroutineInterfaceSlots.ExceptionHandler.handleException
        let isWasm = target == .wasmWASI
        #expect(sema.symbols.externalLinkName(for: member) == (isWasm ? "kk_exception_handler_invoke" : nil))
        for name in ["dispatch", "safe", "implicit"] {
            let function = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
                guard case let .function(function) = entry, ctx.interner.resolve(function.name) == name else { return nil }
                return function
            }.first)
            if isWasm {
                #expect(function.body.contains {
                    guard case let .call(symbol, callee, args, _, _, _, _, _) = $0 else { return false }
                    return symbol == member && ctx.interner.resolve(callee) == "kk_exception_handler_invoke" && args.count == 3
                })
            } else {
                #expect(function.body.contains {
                    guard case let .virtualCall(symbol, _, _, args, _, canThrow, _, dispatch) = $0,
                          case let .itableDynamic(interfaceTypeID, methodSlot) = dispatch else { return false }
                    return symbol == member && interfaceTypeID == expectedID && methodSlot == slot
                        && args.count == 2 && canThrow
                })
            }
        }
    }
}
