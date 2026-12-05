#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct StdlibDelegateKindDetectionTests {
    struct FactoryCases: Sendable {
        let name: String
        let bareName: StdlibDelegateKind
        let bareCall: StdlibDelegateKind
        let memberCall: StdlibDelegateKind
    }

    @Test(arguments: [
        FactoryCases(name: "lazy", bareName: .lazy, bareCall: .lazy, memberCall: .custom),
        FactoryCases(name: "observable", bareName: .custom, bareCall: .observable, memberCall: .observable),
        FactoryCases(name: "vetoable", bareName: .custom, bareCall: .vetoable, memberCall: .vetoable),
        FactoryCases(name: "notNull", bareName: .custom, bareCall: .notNull, memberCall: .notNull),
        FactoryCases(name: "other", bareName: .custom, bareCall: .custom, memberCall: .custom),
    ])
    func selectsFactoryByExpressionShape(_ cases: FactoryCases) {
        let arena = ASTArena()
        let interner = StringInterner()
        let range = makeRange()
        let name = interner.intern(cases.name)
        let receiver = arena.appendExpr(.nameRef(interner.intern("receiver"), range))
        let bareName = arena.appendExpr(.nameRef(name, range))
        let bareCall = arena.appendExpr(.call(callee: bareName, typeArgs: [], args: [], range: range))
        let memberCall = arena.appendExpr(.memberCall(
            receiver: receiver, callee: name, typeArgs: [], args: [], range: range
        ))
        let wrappedMemberCall = arena.appendExpr(.call(
            callee: memberCall, typeArgs: [], args: [], range: range
        ))
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)

        #expect(StdlibDelegateKind.detect(delegateExpr: bareName, ast: ast, interner: interner) == cases.bareName)
        #expect(StdlibDelegateKind.detect(delegateExpr: bareCall, ast: ast, interner: interner) == cases.bareCall)
        #expect(StdlibDelegateKind.detect(delegateExpr: memberCall, ast: ast, interner: interner) == cases.memberCall)
        #expect(StdlibDelegateKind.detect(delegateExpr: wrappedMemberCall, ast: ast, interner: interner) == cases.memberCall)
    }

    @Test func missingAndUnsupportedExpressionsAreCustom() {
        let arena = ASTArena()
        let interner = StringInterner()
        let range = makeRange()
        let lazyName = interner.intern("lazy")
        let bareName = arena.appendExpr(.nameRef(lazyName, range))
        let bareCall = arena.appendExpr(.call(callee: bareName, typeArgs: [], args: [], range: range))
        let callOfCall = arena.appendExpr(.call(callee: bareCall, typeArgs: [], args: [], range: range))
        let safeMemberCall = arena.appendExpr(.safeMemberCall(
            receiver: bareName, callee: interner.intern("observable"), typeArgs: [], args: [], range: range
        ))
        let invalid = ExprID(rawValue: .max)
        let invalidCall = arena.appendExpr(.call(callee: invalid, typeArgs: [], args: [], range: range))
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)

        for expression in [nil, invalid, invalidCall, callOfCall, safeMemberCall] {
            #expect(StdlibDelegateKind.detect(delegateExpr: expression, ast: ast, interner: interner) == .custom)
        }
    }
}
#endif
