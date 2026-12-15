@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct InapplicableMemberExtensionResolutionTests {
    @Test
    func bundledNonGenericExtensionsRemainVisibleBesideMembers() throws {
        let declaration = """
        package sample.library
        class Reader {
            fun readTo(value: Int, count: Long): Int = value
            fun indexOf(value: Int, start: Long = 0L): Long = start
        }
        fun Reader.readTo(value: String, start: Int = 0, end: Int = 1): Int = start
        fun Reader.indexOf(value: String, start: Long = 0L): Long = start
        """
        let usage = """
        import sample.library.*
        fun use(reader: Reader): Long {
            reader.readTo("bytes")
            reader.readTo("bytes", 1, 2)
            reader.readTo(1, 2L)
            reader.indexOf(1)
            return reader.indexOf("pattern", 2L)
        }
        """
        try withTemporaryFile(contents: usage) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            _ = ctx.sourceManager.addFile(
                path: "__bundled_reader.kt",
                contents: Data(declaration.utf8),
                origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Expected bundled extension fallback: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func mixedNumericAndNominalOverloadsContextualizeLiterals() throws {
        let source = """
        class Reader
        fun Reader.find(value: Byte, start: Long = 0L): Long = start
        fun Reader.find(value: String, start: Long = 0L): Long = start
        fun use(reader: Reader): Long = reader.find(1) + reader.find(-1, 2L)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected integer literal contextualization: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func mixedOverloadsMapReorderedNamedArgumentsBeforeContextualizingLiterals() throws {
        let source = """
        fun choose(a: Byte, b: String): String = "byte"
        fun choose(a: String, b: Int): String = "int"
        fun use(): String = choose(b = 1, a = "x")
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected named arguments to drive literal types: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func mixedOverloadsRejectOutOfRangeConstantsAndIntVariables() throws {
        let source = """
        class Reader
        fun Reader.find(value: Byte): Int = 1
        fun Reader.find(value: String): Int = 2
        fun use(reader: Reader, value: Int) {
            reader.find(128)
            reader.find(value)
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.count == 2)
        }
    }

    @Test
    func bundledExtensionsStillRequireImport() throws {
        let declaration = """
        package sample.library
        class Reader { fun readTo(value: Int): Int = value }
        fun Reader.readTo(value: String): Int = 0
        """
        let usage = """
        import sample.library.Reader
        fun use(reader: Reader): Int = reader.readTo("bytes")
        """
        try withTemporaryFile(contents: usage) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            _ = ctx.sourceManager.addFile(
                path: "__bundled_reader.kt",
                contents: Data(declaration.utf8),
                origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError)
        }
    }

    @Test
    func bundledNonGenericExtensionCoexistsWithMemberOverloads() throws {
        let source = """
        import kotlinx.io.Buffer
        import kotlinx.io.Sink
        import kotlinx.io.bytestring.ByteString
        import kotlinx.io.write

        fun use(buffer: Buffer, sink: Sink, bytes: ByteString) {
            buffer.write(bytes)
            sink.write(bytes, 1, 2)
            buffer.write(byteArrayOf(1, 2))
            sink.write(byteArrayOf(1, 2), 1)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected bundled extensions and members to coexist: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func bundledExtensionRequiresAnImportWhenMembersExist() throws {
        let source = """
        import kotlinx.io.Buffer
        import kotlinx.io.bytestring.ByteString

        fun use(buffer: Buffer, bytes: ByteString) {
            buffer.write(bytes)
            buffer.write("not a byte string")
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" }, "Expected an unimported extension to be unavailable: \(ctx.diagnostics.diagnostics)")
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" }, "An unrelated member argument mismatch should keep its precise diagnostic: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func qualifiedCallFallsBackToApplicableExtension() throws {
        let source = """
        class Box {
            fun append(a: Int, b: Int, c: Int): String = "member"
            fun score(value: Int): Int = value + 1
        }
        fun Box.append(value: Int): String = "extension"
        fun Box.score(value: String): Int = score(7)
        fun use(): Int {
            val box = Box()
            box.append(1)
            box.append(1, 2, 3)
            return box.score("x") + box.score(1)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected member and extension overloads to coexist: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func superCallNeverResolvesToExtension() throws {
        let source = """
        open class Base {
            fun h(x: String): Int = 1
        }
        fun Base.h(x: Int): Int = 2
        class D : Base() {
            fun test(): Int = super.h(1)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "super calls must not bind extensions: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func invisibleMemberDoesNotShadowExtension() throws {
        let source = """
        class C {
            private fun g(): Int = 0
        }
        fun C.g(x: Int): Int = x
        fun use(): Int = C().g(2)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "An inaccessible member must not shadow a resolvable extension: \(ctx.diagnostics.diagnostics)")
    }
}

/// KUU-3913: a same-named property that cannot be invoked never occupies the
/// callable namespace, so `name()` keeps resolving callables in outer scopes
/// — the shape behind ktor-http's `allStatusCodes`.
@Suite
struct NonCallablePropertyCallShadowingTests {
    private func bareCallIDs(named name: String, in ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.indices.compactMap { index in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, _) = ast.arena.expr(exprID),
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(calleeName) == name
            else {
                return nil
            }
            return exprID
        }
    }

    private func topLevelFunction(named name: String, in ctx: CompilationContext) throws -> SymbolID {
        let sema = try #require(ctx.sema)
        return try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern(name)]).first { candidate in
            sema.symbols.symbol(candidate)?.kind == .function
        })
    }

    @Test
    func companionMemberPropertyDoesNotShadowTopLevelFunctionCall() throws {
        // The ticket's reproducer: inside the companion initializer the
        // member `val` binds `allStatusCodes` for value reads, but
        // `allStatusCodes()` must still reach the top-level function.
        let ctx = try semaContext(from: """
        class StatusCode {
            companion object {
                public val allStatusCodes: List<StatusCode> = allStatusCodes()
            }
        }
        internal fun allStatusCodes(): List<StatusCode> = listOf(StatusCode())
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let function = try topLevelFunction(named: "allStatusCodes", in: ctx)
        let calls = try bareCallIDs(named: "allStatusCodes", in: ctx)
        #expect(calls.count == 1)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBinding(for: try #require(calls.first))?.chosenCallee == function)
    }

    @Test
    func classMemberPropertyDoesNotShadowTopLevelFunctionCall() throws {
        let ctx = try semaContext(from: """
        class StatusCode {
            val allStatusCodes: List<StatusCode> = allStatusCodes()
        }
        internal fun allStatusCodes(): List<StatusCode> = listOf(StatusCode())
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let function = try topLevelFunction(named: "allStatusCodes", in: ctx)
        let calls = try bareCallIDs(named: "allStatusCodes", in: ctx)
        #expect(calls.count == 1)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBinding(for: try #require(calls.first))?.chosenCallee == function)
    }

    @Test
    func memberPropertyDoesNotShadowTopLevelFunctionInsideMethod() throws {
        // The same rule applies from a member body, not only an initializer.
        let ctx = try semaContext(from: """
        class StatusCode {
            companion object {
                val allStatusCodes: List<StatusCode> = listOf()
                fun probe(): List<StatusCode> = allStatusCodes()
            }
        }
        internal fun allStatusCodes(): List<StatusCode> = listOf(StatusCode())
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let function = try topLevelFunction(named: "allStatusCodes", in: ctx)
        let calls = try bareCallIDs(named: "allStatusCodes", in: ctx)
        #expect(calls.count == 1)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBinding(for: try #require(calls.first))?.chosenCallee == function)
    }

    @Test
    func callableMemberPropertyStillShadowsOuterFunction() throws {
        // A function-typed member `val` IS a call candidate, so the nearer
        // property keeps winning over the outer-tier function.
        let ctx = try semaContext(from: """
        fun f(): Int = 100
        class A {
            val f: () -> Int = { 42 }
            fun test() = f()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let function = try topLevelFunction(named: "f", in: ctx)
        let calls = try bareCallIDs(named: "f", in: ctx)
        #expect(calls.count == 1)
        let sema = try #require(ctx.sema)
        let call = try #require(calls.first)
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee != function)
    }

    /// KUU-3933: the same non-callable-member rule applies inside a secondary
    /// constructor's delegation call `this(...)`, where the class receiver is
    /// not yet available — the arguments still reach the file-scope function
    /// (the kotlinx-datetime `DatePeriod` shape: an `override val` member and
    /// a same-file `private fun` share the name `totalMonths`).
    @Test
    func memberPropertyDoesNotShadowTopLevelFunctionInDelegationCall() throws {
        let ctx = try semaContext(from: """
        abstract class Base { internal abstract val totalMonths: Long }
        class D internal constructor(override val totalMonths: Long, val days: Int) : Base() {
            constructor(y: Int = 0, m: Int = 0, d: Int = 0) : this(totalMonths(y, m), d) {
                val check: Long = totalMonths
            }
        }
        private fun totalMonths(y: Int, m: Int): Long = y * 12L + m
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let function = try topLevelFunction(named: "totalMonths", in: ctx)
        let calls = try bareCallIDs(named: "totalMonths", in: ctx)
        #expect(calls.count == 1)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBinding(for: try #require(calls.first))?.chosenCallee == function)

        // The call-position yield must not leak into value position: the bare
        // `totalMonths` read in the constructor body still binds the member
        // property, not the file-scope function. The arena spans the bundled
        // stdlib too, so match the member property symbol rather than a count.
        let ast = try #require(ctx.ast)
        let propertySymbol = try #require(sema.symbols.lookupAll(fqName: [
            ctx.interner.intern("D"), ctx.interner.intern("totalMonths"),
        ]).first {
            sema.symbols.symbol($0)?.kind == .property
        })
        var callCalleeIDs: Set<ExprID> = []
        var propertyReadIDs: [ExprID] = []
        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(exprID) {
            case let .call(callee, _, _, _):
                callCalleeIDs.insert(callee)
            case let .nameRef(name, _):
                if ctx.interner.resolve(name) == "totalMonths",
                   sema.bindings.identifierSymbol(for: exprID) == propertySymbol
                {
                    propertyReadIDs.append(exprID)
                }
            default:
                break
            }
        }
        #expect(!propertyReadIDs.isEmpty)
        #expect(propertyReadIDs.allSatisfy { !callCalleeIDs.contains($0) })
    }

    /// KUU-4062: `x.f()` can only target a callable member, so a `private`
    /// non-callable property is not a candidate — the call reports the
    /// unresolved-member diagnostic like kotlinc's "cannot be invoked",
    /// not a private-access error. The same gate applies to a private
    /// property inherited from a supertype.
    @Test(arguments: [
        "class A { private val f: Int = 1 }\nfun test(a: A) { a.f() }",
        "open class B { private val f: Int = 1 }\nclass D : B()\nfun test(d: D) { d.f() }",
    ])
    func privateNonCallableMemberPropertyDoesNotReportPrivateAccessOnCall(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: true)
        let codes = ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code)
        #expect(codes.contains("KSWIFTK-SEMA-0024"), "\(ctx.diagnostics.diagnostics)")
        #expect(!codes.contains("KSWIFTK-SEMA-0040"), "\(ctx.diagnostics.diagnostics)")
    }

    /// The gate keeps reporting a genuinely callable `private` property:
    /// a function-typed member (plain or nullable) is a call candidate, so
    /// `x.f()` still reports the private-access error (KUU-4062).
    @Test(arguments: [
        "class A { private val f: () -> Int = { 1 } }\nfun test(a: A) { a.f() }",
        "class A { private val f: (() -> Int)? = null }\nfun test(a: A) { a.f() }",
    ])
    func privateCallableMemberPropertyStillReportsPrivateAccessOnCall(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: true)
        let codes = ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code)
        #expect(codes.contains("KSWIFTK-SEMA-0040"), "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ParenthesizedReceiverSamTests {
    @Test(arguments: [
        ("(Int.() -> String)", true, 0, false),
        ("(() -> String)", false, 0, false),
        ("((Int) -> String)?", false, 1, true),
    ])
    func functionTypedReceiverIsAnAbstractMember(
        receiver: String, hasInnerReceiver: Bool, parameterCount: Int, nullable: Bool
    ) throws {
        let source = "fun interface S { fun \(receiver).accept(): String }"
        let (ast, astContext) = try buildASTModule(from: source, includeStdlib: false)
        let interface = try #require(firstInterfaceDecl(named: "S", in: ast, interner: astContext.interner))
        #expect(interface.memberFunctions.count == 1)
        let function = try #require(firstFunDecl(named: "accept", in: ast, interner: astContext.interner))
        let receiverType = try #require(function.receiverType)
        guard case let .functionType(_, innerReceiver, params, result, isSuspend, isNullable) = ast.arena.typeRef(receiverType) else {
            Issue.record("Expected a function-typed extension receiver")
            return
        }
        #expect((innerReceiver != nil) == hasInnerReceiver)
        #expect(params.count == parameterCount)
        #expect(!isSuspend)
        #expect(isNullable == nullable)
        if case let .named(path, _, _) = ast.arena.typeRef(result) {
            #expect(path.map(astContext.interner.resolve) == ["String"])
        } else {
            Issue.record("Expected String as the receiver function's return type")
        }
        #expect(function.valueParams.isEmpty)
        #expect(function.body == .unit)

        let context = makeBoundIdentityContext(source)
        try runSema(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let method = try #require(context.symbol("S.accept"))
        #expect(sema.symbols.symbol(method)?.flags.contains(.abstractType) == true)
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: method) != nil)
        #expect(sema.symbols.functionSignature(for: method)?.receiverType != nil)
    }

    @Test
    func namedAndAnonymousFunctionReceiversStayDistinctInBlocks() {
        let parsed = parse("""
        class Owner {
            fun (Int.() -> String).member(): String = this(1)
            fun <T> ((T) -> String).generic(value: T): String = this(value)
        }
        fun host() {
            val previous = 1
            fun (Int.() -> String).local(): String = this(1)
            val plain = { fun (): Int = 1 }
            val extension = { fun (() -> String).(): String = this() }
        }
        fun after() = 1
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty, "\(parsed.diagnostics.diagnostics)")
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 5)
    }

    @Test
    func twoAbstractMembersStillFailSamValidation() throws {
        let context = makeBoundIdentityContext("""
        fun interface S {
            fun (Int.() -> String).accept(): String
            fun other(): String
        }
        """)
        try runSema(context)
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0406" })
    }

    @Test
    func samConstructorAndExtensionCallResolve() throws {
        let context = try semaContext(from: """
        fun interface S { fun (Int.() -> String).accept(): String }
        fun makeS(): S = S { this(42) }
        fun callS(s: S): String {
            val receiver: Int.() -> String = { toString() }
            return with(s) { receiver.accept() }
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

@Suite
struct UnaryNotOperatorResolutionTests {
    @Test
    func customNotUsesReceiverTypeAndPreservesItsReturnType() throws {
        let source = """
        class BooleanNotReceiver
        operator fun BooleanNotReceiver.not(): Boolean = true
        fun boxMin(): String = if (!BooleanNotReceiver()) "OK" else "FAIL"
        fun explicitNotControl(): Boolean = BooleanNotReceiver().not()

        class SameNotReceiver
        operator fun SameNotReceiver.not(): SameNotReceiver = this
        fun discardedRepeatedNot() { !!!!!SameNotReceiver() }

        class IntNotReceiver
        operator fun IntNotReceiver.not(): Int = 1
        fun intResult(): Int = !IntNotReceiver()

        fun builtinNot(value: Boolean): Boolean = !value
        """

        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expressions = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case .unaryExpr(.not, _, let range) = expression,
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }

        #expect(expressions.count == 8)
        #expect(expressions.filter { sema.bindings.callBindings[$0] != nil }.count == 7)

        let booleanSymbol = try #require(ctx.symbol("BooleanNotReceiver"))
        let sameSymbol = try #require(ctx.symbol("SameNotReceiver"))
        let booleanReceiverType = sema.types.make(.classType(ClassType(
            classSymbol: booleanSymbol,
            args: [],
            nullability: .nonNull
        )))
        let sameReceiverType = sema.types.make(.classType(ClassType(
            classSymbol: sameSymbol,
            args: [],
            nullability: .nonNull
        )))
        let resultTypes = expressions.compactMap { sema.bindings.exprType(for: $0) }
        #expect(resultTypes.filter { $0 == sema.types.booleanType }.count == 2)
        #expect(resultTypes.filter { $0 == sameReceiverType }.count == 5)
        #expect(resultTypes.filter { $0 == sema.types.intType }.count == 1)
        #expect(expressions.contains { id in
            sema.bindings.callBindings[id].map { binding in
                sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType == booleanReceiverType
            } ?? false
        })
    }

    @Test
    func nonBooleanWithoutNotOperatorIsRejected() throws {
        let source = """
        class UnsupportedReceiver
        fun rejected() = !UnsupportedReceiver()
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: false)
        #expect(diagnosticsForPath(ctx.inputPath(), in: ctx).contains {
            $0.code == "KSWIFTK-SEMA-0002" && $0.severity == .error
        })
    }
}

@Suite
struct ComparisonOperatorChainingTests {
    @Test
    func rejectsRelationalChainsButKeepsEqualityChains() throws {
        let source = """
        fun lessThanChain() = 1 < 2 < 3
        fun lessOrEqualChain() = 1 <= 2 <= 3
        fun greaterThanChain() = 1 > 2 > 3
        fun greaterOrEqualChain() = 1 >= 2 >= 3
        fun equalityChain(): Boolean = 1 == 1 == true
        fun ordinaryComparisons(): Boolean = 1 < 2 && 2 < 3
        """
        var context: CompilationContext?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            context = ctx
        }

        let ctx = try #require(context)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 4, "Expected only the four relational chains to fail, got: \(errors)")
    }
}
