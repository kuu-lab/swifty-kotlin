@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct PrimitiveBitFunctionTypeTests {

    @Test func floatingFromBitsUsesCompanionDeclarations() throws {
        let ctx = try semaContext(from: """
        fun single(bits: Int): Float = Float.fromBits(bits = bits)
        fun double(bits: Long): Double = Double.Companion.fromBits(bits = bits)
        fun legacy(bits: Int): Float = fromBits(bits = bits)
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let sourceFile = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath(0)))
        let overloads = sema.bindings.callBindings.compactMap { expression, binding -> FunctionSignature? in
            guard ast.arena.exprRange(expression)?.start.file == sourceFile,
                  sema.symbols.symbol(binding.chosenCallee)?.fqName == ["kotlin", "fromBits"].map(ctx.interner.intern)
            else { return nil }
            return sema.symbols.functionSignature(for: binding.chosenCallee)
        }
        #expect(overloads.filter { $0.receiverType != nil }.count == 2)
        #expect(overloads.filter { $0.receiverType == nil }.count == 1)
    }

    @Test func floatingFromBitsRejectsUnknownArgumentLabels() throws {
        let ctx = try semaContext(from: """
        fun invalid(): Float = Float.fromBits(wrong = 1065353216)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

    private static let sources: [String] = [
        """
        package sample0
        fun probe(value: Long): Long {
            val takenHighest: Long = value.takeHighestOneBit()
            val takenLowest: Long = value.takeLowestOneBit()
            val bitCount: Int = value.countOneBits()
            return takenHighest + takenLowest + bitCount.toLong()
        }
        """,
        """
        package sample1
        fun probe(value: Long, scale: Double): Long {
            var accumulated = value
            accumulated -= 1L
            accumulated += 2L
            accumulated *= 3L
            var scaled = scale
            scaled /= 2.0
            return (accumulated and 0xFFL) + scaled.toLong()
        }
        """
    ]

    @Test
    func charArithmeticUsesTypedPrimitiveDeclarations() throws {
        for (name, operand, result) in [("plus", "Int", "Char"), ("minus", "Int", "Char"), ("minus", "Char", "Int")] {
            let context = try semaContext(from: """
            fun Char.probe(rhs: \(operand)): \(result) = \(name)(other = rhs)
            """, includeStdlib: false)
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let call = try #require(nameRefCallExprID(named: name, in: ast, interner: context.interner))
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(callee))
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "Char", name])
            #expect(symbol.flags.contains(.operatorFunction))
            #expect(signature.parameterTypes == [operand == "Int" ? sema.types.intType : sema.types.charType])
            #expect(signature.returnType == (result == "Int" ? sema.types.intType : sema.types.charType))
        }
    }

    @Test(arguments: [
        ("Byte", "Short", "Int"), ("Short", "Float", "Float"), ("Int", "Long", "Long"),
        ("Long", "Float", "Float"), ("Float", "Double", "Double"), ("Double", "Byte", "Double"),
    ])
    func signedArithmeticOperatorsSelectPromotedPrimitiveMembers(receiver: String, operand: String, result: String) throws {
        for operatorName in ["plus", "minus", "times", "div", "rem"] {
            let context = try semaContext(from: """
            fun \(receiver).probe(rhs: \(operand)): \(result) = \(operatorName)(other = rhs)
            """, includeStdlib: false)
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let call = try #require(nameRefCallExprID(named: operatorName, in: ast, interner: context.interner))
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", receiver, operatorName])
            #expect(symbol.flags.contains(.operatorFunction))
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            #expect(signature.canThrow == ((operatorName == "div" || operatorName == "rem") && (result == "Int" || result == "Long")))
        }
    }

    @Test(arguments: [
        ("UByte", "UInt", "UInt"), ("UShort", "ULong", "ULong"),
        ("UInt", "UShort", "UInt"), ("ULong", "UByte", "ULong"),
        ("UByte", "Nothing", "UInt"), ("ULong", "Nothing", "ULong"),
    ])
    func unsignedArithmeticOperatorsSelectTypedPrimitiveMembers(receiver: String, operand: String, result: String) throws {
        for operation in ["plus", "minus", "times", "div", "rem"] {
            let context = try semaContext(from: """
            fun \(receiver).probe(rhs: \(operand)): \(result) = \(operation)(other = rhs)
            """, includeStdlib: false)
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let call = try #require(nameRefCallExprID(named: operation, in: ast, interner: context.interner))
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(callee))
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            let types = [
                "UByte": sema.types.ubyteType, "UShort": sema.types.ushortType,
                "UInt": sema.types.uintType, "ULong": sema.types.ulongType,
            ]
            let expectedParameter = try #require(types[operand == "Nothing" ? "UInt" : operand])
            let expectedResult = try #require(types[result])
            #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", receiver, operation])
            #expect(symbol.flags.contains(.operatorFunction))
            #expect(signature.canThrow == (operation == "div" || operation == "rem"))
            #expect(signature.parameterTypes == [expectedParameter])
            #expect(signature.returnType == expectedResult)
        }
    }

    @Test(arguments: [
        ("UByte", "UShort", "UInt", "ULong"),
        ("Byte", "Short", "Int", "Long"),
    ])
    func bottomTypedArgumentUsesOrdinaryIntegerOverloadSpecificity(
        smallest: String, narrower: String, preferred: String, widest: String
    ) throws {
        let context = try semaContext(from: """
        fun choose(value: \(smallest)): \(smallest) = value
        fun choose(value: \(narrower)): \(narrower) = value
        fun choose(value: \(preferred)): \(preferred) = value
        fun choose(value: \(widest)): \(widest) = value
        fun probe(bottom: Nothing): \(preferred) = choose(value = bottom)
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let call = try #require(nameRefCallExprID(named: "choose", in: ast, interner: context.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let signature = try #require(sema.symbols.functionSignature(for: callee))
        let expected = preferred == "Int" ? sema.types.intType : sema.types.uintType
        #expect(signature.parameterTypes == [expected])
    }

    @Test
    func nullableBottomUsesUnsignedSpecificityOnlyAmongApplicableOverloads() throws {
        let context = try semaContext(from: """
        fun choose(value: UByte?): UByte? = value
        fun choose(value: UShort?): UShort? = value
        fun choose(value: UInt?): UInt? = value
        fun choose(value: ULong?): ULong? = value
        fun nullableUInt(value: UInt?): UInt? = value
        fun nullableUInt(value: ULong): ULong = value
        fun nullableULong(value: UInt): UInt = value
        fun nullableULong(value: ULong?): ULong? = value

        fun typed(bottom: Nothing?): UInt? = choose(bottom)
        fun literal(): UInt? = choose(null)
        fun mixedNullableUInt(bottom: Nothing?): UInt? = nullableUInt(bottom)
        fun mixedNullableULong(): ULong? = nullableULong(null)
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
    }

    @Test
    func bottomTypedArgumentUsesOrdinaryFloatingOverloadSpecificity() throws {
        let context = try semaContext(from: """
        fun choose(value: Float): String = "float"
        fun choose(value: Double): Int = 2
        fun chooseNullable(value: Float?): String = "float"
        fun chooseNullable(value: Double?): Int = 2
        fun nullableDouble(value: Float): String = "float"
        fun nullableDouble(value: Double?): Int = 2
        fun nullableFloat(value: Float?): String = "float"
        fun nullableFloat(value: Double): Int = 2
        fun Float.ext(value: Float): String = "float"
        fun Float.ext(value: Double): Int = 2
        fun typed(value: Float): String = "float"
        fun typed(value: Double): Int = 2
        fun two(value: Float, count: Int): String = "float"
        fun two(value: Double, count: Int): Int = 2

        fun ordinary(bottom: Nothing): Int = choose(bottom)
        fun named(bottom: Nothing): Int = choose(value = bottom)
        fun inferred(bottom: Nothing) {
            val selected = choose(bottom)
            val proof: Int = selected
        }
        fun nullable(bottom: Nothing?): Int = chooseNullable(bottom)
        fun literal(): Int = chooseNullable(null)
        fun nullableWinner(bottom: Nothing): Int = nullableDouble(bottom)
        fun nullableAlternate(bottom: Nothing?): String = nullableFloat(bottom)
        fun direct(receiver: Float, bottom: Nothing): Int = receiver.ext(bottom)
        fun safe(receiver: Float?, bottom: Nothing): Int? = receiver?.ext(bottom)
        fun explicitFloat(): String = typed(1.0f)
        fun explicitDouble(): Int = typed(1.0)
        fun twoFloat(): String = two(1.0f, 1)
        fun twoDouble(): Int = two(1.0, 1)
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let float = sema.types.floatType
        let double = sema.types.doubleType
        let nullableFloat = sema.types.makeNullable(float)
        let nullableDouble = sema.types.makeNullable(double)
        let expected: [String: [TypeID]] = [
            "choose": [double, double, double],
            "chooseNullable": [nullableDouble, nullableDouble],
            "nullableDouble": [nullableDouble], "nullableFloat": [nullableFloat],
            "ext": [double, double], "typed": [float, double],
            "two": [float, double],
        ]
        var selected: [String: [TypeID]] = [:]
        for binding in sema.bindings.callBindings.values {
            guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { continue }
            let name = context.interner.resolve(symbol.name)
            guard expected[name] != nil else { continue }
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameter = try #require(signature.parameterTypes.first)
            selected[name, default: []].append(parameter)
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        }
        for (name, parameters) in expected {
            #expect(selected[name]?.sorted { $0.rawValue < $1.rawValue } == parameters.sorted { $0.rawValue < $1.rawValue })
        }
    }

    @Test
    func floatingBottomSpecificityDoesNotCrossNumericFamiliesOrApplicability() throws {
        let context = try semaContext(from: """
        fun mix(value: Float): Int = 1
        fun mix(value: Double): Int = 2
        fun mix(value: Long): Int = 3
        fun nonNullable(value: Float): Int = 1
        fun nonNullable(value: Double): Int = 2
        fun ambiguous(bottom: Nothing): Int = mix(bottom)
        fun invalid(bottom: Nothing?): Int = nonNullable(bottom)
        """, expecting: [.error("KSWIFTK-SEMA-0003"), .error("KSWIFTK-SEMA-0473")],
            includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        #expect(context.errorDiagnostics.count == 2)
        for (name, code) in [("mix", "KSWIFTK-SEMA-0003"), ("nonNullable", "KSWIFTK-SEMA-0473")] {
            let call = try #require(nameRefCallExprID(named: name, in: ast, interner: context.interner))
            let range = try #require(ast.arena.exprRange(call))
            #expect(context.errorDiagnostics.contains { diagnostic in
                diagnostic.code == code && diagnostic.primaryRange.map {
                    range.contains(SourceRange(start: $0.start, end: $0.start))
                } == true
            })
            #expect(sema.bindings.callBinding(for: call) == nil)
        }
    }

    @Test
    func testLongBitFunctionsAndCompoundAssignmentsTypeCheck() throws {
        try withTemporaryFiles(contents: Self.sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func booleanOperatorsResolveNestedGenericOperandsFromTheirMemberSignatures() throws {
        let context = try semaContext(from: """
        @Suppress("UNCHECKED_CAST")
        fun <T> predicate(): T = true as T
        fun direct(value: Boolean): Boolean = value.and(other = predicate())
        fun safe(value: Boolean?): Boolean? = value?.or(other = predicate())
        fun infix(value: Boolean): Boolean = value xor predicate()
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
    }

    @Test
    func implicitBooleanOperatorResolvesItsDeclaredMemberBeforeNestedInference() throws {
        let context = try semaContext(from: """
        @Suppress("UNCHECKED_CAST")
        fun <T> predicate(): T = true as T
        fun Boolean.probe(): Boolean = xor(other = predicate())
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let call = try #require(nameRefCallExprID(named: "xor", in: ast, interner: context.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(callee)?.fqName.map(context.interner.resolve) == ["kotlin", "Boolean", "xor"])
        let flags = try #require(sema.symbols.symbol(callee)?.flags)
        #expect(flags.contains(.compilerDefinedMember))
        #expect(flags.intersection([.importedCompiledKotlinBody, .importedWithoutKotlinBody, .requiresLexicalExtensionScope]).isEmpty)
    }

    @Test
    func implicitBooleanNotBindsTheDeclaredOperator() throws {
        let context = try semaContext(from: """
        fun Boolean.probe(): Boolean = not()
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let call = try #require(nameRefCallExprID(named: "not", in: ast, interner: context.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let declaration = try #require(sema.symbols.symbol(callee))
        #expect(declaration.fqName.map(context.interner.resolve) == ["kotlin", "Boolean", "not"])
        #expect(declaration.flags.contains(.operatorFunction))
        #expect(declaration.flags.contains(.compilerDefinedMember))
    }

    @Test
    func compilerDefinedBooleanRegistrationPreservesSourceDeclarationAndUpgradesArchiveStub() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let owner = ["kotlin", "Boolean"].map(interner.intern)
        let name = interner.intern("xor")
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: location, end: location)
        for sourceDeclared in [false, true] {
            let symbols = SymbolTable()
            let original = symbols.define(
                kind: .function, name: name, fqName: owner + [name],
                declSite: sourceDeclared ? range : nil,
                visibility: .public, flags: sourceDeclared ? [] : [.synthetic, .infixFunction]
            )
            symbols.setFunctionSignature(
                FunctionSignature(receiverType: types.booleanType, parameterTypes: [types.booleanType], returnType: types.booleanType),
                for: original
            )
            symbols.setExternalLinkName("existing_xor", for: original)
            let registered = registerSyntheticFunctionStub(
                named: "xor", ownerFQName: owner, parentSymbol: nil,
                receiverType: types.booleanType,
                parameters: [(name: "other", type: types.booleanType, hasDefault: false, isVararg: false)],
                returnType: types.booleanType, externalLinkName: "kk_bitwise_xor",
                flags: [.synthetic, .infixFunction, .compilerDefinedMember],
                matchReturnType: true, types: types, symbols: symbols, interner: interner
            )
            #expect(registered == original)
            let flags = try #require(symbols.symbol(original)?.flags)
            #expect(flags.contains(.compilerDefinedMember) == !sourceDeclared)
            #expect(symbols.externalLinkName(for: original) == (sourceDeclared ? "existing_xor" : "kk_bitwise_xor"))
        }
    }

    @Test
    func compilerDefinedMemberFlagIsSeparateFromImportedCallableProvenance() {
        let compilerMember = SymbolFlags.compilerDefinedMember
        #expect(compilerMember.rawValue == UInt64(1) << 38)
        #expect(compilerMember.intersection([.importedCompiledKotlinBody, .importedWithoutKotlinBody, .requiresLexicalExtensionScope]).isEmpty)
    }

    @Test(arguments: ["Int", "Long", "UInt", "ULong", "UByte", "UShort"])
    func implicitIntegralInverseBindsThePrimitiveMember(primitive: String) throws {
        let context = try semaContext(from: """
        fun \(primitive).probe(): \(primitive) = inv()
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let call = try #require(nameRefCallExprID(named: "inv", in: ast, interner: context.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(callee)?.fqName.map(context.interner.resolve) == ["kotlin", primitive, "inv"])
    }

    @Test(arguments: ["Int", "Long"], ["shl", "shr", "ushr"])
    func implicitSignedShiftBindsThePrimitiveMember(primitive: String, name: String) throws {
        let context = try semaContext(from: """
        fun \(primitive).probe(count: Int): \(primitive) = \(name)(bitCount = count)
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let call = try #require(nameRefCallExprID(named: name, in: ast, interner: context.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(callee)?.fqName.map(context.interner.resolve) == ["kotlin", primitive, name])
        #expect(sema.symbols.functionSignature(for: callee)?.parameterTypes == [sema.types.intType])
    }

    @Test(arguments: ["UInt", "ULong"], ["shl", "shr"])
    func implicitUnsignedShiftBindsThePrimitiveMember(primitive: String, name: String) throws {
        let context = try semaContext(from: """
        fun \(primitive).probe(count: Int): \(primitive) = \(name)(bitCount = count)
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let call = try #require(nameRefCallExprID(named: name, in: ast, interner: context.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(callee)?.fqName.map(context.interner.resolve) == ["kotlin", primitive, name])
        #expect(sema.symbols.functionSignature(for: callee)?.parameterTypes == [sema.types.intType])
    }

    @Test(arguments: ["Int", "Long", "UInt", "ULong", "UByte", "UShort"], ["and", "or", "xor"])
    func implicitIntegralBitwiseCallBindsThePrimitiveMember(primitive: String, name: String) throws {
        let context = try semaContext(from: """
        fun \(primitive).probe(operand: \(primitive)): \(primitive) = \(name)(other = operand)
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let call = try #require(nameRefCallExprID(named: name, in: ast, interner: context.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(callee)?.fqName.map(context.interner.resolve) == ["kotlin", primitive, name])
        let signature = try #require(sema.symbols.functionSignature(for: callee))
        #expect(signature.parameterTypes == [signature.returnType])
        #expect(signature.receiverType == signature.returnType)
    }

    @Test
    func longBitwiseLiteralArgumentsUseOrdinaryParameterContext() throws {
        let context = try semaContext(from: """
        fun Long.and(other: Int): String = "scoped"
        fun named(value: Long): Long = value.and(other = 1)
        fun infixLiteral(value: Long): Long = value or 4294967296
        fun safe(value: Long?): Long? = value?.xor(other = -1)
        fun typed(value: Long, operand: Int): String = value.and(other = operand)
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError)
    }

    @Test
    func testUnsignedRotationsPreserveReceiverType() throws {
        let source = """
        fun probe(ui: UInt, ul: ULong, count: Int) {
            val leftUInt: UInt = ui.rotateLeft(count)
            val rightUInt: UInt = ui.rotateRight(count)
            val leftULong: ULong = ul.rotateLeft(count)
            val rightULong: ULong = ul.rotateRight(count)
            val safeUInt: UInt? = (ui as UInt?)?.rotateLeft(count)
            val safeULong: ULong? = (ul as ULong?)?.rotateRight(count)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func testNarrowRotationsPreserveReceiverType() throws {
        let source = """
        fun probe(b: Byte, s: Short, ub: UByte, us: UShort, count: Int) {
            val leftByte: Byte = b.rotateLeft(count)
            val rightByte: Byte = b.rotateRight(count)
            val leftShort: Short = s.rotateLeft(count)
            val rightShort: Short = s.rotateRight(count)
            val leftUByte: UByte = ub.rotateLeft(count)
            val rightUByte: UByte = ub.rotateRight(count)
            val leftUShort: UShort = us.rotateLeft(count)
            val rightUShort: UShort = us.rotateRight(count)
            val safeByte: Byte? = (b as Byte?)?.rotateLeft(count)
            val safeShort: Short? = (s as Short?)?.rotateRight(count)
            val safeUByte: UByte? = (ub as UByte?)?.rotateRight(count)
            val safeUShort: UShort? = (us as UShort?)?.rotateLeft(count)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func testPhantomOneBitMembersAreRejected() throws {
        let source = """
        fun rejected(i: Int, l: Long) {
            i.highestOneBit()
            i.lowestOneBit()
            l.highestOneBit()
            l.lowestOneBit()
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 4)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
    }
}

@Suite
struct PrimitiveBitwiseIntegerLiteralTests {
    @Test(arguments: [false, true])
    func longBitwiseOperatorsContextualizeBareIntegerLiterals(useCache: Bool) throws {
        let source = """
            fun test(x: Long): Boolean = (x and 3) == 0L
            fun andHex(x: Long): Long = x and 0xFF
            fun orMask(x: Long): Long = x or 3
            fun xorMask(x: Long): Long = x xor 3
            fun suffixed(x: Long): Long = x and 3L
            fun intMask(x: Int): Int = x and 3
            fun shift(x: Long): Long = x shl 56
            """
        let ctx = try semaContext(from: source, frontendFlags: useCache ? ["sema-cache"] : [], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var bitwiseCallCount = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(receiverID, name, _, arguments, _) = expr,
                  arguments.count == 1,
                  ["and", "or", "xor"].contains(ctx.interner.resolve(name))
            else { continue }

            let callID = ExprID(rawValue: Int32(index))
            let receiverType = try #require(sema.bindings.exprType(for: receiverID))
            let argument = try #require(arguments.first)
            let expectedType = receiverType == sema.types.longType
                ? sema.types.longType
                : sema.types.intType
            #expect(sema.bindings.exprType(for: argument.expr) == expectedType)
            #expect(sema.bindings.exprType(for: callID) == receiverType)
            bitwiseCallCount += 1
        }
        #expect(bitwiseCallCount == 6)
    }

    @Test func longBitwiseOperatorsDoNotAdaptIntVariables() throws {
        let source = """
            fun invalid(x: Long, mask: Int): Long = x and mask
            """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }
}

@Suite
struct PrimitiveBoundMemberOperatorTests {
    @Test
    func booleanComparableSupportsMemberCompareToAndRelationalOperators() throws {
        let ctx = try semaContext(from: """
        fun compare(x: Boolean, y: Boolean): Int = x.compareTo(y)
        fun less(x: Boolean, y: Boolean): Boolean = x < y
        fun lessOrEqual(x: Boolean, y: Boolean): Boolean = x <= y
        fun greater(x: Boolean, y: Boolean): Boolean = x > y
        fun greaterOrEqual(x: Boolean, y: Boolean): Boolean = x >= y
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func numericBoundsSupportCompoundAndComparisonWithoutChangingUserOperators() throws {
        let ctx = try semaContext(from: """
        fun <T : Int> shift(v: T): Char { var c = 'a'; c += v; return c }
        fun <T : Int> lower(v: T): Char { var c = 'b'; c -= v; return c }
        class Letters(var letter: Char)
        fun <T : Int> propertyShift(v: T): Char { val box = Letters('a'); box.letter += v; return box.letter }
        fun <T : Double> compound(v: T): Double { var result = 1.0; result += v; return result }
        fun <T : Float> floatCompound(v: T): Float { var result = 1.0f; result *= v; return result }
        fun <T : Long> longCompound(v: T): Long { var result = 1L; result += v; return result }
        fun <T : Int> compare(v: T): Int = v.compareTo(3.0)
        fun <T : Byte> byteCompare(v: T): Int = v.compareTo(3L)
        fun <T : Short> shortCompare(v: T): Int = v.compareTo(3.0f)
        fun <T : Int> T.compareTo(other: String): T = this
        fun <T : Int> extension(v: T): T = v.compareTo("tag")
        fun <T : Char> T.compareTo(other: Int): T = this
        fun <T : Char> charExtension(v: T): T = v.compareTo(3)
        class Counter(var result: Int) {
            operator fun plusAssign(other: Double) { result += 7 }
        }
        fun <T : Double> custom(v: T): Int { val c = Counter(0); c += v; return c.result }
        fun <T : Comparable<T>> generic(a: T, b: T): Int = a.compareTo(b)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nonNumericNullableAndUnsignedBoundariesRemainRejected() throws {
        let ctx = try semaContext(from: """
        fun <T : Any> anyCompound(v: T) { var result = 1.0; result += v }
        fun <T : Number> numberCompound(v: T) { var result = 1.0; result += v }
        fun <T : Double?> nullableCompound(v: T) { var result = 1.0; result += v }
        fun <T : Int?> nullableCompare(v: T): Int = v.compareTo(3.0)
        fun <T : UInt> mixedCompound(v: T) { var result = 1; result += v }
        fun <T : Int> mixedCompare(v: T): Int = v.compareTo(3u)
        fun <T : Long> invalidCharLong(v: T) { var c = 'a'; c += v }
        fun <T : Byte> invalidCharByte(v: T) { var c = 'a'; c -= v }
        """, expecting: [.error(count: 8)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 8,
                "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct PrimitiveClassReferenceTests {
    @Test(arguments: ["Int", "kotlin.Int", "ImportedInt"])
    func primitiveClassifierUsesCanonicalKClassArgument(receiver: String) throws {
        let ctx = try semaContext(from: "package consumer\nimport kotlin.Int as ImportedInt\nfun literal() = \(receiver)::class", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ref = try #require(firstExprID(in: ast) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let type = try #require(sema.bindings.exprType(for: ref))
        guard case let .kClassType(klass) = sema.types.kind(of: type) else {
            Issue.record("Expected a KClass type")
            return
        }
        #expect(klass.argument == sema.types.intType)
        let target = try #require(sema.bindings.classRefTargetType(for: ref))
        let symbol = try #require(ctx.symbol("kotlin.Int"))
        #expect(target == sema.types.make(.classType(ClassType(classSymbol: symbol))))
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
    }

    @Test(arguments: ["Int", "consumer.Int", "UserInt"])
    func userClassifierWithPrimitiveNameRemainsNominal(receiver: String) throws {
        let ctx = try semaContext(
            from: """
        package consumer
        import consumer.Int as UserInt
        class Int
        fun literal() = \(receiver)::class
        """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ref = try #require(firstExprID(in: ast) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let type = try #require(sema.bindings.exprType(for: ref))
        guard case let .kClassType(klass) = sema.types.kind(of: type) else {
            Issue.record("Expected a KClass type")
            return
        }
        let symbol = try #require(ctx.symbol("consumer.Int"))
        #expect(klass.argument == sema.types.make(.classType(ClassType(classSymbol: symbol))))
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
    }
}

@Suite
struct PrimitiveEqualityCompatibilityTests {
    @Test
    func rejectsEqualityBetweenDifferentNumericPrimitiveTypes() throws {
        let source = """
        fun doubleInt() = 0.6 != 1
        fun intDouble() = 1 != 0.6
        fun floatLong() = 1.0f == 1L
        fun sameType() = 0.6 == 0.6
        fun orderedComparison() = 0.6 < 1
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0471", atLeast: true)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 3, "Expected errors only for mixed-type equality: \(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0471" })
        #expect(errors.allSatisfy { $0.message.contains("cannot be applied to unrelated types") })
    }
}

@Suite
struct PrimitiveShiftImplicitReceiverTests {

    @Test
    func testIntAndLongShiftCallsResolveOnImplicitReceivers() throws {
        let source = """
        package shifts

        infix fun Int.intShifts(bits: Int): Int = shl(bits) + shr(bits) + ushr(bits)
        infix fun Long.longShifts(bits: Int): Long = shl(bits) + shr(bits) + ushr(bits)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            let diagnostics = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
            #expect(diagnostics.isEmpty, "Unexpected diagnostics: \(diagnostics)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let shiftNames: Set<String> = ["shl", "shr", "ushr"]
            var checkedCalls = 0
            for index in ast.arena.exprs.indices {
                let id = ExprID(rawValue: Int32(index))
                guard case let .call(callee, _, _, range) = ast.arena.expr(id),
                      ctx.sourceManager.path(of: range.start.file) == path,
                      case let .nameRef(name, _) = ast.arena.expr(callee),
                      shiftNames.contains(ctx.interner.resolve(name))
                else {
                    continue
                }

                let binding = try #require(sema.bindings.callBindings[id])
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let receiverType = try #require(signature.receiverType)
                let resultType = try #require(sema.bindings.exprType(for: id))
                #expect(receiverType == sema.types.intType || receiverType == sema.types.longType)
                #expect(resultType == receiverType)
                checkedCalls += 1
            }
            #expect(checkedCalls == 6)
        }
    }
}

@Suite
struct NumericUnaryMemberCallTests {
    @Test
    func namedUnarySignsInferNumericAndSafeCallResultTypes() throws {
        let types = ["Byte", "Short", "Int", "Long", "Float", "Double"]
        let source = types.enumerated().map { index, type in
            """
            fun sample\(index)(x: \(type), n: \(type)?) {
                x.unaryPlus()
                x.unaryMinus()
                n?.unaryPlus()
                n?.unaryMinus()
            }
            """
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let cases: [(type: String, expectedDirect: TypeID, expectedSafe: TypeID)] = [
            ("Byte", sema.types.intType, sema.types.makeNullable(sema.types.intType)),
            ("Short", sema.types.intType, sema.types.makeNullable(sema.types.intType)),
            ("Int", sema.types.intType, sema.types.makeNullable(sema.types.intType)),
            ("Long", sema.types.longType, sema.types.makeNullable(sema.types.longType)),
            ("Float", sema.types.floatType, sema.types.makeNullable(sema.types.floatType)),
            ("Double", sema.types.doubleType, sema.types.makeNullable(sema.types.doubleType)),
        ]
        var checkedCalls = 0
        for (index, testCase) in cases.enumerated() {
            let funcName = ctx.interner.intern("sample\(index)")
            let funcDecl = try #require(ast.arena.decls.compactMap { decl -> FunDecl? in
                if case let .funDecl(fn) = decl, fn.name == funcName { return fn }
                return nil
            }.first)
            guard case let .block(callExprs, _) = funcDecl.body else {
                Issue.record("Expected block body for sample\(index)")
                continue
            }
            #expect(callExprs.count == 4)
            // x.unaryPlus()
            #expect(sema.bindings.exprType(for: callExprs[0]) == testCase.expectedDirect)
            #expect(sema.bindings.callBinding(for: callExprs[0]) != nil)
            // x.unaryMinus()
            #expect(sema.bindings.exprType(for: callExprs[1]) == testCase.expectedDirect)
            #expect(sema.bindings.callBinding(for: callExprs[1]) != nil)
            // n?.unaryPlus()
            #expect(sema.bindings.exprType(for: callExprs[2]) == testCase.expectedSafe)
            #expect(sema.bindings.callBinding(for: callExprs[2]) != nil)
            // n?.unaryMinus()
            #expect(sema.bindings.exprType(for: callExprs[3]) == testCase.expectedSafe)
            #expect(sema.bindings.callBinding(for: callExprs[3]) != nil)
            checkedCalls += 4
        }
        #expect(checkedCalls == 24)
    }

    @Test
    func namedUnarySignsRejectUnsupportedReceiversAndInvalidCalls() throws {
        let types = ["UInt", "ULong", "UByte", "UShort", "Char", "Boolean",
                     "List<Int>", "MutableList<Int>", "Set<Int>"]
        let sources = types.enumerated().map { index, type in
            """
            fun rejected\(index)(x: \(type)) {
                x.unaryPlus()
                x.unaryMinus()
            }
            """
        } + ["fun badNullable(x: Int?) { x.unaryPlus(); x.unaryMinus() }",
             "fun badArity(x: Int) { x.unaryPlus(1); x.unaryMinus(1) }"]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths.prefix(types.count) {
                let diagnostics = diagnosticsForPath(path, in: ctx)
                #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-0024" }.count == 2)
            }
            for path in paths.suffix(2) {
                #expect(diagnosticsForPath(path, in: ctx).contains { $0.severity == .error })
            }
        }
    }
}

@Suite
struct NumericNarrowPrimitiveTimesDivRemMemberCallTests {
    @Test
    func testByteAndShortTimesDivRemMemberCalls() throws {
        let source = """
        package sample

        fun sample(byte: Byte, short: Short, nullableByte: Byte?, nullableShort: Short?) {
            val byteTimes: Int = byte.times(3)
            val byteDiv: Int = byte.div(2)
            val byteRem: Int = byte.rem(4)
            val shortTimes: Int = short.times(3)
            val shortDiv: Int = short.div(2)
            val shortRem: Int = short.rem(4)

            val nullableByteTimes: Int? = nullableByte?.times(3)
            val nullableByteDiv: Int? = nullableByte?.div(2)
            val nullableByteRem: Int? = nullableByte?.rem(4)
            val nullableShortTimes: Int? = nullableShort?.times(3)
            val nullableShortDiv: Int? = nullableShort?.div(2)
            val nullableShortRem: Int? = nullableShort?.rem(4)
        }
        """

        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            let diagnostics = diagnosticsForPath(paths[0], in: ctx)
            #expect(diagnostics.isEmpty, "Expected Byte/Short times, div, and rem calls to resolve: \(diagnostics)")
        }
    }
}
