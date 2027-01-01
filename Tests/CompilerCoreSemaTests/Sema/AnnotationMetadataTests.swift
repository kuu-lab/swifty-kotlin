@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct AnnotationRetentionMetadataTests {
    @Test(arguments: [false, true])
    func primaryPropertyAnnotationTargetsUseTheDeclaringFilesImports(reverseFiles: Bool) throws {
        let declaration = """
        package definitions
        import kotlin.annotation.Target as Choose
        @Choose(AnnotationTarget.PROPERTY) annotation class PropertyMark
        @Choose(AnnotationTarget.PROPERTY, AnnotationTarget.VALUE_PARAMETER) annotation class DualMark
        """
        let consumer = """
        package use
        import definitions.PropertyMark as Mark
        import definitions.DualMark
        class Holder(@Mark val implicit: Int, @property:Mark val explicit: Int,
            @DualMark val parameter: Int, @property:DualMark val property: Int,
            val plain: Int) {
            class Nested(@Mark val nested: Int)
        }
        """
        let unrelated = (0..<12).map { "class Plain\($0)(val ordinary: Int)" }.joined(separator: "\n")
        let sources = [declaration, consumer, "package unrelated\n" + unrelated]
        try withTemporaryFiles(contents: reverseFiles ? Array(sources.reversed()) : sources) { paths in
            let context = try makeCompilationContext(
                inputs: paths, bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"]
            )
            try runSema(context)
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            for (name, annotationName) in [
                ("use.Holder.implicit", "definitions.PropertyMark"),
                ("use.Holder.explicit", "definitions.PropertyMark"),
                ("use.Holder.parameter", nil),
                ("use.Holder.property", "definitions.DualMark"),
                ("use.Holder.plain", nil),
                ("use.Holder.Nested.nested", "definitions.PropertyMark"),
                ("unrelated.Plain0.ordinary", nil),
            ] {
                let property = try #require(context.symbol(name))
                let annotations = sema.symbols.annotations(for: property).filter {
                    $0.annotationFQName == "definitions.PropertyMark" || $0.annotationFQName == "definitions.DualMark"
                }
                #expect(annotations.map(\.annotationFQName) == (annotationName.map { [$0] } ?? []))
                let parameter = try #require(sema.bindings.primaryConstructorPropertyParameters[property])
                #expect(sema.symbols.parentSymbol(for: property) == sema.symbols.parentSymbol(for: parameter.constructor))
                #expect(parameter.type == sema.symbols.propertyType(for: property))
            }
        }
    }

    @Test
    func bareSemaDoesNotDeclareStdlibAnnotations() throws {
        let ctx = try semaContext(
            from: "import kotlin.annotation.AnnotationTarget\nfun use(target: AnnotationTarget) {}",
            expecting: [.error("KSWIFTK-SEMA-UNRESOLVED-IMPORT"), .error("KSWIFTK-SEMA-0025", containing: "AnnotationTarget")]
        )
        let sema = try #require(ctx.sema)
        #expect(sema.types.annotationInterfaceSymbol == nil)
        for name in [
            "kotlin.Annotation", "kotlin.Deprecated", "kotlin.DeprecatedSinceKotlin", "kotlin.ReplaceWith",
            "kotlin.Suppress", "kotlin.WasExperimental", "kotlin.IntroducedAt", "kotlin.DslMarker",
            "kotlin.annotation.Target", "kotlin.annotation.Retention", "kotlin.annotation.Repeatable",
            "kotlin.annotation.MustBeDocumented", "kotlin.annotation.AnnotationTarget", "kotlin.annotation.AnnotationRetention",
        ] {
            #expect(ctx.symbol(name) == nil, "\(name)")
        }
    }

    @Test
    func bundledAnnotationDeclarationsOwnTheirMetadataAndSupertypes() throws {
        let ctx = try semaContext(
            from: "annotation class Marker\nfun asAnnotation(value: Marker): Annotation = value",
            bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"]
        )
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let annotation = try #require(ctx.symbol("kotlin.Annotation"))
        #expect(sema.types.annotationInterfaceSymbol == annotation)
        #expect(symbols.symbol(annotation)?.kind == .interface)
        #expect(!symbols.isSyntheticStubSymbol(annotation))
        let annotationFile = try #require(symbols.sourceFileID(for: annotation))
        #expect(ctx.sourceManager.path(of: annotationFile) == "__bundled_kotlin/Annotation.kt")
        let any = try #require(ctx.symbol("kotlin.Any"))
        #expect(symbols.directSupertypes(for: annotation).contains(any))
        #expect(sema.types.isNominalSubtypeSymbol(annotation, of: any))
        let marker = try #require(ctx.symbol("Marker"))
        #expect(symbols.directSupertypes(for: marker).contains(annotation))
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0102").isEmpty)
        for name in ["Target", "Retention", "Repeatable", "MustBeDocumented", "AnnotationTarget", "AnnotationRetention"] {
            let path = ["kotlin", "annotation", name].map(ctx.interner.intern)
            let ids = symbols.lookupAll(fqName: path)
            try #require(ids.count == 1)
            let id = try #require(ids.first)
            let declaration = try #require(symbols.symbol(id))
            #expect(!declaration.flags.contains(.synthetic))
            #expect(declaration.visibility == .public)
            let file = try #require(symbols.sourceFileID(for: id))
            #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
            #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/annotation/Annotations.kt")
            if name == "AnnotationTarget" || name == "AnnotationRetention" {
                #expect(declaration.kind == .enumClass)
            } else {
                #expect(declaration.kind == .annotationClass)
                let targets = symbols.annotations(for: id).filter { $0.annotationFQName == "kotlin.annotation.Target" }
                #expect(targets.map(\.arguments) == [["AnnotationTarget.ANNOTATION_CLASS"]])
            }
        }
        let retention = try #require(ctx.symbol("kotlin.annotation.Retention.<init>"))
        let signature = try #require(symbols.functionSignature(for: retention))
        #expect(signature.valueParameterHasDefaultValues == [true])
        #expect(!symbols.isSyntheticStubSymbol(retention))
    }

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
            let context = try makeCompilationContext(
                inputs: paths, bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"]
            )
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
            let context = try makeCompilationContext(
                inputs: paths, bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"]
            )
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
struct AnnotationMemberTypeValidationTests {
    private func annotationDiagnostics(_ source: String) throws -> [Diagnostic] {
        let context = makeContextFromSource(source)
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
        let context = makeContextFromSource("import kotlin.reflect.KClass\n" + source)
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
    @Test(arguments: ["BINARY", "RUNTIME"])
    func qualifiedPrivateAnnotationRespectsVisibilityAndSuppression(retention: String) throws {
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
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
        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_MEMBER", "")
        fun rangeProbe(): Int =
            1
        @Suppress("INVISIBLE_MEMBER")
        val getterProbe: Int
            get() = 1
        fun unsuppressedProbe(): Int = 1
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

        let ast = try #require(ctx.ast)
        var checked: Set<String> = []
        for rawID in 0 ..< ast.arena.declCount {
            guard let declaration = ast.arena.decl(DeclID(rawValue: Int32(rawID))) else { continue }
            let name: String
            let body: FunctionBody
            switch declaration {
            case let .funDecl(function) where function.range.start.file == usageFile:
                name = ctx.interner.resolve(function.name)
                body = function.body
            case let .propertyDecl(property) where property.range.start.file == usageFile:
                guard let getter = property.getter else { continue }
                name = ctx.interner.resolve(property.name)
                body = getter.body
            default:
                continue
            }
            guard ["rangeProbe", "getterProbe", "unsuppressedProbe"].contains(name),
                  case let .expr(_, bodyRange) = body else { continue }
            #expect(ctx.diagnostics.isSuppressed(
                code: "KSWIFTK-SEMA-0040", range: bodyRange, severity: .error
            ) == (name != "unsuppressedProbe"))
            checked.insert(name)
        }
        #expect(checked == ["rangeProbe", "getterProbe", "unsuppressedProbe"])
    }
}

extension AnnotationRetentionMetadataTests {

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
