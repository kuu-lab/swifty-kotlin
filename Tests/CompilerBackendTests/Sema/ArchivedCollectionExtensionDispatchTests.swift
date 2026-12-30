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
struct CompatibilityBuilderArgumentMappingTests {
    @Test(arguments: [false, true])
    func mappedReceiverLambdaKeepsArgumentsAndDiagnostics(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("BuilderMapping.kklib")
        let providerPath = "/virtual/mapping-provider.kt"
        let consumerPath = "/virtual/mapping-consumer.kt"
        let declarations = """
            package provider
            fun <T> gather(block:MutableList<T>.()->Unit):T = null as T
            fun gather(block:()->Unit):String = "ordinary"
            fun <T> named(seed:Int=0, builder:MutableList<T>.()->Unit):T = null as T
            fun named(seed:Int=0, ordinary:()->Unit):String = "ordinary"
            fun <T> varargBuilder(vararg seed:Int, block:MutableList<T>.()->Unit):T = null as T
            fun varargBuilder(vararg seed:Int, block:()->Unit):String = "ordinary"
            fun <T> two(first:MutableList<T>.()->Unit, second:MutableList<T>.()->Unit):T = null as T
            fun two(first:()->Unit, second:()->Unit):String = "ordinary"
            """
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "BuilderMapping", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(declarations.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
        }
        func context(_ source: String) -> CompilationContext {
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [consumerPath] : [providerPath, consumerPath],
                searchPaths: imported ? [library.path] : [], includeStdlib: false,
                allowDefaultStdlibLibrary: false)
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(declarations.utf8))
            }
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data(source.utf8))
            return ctx
        }
        let good = context("""
            package client
            import provider.*
            fun direct():String = gather<String> { add("x") }
            fun namedExplicit():String = named<String>(builder={ add("x") })
            fun namedDefault():String = named<String> { add("x") }
            fun varargExplicit():String = varargBuilder<String>(1,2) { add("x") }
            fun typed():String { val callback:()->Unit = {}; return gather(callback) }
            fun explicitMulti():String = two<String>({ add("x") }, { add("y") })
            """)
        try CompilerTestSupport.runSema(good)
        try #require(!good.diagnostics.hasError, "\(good.diagnostics.diagnostics)")
        let sema = try #require(good.sema)
        var callsByName: [String: [CallBinding]] = [:]
        for (expr, binding) in sema.bindings.callBindings {
            guard let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.fqName.first == good.interner.intern("provider"),
                  ["gather", "named", "varargBuilder", "two"].contains(good.interner.resolve(symbol.name))
            else { continue }
            #expect(sema.bindings.exprType(for: expr) == sema.types.stringType)
            callsByName[good.interner.resolve(symbol.name), default: []].append(binding)
        }
        let gathers = try #require(callsByName["gather"])
        #expect(gathers.count == 2)
        #expect(gathers.allSatisfy { $0.parameterMapping == [0: 0] })
        #expect(gathers.filter { $0.substitutedTypeArguments == [sema.types.stringType] }.count == 1)
        #expect(gathers.filter { $0.substitutedTypeArguments.isEmpty }.count == 1)
        for (name, mapping, count) in [
            ("named", [0: 1], 2),
            ("varargBuilder", [0: 0, 1: 0, 2: 1], 1),
            ("two", [0: 0, 1: 1], 1),
        ] {
            let calls = try #require(callsByName[name])
            #expect(calls.count == count)
            #expect(calls.allSatisfy { $0.parameterMapping == mapping && $0.substitutedTypeArguments == [sema.types.stringType] })
        }
        let bad = context("""
            package client
            import provider.*
            fun badTypeArgs() = gather<String,Int> { add("x") }
            fun badLabel() = named<String>(missing={ add("x") })
            fun badArity() = gather<String>({}, {})
            """)
        try CompilerTestSupport.runSema(bad)
        #expect(bad.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code).sorted()
            == ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0023", "KSWIFTK-SEMA-0023"])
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
