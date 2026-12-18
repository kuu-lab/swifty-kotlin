@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct AnnotationFactoryStagesLeanMigrationTests {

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
        let context = try semaContext(from: """
        @Retention(AnnotationRetention.RUNTIME)
        @Target(AnnotationTarget.CONSTRUCTOR)
        annotation class Constructed(val value: Int)
        class Tagged @Constructed(1) constructor()
        """, includeStdlib: false)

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
