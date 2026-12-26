import Foundation
import CompilerCore
import RuntimeABI

extension NativeEmitter {
    struct FunctionDeclarationCatalog {
        struct Entry {
            let function: KIRFunction
            let linkName: String
            let ordinal: Int
        }

        let entriesBySymbol: [SymbolID: Entry]
        private let symbolsByLinkName: [Data: SymbolID]
        let signatures: [SymbolID: (parameters: [TypeID], returnType: TypeID)]
        let functionsByLookupKey: [FunctionLookupKey: [KIRFunction]]
        let supportsDemandDeclarations: Bool

        init(rows: [(KIRFunction, String)], interner: StringInterner) {
            var entriesBySymbol: [SymbolID: Entry] = [:]
            var symbolsByLinkName: [Data: SymbolID] = [:]
            var signatures: [SymbolID: (parameters: [TypeID], returnType: TypeID)] = [:]
            var functionsByLookupKey: [FunctionLookupKey: [KIRFunction]] = [:]
            var supportsDemandDeclarations = true
            for (ordinal, row) in rows.enumerated() {
                let (function, linkName) = row
                let entry = Entry(function: function, linkName: linkName, ordinal: ordinal)
                let linkKey = Self.linkKey(linkName)
                if !linkName.hasPrefix(RuntimeABISpec.compilerGeneratedLinkNamePrefix) || linkName.utf8.contains(0)
                    || entriesBySymbol[function.symbol] != nil || symbolsByLinkName[linkKey] != nil
                {
                    supportsDemandDeclarations = false
                }
                entriesBySymbol[function.symbol] = entry
                symbolsByLinkName[linkKey] = function.symbol
                signatures[function.symbol] = (function.params.map(\.type), function.returnType)
                let sourceKey = FunctionLookupKey(name: interner.resolve(function.name), parameterCount: function.params.count)
                let symbolKey = FunctionLookupKey(name: linkName, parameterCount: function.params.count)
                functionsByLookupKey[sourceKey, default: []].append(function)
                functionsByLookupKey[symbolKey, default: []].append(function)
            }
            self.entriesBySymbol = entriesBySymbol
            self.symbolsByLinkName = symbolsByLinkName
            self.signatures = signatures
            self.functionsByLookupKey = functionsByLookupKey
            self.supportsDemandDeclarations = supportsDemandDeclarations
        }

        // LLVM compares C-name bytes, not Swift String's canonical Unicode equivalence.
        private static func linkKey(_ name: String) -> Data {
            name.utf8.withContiguousStorageIfAvailable { bytes -> Data in
                let count = bytes.firstIndex(of: 0) ?? bytes.count
                guard count > 0, let start = bytes.baseAddress else { return Data() }
                return Data(bytes: start, count: count)
            } ?? Data(name.utf8.prefix { $0 != 0 })
        }

        func symbol(named linkName: String) -> SymbolID? {
            guard linkName.hasPrefix(RuntimeABISpec.compilerGeneratedLinkNamePrefix) else { return nil }
            return symbolsByLinkName[Self.linkKey(linkName)]
        }
    }

    final class DemandFunctionDeclarations {
        let catalog: FunctionDeclarationCatalog
        private let ownedSymbols: Set<SymbolID>
        private let declare: (FunctionDeclarationCatalog.Entry, Bool) throws -> LLVMFunction
        private var materialized: [SymbolID: LLVMFunction] = [:]
        private var firstError: (any Error)?

        init(
            catalog: FunctionDeclarationCatalog,
            ownedSymbols: Set<SymbolID>,
            declare: @escaping (FunctionDeclarationCatalog.Entry, Bool) throws -> LLVMFunction
        ) {
            precondition(catalog.supportsDemandDeclarations)
            self.catalog = catalog
            self.ownedSymbols = ownedSymbols
            self.declare = declare
        }

        var materializedCount: Int { materialized.count }

        func declareOwnedFunctions() throws {
            let entries = ownedSymbols.compactMap { catalog.entriesBySymbol[$0] }.sorted { $0.ordinal < $1.ordinal }
            guard entries.count == ownedSymbols.count else {
                throw LLVMBackendError.nativeEmissionFailed("partition contains an uncataloged function")
            }
            for entry in entries {
                _ = function(for: entry.function.symbol)
                try rethrowFirstError()
            }
        }

        func function(for symbol: SymbolID) -> LLVMFunction? {
            if let declared = materialized[symbol] { return declared }
            guard firstError == nil, let entry = catalog.entriesBySymbol[symbol] else { return nil }
            do {
                let declared = try declare(entry, ownedSymbols.contains(symbol))
                materialized[symbol] = declared
                return declared
            } catch {
                // Body emission has nonthrowing helpers; the partition must rethrow before emission to an object.
                firstError = error
                return nil
            }
        }

        func rethrowFirstError() throws {
            if let firstError { throw firstError }
        }
    }

    enum InternalFunctionAccess {
        case eager([SymbolID: LLVMFunction])
        case demand(DemandFunctionDeclarations)

        func contains(_ symbol: SymbolID) -> Bool {
            switch self {
            case let .eager(functions): functions[symbol] != nil
            case let .demand(declarations): declarations.catalog.entriesBySymbol[symbol] != nil
            }
        }

        subscript(symbol: SymbolID) -> LLVMFunction? {
            switch self {
            case let .eager(functions): functions[symbol]
            case let .demand(declarations): declarations.function(for: symbol)
            }
        }

        func hasNamedFunction(
            _ name: String,
            bindings: LLVMCAPIBindings,
            module: LLVMCAPIBindings.LLVMModuleRef?
        ) -> Bool {
            if case let .demand(declarations) = self, declarations.catalog.symbol(named: name) != nil {
                return true
            }
            return bindings.getNamedFunction(module: module, name: name) != nil
        }

        func externalFunctionValue(
            named name: String,
            functionType: LLVMCAPIBindings.LLVMTypeRef,
            bindings: LLVMCAPIBindings,
            module: LLVMCAPIBindings.LLVMModuleRef?
        ) -> LLVMCAPIBindings.LLVMValueRef? {
            if case let .demand(declarations) = self, let symbol = declarations.catalog.symbol(named: name) {
                return declarations.function(for: symbol)?.value
            }
            return bindings.getNamedFunction(module: module, name: name)
                ?? bindings.addFunction(module: module, name: name, functionType: functionType)
        }

        func rethrowFirstError() throws {
            if case let .demand(declarations) = self {
                try declarations.rethrowFirstError()
            }
        }
    }
}
