@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct PackedConstructorCallByLoweringTests {
    @Test(arguments: ["Int", "String", "Double"])
    func reflectionConstructorHasSeparatePackedAllocatingWrapper(element: String) throws {
        let ctx = try kirContext(from: """
        class Packed(vararg values: \(element)) { val count = values.size }
        fun probe() {
            val reference: (\(element)) -> Packed = ::Packed
            val reflected = ::Packed
        }
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let functions = findAllKIRFunctions(in: module)
        // The scalar-typed `reference` is a signature-adapted reference and so
        // no KCallable (#12234); the packed reflection wrapper comes from the
        // plain `reflected` KFunction, the scalar wrapper from `reference`.
        let packed = try #require(functions.first {
            ctx.interner.resolve($0.name).hasPrefix("kk_reflect_constructor_packed_")
        })
        try #require(packed.params.count == 1)
        let expectedName = element == "String" ? "kotlin.Array" : "kotlin.\(element)Array"
        #expect(className(packed.params[0].type, sema: sema, interner: ctx.interner) == expectedName)
        let scalarType = element == "Int" ? sema.types.intType
            : element == "Double" ? sema.types.doubleType : sema.types.stringType
        let ordinary = try #require(functions.first { function in
            function.symbol != packed.symbol && function.params.count == 1
                && function.params[0].type == scalarType
                && extractCallees(from: function.body, interner: ctx.interner).contains("kk_object_new")
        }, "The ordinary callable-reference wrapper must retain its scalar ABI")
        #expect(ordinary.params[0].type != packed.params[0].type)
        _ = try #require(functions.first { function in
            ctx.interner.resolve(function.name).hasPrefix("kk_reflect_invoke_")
                && function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == packed.symbol
                }
        })
    }

    @Test(arguments: ["String", "Double"])
    func optionalConstructorCloneKeepsPackedStorageAndDefaultMask(element: String) throws {
        let defaultValue = element == "String" ? "arrayOf(\"default\")" : "doubleArrayOf(1.5)"
        let ctx = try kirContext(from: """
        class OptionalPacked(vararg values: \(element) = \(defaultValue)) { val count = values.size }
        fun probe() { val reference = ::OptionalPacked }
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let functions = findAllKIRFunctions(in: module)
        let packed = try #require(functions.first {
            ctx.interner.resolve($0.name).hasPrefix("kk_reflect_constructor_packed_")
        })
        let clone = try #require(functions.first {
            let name = ctx.interner.resolve($0.name)
            return name.hasPrefix("kk_reflect_invoke_") && name.hasSuffix("_constructor")
                && $0.params.first?.symbol == packed.params.first?.symbol
                && extractCallees(from: $0.body, interner: ctx.interner).contains("OptionalPacked$default")
        })
        try #require(clone.params.count == 2)
        #expect(className(clone.params[0].type, sema: sema, interner: ctx.interner)
            == (element == "String" ? "kotlin.Array" : "kotlin.DoubleArray"))
        #expect(clone.params[1].type == sema.types.intType)
        let stub = try #require(functions.first { ctx.interner.resolve($0.name) == "OptionalPacked$default" })
        // `$default` mask words are Long since #11056.
        #expect(stub.params.last?.type == sema.types.longType)
        #expect(className(stub.params[1].type, sema: sema, interner: ctx.interner)
            == (element == "String" ? "kotlin.Array" : "kotlin.DoubleArray"))
    }

    @Test
    func ordinaryOptionalVarargUsesDefaultMaskWithArrayStorage() throws {
        let ctx = try kirContext(from: """
        fun defaults(vararg values: Double = doubleArrayOf(1.5)) = values.size
        fun probe() = defaults()
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let probe = try findKIRFunction(named: "probe", in: module, interner: ctx.interner)
        let arguments = try #require(probe.body.compactMap { instruction -> [KIRExprID]? in
            if case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
               ctx.interner.resolve(callee) == "defaults$default" { return arguments }
            return nil
        }.first)
        try #require(arguments.count == 2)
        #expect(className(try #require(module.arena.exprType(arguments[0])), sema: sema, interner: ctx.interner) == "kotlin.DoubleArray")
        #expect(module.arena.expr(arguments[1]) == .intLiteral(1))
    }

    @Test(arguments: ["listOf(\"wrong\")", "arrayOf(1)"])
    func referenceVarargDefaultRejectsListAndWrongElement(defaultExpression: String) throws {
        let ctx = try semaContext(from: """
        fun invalid(vararg values: String = \(defaultExpression)) = values.size
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "A vararg declaration default must be its source array type")
    }

    @Test
    func tailrecOptionalReferenceDefaultUsesPackedTemporary() throws {
        let ctx = try kirContext(from: """
        tailrec fun repeat(n: Int, vararg values: String = arrayOf("default")): Int =
            if (n == 0) values.size else repeat(n - 1)
        fun probe() = repeat(1)
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let repeatFunction = try findKIRFunction(named: "repeat", in: module, interner: ctx.interner)
        let arguments = try #require(repeatFunction.body.compactMap { instruction -> [KIRExprID]? in
            if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
               symbol == repeatFunction.symbol { return arguments }
            return nil
        }.first)
        try #require(arguments.count == 2)
        #expect(className(try #require(module.arena.exprType(arguments[1])), sema: sema, interner: ctx.interner) == "kotlin.Array")
        let callees = extractCallees(from: repeatFunction.body, interner: ctx.interner)
        #expect(!callees.contains("repeat$default"))
    }

    @Test
    func referenceBodyAndConstructorPropertyKeepThePackedArray() throws {
        let ctx = try kirContext(from: """
        class Words(vararg val words: String)
        open class BaseWords { open fun pack(vararg words: String): Array<out String> = words }
        class DerivedWords : BaseWords() { override fun pack(vararg words: String): Array<out String> = words }
        fun virtualProbe(base: BaseWords) { val whole: (Array<out String>) -> Array<out String> = base::pack; val scalar: (String) -> Array<out String> = base::pack }
        fun words(vararg values: String): Array<out String> = values
        fun probe() { val function: (Array<out String>) -> Array<out String> = ::words; val constructor: (Array<out String>) -> Words = ::Words }
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let words = try findKIRFunction(named: "words", in: module, interner: ctx.interner)
        #expect(className(words.params[0].type, sema: sema, interner: ctx.interner) == "kotlin.Array")
        let thunks = findAllKIRFunctions(in: module).filter { function in
            sema.symbols.symbol(function.symbol)?.fqName.first.map(ctx.interner.resolve)?.hasPrefix("kk_function_virtual_thunk_") == true
        }
        try #require(!thunks.isEmpty)
        for thunk in thunks {
            #expect(thunk.params.count == 2)
            #expect(className(thunk.params[1].type, sema: sema, interner: ctx.interner) == "kotlin.Array")
        }
    }

    @Test
    func nonVarargReifiedClassAndComponentSlotsAreIndependent() throws {
        let ctx = try kirContext(from: """
        inline fun <reified T> token(value: T): String = T::class.simpleName ?: "?"
        inline fun <reified T> defaults(value: T? = null): Array<T> = emptyArray<T>()
        inline fun <reified A, reified B> ordered(supplier: () -> Array<B> = { emptyArray<B>() }): Pair<Array<A>, Array<B>> = Pair(emptyArray<A>(), supplier())
        fun probe() = token<String>("x")
        fun pairProbe() = ordered<String, Array<String>>()
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let token = try findKIRFunction(named: "token", in: module, interner: ctx.interner)
        try #require(token.params.count == 3)
        let sema = try #require(ctx.sema)
        let signature = try #require(sema.symbols.functionSignature(for: token.symbol))
        let typeParameter = try #require(signature.typeParameterSymbols.first)
        #expect(token.params[1].symbol == SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typeParameter))
        #expect(token.params[2].symbol == SyntheticSymbolScheme.reifiedKTypeSymbol(for: typeParameter))
        let defaults = try findKIRFunction(named: "defaults$default", in: module, interner: ctx.interner)
        #expect(defaults.params.count == 4, "value/class/component/default-mask slots")
        let probe = try findKIRFunction(named: "probe", in: module, interner: ctx.interner)
        let arguments = try #require(probe.body.compactMap { instruction -> [KIRExprID]? in
            if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction, symbol == token.symbol { return arguments }
            return nil
        }.first)
        #expect(arguments.count == 3)
        let ordered = try findKIRFunction(named: "ordered", in: module, interner: ctx.interner)
        let orderedSignature = try #require(sema.symbols.functionSignature(for: ordered.symbol))
        try #require(orderedSignature.typeParameterSymbols.count == 2)
        let hiddenSymbols = orderedSignature.typeParameterSymbols.flatMap { parameter in
            [SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: parameter), SyntheticSymbolScheme.reifiedKTypeSymbol(for: parameter)]
        }
        #expect(ordered.params.count == 5, "closure plus class/component pairs for A and B")
        #expect(Array(ordered.params.suffix(4)).map(\.symbol) == hiddenSymbols, "ordered class-A/component-A/class-B/component-B slots")
        #expect(ordered.params.suffix(4).allSatisfy { $0.type == sema.types.intType })
        let orderedStub = try findKIRFunction(named: "ordered$default", in: module, interner: ctx.interner)
        #expect(orderedStub.params.count == 6, "closure/four hidden words/default mask")
        #expect(orderedStub.params.last?.type == sema.types.longType, "Long default mask (#11056)")
    }

    @Test
    func capturedReifiedDescriptorUsesOneRootedPairAndTwoDecodedSlots() throws {
        let ctx = try kirContext(from: """
        inline fun <reified T> capture(): Array<T> { val supplier = { emptyArray<T>() }; return supplier() }
        inline fun <reified T> defaultCapture(value: Array<T> = run { val supplier = { emptyArray<T>() }; supplier() }): Array<T> = value
        inline fun <reified T> defaultSupplier(supplier: () -> Array<T> = { emptyArray<T>() }): Array<T> = supplier()
        fun probe() = capture<Array<String>>()
        fun defaultProbe() = defaultCapture<Array<String>>()
        fun supplierProbe() = defaultSupplier<Array<String>>()
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let capture = try findKIRFunction(named: "capture", in: module, interner: ctx.interner)
        #expect(capture.params.count == 2, "class/component hidden slots")
        let defaultStub = try findKIRFunction(named: "defaultCapture$default", in: module, interner: ctx.interner)
        #expect(defaultStub.params.count == 4, "array/class/component/mask")
        let supplierStub = try findKIRFunction(named: "defaultSupplier$default", in: module, interner: ctx.interner)
        #expect(supplierStub.params.count == 4, "closure/class/component/mask")
        let lambdas = findAllKIRFunctions(in: module).filter {
            extractCallees(from: $0.body, interner: ctx.interner).contains("__kk_pair_first")
        }
        try #require(!lambdas.isEmpty)
        for lambda in lambdas {
            #expect(lambda.params.count == 1, "one rooted pair capture, no extra hidden receiver/member slot")
        }
    }

    @Test
    func genericCallableArrayAndScalarShapesStayDistinct() throws {
        let ctx = try kirContext(from: """
        fun <T> identity(vararg values: T): Array<out T> = values
        fun nestedIdentity(vararg values: Array<String>): Array<out Array<String>> = values
        fun passthrough(values: Array<out String>): Array<out String> = values
        fun passthroughProbe(values: Array<out String>): Array<out String> = passthrough(values)
        fun probe() {
            val whole: (Array<out String>) -> Array<out String> = ::identity
            val scalar: (String) -> Array<out String> = ::identity
            val scalarInt: (Int) -> Array<out Int> = ::identity
            val scalarNullable: (String?) -> Array<out String?> = ::identity
            val nestedWhole: (Array<out Array<String>>) -> Array<out Array<String>> = ::nestedIdentity
        }
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let identity = try findKIRFunction(named: "identity", in: module, interner: ctx.interner)
        let nested = try findKIRFunction(named: "nestedIdentity", in: module, interner: ctx.interner)
        let wrappers = findAllKIRFunctions(in: module).filter { function in
            function.symbol != identity.symbol && function.body.contains { instruction in
                if case let .call(symbol, _, _, _, _, _, _, _) = instruction { return symbol == identity.symbol || symbol == nested.symbol }
                return false
            }
        }
        let sema = try #require(ctx.sema)
        let stringToken = RuntimeTypeCheckToken.encode(type: sema.types.stringType, sema: sema, interner: ctx.interner)
        let stringComponents = wrappers.flatMap(\.body).filter { instruction in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "__kk_array_component_type",
                  let classifier = arguments.first else { return false }
            return module.arena.expr(classifier) == .intLiteral(stringToken)
        }
        #expect(stringComponents.count >= 2, "String and nullable String use the specialized erased reference component")
        let intToken = RuntimeTypeCheckToken.encode(type: sema.types.intType, sema: sema, interner: ctx.interner)
        let intComponents = wrappers.flatMap(\.body).filter { instruction in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "__kk_array_component_type",
                  let classifier = arguments.first else { return false }
            return module.arena.expr(classifier) == .intLiteral(intToken)
        }
        #expect(!intComponents.isEmpty, "specializing T to Int keeps reference storage with boxed Integer component")
    }

    @Test(arguments: [false, true])
    func arrayContextDoesNotRetryAFailedPackedMatchAsScalar(generic: Bool) throws {
        let declaration = generic
            ? "fun <T> identity(vararg values: T): Array<out T> = values"
            : "fun identity(vararg values: Array<String>): Array<out Array<String>> = values"
        let ctx = try semaContext(from: """
        \(declaration)
        fun probe() { val invalid: (Array<String>) -> Array<out Array<String>> = ::identity }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Kotlin2.3.10 rejects generic and concrete Array-shaped scalar callable references")
    }


    @Test(arguments: ["direct", "nested", "mutual", "deep", "valid", "reified"])
    func cyclicComponentMetadataTerminatesWithoutInventingAClassifier(shape: String) {
        // Exercise the lowering boundary directly, independent of whether a
        // source parser or a library metadata importer admits these bounds.
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let sema = SemaModule(symbols: symbols, types: types, bindings: BindingTable(),
                              diagnostics: DiagnosticEngine(), interner: interner)
        let arraySymbol = symbols.define(kind: .class, name: interner.intern("Array"),
            fqName: [interner.intern("kotlin"), interner.intern("Array")],
            declSite: nil, visibility: .public)
        func array(_ element: TypeID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: arraySymbol,
                args: [.out(element)], nullability: .nonNull)))
        }
        func parameter(_ name: String) -> (SymbolID, TypeID) {
            let symbol = symbols.define(kind: .typeParameter, name: interner.intern(name),
                fqName: [interner.intern(name)], declSite: nil, visibility: .public,
                flags: shape == "reified" ? .reifiedTypeParameter : [])
            return (symbol, types.make(.typeParam(TypeParamType(symbol: symbol, nullability: .nonNull))))
        }
        let (tSymbol, t) = parameter("T")
        let input: TypeID
        switch shape {
        case "direct":
            symbols.setTypeParameterUpperBounds([t], for: tSymbol)
            input = t
        case "nested", "reified":
            symbols.setTypeParameterUpperBounds([array(t)], for: tSymbol)
            input = t
        case "mutual":
            let (uSymbol, u) = parameter("U")
            symbols.setTypeParameterUpperBounds([array(u)], for: tSymbol)
            symbols.setTypeParameterUpperBounds([array(t)], for: uSymbol)
            input = t
        case "deep":
            var nested = types.stringType
            for _ in 0..<80 { nested = array(nested) }
            input = nested
        default:
            input = array(array(types.stringType))
        }
        let arena = KIRArena()
        var instructions: [KIRInstruction] = []
        let result = runtimeArrayComponentTypeExpr(for: input, useReifiedToken: shape == "reified",
            sema: sema, arena: arena, interner: interner, instructions: &instructions)
        let descriptorCalls = extractCallees(from: instructions, interner: interner)
            .filter { $0 == "__kk_array_component_type" }
        if shape == "reified" {
            let ktypeSlot = SyntheticSymbolScheme.reifiedKTypeSymbol(for: tSymbol)
            #expect(descriptorCalls.isEmpty)
            // KUU-4022: the slot carries the substituted KType, so the
            // descriptor is derived from it at runtime instead of erasing
            // the parameter's bounds here.
            #expect(instructions.count == 2)
            guard instructions.count == 2,
                  case let .constValue(constResult, .symbolRef(constSymbol)) = instructions[0],
                  case let .call(_, callee, callArguments, callResult, _, _, _, _) = instructions[1]
            else { Issue.record("expected symbolRef + __kk_ktype_component_descriptor call"); return }
            #expect(constResult != result)
            #expect(constSymbol == ktypeSlot)
            #expect(interner.resolve(callee) == "__kk_ktype_component_descriptor")
            #expect(callArguments == [constResult])
            #expect(callResult == result)
        } else if shape == "valid" {
            #expect(arena.expr(result) != .intLiteral(0))
            #expect(descriptorCalls.count == 3, "valid nested components still use each concrete classifier")
        } else {
            #expect(arena.expr(result) == .intLiteral(0))
            #expect(descriptorCalls.isEmpty, "unknown metadata must not manufacture an Any descriptor")
            #expect(instructions.count == 1, "failure propagates directly through every parent")
        }
    }

    private func className(_ type: TypeID, sema: SemaModule, interner: StringInterner) -> String? {
        guard case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(type)),
              let symbol = sema.symbols.symbol(classType.classSymbol) else { return nil }
        return symbol.fqName.map(interner.resolve).joined(separator: ".")
    }
}
