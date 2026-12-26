@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineOverloadDeclarationIdentityTests {
    @Test
    func ordinaryOverloadDoesNotAcquireSuspendOverloadsStateMachine() throws {
        let ctx = try kirContext(from: """
        package sample
        fun pick(x: Int): Int = x + 1
        suspend fun pick(x: String): String = x
        suspend fun user(): Int = pick(7)
        suspend fun userSuspend(): String = pick("valid")
        """, emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let ordinary = try #require(functions.first {
            $0.name == ctx.interner.intern("pick") && !$0.isSuspend
        })
        let pass = CoroutineLoweringPass()
        let symbols = Set(functions.filter(\.isSuspend).map(\.symbol))
        let names = Set(functions.filter(\.isSuspend).map(\.name))
        let policy = SuspendCallIdentityPolicy(
            ordinaryFunctionSymbols: Set(functions.filter { !$0.isSuspend }.map(\.symbol))
        )
        for (name, expectedTransitions) in [("user", 0), ("userSuspend", 1)] {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            let plan = pass.analyzeSuspendLoweringPlan(
                originalBody: function.body, module: module,
                suspendFunctionSymbols: symbols, suspendFunctionNames: names,
                runtimeSuspendCallNames: [], identityPolicy: policy
            )
            #expect(plan.transitionsByResumeLabel.count == expectedTransitions)
        }

        try pass.run(module: module, ctx: makeKIRContext(from: ctx))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let loweredOrdinaryCaller = try #require(module.arena.declarations.compactMap {
            declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }.first { function in
            function.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == ordinary.symbol
            }
        })
        #expect(!loweredOrdinaryCaller.body.contains {
            if case .returnIfEqual = $0 { return true }
            return false
        })
    }

    @Test
    func ordinaryYieldNameDoesNotAcquireSuspensionPoint() throws {
        let ctx = try kirContext(from: [
            """
            package sample
            fun yield(): Int = 7
            suspend fun user(): Int = yield()
            """,
            """
            package kotlinx.coroutines
            suspend fun yield(): Unit {}
            suspend fun canonicalUser(): Unit = yield()
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let ordinary = try #require(functions.first {
            $0.name == ctx.interner.intern("yield") && !$0.isSuspend
        })
        let pass = CoroutineLoweringPass()
        let symbols = Set(functions.filter(\.isSuspend).map(\.symbol))
        let names = Set(functions.filter(\.isSuspend).map(\.name))
        let policy = SuspendCallIdentityPolicy(
            ordinaryFunctionSymbols: Set(functions.filter { !$0.isSuspend }.map(\.symbol)),
            ordinarySourceMarkerCallees: [ordinary.name]
        )
        for (name, expectedTransitions) in [("user", 0), ("canonicalUser", 1)] {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            let plan = pass.analyzeSuspendLoweringPlan(
                originalBody: function.body, module: module,
                suspendFunctionSymbols: symbols, suspendFunctionNames: names,
                runtimeSuspendCallNames: [ordinary.name], identityPolicy: policy
            )
            #expect(plan.transitionsByResumeLabel.count == expectedTransitions)
        }

        try pass.run(module: module, ctx: makeKIRContext(from: ctx))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let loweredOrdinaryCaller = try #require(module.arena.declarations.compactMap {
            declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }.first { function in
            function.body.contains { instruction in
                guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction else { return false }
                return symbol == ordinary.symbol && callee == ordinary.name && arguments.isEmpty
            }
        })
        #expect(!loweredOrdinaryCaller.body.contains {
            if case .returnIfEqual = $0 { return true }
            return false
        })
    }
}
