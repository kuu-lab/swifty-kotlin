@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct AnnotationFactoryStagesLeanMigrationTests {
    private func decision(
        _ phase: LeanAnnotationFactoryPhase,
        recordFQName: String = "sample.Tag",
        resolvedFQName: String = "sample.Tag",
        argumentCount: Int = 0,
        useSiteTarget: String? = nil,
        factoryAlreadyExists: Bool = false,
        annotationClassExists: Bool = true,
        constructionTokensExist: Bool = true,
        availableConstructorExists: Bool = true,
        typeCheckSucceeded: Bool = false,
        runtimeRetention: Bool = false
    ) throws -> LeanAnnotationFactoryDecision {
        try #require(LeanParser.annotationFactoryStageDecision(
            phase: phase,
            recordFQName: recordFQName,
            resolvedFQName: resolvedFQName,
            argumentCount: argumentCount,
            useSiteTarget: useSiteTarget,
            factoryAlreadyExists: factoryAlreadyExists,
            annotationClassExists: annotationClassExists,
            constructionTokensExist: constructionTokensExist,
            availableConstructorExists: availableConstructorExists,
            typeCheckSucceeded: typeCheckSucceeded,
            runtimeRetention: runtimeRetention
        ))
    }

    @Test
    func recordAndTypeCheckStagesClassifyMetadataAndDedicatedJSValidation() throws {
        #expect(try decision(.record, recordFQName: "kotlin.Metadata") == .metadata)
        #expect(try decision(.record, recordFQName: "kotlin.Metadata", factoryAlreadyExists: true) == .skip)
        #expect(try decision(.record) == .resolveConstruction)
        #expect(try decision(.typeCheck, availableConstructorExists: false) == .skip)

        let dedicatedCases: [(String, Int, String?)] = [
            ("kotlin.js.JsFileName", 0, nil),
            ("kotlin.js.JsExport", 1, nil),
            ("kotlin.js.ExperimentalJsExport", 1, nil),
            ("kotlin.js.JsStatic", 1, nil),
            ("kotlin.js.ExperimentalJsStatic", 1, nil),
            ("kotlin.js.ExperimentalJsFileName", 1, "file"),
        ]
        for (name, argumentCount, useSiteTarget) in dedicatedCases {
            #expect(try decision(
                .typeCheck,
                resolvedFQName: name,
                argumentCount: argumentCount,
                useSiteTarget: useSiteTarget
            ) == .dedicatedJSValidation, "\(name)")
        }
        #expect(try decision(.typeCheck, resolvedFQName: "kotlin.js.JsExport") == .continueTypeChecking)
        #expect(try decision(
            .typeCheck,
            resolvedFQName: "kotlin.js.ExperimentalJsFileName",
            argumentCount: 1,
            useSiteTarget: "class"
        ) == .continueTypeChecking)
    }

    @Test
    func runtimeFactoryStageRequiresSuccessfulRuntimeTypeCheckingAndNoExistingFactory() throws {
        #expect(try decision(
            .runtimeFactory,
            typeCheckSucceeded: true,
            runtimeRetention: true
        ) == .createRuntimeFactory)
        #expect(try decision(
            .runtimeFactory,
            typeCheckSucceeded: false,
            runtimeRetention: true
        ) == .skip)
        #expect(try decision(
            .runtimeFactory,
            typeCheckSucceeded: true,
            runtimeRetention: false
        ) == .skip)
        #expect(try decision(
            .runtimeFactory,
            factoryAlreadyExists: true,
            typeCheckSucceeded: true,
            runtimeRetention: true
        ) == .skip)
    }

    @Test
    func sourceAndBinaryAnnotationArgumentsStillReportTheirOwnTypeErrors() throws {
        let source = """
        @Retention(AnnotationRetention.SOURCE)
        annotation class SourceMark(val value: Int)
        @Retention(AnnotationRetention.BINARY)
        annotation class BinaryMark(val value: Int)
        @SourceMark("source") class SourceTagged
        @BinaryMark("binary") class BinaryTagged
        """
        let context = makeContextFromSource(source, includeStdlib: false)
        try runSema(context)

        let errors = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0473" && $0.severity == .error
        }
        #expect(errors.count == 2, "\(context.diagnostics.diagnostics)")
        let expectedOffsets = ["@SourceMark(\"source\")", "@BinaryMark(\"binary\")"].compactMap { target in
            source.range(of: target).map {
                source.distance(from: source.startIndex, to: source.index(after: $0.lowerBound))
            }
        }.sorted()
        let actualOffsets = errors.compactMap { $0.primaryRange?.start.offset }.sorted()
        #expect(actualOffsets == expectedOffsets, "\(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        for (ownerName, annotationName) in [("SourceTagged", "SourceMark"), ("BinaryTagged", "BinaryMark")] {
            let owner = try #require(sema.symbols.lookup(fqName: [context.interner.intern(ownerName)]))
            let record = try #require(sema.symbols.annotations(for: owner).first {
                $0.annotationFQName == annotationName
            })
            #expect(record.factorySymbol == nil, "\(ownerName)")
        }
    }

    @Test
    func repeatedPrimaryConstructorAnnotationCreatesOneRuntimeFactory() throws {
        let context = makeContextFromSource("""
        @Retention(AnnotationRetention.RUNTIME)
        @Target(AnnotationTarget.CONSTRUCTOR)
        annotation class Constructed(val value: Int)
        class Tagged @Constructed(1) constructor()
        """, includeStdlib: false)
        try runSema(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        let tagged = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Tagged")]))
        let metadata = try #require(sema.symbols.annotations(for: tagged).first {
            $0.annotationFQName == "kotlin.Metadata"
        })
        #expect(metadata.factorySymbol == nil)

        let constructor = try #require(sema.symbols.lookupAll(
            fqName: [context.interner.intern("Tagged"), context.interner.intern("<init>")]
        ).first { sema.symbols.symbol($0)?.kind == .constructor })
        let constructorAnnotations = sema.symbols.annotations(for: constructor)
        let factoryRecordIndex = try #require(constructorAnnotations.firstIndex {
            $0.annotationFQName == "Constructed"
        })
        let factoryRecord = constructorAnnotations[factoryRecordIndex]
        let factory = try #require(factoryRecord.factorySymbol)
        let factoryName = "$annotationFactory$\(constructor.rawValue)$\(factoryRecordIndex)"
        let matchingFactories = sema.symbols.lookupAll(fqName: [context.interner.intern(factoryName)])
        #expect(matchingFactories == [factory])
        #expect(sema.bindings.annotationFactoryExpressions[factory] != nil)
    }
}
