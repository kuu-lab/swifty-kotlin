@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineReturnDeclarationIdentityTests {
    @Test(arguments: [false, true])
    func deferredAwaitUsesClassElementType(bundled: Bool) throws {
        let usage = """
        import kotlinx.coroutines.Deferred
        suspend fun intValue(d: Deferred<Int>): Int = d.await()
        suspend fun longValue(d: Deferred<Long>): Long { val v = d.await(); return v }
        suspend fun doubleValue(d: Deferred<Double>): Double = d.await()
        suspend fun nullableValue(d: Deferred<Long?>): Long? = d.await()
        suspend fun safeValue(d: Deferred<Float>?): Float? = d?.await()
        suspend fun stringValue(d: Deferred<String>): String = d.await()
        suspend fun Deferred<Int>.implicitAwait(): Int = await()
        class Ordinary { fun await(): String = "ordinary" }
        fun ordinary(d: Ordinary): String = d.await()
        """
        let ctx = makeContextFromSource(usage, includeStdlib: false)
        if bundled {
            let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
                $0.path == "__bundled_kotlinx/coroutines/Deferred.kt"
            })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = ["kotlinx", "coroutines", "Deferred"].map(ctx.interner.intern)
        let nominal = try #require(sema.symbols.lookupNominal(fqName: owner))
        let parameters = sema.types.nominalTypeParameterSymbols(for: nominal)
        #expect(parameters.count == 1)
        #expect(sema.types.nominalTypeParameterVariances(for: nominal) == [.out])
        let targets = sema.symbols.lookupAll(fqName: owner + [ctx.interner.intern("await")])
        #expect(targets.count == 1)
        let awaitSymbol = try #require(targets.first)
        let signature = try #require(sema.symbols.functionSignature(for: awaitSymbol))
        #expect(signature.isSuspend)
        #expect(signature.typeParameterSymbols == parameters)
        #expect(signature.classTypeParameterCount == 1)
        #expect(sema.symbols.isSourceBackedSymbol(awaitSymbol) == bundled)
        let parameter = try #require(parameters.first)
        guard case let .typeParam(returnParameter) = sema.types.kind(of: signature.returnType) else {
            Issue.record("Deferred.await must return its class element parameter")
            return
        }
        #expect(returnParameter.symbol == parameter)
        let callTypes = sema.bindings.callBindings.compactMap { expr, binding -> String? in
            guard binding.chosenCallee == awaitSymbol, let type = sema.bindings.exprTypes[expr] else { return nil }
            return sema.types.renderType(type)
        }.sorted()
        #expect(callTypes == ["Double", "Float?", "Int", "Int", "Long", "Long?", "String"].sorted())
        let ordinary = try #require(sema.symbols.lookup(fqName: ["Ordinary", "await"].map(ctx.interner.intern)))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == ordinary })
    }

    @Test
    func bootstrapDeferredAwaitRejectsIncompatibleAndNonSuspendUsage() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.Deferred
        suspend fun wrong(d: Deferred<String>): Long = d.await()
        suspend fun unknown(d: Deferred<*>): Long = d.await()
        fun outside(d: Deferred<Int>): Int = d.await()
        """, expecting: [.error(count: 3)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code).sorted() == [
            "KSWIFTK-SEMA-0308", "KSWIFTK-SEMA-0469", "KSWIFTK-SEMA-0469",
        ])
    }

    @Test
    func sameNamedOrdinaryFunctionsRetainDeclaredReturnType() throws {
        let ctx = try semaContext(from: """
        package sample
        fun coroutineScope(block: () -> Int): String = "context"
        fun supervisorScope(block: () -> Int): String = "supervisor"
        fun selectedContext(): String = coroutineScope { 1 }
        fun selectedSupervisor(): String = supervisorScope { 2 }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = Set(["coroutineScope", "supervisorScope"].map(ctx.interner.intern))
        var checked = 0
        for i in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(i))
            guard case let .call(callee, _, args, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  names.contains(name), args.count == 1
            else { continue }
            let chosen = try #require(sema.bindings.callBindings[id]?.chosenCallee)
            #expect(sema.symbols.symbol(chosen)?.fqName == [ctx.interner.intern("sample"), name])
            #expect(sema.bindings.exprTypes[id] == sema.types.stringType)
            checked += 1
        }
        #expect(checked == 2)
    }

    @Test
    func deferredAwaitUsesSelectedDeclaredReceiverType() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.Deferred as Task

        suspend fun CoroutineScope.invalid(): Long {
            val widenedInvalid: Task<Any> = async { 1L }
            return widenedInvalid.await()
        }
        suspend fun CoroutineScope.valid(): Any {
            val widenedValid: Task<Any> = async { 1L }
            return widenedValid.await()
        }
        suspend fun CoroutineScope.inferred(): Long {
            val inferred = async { 1L }
            return inferred.await()
        }
        suspend fun CoroutineScope.mutableInvalid(): Long {
            var mutableInvalid: Task<Any> = async { 1L }
            mutableInvalid = async { "hello" }
            return mutableInvalid.await()
        }
        suspend fun CoroutineScope.nullable(): Any? {
            val nullable: Task<Any?> = async { 1L }
            return nullable.await()
        }
        suspend fun CoroutineScope.star(): Any? {
            val star: Task<*> = async { 1L }
            return star.await()
        }
        suspend fun CoroutineScope.safe(): Any? {
            val safe: Task<Any>? = async { 1L }
            return safe?.await()
        }
        suspend fun CoroutineScope.number(): Number {
            val number: Task<Number> = async { 1L }
            return number.await()
        }
        """, expecting: [.error("KSWIFTK-SEMA-0469", count: 2)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var checked = 0
        var invalidRanges: [SourceRange] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let receiver: ExprID
            let member: InternedString
            let range: SourceRange
            let safe: Bool
            switch ast.arena.expr(id) {
            case let .memberCall(r, n, _, _, sr): (receiver, member, range, safe) = (r, n, sr, false)
            case let .safeMemberCall(r, n, _, _, sr): (receiver, member, range, safe) = (r, n, sr, true)
            default: continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  ctx.interner.resolve(member) == "await",
                  case let .nameRef(receiverName, _) = ast.arena.expr(receiver)
            else { continue }
            let name = ctx.interner.resolve(receiverName)
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) ==
                ["kotlinx", "coroutines", "Deferred", "await"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.substitutedTypeArguments.count == 1)
            let argument = try #require(binding.substitutedTypeArguments.first)
            switch name {
            case "widenedInvalid", "widenedValid", "safe":
                #expect(argument == sema.types.anyType)
            case "inferred":
                #expect(argument == sema.types.longType)
            case "mutableInvalid":
                #expect(argument == sema.types.stringType)
            case "nullable", "star":
                #expect(argument == sema.types.nullableAnyType)
            case "number":
                guard case let .classType(number) = sema.types.kind(of: argument) else {
                    Issue.record("Expected declared Number type")
                    continue
                }
                #expect(sema.symbols.symbol(number.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "Number"])
            default:
                Issue.record("Unexpected await receiver")
            }
            #expect(sema.bindings.exprType(for: id) == (safe ? sema.types.makeNullable(argument) : argument))
            if name == "widenedInvalid" || name == "mutableInvalid" {
                invalidRanges.append(range)
            }
            checked += 1
        }
        #expect(checked == 8)
        #expect(invalidRanges.count == 2)
        #expect(ctx.errorDiagnostics.count == 2)
        #expect(ctx.errorDiagnostics.allSatisfy { diagnostic in
            diagnostic.primaryRange.map { diagnosticRange in
                invalidRanges.contains { diagnosticRange.contains($0) }
            } == true
        })
    }

}
