@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SignedFloatingConversionSourceTests {
    @Test(arguments: [false, true])
    func signedFloatingConversionsPreserveBootstrapIdentities(bundled: Bool) throws {
        let usage = """
        fun Int.floatValue(): Float = toFloat()
        fun Long.floatValue(): Float = toFloat()
        fun Long.doubleValue(): Double = toDouble()
        fun Double.floatValue(): Float = toFloat()
        fun Float.keepFloat(): Float = toFloat()
        fun Double.keepDouble(): Double = toDouble()
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/SignedFloatingConversions.kt"
            if bundled {
                let sources = try BundledStdlib.collectBundledStdlibSources()
                for name in ["__bundled_kotlin/internal/Annotations.kt", bridgePath] {
                    let source = try #require(sources.first { $0.path == name })
                    _ = context.sourceManager.addFile(
                        path: source.path, contents: source.contents, origin: .bundledStdlib
                    )
                }
            }

            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let calls = sema.bindings.callBindings.filter { expr, _ in
                guard case .call = ast.arena.expr(expr), let range = ast.arena.exprRange(expr) else {
                    return false
                }
                return context.sourceManager.path(of: range.start.file) == path
            }
            #expect(calls.count == 6)

            let cases = [
                ("Int", "toFloat", sema.types.intType, sema.types.floatType, "kk_int_to_float"),
                ("Long", "toFloat", sema.types.longType, sema.types.floatType, "kk_long_to_float"),
                ("Long", "toDouble", sema.types.longType, sema.types.doubleType, "kk_long_to_double"),
                ("Double", "toFloat", sema.types.doubleType, sema.types.floatType, "kk_double_to_float"),
                ("Float", "toFloat", sema.types.floatType, sema.types.floatType, "kk_primitive_identity"),
                ("Double", "toDouble", sema.types.doubleType, sema.types.doubleType, "kk_primitive_identity"),
            ]
            for (owner, name, receiver, result, linkName) in cases {
                let identity = receiver == result
                let nominal = identity || !bundled
                let declaredPrimitive = (name == "toFloat" && (owner == "Int" || owner == "Long"))
                    || (name == "toDouble" && owner == "Long")
                let fqName = (nominal ? ["kotlin", owner, name] : ["kotlin", name]).map(context.interner.intern)
                let overloads = sema.symbols.lookupAll(fqName: fqName).filter { symbol in
                    guard let signature = sema.symbols.functionSignature(for: symbol) else { return false }
                    return signature.receiverType == receiver && signature.parameterTypes.isEmpty
                }
                let oppositeFQName = (nominal ? ["kotlin", name] : ["kotlin", owner, name]).map(context.interner.intern)
                #expect(!sema.symbols.lookupAll(fqName: oppositeFQName).contains { candidate in
                    guard let other = sema.symbols.functionSignature(for: candidate) else { return false }
                    return other.receiverType == receiver && other.returnType == result && other.parameterTypes.isEmpty
                }, "\(owner).\(name) must not have a second owner")
                #expect(overloads.count == 1, "\(owner).\(name)")
                let id = try #require(overloads.first)
                let symbol = try #require(sema.symbols.symbol(id))
                let signature = try #require(sema.symbols.functionSignature(for: id))
                let targets = calls.values.filter { $0.chosenCallee == id }
                #expect(targets.count == 1, "\(owner).\(name)")
                #expect(signature.returnType == result)
                #expect(!signature.canThrow)
                #expect(symbol.flags.contains(.compilerDefinedMember) == (nominal || declaredPrimitive))
                #expect(sema.symbols.annotations(for: id).contains {
                    $0.annotationFQName == "kotlin.internal.KsPrimitiveMember"
                } == (bundled && declaredPrimitive))
                let sourceExpected = bundled && receiver != result
                #expect(symbol.flags.contains(.synthetic) != sourceExpected)
                #expect(sema.symbols.externalLinkName(for: id) == linkName)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                #expect(sourcePath == (sourceExpected ? bridgePath : nil))
            }
        }
    }
}

extension SignedFloatingConversionSourceTests {
    @Test
    func remainingSignedConversionsUseOrdinaryNestedReceiversAndReferences() throws {
        let ctx = try kirContext(from: """
            class Empty
            class Other
            fun Other.toLong(): Long = 9L
            fun Other.toFloat(): Float = 9.0f
            fun Other.toInt(): Int = 9
            fun Other.toDouble(): Double = 9.0
            fun Int.nestedLong(): Empty.() -> Long = { toLong() }
            fun Int.nestedFloat(): Empty.() -> Float = { toFloat() }
            fun Long.nestedInt(): Empty.() -> Int = { toInt() }
            fun Long.nestedFloat(): Empty.() -> Float = { toFloat() }
            fun Long.nestedDouble(): Empty.() -> Double = { toDouble() }
            fun refIntLong(): (Int) -> Long = Int::toLong
            fun refIntFloat(): (Int) -> Float = Int::toFloat
            fun refLongInt(): (Long) -> Int = Long::toInt
            fun refLongFloat(): (Long) -> Float = Long::toFloat
            fun refLongDouble(): (Long) -> Double = Long::toDouble
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let expected: Set<String> = ["kk_int_to_long", "kk_int_to_float", "kk_long_to_int", "kk_long_to_float", "kk_long_to_double"]
        var calls = Set<String>()
        var references = Set<String>()
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx) else { continue }
            let callee: SymbolID
            let reference: Bool
            switch expr {
            case .call:
                guard let binding = sema.bindings.callBinding(for: id), let link = sema.symbols.externalLinkName(for: binding.chosenCallee), expected.contains(link) else { continue }
                callee = binding.chosenCallee
                reference = false
            case .callableRef:
                callee = try #require(sema.bindings.callableReferenceBinding(for: id)?.chosenCallee ?? sema.bindings.identifierSymbol(for: id))
                reference = true
            default: continue
            }
            let symbol = try #require(sema.symbols.symbol(callee))
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            let link = try #require(sema.symbols.externalLinkName(for: callee))
            #expect(expected.contains(link))
            #expect(symbol.flags.contains(.compilerDefinedMember))
            #expect(symbol.fqName.count == 3 && symbol.fqName.first.map(ctx.interner.resolve) == "kotlin")
            #expect(signature.parameterTypes.isEmpty && !signature.canThrow)
            if reference { references.insert(link) } else { calls.insert(link) }
        }
        #expect(calls == expected)
        #expect(references == expected)
        let kir = try #require(ctx.kir)
        func assertConversionCalls(raw: Bool) {
            var counts: [String: [Int]] = [:]
            for function in findAllKIRFunctions(in: kir) {
                let name = ctx.interner.resolve(function.name)
                for instruction in function.body {
                    guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction else { continue }
                    let link = ctx.interner.resolve(callee)
                    guard expected.contains(link) else { continue }
                    let route: Int
                    if name.hasPrefix("kk_lambda_") { route = 0 }
                    else if name.hasPrefix("kk_function_value_adapter_") { route = 1 }
                    else if name.hasPrefix("kk_reflect_invoke_") { route = 2 }
                    else { Issue.record("Unexpected conversion route: \(name)"); continue }
                    #expect(arguments.count == 1 && canThrow == (raw && route != 0))
                    counts[link, default: [0, 0, 0]][route] += 1
                }
            }
            #expect(Set(counts.keys) == expected)
            #expect(counts.values.allSatisfy { $0 == [1, 1, 1] })
        }
        assertConversionCalls(raw: true)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
        assertConversionCalls(raw: false)
    }

    @Test
    func bareDoubleNarrowingHasOrdinaryOwnerInNestedReceiverScope() throws {
        let ctx = try semaContext(from: """
            class Empty
            class Other
            fun Other.toFloat(): Float = 9.0f
            fun Double.probe(): Empty.() -> Float = { toFloat() }
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "toFloat", in: ast, interner: ctx.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "Double", "toFloat"])
        #expect(symbol.flags.contains(.compilerDefinedMember))
        #expect(sema.symbols.functionSignature(for: callee)?.receiverType == sema.types.doubleType)
        #expect(sema.symbols.functionSignature(for: callee)?.returnType == sema.types.floatType)
        let packageAdapters = sema.symbols.lookupAll(fqName: ["kotlin", "toFloat"].map(ctx.interner.intern))
        #expect(!packageAdapters.contains { sema.symbols.functionSignature(for: $0)?.receiverType == sema.types.doubleType })
    }
}

@Suite
struct SignedIntegerConversionSourceTests {
    @Test(arguments: [false, true])
    func signedNarrowingUsesBundledOverloadsWhenPresent(bundled: Bool) throws {
        let usage = """
        fun Int.narrowByte(): Byte = toByte()
        fun Int.narrowShort(): Short = toShort()
        fun Long.narrowByte(): Byte = toByte()
        fun Long.narrowShort(): Short = toShort()
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/SignedIntegerConversions.kt"
            if bundled {
                let sources = try BundledStdlib.collectBundledStdlibSources()
                for name in ["__bundled_kotlin/internal/Annotations.kt", bridgePath] {
                    let source = try #require(sources.first { $0.path == name })
                    _ = context.sourceManager.addFile(
                        path: source.path, contents: source.contents, origin: .bundledStdlib
                    )
                }
            }

            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let calls = sema.bindings.callBindings.filter { expr, _ in
                guard case .call = ast.arena.expr(expr), let range = ast.arena.exprRange(expr) else {
                    return false
                }
                return context.sourceManager.path(of: range.start.file) == path
            }
            #expect(calls.count == 4)

            let cases = [
                ("Int", "toByte", sema.types.intType, sema.types.byteType, "kk_int_to_byte"),
                ("Int", "toShort", sema.types.intType, sema.types.shortType, "kk_int_to_short"),
                ("Long", "toByte", sema.types.longType, sema.types.byteType, "kk_long_to_byte"),
                ("Long", "toShort", sema.types.longType, sema.types.shortType, "kk_long_to_short"),
            ]
            for (owner, name, receiver, result, linkName) in cases {
                let nominal = !bundled
                let fqName = (nominal ? ["kotlin", owner, name] : ["kotlin", name]).map(context.interner.intern)
                let overloads = sema.symbols.lookupAll(fqName: fqName).filter { symbol in
                    guard let signature = sema.symbols.functionSignature(for: symbol) else { return false }
                    return signature.receiverType == receiver && signature.parameterTypes.isEmpty
                }
                #expect(overloads.count == 1, "\(owner).\(name)")
                let id = try #require(overloads.first)
                let symbol = try #require(sema.symbols.symbol(id))
                let signature = try #require(sema.symbols.functionSignature(for: id))
                let targets = calls.values.filter { $0.chosenCallee == id }
                #expect(targets.count == 1, "\(owner).\(name)")
                #expect(signature.returnType == result)
                #expect(symbol.flags.contains(.synthetic) != bundled)
                #expect(symbol.flags.contains(.compilerDefinedMember))
                #expect(!signature.canThrow)
                #expect(sema.symbols.annotations(for: id).contains {
                    $0.annotationFQName == "kotlin.internal.KsPrimitiveMember"
                } == bundled)
                do {
                    let otherOwner = (nominal ? ["kotlin", name] : ["kotlin", owner, name]).map(context.interner.intern)
                    #expect(!sema.symbols.lookupAll(fqName: otherOwner).contains {
                        guard let signature = sema.symbols.functionSignature(for: $0) else { return false }
                        return signature.receiverType == receiver && signature.parameterTypes.isEmpty
                    })
                }
                #expect(sema.symbols.externalLinkName(for: id) == linkName)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                #expect(sourcePath == (bundled ? bridgePath : nil))
            }
        }
    }
}


enum SignedNarrowingConversionCase: String, CaseIterable, Sendable {
    case intByte, intShort, longByte, longShort

    var declaration: (owner: String, name: String, result: String, link: String) {
        switch self {
        case .intByte: ("Int", "toByte", "Byte", "kk_int_to_byte")
        case .intShort: ("Int", "toShort", "Short", "kk_int_to_short")
        case .longByte: ("Long", "toByte", "Byte", "kk_long_to_byte")
        case .longShort: ("Long", "toShort", "Short", "kk_long_to_short")
        }
    }
}

extension SignedIntegerConversionSourceTests {
    @Test(arguments: SignedNarrowingConversionCase.allCases, [false, true])
    func signedNarrowingDirectSafeAndNullableLexicalAreOrdinary(conversion: SignedNarrowingConversionCase, bundled: Bool) throws {
        let d = conversion.declaration
        try SignedConversionAssertions.checkConversionDirectSafeAndNullableLexical(
            owner: d.owner, name: d.name, result: d.result, link: d.link,
            bundled: bundled, source: "native/SignedIntegerConversions.kt"
        )
    }

    @Test(arguments: SignedNarrowingConversionCase.allCases, [false, true])
    func signedNarrowingMemberBeatsShadowButExplicitGenericUsesLexical(conversion: SignedNarrowingConversionCase, bundled: Bool) throws {
        let d = conversion.declaration
        try SignedConversionAssertions.checkConversionMemberBeatsShadow(
            owner: d.owner, name: d.name, result: d.result, link: d.link,
            bundled: bundled, source: "native/SignedIntegerConversions.kt"
        )
    }
}

extension SignedFloatingConversionSourceTests {
    @Test(arguments: [false, true])
    func intToFloatDirectSafeAndNullableLexicalAreOrdinary(bundled: Bool) throws {
        try SignedConversionAssertions.checkConversionDirectSafeAndNullableLexical(owner: "Int", name: "toFloat", result: "Float", link: "kk_int_to_float", bundled: bundled)
    }

    @Test(arguments: [false, true])
    func longToFloatDirectSafeAndNullableLexicalAreOrdinary(bundled: Bool) throws {
        try SignedConversionAssertions.checkConversionDirectSafeAndNullableLexical(owner: "Long", name: "toFloat", result: "Float", link: "kk_long_to_float", bundled: bundled)
    }

    @Test(arguments: [false, true])
    func longToDoubleDirectSafeAndNullableLexicalAreOrdinary(bundled: Bool) throws {
        try SignedConversionAssertions.checkConversionDirectSafeAndNullableLexical(owner: "Long", name: "toDouble", result: "Double", link: "kk_long_to_double", bundled: bundled)
    }

    @Test(arguments: [false, true])
    func intToFloatMemberBeatsShadowButExplicitGenericUsesLexical(bundled: Bool) throws {
        try SignedConversionAssertions.checkConversionMemberBeatsShadow(owner: "Int", name: "toFloat", result: "Float", link: "kk_int_to_float", bundled: bundled)
    }

    @Test(arguments: [false, true])
    func longToFloatMemberBeatsShadowButExplicitGenericUsesLexical(bundled: Bool) throws {
        try SignedConversionAssertions.checkConversionMemberBeatsShadow(owner: "Long", name: "toFloat", result: "Float", link: "kk_long_to_float", bundled: bundled)
    }

    @Test(arguments: [false, true])
    func longToDoubleMemberBeatsShadowButExplicitGenericUsesLexical(bundled: Bool) throws {
        try SignedConversionAssertions.checkConversionMemberBeatsShadow(owner: "Long", name: "toDouble", result: "Double", link: "kk_long_to_double", bundled: bundled)
    }
}

private enum SignedConversionAssertions {
    static func checkConversionDirectSafeAndNullableLexical(owner: String, name: String, result: String, link: String, bundled: Bool, source: String = "native/SignedFloatingConversions.kt") throws {
        let files = bundled ? ["kotlin/internal/Annotations.kt", source] : []
        let context = try semaContext(from: """
        fun \(owner)?.\(name)(): String = "nullable"
        fun direct(value: \(owner)): \(result) = value.\(name)()
        fun safe(value: \(owner)?): \(result)? = value?.\(name)()
        fun nullable(value: \(owner)?): String = value.\(name)()
        """, bundledStdlibFiles: files)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let receiver = owner == "Int" ? sema.types.intType : sema.types.longType
        let resultType = try #require([
            "Float": sema.types.floatType, "Double": sema.types.doubleType,
            "Byte": sema.types.byteType, "Short": sema.types.shortType,
        ][result])
        var direct = 0, safe = 0, lexical = 0
        var selected: Set<SymbolID> = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  context.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            let isSafe: Bool
            switch ast.arena.expr(id) {
            case .memberCall: isSafe = false
            case .safeMemberCall: isSafe = true
            default: continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.parameterTypes.isEmpty && binding.parameterMapping.isEmpty)
            if signature.receiverType == sema.types.makeNullable(receiver) {
                #expect(!isSafe)
                #expect(signature.returnType == sema.types.stringType)
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                #expect(symbol.declSite.flatMap { context.sourceManager.origin(of: $0.start.file) } == .user)
                #expect(!symbol.flags.contains(.compilerDefinedMember))
                lexical += 1
            } else {
                #expect(signature.receiverType == receiver)
                #expect(signature.returnType == resultType && !signature.canThrow)
                #expect(symbol.fqName == (bundled ? ["kotlin", name] : ["kotlin", owner, name]).map(context.interner.intern))
                #expect(symbol.flags.contains(.compilerDefinedMember))
                #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == link)
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee) == bundled)
                #expect(sema.bindings.exprType(for: id) == (isSafe ? sema.types.makeNullable(resultType) : resultType))
                selected.insert(binding.chosenCallee)
                if isSafe { safe += 1 } else { direct += 1 }
            }
        }
        #expect(direct == 1 && safe == 1 && lexical == 1)
        #expect(selected.count == 1)
    }

    static func checkConversionMemberBeatsShadow(owner: String, name: String, result: String, link: String, bundled: Bool, source: String = "native/SignedFloatingConversions.kt") throws {
        let files = bundled ? ["kotlin/internal/Annotations.kt", source] : []
        let context = try semaContext(from: """
        fun \(owner).\(name)(): String = "shadow"
        fun \(owner).implicitFloat(): \(result) = \(name)()
        fun direct(value: \(owner)): \(result) = value.\(name)()
        fun safe(value: \(owner)?): \(result)? = value?.\(name)()
        fun generic(value: \(owner)): String {
            fun <T> \(owner).\(name)(): String = "generic"
            return value.\(name)<String>()
        }
        fun safeGeneric(value: \(owner)?): String? {
            fun <T> \(owner).\(name)(): String = "generic"
            return value?.\(name)<String>()
        }
        """, bundledStdlibFiles: files)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let receiver = owner == "Int" ? sema.types.intType : sema.types.longType
        let resultType = try #require([
            "Float": sema.types.floatType, "Double": sema.types.doubleType,
            "Byte": sema.types.byteType, "Short": sema.types.shortType,
        ][result])
        var ordinary = 0, generic = 0, implicit = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  context.sourceManager.origin(of: range.start.file) == .user else { continue }
            switch ast.arena.expr(id) {
            case .call, .memberCall, .safeMemberCall:
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                if signature.typeParameterSymbols.isEmpty {
                    #expect(symbol.flags.contains(.compilerDefinedMember))
                    #expect(signature.receiverType == receiver && signature.returnType == resultType)
                    #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == link)
                    ordinary += 1
                    if case .call = ast.arena.expr(id) { implicit += 1 }
                } else {
                    #expect(!symbol.flags.contains(.compilerDefinedMember))
                    #expect(symbol.declSite.flatMap { context.sourceManager.origin(of: $0.start.file) } == .user)
                    #expect(signature.returnType == sema.types.stringType)
                    generic += 1
                }
            default: continue
            }
        }
        #expect(ordinary == 3 && generic == 2 && implicit == 1)
        let invalid = try semaContext(from: """
        fun bad(value: \(owner)): \(result) = value.\(name)<String>()
        fun badSafe(value: \(owner)?): \(result)? = value?.\(name)<String>()
        """, expecting: [.error(count: 2)], bundledStdlibFiles: files)
        let invalidSema = try #require(invalid.sema)
        let invalidAST = try #require(invalid.ast)
        let calls = invalidAST.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter {
            guard let range = invalidAST.arena.exprRange($0),
                  invalid.sourceManager.origin(of: range.start.file) == .user else { return false }
            switch invalidAST.arena.expr($0) {
            case .memberCall, .safeMemberCall: return true
            default: return false
            }
        }
        #expect(calls.count == 2)
        #expect(calls.allSatisfy { invalidSema.bindings.callBinding(for: $0) == nil })
    }
}
