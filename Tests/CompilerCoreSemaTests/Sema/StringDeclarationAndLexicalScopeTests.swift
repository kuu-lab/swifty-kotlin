import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringBooleanDeclarationTests {
    @Test
    func nullableAndSafeCallsUseDeclaredBooleanExtension() throws {
        let context = try analyze("""
        fun plain(s: String): Boolean = s.toBoolean()
        fun nullable(s: String?): Boolean = s.toBoolean()
        fun safe(s: String?): Boolean? = s?.toBoolean()
        """)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var calls = 0
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard context.interner.resolve(callee) == "toBoolean" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "text", "toBoolean"])
                calls += 1
            default:
                continue
            }
        }
        #expect(calls == 3)
    }

    private func analyze(_ source: String) throws -> CompilationContext {
        let manager = SourceManager()
        let input = "string-boolean-declaration.kt"
        _ = manager.addFile(path: input, contents: Data(source.utf8))
        _ = manager.addFile(path: "__bundled_kotlin/text/BooleanFixture.kt", contents: Data("""
        package kotlin.text
        fun String?.toBoolean(): Boolean = false
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringBooleanDeclaration", inputs: [input],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}

@Suite
struct StringCompareIgnoreCaseResolutionTests {
    @Test(arguments: ["lexical", "bundled", "both"])
    func twoArgumentCompareUsesSelectedDeclaration(mode: String) throws {
        let lexical = mode != "bundled"
        let bundledSource = mode != "lexical"
        let manager = SourceManager()
        let path = "compare-user.kt"
        _ = manager.addFile(path: path, contents: Data("""
        package custom
        \(lexical ? "fun String.compareTo(other: String, ignoreCase: Boolean): Int = if (ignoreCase) 667 else -667" : "")
        fun explicit(value: String): Int = value.compareTo("a", ignoreCase = true)
        fun nullable(value: String?): Int? = value?.compareTo("a", ignoreCase = false)
        """.utf8))
        if bundledSource {
            _ = manager.addFile(path: "__bundled_kotlin/text/StringComparison.kt", contents: Data("""
            package kotlin.text
            fun String.compareTo(other: String, ignoreCase: Boolean): Int = 333
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringCompareOverload", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        for caller in ["explicit", "nullable"] {
            let f = try #require(kir.arena.declarations.compactMap { d -> KIRFunction? in
                guard case let .function(f) = d, f.name == context.interner.intern(caller) else { return nil }
                return f
            }.first)
            let call = f.body.compactMap { insn -> SymbolID? in
                guard case let .call(id?, _, arguments, _, _, _, _, _) = insn,
                      arguments.count == 3,
                      sema.symbols.symbol(id)?.name == context.interner.intern("compareTo") else { return nil }
                return id
            }
            let id = try #require(call.count == 1 ? call.first : nil)
            let expected = lexical ? ["custom", "compareTo"] : ["kotlin", "text", "compareTo"]
            #expect(sema.symbols.symbol(id)?.fqName == expected.map(context.interner.intern))
        }
    }

    @Test
    func bootstrapReportsMissingTwoArgumentExtensionWithoutAffectingBinaryCompare() throws {
        let manager = SourceManager()
        let path = "bootstrap-string-compare.kt"
        _ = manager.addFile(path: path, contents: Data("""
        fun binary(value: String): Int = value.compareTo("a")
        fun needsExtension(value: String): Int = value.compareTo("a", true)
        """.utf8))
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "BootstrapStringCompare", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        // The declared binary member exists, but is not a two-argument overload.
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0002"])
    }

    @Test
    func bootstrapCompareRequiresNonNullableOperand() throws {
        let manager = SourceManager()
        let path = "bootstrap-string-operand.kt"
        _ = manager.addFile(path: path, contents: Data("""
        fun binary(left: String, right: String): Int = left.compareTo(right)
        fun safe(left: String?, right: String): Int? = left?.compareTo(right)
        fun narrowed(left: String, right: String?): Int =
            if (right != null) left.compareTo(right) else 0
        fun bad(left: String, right: String?): Int = left.compareTo(right)
        fun badSafe(left: String?, right: String?): Int? = left?.compareTo(right)
        """.utf8))
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "BootstrapStringOperand", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0473", "KSWIFTK-SEMA-0473"])
    }

    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI, .wasmJS], [false, true])
    func binaryCompareUsesItsDeclaredMemberOrBundledSource(_ target: TargetTriple, _ bundledSource: Bool) throws {
        let manager = SourceManager()
        let path = "declared-bootstrap-string-compare.kt"
        _ = manager.addFile(path: path, contents: Data("""
        package custom
        fun String.compareTo(other: Int): Int = other
        fun direct(value: String, other: String): Int {
            \(bundledSource ? "" : "fun String.compareTo(other: String): Int = 667")
            return value.compareTo(other = other)
        }
        fun safe(value: String?, other: String): Int? = value?.compareTo(other)
        fun lexical(value: String): Int = value.compareTo(5)
        """.utf8))
        if bundledSource {
            _ = manager.addFile(path: "__bundled_kotlin/text/StringBasics.kt", contents: Data("""
            package kotlin.text
            operator fun String.compareTo(other: String): Int = 333
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "DeclaredBootstrapStringCompare", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: target,
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let name = context.interner.intern("compareTo")
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?,
                 let .safeMemberCall(_, callee, _, _, _)?:
                return callee == name ? id : nil
            default:
                return nil
            }
        }
        try #require(calls.count == 3)
        let expectedOwner = bundledSource ? ["kotlin", "text", "compareTo"] : ["kotlin", "String", "compareTo"]
        let selected = try calls.map { call in
            try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        }
        let candidates = try selected.map { try #require(sema.symbols.symbol($0)) }
        #expect(candidates.filter { $0.fqName == expectedOwner.map(context.interner.intern) }.count == 2)
        #expect(candidates.filter { $0.fqName == ["custom", "compareTo"].map(context.interner.intern) }.count == 1)

        let kir = try #require(context.kir)
        let safe = try #require(kir.arena.declarations.compactMap { entry -> KIRFunction? in
            guard case let .function(function) = entry,
                  function.name == context.interner.intern("safe") else { return nil }
            return function
        }.first)
        let safeCalls = safe.body.compactMap { instruction -> Int? in
            guard case let .call(id?, _, args, _, _, _, _, _) = instruction,
                  sema.symbols.symbol(id)?.fqName == expectedOwner.map(context.interner.intern)
            else { return nil }
            return args.count
        }
        #expect(safeCalls == [2])
    }
}

@Suite
struct StringLexicalScopeTests {
    @Test
    func bundledInternalStringExtensionCannotBeRecoveredAfterVisibilityFiltering() throws {
        let ctx = makeContextFromSources([
            """
            package client
            fun direct(invalidText: String) = invalidText.normalizeLineSeparators()
            fun safe(invalidText: String?) = invalidText?.normalizeLineSeparators()
            fun publicWrapper(text: String): String = text.trimIndent()
            """,
            """
            package localcontrol
            internal fun String.normalizeLineSeparators(): String = this
            fun local(text: String): String = text.normalizeLineSeparators()
            """,
        ], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/text/StringIndentFormat.kt", contents: Data("""
            package kotlin.text
            internal fun String.normalizeLineSeparators(): String = this
            fun String.trimIndent(): String = this.normalizeLineSeparators()
            """.utf8), origin: .bundledStdlib)
        try? runSema(ctx)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var invalidRanges: [SourceRange] = []
        var targets: [String] = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            let receiver: ExprID
            let callee: InternedString
            let range: SourceRange
            switch expression {
            case let .memberCall(value, name, _, _, site), let .safeMemberCall(value, name, _, _, site):
                (receiver, callee, range) = (value, name, site)
            default:
                continue
            }
            guard ["normalizeLineSeparators", "trimIndent"].contains(ctx.interner.resolve(callee))
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ctx.interner.resolve(receiverName) == "invalidText" {
                invalidRanges.append(range)
                #expect(sema.bindings.callBinding(for: id) == nil)
                #expect(ctx.errorDiagnostics.contains { error in
                    error.code == "KSWIFTK-SEMA-0044"
                        && error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                })
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping.isEmpty)
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.text.normalizeLineSeparators", "kotlin.text.trimIndent",
            "localcontrol.normalizeLineSeparators",
        ])
        #expect(invalidRanges.count == 2)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(SourceRange(start: range.start, end: range.start)) }
        })
    }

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

@Suite
struct StringOrdinaryLookupTests {
    @Test
    func actualTextDeclarationsRetainAliasLexicalAndSafeReceiverSelection() throws {
        let manager = SourceManager()
        let path = "ordinary-string-lookup.kt"
        let user = manager.addFile(path: path, contents: Data("""
        package client
        import kotlin.text.toBooleanStrictOrNull as parseStrict
        fun plain(s: String): Boolean? = s.parseStrict()
        fun safe(s: String?): Boolean? = s?.parseStrict()
        fun lexical(s: String): Int {
            fun String.parseStrict(value: Int): Int = value
            return s.parseStrict(5)
        }
        fun iterate(s: String, action: (Int, Char) -> Unit): Unit = s.forEachIndexed(action = action)
        fun nominal(s: CharSequence, action: (Int, Char) -> Unit): Unit = s.forEachIndexed(action)
        fun safeIterate(s: String?, action: (Int, Char) -> Unit): Unit? = s?.forEachIndexed(action)
        """.utf8))
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let names = ["__bundled_kotlin/CharSequence.kt",
                     "__bundled_kotlin/text/StringsParsingBoolean.kt",
                     "__bundled_kotlin/text/CharSequenceForEach.kt"]
        var sourceIDs: [String: FileID] = [:]
        for name in names {
            let source = try #require(bundled.first { $0.path == name })
            sourceIDs[name] = manager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        // Include the real exception constructor dependency without pulling unrelated stack APIs.
        func text(_ name: String) throws -> String {
            String(decoding: try #require(bundled.first { $0.path == "__bundled_kotlin/" + name }).contents, as: UTF8.self)
        }
        func section(_ source: String, _ begin: String, _ end: String) throws -> String {
            let lower = try #require(source.range(of: begin)).lowerBound
            let upper = try #require(source.range(of: end, range: lower..<source.endIndex)).lowerBound
            return String(source[lower..<upper])
        }
        let throwable = try text("Throwable.kt"), exceptions = try text("Exceptions.kt")
        let support = "package kotlin\nimport kotlin.internal.KsSymbolName\n" + (try [
            section(throwable, "public open class Throwable {", "public fun Throwable.initCause("),
            section(throwable, "@KsSymbolName(\"__kk_throwable_message\")", "@KsSymbolName(\"__kk_throwable_stackTrace\")"),
            section(throwable, "@KsSymbolName(\"__kk_throwable_toString\")", "@KsSymbolName(\"__kk_printStderr\")"),
            section(exceptions, "public open class Exception :", "public open class IllegalAccessException :"),
            section(exceptions, "public open class IllegalArgumentException :", "public open class ConcurrentModificationException :"),
        ].joined(separator: "\n"))
        _ = manager.addFile(path: "__bundled_kotlin/TestStringExceptionSupport.kt", contents: Data(support.utf8), origin: .bundledStdlib)
        for name in ["__bundled_kotlin/internal/Annotations.kt", "__bundled_kotlin/RuntimeException/Stdlib.kt"] {
            let source = try #require(bundled.first { $0.path == name })
            _ = manager.addFile(path: name, contents: source.contents, origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringOrdinaryLookup", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var counts = [0, 0, 0]
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            let (callee, args, range, safe): (InternedString, [CallArgument], SourceRange, Bool)
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, arguments, site)?:
                (callee, args, range, safe) = (name, arguments, site, false)
            case let .safeMemberCall(_, name, _, arguments, site)?:
                (callee, args, range, safe) = (name, arguments, site, true)
            default: continue
            }
            guard range.start.file == user, ["parseStrict", "forEachIndexed"].contains(context.interner.resolve(callee)) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            if context.interner.resolve(callee) == "parseStrict", args.isEmpty {
                #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "text", "toBooleanStrictOrNull"])
                #expect(symbol.declSite?.start.file == sourceIDs[names[1]])
                #expect(signature.receiverType == sema.types.stringType)
                #expect(binding.parameterMapping.isEmpty)
                #expect(sema.bindings.exprType(for: id) == sema.types.makeNullable(sema.types.booleanType))
                counts[0] += 1
            } else if context.interner.resolve(callee) == "parseStrict" {
                #expect(symbol.declSite?.start.file == user)
                #expect(signature.receiverType == sema.types.stringType)
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
                counts[1] += 1
            } else {
                #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "text", "forEachIndexed"])
                #expect(symbol.declSite?.start.file == sourceIDs[names[2]])
                let receiver = try #require(signature.receiverType)
                guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected nominal CharSequence receiver")
                    continue
                }
                #expect(owner.classSymbol == sema.types.charSequenceInterfaceSymbol)
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.bindings.exprType(for: id) == (safe ? sema.types.makeNullable(sema.types.unitType) : sema.types.unitType))
                counts[2] += 1
            }
        }
        #expect(counts == [2, 1, 3])
    }

    @Test
    func missingTextDeclarationsRemainUnresolved() throws {
        let ctx = try semaContext(from: """
        fun probe(s: String, action: (Int, Char) -> Unit) {
            s.toBooleanStrictOrNull()
            s.forEachIndexed(action)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 2)], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var missing = 0
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            guard case let .memberCall(_, callee, _, _, _)? = ast.arena.expr(id),
                  ["toBooleanStrictOrNull", "forEachIndexed"].contains(ctx.interner.resolve(callee)) else { continue }
            #expect(sema.bindings.callBinding(for: id) == nil)
            missing += 1
        }
        #expect(missing == 2)
    }
}
