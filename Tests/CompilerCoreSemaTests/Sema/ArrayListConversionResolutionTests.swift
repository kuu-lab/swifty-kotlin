@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ArrayListConversionResolutionTests {
    @Test
    func bindsEveryArrayListConversionToItsBundledDeclaration() throws {
        let arrayElements = [
            ("Array<out String>", "String"),
            ("BooleanArray", "Boolean"), ("ByteArray", "Byte"), ("CharArray", "Char"),
            ("DoubleArray", "Double"), ("FloatArray", "Float"), ("IntArray", "Int"),
            ("LongArray", "Long"), ("ShortArray", "Short"), ("UByteArray", "UByte"),
            ("UShortArray", "UShort"), ("UIntArray", "UInt"), ("ULongArray", "ULong"),
        ]
        let source = arrayElements.enumerated().map { index, pair in
            let (array, element) = pair
            return """
            fun immutable\(index)(values: \(array)): List<\(element)> = values.toList()
            """
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "toList", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        #expect(calls.count == arrayElements.count)
        for call in calls {
            let id = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let callee = try #require(sema.symbols.symbol(id))
            #expect(callee.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "toList"])
            #expect(sema.symbols.isSourceBackedSymbol(id))
            #expect(!sema.symbols.isSyntheticStubSymbol(id))
        }
    }

    @Test
    func noStdlibRequiresDeclarationForArrayToList() throws {
        _ = try semaContext(from: """
        fun immutable(values: IntArray) = values.toList()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "'toList'")], includeStdlib: false)
    }
}
