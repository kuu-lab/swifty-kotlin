#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ComparatorMemberInferenceLeanTests {
    @Test
    func bindingSelectsOnlySupportedShapes() {
        typealias Member = ComparatorMemberInference.Member
        typealias Plan = ComparatorMemberInference.Plan
        let cases: [(Member, Plan, Plan)] = [
            (.thenBy, .selector, .comparatorAndSelector),
            (.thenByDescending, .selector, .comparatorAndSelector),
            (.thenComparator, .comparison, .skip),
            (.thenDescending, .comparison, .skip),
            (.other, .markOnly, .skip),
        ]
        for (member, unary, binary) in cases {
            for arity: UInt8 in [0, 1, 2, 3, .max] {
                for isLambda in [false, true] {
                    let expected: Plan = switch arity {
                    case 1 where isLambda: unary
                    case 2: binary
                    default: .skip
                    }
                    #expect(ComparatorMemberInference.plan(
                        member: member, argumentCount: arity, isLambdaOrCallableRef: isLambda
                    ) == expected)
                }
            }
        }
    }

    @Test
    func contextualInferenceContinuesToSourceSymbolResolution() throws {
        let comparator = """
        package kotlin

        fun interface Comparator<in T> {
            fun compare(a: T, b: T): Int
        }
        """
        let extensions = """
        package kotlin.comparisons

        fun <T> Comparator<T>.thenBy(selector: (T) -> Comparable<*>?): Comparator<T> = this
        fun <T> Comparator<T>.thenByDescending(selector: (T) -> Comparable<*>?): Comparator<T> = this
        fun <T, K> Comparator<T>.thenBy(comparator: Comparator<in K>, selector: (T) -> K): Comparator<T> = this
        fun <T, K> Comparator<T>.thenByDescending(comparator: Comparator<in K>, selector: (T) -> K): Comparator<T> = this
        fun <T> Comparator<T>.thenComparator(comparison: (T, T) -> Int): Comparator<T> = this
        fun <T> Comparator<T>.thenDescending(comparator: (T, T) -> Int): Comparator<T> = this
        fun <T> Comparator<T>.thenDescending(comparator: Comparator<in T>): Comparator<T> = this
        """
        let calls = """
        data class Item(val priority: Int, val name: String)
        fun itemName(value: Item): String = value.name

        class Other {
            fun thenByDescending(predicate: (String) -> Boolean): Boolean = predicate("abc")
        }
        fun Comparator<Item>.thenBy(): Int = 1
        fun Comparator<Item>.thenComparator(first: Int, second: Int, third: Int): Int = first

        fun calls(cmp: Comparator<Item>, keys: Comparator<String>, other: Comparator<Item>) {
            val first: Comparator<Item> = cmp.thenBy(::itemName)
            val second: Comparator<Item> = cmp.thenByDescending { it.priority }
            val third: Comparator<Item> = cmp.thenComparator { a, b -> a.priority - b.priority }
            val fourth: Comparator<Item> = cmp.thenDescending { a, b -> a.priority - b.priority }
            val fifth: Comparator<Item> = cmp.thenBy(keys) { it.name }
            val sixth: Comparator<Item> = cmp.thenByDescending(keys) { it.name }
            val seventh: Comparator<Item> = cmp.thenDescending(other)
            val unrelated: Boolean = Other().thenByDescending { it.length == 3 }
            val zero: Int = cmp.thenBy()
            val three: Int = cmp.thenComparator(1, 2, 3)
        }
        """
        let ctx = try semaContext(from: [comparator, extensions, calls], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let bindings = sema.bindings
        let callShapes: [(String, Int, String, Int?, TypeID?)] = [
            ("thenBy", 1, "kotlin.comparisons.thenBy", 1, nil),
            ("thenByDescending", 1, "kotlin.comparisons.thenByDescending", 1, sema.types.nullableAnyType),
            ("thenComparator", 1, "kotlin.comparisons.thenComparator", 2, sema.types.intType),
            ("thenDescending", 1, "kotlin.comparisons.thenDescending", 2, sema.types.intType),
            ("thenBy", 2, "kotlin.comparisons.thenBy", 1, sema.types.stringType),
            ("thenByDescending", 2, "kotlin.comparisons.thenByDescending", 1, sema.types.stringType),
            ("thenDescending", 1, "kotlin.comparisons.thenDescending", nil, nil),
            ("thenByDescending", 1, "Other.thenByDescending", nil, nil),
            ("thenBy", 0, "thenBy", nil, nil),
            ("thenComparator", 3, "thenComparator", nil, nil),
        ]
        for (name, arity, symbolName, parameterCount, returnType) in callShapes {
            let exprID = try #require(firstExprID(in: ast) { id, expr in
                guard isUserSourceExpr(id, in: ctx),
                      case let .memberCall(_, callee, _, args, _) = expr,
                      ctx.interner.resolve(callee) == name, args.count == arity,
                      let symbol = bindings.callBinding(for: id)?.chosenCallee
                else {
                    return false
                }
                let qualifiedName = sema.symbols.symbol(symbol)?.fqName.map(ctx.interner.resolve).joined(separator: ".")
                let marked = args.last.map { bindings.isCollectionHOFLambdaExpr($0.expr) } ?? false
                return qualifiedName == symbolName && marked == (parameterCount != nil)
            }, "Expected \(symbolName) with \(arity) arguments and contextual callback arity \(String(describing: parameterCount))")

            if let returnType, let parameterCount,
               case let .memberCall(_, _, _, args, _) = ast.arena.expr(exprID)
            {
                let callback = try #require(args.last?.expr)
                let callbackType = try #require(bindings.exprType(for: callback))
                guard case let .functionType(function) = sema.types.kind(of: callbackType) else {
                    Issue.record("Expected a function type for \(symbolName)")
                    continue
                }
                let item = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Item")]))
                #expect(function.params.count == parameterCount)
                for param in function.params {
                    guard case let .classType(parameterType) = sema.types.kind(of: param) else {
                        Issue.record("Expected an Item parameter for \(symbolName)")
                        continue
                    }
                    #expect(parameterType.classSymbol == item)
                }
                #expect(function.returnType == returnType)
            }
        }
    }
}
#endif
