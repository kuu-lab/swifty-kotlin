#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct SequenceBuilderCallRewriteExecutionTests {
    @Test
    func suspendCallerKeepsSequenceBuilderEffectsAndRepeatedInvocations() throws {
        let source = """
        import kotlin.sequences.*

        suspend fun SequenceScope<Int>.emitOne() { yield(1) }

        suspend fun collect(base: Int) {
            val values = sequence<Int> {
                println(base)
                emitOne()
                emitOne()
                println(base + 1)
            }
            val single = sequence<Int> {
                emitOne()
                println(base + 2)
            }
            val direct = iterator<Int> {
                println(base + 3)
                emitOne()
                emitOne()
            }
            println(base + 4)
            val it = values.iterator()
            while (it.hasNext()) println(it.next())
            val next = single.iterator()
            while (next.hasNext()) println(next.next())
            while (direct.hasNext()) println(direct.next())
        }

        suspend fun main() {
            collect(10)
        }
        """
        try assertKotlinOutput(
            source, moduleName: "SequenceAdapterEffects",
            expected: "14\n10\n1\n1\n11\n1\n12\n13\n1\n1\n"
        )
    }

    @Test(arguments: [true])
    func testNativeSequenceFactoryReceiverConstraintsAndSuspendABI(useStdlibArtifact: Bool) throws {
        let source = """
        import kotlin.sequences.sequence as fromScope

        fun main() {
            val base = 3
            val values = fromScope {
                yield(base)
                yieldAll(listOf(base + 1))
                yieldAll(elements = listOf(base + 2))
                yieldAll(sequence = sequenceOf(base + 3))
                yieldAll(iterator = listOf(base + 4).iterator())
            }
            val it = kotlin.sequences.iterator {
                yieldAll(listOf("a", "b"))
                yieldAll(elements = listOf("c"))
                yieldAll(sequence = sequenceOf("d"))
                yieldAll(iterator = listOf("e").iterator())
            }
            val outer = fromScope { yield(fromScope { yield(5) }) }
            val explicit = fromScope<Long> { yield(6L) }
            println(values.toList())
            println(it.next() + it.next() + it.next() + it.next() + it.next())
            println(outer.first().first())
            println(explicit.first())
        }
        """
        try assertKotlinOutput(
            source, moduleName: "SequenceFactoryReceiverConstraints",
            expected: "[3, 4, 5, 6, 7]\nabcde\n5\n6\n",
            allowDefaultStdlibLibrary: useStdlibArtifact,
            prepareTestStdlibCache: useStdlibArtifact
        )
    }

}

@Suite
struct OrdinaryBuilderConstraintAuthorityTests {
    @Test(arguments: [false, true])
    func nestedMutationDoesNotConstrainUnrelatedReceiver(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("NestedBuilder.kklib")
        let declarations = [
            ("/virtual/collections.kt", """
            package kotlin.collections
            interface MutableSet<T> { fun add(value:T): Boolean }
            interface MutableMap<K,V> { fun put(key:K,value:V): V? }
            """),
            ("/virtual/provider.kt", """
            package provider
            class Holder { fun add(value:Int) {}; fun put(key:Int,value:String) {} }
            fun nested(block:Holder.()->Unit) {}
            fun plain(block:()->Unit) {}
            fun words(): List<String> = null as List<String>
            fun <T> gather(block:MutableList<T>.()->Unit):T = null as T
            fun <T> gatherSet(block:MutableSet<T>.()->Unit):T = null as T
            fun <K,V> gatherMap(block:MutableMap<K,V>.()->Unit):K = null as K
            """),
        ]
        func context(_ source: String?, producer: Bool = false) -> CompilationContext {
            let files = (producer || !imported ? declarations : [])
                + (source.map { [("/virtual/consumer.kt", $0)] } ?? [])
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: files.map(\.0),
                moduleName: producer ? "NestedBuilder" : "Consumer",
                emit: producer ? .library : .kirDump, outputPath: producer ? library.path : nil,
                searchPaths: !producer && imported ? [library.path] : [], includeStdlib: false,
                allowDefaultStdlibLibrary: false)
            for (path, contents) in files {
                _ = ctx.sourceManager.addFile(path: path, contents: Data(contents.utf8))
            }
            return ctx
        }
        if imported {
            let producer = context(nil, producer: true)
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
        }
        let good = context("""
            package client
            import provider.*
            fun goodList() = gather { nested { add(1) }; add("outer") }
            fun goodSet() = gatherSet { nested { add(1) }; add("outer") }
            fun goodMap() = gatherMap { nested { put(1, "inner") }; put("outer", 2) }
            fun goodPlain() = gather { plain { add("outer") } }
            fun expected():String = gather { nested { add(1) } }
            fun explicit() = gather<String> { nested { add(1) } }
            fun checkList():String = goodList()
            fun checkSet():String = goodSet()
            fun checkMap():String = goodMap()
            fun checkPlain():String = goodPlain()
            fun checkExplicit():String = explicit()
            fun addAllControl() = gather { addAll(words()) }
            fun checkAddAll():String = addAllControl()
            fun directControl() = gather { this.add("outer") }
            fun checkDirect():String = directControl()
            """)
        try CompilerTestSupport.runSema(good)
        try #require(!good.diagnostics.hasError, "\(good.diagnostics.diagnostics)")
        let sema = try #require(good.sema)
        let gathered = sema.bindings.callBindings.filter { _, binding in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { return false }
            return symbol.fqName.first == good.interner.intern("provider")
                && ["gather", "gatherSet", "gatherMap"].contains(good.interner.resolve(symbol.name))
        }
        #expect(gathered.count == 8)
        for (expr, binding) in gathered {
            #expect(sema.bindings.exprType(for: expr) == sema.types.stringType)
            #expect(binding.substitutedTypeArguments.first == sema.types.stringType)
        }
        let bad = context("""
            package client
            import provider.*
            fun badList() = gather { nested { add(1) } }
            fun badSet() = gatherSet { nested { add(1) } }
            fun badMap() = gatherMap { nested { put(1, "inner") } }
            fun emptyList() = gather { }
            fun localHomonym() = gather { fun add(i:Int) {}; add(1) }
            """)
        try CompilerTestSupport.runSema(bad)
        #expect(bad.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code)
            == Array(repeating: "KSWIFTK-SEMA-INFER", count: 5))
    }
}
#endif
