#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImplicitReceiverCallablePropertyInvocationTests {
    private func makeIsolatedContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test func memberFunctionPropertyCallsThroughImplicitReceiver() throws {
        let ctx = makeIsolatedContext("""
        class Holder(val f: (Int) -> String) {
            fun method(value: Int): String = "member:$value"
        }
        fun Holder.read(): String {
            val local = f
            return f(3) + local(3) + method(3)
        }
        fun explicit(holder: Holder): String = holder.f(3)
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "f", in: ast, interner: ctx.interner))
        guard case let .call(callee, _, _, _) = ast.arena.expr(call) else {
            Issue.record("Expected an unqualified property call")
            return
        }
        let property = try #require(ctx.symbol("Holder.f"))
        let binding = try #require(sema.bindings.callableValueCallBinding(for: call))
        #expect(binding.target == .localValue(property))
        #expect(binding.receiverArgumentOffset == 0)
        #expect(sema.bindings.identifierSymbol(for: callee) == property)
        #expect(sema.bindings.implicitReceiverMemberNames[callee] == ctx.interner.intern("f"))
    }

    @Test func receiverFunctionPropertyAcceptsItsReceiverArgument() throws {
        let ctx = makeIsolatedContext("""
        class Holder(val f: Int.() -> Int)
        fun Holder.read(): Int = f(4)
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "f", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callableValueCallBinding(for: call))
        #expect(binding.receiverArgumentOffset == 1)
        #expect(binding.parameterMapping == [:])
    }

    @Test func capturedReceiverFunctionParameterWinsOverMemberExtension() throws {
        let ctx = makeIsolatedContext("""
        interface Ctx { val y: String }
        interface Codec<T> { fun Ctx.decode(): T? }
        fun <T> codec(decode: Ctx.() -> T?): Codec<T> = object : Codec<T> {
            override fun Ctx.decode(): T? = decode()
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "decode", in: ast, interner: ctx.interner))
        let codec = try #require(ctx.symbol("codec"))
        let parameter = try #require(sema.symbols.functionSignature(for: codec)?.valueParameterSymbols.first)
        let binding = try #require(sema.bindings.callableValueCallBinding(for: call))
        #expect(binding.target == .localValue(parameter))
        #expect(sema.bindings.callBinding(for: call) == nil)

        let objectDeclID = try #require(ast.arena.exprs.compactMap { expression -> DeclID? in
            guard case let .objectLiteral(_, declID, _) = expression else { return nil }
            return declID
        }.first)
        guard case let .objectDecl(objectDecl)? = ast.arena.decl(objectDeclID) else {
            Issue.record("Expected an anonymous object declaration")
            return
        }
        let overrideDeclID = try #require(objectDecl.memberFunctions.first)
        let override = try #require(sema.bindings.declSymbols[overrideDeclID])
        let object = try #require(sema.bindings.declSymbols[objectDeclID])
        let interfaceMethod = try #require(ctx.symbol("Codec.decode"))
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: override) == object)
        #expect(kirFindOverrideMethod(
            for: interfaceMethod,
            in: object,
            sema: sema,
            interner: ctx.interner
        ) == override)
    }

    // KUU-4347: an implicit receiver's member callable property sits on a
    // nearer call-tower level than package/import scope functions, so
    // `apply()` binds the property — not `kotlin.apply`-style extensions —
    // even when the scope candidate resolves.
    @Test func implicitReceiverCallablePropertyBeatsScopeFunction() throws {
        let ctx = makeIsolatedContext("""
        class Outer {
            val apply: () -> Int = { 7 }
            fun test(): Int = apply()
        }
        fun <T> T.apply(block: T.() -> Unit): T = this
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "apply", in: ast, interner: ctx.interner))
        let property = try #require(ctx.symbol("Outer.apply"))
        let binding = try #require(sema.bindings.callableValueCallBinding(for: call))
        #expect(binding.target == .localValue(property))
    }

    @Test func implicitReceiverCallablePropertyBeatsScopeFunctionInLambda() throws {
        let ctx = makeIsolatedContext("""
        class Outer { val apply: () -> Int = { 7 } }
        fun <T> T.apply(block: T.() -> Unit): T = this
        fun <T, R> with(receiver: T, block: T.() -> R): R = receiver.block()
        fun main() {
            val r = with(Outer()) { apply() }
            val check: Int = r
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        // Lambda arguments can leave an unbound probe copy of the call in the
        // arena; pick the instance that was actually checked.
        let applyCallIDs = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(calleeExprID, _, _, _) = ast.arena.exprs[index],
                  case let .nameRef(calleeName, _)? = ast.arena.expr(calleeExprID),
                  ctx.interner.resolve(calleeName) == "apply",
                  sema.bindings.exprType(for: id) != nil
            else { return nil }
            return id
        }
        let call = try #require(applyCallIDs.first)
        let property = try #require(ctx.symbol("Outer.apply"))
        let binding = try #require(sema.bindings.callableValueCallBinding(for: call))
        #expect(binding.target == .localValue(property))
    }

    @Test func nearerLocalFunctionStillBeatsImplicitReceiverCallableProperty() throws {
        let ctx = makeIsolatedContext("""
        class Outer { val apply: () -> Int = { 7 } }
        fun <T> T.apply(block: T.() -> Unit): T = this
        fun <T, R> with(receiver: T, block: T.() -> R): R = receiver.block()
        fun main() {
            fun apply(): String = "local"
            val r = with(Outer()) { apply() }
            val check: String = r
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let applyCallIDs = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(calleeExprID, _, _, _) = ast.arena.exprs[index],
                  case let .nameRef(calleeName, _)? = ast.arena.expr(calleeExprID),
                  ctx.interner.resolve(calleeName) == "apply",
                  sema.bindings.exprType(for: id) != nil
            else { return nil }
            return id
        }
        let call = try #require(applyCallIDs.first)
        #expect(sema.bindings.callableValueCallBinding(for: call) == nil)
        #expect(sema.bindings.callBinding(for: call) != nil)
    }
}

@Suite
struct ImplicitIntegerCoercionTests {
    private func calls(named name: String, in ast: ASTModule, interner: StringInterner) -> [ExprID] {
        ast.arena.exprs.enumerated().compactMap { index, expression in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  interner.resolve(calleeName) == name
            else {
                return nil
            }
            return ExprID(rawValue: Int32(index))
        }
    }

    @Test
    func signedCoercionPreservesUnsignedBoundsAndLiteralKinds() {
        let types = TypeSystem()
        let boundaries: [(type: TypeID, max: Int64, zero: KIRExprKind, upper: KIRExprKind)] = [
            (types.ubyteType, 255, .intLiteral(0), .intLiteral(255)),
            (types.ushortType, 65_535, .intLiteral(0), .intLiteral(65_535)),
            (types.uintType, 4_294_967_295, .uintLiteral(0), .uintLiteral(4_294_967_295)),
            (types.ulongType, .max, .ulongLiteral(0), .ulongLiteral(UInt64(Int64.max))),
        ]

        for boundary in boundaries {
            for target in [boundary.type, types.makeNullable(boundary.type)] {
                for (value, literal) in [(0, boundary.zero), (boundary.max, boundary.upper)] {
                    let coercion = implicitSignedIntegerCoercion(value, parameterType: target, types: types)
                    #expect(coercion?.type == boundary.type)
                    #expect(coercion?.constant == literal)
                }
                for value in [Int64.min, -1] {
                    #expect(implicitSignedIntegerCoercion(value, parameterType: target, types: types) == nil)
                }
                if boundary.max < Int64.max {
                    #expect(implicitSignedIntegerCoercion(boundary.max + 1, parameterType: target, types: types) == nil)
                }
            }
        }

        for target in [types.intType, types.longType, types.stringType, types.anyType] {
            #expect(implicitSignedIntegerCoercion(0, parameterType: target, types: types) == nil)
        }
    }

    @Test
    func annotatedNullableParameterUsesNonNullableArgumentAndUnsignedLiteral() throws {
        let ctx = try kirContext(
            from: [
                """
                package kotlin.internal
                annotation class ImplicitIntegerCoercion
                """,
                """
                import kotlin.internal.ImplicitIntegerCoercion

                @ImplicitIntegerCoercion const val UINT_MAX = 4294967295L

                fun takeNullable(@ImplicitIntegerCoercion value: UInt?) {}
                fun main() { takeNullable(UINT_MAX) }
                """,
            ],
            frontendFlags: ["+ImplicitSignedToUnsignedIntegerConversion"],
            includeStdlib: false
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(calls(named: "takeNullable", in: ast, interner: ctx.interner).first)
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let signature = try #require(sema.symbols.functionSignature(for: callee))
        #expect(signature.parameterTypes == [sema.types.makeNullable(sema.types.uintType)])
        guard case let .call(_, _, arguments, _) = ast.arena.expr(call),
              let argument = arguments.first
        else {
            Issue.record("Expected a nullable UInt call argument")
            return
        }
        #expect(sema.bindings.exprType(for: argument.expr) == sema.types.uintType)
        #expect(sema.bindings.constExprValue(for: argument.expr) == .uintLiteral(4_294_967_295))
    }

    @Test
    func annotatedIntegerConstantsAndLiteralsCoerceToUnsignedParameters() throws {
        let sources = [
            """
            package kotlin.internal
            annotation class ImplicitIntegerCoercion
            """,
            """
            import kotlin.internal.ImplicitIntegerCoercion

            @ImplicitIntegerCoercion const val IMPLICIT_INT = 255
            @ImplicitIntegerCoercion const val EXPLICIT_INT: Int = 255
            @ImplicitIntegerCoercion const val IMPLICIT_LONG = 255L
            @ImplicitIntegerCoercion const val IMPLICIT_UINT = 42u
            @ImplicitIntegerCoercion const val BIGGER_THAN_UBYTE = 256

            fun takeUByte(@ImplicitIntegerCoercion value: UByte) {}
            fun takeUShort(@ImplicitIntegerCoercion value: UShort) {}
            fun takeUInt(@ImplicitIntegerCoercion value: UInt) {}
            fun takeULong(@ImplicitIntegerCoercion value: ULong) {}
            fun takeUBytes(@ImplicitIntegerCoercion vararg values: UByte) {}

            fun main() {
                takeUByte(IMPLICIT_INT)
                takeUByte(EXPLICIT_INT)
                takeUByte(255)
                takeUShort(BIGGER_THAN_UBYTE)
                takeUInt(IMPLICIT_INT)
                takeULong(IMPLICIT_INT)
                takeULong(IMPLICIT_LONG)
                takeUBytes(IMPLICIT_INT, EXPLICIT_INT, 42u)
            }
            """,
        ]

        let ctx = try kirContext(from: sources, frontendFlags: ["+ImplicitSignedToUnsignedIntegerConversion"], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Expected annotated integer coercions to resolve: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let expectedTypes: [(name: String, type: TypeID, count: Int)] = [
            ("takeUByte", sema.types.ubyteType, 3),
            ("takeUShort", sema.types.ushortType, 1),
            ("takeUInt", sema.types.uintType, 1),
            ("takeULong", sema.types.ulongType, 2),
            ("takeUBytes", sema.types.ubyteType, 1),
        ]
        for expected in expectedTypes {
            let callIDs = calls(named: expected.name, in: ast, interner: ctx.interner)
            #expect(callIDs.count == expected.count)
            for callID in callIDs {
                guard case let .call(_, _, arguments, _) = ast.arena.expr(callID),
                      let chosen = sema.bindings.callBinding(for: callID)?.chosenCallee,
                      let signature = sema.symbols.functionSignature(for: chosen)
                else {
                    Issue.record("Expected \(expected.name) to bind to its annotated function")
                    continue
                }
                #expect(signature.parameterTypes.first == expected.type)
                for argument in arguments {
                    #expect(sema.bindings.exprType(for: argument.expr) == expected.type)
                }
                if expected.name == "takeUInt", let argument = arguments.first {
                    guard case .uintLiteral(255)? = sema.bindings.constExprValue(for: argument.expr) else {
                        Issue.record("Expected an unsigned KIR literal for the coerced UInt constant")
                        continue
                    }
                }
                if expected.name == "takeULong", let argument = arguments.first,
                   case .ulongLiteral(255)? = sema.bindings.constExprValue(for: argument.expr)
                {
                    continue
                } else if expected.name == "takeULong", arguments.first != nil {
                    Issue.record("Expected an unsigned KIR literal for the coerced ULong constant")
                }
            }
        }

        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        for (name, expectedValue, expectedType) in [
            ("takeUInt", KIRExprKind.uintLiteral(255), sema.types.uintType),
            ("takeULong", KIRExprKind.ulongLiteral(255), sema.types.ulongType),
        ] {
            guard let callID = calls(named: name, in: ast, interner: ctx.interner).first,
                  let callee = sema.bindings.callBinding(for: callID)?.chosenCallee,
                  let argument = mainBody.compactMap({ instruction -> KIRExprID? in
                      guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                            symbol == callee
                      else {
                          return nil
                      }
                      return arguments.first
                  }).first
            else {
                Issue.record("Expected lowered call to \(name)")
                continue
            }
            #expect(module.arena.expr(argument) == expectedValue)
            #expect(module.arena.exprType(argument) == expectedType)
        }
    }

    @Test
    func coercionRejectsNonConstOutOfRangeAndUnannotatedArguments() throws {
        let sources = [
            """
            package kotlin.internal
            annotation class ImplicitIntegerCoercion
            """,
            """
            import kotlin.internal.ImplicitIntegerCoercion

            @ImplicitIntegerCoercion const val TOO_LARGE = 256
            @ImplicitIntegerCoercion val NOT_CONST = 7
            @ImplicitIntegerCoercion const val UNSIGNED_CONST = 42u

            fun annotated(@ImplicitIntegerCoercion value: UByte) {}
            fun unannotated(value: UByte) {}

            fun main() {
                annotated(TOO_LARGE)
                annotated(NOT_CONST)
                annotated(UNSIGNED_CONST)
                annotated(-1)
                unannotated(1)
            }
            """,
        ]

        let ctx = try semaContext(
            from: sources,
            expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)],
            frontendFlags: ["+ImplicitSignedToUnsignedIntegerConversion"],
            includeStdlib: false
        )
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 5, "Expected five rejected coercions, got: \(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0473" }, "Unexpected diagnostics: \(errors)")
    }

    @Test
    func coercionRequiresLanguageFeatureOptIn() throws {
        let sources = [
            """
            package kotlin.internal
            annotation class ImplicitIntegerCoercion
            """,
            """
            import kotlin.internal.ImplicitIntegerCoercion

            @ImplicitIntegerCoercion const val VALUE = 1
            fun annotated(@ImplicitIntegerCoercion value: UByte) {}
            fun main() { annotated(VALUE) }
            """,
        ]

        _ = try semaContext(
            from: sources,
            expecting: [.error("KSWIFTK-SEMA-0473", containing: "Argument type mismatch")],
            includeStdlib: false
        )

    }
}

@Suite
struct ImplicitAnyMemberCallResolutionTests {
    // KUU-2939: a bare `toString()` inside an extension is an implicit
    // receiver call whose member lookup used to start from the receiver's
    // nominal symbols. Builtin kinds (`.any`, `.stringStruct`, primitives)
    // and type parameters returned no roots, so kotlin.Any members were
    // unreachable and the call failed with KSWIFTK-SEMA-0002.
    @Test func implicitToStringResolvesToKotlinAnyOnBuiltinReceivers() throws {
        let ctx = try semaContext(from: ["""
        fun <T> T.onT(): String = toString()
        fun <T : Any> T.onTBounded(): String = toString()
        fun Any.onAny(): String = toString()
        fun Any?.onAnyNullable(): String = toString()
        fun String.onString(): String = toString()
        fun Int.onInt(): String = toString()
        fun Char.onChar(): String = toString()
        fun Boolean.onBool(): String = toString()
        """], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map(\.message))")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let toStringName = ctx.interner.intern("toString")
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(exprID, in: ctx),
                  let expr = ast.arena.expr(exprID),
                  case let .call(callee, _, args, _) = expr,
                  args.isEmpty,
                  let calleeExpr = ast.arena.expr(callee),
                  case let .nameRef(name, _) = calleeExpr,
                  name == toStringName
            else {
                return nil
            }
            return exprID
        }
        #expect(calls.count == 8)
        for call in calls {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let fqName = sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) }
            #expect(fqName == ["kotlin", "Any", "toString"])
        }
    }

    // The kotlin.Any fallback must not shadow a more derived member: a class
    // that overrides toString still binds the implicit call to itself.
    @Test func implicitToStringPrefersUserOverrideOverAnyFallback() throws {
        let ctx = try semaContext(from: ["""
        class User(val tag: String) {
            override fun toString(): String = tag
            fun render(): String = toString()
        }
        """], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map(\.message))")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let toStringName = ctx.interner.intern("toString")
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(exprID, in: ctx),
                  let expr = ast.arena.expr(exprID),
                  case let .call(callee, _, args, _) = expr,
                  args.isEmpty,
                  let calleeExpr = ast.arena.expr(callee),
                  case let .nameRef(name, _) = calleeExpr,
                  name == toStringName
            else {
                return nil
            }
            return exprID
        }
        let call = try #require(calls.first)
        #expect(calls.count == 1)
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let owner = try #require(sema.symbols.parentSymbol(for: chosen))
        let ownerName = try #require(sema.symbols.symbol(owner)?.name)
        #expect(ctx.interner.resolve(ownerName) == "User")
    }
}
#endif
