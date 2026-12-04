@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension JavaCollectionSizeTests {
    @Test
    func checkedListSelectsLastPushedCompatibleBoundThroughCaptureAndCycle() throws {
        let context = try semaContext(from: """
        package java.util
        object Collections {
            fun <T> checkedList(list: MutableList<T>, type: T): MutableList<T> = list
        }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let interner = context.interner
        let checkedList = try #require(sema.symbols.lookup(
            fqName: KnownCompilerNames(interner: interner).javaUtilCollectionsCheckedListFQName
        ))
        let symbol = try #require(sema.symbols.symbol(checkedList))
        let signature = try #require(sema.symbols.functionSignature(for: checkedList))
        sema.bundledIndex.insert(BundledMemberKey(
            ownerFQName: Array(symbol.fqName.dropLast()), name: symbol.name, arity: 2
        ))
        let list = try #require(sema.symbols.lookup(fqName: ["kotlin", "collections", "List"].map(interner.intern)))
        let mutableList = try #require(sema.symbols.lookup(
            fqName: ["kotlin", "collections", "MutableList"].map(interner.intern)
        ))

        let parameterName = interner.intern("Cycle")
        let parameter = sema.symbols.define(
            kind: .typeParameter, name: parameterName, fqName: [parameterName],
            declSite: nil, visibility: .private
        )
        let cycle = sema.types.make(.typeParam(TypeParamType(symbol: parameter)))
        let left = sema.types.make(.classType(ClassType(classSymbol: list, args: [.invariant(sema.types.intType)])))
        let rightArguments: [TypeArg] = [.out(sema.types.stringType)]
        let right = sema.types.make(.classType(ClassType(classSymbol: list, args: rightArguments)))
        let wrongArity = sema.types.make(.classType(ClassType(
            classSymbol: list, args: [.invariant(sema.types.intType), .star]
        )))
        sema.symbols.setTypeParameterUpperBounds([left, right, cycle, wrongArity], for: parameter)
        let upper = sema.types.make(.intersection([left, cycle]))
        let capture = sema.types.makeNullable(sema.types.makeCapturedType(
            parameter: try #require(signature.typeParameterSymbols.first), lower: sema.types.nothingType, upper: upper
        ))

        let location = CompilerCore.SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let call = CallExpr(
            range: SourceRange(start: location, end: location),
            calleeName: symbol.name,
            args: [CallArg(type: capture), CallArg(type: signature.parameterTypes[1])]
        )
        let resolver = OverloadResolver()
        let mapped = resolver.javaCheckedListCall(call, symbol: symbol, signature: signature, ctx: sema)
        #expect(sema.types.kind(of: mapped.args[0].type) == .classType(ClassType(
            classSymbol: mutableList, args: rightArguments, nullability: .nullable
        )))

        sema.symbols.setTypeParameterUpperBounds([cycle, wrongArity], for: parameter)
        let rejected = call.replacingArgumentTypes([0: cycle])
        let unchanged = resolver.javaCheckedListCall(rejected, symbol: symbol, signature: signature, ctx: sema)
        #expect(unchanged.args[0].type == cycle)
    }
}
