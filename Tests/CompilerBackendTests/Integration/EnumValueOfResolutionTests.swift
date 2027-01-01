@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct EnumValueOfResolutionTests {
    @Test(arguments: [false, true])
    func classAndCompanionKeepDistinctTargets(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Palette.kklib")
        let providerPath = "/virtual/palette.kt"
        let consumerPath = "/virtual/consumer.kt"
        let provider = """
        package palette
        enum class Color {
            RED, BLUE;
            companion object Factory {
                fun valueOf(code: Int): Color = BLUE
                fun valueOf(text: String): Color = RED
                val entries: Color = RED
            }
        }
        """
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "Palette", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(producer.errorDiagnostics.isEmpty)
            try CodegenPhase().run(producer)
            try #require(producer.errorDiagnostics.isEmpty)
        }
        let ctx = CompilerTestSupport.makeCompilationContext(
            inputs: imported ? [consumerPath] : [providerPath, consumerPath],
            searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        if !imported {
            _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
        }
        let consumer = """
        import palette.Color
        fun generated(): Color = Color.valueOf("BLUE")
        fun named(): Color = Color.valueOf(value = "BLUE")
        fun overloaded(): Color = Color.valueOf(0)
        fun namedCompanion(): Color = Color.valueOf(text = "BLUE")
        fun explicit(): Color = Color.Factory.valueOf("BLUE")
        fun ordinaryEntries(): Color = Color.Factory.entries
        fun generatedEntries(): kotlin.enums.EnumEntries<Color> = Color.entries
        fun probe() {
            val byName: (String) -> Color = Color::valueOf
            val byCode: (Int) -> Color = Color::valueOf
            val byText: (String) -> Color = Color.Factory::valueOf
        }
        """
        _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data(consumer.utf8))
        try CompilerTestSupport.runToLowering(ctx)
        try #require(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let module = try #require(ctx.kir)
        let symbols = sema.symbols
        let owner = try #require(symbols.lookup(fqName: ["palette", "Color"].map(ctx.interner.intern)))
        let companion = try #require(symbols.companionObjectSymbol(for: owner))
        let valueOf = ctx.interner.intern("valueOf")
        let targets = ast.arena.exprs.enumerated().compactMap { index, expression -> SymbolID? in
            let id = ExprID(rawValue: Int32(index))
            switch expression {
            case let .memberCall(_, name, _, _, _) where name == valueOf:
                return sema.bindings.callBinding(for: id)?.chosenCallee
            case .callableRef:
                return sema.bindings.identifierSymbol(for: id)
            default:
                return nil
            }
        }
        try #require(targets.count == 8)
        let generated = targets[0], byCode = targets[2], byText = targets[3]
        #expect(targets == [generated, generated, byCode, byText, byText, generated, byCode, byText])
        #expect(symbols.parentSymbol(for: generated) == owner)
        #expect(symbols.parentSymbol(for: byCode) == companion)
        #expect(symbols.parentSymbol(for: byText) == companion)
        let signature = try #require(symbols.functionSignature(for: generated))
        #expect(signature.receiverType == nil)
        #expect(signature.parameterTypes == [sema.types.stringType])
        #expect(signature.returnType == sema.types.make(.classType(ClassType(classSymbol: owner))))
        #expect(symbols.functionSignature(for: byCode)?.parameterTypes == [sema.types.intType])
        #expect(symbols.functionSignature(for: byText)?.parameterTypes == [sema.types.stringType])
        #expect(symbols.symbol(generated)?.flags.contains(.importedLibrary) == imported)
        for (name, generatedGetterCount) in [("ordinaryEntries", 0), ("generatedEntries", 1)] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let getters = body.filter {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "entries$get"
            }
            #expect(getters.count == generatedGetterCount)
        }
        for (name, target, count) in [
            ("generated", generated, 1), ("named", generated, 1), ("overloaded", byCode, 2),
            ("namedCompanion", byText, 2), ("explicit", byText, 2),
        ] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = body.compactMap { instruction -> Int? in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction, symbol == target
                else { return nil }
                return arguments.count
            }
            #expect(calls == [count])
        }
    }

    @Test(arguments: [false, true])
    func expectActualUsesTheSelectedHelperInEitherInputOrder(actualFirst: Bool) throws {
        let declarations = [
            "package x\nexpect enum class E { A, B }",
            "package x\nactual enum class E { A, B, C }",
        ]
        let sources = (actualFirst ? Array(declarations.reversed()) : declarations) + [
            "import x.E\nfun test() { E.valueOf(\"A\"); E.values(); val lookup: (String) -> E = E::valueOf }",
        ]
        let ctx = try loweringContext(from: sources)
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let path = ["x", "E"].map(ctx.interner.intern)
        let actual = try #require(sema.symbols.lookupAll(fqName: path).first {
            sema.symbols.symbol($0)?.flags.contains(.actualDeclaration) == true
        })
        for name in ["valueOf", "values"] {
            let functions = kir.arena.declarations.compactMap { declaration -> SymbolID? in
                guard case let .function(function) = declaration, function.name == ctx.interner.intern(name),
                      sema.symbols.parentSymbol(for: function.symbol) == actual else { return nil }
                return function.symbol
            }
            let selected = sema.bindings.callBindings.values.compactMap { binding -> SymbolID? in
                sema.symbols.name(of: binding.chosenCallee) == ctx.interner.intern(name) ? binding.chosenCallee : nil
            }
            #expect(functions.count == 1)
            #expect(selected == functions)
        }
    }

    @Test
    func legacyCompanionValueOfUsesTheOriginalReceiverAndLink() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Legacy.kklib")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        try """
        {"formatVersion":2,"moduleName":"Legacy","metadata":"metadata.bin","sourceVarargStorageABI":"array-v1"}
        """.write(to: library.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records: [MetadataRecord] = [
            .init(kind: .enumClass, mangledName: "old", fqName: "legacy.Old", companionObjectFQName: "legacy.Old.Companion"),
            .init(kind: .object, mangledName: "companion", fqName: "legacy.Old.Companion"),
            .init(
                kind: .function, mangledName: "lookup", fqName: "legacy.Old.Companion.valueOf",
                arity: 1, receiverOwnerFQName: "legacy.Old.Companion",
                typeSignature: "F1<RLlegacy.Old.Companion;,Lkotlin_String;,Llegacy.Old;>",
                valueParameterNames: ["name"], externalLinkName: "legacy_lookup"
            ),
        ]
        try MetadataEncoder().serializeCompactIndexed(records).write(to: library.appendingPathComponent("metadata.bin"))
        let path = "/virtual/legacy.kt"
        let ctx = CompilerTestSupport.makeCompilationContext(
            inputs: [path], searchPaths: [library.path], includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        let source = """
        import legacy.Old
        fun lookup(): Old = Old.valueOf(name = "FIRST")
        fun references() { val ref: (String) -> Old = Old::valueOf }
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try CompilerTestSupport.runToKIR(ctx)
        try #require(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let lookup = try findKIRFunctionBody(named: "lookup", in: kir, interner: ctx.interner)
        let calls = lookup.compactMap { instruction -> Int? in
            guard case let .call(symbol?, _, args, _, _, _, _, _) = instruction,
                  sema.symbols.externalLinkName(for: symbol) == "legacy_lookup"
            else { return nil }
            return args.count
        }
        #expect(calls == [2])
    }
}
