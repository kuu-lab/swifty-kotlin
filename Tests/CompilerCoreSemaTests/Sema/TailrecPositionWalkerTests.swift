#if canImport(Testing)
@testable import CompilerCore
import Testing
import Foundation
@testable import CompilerTestSupport

@Suite
struct TailrecPositionWalkerTests {
    private enum Call: Equatable {
        case candidate(ExprID)
        case nonTail(ExprID, inTry: Bool)
    }

    private let arena = ASTArena()
    private let name = InternedString(rawValue: 1)
    private let range = SourceRange(
        start: SourceLocation(file: FileID(rawValue: 0), offset: 0),
        end: SourceLocation(file: FileID(rawValue: 0), offset: 0)
    )

    private func call(callee: ExprID? = nil, arguments: [ExprID] = []) -> ExprID {
        let callee = callee ?? arena.appendExpr(.nameRef(name, range))
        return arena.appendExpr(.call(
            callee: callee, typeArgs: [], args: arguments.map { CallArgument(expr: $0) }, range: range
        ))
    }

    private func returning(_ value: ExprID? = nil, label: InternedString? = nil) -> ExprID {
        arena.appendExpr(.returnExpr(value: value, label: label, range: range))
    }

    private func calls(
        in root: ExprID,
        includeLabeledReturns: Bool = false,
        inlineLambdaArguments: Set<ExprID> = []
    ) -> [Call] {
        var calls: [Call] = []
        TailrecPositionWalker.visit(
            root, in: arena, isValuePosition: true,
            includeLabeledReturns: includeLabeledReturns,
            inlineLambdaArguments: inlineLambdaArguments,
            onCandidate: { calls.append(.candidate($0)) },
            onSelfCall: { calls.append(.nonTail($0, inTry: $1)) }
        )
        return calls
    }

    @Test(arguments: ["call", "member", "safeMember"])
    func preservesVisitOrderAndEarlyReturnsInOperands(kind: String) {
        let condition = call()
        let callee = call()
        let argument = call()
        let earlyResult = call()
        let left = call()
        let right = call()
        let arguments = [argument, returning(earlyResult)]
        let thenCall: ExprID
        switch kind {
        case "call":
            thenCall = call(callee: callee, arguments: arguments)
        case "member":
            thenCall = arena.appendExpr(.memberCall(
                receiver: callee, callee: name, typeArgs: [],
                args: arguments.map { CallArgument(expr: $0) }, range: range
            ))
        default:
            thenCall = arena.appendExpr(.safeMemberCall(
                receiver: callee, callee: name, typeArgs: [],
                args: arguments.map { CallArgument(expr: $0) }, range: range
            ))
        }
        let fallback = arena.appendExpr(.binary(op: .elvis, lhs: left, rhs: right, range: range))
        let branch = arena.appendExpr(.ifExpr(
            condition: condition, thenExpr: thenCall, elseExpr: fallback, range: range
        ))
        let block = arena.appendExpr(.blockExpr(
            statements: [returning(), ExprID(rawValue: -1)], trailingExpr: branch, range: range
        ))

        #expect(calls(in: block) == [
            .nonTail(condition, inTry: false),
            .candidate(thenCall),
            .nonTail(callee, inTry: false),
            .nonTail(argument, inTry: false),
            .candidate(earlyResult),
            .nonTail(left, inTry: false),
            .candidate(right),
        ])
    }

    @Test(arguments: [false, true])
    func limitsReturnsAcrossNestedBodiesAndTryRegions(includeLabeledReturns: Bool) {
        let inlineResult = call()
        let inlineLambda = arena.appendExpr(.lambdaLiteral(
            params: [], body: returning(inlineResult, label: name), range: range
        ))
        let wrapper = call(arguments: [inlineLambda])
        let lambdaResult = call()
        let ordinaryLambda = arena.appendExpr(.lambdaLiteral(
            params: [], body: returning(lambdaResult), range: range
        ))
        let localResult = call()
        let localFunction = arena.appendExpr(.localFunDecl(
            name: name, valueParams: [], returnType: nil,
            body: .expr(returning(localResult), range), isSuspend: false, range: range
        ))
        let tryResult = call()
        let catchResult = call()
        let finallyResult = call()
        let tryBody = arena.appendExpr(.blockExpr(
            statements: [localFunction], trailingExpr: returning(tryResult), range: range
        ))
        let tryExpr = arena.appendExpr(.tryExpr(
            body: tryBody,
            catchClauses: [CatchClause(body: returning(catchResult), range: range)],
            finallyExpr: returning(finallyResult), range: range
        ))
        let trailing = call()
        let block = arena.appendExpr(.blockExpr(
            statements: [wrapper, ordinaryLambda, tryExpr], trailingExpr: trailing, range: range
        ))

        #expect(calls(in: block, includeLabeledReturns: includeLabeledReturns, inlineLambdaArguments: [inlineLambda]) == [
            .nonTail(wrapper, inTry: false),
            includeLabeledReturns ? .candidate(inlineResult) : .nonTail(inlineResult, inTry: false),
            .nonTail(lambdaResult, inTry: false),
            .nonTail(localResult, inTry: true),
            .nonTail(tryResult, inTry: true),
            .nonTail(catchResult, inTry: true),
            .nonTail(finallyResult, inTry: true),
            .candidate(trailing),
        ])
    }
}

@Suite
struct TailrecDiagnosticTests {
    struct Case: Sendable {
        let name: String
        let source: String
        let expectedWarningCount: Int
    }

    static let cases: [Case] = [
        Case(name: "changedReceiver", source: """
        tailrec fun Long.gcd(other: Long): Long =
            if (other == 0L) this
            else other.gcd(this % other)

        fun main() {}
        """, expectedWarningCount: 0),
        Case(name: "thisReceiver", source: """
        tailrec fun Long.count(other: Long): Long =
            if (other == 0L) this else this.count(other - 1L)
        fun main() {}
        """, expectedWarningCount: 0),
        Case(name: "localTailrec", source: """
        fun main() {
            tailrec fun count(n: Int): Int = if (n == 0) 0 else count(n - 1)
        }
        """, expectedWarningCount: 0),
        Case(name: "localTailrecWithoutSelfCall", source: """
        fun main() {
            tailrec fun count(n: Int): Int = n
        }
        """, expectedWarningCount: 1),
        Case(name: "implicitReceiver", source: """
        tailrec fun Long.count(other: Long): Long =
            if (other == 0L) this else count(other - 1L)
        fun main() {}
        """, expectedWarningCount: 0),
        Case(name: "changedReceiverBlock", source: """
        tailrec fun Long.gcd(other: Long): Long {
            if (other == 0L) return this
            return other.gcd(this % other)
        }
        fun main() {}
        """, expectedWarningCount: 0),
        Case(name: "returnInCondition", source: """
        tailrec fun count(n: Int): Int {
            while (if (n > 0) return count(n - 1) else false) {}
            return 0
        }
        fun main() {}
        """, expectedWarningCount: 0),
        Case(name: "returnInInitializer", source: """
        tailrec fun count(n: Int): Int {
            val value = if (n > 0) return count(n - 1) else 0
            return value
        }
        fun main() {}
        """, expectedWarningCount: 0),
        Case(name: "returnInArgument", source: """
        fun accept(value: Int): Int = value
        tailrec fun count(n: Int): Int {
            accept(if (n > 0) return count(n - 1) else 0)
            return 0
        }
        fun main() {}
        """, expectedWarningCount: 0),
        Case(name: "returnInLambdaIsNotFunctionTailCall", source: """
        tailrec fun count(n: Int): Int {
            val call: () -> Int = { if (n == 0) 0 else count(n - 1) }
            return call() + 1
        }
        fun main() {}
        """, expectedWarningCount: 2),
        Case(name: "returnInTryIsNotTailCall", source: """
        tailrec fun count(n: Int): Int {
            if (n == 0) return 0
            try { return count(n - 1) } finally {}
        }
        fun main() {}
        """, expectedWarningCount: 2),
        Case(name: "differentReceiverOverload", source: """
        fun Int.gcd(other: Long): Long = other
        tailrec fun Long.gcd(other: Long): Long =
            if (other == 0L) this else 1.gcd(other)
        fun main() {}
        """, expectedWarningCount: 1),
        Case(name: "thisReceiverDifferentCallee", source: """
        fun Long.gcd(other: Int): Long = this
        tailrec fun Long.gcd(other: Long): Long =
            if (other == 0L) this else this.gcd(1)
        fun main() {}
        """, expectedWarningCount: 1),
        Case(name: "directDifferentCallee", source: """
        fun count(other: Int): Long = 0L
        tailrec fun count(other: Long): Long =
            if (other == 0L) 0L else count(1)
        fun main() {}
        """, expectedWarningCount: 1),
        Case(name: "changedReceiverNonTail", source: """
        tailrec fun Long.gcd(other: Long): Long =
            if (other == 0L) this else 1L + other.gcd(this % other)
        fun main() {}
        """, expectedWarningCount: 2),
        Case(name: "thisReceiverNonTail", source: """
        tailrec fun Long.count(other: Long): Long =
            if (other == 0L) this else 1L + this.count(other - 1L)
        fun main() {}
        """, expectedWarningCount: 2),
        Case(name: "memberTailrecProperTailCall", source: """
        class C {
            tailrec fun count(n: Int): Int = if (n == 0) 0 else count(n - 1)
        }
        fun main() {}
        """, expectedWarningCount: 0),
        Case(name: "memberTailrecNonTail", source: """
        class C {
            tailrec fun count(n: Int): Int = if (n == 0) 0 else n * count(n - 1)
        }
        fun main() {}
        """, expectedWarningCount: 2),
        Case(name: "objectMemberTailrecNonTail", source: """
        object O {
            tailrec fun count(n: Int): Int = if (n == 0) 0 else n * count(n - 1)
        }
        fun main() {}
        """, expectedWarningCount: 2),
        Case(name: "nestedCallInArgumentIsNonTail", source: """
        tailrec fun count(n: Int): Int = if (n == 0) 0 else count(count(n - 1))
        fun main() {}
        """, expectedWarningCount: 1),
        Case(name: "tailCallInWhenBranch", source: """
        tailrec fun count(n: Int): Int = when {
            n == 0 -> 0
            else -> count(n - 1)
        }
        fun main() {}
        """, expectedWarningCount: 0),
    ]

    @Test(arguments: cases)
    func diagnosesResolvedTailCalls(testCase: Case) throws {
        let ctx = try semaContext(
            from: testCase.source,
            expecting: testCase.expectedWarningCount == 0
                ? []
                : [.warning("KSWIFTK-SEMA-TAILREC", count: testCase.expectedWarningCount)],
            moduleName: testCase.name,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let warnings = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-TAILREC" && $0.severity == .warning
        }
        #expect(warnings.count == testCase.expectedWarningCount)
    }
}
#endif
