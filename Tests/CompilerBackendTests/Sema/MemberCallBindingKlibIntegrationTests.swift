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
struct ImplicitNumericExtensionImportTierTests {
    @Test(arguments: [false, true])
    func explicitlyImportedClosedInputsOutrankSameReceiverPackageExtensions(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("NumericExtensions.kklib")
        let providers = [
            ("/virtual/numeric-provider.kt", """
            package provider
            class Box
            class Near
            fun Box.pick(value:Int):Int = value
            fun Box.named(value:Int, adjustment:Int=1):Int = value+adjustment
            fun Box.width(value:Int):Int = value
            fun Box.fallback(value:Int):Int = value
            fun Box.nullable(value:Int?):Int = value ?: 0
            fun Near.pick(value:Int):Int = value+9
            """),
            ("/virtual/numeric-alternate.kt", """
            package alternate
            import provider.Box
            fun Box.pick(value:Int):String = "alternate"
            fun Box.named(value:Int, adjustment:Int=1):String = "named"
            fun Box.width(value:Long):String = "long"
            fun Box.fallback(value:String):String = value
            fun Box.nullable(value:Int):String = "non-null"
            """),
        ]
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: providers.map(\.0), moduleName: "NumericExtensions",
                emit: .library, outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false)
            for (path, source) in providers {
                _ = producer.sourceManager.addFile(path: path, contents: Data(source.utf8))
            }
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let consumer = [
            ("/virtual/numeric-consumer.kt", """
            package provider
            import alternate.pick
            import alternate.named
            import alternate.width
            import alternate.fallback
            import alternate.nullable
            fun direct(b:Box):String = b.pick(1)
            fun safe(b:Box?):String? = b?.pick(1)
            fun implicit(b:Box):String = withBox(b) { pick(1) }
            fun <T,R> withBox(receiver:T,body:T.()->R):R=receiver.body()
            fun input(b:Box,n:Int):String = withBox(b) { pick(n) }
            fun namedCall(b:Box):String = withBox(b) { named(value=2) }
            fun widthCall(b:Box):String = withBox(b) { width(2147483648) }
            fun narrowWidth(b:Box):String = withBox(b) { width(1) }
            fun fallbackCall(b:Box):Int = withBox(b) { fallback(1) }
            fun nullableCall(b:Box,n:Int?):Int = withBox(b) { nullable(n) }
            fun near(b:Box):Int = withBox(b) { withBox(Near()) { pick(1) } }
            fun local(b:Box):Int = withBox(b) {
                fun Box.pick(value:Int):Int = value+20
                pick(1)
            }
            """),
            ("/virtual/numeric-wildcard.kt", """
            package provider
            import alternate.*
            fun wildcard(b:Box):Int = withBox(b) { pick(1) }
            """),
        ]
        func context(_ sources: [(String, String)]) -> CompilationContext {
            let all = imported ? sources : providers + sources
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: all.map(\.0),
                searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
            for (path, source) in all {
                _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            }
            return ctx
        }
        let ctx = context(consumer)
        try CompilerTestSupport.runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var selected: [String: Int] = [:]
        var packagePickReceivers: Set<String> = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ["pick", "named", "width", "fallback", "nullable"].contains(ctx.interner.resolve(name))
            else { continue }
            let expr = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: expr))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let key = symbol.flags.contains(.localFunction) ? "local" : symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            selected[key, default: 0] += 1
            if key == "provider.pick" {
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let receiver = try #require(signature.receiverType)
                guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected ordinary nominal extension receiver")
                    continue
                }
                let nominal = try #require(sema.symbols.symbol(owner.classSymbol))
                packagePickReceivers.insert(nominal.fqName.map(ctx.interner.resolve).joined(separator: "."))
            }
        }
        #expect(selected == ["alternate.pick": 2, "alternate.named": 1, "alternate.width": 2,
                             "provider.fallback": 1, "provider.nullable": 1,
                             "provider.pick": 2, "local": 1])
        #expect(packagePickReceivers == ["provider.Box", "provider.Near"])

        let wrong = context([("/virtual/numeric-wrong.kt", """
            package provider
            import alternate.pick
            fun Box.wrong(): Int = pick(1)
            """)])
        try CompilerTestSupport.runSema(wrong)
        #expect(wrong.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code) == ["KSWIFTK-SEMA-0469"])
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

    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)])
    func concreteReceiverOverloadKeepsOrdinarySelection(imported: Bool, reversed: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ConcreteBuilderCompetition.kklib")
        let overloads = """
            fun <T> same(block:MutableList<T>.()->Unit):T = null as T
            fun same(marker:Int=0, block:MutableList<String>.()->Unit):String = "ordinary"
            fun <T> foreign(block:MutableList<T>.()->Unit):T = null as T
            fun foreign(marker:Int=0, block:Holder.()->Unit):String = "ordinary"
            fun <T> nullable(block:MutableList<T>.()->Unit):T = null as T
            fun nullable(marker:Int=0, block:Holder?.()->Unit):String = "ordinary"
            fun <T> genericOnly(block:MutableList<T>.()->Unit):T = null as T
            """.split(separator: "\n").map(String.init)
        let declarations = "package provider\nclass Holder { fun add(value:Int) {} }\n"
            + (reversed ? Array(overloads.reversed()) : overloads).joined(separator: "\n")
        let providerPath = "/virtual/concrete-builder-provider.kt"
        let consumerPath = "/virtual/concrete-builder-consumer.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "ConcreteBuilderCompetition", emit: .library, outputPath: library.path,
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
            fun sameInferred() = same { add("x") }
            fun sameExpected():String = same { add("x") }
            fun sameExplicit():Int = same<Int> { add(1) }
            fun sameMarker():String = same(1) { add("x") }
            fun foreignInferred() = foreign { add(1) }
            fun foreignExpected():String = foreign { add(1) }
            fun foreignExplicit():Int = foreign<Int> { add(1) }
            fun foreignMarker():String = foreign(1) { add(1) }
            fun nullableInferred() = nullable { this?.add(1) }
            fun nullableExpected():String = nullable { this?.add(1) }
            fun nullableExplicit():Int = nullable<Int> { add(1) }
            fun nullableMarker():String = nullable(1) { this?.add(1) }
            fun verifySame():String = sameInferred()
            fun verifyForeign():String = foreignInferred()
            fun verifyNullable():String = nullableInferred()
            fun genericControl():String = genericOnly { add("x") }
            """)
        try CompilerTestSupport.runSema(good)
        try #require(!good.diagnostics.hasError, "\(good.diagnostics.diagnostics)")
        let sema = try #require(good.sema)
        for name in ["same", "foreign", "nullable"] {
            let calls = sema.bindings.callBindings.filter { _, binding in
                sema.symbols.symbol(binding.chosenCallee)?.fqName == ["provider", name].map(good.interner.intern)
            }
            #expect(calls.count == 4)
            let generic = calls.filter { _, binding in
                sema.symbols.functionSignature(for: binding.chosenCallee)?.typeParameterSymbols.isEmpty == false
            }
            #expect(generic.count == 1)
            #expect(generic.values.allSatisfy { $0.substitutedTypeArguments == [sema.types.intType] })
            for (expr, binding) in calls where !generic.keys.contains(expr) {
                #expect(sema.bindings.exprType(for: expr) == sema.types.stringType)
                #expect(binding.substitutedTypeArguments.isEmpty)
            }
        }
        let genericOnly = sema.bindings.callBindings.filter { _, binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName == ["provider", "genericOnly"].map(good.interner.intern)
        }
        #expect(genericOnly.count == 1)
        #expect(genericOnly.values.allSatisfy { $0.substitutedTypeArguments == [sema.types.stringType] })
        let bad = context("""
            package client
            import provider.same
            fun badMutation() = same { add(1) }
            fun badExpected():Int = same { add("x") }
            """)
        try CompilerTestSupport.runSema(bad)
        #expect(bad.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code).sorted()
            == ["KSWIFTK-SEMA-0469", "KSWIFTK-SEMA-0473"])
    }
}
#endif
