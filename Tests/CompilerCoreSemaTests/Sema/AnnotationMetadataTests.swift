@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct TypedAnnotationMetadataTests {
    @Test func annotatedElementReadsMaterializeTypedInstances() throws {
        let context = try kirContext(from: """
        import kotlin.reflect.KAnnotatedElement
        fun read(element: KAnnotatedElement): List<Annotation> = element.annotations
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let body = try findKIRFunctionBody(named: "read", in: #require(context.kir), interner: context.interner)
        let calls = kirCalls(in: body)
        for name in ["__kk_kclass_get_annotations_typed", "__kk_kcallable_get_annotations_typed"] {
            let call = try #require(calls.first { context.interner.resolve($0.callee) == name })
            #expect(call.arguments.count == 1)
            #expect(call.canThrow)
        }
        #expect(!calls.contains {
            ["__kk_kclass_get_annotations", "__kk_kcallable_get_metadata"].contains(context.interner.resolve($0.callee))
        })
        // Source implementations still dispatch through their interface getter.
        #expect(body.contains {
            guard case let .virtualCall(_, _, _, _, _, _, _, dispatch) = $0,
                  case .itableDynamic = dispatch else { return false }
            return true
        })
    }

    @Test func factoryLinkNamesRoundTripWithoutChangingLegacyMetadata() {
        let annotations = [MetadataAnnotationRecord(annotationFQName: "Legacy"),
                           MetadataAnnotationRecord(annotationFQName: "private.Named", arguments: ["value=1"],
                                                    factoryLinkName: "kk_fn_producer_annotation_factory_123")]
        let encoded = MetadataEncoder().serialize([MetadataRecord(kind: .class, fqName: "Tagged", annotations: annotations)])
        #expect(MetadataDecoder().decode(encoded).first?.annotations == annotations)
    }

    @Test func constructorTokensSurviveTheFrontendSnapshot() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        package factorycases
        annotation class Named(val value: String, val codes: IntArray = [1, 2])
        @Named(value = "x\\n" + "y", codes = [3, 4]) class Tagged
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let context = makeCompilationContext(inputs: paths, allowDefaultStdlibLibrary: true)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let ast = try #require(context.ast)
            let snapshot = try JSONDecoder().decode(ASTArenaSnapshot.self,
                                                    from: JSONEncoder().encode(ast.arena.snapshot()))
            let reconstructed = ASTArena(snapshot: snapshot)
            let tagged = try #require(reconstructed.declarations().compactMap { decl -> ClassDecl? in
                guard case let .classDecl(value) = decl,
                      context.interner.resolve(value.name) == "Tagged" else { return nil }
                return value
            }.first)
            #expect(tagged.annotations.first?.constructionTokens?.contains(where: { $0.kind == .symbol(.lBracket) }) == true)
            let sema = try #require(context.sema)
            let symbol = try #require(context.symbol("factorycases.Tagged"))
            let record = try #require(sema.symbols.annotations(for: symbol).first { $0.annotationFQName == "factorycases.Named" })
            let factory = try #require(record.factorySymbol)
            #expect(sema.bindings.annotationFactoryExpressions[factory] != nil)
            let records = MetadataEncoder().buildRecords(symbols: sema.symbols, types: sema.types, moduleName: "Factories",
                interner: context.interner, functionLinkNames: [factory: "kk_fn_factory_actual_link"], includeSynthetic: false)
            #expect(records.first { $0.fqName == "factorycases.Tagged" }?.annotations.first {
                $0.annotationFQName == "factorycases.Named"
            }?.factoryLinkName == "kk_fn_factory_actual_link")
        }
    }

    @Test func forwardConstantsAndPrivateInlineAnnotationsRemainValid() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        annotation class Tag(val x: Int)
        @Tag(A) class C
        const val B: Int = 1
        const val A: Int = B
        private annotation class PrivateTag
        @PrivateTag inline fun marked() {}
        typealias MyInt = Int
        class Numbers(vararg val values: MyInt)
        fun values(): IntArray = Numbers(1, 2).values
        class Holder { annotation class Nested(val value: String = "nested") }
        @Holder.Nested class NestedTagged
        fun nested(): Holder.Nested = Holder.Nested("explicit")
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let context = makeCompilationContext(inputs: paths, allowDefaultStdlibLibrary: true)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            var links: [SymbolID: String] = [:]
            for owner in [["Tag"], ["Holder", "Nested"]] {
                for name in ["equals", "hashCode", "toString"] {
                    let members = sema.symbols.lookupAll(fqName: (owner + [name]).map(context.interner.intern))
                    let member = try #require(members.first { sema.symbols.symbol($0)?.flags.contains(.synthetic) == true })
                    links[member] = "kk_annotation_" + (owner + [name]).joined(separator: "_")
                }
            }
            let records = MetadataEncoder().buildRecords(symbols: sema.symbols, types: sema.types,
                moduleName: "AnnotationLibrary", interner: context.interner, functionLinkNames: links, includeSynthetic: false)
            for owner in [["Tag"], ["Holder", "Nested"]] {
                for name in ["equals", "hashCode", "toString"] {
                    let member = try #require(records.first { $0.fqName == (owner + [name]).joined(separator: ".") })
                    #expect(member.externalLinkName == "kk_annotation_" + (owner + [name]).joined(separator: "_"))
                    #expect(records.first { $0.fqName == owner.joined(separator: ".") }?.vtableSlots?.contains(name) == true)
                }
            }
            #expect(!records.contains { $0.fqName == "PrivateTag" || $0.fqName.hasPrefix("PrivateTag.") })
        }
    }

    @Test func annotationArrayLiteralsIgnoreUserFactoryNames() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        fun intArrayOf(vararg values: Int): IntArray = kotlin.intArrayOf(*values)
        fun arrayOf(vararg values: String): Array<out String> = kotlin.arrayOf(*values)
        annotation class Tag(val ints: IntArray, val names: Array<String>)
        @Tag([1, 2], ["a", "b"]) class Tagged
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let context = makeCompilationContext(inputs: paths, allowDefaultStdlibLibrary: true)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        }
    }

    @Test func annotationConstructionPreservesUnvalidatedAndNestedOptInChecks() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR) annotation class Marker
        @Marker annotation class ExperimentalTag
        @OptIn(Marker::class) annotation class Outer(val nested: ExperimentalTag)
        @ExperimentalTag fun rootUsage() {}
        @Outer(ExperimentalTag()) fun nestedUsage() {}
        @OptIn(Marker::class) @ExperimentalTag fun safeRootUsage() {}
        @OptIn(Marker::class) @Outer(ExperimentalTag()) fun safeNestedUsage() {}
        """
        let context = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-OPT-IN", atLeast: true)], allowDefaultStdlibLibrary: true)
        let diagnostics = context.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
        #expect(diagnostics.count == 2, "\(context.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy { $0.message.contains("Marker") })
        #expect(context.diagnostics.diagnostics.filter { $0.code != "KSWIFTK-SEMA-OPT-IN" }.isEmpty)
    }

    @Test func nonconstantAnnotationArgumentsAndNonannotationLookupAreRejected() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        import kotlin.reflect.full.findAnnotation
        annotation class Named(val value: String)
        fun value(): String = "not constant"
        @Named(value()) class Tagged
        @Retention(AnnotationRetention.SOURCE) annotation class SourceName(val value: String)
        @Retention(AnnotationRetention.BINARY) annotation class BinaryName(val value: String)
        @SourceName(value()) @BinaryName(value()) class HiddenTagged
        annotation class DefaultName(val value: String = value())
        enum class E { A }
        @Named("${E.A}") class InterpolatedEnum
        fun main() { Tagged::class.findAnnotation<Int>() }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let context = makeCompilationContext(inputs: paths, allowDefaultStdlibLibrary: true)
            try runSema(context)
            #expect(context.diagnostics.diagnostics.contains { $0.message.contains("compile-time constants") })
            let lookupOffset = try #require(source.range(of: "Tagged::class.findAnnotation<Int>()")).lowerBound
            let expectedOffset = source[..<lookupOffset].utf8.count
            #expect(context.diagnostics.diagnostics.contains {
                $0.severity == .error && $0.code == "KSWIFTK-SEMA-BOUND"
                    && $0.primaryRange?.start.offset == expectedOffset
            })
            #expect(context.diagnosticsWithCode("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST").count >= 5)
        }
    }

    @Test func genericAnnotationApplicationsKeepTypeArguments() throws {
        let source = """
        annotation class TA<T>
        annotation class TB<T, U>
        @TA<Int> class C {
            @TA<String> fun f(@TA<Boolean> x: Int): Int = x
            @TA<Long> val p: Int = 1
        }
        @TB<Int, String> fun top() {}
        @TA<TB<Int, String>> class Nested
        @TA<(Int) -> Int> class FunctionTyped
        class Holder {
            annotation class Qualified<T>
        }
        @Holder.Qualified<Int> class QualifiedUsage
        """
        let context = makeBoundIdentityContext(source)
        try runSema(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let tagged = try #require(ast.arena.declarations().compactMap { declaration -> ClassDecl? in
            guard case let .classDecl(value) = declaration,
                  context.interner.resolve(value.name) == "C" else { return nil }
            return value
        }.first)
        let annotation = try #require(tagged.annotations.first)
        #expect(annotation.name == "TA")
        #expect(annotation.arguments.isEmpty)
        #expect(annotation.constructionTokens?.contains(where: { $0.kind == .symbol(.lessThan) }) == true)
        #expect(annotation.constructionTokens?.contains(where: { $0.kind == .symbol(.greaterThan) }) == true)
        let sema = try #require(context.sema)
        let classSymbol = try #require(context.symbol("C"))
        #expect(sema.symbols.annotations(for: classSymbol).contains { $0.annotationFQName == "TA" })
        let functionSymbol = try #require(context.symbol("top"))
        #expect(sema.symbols.annotations(for: functionSymbol).contains { $0.annotationFQName == "TB" })
        let functionTypedSymbol = try #require(context.symbol("FunctionTyped"))
        #expect(sema.symbols.annotations(for: functionTypedSymbol).contains { $0.annotationFQName == "TA" })
        let qualifiedSymbol = try #require(context.symbol("QualifiedUsage"))
        #expect(sema.symbols.annotations(for: qualifiedSymbol).contains { $0.annotationFQName == "Holder.Qualified" })
    }

    @Test func nonGenericAnnotationRejectsTypeArguments() throws {
        let source = """
        annotation class Plain
        @Plain<Int> class C
        """
        let context = makeBoundIdentityContext(source)
        try runSema(context)
        #expect(context.diagnostics.hasError)
    }

    @Test func typePositionAnnotationTypeArgumentsAreValidated() throws {
        let valid = """
        annotation class TA<T>
        annotation class Pair<T, U>
        typealias Dup<T> = Pair<T, T>
        fun ok(x: @TA<Int> Int): Int = x
        fun alias(x: @Dup<Int> Int): Int = x
        class Foo<T> {
            fun f(x: @TA<T> Int): Int = x
        }
        fun <T> g(x: @TA<T> Int): Int = x
        class Outer<T> {
            inner class Inner {
                fun f(x: @TA<T> Int): Int = x
            }
        }
        class OuterWithLocal<T> {
            fun make() {
                class Local {
                    fun f(x: @TA<T> Int): Int = x
                }
            }
        }
        """
        let validContext = makeBoundIdentityContext(valid)
        try runSema(validContext)
        #expect(!validContext.diagnostics.hasError, "\(validContext.diagnostics.diagnostics)")

        let invalid = """
        annotation class Plain
        annotation class TA<T>
        fun badPlain(x: @Plain<Int> Int) {}
        fun badArity(x: @TA<Int, String> Int) {}
        fun badMissing(x: @TA<Missing> Int) {}
        class Outer<T> {
            class Nested {
                fun badNested(x: @TA<T> Int) {}
                fun make() {
                    class Local {
                        fun badLocal(x: @TA<T> Int) {}
                    }
                }
            }
            companion object {
                fun badCompanion(x: @TA<T> Int) {}
            }
        }
        """
        let invalidContext = makeBoundIdentityContext(invalid)
        try runSema(invalidContext)
        #expect(invalidContext.diagnostics.hasError, "\(invalidContext.diagnostics.diagnostics)")
        #expect(invalidContext.diagnosticsWithCode("KSWIFTK-SEMA-0495").count >= 2)
        #expect(invalidContext.diagnostics.diagnostics.contains { $0.message.contains("Unresolved type 'Missing'") })
        #expect(invalidContext.diagnostics.diagnostics.contains { $0.message.contains("Unresolved type 'T'") })
    }
}

@Suite(.serialized)
struct AnnotationRetentionMetadataTests {
    @Test
    func optionalRetentionMetadataRoundTripsAlongsideLegacyRecords() throws {
        let annotations = [
            MetadataAnnotationRecord(annotationFQName: "Legacy"),
            MetadataAnnotationRecord(annotationFQName: "Hidden", arguments: ["value=1"], useSiteTarget: "field", retention: .binary),
        ]
        let encoder = MetadataEncoder()
        let decoded = MetadataDecoder().decode(encoder.serialize([
            MetadataRecord(kind: .class, fqName: "Tagged", annotations: annotations),
        ]))
        #expect(decoded.first?.annotations == annotations)
    }

    @Test
    func exportPreservesBinaryAndCanonicalizesProducerAliases() throws {
        let source = """
        import kotlin.annotation.Retention as Keep
        import kotlin.annotation.AnnotationRetention.BINARY as Bin
        import kotlin.annotation.AnnotationRetention.SOURCE as SourceOnly
        @Keep(((SourceOnly))) annotation class SourceMark
        @Keep(value = (Bin)) annotation class BinaryMark
        @Keep(Bin) private annotation class Hidden
        annotation class DefaultMark
        @SourceMark @BinaryMark @DefaultMark @Hidden class Tagged
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let tagged = try #require(context.symbol("Tagged"))
            let sourceAnnotations = sema.symbols.annotations(for: tagged)
            #expect(Set(sourceAnnotations.map(\.annotationFQName)) == ["SourceMark", "BinaryMark", "DefaultMark", "Hidden", "kotlin.Metadata"])
            let encoder = MetadataEncoder()
            let records = encoder.buildRecords(
                symbols: sema.symbols, types: sema.types, moduleName: "RetentionProducer",
                interner: context.interner, functionLinkNames: [:], includeSynthetic: false
            )
            let decoded = MetadataDecoder().decode(encoder.serialize(records))
            let exported = try #require(decoded.first { $0.fqName == "Tagged" })
            #expect(Set(exported.annotations.map(\.annotationFQName)) == ["BinaryMark", "DefaultMark", "Hidden", "kotlin.Metadata"])
            #expect(!decoded.contains { $0.fqName == "Hidden" })
            let hidden = try #require(exported.annotations.first { $0.annotationFQName == "Hidden" })
            #expect(hidden.retention == .binary)
            #expect(resolvedAnnotationRetention(hidden, symbols: SymbolTable(), interner: context.interner) == .binary)
            let binary = try #require(decoded.first { $0.fqName == "BinaryMark" })
            let retention = try #require(binary.annotations.first { $0.annotationFQName == "kotlin.annotation.Retention" })
            #expect(retention.arguments.count == 1)
            #expect(retention.arguments.first?.hasSuffix("kotlin.annotation.AnnotationRetention.BINARY") == true)
            #expect(exported.annotations.first { $0.annotationFQName == "BinaryMark" }?.retention == .binary)
        }
    }

    @Test
    func nestedClassifiersPrecedeImportsAndRootPackages() throws {
        let root = """
        package Holder
        @Retention(AnnotationRetention.BINARY) annotation class Mark
        """
        let imported = """
        package other
        @Retention(AnnotationRetention.BINARY) annotation class Mark
        """
        let source = """
        package p
        import other.Mark
        import kotlin.annotation.AnnotationRetention.BINARY as RUNTIME
        class Holder { annotation class Mark }
        @Holder.Mark class Relative
        class Shadow {
            @Mark class Tagged
            annotation class Mark
        }
        @Retention(AnnotationRetention.RUNTIME) annotation class Visible
        @Visible class RuntimeTagged
        """
        try withTemporaryFiles(contents: [root, imported, source]) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            for (name, annotation) in [("p.Relative", "p.Holder.Mark"), ("p.Shadow.Tagged", "p.Shadow.Mark"), ("p.RuntimeTagged", "p.Visible")] {
                let symbol = try #require(sema.symbols.lookup(fqName: name.split(separator: ".").map { context.interner.intern(String($0)) }))
                let metadata = try #require(sema.symbols.annotations(for: symbol).first)
                #expect(metadata.annotationFQName == annotation)
                #expect(resolvedAnnotationRetention(metadata, symbols: sema.symbols, interner: context.interner) == .runtime)
            }
        }
    }
}

@Suite
struct AnnotationMemberTypeLeanMigrationTests {
    private func makeNoStdlibContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return context
    }

    private func annotationDiagnostics(_ source: String) throws -> [Diagnostic] {
        let context = makeNoStdlibContext(source)
        try runSema(context)
        return context.diagnosticsWithCode("KSWIFTK-SEMA-0411")
    }

    private func annotationOffset(in source: String) throws -> Int {
        let range = try #require(source.range(of: "annotation class"))
        return source.distance(from: source.startIndex, to: range.lowerBound)
    }

    @Test
    func enumArrayPrimitiveArrayAndNonNullScalarsAreLegal() throws {
        let source = """
        enum class Direction { NORTH }
        annotation class Meta(val value: Int)
        annotation class Valid(
            val primitive: Int,
            val text: String,
            val enumValue: Direction,
            val annotationValue: Meta,
            val reflected: KClass<Direction>,
            val values: Array<Direction>,
            val ints: IntArray
        )
        """
        let context = makeNoStdlibContext("import kotlin.reflect.KClass\n" + source)
        try runSema(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(context.diagnosticsWithCode("KSWIFTK-SEMA-0411").isEmpty)
    }

    @Test
    func nullableScalarIsRejectedAtAnnotationDeclaration() throws {
        let source = """
annotation class InvalidNullable(val value: String?)
"""
        let diagnostics = try annotationDiagnostics(source)
        #expect(diagnostics.count == 1)
        let expectedOffset = try annotationOffset(in: source)
        #expect(diagnostics.first?.primaryRange?.start.offset == expectedOffset)
    }

    @Test
    func starAndProjectedArrayElementsAreRejectedAtAnnotationDeclaration() throws {
        for type in ["Array<*>", "Array<out Direction>", "Array<in Direction>"] {
            let source = """
enum class Direction { NORTH }
annotation class InvalidProjection(val value: \(type))
"""
            let diagnostics = try annotationDiagnostics(source)
            #expect(diagnostics.count == 1, "\(type): \(diagnostics)")
            let expectedOffset = try annotationOffset(in: source)
            #expect(diagnostics.first?.primaryRange?.start.offset == expectedOffset, "\(type)")
        }
    }

    @Test
    func userTypeWithSameShortNameAsKotlinArrayIsRejected() throws {
        let source = """
class Array<T>
enum class Direction { NORTH }
annotation class InvalidSameName(val value: Array<Direction>)
"""
        let diagnostics = try annotationDiagnostics(source)
        #expect(diagnostics.count == 1)
        let expectedOffset = try annotationOffset(in: source)
        #expect(diagnostics.first?.primaryRange?.start.offset == expectedOffset)
    }
}

@Suite
struct AnnotationFactoryResolvedClassifierTests {
    @Test(arguments: [false, true], ["BINARY", "RUNTIME"])
    func qualifiedPrivateAnnotationRespectsVisibilityAndSuppression(useArtifact: Bool, retention: String) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let artifact = useArtifact ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let definition = """
        package hidden
        @Retention(AnnotationRetention.\(retention))
        private annotation class Hidden
        """
        let usage = """
        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        @hidden.Hidden fun allowed() {}
        @hidden.Hidden fun forbidden() {}
        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE") @hidden.Hidden val allowedProperty = 1
        @hidden.Hidden val forbiddenProperty = 2
        class Allowed @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE") @hidden.Hidden constructor(value: Int) {
            @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE") @hidden.Hidden constructor() : this(1)
        }
        class Forbidden @hidden.Hidden constructor(value: Int) {
            @hidden.Hidden constructor() : this(1)
        }
        """
        let ctx = try semaContext(from: [definition, usage], expecting: [.anySeverity("KSWIFTK-SEMA-0040", atLeast: true)], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        let usageFile = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath(1)))
        let errors = ctx.errorDiagnostics
        let errorLines = errors.compactMap { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        }
        #expect(errors.count == 4, "\(errors)")
        #expect(Set(errorLines) == [3, 5, 9, 10], "\(errors)")
        #expect(errors.allSatisfy {
            $0.code == "KSWIFTK-SEMA-0040"
                && $0.message.contains("'Hidden'")
                && !$0.message.contains("$annotationResolved")
                && $0.primaryRange?.start.file == usageFile
        }, "\(errors)")
    }
}

extension AnnotationRetentionMetadataTests {
    @Test(arguments: [
        ("value = ((\u{200B}AnnotationRetention.SOURCE\u{00A0}))", "SOURCE"),
        ("\r\n ((.kotlin..annotation.AnnotationRetention.BINARY.))\t", "BINARY"),
        ("value = ((RUNTIME))", "RUNTIME"),
        ("((UNKNOWN))", "RUNTIME"),
        ("(BINARY)(SOURCE)", "RUNTIME"),
        ("((BINARY)", "RUNTIME"),
        ("((BINARY)))", "RUNTIME"),
        ("AnnotationRetention . BINARY", "RUNTIME"),
        ("=key= ((BINARY))", "BINARY"),
        ("SOURCE=", "SOURCE"),
        ("key==BINARY", "RUNTIME"),
        ("x=\u{0301}BINARY", "RUNTIME"),
        ("prefix.\u{0301}BINARY", "RUNTIME"),
        ("", "RUNTIME"),
    ])
    func classifiesLegacyRetentionSpellings(argument: String, expected: String) {
        #expect(LeanParser.annotationRetentionKind(argument).rawValue == expected)
    }

    @Test
    func canonicalizesOnlyMatchingRetentionEntryImports() {
        let interner = StringInterner()
        let fileID = FileID(rawValue: 0)
        let location = SourceLocation(file: fileID, offset: 0)
        let range = SourceRange(start: location, end: location)
        func entryImport(_ path: [String], as alias: String? = nil) -> ImportDecl {
            ImportDecl(range: range, path: path.map(interner.intern), alias: alias.map(interner.intern))
        }
        let enumPath = ["kotlin", "annotation", "AnnotationRetention"]
        let file = ASTFile(
            fileID: fileID, packageFQName: [],
            imports: [
                entryImport(["somewhere", "elsewhere", "OtherRetention", "RUNTIME"], as: "Bin"),
                entryImport(["kotlin", "annotation.AnnotationRetention", "RUNTIME"], as: "Bin"),
                entryImport(enumPath + ["BINARY"], as: "Bin"),
                entryImport(enumPath + ["SOURCE"], as: "Bin"),
                entryImport(enumPath + ["SOURCE"], as: "Café"),
                entryImport(enumPath + ["BINARY"], as: "RUNTIME"),
                entryImport(enumPath + ["UNKNOWN"], as: "Bad"),
                entryImport(enumPath + ["SOURCE"], as: "Bad"),
                entryImport(enumPath + ["SOURCE"]),
                entryImport(enumPath + ["RUNTIME"], as: "Live"),
            ],
            topLevelDecls: [], scriptBody: []
        )
        let binary = "kotlin.annotation.AnnotationRetention.BINARY"
        let source = "kotlin.annotation.AnnotationRetention.SOURCE"
        let runtime = "kotlin.annotation.AnnotationRetention.RUNTIME"
        let spellings = [
            " va\u{0301}lue  =\u{2003}((\tBin\u{00A0}))\r\n",
            "((Cafe\u{0301}))",
            "((AnnotationRetention.RUNTIME))",
            "source=((SOURCE))",
            "((Bad))",
            "value=((Live))",
            "=(Bin)",
            "Bin=",
            "(Bin)(Bin)",
            "value=(Bin",
        ]
        let result = canonicalRetentionArguments(spellings, file: file, interner: interner)
        #expect(result == [
            " va\u{0301}lue  =\(binary)", source, "((AnnotationRetention.RUNTIME))",
            "source=((SOURCE))", "((Bad))", "value=\(runtime)", "=\(binary)", "Bin=\(binary)",
            "(Bin)(Bin)", "value=(Bin",
        ])
        #expect(Array(result[0].utf8) == Array(" va\u{0301}lue  =\(binary)".utf8))
        #expect(canonicalRetentionArguments(spellings, file: nil, interner: interner) == spellings)
    }
}
