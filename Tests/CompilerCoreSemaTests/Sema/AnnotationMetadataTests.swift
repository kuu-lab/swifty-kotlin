@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct AnnotationRetentionMetadataTests {
    @Test
    func syntheticMetaAnnotationRegistrationKeepsPairOrderAndExistingMetadata() throws {
        let previousIndex = BundledSyntheticStubRegistration.bundledIndex
        let previousTypes = BundledSyntheticStubRegistration.types
        let previousSkippedCount = BundledSyntheticStubRegistration.skippedCount
        defer {
            BundledSyntheticStubRegistration.bundledIndex = previousIndex
            BundledSyntheticStubRegistration.types = previousTypes
            BundledSyntheticStubRegistration.skippedCount = previousSkippedCount
        }
        for preexisting in [false, true] {
            let phase = DataFlowSemaPhase()
            let symbols = SymbolTable()
            let types = TypeSystem()
            let interner = StringInterner()
            types.symbolTable = symbols
            BundledSyntheticStubRegistration.bundledIndex = .empty
            BundledSyntheticStubRegistration.types = types
            BundledSyntheticStubRegistration.skippedCount = 0
            let packageFQName = phase.ensurePackage(path: ["kotlin", "annotation"], symbols: symbols, interner: interner)
            let packageSymbol = try #require(symbols.lookup(fqName: packageFQName))
            let existingMarker = MetadataAnnotationRecord(annotationFQName: "ExistingMarker")
            let targetRecord = MetadataAnnotationRecord(
                annotationFQName: "kotlin.annotation.Target", arguments: ["AnnotationTarget.ANNOTATION_CLASS"]
            )
            var existingTarget: SymbolID?
            if preexisting {
                let name = interner.intern("Target")
                let id = symbols.define(
                    kind: .annotationClass, name: name, fqName: packageFQName + [name],
                    declSite: nil, visibility: .private, flags: []
                )
                symbols.setAnnotations([existingMarker], for: id)
                existingTarget = id
            }
            var previousIDs: [SymbolID] = []
            for _ in 0 ..< 2 {
                phase.registerSyntheticKotlinAnnotationStubs(symbols: symbols, types: types, interner: interner)
                var ids: [SymbolID] = []
                for name in ["Target", "MustBeDocumented", "Repeatable", "Retention"] {
                    let path = packageFQName + [interner.intern(name)]
                    let candidates = symbols.lookupAll(fqName: path)
                    try #require(candidates.count == 1)
                    let id = try #require(candidates.first)
                    let info = try #require(symbols.symbol(id))
                    #expect(info.kind == .annotationClass)
                    #expect(info.flags == (id == existingTarget ? [] : [.synthetic]))
                    #expect(info.visibility == (id == existingTarget ? .private : .public))
                    #expect(symbols.parentSymbol(for: id) == packageSymbol)
                    #expect(symbols.annotations(for: id) == (id == existingTarget ? [existingMarker, targetRecord] : [targetRecord]))
                    ids.append(id)
                }
                for name in ["AnnotationTarget", "AnnotationRetention"] {
                    let id = try #require(symbols.lookup(fqName: packageFQName + [interner.intern(name)]))
                    #expect(symbols.symbol(id)?.kind == .enumClass)
                    ids.append(id)
                }
                #expect(ids.map(\.rawValue) == ids.map(\.rawValue).sorted())
                if let existingTarget {
                    #expect(ids.first == existingTarget)
                }
                if !previousIDs.isEmpty {
                    #expect(ids == previousIDs)
                }
                previousIDs = ids
            }
        }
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
struct AnnotationMemberTypeValidationTests {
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
