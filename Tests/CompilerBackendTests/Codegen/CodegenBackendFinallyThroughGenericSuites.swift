#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendFinallyExceptionRoutingTests {

    @Test(arguments: [true, false])
    func testKUU2840InlineFinallyExceptionsSkipExitedTryHandlers(allowDefaultStdlibLibrary: Bool) throws {
        let source = try diffCaseSource("kuu2840_exception_thrown_in_finally.kt")
        try assertKotlinOutput(
            source,
            moduleName: "KUU2840FinallyExceptionRouting",
            expected: "break finally\ncontinue finally\nreturn finally\nouter finally outer-catch\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

@Suite struct CodegenBackendGenericClassInterfaceDelegationTests {
    @Test func uncheckedCastDelegatePreservesGenericReturnDispatch() throws {
        try compileAndRunKotlin(
            """
            open class Content { override fun toString() = "OK" }
            interface Box<E> { fun get(): E }
            interface ContentBox<T : Content> : Box<T>
            object Impl : ContentBox<Content> { override fun get(): Content = Content() }
            class D<T : Content> : ContentBox<T> by (Impl as ContentBox<T>)
            fun main() { println(D<Content>().get().toString()) }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU3606GenericClassInterfaceDelegation"
        )
    }
}

@Suite
struct CodegenBackendGenericExtensionPropertyReifiedTokenTests {
    @Test
    func propertyGetterForwardsBothReifiedTokensIntoItsLambda() throws {
        let source = """
        inline val <reified T> T.kind: (Any) -> Boolean get() = { it is T }
        inline fun <reified U> readKind(value: U): Boolean = value.kind(1)
        fun main() {
            println(readKind(1))
            println(readKind("not an Int"))
        }
        """

        let ctx = try loweringContext(from: source, moduleName: "GenericExtensionPropertyReifiedTokens", emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let sourceFile = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath()))
        let property = try #require(sema.symbols.allSymbols().first { symbol in
            symbol.kind == .property
                && ctx.interner.resolve(symbol.name) == "kind"
                && symbol.declSite?.start.file == sourceFile
        })
        let getterSymbol = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property.id))
        let functions = findAllKIRFunctions(in: module)
        let getter = try #require(functions.first { $0.symbol == getterSymbol })
        #expect(getter.params.count == 3)

        let lambdaSymbol = try #require(getter.body.compactMap { instruction -> SymbolID? in
            guard case let .constValue(_, .symbolRef(symbol)) = instruction,
                  let function = functions.first(where: { $0.symbol == symbol }),
                  ctx.interner.resolve(function.name).hasPrefix("kk_lambda_")
            else { return nil }
            return symbol
        }.first)
        let lambda = try #require(functions.first { $0.symbol == lambdaSymbol })
        let callees = extractCallees(from: lambda.body, interner: ctx.interner)
        #expect(callees.contains("kk_op_is"))

        let caller = try #require(functions.first { ctx.interner.resolve($0.name) == "readKind" })
        #expect(caller.params.count == 3)
        try assertKotlinOutput(source, moduleName: "GenericExtensionPropertyReifiedTokensExecution", expected: "true\nfalse\n")
    }
}

@Suite
struct CodegenBackendGenericInterfaceCompoundAssignTests {
    @Test
    func testGenericInterfaceCompoundAssignmentDispatchesThroughItable() throws {
        let source = """
        interface Ring<T> {
            operator fun times(other: Ring<T>): Ring<T>
            val value: Int
            val one: Ring<T>
        }

        class MInt(override val value: Int, val m: Int) : Ring<MInt> {
            override fun times(other: Ring<MInt>) = MInt((value * other.value) % m, m)
            override val one: Ring<MInt> get() = MInt(1, m)
        }

        fun <T> Ring<T>.pow(p: Int): Ring<T> {
            var result = one
            repeat(p) { result *= this }
            return result
        }

        fun main() {
            println(MInt(4, 7).pow(3).value)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KUU2329GenericInterfaceCompoundAssign",
            expected: "1\n"
        )
    }
}
#endif
