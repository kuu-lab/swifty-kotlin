import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct ArrayToListCompatibilityTests {
    static let shapes = [
        ("IntArray", "array.toList()"),
        ("LongArray", "array.toList()"),
        ("Array<String?>", "array.toList()"),
        ("LongArray?", "array?.toList()"),
    ]

    @Test
    func sourceDeclarationsProvideAllFormerCompatibilityShapes() throws {
        let source = Self.shapes.enumerated().map { index, shape in
            "fun copyArrayAsList\(index)(array: \(shape.0)) = \(shape.1)"
        }.joined(separator: "\n")
        let context = try kirContext(from: source, includeStdlib: true)
        let module = try #require(context.kir)
        let sema = try #require(context.sema)
        let expected = ["kotlin", "collections", "toList"].map(context.interner.intern)
        for index in Self.shapes.indices {
            let body = try findKIRFunctionBody(named: "copyArrayAsList\(index)", in: module, interner: context.interner)
            let declared = body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol?, _, arguments, _, _, _, _, _) = instruction,
                      arguments.count == 1,
                      sema.symbols.symbol(symbol)?.fqName == expected
                else { return nil }
                return symbol
            }
            try #require(declared.count == 1)
            let symbol = try #require(declared.first)
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
        }
    }

    @Test(arguments: Self.shapes)
    func missingDeclarationsAreDiagnosedBeforeLowering(arrayType: String, expression: String) throws {
        _ = try semaContext(
            from: "fun copyArrayAsList(array: \(arrayType)) = \(expression)",
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "'toList'")],
            includeStdlib: false
        )
    }
}
