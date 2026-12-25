@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StringLexicalScopeTests {
    @Test
    func filePrivateTextExtensionRequiresItsDeclaringFile() throws {
        let owner = """
        package kotlin.text
        private fun String.sourceFileMarker(value: Int): Int = value
        fun inOwnFile(s: String): Int = s.sourceFileMarker(1)
        """
        let reader = """
        package lexical.client
        fun inDifferentFile(s: String): Int = s.sourceFileMarker(1)
        """
        try withTemporaryFiles(contents: [owner, reader]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try? runSema(ctx)
            let ownerErrors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            let readerErrors = diagnosticsForPath(paths[1], in: ctx).filter { $0.severity == .error }
            #expect(ownerErrors.isEmpty)
            #expect(readerErrors.count == 1)
            #expect(readerErrors.contains {
                $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("sourceFileMarker")
            })
        }
    }

    // These bodies intentionally exercise declaration selection, not the
    // actual hex conversions (which remain in the Kotlin differential suites).
    private static let hexDeclarations = """
    package kotlin.text
    class HexFormat
    public fun Int.toHexString(format: HexFormat = HexFormat()): String = null!!
    public fun Long.toHexString(format: HexFormat = HexFormat()): String = null!!
    public fun String.hexToInt(format: HexFormat = HexFormat()): Int = null!!
    public fun String.hexToShort(format: HexFormat = HexFormat()): Short = null!!
    public fun String.hexToUByte(format: HexFormat = HexFormat()): UByte = null!!
    public fun String.hexToUShort(format: HexFormat = HexFormat()): UShort = null!!
    public fun String.hexToUByteArray(format: HexFormat = HexFormat()): UByteArray = null!!
    public fun String.hexToUInt(format: HexFormat = HexFormat()): UInt = null!!
    public fun String.hexToULong(format: HexFormat = HexFormat()): ULong = null!!
    """

    private static let hexCases: [(receiver: String, name: String, result: String)] = [
        ("Int", "toHexString", "String"), ("Long", "toHexString", "String"),
        ("String", "hexToInt", "Int"), ("String", "hexToShort", "Short"),
        ("String", "hexToUByte", "UByte"), ("String", "hexToUShort", "UShort"),
        ("String", "hexToUByteArray", "UByteArray"), ("String", "hexToUInt", "UInt"),
        ("String", "hexToULong", "ULong"),
    ]

    @Test
    func hexOverloadsUseOrdinaryVisibleDeclarationsForDefaultNamedAndSafeCalls() throws {
        let source = Self.hexCases.enumerated().map { index, row in
            """
            fun default\(index)(x: \(row.receiver)): \(row.result) = x.\(row.name)()
            fun explicit\(index)(x: \(row.receiver), f: HexFormat): \(row.result) = x.\(row.name)(format = f)
            fun safe\(index)(x: \(row.receiver)?, f: HexFormat): \(row.result)? = x?.\(row.name)(f)
            """
        }.joined(separator: "\n")
        let ctx = makeContextFromSources([Self.hexDeclarations, source], includeStdlib: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = Set(Self.hexCases.map(\.name))
        var count = 0
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            let call: (callee: InternedString, args: [CallArgument])
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, args, _)?,
                 let .safeMemberCall(_, callee, _, args, _)?:
                call = (callee, args)
            default: continue
            }
            let name = ctx.interner.resolve(call.callee)
            guard names.contains(name) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "text", name])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == (call.args.isEmpty ? [:] : [0: 0]))
            count += 1
        }
        #expect(count == Self.hexCases.count * 3)
    }

    @Test
    func filePrivateHexExtensionsAreNotRecoveredFromGlobalPackageLookup() throws {
        let calls = Self.hexCases.enumerated().map { index, row in
            "fun query\(index)(x: \(row.receiver)): \(row.result) = x.\(row.name)()"
        }.joined(separator: "\n")
        let owner = Self.hexDeclarations.replacingOccurrences(of: "public fun", with: "private fun") + "\n" + calls
        let reader = "package lexical.client\n" + calls
        try withTemporaryFiles(contents: [owner, reader]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try? runSema(ctx)
            let ownerErrors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            let readerErrors = diagnosticsForPath(paths[1], in: ctx).filter { $0.severity == .error }
            #expect(ownerErrors.isEmpty)
            #expect(readerErrors.count == Self.hexCases.count)
            for row in Self.hexCases {
                #expect(readerErrors.contains {
                    $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains(row.name)
                })
            }
        }
    }

}
