#if canImport(Testing)
@testable import CompilerCore
import Testing

extension NameManglerTests {
    @Test
    func typeEncodingPreservesNestedABIBytes() throws {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let boxName = interner.intern("Cafe\u{301}")
        let box = symbols.define(
            kind: .class,
            name: boxName,
            fqName: [interner.intern("例"), boxName],
            declSite: nil,
            visibility: .public
        )
        let platformInt = types.make(.primitive(.int, .platformType))
        let unit = types.unitType
        let projected = types.make(.classType(ClassType(
            classSymbol: box,
            args: [.invariant(types.intType), .out(platformInt), .in(unit), .star],
            enclosingTypeArgs: [.invariant(unit)]
        )))
        let typeParameter = types.make(.typeParam(TypeParamType(symbol: .init(rawValue: -12))))
        let kClass = types.make(.kClassType(KClassType(argument: typeParameter)))
        let missing = types.make(.classType(ClassType(classSymbol: .init(rawValue: .min))))
        let intersection = types.make(.intersection([missing, types.anyType]))
        let callable = types.make(.functionType(FunctionType(
            contextReceivers: [types.intType, platformInt],
            receiver: projected,
            params: [kClass, intersection],
            returnType: unit,
            isSuspend: true,
            isCallableReference: true,
            nullability: .platformType
        )))
        let name = interner.intern("nested")
        let function = symbols.define(kind: .function, name: name, fqName: [name], declSite: nil, visibility: .public)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: callable), for: function)
        let symbol = try #require(symbols.symbol(function))
        let mangler = NameMangler()
        let expected = "F0<Q<KSF2<C2<I,Q<I>>,RL例.Cafe\u{301}<I,O<Q<I>>,N<U>,*>;,KC<T-12>,X<Lsym-2147483648;&A>,U>>>"
        let actual = mangler.mangledSignature(
            for: symbol, symbols: symbols, types: types, nameResolver: interner.resolve
        )
        #expect(Array(actual.utf8) == Array(expected.utf8))

        let linkName = mangler.mangle(
            moduleName: "M", symbol: symbol, symbols: symbols, types: types, nameResolver: interner.resolve
        )
        let expectedLinkName = mangler.mangle(
            moduleName: "M", symbol: symbol, signature: expected, nameResolver: interner.resolve
        )
        #expect(Array(linkName.utf8) == Array(expectedLinkName.utf8))
    }

    @Test(arguments: [false, true])
    func platformValueClassEncodingPreservesBoxingPolicy(preservePlatform: Bool) {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let name = interner.intern("Meter")
        let valueClass = symbols.define(
            kind: .class, name: name, fqName: [name], declSite: nil, visibility: .public, flags: [.valueType]
        )
        symbols.setValueClassUnderlyingType(types.intType, for: valueClass)
        let platformValue = types.make(.classType(ClassType(classSymbol: valueClass, nullability: .platformType)))
        let mangler = NameMangler()

        let link = mangler.encodeType(
            platformValue, symbols: symbols, types: types, nameResolver: interner.resolve,
            preservePlatformNullability: preservePlatform
        )
        #expect(link == (preservePlatform ? "P<VC<I>>" : "Q<LMeter;>"))

        let boxed = mangler.encodeType(
            platformValue, symbols: symbols, types: types, nameResolver: interner.resolve,
            unboxValueClasses: false, preservePlatformNullability: preservePlatform
        )
        #expect(boxed == (preservePlatform ? "P<LMeter;>" : "Q<LMeter;>"))
    }
}
#endif
