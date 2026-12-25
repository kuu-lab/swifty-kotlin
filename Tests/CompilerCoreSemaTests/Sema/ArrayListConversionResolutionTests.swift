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
            fun mutable\(index)(values: \(array)): MutableList<\(element)> = values.toMutableList()
            """
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["toList", "toMutableList"] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == arrayElements.count)
            for call in calls {
                let id = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                let callee = try #require(sema.symbols.symbol(id))
                #expect(callee.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name])
                #expect(sema.symbols.isSourceBackedSymbol(id))
                #expect(!sema.symbols.isSyntheticStubSymbol(id))
            }
        }
    }

    @Test
    func noStdlibRequiresDeclarationForArrayToList() throws {
        _ = try semaContext(from: """
        fun immutable(values: IntArray) = values.toList()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "'toList'")], includeStdlib: false)
    }

    @Test(arguments: [
        ("IntArray", "values.toMutableList()"),
        ("LongArray", "values.toMutableList()"),
        ("Array<String?>", "values.toMutableList()"),
        ("LongArray?", "values?.toMutableList()"),
    ])
    func noStdlibRequiresDeclarationForArrayToMutableList(array: String, call: String) throws {
        _ = try semaContext(
            from: "fun mutable(values: \(array)) = \(call)",
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "'toMutableList'")],
            includeStdlib: false
        )
    }

    @Test
    func noStdlibAcceptsLexicalArrayConversion() throws {
        _ = try semaContext(from: """
        fun lexical(values: IntArray): Int {
            fun IntArray.toMutableList(): Int = 7
            return values.toMutableList()
        }
        """, includeStdlib: false)
    }
}
