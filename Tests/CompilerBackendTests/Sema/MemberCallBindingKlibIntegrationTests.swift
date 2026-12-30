#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct MemberCallBindingKlibIntegrationTests {
    @Test
    func prefersImportedMemberWhenSourceAndKlibDeclarationsCoexist() throws {
        let librarySource = """
            package memberbinding

            interface Catalog<T> {
                fun append(value: T): Int
            }
            """
        let libraryBase = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        let libraryPath = libraryBase + ".kklib"
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }
        try withTemporaryFile(contents: librarySource) { librarySourcePath in
            let library = CompilerTestSupport.makeCompilationContext(
                inputs: [librarySourcePath],
                moduleName: "MemberBindingLibrary",
                emit: .library,
                outputPath: libraryBase,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            try CompilerTestSupport.runToKIR(library)
            try LoweringPhase().run(library)
            try CodegenPhase().run(library)

            try withTemporaryFile(contents: """
                package memberbinding

                interface Catalog<T> {
                    fun append(value: Marker): Int
                }

                class Marker
                fun use(catalog: Catalog<Int>, value: Int) {}
                """) { sourcePath in
                let context = CompilerTestSupport.makeCompilationContext(
                    inputs: [sourcePath],
                    moduleName: "MemberBindingConsumer",
                    searchPaths: [libraryPath],
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                )
                try CompilerTestSupport.runSema(context)
                #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
                let sema = try #require(context.sema)
                let ownerName = ["memberbinding", "Catalog"].map(context.interner.intern)
                let ownerIDs = sema.symbols.lookupAll(fqName: ownerName).filter { ownerID in
                    sema.symbols.symbol(ownerID)?.kind == .interface
                }
                let maybeSourceOwner = ownerIDs.first(where: { (ownerID: SymbolID) -> Bool in
                    sema.symbols.symbol(ownerID)?.declSite != nil
                })
                let sourceOwner = try #require(maybeSourceOwner)
                #expect(ownerIDs.contains { sema.symbols.symbol($0)?.declSite == nil })

                let memberIDs = sema.symbols.lookupAll(
                    fqName: ownerName + [context.interner.intern("append")]
                ).filter { candidate in
                    sema.symbols.functionSignature(for: candidate)?.parameterTypes.count == 1
                }
                let importedCandidates = memberIDs.filter { (candidate: SymbolID) -> Bool in
                    sema.symbols.symbol(candidate)?.declSite == nil
                }
                let sourceCandidates = memberIDs.filter { (candidate: SymbolID) -> Bool in
                    sema.symbols.symbol(candidate)?.declSite != nil
                }
                #expect(!importedCandidates.isEmpty)
                #expect(!sourceCandidates.isEmpty)
                let expected = try #require(importedCandidates.min { $0.rawValue < $1.rawValue })
                let expectedSource = try #require(sourceCandidates.min { $0.rawValue < $1.rawValue })
                let markerID = try #require(sema.symbols.lookupAll(fqName: [
                    context.interner.intern("memberbinding"), context.interner.intern("Marker")
                ]).first)
                let markerType = sema.types.make(.classType(ClassType(classSymbol: markerID)))
                let ownerTypeArguments: [TypeArg] = [.invariant(sema.types.intType)]
                let receiverType = sema.types.make(.classType(ClassType(
                    classSymbol: sourceOwner,
                    args: ownerTypeArguments
                )))
                let importedSelection = LeanMemberCallBindingPlanner.select(
                    rootOwner: sourceOwner,
                    nullableReceiver: false,
                    nonNullReceiverType: receiverType,
                    argumentTypes: [sema.types.intType],
                    calleeName: context.interner.intern("append"),
                    sema: sema,
                    interner: context.interner,
                    ownerTypeArguments: ownerTypeArguments
                )
                let sourceSelection = LeanMemberCallBindingPlanner.select(
                    rootOwner: sourceOwner,
                    nullableReceiver: false,
                    nonNullReceiverType: receiverType,
                    argumentTypes: [markerType],
                    calleeName: context.interner.intern("append"),
                    sema: sema,
                    interner: context.interner,
                    ownerTypeArguments: ownerTypeArguments
                )

                #expect(importedSelection == expected)
                #expect(sourceSelection == expectedSource)
            }
        }
    }
}

@Suite
struct OrdinaryContextualLambdaReceiverAuthorityTests {
    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)])
    func expectedResultDoesNotReplaceOrdinaryReceiverlessLambda(imported: Bool, reversed: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("OrdinaryLambda.kklib")
        let overloads = [
            "fun gather(block:()->Unit):String = \"ordinary\"",
            "fun <T> gather(block:Bag<T>.()->Unit):T = null as T",
        ]
        let declarations = """
            package provider
            class Bag<T> { fun add(t:T) {} }
            fun <T> genericOnly(block:Bag<T>.()->Unit):T = null as T
            fun <T> plainGeneric(block:()->T):T = block()
            """ + "\n" + (reversed ? Array(overloads.reversed()) : overloads).joined(separator: "\n")
        let providerPath = "/virtual/lambda-provider.kt"
        let consumerPath = "/virtual/lambda-consumer.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "OrdinaryLambda", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(declarations.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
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
            fun ordinary() = gather {}
            fun verify():String = ordinary()
            fun expected():String = gather {}
            fun explicit() = gather<Int> { add(1) }
            fun verifyExplicit():Int = explicit()
            fun typed():String { val f:()->Unit = {}; return gather(f) }
            fun receiverOnly():String = genericOnly { add("x") }
            fun plain():String = plainGeneric { "x" }
            """)
        try CompilerTestSupport.runSema(good)
        try #require(!good.diagnostics.hasError, "\(good.diagnostics.diagnostics)")
        let sema = try #require(good.sema)
        let actual = sema.bindings.callBindings.filter { _, binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName == ["provider", "gather"].map(good.interner.intern)
        }
        #expect(actual.count == 4)
        let generic = actual.filter { _, binding in
            sema.symbols.functionSignature(for: binding.chosenCallee)?.typeParameterSymbols.isEmpty == false
        }
        #expect(generic.count == 1)
        #expect(generic.values.allSatisfy { $0.substitutedTypeArguments == [sema.types.intType] })
        for (expr, binding) in actual where !generic.keys.contains(expr) {
            #expect(sema.bindings.exprType(for: expr) == sema.types.stringType)
            #expect(binding.substitutedTypeArguments.isEmpty)
        }
        let bad = context("""
            package client
            import provider.gather
            fun badExpected():Int = gather {}
            fun badMutation() = gather { add(1) }
            """)
        try CompilerTestSupport.runSema(bad)
        #expect(bad.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code).sorted()
            == ["KSWIFTK-SEMA-0023", "KSWIFTK-SEMA-0469"])
    }
}

@Suite
struct OrdinaryBuilderOverloadAuthorityTests {
    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)])
    func receiverlessOverloadKeepsOrdinarySelection(imported: Bool, reversed: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("BuilderCompetition.kklib")
        let overloads = """
            fun <T> gather(block:MutableList<T>.()->Unit):T = null as T
            fun gather(block:()->Unit):String = "ordinary"
            fun <T> scalar(block:MutableList<T>.()->Unit):T = null as T
            fun scalar(block:Int):String = "scalar"
            fun <T> arity(block:MutableList<T>.()->Unit):T = null as T
            fun arity(marker:Int, block:()->Unit):String = "arity"
            fun <T> named(builder:MutableList<T>.()->Unit):T = null as T
            fun named(ordinary:()->Unit):String = "named"
            fun <T> compete(block:MutableList<T>.()->Unit):T = null as T
            fun compete(block:()->Unit, marker:Int=0):String = "one"
            fun compete(block:()->Unit, marker:Boolean=false):String = "two"
            """.split(separator: "\n").map(String.init)
        let declarations = "package provider\n" + (reversed ? Array(overloads.reversed()) : overloads).joined(separator: "\n")
        let providerPath = "/virtual/builder-provider.kt"
        let consumerPath = "/virtual/builder-consumer.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "BuilderCompetition", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(declarations.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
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
            fun ordinary() = gather {}
            fun check():String = ordinary()
            fun explicitBuilder() = gather<Int> { add(1) }
            fun verifyBuilder():Int = explicitBuilder()
            fun typedCallback():String {
                val f:()->Unit = {}
                return gather(f)
            }
            fun explicitOrdinary():String = gather {}
            fun inferredScalar() = scalar { add("x") }
            fun inferredArity() = arity { add("x") }
            fun inferredNamed() = named(builder={ add("x") })
            fun checkScalar():String = inferredScalar()
            fun checkArity():String = inferredArity()
            fun checkNamed():String = inferredNamed()
            fun realScalar():String = scalar(1)
            fun realArity():String = arity(1){}
            fun realNamed():String = named(ordinary={})
            fun explicitCompetition():Int = compete<Int> { add(1) }
            """)
        try CompilerTestSupport.runSema(good)
        try #require(!good.diagnostics.hasError, "\(good.diagnostics.diagnostics)")
        let sema = try #require(good.sema)
        let actual = sema.bindings.callBindings.filter { _, binding in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { return false }
            return symbol.fqName.first == good.interner.intern("provider")
                && ["gather", "scalar", "arity", "named"].contains(good.interner.resolve(symbol.name))
        }
        #expect(actual.count == 10)
        let generic = actual.filter { _, binding in
            sema.symbols.functionSignature(for: binding.chosenCallee)?.typeParameterSymbols.isEmpty == false
        }
        #expect(generic.count == 4)
        #expect(generic.values.filter { $0.substitutedTypeArguments == [sema.types.intType] }.count == 1)
        #expect(generic.values.filter { $0.substitutedTypeArguments == [sema.types.stringType] }.count == 3)
        for (expr, binding) in actual where !generic.keys.contains(expr) {
            #expect(sema.bindings.exprType(for: expr) == sema.types.stringType)
            #expect(binding.substitutedTypeArguments.isEmpty)
        }
        let competing = sema.bindings.callBindings.filter { _, binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName == ["provider", "compete"].map(good.interner.intern)
        }
        #expect(competing.count == 1)
        #expect(competing.values.allSatisfy { $0.substitutedTypeArguments == [sema.types.intType] })
        let bad = context("""
            package client
            import provider.*
            fun badMutation() = gather { add(1) }
            fun badExpected():Int = gather {}
            fun ambiguous() = compete({})
            """)
        try CompilerTestSupport.runSema(bad)
        #expect(bad.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code).sorted()
            == ["KSWIFTK-SEMA-0003", "KSWIFTK-SEMA-0023", "KSWIFTK-SEMA-0469"])
    }
}
#endif
