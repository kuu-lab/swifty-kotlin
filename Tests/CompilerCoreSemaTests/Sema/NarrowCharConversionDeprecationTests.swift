@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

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
        let source = """
        @file:Suppress("DEPRECATION_ERROR")
        fun Byte.toChar(): String = "non-null shadow"
        fun Byte?.toChar(): String = "nullable extension"
        """ + "\n" + Self.conversions + """
        \nfun lexical(x: Byte?): String = x.toChar()
        fun byteRef(x: Byte): () -> Char = x::toChar
        fun shortRef(x: Short): () -> Char = x::toChar
        """
        let ctx = try semaContext(from: source, includeStdlib: bundled)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(!ctx.diagnostics.hasError)
        var narrowCalls = 0
        var lexicalCalls = 0
        var references = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { continue }
            let chosen: SymbolID
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                guard name == ctx.interner.intern("toChar") else { continue }
                chosen = try #require(sema.bindings.callBindings[id]).chosenCallee
                narrowCalls += 1
            case let .call(callee, _, _, _):
                guard case let .nameRef(name, _) = ast.arena.expr(callee),
                      name == ctx.interner.intern("toChar") else { continue }
                chosen = try #require(sema.bindings.callBindings[id]).chosenCallee
                narrowCalls += 1
            case let .callableRef(_, member, _):
                guard member == ctx.interner.intern("toChar") else { continue }
                chosen = try #require(sema.bindings.callableReferenceBinding(for: id)?.chosenCallee
                    ?? sema.bindings.identifierSymbol(for: id))
                references += 1
            default: continue
            }
            let symbol = try #require(sema.symbols.symbol(chosen))
            let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
            if signature.returnType == sema.types.stringType {
                #expect(symbol.declSite?.start.file == range.start.file)
                #expect(signature.receiverType == sema.types.makeNullable(sema.types.byteType))
                lexicalCalls += 1
                narrowCalls -= 1
                continue
            }
            #expect(signature.returnType == sema.types.charType)
            #expect(signature.receiverType == sema.types.byteType || signature.receiverType == sema.types.shortType)
            let annotations = sema.symbols.annotations(for: symbol.id)
            #expect(annotations.contains { KnownCompilerAnnotation.deprecated.matches($0.annotationFQName) })
            #expect(annotations.contains { KnownCompilerAnnotation.deprecatedSinceKotlin.matches($0.annotationFQName) })
            #expect(symbol.flags.contains(.compilerDefinedMember))
            let ownerName = signature.receiverType == sema.types.byteType ? "Byte" : "Short"
            let owner = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", ownerName].map(ctx.interner.intern)))
            if bundled {
                #expect(sema.symbols.isSourceBackedSymbol(symbol.id))
                #expect(!sema.symbols.isSyntheticStubSymbol(symbol.id))
                #expect(symbol.fqName == ["kotlin", "toChar"].map(ctx.interner.intern))
                #expect(sema.symbols.lookupAll(fqName: symbol.fqName).contains(symbol.id))
                // Ordinary member lookup must not replace the lexical parent
                // or leak this source extension into the nominal layout.
                #expect(sema.symbols.parentSymbol(for: symbol.id) != owner)
                #expect(!sema.symbols.children(of: owner, named: ctx.interner.intern("toChar")).contains(symbol.id))
                #expect(!sema.symbols.declaredChildren(of: owner).contains(symbol.id))
                #expect(!sema.symbols.lookupAll(fqName: ["kotlin", ownerName, "toChar"].map(ctx.interner.intern)).contains {
                    sema.symbols.functionSignature(for: $0)?.receiverType == signature.receiverType
                })
            } else {
                #expect(sema.symbols.parentSymbol(for: symbol.id) == owner)
                #expect(sema.symbols.children(of: owner, named: ctx.interner.intern("toChar")).contains(symbol.id))
                #expect(sema.symbols.externalLinkName(for: symbol.id) == "kk_int_to_char")
                #expect(symbol.fqName == ["kotlin", ownerName, "toChar"].map(ctx.interner.intern))
            }

        }
        #expect(narrowCalls == 6)
        #expect(references == 2)
        #expect(lexicalCalls == 1)
    }

    @Test
    func unrelatedBundledPrimitiveExtensionRemainsLexical() throws {
        let source = """
        fun Byte.decorated(): String = "user"
        fun direct(x: Byte): String = x.decorated()
        fun Byte.implicitDecorated(): String = decorated()
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let bundled = """
            package kotlin
            fun Byte.decorated(): String = "bundled"
            """
            _ = ctx.sourceManager.addFile(
                path: "__bundled_kotlin/PrimitiveExtensionControl.kt",
                contents: Data(bundled.utf8), origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError)
            let sema = try #require(ctx.sema)
            let authored = try #require(sema.symbols.lookup(fqName: ["kotlin", "decorated"].map(ctx.interner.intern)))
            let symbol = try #require(sema.symbols.symbol(authored))
            #expect(!symbol.flags.contains(.compilerDefinedMember))
            let owner = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "Byte"].map(ctx.interner.intern)))
            #expect(!sema.symbols.children(of: owner, named: ctx.interner.intern("decorated")).contains(authored))
            let ast = try #require(ctx.ast)
            var calls = 0
            for (index, expr) in ast.arena.exprs.enumerated() {
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path else { continue }
                switch expr {
                case .memberCall, .call: break
                default: continue
                }
                let chosen = try #require(sema.bindings.callBindings[id]).chosenCallee
                let selected = try #require(sema.symbols.symbol(chosen))
                #expect(selected.declSite?.start.file == range.start.file)
                #expect(chosen != authored)
                calls += 1
            }
            #expect(calls == 2)
        }
    }

    @Test(arguments: ["user", "projection", "unannotated", "trusted"])
    func narrowMemberAuthorityRequiresProvenanceAndMetadata(mode: String) throws {
        try withTemporaryFile(contents: "fun control(): Int = 1") { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let annotations = mode == "unannotated" ? "" : """
            @Deprecated("Direct conversion to Char is deprecated.")
            @DeprecatedSinceKotlin(warningSince = "1.5", errorSince = "2.3")
            """
            let declaration = """
            package kotlin
            \(annotations)
            fun Byte.toChar(): Char = 'x'
            """
            let file = ctx.sourceManager.addFile(
                path: "__bundled_kotlin/PrimitiveAuthorityControl.kt",
                contents: Data(declaration.utf8),
                origin: mode == "user" ? .user : mode == "projection" ? .residualStdlib : .bundledStdlib,
                jvmProvenance: mode == "projection" ? .importedProjection : nil
            )
            try runSema(ctx)
            let sema = try #require(ctx.sema)
            let candidates = sema.symbols.lookupAll(fqName: ["kotlin", "toChar"].map(ctx.interner.intern))
            let authored = try #require(candidates.first {
                sema.symbols.symbol($0)?.declSite?.start.file == file
                    && sema.symbols.functionSignature(for: $0)?.receiverType == sema.types.byteType
            })
            #expect(sema.symbols.symbol(authored)?.flags.contains(.compilerDefinedMember) == (mode == "trusted"))
        }
    }

}
