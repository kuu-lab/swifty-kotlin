extension LeanParser {
    struct RuntimeArrayComponentPlan {
        fileprivate(set) var reifiedParameter: SymbolID?
        fileprivate(set) var classifiers: [TypeID] = []
    }

    private typealias ComponentQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> UInt64
    private typealias EmitComponent = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> Void
    private typealias PlanArrayComponent = @convention(c) (
        UnsafeMutableRawPointer, UInt32, UInt32, UInt8, ComponentQuery, EmitComponent
    ) -> Int32
    private typealias ProjectArrayComponent = @convention(c) (UInt64, UInt32) -> UInt64

    private static let arrayComponentPlanEntry = featureSymbol(
        "kswiftk_lean_parser_array_component_plan", as: PlanArrayComponent.self
    )
    private static let arrayComponentProjectionEntry = featureSymbol(
        "kswiftk_lean_parser_array_component_project", as: ProjectArrayComponent.self
    )

    private struct ArrayComponentIO {
        let sema: SemaModule
        let interner: StringInterner
        var plan = RuntimeArrayComponentPlan()

        func query(_ operation: UInt8, _ id: UInt32) -> UInt64 {
            let rawID = Int32(bitPattern: id)
            let type = TypeID(rawValue: rawID)
            let symbol = SymbolID(rawValue: rawID)
            switch operation {
            case 0:
                return UInt64(UInt32(bitPattern: sema.types.makeNonNullable(type).rawValue))
            case 1:
                guard case let .typeParam(parameter) = sema.types.kind(of: type) else { return 0 }
                return (1 << 32) | UInt64(UInt32(bitPattern: parameter.symbol.rawValue))
            case 2:
                return sema.symbols.symbol(symbol)?.flags.contains(.reifiedTypeParameter) == true ? 1 : 0
            case 3:
                guard let firstBound = sema.symbols.typeParameterUpperBound(for: symbol) else { return 0 }
                return (1 << 32) | UInt64(UInt32(bitPattern: firstBound.rawValue))
            case 4:
                return LeanParser.encodeArrayProjection(referenceArrayComponentProjection(type, sema: sema, interner: interner))
            default:
                preconditionFailure("Unknown Lean array component query")
            }
        }
    }

    private static func encodeArrayProjection(_ projection: TypeArg?) -> UInt64 {
        switch projection {
        case .none: return 0
        case let .invariant(type): return (1 << 32) | UInt64(UInt32(bitPattern: type.rawValue))
        case let .out(type): return (2 << 32) | UInt64(UInt32(bitPattern: type.rawValue))
        case .in: return 3 << 32
        case .star: return 4 << 32
        }
    }

    static func runtimeArrayProjectedElement(_ projection: TypeArg, anyType: TypeID) -> TypeID {
        guard let project = arrayComponentProjectionEntry else {
            preconditionFailure("Lean array component projection is unavailable")
        }
        let result = project(encodeArrayProjection(projection), UInt32(bitPattern: anyType.rawValue))
        precondition(result >> 32 == 1, "Lean array component projection failed")
        return TypeID(rawValue: Int32(truncatingIfNeeded: result))
    }

    static func runtimeArrayComponentPlan(
        for type: TypeID, useReifiedToken: Bool, sema: SemaModule, interner: StringInterner
    ) -> RuntimeArrayComponentPlan {
        guard let compute = arrayComponentPlanEntry else {
            preconditionFailure("Lean array component planning is unavailable")
        }
        var io = ArrayComponentIO(sema: sema, interner: interner)
        let success = withUnsafeMutablePointer(to: &io) { context in
            compute(
                UnsafeMutableRawPointer(context), UInt32(bitPattern: type.rawValue),
                UInt32(bitPattern: sema.types.anyType.rawValue), useReifiedToken ? 1 : 0,
                { context, operation, id in
                    context.assumingMemoryBound(to: ArrayComponentIO.self).pointee.query(operation, id)
                },
                { context, reified, id in
                    let state = context.assumingMemoryBound(to: ArrayComponentIO.self)
                    if reified != 0 {
                        state.pointee.plan.reifiedParameter = SymbolID(rawValue: Int32(bitPattern: id))
                    } else {
                        state.pointee.plan.classifiers.append(TypeID(rawValue: Int32(bitPattern: id)))
                    }
                }
            )
        }
        precondition(success == 1, "Lean array component planning failed")
        return io.plan
    }
}
