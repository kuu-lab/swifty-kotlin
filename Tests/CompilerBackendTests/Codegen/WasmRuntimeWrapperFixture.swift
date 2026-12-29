@testable import CompilerCore

func appendWasmRuntimeWrapperDeclarations(
    _ wrappers: [(String, String, Int)],
    arena: KIRArena,
    type: TypeID,
    interner: StringInterner,
    declarations: inout [KIRDeclID],
    buildWrapper: (SymbolID, String, [KIRParameter], [KIRInstruction]) -> KIRFunction
) {
    for (i, w) in wrappers.enumerated() {
        let p = (0..<w.2).map { KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type) }
        let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
        var b: [KIRInstruction] = zip(a, p).map {
            .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
        }
        let result = arena.appendExpr(.unit)
        b.append(.call(callee: interner.intern(w.1), arguments: a, result: result, canThrow: false))
        b.append(.returnValue(result))
        declarations.append(
            arena.appendDecl(
                .function(buildWrapper(SymbolID(rawValue: Int32(i + 1)), w.0, p, b))))
    }
}
