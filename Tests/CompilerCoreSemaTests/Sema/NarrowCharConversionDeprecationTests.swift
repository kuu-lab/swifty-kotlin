@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NarrowCharConversionDeprecationTests {
    private static let conversions = """
    fun byte(x: Byte): Char = x.toChar()
    fun short(x: Short): Char = x.toChar()
    fun safeByte(x: Byte?): Char? = x?.toChar()
    fun safeShort(x: Short?): Char? = x?.toChar()
    fun Byte.implicitByte(): Char = toChar()
    fun Short.implicitShort(): Char = toChar()
    """

    @Test(arguments: [false, true])
    func narrowConversionsUseOrdinaryDeprecation(bundled: Bool) throws {
        // The non-deprecated Int.toChar source declaration is not part of the
        // absent-stdlib bootstrap contract.
        let valid = bundled
            ? "fun valid(x: Byte): Char = x.toInt().toChar()"
            : "fun valid(x: Char): Char = x.toChar()"
        let ctx = try semaContext(from: Self.conversions + "\n" + valid,
            expecting: [.error("KSWIFTK-SEMA-DEPRECATED", count: 6)],
            includeStdlib: bundled)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 6)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-DEPRECATED"
            && $0.message.contains("Direct conversion to Char is deprecated.")
            && $0.message.contains("Replace with: this.toInt().toChar()") })
    }

    @Test(arguments: [false, true])
    func suppressedConversionsSelectActualDeclaration(bundled: Bool) throws {
        // Source declarations are represented as package extensions today.
        // Preserve their existing no-shadow behavior and separately pin the
        // explicit shadow cases; the implicit source priority is a distinct
        // prerequisite. Bare nominal members must win all six forms.
        let shadow = bundled ? "" : """
        fun Byte.toChar(): String = "non-null shadow"
        fun Byte?.toChar(): String = "nullable extension"
        """
        let lexical = bundled ? "" : "fun lexical(x: Byte?): String = x.toChar()"
        let source = """
        @file:Suppress("DEPRECATION_ERROR")
        \(shadow)
        """ + "\n" + Self.conversions + "\n" + lexical
        let ctx = try semaContext(from: source, includeStdlib: bundled)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(!ctx.diagnostics.hasError)
        var narrowCalls = 0
        var lexicalCalls = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { continue }
            switch expr {
            case .memberCall, .safeMemberCall, .call: break
            default: continue
            }
            let binding = try #require(sema.bindings.callBindings[id])
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
            if signature.returnType == sema.types.stringType {
                #expect(symbol.declSite?.start.file == range.start.file)
                #expect(signature.receiverType == sema.types.makeNullable(sema.types.byteType))
                lexicalCalls += 1
                continue
            }
            #expect(signature.returnType == sema.types.charType)
            #expect(signature.receiverType == sema.types.byteType || signature.receiverType == sema.types.shortType)
            let annotations = sema.symbols.annotations(for: symbol.id)
            #expect(annotations.contains { $0.annotationFQName == "kotlin.Deprecated" })
            #expect(annotations.contains { $0.annotationFQName == "kotlin.DeprecatedSinceKotlin" })
            if bundled {
                #expect(sema.symbols.isSourceBackedSymbol(symbol.id))
                #expect(!sema.symbols.isSyntheticStubSymbol(symbol.id))
            } else {
                #expect(symbol.flags.contains(.compilerDefinedMember))
                #expect(sema.symbols.externalLinkName(for: symbol.id) == "kk_int_to_char")
            }
            narrowCalls += 1
        }
        #expect(narrowCalls == 6)
        #expect(lexicalCalls == (bundled ? 0 : 1))
    }
    @Test
    func sourceExplicitNarrowConversionsKeepMemberPriority() throws {
        let ctx = try semaContext(from: """
        @file:Suppress("DEPRECATION_ERROR")
        fun Byte.toChar(): String = "shadow"
        fun Byte?.toChar(): String = "nullable"
        fun direct(x: Byte): Char = x.toChar()
        fun safe(x: Byte?): Char? = x?.toChar()
        fun lexical(x: Byte?): String = x.toChar()
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var count = 0
        var lexicalCount = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { continue }
            switch expr {
            case .memberCall, .safeMemberCall: break
            default: continue
            }
            let binding = try #require(sema.bindings.callBindings[id])
            let sig = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            if sig.returnType == sema.types.stringType {
                #expect(sig.receiverType == sema.types.makeNullable(sema.types.byteType))
                lexicalCount += 1
                continue
            }
            #expect(sig.receiverType == sema.types.byteType)
            #expect(sig.returnType == sema.types.charType)
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(sema.symbols.annotations(for: binding.chosenCallee).contains {
                $0.annotationFQName == "kotlin.Deprecated"
            })
            count += 1
        }
        #expect(count == 2)
        #expect(lexicalCount == 1)
    }

}
