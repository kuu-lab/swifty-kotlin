@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct EnumLazyInitTriggerTests {
    @Test(arguments: [false, true])
    func entryReadsAndCompanionCallsPreserveOrder(hasEnumStorage: Bool) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let context = KIRLoweringContext()
        let arena = KIRArena()

        func define(_ kind: SymbolKind, _ path: String...) -> SymbolID {
            let fqName = path.map(interner.intern)
            return symbols.define(
                kind: kind, name: fqName.last!, fqName: fqName, declSite: nil, visibility: .public
            )
        }
        func call(_ symbol: SymbolID) -> KIRInstruction {
            .call(symbol: symbol, callee: symbols.symbol(symbol)!.name, arguments: [], result: nil, canThrow: true)
        }
        let owner = define(.enumClass, "E")
        let entry = define(.field, "E", "A")
        let companion = define(.object, "E", "Companion")
        let block = define(.object, "E", "$CompanionBlocks")
        let nested = define(.object, "E", "Nested")
        for child in [entry, companion, block, nested] {
            symbols.setParentSymbol(owner, for: child)
        }
        symbols.setCompanionObjectSymbol(companion, for: owner)

        let enumInit = define(.function, "enumInit")
        let companionInit = define(.function, "companionInit")
        let importedCompanionInit = define(.function, "importedCompanionInit")
        let blockInit = define(.function, "importedBlockInit")
        let nestedInit = define(.function, "nestedInit")
        if hasEnumStorage {
            context.registerEnumLazyInit(for: owner, symbol: enumInit, name: symbols.symbol(enumInit)!.name)
            context.registerObjectLazyInit(
                for: companion, ensureInitSymbol: companionInit, ensureInitName: symbols.symbol(companionInit)!.name
            )
            symbols.setObjectLazyInitializerSymbol(importedCompanionInit, for: companion)
        }
        symbols.setObjectLazyInitializerSymbol(blockInit, for: block)
        symbols.setObjectLazyInitializerSymbol(nestedInit, for: nested)

        let read = arena.appendTemporary(type: types.intType)
        let entryReference = KIRInstruction.constValue(result: read, value: .symbolRef(entry))
        let entryLoad = KIRInstruction.loadGlobal(result: read, symbol: entry)
        let original = [call(nestedInit), entryReference, call(companionInit), entryLoad, call(blockInit)]
        let locations = original.indices.map { index in
            let start = SourceLocation(file: FileID(rawValue: 0), offset: index)
            return SourceRange(start: start, end: start)
        }

        func addFunction(_ symbol: SymbolID) -> KIRDeclID {
            arena.appendDecl(.function(KIRFunction(
                symbol: symbol, name: symbols.symbol(symbol)!.name, params: [], returnType: types.unitType,
                body: original, isSuspend: false, isInline: false, instructionLocations: locations.map(Optional.some)
            )))
        }

        let entryAccess = addFunction(define(.function, "entryAccess"))
        let companionInitializer = addFunction(hasEnumStorage ? companionInit : blockInit)
        let enumInitializer = addFunction(enumInit)
        KIRLoweringDriver(ctx: context).insertEnumLazyInitTriggers(arena: arena, sema: sema, interner: interner)

        func check(_ decl: KIRDeclID, prefixes: [[SymbolID]]) throws {
            guard case let .function(function) = arena.decl(decl) else {
                Issue.record("Missing rewritten KIR function")
                return
            }
            let expected = original.indices.flatMap { index in
                prefixes[index].map { Optional($0) } + [nil]
            }
            try #require(function.body.count == expected.count)
            var originalIndex = 0
            for (index, prefix) in expected.enumerated() {
                #expect(function.instructionLocations[index] == locations[originalIndex])
                let instruction = function.body[index]
                if let prefix {
                    guard case let .call(symbol, callee, arguments, result, canThrow, thrown, _, _) = instruction else {
                        Issue.record("Missing initializer call")
                        return
                    }
                    #expect(symbol == prefix)
                    #expect(callee == symbols.symbol(prefix)?.name)
                    #expect(arguments.isEmpty && result != nil && canThrow && thrown == nil)
                } else {
                    #expect(instruction == original[originalIndex])
                    originalIndex += 1
                }
            }
        }

        if hasEnumStorage {
            try check(
                entryAccess, prefixes: [[], [enumInit, companionInit], [enumInit], [enumInit, companionInit], [enumInit]]
            )
            try check(companionInitializer, prefixes: [[], [enumInit], [enumInit], [enumInit], [enumInit]])
            try check(enumInitializer, prefixes: [[], [], [], [], []])
        } else {
            try check(entryAccess, prefixes: [[], [blockInit], [], [blockInit], []])
            try check(companionInitializer, prefixes: [[], [], [], [], []])
        }
    }
}
