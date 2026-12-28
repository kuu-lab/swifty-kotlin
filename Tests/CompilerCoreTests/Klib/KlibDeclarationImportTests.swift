@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct KlibLambdaImportTests {
    private var fixture: String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/Lambdas/lambdas.klib").path
    }

    @Test
    func importsNumberedFunctionClassifiersAsFunctionTypes() throws {
        let phase = DataFlowSemaPhase()
        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let loaded = try #require(phase.loadKlibModule(path: fixture, diagnostics: diagnostics))
        let records = phase.materializeKlibRecords(module: loaded, interner: interner, diagnostics: diagnostics).records
        func signature(_ name: String) throws -> String {
            try #require(records.first {
                $0.fqName.map { interner.resolve($0) } == ["kliblambdas", name]
            }?.typeSignature)
        }
        #expect(try signature("make") == "F0<F1<I,I>>")
        #expect(try signature("capture") == "F1<I,F1<I,I>>")
        #expect(try signature("nested") == "F1<I,F1<I,F0<I>>>")
        #expect(try signature("apply") == "F2<F1<I,I>,I,I>")
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func discoversLexicalAndTransitiveCapturesInLatestRichReferences() throws {
        let module = try KlibIrModule(container: KlibContainer(path: fixture))
        var checked: Set<String> = []
        for fileIndex in 0 ..< module.fileCount {
            for case .function(let function) in try module.declarations(fileIndex: fileIndex) {
                let name = try module.string(function.base.nameType.nameIndex, fileIndex: fileIndex)
                guard ["make", "capture", "twoCaptures", "nested", "counter", "sharedState"].contains(name) else { continue }
                let body = try module.body(#require(function.base.bodyIndex), fileIndex: fileIndex)
                guard case .blockBody(let statements) = body.kind,
                      case .expression(let returned) = statements.last?.kind,
                      case .return(_, let value) = returned.kind,
                      case .richFunctionReference(let boundValues, _, _, let lambda, _, _) = value.kind else {
                    Issue.record("expected returned rich lambda in \(name)")
                    continue
                }
                #expect(boundValues.isEmpty)
                var available = Set(function.base.regularParameters.map { $0.base.symbol.signatureIndex })
                for statement in statements {
                    if case .declaration(.variable(let variable)) = statement.kind {
                        available.insert(variable.base.symbol.signatureIndex)
                    }
                }
                let captures = try KlibLambdaCaptureAnalysis.captures(
                    of: lambda, module: module, fileIndex: fileIndex, available: available
                )
                let expected: Int
                switch name {
                case "make": expected = 0
                case "twoCaptures", "sharedState": expected = 2
                default: expected = 1
                }
                #expect(captures.count == expected, "\(name): \(captures)")
                #expect(Set(captures).isSubset(of: available))
                checked.insert(name)
            }
        }
        #expect(checked == ["make", "capture", "twoCaptures", "nested", "counter", "sharedState"])
    }
}

@Suite
struct KlibExternalConstructorTests {

    @Test
    func lowersExternalCallsFromSeparateNativeKlibs() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/ExternalConstructors")
        let paths = ["calls", "declarations"].map { fixtures.appendingPathComponent("\($0).klib").path }
        try withTemporaryFile(contents: "fun main() {}") { source in
            let ctx = makeCompilationContext(inputs: [source], searchPaths: paths, includeStdlib: false)
            try runToKIR(ctx)
            #expect(ctx.errorDiagnostics.isEmpty)
            #expect(ctx.diagnosticsWithCode("KSWIFTK-LIB-0029").isEmpty)
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            #expect(sema.klibModules.map(\.uniqueName) == ["klibexternal-declarations", "klibexternal-calls"])

            func constructors(_ name: String) -> [SymbolID] {
                sema.symbols.lookupAll(fqName: ["klibexternal", "declarations", name, "<init>"].map(ctx.interner.intern))
            }

            func emittedConstructor(_ from: String) throws -> SymbolID {
                let function = try #require(sema.symbols.lookup(
                    fqName: ["klibexternal", "calls", from].map(ctx.interner.intern)
                ))
                let body = try #require(kir.arena.function(for: function)).body
                let targets = body.enumerated().compactMap { index, instruction
                    -> (index: Int, symbol: SymbolID, arguments: [KIRExprID], result: KIRExprID?, canThrow: Bool, thrown: KIRExprID?)? in
                    guard case let .call(symbol?, callee, arguments, result, canThrow, thrown, _, _) = instruction,
                          ctx.interner.resolve(callee) == "<init>" else { return nil }
                    return (index, symbol, arguments, result, canThrow, thrown)
                }
                #expect(targets.count == 1, "Expected one constructor call in \(from)")
                let call = try #require(targets.first)
                let receiver = try #require(call.arguments.first)
                let signature = try #require(sema.symbols.functionSignature(for: call.symbol))
                let result = try #require(call.result)
                #expect(call.arguments.count == signature.parameterTypes.count + 1)
                #expect(kir.arena.exprType(result) == sema.types.unitType)
                #expect(call.canThrow && call.thrown == nil)
                if let receiverType = signature.receiverType {
                    #expect(kir.arena.exprType(receiver) == receiverType)
                }
                #expect(body[..<call.index].contains {
                    guard case let .call(_, _, _, allocated, _, _, _, _) = $0 else { return false }
                    return allocated == receiver
                })
                #expect(body[(call.index + 1)...].contains(.returnValue(receiver)))
                return call.symbol
            }

            let unique = constructors("Unique")
            #expect(unique.count == 3)
            let int = try emittedConstructor("makeInt")
            let string = try emittedConstructor("makeString")
            #expect(unique.contains(int))
            #expect(unique.contains(string))
            #expect(sema.symbols.functionSignature(for: int)?.parameterTypes == [sema.types.intType])
            #expect(sema.symbols.functionSignature(for: string)?.parameterTypes == [sema.types.stringType])

            let ambiguous = constructors("Ambiguous")
            let caller = try #require(sema.symbols.lookup(
                fqName: ["klibexternal", "calls", "makeAmbiguous"].map(ctx.interner.intern)
            ))
            let argument = try #require(sema.symbols.functionSignature(for: caller)?.parameterTypes.first)
            let applicable = ambiguous.filter {
                guard let parameters = sema.symbols.functionSignature(for: $0)?.parameterTypes,
                      parameters.count == 1 else { return false }
                return sema.types.isSubtype(argument, parameters[0])
            }
            #expect(applicable.count == 2)
            let fallback = try #require(ambiguous.first)
            #expect(!applicable.contains(fallback))
            #expect(try emittedConstructor("makeAmbiguous") == fallback)
        }
    }
}

@Suite
struct KlibDefaultInheritanceTests {

    @Test
    func defaultOwnerTransportPreservesEmptyRootsAndMissingOwners() {
        #expect(LeanParser.klibDefaultOwners(nodes: [], roots: []).isEmpty)
        let nodes = [
            LeanParser.KlibDefaultNode(arity: 1, flagCount: 1, hasDefault: true, knownOwner: nil, bases: []),
            LeanParser.KlibDefaultNode(arity: 1, flagCount: 0, hasDefault: false, knownOwner: nil, bases: [0]),
            LeanParser.KlibDefaultNode(arity: nil, flagCount: 0, hasDefault: false, knownOwner: nil, bases: [])
        ]
        #expect(LeanParser.klibDefaultOwners(nodes: nodes, roots: [0, 1, 2]) == [nil, 0, nil])
    }

    @Test
    func importsSharedDefaultOwnerAcrossKlibFiles() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/OverrideDiamond/diamond.klib")
        let interner = StringInterner()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let work = DataFlowSemaPhase().loadImportedLibrarySymbols(
            options: CompilerOptions(
                moduleName: "KlibDiamondConsumer", inputs: [], outputPath: "/tmp/unused-klib-diamond",
                emit: .kirDump, searchPaths: [fixture.path], target: .hostDefault(), includeStdlib: false
            ),
            symbols: symbols, types: TypeSystem(), diagnostics: diagnostics,
            interner: interner, importedInlineFunctions: ImportedInlineFunctionStore()
        )
        let imported = try #require(work.klibModules.first)
        #expect(imported.ir.fileCount == 2)
        #expect(!diagnostics.hasError)

        func score(in type: String) throws -> SymbolID {
            let name = ["klibdiamond", type, "score"].map { interner.intern($0) }
            return try #require(symbols.lookupAll(fqName: name).first)
        }
        let root = try score(in: "Root")
        #expect(symbols.functionSignature(for: root)?.valueParameterHasDefaultValues == [true, true])
        #expect(symbols.overrideDefaultsBaseSymbol(for: root) == nil)
        for type in ["Left", "Right", "Diamond"] {
            let symbol = try score(in: type)
            #expect(symbols.functionSignature(for: symbol)?.valueParameterHasDefaultValues == [true, true])
            #expect(symbols.overrideDefaultsBaseSymbol(for: symbol) == root)
        }
    }

}

@Suite
struct KlibPropertyLinkLeanTests {

    @Test
    func importsAndLowersKlibPropertiesWithoutNativeLink() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/PropertyLink")
        let consumer = fixtures.appendingPathComponent("Consumer.kt").path
        let library = fixtures.appendingPathComponent("properties.klib").path
        try #require(FileManager.default.fileExists(atPath: library))

        let ctx = makeCompilationContext(
            inputs: [consumer],
            moduleName: "KlibPropertyLink",
            emit: .kirDump,
            searchPaths: [library],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try runToLowering(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics.map(\.message))")
        let importDiagnostics = ctx.diagnostics.diagnostics.filter {
            ["KSWIFTK-LIB-0027", "KSWIFTK-LIB-0028", "KSWIFTK-LIB-0029"].contains($0.code)
        }
        #expect(importDiagnostics.isEmpty, "\(importDiagnostics.map(\.message))")
        let kir = try #require(ctx.kir)
        let linkedSema = try #require(ctx.sema)
        for name in ["klibpropertylink.topLevel", "klibpropertylink.Counter.member"] {
            let property = try #require(ctx.symbol(name))
            #expect(linkedSema.symbols.backingFieldSymbol(for: property) != nil)
            #expect(linkedSema.symbols.propertyHasCustomGetter(for: property))
        }
        let offset = try #require(ctx.symbol("klibpropertylink.offset"))
        let preview = try #require(ctx.symbol("klibpropertylink.preview"))
        #expect(linkedSema.symbols.extensionPropertyGetterAccessor(for: offset) != nil)
        #expect(linkedSema.symbols.extensionPropertySetterAccessor(for: offset) != nil)
        #expect(linkedSema.symbols.extensionPropertyGetterAccessor(for: preview) != nil)
        #expect(linkedSema.symbols.extensionPropertySetterAccessor(for: preview) == nil)
        #expect(!kir.arena.declarations.isEmpty)
        let sema = try #require(ctx.sema)
        let klibGlobals = kir.arena.declarations.compactMap { declaration -> SymbolID? in
            guard case let .global(global) = declaration,
                  sema.symbols.isKlibDefinedGlobal(global.symbol)
            else { return nil }
            return global.symbol
        }
        #expect(!klibGlobals.isEmpty)
        #expect(klibGlobals.count == Set(klibGlobals).count)
    }
}
