@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ArchivedCollectionExtensionDispatchTests {
    @Test
    func importedOverrideUsesItsProducerLinkage() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("OverrideLibrary.kklib")

        try withTemporaryFile(contents: """
        package producer
        fun Collection<Int?>.requireNoNulls(): String = "imported"
        """) { path in
            let producer = makeCompilationContext(
                inputs: [path], moduleName: "OverrideLibrary", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToLowering(producer)
            try CodegenPhase().run(producer)
        }
        try withTemporaryFile(contents: """
        package consumer
        import producer.requireNoNulls
        private fun Collection<Int?>.requireNoNulls(): String = "package"
        fun use(values: Collection<Int?>): String = values.requireNoNulls()
        """) { path in
            let consumer = makeCompilationContext(
                inputs: [path], searchPaths: [library.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToKIR(consumer)
            let sema = try #require(consumer.sema)
            let interner = consumer.interner
            let fqn = ["producer", "requireNoNulls"].map(interner.intern)
            let imported = try #require(sema.symbols.lookupAll(fqName: fqn).first {
                sema.symbols.symbol($0)?.flags.contains(.importedLibrary) == true
            })
            let linkage = try #require(sema.symbols.externalLinkName(for: imported))
            let module = try #require(consumer.kir)
            let function = try #require(findAllKIRFunctions(in: module).first {
                $0.name == interner.intern("use")
            })
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction else { return false }
                return symbol == imported && interner.resolve(callee) == linkage && arguments.count == 1
            })
        }
    }
}

@Suite
struct CanonicalCollectionDestinationLookupTests {
    @Test(arguments: [false, true], [false, true])
    func retainedDestinationBoundsUseCanonicalClassifier(imported: Bool, archivedStdlib: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let declaration = """
            package adapters
            class MutableCollection<T>
            """
        let project: String?
        if imported {
            let library = directory.appendingPathComponent("ForeignCollection.kklib")
            try withTemporaryFile(contents: declaration) { path in
                let producer = makeCompilationContext(inputs: [path], moduleName: "ForeignCollection",
                    emit: .library, outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false)
                try runToLowering(producer)
                try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
                try CodegenPhase().run(producer)
                try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            }
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
            project = library.path
        } else {
            project = nil
        }

        let stock: String?
        if archivedStdlib {
            // Only the actual Collection declaration and its annotations are
            // produced. The retained MutableCollection destination shape is
            // supplied by the normal serialized bootstrap catalog, not an
            // invented source stub or a full bundled stdlib.
            let library = directory.appendingPathComponent("ScopedCollectionStdlib.kklib")
            let producer = makeCompilationContext(inputs: [], moduleName: "ScopedCollectionStdlib",
                emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true,
                allowDefaultStdlibLibrary: false)
            let sources = try BundledStdlib.collectBundledStdlibSources()
            for path in ["kotlin/collections/Collection.kt", "kotlin/internal/Annotations.kt",
                         "kotlin/UnsafeVariance.kt", "kotlin/IgnorableReturnValue.kt"] {
                let source = try #require(sources.first { $0.path == "__bundled_\(path)" })
                _ = producer.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
            }
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent("metadata.bin")))
            #expect(records.contains { $0.fqName == "kotlin.collections.MutableCollection" && $0.kind == .interface })
            stock = library.path
        } else {
            stock = nil
        }

        func check(_ body: String, verify: (CompilationContext) throws -> Void) throws {
            let consumer = "package client\nimport adapters.MutableCollection\n" + body
            try withTemporaryFiles(contents: imported ? [consumer] : [declaration, consumer]) { paths in
                let context = makeCompilationContext(inputs: paths, searchPaths: project.map { [$0] } ?? [],
                    includeStdlib: false, stdlibLibraryPath: stock, allowDefaultStdlibLibrary: false)
                try runSema(context)
                let sema = try #require(context.sema)
                let foreign = try #require(sema.symbols.lookupNominal(fqName: ["adapters", "MutableCollection"].map(context.interner.intern)))
                let canonical = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "collections", "MutableCollection"].map(context.interner.intern)))
                #expect(foreign != canonical)
                #expect(sema.symbols.symbol(canonical)?.kind == .interface)
                if archivedStdlib {
                    let importedCanonical = sema.symbols.isImportedStdlibSymbol(canonical)
                    #expect(importedCanonical)
                    let candidates = sema.symbols.lookupByShortName(context.interner.intern("MutableCollection"))
                    // Actual user/project registration precedes lazy bootstrap
                    // materialization; a first-by-short-name lookup is wrong.
                    #expect(candidates.first == foreign)
                }
                try verify(context)
            }
        }

        try check("""
            fun <T,R> List<T>.mapTo(destination:MutableCollection<R>, transform:(T)->R):MutableCollection<R> = destination
            fun ordinary(xs:List<Int>, dst:MutableCollection<String>):MutableCollection<String> = xs.mapTo(dst){ "x" }
            """) { context in
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let lexical = try #require(sema.symbols.lookup(fqName: ["client", "mapTo"].map(context.interner.intern)))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == lexical })
            try BuildKIRPhase().run(context)
            let kir = try #require(context.kir)
            let ordinary = try #require(findAllKIRFunctions(in: kir).first { context.interner.resolve($0.name) == "ordinary" })
            #expect(ordinary.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == lexical
            })
        }
        try check("""
            fun bad(xs:List<Int>, dst:MutableCollection<String>):MutableCollection<String> = xs.mapTo(dst){ "x" }
            fun badFilter(xs:List<Int>, dst:MutableCollection<Int>):MutableCollection<Int> = xs.filterTo(dst){ true }
            fun badSafe(xs:List<Int>?, dst:MutableCollection<String>):MutableCollection<String>? = xs?.mapTo(destination=dst){ "x" }
            """) { context in
            let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0473", count: 3))
        }
        try check("""
            fun good(xs:List<Int>, dst:kotlin.collections.MutableCollection<String>):kotlin.collections.MutableCollection<String> = xs.mapTo(dst){ "x" }
            fun goodFilter(xs:List<Int>, dst:kotlin.collections.MutableCollection<Int>):kotlin.collections.MutableCollection<Int> = xs.filterTo(dst){ true }
            fun goodSafe(xs:List<Int>?, dst:kotlin.collections.MutableCollection<String>):kotlin.collections.MutableCollection<String>? = xs?.mapTo(destination=dst){ "x" }
            """) { context in
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            try BuildKIRPhase().run(context)
            let sema = try #require(context.sema)
            let kir = try #require(context.kir)
            let canonical = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "collections", "MutableCollection"].map(context.interner.intern)))
            for name in ["good", "goodFilter", "goodSafe"] {
                let function = try #require(findAllKIRFunctions(in: kir).first { context.interner.resolve($0.name) == name })
                let dst = try #require(function.params.last)
                let actualReturn = sema.types.makeNonNullable(function.returnType)
                #expect(actualReturn == dst.type)
                guard case let .classType(type) = sema.types.kind(of: actualReturn) else {
                    Issue.record("Expected canonical destination type")
                    continue
                }
                #expect(type.classSymbol == canonical)
            }
        }

    }
}
