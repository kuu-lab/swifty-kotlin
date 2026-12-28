#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

@Suite
struct NameManglerTests {

    @Test
    func nativeNameManglePreservesGraphemeCountsAndRawUTF8Hash() throws {
        let cases: [(String, [String], SymbolKind, MangledDeclKind, String, String)] = [
            ("M", ["e\u{301}"], .function, .automatic, "_", "_KK_M__1e\u{301}__F_____99aee35c"),
            ("M", ["é"], .function, .automatic, "_", "_KK_M__1é__F_____9bef3cb6"),
            ("模", ["👨‍👩‍👦", "abc"], .property, .getter, "SIG", "_KK_模__1👨‍👩‍👦_3abc__G__SIG__7bcc94ea"),
            ("M", [], .property, .setter, "_", "_KK_M____S_____5c291f10"),
        ]
        for (module, components, symbolKind, declKind, signature, expected) in cases {
            let result = try #require(mangleNativeNameWithLean(
                moduleName: module, fqComponents: components, symbolKind: symbolKind,
                declKind: declKind, signature: signature
            ))
            #expect(Array(result.utf8) == Array(expected.utf8))
        }
    }

    @Test
    func testMangleProducesKKPrefix() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("foo"),
            fqName: [interner.intern("foo")],
            declSite: nil,
            visibility: .public
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [intType], returnType: intType),
            for: sym
        )

        let result = try mangler.mangle(
            moduleName: "TestModule",
            symbol: #require(symbols.symbol(sym)),
            symbols: symbols,
            types: types,
            nameResolver: { interner.resolve($0) }
        )
        #expect(result.hasPrefix("_KK_TestModule__"))
    }

    @Test
    func testMangleWithExplicitSignature() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("bar"),
            fqName: [interner.intern("bar")],
            declSite: nil,
            visibility: .public
        )

        let result = try mangler.mangle(
            moduleName: "M",
            symbol: #require(symbols.symbol(sym)),
            signature: "SIG",
            nameResolver: { interner.resolve($0) }
        )
        #expect(result.hasPrefix("_KK_M__"))
        #expect(result.contains("__SIG__"))
    }

    @Test
    func testMangleIsDeterministic() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("f"),
            fqName: [interner.intern("f")],
            declSite: nil,
            visibility: .public
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: intType),
            for: sym
        )

        let r1 = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            symbols: symbols, types: types, nameResolver: { interner.resolve($0) }
        )
        let r2 = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            symbols: symbols, types: types, nameResolver: { interner.resolve($0) }
        )
        #expect(r1 == r2)
    }

    @Test
    func testMangleContainsHashSuffix() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("test"),
            fqName: [interner.intern("test")],
            declSite: nil,
            visibility: .public
        )

        let result = try mangler.mangle(
            moduleName: "M",
            symbol: #require(symbols.symbol(sym)),
            signature: "_",
            nameResolver: { interner.resolve($0) }
        )
        let parts = result.split(separator: "_").filter { !$0.isEmpty }
        let lastPart = try String(#require(parts.last))
        #expect(lastPart.count == 8)
        let hasOnlyHexDigits = lastPart.allSatisfy { $0.isHexDigit }
        #expect(hasOnlyHexDigits)
    }

    @Test
    func testMangledSignatureForFunctionWithSignature() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("add"),
            fqName: [interner.intern("add")],
            declSite: nil,
            visibility: .public
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [intType, intType], returnType: intType),
            for: sym
        )

        let sig = try mangler.mangledSignature(
            for: #require(symbols.symbol(sym)),
            symbols: symbols,
            types: types,
            nameResolver: { interner.resolve($0) }
        )
        #expect(sig.contains("I"))
    }

    @Test
    func testEncodeTypeUnboxesValueClassToUnderlyingType() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let meterSym = symbols.define(
            kind: .class,
            name: interner.intern("Meter"),
            fqName: [interner.intern("Meter")],
            declSite: nil,
            visibility: .public,
            flags: [.valueType]
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setValueClassUnderlyingType(intType, for: meterSym)

        let meterType = types.make(.classType(ClassType(classSymbol: meterSym, args: [], nullability: .nonNull)))
        let encoded = mangler.encodeType(meterType, symbols: symbols, types: types, nameResolver: { interner.resolve($0) })
        #expect(encoded == "VC<I>", "Non-null value class should encode as VC<underlying>")
    }

    @Test
    func testEncodeTypeNullableValueClassNotUnboxed() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let meterSym = symbols.define(
            kind: .class,
            name: interner.intern("Meter"),
            fqName: [interner.intern("Meter")],
            declSite: nil,
            visibility: .public,
            flags: [.valueType]
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setValueClassUnderlyingType(intType, for: meterSym)

        let nullableMeterType = types.make(.classType(ClassType(classSymbol: meterSym, args: [], nullability: .nullable)))
        let encoded = mangler.encodeType(nullableMeterType, symbols: symbols, types: types, nameResolver: { interner.resolve($0) })
        #expect(encoded.contains("Meter"))
    }

    @Test
    func testMangledSignatureForFunctionWithValueClassParam() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let meterSym = symbols.define(
            kind: .class,
            name: interner.intern("Meter"),
            fqName: [interner.intern("Meter")],
            declSite: nil,
            visibility: .public,
            flags: [.valueType]
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setValueClassUnderlyingType(intType, for: meterSym)
        let meterType = types.make(.classType(ClassType(classSymbol: meterSym, args: [], nullability: .nonNull)))

        let fnSym = symbols.define(
            kind: .function,
            name: interner.intern("measure"),
            fqName: [interner.intern("measure")],
            declSite: nil,
            visibility: .public
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [meterType], returnType: intType),
            for: fnSym
        )

        let sig = try mangler.mangledSignature(
            for: #require(symbols.symbol(fnSym)),
            symbols: symbols,
            types: types,
            nameResolver: { interner.resolve($0) }
        )
        #expect(sig.contains("VC<I>"), "Mangled signature should contain VC<underlying> for value class param")
    }

    @Test
    func testMangledSignatureForFunctionWithoutSignatureReturnsUnderscore() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("noSig"),
            fqName: [interner.intern("noSig")],
            declSite: nil,
            visibility: .public
        )

        let sig = try mangler.mangledSignature(
            for: #require(symbols.symbol(sym)),
            symbols: symbols,
            types: types
        )
        #expect(sig == "_")
    }

    @Test
    func testMangleChangesWithSignature() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let id = symbols.define(
            kind: .function,
            name: interner.intern("same"),
            fqName: [interner.intern("same")],
            declSite: nil,
            visibility: .public
        )
        let symbol = try #require(symbols.symbol(id))
        let first = mangler.mangle(
            moduleName: "M", symbol: symbol, signature: "F0<I>",
            nameResolver: { interner.resolve($0) }
        )
        let second = mangler.mangle(
            moduleName: "M", symbol: symbol, signature: "F0<J>",
            nameResolver: { interner.resolve($0) }
        )
        #expect(first != second)
    }
}
#endif
