@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ReductionLambdaShapeContractTests {
    @Test(arguments: ["reduce", "reduceOrNull", "reduceIndexed", "reduceIndexedOrNull"])
    func canonicalSequenceBootstrapPreservesIndexedAndNullableShapes(member: String) throws {
        let indexed = member.contains("Indexed")
        let nullable = member.hasSuffix("OrNull")
        let parameters = indexed ? "i, acc, value" : "acc, value"
        let body = indexed ? "i + acc + value" : "acc + value"
        let ctx = try semaContext(from: """
        fun probe(xs: kotlin.sequences.Sequence<Int>): Int\(nullable ? "?" : "") =
            xs.\(member) { \(parameters) -> \(body) }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return name == ctx.interner.intern(member)
        })
        let expected = nullable ? sema.types.makeNullable(sema.types.intType) : sema.types.intType
        #expect(sema.bindings.exprType(for: call) == expected)
        guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(call) else {
            Issue.record("Expected reduction call")
            return
        }
        let lambda = try #require(args.first?.expr)
        let lambdaType = try #require(sema.bindings.exprType(for: lambda))
        guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
            Issue.record("Expected reduction lambda function type")
            return
        }
        #expect(function.params == Array(repeating: sema.types.intType, count: indexed ? 3 : 2))
        #expect(function.returnType == sema.types.intType)
    }

    private static let members = ["reduce", "reduceOrNull", "reduceIndexed", "reduceIndexedOrNull"]

    @Test
    func nullableDirectReductionRequiresApplicableReceiver() throws {
        let source = Self.members.map { member in
            let indexed = member.contains("Indexed")
            let parameters = indexed ? "i: Int, acc: Int, value: Int" : "acc: Int, value: Int"
            let inferred = indexed ? "i, acc, value" : "acc, value"
            let body = indexed ? "i + acc + value" : "acc + value"
            let callback = indexed ? "(Int, Int, Int) -> Int" : "(Int, Int) -> Int"
            return """
            fun unsafe_\(member)(xs: Sequence<Int>?) = xs.\(member) { \(parameters) -> \(body) }
            fun contextual_\(member)(xs: Sequence<Int>?) = xs.\(member) { \(inferred) -> \(body) }
            fun wrong_\(member)(xs: Sequence<Int>?, \(member): Sequence<Int>.(\(callback)) -> String) =
                xs.\(member) { \(parameters) -> \(body) }
            """
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)],
                                  includeStdlib: true, allowDefaultStdlibLibrary: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var rejected: [String: Int] = [:]
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  Self.members.contains(ctx.interner.resolve(name)),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            #expect(sema.bindings.callBinding(for: id) == nil)
            #expect(sema.bindings.callableValueCallBinding(for: id) == nil)
            #expect(ctx.errorDiagnostics.contains { diagnostic in
                guard let start = diagnostic.primaryRange?.start else { return false }
                return start.file == range.start.file
                    && range.start.offset <= start.offset && start.offset <= range.end.offset
            })
            rejected[ctx.interner.resolve(name), default: 0] += 1
        }
        #expect(rejected == Dictionary(uniqueKeysWithValues: Self.members.map { ($0, 3) }))
        #expect(ctx.errorDiagnostics.allSatisfy { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.origin(of: $0.start.file) == .user } == true
        })
    }

    @Test
    func safeSmartCastAndNullableLexicalReductionPreserveSelectedDeclaration() throws {
        let canonical = Self.members.map { member in
            let indexed = member.contains("Indexed")
            let parameters = indexed ? "i, acc, value" : "acc, value"
            let body = indexed ? "i + acc + value" : "acc + value"
            return """
            fun safe_\(member)(xs: Sequence<Int>?): Int? = xs?.\(member) { \(parameters) -> \(body) }
            fun checked_\(member)(xs: Sequence<Int>?): Int? {
                if (xs == null) return null
                return xs.\(member) { \(parameters) -> \(body) }
            }
            """
        }.joined(separator: "\n")
        let lexical = Self.members.map { member in
            let indexed = member.contains("Indexed")
            let parameters = indexed ? "i: Int, acc: Int, value: Int" : "acc: Int, value: Int"
            let body = indexed ? "i + acc + value" : "acc + value"
            let callback = indexed ? "(Int, Int, Int) -> Int" : "(Int, Int) -> Int"
            return """
            fun Sequence<Int>?.\(member)(operation: \(callback)): String = "lexical"
            fun lexical_\(member)(xs: Sequence<Int>?): String =
                xs.\(member) { \(parameters) -> \(body) }
            fun lexicalValue_\(member)(xs: Sequence<Int>?, \(member): Sequence<Int>?.(\(callback)) -> String): String =
                xs.\(member) { \(parameters) -> \(body) }
            """
        }.joined(separator: "\n")
        let ctx = try semaContext(from: ["package canonical\n" + canonical, "package lexical\n" + lexical],
                                  includeStdlib: true, allowDefaultStdlibLibrary: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var canonicalCalls: [String: Int] = [:]
        var lexicalCalls: [String: Int] = [:]
        var valueCalls: [String: Int] = [:]
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            let range: SourceRange
            let safe: Bool
            switch ast.arena.expr(id) {
            case let .memberCall(_, member, _, _, site):
                (name, range, safe) = (member, site, false)
            case let .safeMemberCall(_, member, _, _, site):
                (name, range, safe) = (member, site, true)
            default: continue
            }
            let member = ctx.interner.resolve(name)
            guard Self.members.contains(member), ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            if sema.bindings.callableValueCallBinding(for: id) != nil {
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                valueCalls[member, default: 0] += 1
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            let owner = callee.fqName.map(ctx.interner.resolve)
            if owner == ["lexical", member] {
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                lexicalCalls[member, default: 0] += 1
            } else {
                #expect(owner == ["kotlin", "sequences", member])
                let nullable = safe || member.hasSuffix("OrNull")
                #expect(sema.bindings.exprType(for: id) == (nullable
                    ? sema.types.makeNullable(sema.types.intType) : sema.types.intType))
                canonicalCalls[member, default: 0] += 1
            }
        }
        #expect(canonicalCalls == Dictionary(uniqueKeysWithValues: Self.members.map { ($0, 2) }))
        #expect(lexicalCalls == Dictionary(uniqueKeysWithValues: Self.members.map { ($0, 1) }))
        #expect(valueCalls == Dictionary(uniqueKeysWithValues: Self.members.map { ($0, 1) }))
    }
}
