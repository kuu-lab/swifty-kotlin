#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    private func expectJavaMethodDispatch(
        in context: CompilationContext,
        probe: String,
        owners: [String],
        method: String,
        arity: Int = 0,
        isVirtual: Bool = true,
        mustThrow: Bool = true
    ) throws {
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: probe, in: module, interner: context.interner)
        let targets = Set(owners.flatMap { owner in
            sema.symbols.lookupAll(fqName: ["java", "io", owner, method].map(context.interner.intern))
        }.filter { sema.symbols.functionSignature(for: $0)?.parameterTypes.count == arity })
        try #require(!targets.isEmpty, "Expected declarations for \(owners).\(method)/\(arity)")
        let linkedNames = Set(targets.compactMap { sema.symbols.externalLinkName(for: $0) }.map(context.interner.intern))
        func matches(_ symbol: SymbolID?, _ callee: InternedString) -> Bool {
            if let symbol { return targets.contains(symbol) }
            return linkedNames.contains(callee)
        }
        let virtual = body.compactMap { instruction -> Bool? in
            guard case let .virtualCall(symbol, callee, _, _, _, canThrow, _, _) = instruction,
                  matches(symbol, callee) else { return nil }
            return canThrow
        }
        let direct = body.contains { instruction in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction else { return false }
            return matches(symbol, callee)
        }
        if isVirtual {
            #expect(virtual.count == 1, "\(probe) must dispatch \(method) virtually")
            if mustThrow { #expect(virtual == [true], "\(probe) must propagate throws") }
            #expect(!direct, "\(probe) must not fall back to a direct call")
        } else {
            #expect(direct, "\(probe) must call its own \(method) declaration directly")
            #expect(virtual.isEmpty)
        }
    }

    @Test
    func inputStreamReadOnBaseTypedReceiverDispatchesVirtually() throws {
        let context = try kirContext(from: """
        import java.io.InputStream
        fun probe(s: InputStream): Int = s.read()
        """, includeStdlib: true)
        try expectJavaMethodDispatch(in: context, probe: "probe", owners: ["InputStream"], method: "read")
    }

    @Test
    func streamBoxNominalReceiverAlsoDispatchesVirtually() throws {
        let context = try kirContext(from: """
        import java.io.ByteArrayInputStream
        import java.io.OutputStream
        import java.io.Writer
        fun bytesProbe(s: ByteArrayInputStream): Int = s.read()
        fun outProbe(s: OutputStream) { s.close() }
        fun writerProbe(w: Writer) { w.flush() }
        """, includeStdlib: true)
        try expectJavaMethodDispatch(
            in: context, probe: "bytesProbe", owners: ["ByteArrayInputStream", "InputStream"],
            method: "read", mustThrow: false
        )
        try expectJavaMethodDispatch(in: context, probe: "outProbe", owners: ["OutputStream"], method: "close")
        try expectJavaMethodDispatch(in: context, probe: "writerProbe", owners: ["Writer"], method: "flush")
    }

    @Test
    func writerWriteAndCloseOnBaseTypedReceiverDispatchVirtually() throws {
        let context = try kirContext(from: """
        import java.io.Writer
        fun writeProbe(w: Writer, text: String) { w.write(text) }
        fun closeProbe(w: Writer) { w.close() }
        """, includeStdlib: true)
        try expectJavaMethodDispatch(in: context, probe: "writeProbe", owners: ["Writer"], method: "write", arity: 1)
        try expectJavaMethodDispatch(in: context, probe: "closeProbe", owners: ["Writer"], method: "close")
    }

    @Test
    func sequenceInputStreamOwnMemberStaysDirect() throws {
        let context = try kirContext(from: """
        import java.io.SequenceInputStream
        fun seqProbe(s: SequenceInputStream): Int = s.read()
        """, includeStdlib: true)
        try expectJavaMethodDispatch(
            in: context, probe: "seqProbe", owners: ["SequenceInputStream"], method: "read", isVirtual: false
        )
    }

    private func allVtableMethodRegistrations(
        in module: KIRModule,
        interner: StringInterner
    ) -> [(slot: Int64, method: SymbolID)] {
        findAllKIRFunctions(in: module).flatMap { function in
            var intConstants: [KIRExprID: Int64] = [:]
            var symbolConstants: [KIRExprID: SymbolID] = [:]
            for instruction in function.body {
                if case let .constValue(result, .intLiteral(value)) = instruction {
                    intConstants[result] = value
                }
                if case let .constValue(result, .symbolRef(symbol)) = instruction {
                    symbolConstants[result] = symbol
                }
            }
            return function.body.compactMap { instruction -> (slot: Int64, method: SymbolID)? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "__kk_object_register_vtable_method",
                      arguments.count == 3,
                      let slot = intConstants[arguments[1]],
                      let method = symbolConstants[arguments[2]]
                else { return nil }
                return (slot, method)
            }
        }
    }

    @Test
    func writerWriteOverrideRegistersRawABIBridgeInVtableSlot() throws {
        TestStdlibCache.shared.prepare()
        let context = try kirContext(from: """
        import java.io.BufferedWriter
        import java.io.StringWriter
        import java.io.Writer

        class RecordingWriter(w: Writer) : BufferedWriter(w) {
            override fun write(text: String) {}
        }
        fun probe(): Writer = RecordingWriter(StringWriter())
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let interner = context.interner

        let writerWrite = try #require(sema.symbols.lookupAll(fqName: [
            interner.intern("java"), interner.intern("io"), interner.intern("Writer"),
            interner.intern("write"),
        ]).first { symbol in
            sema.symbols.symbol(symbol)?.kind == .function
        })
        let nominal = try #require(sema.symbols.lookup(fqName: [
            interner.intern("RecordingWriter"),
        ]))
        let slot = try #require(
            sema.symbols.nominalLayout(for: nominal)?.vtableSlots[writerWrite].map(Int64.init)
        )

        let slotRegistrations = allVtableMethodRegistrations(in: module, interner: interner)
            .filter { $0.slot == slot }
        #expect(!slotRegistrations.isEmpty)

        let overrideSymbols = sema.symbols.lookupAll(fqName: [
            interner.intern("RecordingWriter"), interner.intern("write"),
        ]).filter { sema.symbols.symbol($0)?.kind == .function }
        try #require(overrideSymbols.count == 1)
        let overrideSymbol = try #require(overrideSymbols.first)
        let implementation = try #require(module.arena.function(for: overrideSymbol))
        #expect(implementation.symbol == overrideSymbol)
        let registeredFunctions = slotRegistrations.compactMap {
            module.arena.function(for: $0.method)
        }
        let bridges = registeredFunctions.filter { function in
            function.symbol != overrideSymbol && function.body.contains { instruction in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else {
                    return false
                }
                return symbol == overrideSymbol && arguments.count == 2
            }
        }
        #expect(
            !bridges.isEmpty,
            "the String-typed Writer.write slot must register a raw-ABI bridge to RecordingWriter.write"
        )
        for bridge in bridges {
            #expect(
                bridge.params.count == 2
                    && bridge.params[1].type == sema.types.intType,
                "bridge must present the raw dispatch ABI (receiver, raw text word): \(bridge.params.map(\.type))"
            )
        }
        let externalLinkNames = slotRegistrations.compactMap {
            sema.symbols.externalLinkName(for: $0.method)
        }
        #expect(
            !externalLinkNames.contains("__kk_buffered_writer_write"),
            "the runtime box bridge belongs only to box registrations, not the Kotlin override slot"
        )
    }
}

extension BuildKIRRegressionTests {

    @Test
    func suspendLambdaWithValueClassSpilledFieldPassesVerifier() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try loweringContext(from: """
        import kotlin.coroutines.*
        import kotlin.coroutines.intrinsics.*

        private val completion = object : Continuation<Any?> {
            override val context: CoroutineContext = EmptyCoroutineContext
            override fun resumeWith(result: Result<Any?>) { result.getOrThrow() }
        }

        @JvmInline
        value class Offset(val packed: Long)

        private suspend fun suspendHere(): String = suspendCoroutineUninterceptedOrReturn { c ->
            c.resume("K")
            COROUTINE_SUSPENDED
        }

        private fun builder(c: suspend () -> Unit) {
            c.startCoroutine(completion)
        }

        private var result = ""

        fun box(): String {
            builder {
                val a = Offset(7L)
                val s = suspendHere()
                result += "O" + s + a.packed
            }
            builder {
                val b = Offset(9L)
                val s = suspendHere()
                result += "-" + s + b.packed
            }
            if (result != "OK7-K9") return "FAIL: $result"
            return "OK"
        }

        fun main() { println(box()) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func externalLoopJumpAnonymousFunctionStaysInlineOnlyPassesVerifier() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try loweringContext(from: """
        inline fun foo(block: () -> Unit) = block()
        inline fun useBoth(a: () -> Unit, b: () -> Unit) { a(); b() }

        fun main() {
            var i = 0
            outer@ while (i < 5) {
                i++
                foo(fun() { if (i == 2) continue@outer })
                useBoth(fun() { if (i == 4) continue@outer }, fun() {})
            }
            println("done i=" + i)
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        var markerCount = 0
        for function in findAllKIRFunctions(in: module) {
            for instruction in function.body {
                guard case let .jump(target) = instruction,
                      KIRExternalLoopJump.label(for: target) != nil
                else { continue }
                markerCount += 1
                #expect(
                    function.isInlineOnly,
                    "external-loop jump marker escaped into non-inline \(ctx.interner.resolve(function.name))"
                )
            }
        }
        #expect(markerCount > 0, "expected at least one external-loop jump marker to be exercised")
    }

    @Test
    func headMemberCallsOnSequenceAndLazyListPassesVerifier() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try loweringContext(from: """
        fun <T> Sequence<T>.head(): T = this.iterator().next()
        fun <T> List<T>.headOrNull(): T? = this.firstOrNull()

        sealed class Cakes<out T> {
            abstract fun head(): T
            abstract fun tail(): Cakes<T>
        }
        data class Cons<T>(val v: T, val rest: Cakes<T>) : Cakes<T>() {
            override fun head(): T = v
            override fun tail(): Cakes<T> = rest
        }
        object EmptyCakes : Cakes<Nothing>() {
            override fun head(): Nothing = throw NoSuchElementException()
            override fun tail(): Cakes<Nothing> = this
        }

        fun main() {
            println(sequenceOf(1, 2, 3).head())
            println(listOf(4, 5, 6).headOrNull())
            val cakes: Cakes<Int> = Cons(7, Cons(8, EmptyCakes))
            println(cakes.head())
            println(cakes.tail().head())
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        for function in findAllKIRFunctions(in: module) {
            for instruction in function.body {
                guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction else { continue }
                if ctx.interner.resolve(callee) == "head" {
                    #expect(symbol != nil, "bare `head` callee in \(ctx.interner.resolve(function.name))")
                }
            }
        }
    }

    @Test
    func reflectInvokeConstructorWithDefaultsPassesVerifier() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try loweringContext(from: """
        import kotlin.reflect.*

        class Cake(val layers: Int = 2, val filling: String = "cream") {
            fun describe() = "cake(${'$'}layers,${'$'}filling)"
        }

        fun main() {
            val k: KFunction<Cake> = ::Cake
            println(k.call(3, "jam").describe())
            println(k.callBy(mapOf()).describe())
            println(k.callBy(mapOf(k.parameters[0] to 5)).describe())
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func suspendCoroutineInsideNestedSuspendLambdaPassesVerifier() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try loweringContext(from: """
        import kotlin.coroutines.*

        object EmptyContinuation : Continuation<Unit> {
            override val context: CoroutineContext = EmptyCoroutineContext
            override fun resumeWith(result: kotlin.Result<Unit>) { result.getOrThrow() }
        }
        fun builder(c: suspend () -> Unit) { c.startCoroutine(EmptyContinuation) }

        suspend fun <T> List<T>.onEach(c: suspend (T) -> Unit) { for (e in this) c(e) }
        var c: Continuation<Any>? = null

        fun main() {
            var res = ""
            builder {
                listOf("O", "K").onEach { res += suspendCoroutine<String> { cont ->
                    @Suppress("UNCHECKED_CAST")
                    c = cont as Continuation<Any>
                } }
            }
            c?.resume("O")
            c?.resume("K")
            println(res)
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        for function in findAllKIRFunctions(in: module) {
            for instruction in function.body {
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { continue }
                let calleeName = ctx.interner.resolve(callee)
                #expect(
                    calleeName != "<suspendCoroutineUninterceptedOrReturn>"
                        && calleeName != "suspendCoroutineUninterceptedOrReturn",
                    "unlowered suspend intrinsic in \(ctx.interner.resolve(function.name))"
                )
            }
        }
    }
}
#endif
