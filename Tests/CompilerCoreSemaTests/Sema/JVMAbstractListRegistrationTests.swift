@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct JVMAbstractListRegistrationTests {
    private func runHeaders(_ ctx: CompilationContext) throws {
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        try SemaPhase().run(ctx)
    }

    @Test(arguments: ["complete", "missing", "extensions", "overloads", "member-extensions", "hidden", "wrong-return"])
    func producerDefersOnlyExactAuthoredMembers(shape: String) throws {
        var index = "override fun indexOf(element: @UnsafeVariance E): Int = -1"
        var last = "override fun lastIndexOf(element: @UnsafeVariance E): Int = -1"
        var subList = "override fun subList(fromIndex: Int, toIndex: Int): List<E> = null!!"
        var iterator = "override fun listIterator(index: Int): ListIterator<E> = null!!"
        var extensions = ""
        let required: Set<String>
        switch shape {
        case "missing":
            required = ["indexOf/1", "lastIndexOf/1", "subList/2", "listIterator/0", "listIterator/1"]
        case "extensions":
            last = ""
            iterator = ""
            extensions = """
            fun <E> AbstractList<E>.lastIndexOf(element: E): Int = 1
            fun <E> AbstractList<E>.listIterator(index: Int): ListIterator<E> = null!!
            """
            required = ["lastIndexOf/1", "listIterator/1"]
        case "overloads":
            index = "fun indexOf(element: Long): Int = -1"
            iterator = "fun listIterator(index: Long): ListIterator<E> = null!!"
            required = ["indexOf/1", "listIterator/1"]
        case "member-extensions":
            index = "fun Long.indexOf(element: @UnsafeVariance E): Int = -1"
            subList = "fun Double.subList(fromIndex: Int, toIndex: Int): List<E> = null!!"
            required = ["indexOf/1", "subList/2"]
        case "hidden":
            index = "private fun indexOf(element: @UnsafeVariance E): Int = -1"
            subList = "internal fun subList(fromIndex: Int, toIndex: Int): List<E> = null!!"
            required = ["indexOf/1", "subList/2"]
        case "wrong-return":
            index = "override fun indexOf(element: @UnsafeVariance E): Long = -1"
            subList = "override fun subList(fromIndex: Int, toIndex: Int): List<Int> = null!!"
            required = ["indexOf/1", "subList/2"]
        default:
            required = []
        }
        let members = shape == "missing" ? "" : """
            \(index)
            \(last)
            \(subList)
            override fun listIterator(): ListIterator<E> = null!!
            \(iterator)
        """
        let ctx = makeCompilationContext(inputs: [], emit: .jvmJar, includeStdlib: false, stdlibOnly: true)
        let file = ctx.sourceManager.addFile(path: "AbstractList.kt", contents: Data("""
        package kotlin.collections
        public abstract class AbstractList<out E> protected constructor() : AbstractCollection<E>(), List<E> {
        \(members)
        }
        """.utf8), origin: .user)
        _ = ctx.sourceManager.addFile(path: "List.kt", contents: Data("""
        package kotlin.collections
        interface ListIterator<out E>
        interface List<out E> : Collection<E> {
            fun indexOf(element: @UnsafeVariance E): Int
            fun lastIndexOf(element: @UnsafeVariance E): Int
            fun subList(fromIndex: Int, toIndex: Int): List<E>
            fun listIterator(): ListIterator<E>
            fun listIterator(index: Int): ListIterator<E>
        }
        \(extensions)
        """.utf8), origin: .user)
        try runHeaders(ctx)
        let expectedErrors: [String] = switch shape {
        case "wrong-return": Array(repeating: "KSWIFTK-SEMA-OVERRIDE-RETURN", count: 2)
        case "hidden": Array(repeating: "KSWIFTK-SEMA-OVERRIDE", count: 2)
        default: []
        }
        #expect(ctx.errorDiagnostics.map(\.code) == expectedErrors)
        let warnings = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0102")
        #expect(warnings.count == (shape == "missing" ? 0 : required.count))
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let package = ["kotlin", "collections"].map(ctx.interner.intern)
        let path = package + [ctx.interner.intern("AbstractList")]
        let owner = try #require(symbols.lookupNominal(fqName: path))
        #expect(symbols.sourceFileID(for: owner) == file)
        let bases = symbols.directSupertypes(for: owner).compactMap { symbols.symbol($0)?.name }
        #expect(Set(bases) == Set(["AbstractCollection", "List"].map(ctx.interner.intern)))
        let constructors = symbols.lookupAll(fqName: path + [ctx.interner.intern("<init>")])
        #expect(constructors.contains { symbols.isSyntheticStubSymbol($0) })
        #expect(constructors.contains { symbols.symbol($0)?.declSite?.start.file == file })
        let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
        let element = sema.types.make(.typeParam(TypeParamType(symbol: parameter)))
        let int = sema.types.intType
        for (name, arguments) in [("indexOf", [element]), ("lastIndexOf", [element]), ("subList", [int, int]),
                                  ("listIterator", []), ("listIterator", [int])] {
            let matching = symbols.lookupAll(fqName: path + [ctx.interner.intern(name)]).filter {
                symbols.parentSymbol(for: $0) == owner && symbols.functionSignature(for: $0)?.parameterTypes == arguments
            }
            let stubs = matching.filter(symbols.isSyntheticStubSymbol)
            #expect(stubs.count == (required.contains("\(name)/\(arguments.count)") ? 1 : 0))
            if stubs.isEmpty {
                #expect(matching.count == 1)
                #expect(matching.allSatisfy { symbols.sourceFileID(for: $0) == file })
            }
        }
    }

    @Test(arguments: ["native", "wasm", "jvm"])
    func bareConsumersKeepAbstractListHierarchyAndMembers(backend: String) throws {
        let ctx = makeCompilationContext(
            inputs: [], emit: backend == "jvm" ? .jvmJar : .kirDump,
            target: backend == "wasm" ? .wasmWASI : .hostDefault()
        )
        _ = ctx.sourceManager.addFile(path: "Client.kt", contents: Data("""
        fun selected(value: kotlin.collections.AbstractList<Int>): Int = value.indexOf(0)
        """.utf8))
        try runHeaders(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)
        let symbols = try #require(ctx.sema?.symbols)
        let path = ["kotlin", "collections", "AbstractList"].map(ctx.interner.intern)
        let owner = try #require(symbols.lookupNominal(fqName: path))
        #expect(symbols.isSyntheticStubSymbol(owner))
        for name in ["indexOf", "lastIndexOf", "subList", "<init>"] {
            let rows = symbols.lookupAll(fqName: path + [ctx.interner.intern(name)])
            #expect(rows.contains { symbols.isSyntheticStubSymbol($0) && symbols.parentSymbol(for: $0) == owner })
        }
    }
}
