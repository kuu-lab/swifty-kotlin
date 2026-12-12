#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    private func virtualCallNamesAndCanThrow(
        from body: [KIRInstruction],
        interner: StringInterner
    ) -> [(String, Bool)] {
        body.compactMap { instruction in
            guard case let .virtualCall(_, callee, _, _, _, canThrow, _, _) = instruction else {
                return nil
            }
            return (interner.resolve(callee), canThrow)
        }
    }

    @Test
    func inputStreamReadOnBaseTypedReceiverDispatchesVirtually() throws {
        let source = """
        import java.io.InputStream
        fun probe(s: InputStream): Int = s.read()
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let virtuals = virtualCallNamesAndCanThrow(from: body, interner: ctx.interner)
        #expect(
            virtuals.contains { $0.0 == "__kk_input_stream_read" && $0.1 },
            "probe: expected throwing virtual __kk_input_stream_read, virtual=\(virtuals), direct=\(extractCallees(from: body, interner: ctx.interner))"
        )
    }

    @Test
    func streamBoxNominalReceiverAlsoDispatchesVirtually() throws {
        let source = """
        import java.io.ByteArrayInputStream
        import java.io.OutputStream
        import java.io.Writer
        fun bytesProbe(s: ByteArrayInputStream): Int = s.read()
        fun outProbe(s: OutputStream) { s.close() }
        fun writerProbe(w: Writer) { w.flush() }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        let bytesBody = try findKIRFunctionBody(named: "bytesProbe", in: module, interner: ctx.interner)
        #expect(
            extractVirtualCallees(from: bytesBody, interner: ctx.interner).contains("__kk_input_stream_read"),
            "bytesProbe: \(extractCallees(from: bytesBody, interner: ctx.interner))"
        )

        let outBody = try findKIRFunctionBody(named: "outProbe", in: module, interner: ctx.interner)
        #expect(
            virtualCallNamesAndCanThrow(from: outBody, interner: ctx.interner)
                .contains { $0.0 == "__kk_output_stream_close_throwing" && $0.1 },
            "outProbe: \(extractCallees(from: outBody, interner: ctx.interner))"
        )

        let writerBody = try findKIRFunctionBody(named: "writerProbe", in: module, interner: ctx.interner)
        #expect(
            virtualCallNamesAndCanThrow(from: writerBody, interner: ctx.interner)
                .contains { $0.0 == "__kk_buffered_writer_flush" && $0.1 },
            "writerProbe: \(extractCallees(from: writerBody, interner: ctx.interner))"
        )
    }

    @Test
    func writerWriteAndCloseOnBaseTypedReceiverDispatchVirtually() throws {
        let source = """
        import java.io.Writer
        fun writeProbe(w: Writer, text: String) { w.write(text) }
        fun closeProbe(w: Writer) { w.close() }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        let writeBody = try findKIRFunctionBody(named: "writeProbe", in: module, interner: ctx.interner)
        #expect(
            virtualCallNamesAndCanThrow(from: writeBody, interner: ctx.interner)
                .contains { $0.0 == "__kk_buffered_writer_write" && $0.1 },
            "writeProbe: \(extractCallees(from: writeBody, interner: ctx.interner))"
        )

        let closeBody = try findKIRFunctionBody(named: "closeProbe", in: module, interner: ctx.interner)
        #expect(
            virtualCallNamesAndCanThrow(from: closeBody, interner: ctx.interner)
                .contains { $0.0 == "__kk_buffered_writer_close_throwing" && $0.1 },
            "closeProbe: \(extractCallees(from: closeBody, interner: ctx.interner))"
        )
    }

    @Test
    func sequenceInputStreamOwnMemberStaysDirect() throws {
        let source = """
        import java.io.SequenceInputStream
        fun seqProbe(s: SequenceInputStream): Int = s.read()
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "seqProbe", in: module, interner: ctx.interner)
        #expect(
            extractCallees(from: body, interner: ctx.interner).contains("__kk_sequence_input_stream_read"),
            "seqProbe: \(extractVirtualCallees(from: body, interner: ctx.interner))"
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
                      interner.resolve(callee) == "kk_object_register_vtable_method",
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
        """, allowDefaultStdlibLibrary: true)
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

        let registeredFunctionNames = slotRegistrations.compactMap {
            module.arena.function(for: $0.method).map { interner.resolve($0.name) }
        }
        let bridgeNames = registeredFunctionNames.filter { $0.hasPrefix("kk_itable_bridge_") }
        #expect(
            !bridgeNames.isEmpty,
            "the String-typed Writer.write slot must register a raw-ABI itable bridge: \(registeredFunctionNames)"
        )
        for bridgeName in bridgeNames {
            let bridge = try #require(findAllKIRFunctions(in: module).first {
                interner.resolve($0.name) == bridgeName
            })
            #expect(
                bridge.params.count == 2
                    && bridge.params[1].type == sema.types.intType,
                "bridge \(bridgeName) must present the raw dispatch ABI (receiver, raw text word): \(bridge.params.map { "\($0.type)" })"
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
        """, allowDefaultStdlibLibrary: true)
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
        """, allowDefaultStdlibLibrary: true)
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
        """, allowDefaultStdlibLibrary: true)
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
        """, allowDefaultStdlibLibrary: true)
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
        """, allowDefaultStdlibLibrary: true)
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
