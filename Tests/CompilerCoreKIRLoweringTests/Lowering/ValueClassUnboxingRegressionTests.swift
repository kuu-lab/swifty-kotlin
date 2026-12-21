#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ValueClassUnboxingTests {

    @Test
    func testValueModifierSetsValueTypeFlag() throws {
        let source = """
        value class Meter(val amount: Int)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let meterSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .class && symbol.name == interner.intern("Meter")
        }))
        #expect(meterSymbol.flags.contains(.valueType), "value class should have valueType flag")
    }

    @Test
    func testValueClassRecordsUnderlyingType() throws {
        let source = """
        value class Meter(val amount: Int)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let meterSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .class && symbol.name == interner.intern("Meter")
        }))
        let underlyingType = sema.symbols.valueClassUnderlyingType(for: meterSymbol.id)
        #expect(underlyingType != nil, "value class should have an underlying type recorded")

        if let underlyingType {
            let kind = sema.types.kind(of: underlyingType)
            if case .primitive(.int, .nonNull) = kind {
            } else {
                Issue.record("Expected underlying type to be Int, got \(kind)")
            }
        }
    }

    @Test
    func testJvmInlineValueClassSetsValueTypeFlag() throws {
        let source = """
        @JvmInline
        value class UserId(val raw: Int)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let userIdSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .class && symbol.name == interner.intern("UserId")
        }))
        #expect(userIdSymbol.flags.contains(.valueType), "@JvmInline value class should have valueType flag")

        let underlyingType = sema.symbols.valueClassUnderlyingType(for: userIdSymbol.id)
        #expect(underlyingType != nil, "@JvmInline value class should record an underlying type")
    }

    @Test
    func testInlineClassSetsValueTypeFlag() throws {
        let source = """
        inline class LegacyCount(val raw: Int)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        let legacyCountSymbol = try #require(sema.symbols.allSymbols().first(where: { symbol in
            symbol.kind == .class && symbol.name == interner.intern("LegacyCount")
        }))
        #expect(legacyCountSymbol.flags.contains(.valueType), "inline class should have valueType flag")
        #expect(!legacyCountSymbol.flags.contains(.inlineFunction), "inline class should not be marked as inline function")

        let underlyingType = sema.symbols.valueClassUnderlyingType(for: legacyCountSymbol.id)
        #expect(underlyingType != nil, "inline class should record an underlying type")
    }

    @Test
    func testValueClassConstructorRewrittenToCopy() throws {
        let source = """
        value class Meter(val amount: Int)

        fun create(): Int {
            val m = Meter(42)
            return m.amount
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)

        #expect(
            module.executedLowerings.contains("ValueClassUnboxing"),
            "ValueClassUnboxing pass should have been recorded"
        )

        let interner = ctx.interner
        let kk_object_new = LoweringTestRuntime.callee("object_new", interner: interner)
        var hasValueClassConstructorCall = false
        var hasValueClassAlloc = false
        for function in findAllKIRFunctions(in: module) {
            for instruction in function.body {
                switch instruction {
                case let .call(symbol, callee, _, result, _, _, _, _):
                    if let symbol,
                       let sym = ctx.sema?.symbols.symbol(symbol),
                       sym.kind == .constructor,
                       sym.flags.contains(.valueType) || {
                           guard let parentID = ctx.sema?.symbols.parentSymbol(for: symbol),
                                 let parentSym = ctx.sema?.symbols.symbol(parentID)
                           else { return false }
                           return parentSym.flags.contains(.valueType)
                       }()
                    {
                        hasValueClassConstructorCall = true
                    }
                    if callee == kk_object_new,
                       let result,
                       let resultType = module.arena.exprType(result),
                       case let .classType(classType) = ctx.sema?.types.kind(of: resultType),
                       let sym = ctx.sema?.symbols.symbol(classType.classSymbol),
                       sym.flags.contains(.valueType)
                    {
                        hasValueClassAlloc = true
                    }
                default:
                    break
                }
            }
        }

        #expect(
            !hasValueClassConstructorCall,
            "Value class constructor call should be rewritten by ValueClassUnboxingPass"
        )
        #expect(
            !hasValueClassAlloc,
            "The object allocation for a value class should be eliminated by unboxing"
        )
    }

    @Test
    func testValueClassPropertyAccessRewrittenToCopy() throws {
        let source = """
        value class Meter(val amount: Int)

        fun getAmount(m: Meter): Int = m.amount
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let interner = ctx.interner
        let kk_array_get_inbounds = LoweringTestRuntime.callee("array_get_inbounds", interner: interner)

        var hasArrayGetOnValueClass = false
        for function in findAllKIRFunctions(in: module) {
            for instruction in function.body {
                if case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                   callee == kk_array_get_inbounds,
                   arguments.count == 2
                {
                    if let receiverType = module.arena.exprType(arguments[0]),
                       case let .classType(classType) = ctx.sema?.types.kind(of: receiverType),
                       let sym = ctx.sema?.symbols.symbol(classType.classSymbol),
                       sym.flags.contains(.valueType)
                    {
                        hasArrayGetOnValueClass = true
                    }
                }
            }
        }

        #expect(
            !hasArrayGetOnValueClass,
            "The inbounds array read on a value class should be rewritten to copy"
        )
    }

    @Test
    func testNonValueClassNotAffected() throws {
        let source = """
        class Box(val value: Int)

        fun create(): Int {
            val b = Box(42)
            return b.value
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let interner = ctx.interner
        let kk_object_new = LoweringTestRuntime.callee("object_new", interner: interner)

        var hasObjectNew = false
        for function in findAllKIRFunctions(in: module) {
            for instruction in function.body {
                if case let .call(_, callee, _, _, _, _, _, _) = instruction,
                   callee == kk_object_new
                {
                    hasObjectNew = true
                }
            }
        }

        #expect(
            hasObjectNew,
            "Regular class should still use kk_object_new for allocation"
        )
    }

    @Test
    func testValueClassMultipleParamsEmitsDiagnostic() throws {
        let source = """
        value class Bad(val x: Int, val y: Int)
        """
        let ctx = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-0070", containing: "exactly one primary constructor parameter")],
            includeStdlib: true
        )

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.contains(where: { $0.message.contains("exactly one primary constructor parameter") }),
            "Expected diagnostic about single constructor parameter for value class"
        )
    }

    @Test
    func testValueClassSecondaryConstructorLowersOnNative() throws {
        let source = """
        @JvmInline value class Value(val x: Int) {
            constructor(s: String) : this(s.length)
        }

        fun main() {
            Value("abc").x
        }
        """
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToLowering(ctx)

        #expect(
            !ctx.diagnostics.diagnostics.contains(where: { $0.code == "KSWIFTK-SEMA-0071" }),
            "A legal value-class secondary constructor should be accepted on native"
        )
        #expect(
            !ctx.diagnostics.diagnostics.contains(where: { $0.severity == .error && $0.message.contains("KIR verifier") }),
            "A legal value-class secondary constructor should produce valid KIR"
        )
    }
}

@Suite
struct ValueClassUnboxingInitSideEffectTests {
    private func hasLiveValueClassConstructorCall(
        in module: KIRModule,
        ctx: CompilationContext
    ) throws -> Bool {
        let sema = try #require(ctx.sema)
        var stubToCtor: [SymbolID: SymbolID] = [:]
        for sym in sema.symbols.allSymbols() where sym.kind == .constructor {
            stubToCtor[SyntheticSymbolScheme.defaultStubSymbol(for: sym.id)] = sym.id
        }
        for function in findAllKIRFunctions(in: module) {
            for instruction in function.body {
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction,
                      let symbol
                else { continue }
                let ctorSymbol = stubToCtor[symbol] ?? symbol
                guard let sym = sema.symbols.symbol(ctorSymbol),
                      sym.kind == .constructor,
                      let parentID = sema.symbols.parentSymbol(for: ctorSymbol),
                      let parentSym = sema.symbols.symbol(parentID),
                      parentSym.flags.contains(.valueType)
                else { continue }
                return true
            }
        }
        return false
    }

    @Test
    func testInitBlockConstructorCallSurvivesUnboxing() throws {
        let source = """
        var count = 0
        value class Meter(val amount: Int) {
            init { count += amount }
        }

        fun create(): Int {
            val m = Meter(42)
            return m.amount
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        #expect(
            module.executedLowerings.contains("ValueClassUnboxing"),
            "ValueClassUnboxing pass should have been recorded"
        )
        #expect(
            try hasLiveValueClassConstructorCall(in: module, ctx: ctx),
            "constructor with an init block must keep its call so side effects run"
        )
    }

    @Test
    func testTrivialConstructorStillElided() throws {
        let source = """
        value class Meter(val amount: Int)

        fun create(): Int {
            val m = Meter(42)
            return m.amount
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        #expect(
            try !hasLiveValueClassConstructorCall(in: module, ctx: ctx),
            "field-only constructor should still be rewritten to a copy"
        )
    }

    @Test
    func testDefaultArgumentConstructionDoesNotDangle() throws {
        let source = """
        var count = 0
        value class Meter(val amount: Int = 5) {
            init { count += amount }
        }

        fun create(): Int {
            val m = Meter()
            return m.amount
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        let kirErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.message.contains("KIR verifier")
        }
        #expect(
            kirErrors.isEmpty,
            "default-arg value-class construction must not leave undefined reads: \(kirErrors.map(\.message))"
        )
        let module = try #require(ctx.kir)
        #expect(
            try hasLiveValueClassConstructorCall(in: module, ctx: ctx),
            "default-arg construction must keep the $default call"
        )
    }

    @Test
    func testSecondaryConstructorCollectionDelegationReadsUnderlyingField() throws {
        let source = """
        value class IC(val value: List<String>) {
            constructor(value: String) : this(listOf(value))
        }

        fun create(): String? = IC("abc").value.singleOrNull()
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let interner = ctx.interner
        let arrayGet = interner.intern("kk_array_get_inbounds")

        let icSymbol = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && $0.name == interner.intern("IC")
        })
        let fieldOffsets = sema.symbols.nominalLayout(for: icSymbol.id)?.fieldOffsets ?? [:]
        let expectedOffset = try #require(
            fieldOffsets.values.sorted().first,
            "IC should have its single underlying field laid out"
        )

        var readOffsets: [Int64] = []
        for function in findAllKIRFunctions(in: module)
            where interner.resolve(function.name) == "create"
        {
            var literalByExpr: [KIRExprID: Int64] = [:]
            for instruction in function.body {
                if case let .constValue(result, value) = instruction,
                   case let .intLiteral(literal) = value
                {
                    literalByExpr[result] = literal
                }
            }
            for instruction in function.body {
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      callee == arrayGet, arguments.count == 2,
                      let offset = literalByExpr[arguments[1]]
                else { continue }
                readOffsets.append(offset)
            }
        }

        #expect(
            !readOffsets.isEmpty,
            "secondary-ctor construction must read the payload back out of the box"
        )
        #expect(
            !readOffsets.contains(0),
            "the extraction must not read the object header as the payload (KUU-3830)"
        )
        #expect(
            readOffsets.contains(Int64(expectedOffset)),
            "the extraction must read the real underlying field offset \(expectedOffset), got \(readOffsets)"
        )
    }
}
#endif
