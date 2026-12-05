import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ObjectLiteralOperatorInheritanceLeanTests {
    @Test
    func inheritsSequenceAndIteratorOperators() throws {
        let ctx = try semaContext(from: """
        fun sum(): Int {
            val sequence = object : Sequence<Int> {
                override fun iterator(): Iterator<Int> = object : Iterator<Int> {
                    private var value = 0
                    override fun hasNext(): Boolean = value < 2
                    override fun next(): Int { value++; return value }
                }
            }
            var total = 0
            for (value in sequence) {
                total += value
            }
            return total
        }
        """, includeStdlib: false)

        let members = try objectLiteralFunctions(ctx)
        #expect(members.map { ctx.interner.resolve($0.name) }.sorted() == ["hasNext", "iterator", "next"])
        #expect(members.allSatisfy { $0.flags.contains(.operatorFunction) })
    }

    @Test
    func inheritsThroughDiamondAndChecksArityAndOperatorModifier() throws {
        let ctx = try semaContext(from: """
        interface Root {
            operator fun get(index: Int): Int
            fun get(row: Int, column: Int): Int
            fun contains(value: Int): Boolean
        }
        interface Left : Root
        interface Right : Root

        fun read(): Int {
            val diamond = object : Left, Right {
                override fun get(index: Int): Int = index
                override fun get(row: Int, column: Int): Int = row + column
                override fun contains(value: Int): Boolean = value == 0
                operator fun unaryMinus(): Int = 1
            }
            return diamond[7] + diamond.get(2, 3) - (-diamond)
        }
        """, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let members = try objectLiteralFunctions(ctx)
        let overloads = members.filter { ctx.interner.resolve($0.name) == "get" }
        #expect(overloads.count == 2)
        for overload in overloads {
            let signature = try #require(sema.symbols.functionSignature(for: overload.id))
            #expect(overload.flags.contains(.operatorFunction) == (signature.parameterTypes.count == 1))
        }
        let contains = try #require(members.first { ctx.interner.resolve($0.name) == "contains" })
        #expect(!contains.flags.contains(.operatorFunction))
        let unaryMinus = try #require(members.first { ctx.interner.resolve($0.name) == "unaryMinus" })
        #expect(unaryMinus.flags.contains(.operatorFunction))
    }

    private func objectLiteralFunctions(_ ctx: CompilationContext) throws -> [SemanticSymbol] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var functions: [SemanticSymbol] = []
        for expression in ast.arena.exprs {
            guard case let .objectLiteral(_, declID?, _) = expression,
                  case let .objectDecl(objectDecl)? = ast.arena.decl(declID),
                  ctx.sourceManager.origin(of: objectDecl.range.start.file) == .user
            else { continue }
            for declID in objectDecl.memberFunctions {
                let id = try #require(sema.bindings.declSymbol(for: declID))
                functions.append(try #require(sema.symbols.symbol(id)))
            }
        }
        return functions
    }
}
