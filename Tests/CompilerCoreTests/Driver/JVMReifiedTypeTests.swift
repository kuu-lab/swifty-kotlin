@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct JVMReifiedTypeTests {
    @Test func eligibilityAndMarkersFollowJVMArrayProjections() throws {
        let context = try semaContext(from: """
        class Box<A>
        inline fun <reified T, U> marker(): Int = 0
        """, includeStdlib: false)
        let program = try JVMProgramBuilder(context: context)
        let types = program.sema.types
        let symbols = program.sema.symbols
        let function = try #require(symbols.lookup(fqName: [context.interner.intern("marker")]))
        let signature = try #require(symbols.functionSignature(for: function))
        let reifiedSymbol = try #require(signature.typeParameterSymbols.first)
        let plainSymbol = try #require(signature.typeParameterSymbols.dropFirst().first)
        let reified = types.make(.typeParam(TypeParamType(symbol: reifiedSymbol)))
        let plain = types.make(.typeParam(TypeParamType(symbol: plainSymbol)))
        let array = try #require(symbols.lookup(fqName: ["kotlin", "Array"].map(context.interner.intern)))
        let box = try #require(symbols.lookup(fqName: [context.interner.intern("Box")]))

        func arrayType(_ args: [TypeArg], _ nullability: Nullability = .nonNull) -> TypeID {
            types.make(.classType(ClassType(classSymbol: array, args: args, nullability: nullability)))
        }

        let inner = arrayType([.out(types.makeNullable(reified))])
        let cases: [(type: TypeID, valid: Bool, marker: String?)] = [
            (reified, true, "T"),
            (plain, false, nil),
            (arrayType([]), false, nil),
            (arrayType([.in(plain)]), true, nil),
            (arrayType([.in(reified)]), true, nil),
            (arrayType([.star]), true, nil),
            (arrayType([.invariant(types.intType)]), true, nil),
            (arrayType([.out(plain)]), false, nil),
            (arrayType([.invariant(arrayType([.out(plain)]))]), false, nil),
            (inner, true, "[T"),
            (arrayType([.invariant(inner)], .nullable), true, "[[T?"),
            (types.make(.classType(ClassType(classSymbol: box, args: [.invariant(plain)]))), true, nil),
        ]
        for (type, valid, marker) in cases {
            #expect(program.validReifiedArgument(type) == valid, "TypeID: \(type)")
            #expect(program.reifiedUse(type) == marker, "TypeID: \(type)")
        }

        program.inlineTypeArguments[plainSymbol] = reified
        #expect(program.validReifiedArgument(arrayType([.out(plain)])))
        #expect(program.reifiedUse(arrayType([.out(plain)])) == "[T")
        program.inlineTypeArguments[reifiedSymbol] = types.intType
        #expect(program.validReifiedArgument(arrayType([.out(plain)])))
        #expect(program.reifiedUse(arrayType([.out(plain)])) == nil)
    }
}
