#if canImport(Testing)
@testable import CompilerCore
import RuntimeABI
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    enum RuntimeCall: String, CaseIterable {
        case arrayGet = "kk_array_get"
        case arrayGetInbounds = "kk_array_get_inbounds"
        case arrayNew = "kk_array_new"
        case arraySet = "kk_array_set"
        case boxInt = "kk_box_int"
        case boxIntStatic = "__kk_box_int_static"
        case boxLong = "kk_box_long"
        case boxLongNonnullStatic = "__kk_box_long_nonnull_static"
        case functionInvoke = "kk_function_invoke"
        case objectNew = "kk_object_new"
        case inv = "kk_op_inv"
        case isType = "kk_op_is"
        case notEqual = "kk_op_ne"
        case rangeHasNext = "__kk_range_hasNext"
        case rangeIterator = "__kk_range_iterator"
        case rangeNext = "__kk_range_next"
        case legacyStringLength = "kk_string_struct_get_length"
    }

    struct RuntimeNames {
        private let names: [RuntimeCall: String]

        init() throws {
            names = Dictionary(uniqueKeysWithValues: try RuntimeCall.allCases.map { call in
                let name: String?
                switch call {
                case .legacyStringLength:
                    name = RuntimeABISpec.compilerInternalBuiltinCalleeNames.first { $0 == call.rawValue }
                default:
                    name = RuntimeABIExterns.externDecl(named: call.rawValue)?.name
                }
                return (call, try #require(name, "Missing ABI or internal callee declaration for \(call)"))
            })
        }

        subscript(_ call: RuntimeCall) -> String {
            names[call]!
        }

        var boxingNames: Set<String> {
            Set((RuntimeABISpec.boxingFunctions + RuntimeABISpec.staticPrimitiveBoxingFunctions)
                .filter { $0.name.hasPrefix("kk_box_") || $0.name.hasPrefix("__kk_box_") }.map(\.name))
        }

        var doubleBoxingNames: Set<String> {
            Set((RuntimeABISpec.boxingFunctions + RuntimeABISpec.staticPrimitiveBoxingFunctions)
                .filter { $0.name.hasPrefix("kk_box_double") || $0.name.hasPrefix("__kk_box_double") }.map(\.name))
        }

        var operatorNames: Set<String> {
            Set(RuntimeABISpec.allFunctions.map(\.name))
                .union(RuntimeABISpec.compilerInternalNonThrowingCalleeNames)
                .filter { $0.hasPrefix("kk_op_") }
        }

        func functionInvoke(arity: Int) throws -> String {
            let key = arity == 1 ? self[.functionInvoke] : "kk_function_invoke_\(arity)"
            return try #require(RuntimeABIExterns.externDecl(named: key)).name
        }
    }

    func sourceSymbol(
        named name: String,
        kind: SymbolKind = .function,
        in ctx: CompilationContext
    ) throws -> SymbolID {
        let sema = try #require(ctx.sema)
        let internedName = ctx.interner.intern(name)
        let candidates = sema.symbols.allSymbols().filter { symbol in
            symbol.kind == kind && symbol.name == internedName
                && symbol.declSite != nil
                && ctx.options.inputs.contains { path in
                    ctx.sourceManager.fileID(forPath: path) == symbol.declSite?.start.file
                }
        }
        try #require(candidates.count == 1, "Expected one source symbol for \(name), found \(candidates.count)")
        return candidates[0].id
    }

    func callableAdapterSymbols(in module: KIRModule) -> Set<SymbolID> {
        Set(module.arena.callableValueInfoByExprID.values
            .filter(\.hasClosureParam).map(\.symbol))
    }

    func unboxedCallableSymbols(in module: KIRModule) -> Set<SymbolID> {
        Set(module.arena.callableValueInfoByExprID.values.map { $0.unboxedSymbol ?? $0.symbol })
    }

    func isCallableAdapter(_ callee: InternedString, in module: KIRModule) -> Bool {
        let symbols = callableAdapterSymbols(in: module)
        return findAllKIRFunctions(in: module).contains { $0.name == callee && symbols.contains($0.symbol) }
    }

    func callsSymbol(_ symbol: SymbolID, in body: [KIRInstruction]) -> Bool {
        body.contains { instruction in
            guard case let .call(calleeSymbol, _, _, _, _, _, _, _) = instruction else { return false }
            return calleeSymbol == symbol
        }
    }

    func defaultStubSymbol(named originalName: String, in ctx: CompilationContext) throws -> SymbolID {
        SyntheticSymbolScheme.defaultStubSymbol(for: try sourceSymbol(named: originalName, in: ctx))
    }

    func expressionBodyCallSymbol(named functionName: String, in ctx: CompilationContext) throws -> SymbolID {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expr = try #require(topLevelExpressionBodyExprID(named: functionName, ast: ast, interner: ctx.interner))
        return try #require(sema.bindings.callBinding(for: expr)).chosenCallee
    }

    func samImplementation(named interfaceName: String, in ctx: CompilationContext) throws -> KIRFunction {
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let interfaceSymbol = try sourceSymbol(named: interfaceName, kind: .interface, in: ctx)
        let interface = try #require(sema.symbols.symbol(interfaceSymbol))
        let method = try #require(sema.symbols.children(ofFQName: interface.fqName).compactMap {
            sema.symbols.symbol($0)
        }.first { $0.kind == .function && $0.flags.contains(.abstractType) })
        let implementations = findAllKIRFunctions(in: module).filter { function in
            guard function.name == method.name,
                  sema.symbols.symbol(function.symbol)?.flags.contains(.synthetic) == true,
                  let ownerID = sema.symbols.parentSymbol(for: function.symbol),
                  let owner = sema.symbols.symbol(ownerID)
            else { return false }
            return owner.kind == .class && owner.flags.contains(.synthetic)
                && sema.symbols.directSupertypes(for: ownerID).contains(interfaceSymbol)
        }
        try #require(implementations.count == 1, "Expected one generated SAM implementation for \(interfaceName)")
        return implementations[0]
    }
}
#endif
