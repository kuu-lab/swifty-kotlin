#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowTransformResolutionTests {
    @Test(arguments: ["transform", "transformLatest"])
    func visibleTransformInfersOutputThroughItsSuspendCollectorReceiver(name: String) throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.FlowCollector
        import kotlinx.coroutines.flow.\(name)
        import kotlinx.coroutines.flow.\(name) as trans

        suspend fun FlowCollector<String>.formatter(value: Int) { emit(value.toString()) }
        fun ref(source: Flow<Int>): Flow<String> = source.\(name)(FlowCollector<String>::formatter)
        fun alias(source: Flow<Int>): Flow<String> = source.trans { emit(it.toString()) }
        fun safe(source: Flow<Int>?): Flow<String>? = source?.\(name)<Int, String> { emit(it.toString()) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let qualifiedName = ["kotlinx", "coroutines", "flow", name].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == qualifiedName
        }
        #expect(bindings.count == 3)
        #expect(bindings.allSatisfy {
            $0.substitutedTypeArguments == [sema.types.intType, sema.types.stringType]
        })
    }

    @Test(arguments: ["transform", "transformLatest"], [true, false])
    func missingImportDoesNotInventATransformMember(name: String, includeStdlib: Bool) throws {
        _ = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun missing(source: Flow<Int>): Flow<String> = source.\(name) { _: Int -> }
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: includeStdlib, allowDefaultStdlibLibrary: includeStdlib)
    }

    @Test func usesVisibleUserExtensionAndKeepsMemberPrecedence() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        class Tape<T> { fun transform(action: (T) -> Unit): String = "member" }
        class Collector<T> { fun emit(value: T) {} }
        fun <T, R> Tape<T>.rewrite(action: suspend Collector<R>.(T) -> Unit): Tape<R> = Tape<R>()
        fun <T, R> Tape<T>.transform(action: suspend Collector<R>.(T) -> Unit): Tape<R> = Tape<R>()
        fun Flow<Int>.transform(action: (Int) -> Unit): String = "local"
        fun user(source: Flow<Int>): String = source.transform { _: Int -> }
        fun builder(source: Tape<Int>): Tape<String> = source.rewrite { emit(it.toString()) }
        fun member(source: Tape<Int>): String = source.transform { _: Int -> }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
    }

}
#endif
