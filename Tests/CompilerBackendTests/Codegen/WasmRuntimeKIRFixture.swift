@testable import CompilerCore

struct WasmRuntimeKIRFixture {
    let arena: KIRArena
    let type: TypeID
    let interner: StringInterner
    let buildWrapper: (SymbolID, String, [KIRParameter], [KIRInstruction]) -> KIRFunction
    private(set) var declarations: [KIRDeclID]

    init(
        arena: KIRArena, type: TypeID, interner: StringInterner,
        initialDeclarations: [KIRDeclID] = [],
        buildWrapper: @escaping (SymbolID, String, [KIRParameter], [KIRInstruction]) -> KIRFunction
    ) {
        self.arena = arena
        self.type = type
        self.interner = interner
        self.buildWrapper = buildWrapper
        declarations = initialDeclarations
    }

    func call(
        _ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction],
        thrown: KIRExprID? = nil
    ) -> KIRExprID {
        let result = arena.appendExpr(.unit)
        body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: thrown != nil, thrownResult: thrown))
        return result
    }

    mutating func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
        declarations.append(arena.appendDecl(.function(buildWrapper(SymbolID(rawValue: id), name, params, body))))
    }

    func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }

    func param(_ n: Int) -> [KIRParameter] {
        (0..<n).map { KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type) }
    }
}
