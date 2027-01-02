@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct AnnotationDefaultImportResolutionTests {
    @Test
    func bundledJvmFieldAnnotationsResolveThroughDefaultImports() throws {
        let source = """
        class C { @Volatile var v = 1; @Transient var t = 2 }
        """
        let input = FileManager.default.temporaryDirectory
            .appendingPathComponent("kuu-3475-\(UUID().uuidString).kt").path
        let context = CompilerDriver().runFrontend(
            options: CompilerOptions(
                moduleName: "KUU3475",
                inputs: [input],
                outputPath: input + ".out",
                emit: .kirDump,
                target: TargetTriple.hostDefault(),
                allowDefaultStdlibLibrary: false
            ),
            inMemorySources: [input: Data(source.utf8)]
        ).context

        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let fileID = try #require(context.sourceManager.fileID(forPath: input))
        let file = try #require(ast.file(for: fileID))
        for (name, expectedFQName) in [("Volatile", "kotlin.jvm.Volatile"), ("Transient", "kotlin.jvm.Transient")] {
            let resolved = resolveAnnotationSymbol(
                named: name,
                in: file,
                symbols: sema.symbols,
                interner: context.interner
            )
            let expected = expectedFQName.split(separator: ".").map { context.interner.intern(String($0)) }
            #expect(resolved == sema.symbols.lookup(fqName: expected))
        }
    }

    @Test(arguments: [false, true])
    func defaultImportPrecedesUnrelatedShortName(reverseOrder: Bool) {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let names = reverseOrder
            ? ["kotlin.jvm.Volatile", "kotlin.concurrent.Volatile"]
            : ["kotlin.concurrent.Volatile", "kotlin.jvm.Volatile"]
        for name in names { define(name, symbols: symbols, interner: interner) }
        let file = makeFile(package: "client", interner: interner)
        for fallback in [false, true] {
            let resolved = resolveAnnotationSymbol(
                named: "Volatile", in: file, symbols: symbols, interner: interner,
                allowGlobalShortNameFallback: fallback
            )
            #expect(resolved == symbols.lookup(fqName: ["kotlin", "jvm", "Volatile"].map(interner.intern)))
        }
    }

    @Test(arguments: ["named", "alias", "wildcard", "package", "lexical"])
    func explicitAndLexicalNamesRetainPriority(kind: String) {
        let interner = StringInterner()
        let symbols = SymbolTable()
        define("kotlin.jvm.Volatile", symbols: symbols, interner: interner)
        if kind == "lexical" { define("client.Owner", kind: .class, symbols: symbols, interner: interner) }
        let expected = kind == "package" ? "client.Volatile"
            : kind == "lexical" ? "client.Owner.Volatile"
            : kind == "alias" ? "custom.Marker" : "custom.Volatile"
        define(expected, symbols: symbols, interner: interner)
        let imports: [ImportDecl]
        switch kind {
        case "named", "alias", "wildcard":
            let location = SourceLocation(file: .invalid, offset: 0)
            imports = [ImportDecl(
                range: SourceRange(start: location, end: location),
                path: (kind == "wildcard" ? ["custom"] : ["custom", kind == "alias" ? "Marker" : "Volatile"]).map(interner.intern),
                alias: kind == "alias" ? interner.intern("Volatile") : nil,
                isWildcard: kind == "wildcard"
            )]
        default:
            imports = []
        }
        let resolved = resolveAnnotationSymbol(
            named: "Volatile",
            in: makeFile(package: "client", imports: imports, interner: interner),
            symbols: symbols, interner: interner,
            enclosingFQName: kind == "lexical" ? ["client", "Owner"].map(interner.intern) : []
        )
        #expect(resolved == symbols.lookup(fqName: expected.split(separator: ".").map { interner.intern(String($0)) }))
    }

    @discardableResult
    private func define(_ name: String, kind: SymbolKind = .annotationClass, symbols: SymbolTable, interner: StringInterner) -> SymbolID {
        let path = name.split(separator: ".").map { interner.intern(String($0)) }
        for count in 1..<path.count {
            let prefix = Array(path.prefix(count))
            if symbols.lookup(fqName: prefix) == nil {
                _ = symbols.define(kind: .package, name: prefix.last!, fqName: prefix, declSite: nil, visibility: .public)
            }
        }
        return symbols.define(kind: kind, name: path.last!, fqName: path, declSite: nil, visibility: .public)
    }

    private func makeFile(package: String, imports: [ImportDecl] = [], interner: StringInterner) -> ASTFile {
        ASTFile(fileID: .invalid, packageFQName: [interner.intern(package)], imports: imports,
                topLevelDecls: [], scriptBody: [])
    }
}

@Suite
struct AnnotationBundledSourceSupertypeTests {

    @Test
    func testBundledAnnotationKeepsAnyDirectSupertype() throws {
        let source = """
        annotation class Marker
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let annotationSym = try #require(ctx.symbol("kotlin.Annotation"))

        let anySym = try #require(ctx.symbol("kotlin.Any"))

        let directSupertypes = sema.symbols.directSupertypes(for: annotationSym)
        #expect(
            directSupertypes.contains(anySym),
            "kotlin.Annotation should list kotlin.Any as a direct supertype, got: \(directSupertypes)"
        )

        #expect(
            sema.types.isNominalSubtypeSymbol(annotationSym, of: anySym),
            "kotlin.Annotation should be a nominal subtype of kotlin.Any"
        )
    }

    @Test
    func testAnyMemberCallsOnAnnotationReceiverResolve() throws {
        let source = """
        annotation class Marker

        fun annotationToString(a: Annotation): String = a.toString()
        fun annotationHashCode(a: Annotation): Int = a.hashCode()
        fun annotationEquals(a: Annotation, b: Annotation?): Boolean = a.equals(b)
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let userDiagnostics = ctx.diagnostics.diagnostics.filter { diagnostic in
            guard let file = diagnostic.primaryRange?.start.file else { return true }
            return !ctx.sourceManager.path(of: file).hasPrefix("__bundled_")
        }
        #expect(!ctx.diagnostics.hasError)
        #expect(
            userDiagnostics.isEmpty,
            "Expected Any member calls on an Annotation receiver to resolve, got: \(userDiagnostics)"
        )
    }
}

extension AnnotationSemanticTests {

    @Test func testNonRepeatableAnnotationCannotBeAppliedMoreThanOnce() {
        let ctx = runSemaCollectingDiagnostics(
            """
            annotation class Ann(val x: Int, val s: String = "d")

            @Ann(1) @Ann(2, "s")
            fun f() = 1

            @Repeatable
            annotation class Tag(val value: String)

            @Tag("first") @Tag("second")
            fun tagged() = 1
            """
        )

        let repeatabilityErrors = diagnostics(
            withCode: "KSWIFTK-SEMA-ANNOTATION-NOT-REPEATABLE",
            in: ctx
        )
        let errorLocations = repeatabilityErrors.prefix(12).compactMap { diagnostic -> String? in
            guard let range = diagnostic.primaryRange else { return nil }
            let file = range.start.file
            let data = ctx.sourceManager.contents(of: file)
            let start = max(0, range.start.offset - 24)
            let end = min(data.count, range.end.offset + 24)
            let source = String(decoding: data[start ..< end], as: UTF8.self)
                .replacingOccurrences(of: "\n", with: " ")
            let line = ctx.sourceManager.lineColumn(of: range.start).line
            return "\(ctx.sourceManager.path(of: file)):\(line): \(source)"
        }
        #expect(
            repeatabilityErrors.count == 1,
            "Expected one non-repeatable use error, got \(repeatabilityErrors.count): \(errorLocations)"
        )
        #expect(repeatabilityErrors.allSatisfy(isError))
    }
}

@Suite
struct AnnotationStringConcatenationTests {
    @Test(arguments: [
        (#""A+B" + "C""#, "A+BC"),
        (#""""A+B""" + "C""#, "A+BC"),
        (#""" + "C""#, "C"),
        (#""""""" + """B""""#, "B"),
        (#"$$"A+B" + "C""#, "A+BC"),
        (#"$$"""A+B""" + "C""#, "A+BC"),
        (#"$$"" + "C""#, "C"),
        (#"$$"""""" + "C""#, "C"),
        (#""A\nB" + "C""#, "A\nBC"),
        (#""""A\nB""" + "C""#, #"A\nBC"#),
        (#""A\"+B" + "C""#, "A\"+BC"),
        (#""+" + """#, "+"),
        (#""" + "" + """#, ""),
        (#""\uD800" + "\uDC00""#, "𐀀")
    ])
    func foldsLiteralOperandsBeforeTokenTextLosesTheirBoundaries(expression: String, expected: String) throws {
        let (tokens, interner, diagnostics) = lex("@Marker(message = \(expression)) class Subject")
        #expect(!diagnostics.hasError)
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: true
        ))
        let argument = try #require(parsed.annotation.arguments.first)
        let value = SemaAnnotationArgument.value(argument, parameterName: "message")
        let literal = try #require(extractKotlinStringLiteralContent(value))
        #expect(decodeKotlinStringEscapes(literal.content) == expected)
    }

    @Test(arguments: [#""A" + name"#, #"name + "B""#, #""A+B""#, #""A${name}" + "B""#])
    func preservesNonliteralExpressionsAndExistingSingleLiteralMetadata(expression: String) throws {
        let (tokens, interner, _) = lex("@Marker(message = \(expression)) class Subject")
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: true
        ))
        let argument = try #require(parsed.annotation.arguments.first)
        #expect(!argument.contains(#"\u0041"#))
    }
}
