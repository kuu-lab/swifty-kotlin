@testable import CompilerCore
import Foundation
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

    // Focused source applicability fixture; no native execution or fake
    // expected sum implementation. Deferred itself is the real bundled file.
    private func deferredSumContext(_ usage: String) throws -> CompilationContext {
        let ctx = makeContextFromSource(usage, includeStdlib: false)
        let deferred = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlinx/coroutines/Deferred.kt"
        })
        _ = ctx.sourceManager.addFile(path: deferred.path, contents: deferred.contents, origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(
            path: "__bundled_kotlin/collections/FocusedDeferredSums.kt", contents: Data("""
            package kotlin.collections
            public inline fun <T, R> List<T>.map(transform: (T) -> R): List<R> = null!!
            public external fun List<Int>.sum(): Int
            public external fun Iterable<Int>.sum(): Int
            public external fun Iterable<Long>.sum(): Long
            public external fun Iterable<Float>.sum(): Float
            public external fun Iterable<Double>.sum(): Double
            """.utf8), origin: .bundledStdlib
        )
        do { try runSema(ctx) } catch {
            guard ctx.diagnostics.hasError else { throw error }
        }
        return ctx
    }

    @Test
    func mappedDeferredElementsSelectNumericSumDeclarations() throws {
        let ctx = try deferredSumContext("""
        import kotlinx.coroutines.Deferred
        suspend fun ints(ds: List<Deferred<Int>>): Int = ds.map { it.await() }.sum()
        suspend fun longs(ds: List<Deferred<Long>>): Long = ds.map { it.await() }.sum()
        suspend fun floats(ds: List<Deferred<Float>>): Float = ds.map { it.await() }.sum()
        suspend fun doubles(ds: List<Deferred<Double>>): Double = ds.map { it.await() }.sum()
        fun safeLongs(xs: List<Long>?): Long? = xs?.sum()
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let names = ["kotlin", "collections", "sum"].map(ctx.interner.intern)
        let results = sema.bindings.callBindings.compactMap { expr, binding -> String? in
            guard sema.symbols.symbol(binding.chosenCallee)?.fqName == names,
                  let type = sema.bindings.exprTypes[expr] else { return nil }
            return sema.types.renderType(type)
        }.sorted()
        #expect(results == ["Double", "Float", "Int", "Long", "Long?"])
        // Int has a more-specific List declaration. Other widths must
        // select their declared Iterable<T> overload, including safe access.
        let receivers = sema.bindings.callBindings.compactMap { _, binding -> String? in
            guard sema.symbols.symbol(binding.chosenCallee)?.fqName == names,
                  let signature = sema.symbols.functionSignature(for: binding.chosenCallee),
                  let receiverType = signature.receiverType,
                  case let .classType(receiver) = sema.types.kind(of: receiverType),
                  let owner = sema.symbols.symbol(receiver.classSymbol) else { return nil }
            return ctx.interner.resolve(owner.name) + ":" + sema.types.renderType(signature.returnType)
        }.sorted()
        #expect(receivers == ["Iterable:Double", "Iterable:Float", "Iterable:Long", "Iterable:Long", "List:Int"])
    }

    @Test
    func erasedDeferredSumDoesNotGuessIntAndLexicalSumStillWins() throws {
        let rejected = try deferredSumContext("""
        import kotlinx.coroutines.Deferred
        suspend fun strings(ds: List<Deferred<String>>): Int = ds.map { it.await() }.sum()
        suspend fun erased(ds: List<Deferred<Any>>): Int = ds.map { it.await() }.sum()
        suspend fun nullable(ds: List<Deferred<Long?>>): Int = ds.map { it.await() }.sum()
        fun anyList(xs: List<Any>): Int = xs.sum()
        fun nullableAnyList(xs: List<Any?>): Int = xs.sum()
        """)
        #expect(rejected.errorDiagnostics.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0024", count: 5))
        let rejectedSema = try #require(rejected.sema)
        let bundledSum = ["kotlin", "collections", "sum"].map(rejected.interner.intern)
        #expect(!rejectedSema.bindings.callBindings.values.contains {
            rejectedSema.symbols.symbol($0.chosenCallee)?.fqName == bundledSum
        })

        let accepted = try deferredSumContext("""
        import kotlinx.coroutines.Deferred
        fun List<Any>.sum(): String = "lexical"
        suspend fun mapped(ds: List<Deferred<Any>>): String = ds.map { it.await() }.sum()
        fun direct(xs: List<Any>): String = xs.sum()
        """)
        #expect(!accepted.diagnostics.hasError, "\(accepted.diagnostics.diagnostics)")
        let acceptedSema = try #require(accepted.sema)
        let lexical = acceptedSema.symbols.lookupAll(fqName: [accepted.interner.intern("sum")])
        #expect(lexical.count == 1)
        let selected = try #require(lexical.first)
        #expect(acceptedSema.bindings.callBindings.values.filter { $0.chosenCallee == selected }.count == 2)
    }

    @Test
    func bareErasedSumNeedsApplicableDeclaration() throws {
        _ = try semaContext(from: """
        fun erased(xs: List<Any>): Int = xs.sum()
        fun nullable(xs: List<Any?>): Int = xs.sum()
        fun strings(xs: List<String>): Int = xs.sum()
        fun nullableInts(xs: List<Int?>): Int = xs.sum()
        fun <T> generic(xs: List<T>): Int = xs.sum()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 5)])

        let accepted = try semaContext(from: """
        fun ints(xs: List<Int>): Int = xs.sum()
        fun longs(xs: List<Long>): Long = xs.sum()
        fun lexical(xs: List<Any>): Int {
            fun List<Any>.sum(): Int = 7
            return xs.sum()
        }
        fun <T> generic(xs: List<T>): Int {
            fun <R> List<R>.sum(): Int = 8
            return xs.sum()
        }
        fun safe(xs: List<Any?>?): Int? {
            fun List<Any?>.sum(): Int = 9
            return xs?.sum()
        }
        """)
        let sema = try #require(accepted.sema)
        let localSums = sema.bindings.callBindings.values.filter {
            guard let symbol = sema.symbols.symbol($0.chosenCallee) else { return false }
            return symbol.flags.contains(.localFunction) && accepted.interner.resolve(symbol.name) == "sum"
        }
        #expect(localSums.count == 3)
    }

    @Test
    func typedDeferredSumKeepsLexicalOverloadScope() throws {
        let ctx = try deferredSumContext("""
        import kotlinx.coroutines.Deferred
        fun List<Int>.sum(): String = "int lexical"
        fun Iterable<Long>.sum(): String = "long lexical"
        suspend fun mappedInts(ds: List<Deferred<Int>>): String = ds.map { it.await() }.sum()
        suspend fun mappedLongs(ds: List<Deferred<Long>>): String = ds.map { it.await() }.sum()
        fun directInts(xs: List<Int>): String = xs.sum()
        fun directLongs(xs: List<Long>): String = xs.sum()
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let lexical = Set(sema.symbols.lookupAll(fqName: [ctx.interner.intern("sum")]))
        #expect(lexical.count == 2)
        #expect(sema.bindings.callBindings.values.filter { lexical.contains($0.chosenCallee) }.count == 4)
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
