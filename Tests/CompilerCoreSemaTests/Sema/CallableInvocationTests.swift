@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing
@testable import CompilerTestSupport

extension CallableReferenceCallByExtensionTests {
    private func checkJVM(_ sources: [String], mode: EmitMode, expectsError: Bool = false) throws {
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: mode, includeStdlib: true)
            if mode.isJVM { try JVMPreparationPhase().run(ctx) }
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError == expectsError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
        }
    }

    @Test(arguments: [EmitMode.jvmJar])
    func jvmStringExtensionsKeepTheirExpectedArgumentAndReturnTypes(mode: EmitMode) throws {
        try checkJVM(["""
        import kotlin.reflect.*
        fun (() -> Int).callBy(label: String): String = "custom:" + label
        fun (() -> Int).withLabel(label: String): String = "control:" + label
        fun <T : String> label(): T = "generic" as T
        fun value(): Int = 42
        fun check() {
            val ref = ::value
            val control: String = ref.withLabel("x")
            val custom: String = ref.callBy("x")
            val generic: String = ref.callBy(label())
            val member: Int = ref.callBy(emptyMap())
            val explicit: Int = ref.callBy(emptyMap<KParameter, Any?>())
            val erased: Any? = (ref as KFunction<*>).callBy(emptyMap())
        }
        """], mode: mode)
    }

    @Test(arguments: [EmitMode.jvmJar])
    func jvmMapExtensionDoesNotDisplaceApplicableReflectiveMember(mode: EmitMode) throws {
        try checkJVM(["""
        import kotlin.reflect.*
        fun (() -> Int).callBy(args: Map<String, Any?>): String = "custom"
        fun value(): Int = 42
        fun check() {
            val ref = ::value
            val custom: String = ref.callBy(emptyMap<String, Any?>())
            val populated: String = ref.callBy(mapOf("label" to 1))
            val member: Int = ref.callBy(emptyMap())
            val explicit: Int = ref.callBy(emptyMap<KParameter, Any?>())
        }
        """], mode: mode)
    }

    @Test(arguments: [EmitMode.jvmJar])
    func jvmExplicitlyImportedExtensionIsVisible(mode: EmitMode) throws {
        try checkJVM(["""
        package extras
        fun (() -> Int).callBy(label: String): String = label
        """, """
        package consumer
        import extras.callBy
        fun value(): Int = 42
        fun check(): String = (::value).callBy("imported")
        """], mode: mode)
    }

    @Test(arguments: [EmitMode.jvmJar])
    func jvmUnimportedExtensionDoesNotBecomeVisible(mode: EmitMode) throws {
        try checkJVM(["""
        package extras
        fun (() -> Int).callBy(label: String): String = label
        """, """
        package consumer
        fun value(): Int = 42
        fun check(): String = (::value).callBy("unimported")
        """], mode: mode, expectsError: true)
    }

    @Test(arguments: [EmitMode.jvmJar])
    func jvmInapplicableExtensionDoesNotAllowAnInvalidMemberMap(mode: EmitMode) throws {
        try checkJVM(["""
        import kotlin.reflect.*
        fun (() -> Int).callBy(label: Boolean): String = "custom"
        fun value(): Int = 42
        fun check() { (::value).callBy(emptyMap<String, Any?>()) }
        """], mode: mode, expectsError: true)
    }
}

extension CallableReferenceCallByContextTests {
    private func check(_ ctx: CompilationContext) throws {
        if ctx.options.emit.isJVM { try JVMPreparationPhase().run(ctx) }
        try runSema(ctx)
    }

    @Test(arguments: [EmitMode.jvmJar])
    func jvmBoundCallByContextualizesEmptyMap(mode: EmitMode) throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.*
        class Sample { fun value(): Int = 42 }
        fun check() {
            val bound = Sample()::value
            val inferred: Int = bound.callBy(emptyMap())
            val explicit: Int = bound.callBy(emptyMap<KParameter, Any?>())
            val cast = bound as KFunction<*>
            val erased: Any? = cast.callBy(emptyMap())
        }
        """, emit: mode, includeStdlib: true)
        try check(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [EmitMode.jvmJar])
    func jvmIncompatibleMapKeyTypeStillReportsAnError(mode: EmitMode) throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.*
        class Sample { fun value(): Int = 42 }
        fun check() {
            val bound = Sample()::value
            bound.callBy(emptyMap<String, Any?>())
        }
        """, emit: mode, includeStdlib: true)
        try check(ctx)
        #expect(ctx.diagnostics.hasError)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
    }
}

@Suite
struct KFunctionDeclaredPropertyTests {
    @Test
    func missingStdlibDoesNotSynthesizeParameters() throws {
        let ctx = makeContextFromSource("""
            import kotlin.reflect.KFunction
            fun inspect(f: KFunction<Int>) = f.parameters
            """, includeStdlib: false)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let parameterName = ctx.interner.intern("parameters")
        for owner in ["KFunction", "KCallable"] {
            let fqName = ["kotlin", "reflect", owner].map(ctx.interner.intern) + [parameterName]
            #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
        }
        #expect(ctx.errorDiagnostics.contains { $0.message.contains("parameters") })
    }

    @Test
    func metadataPropertiesBindToKCallableAndPreserveSafeTypes() throws {
        let ctx = try semaContext(from: """
            import kotlin.reflect.KFunction
            import kotlin.reflect.KParameter
            import kotlin.reflect.KType

            fun inspect(f: KFunction<Int>, optional: KFunction<Int>?) {
                val name: String = f.name
                val returnType: KType = f.returnType
                val isSuspend: Boolean = f.isSuspend
                val parameters: List<KParameter> = f.parameters
                val optionalName: String? = optional?.name
                val optionalReturnType: KType? = optional?.returnType
                val optionalSuspend: Boolean? = optional?.isSuspend
                val optionalParameters: List<KParameter>? = optional?.parameters
            }
            """, includeStdlib: true)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let owner = ["kotlin", "reflect", "KCallable"].map(ctx.interner.intern)
        let names = Set(["name", "returnType", "isSuspend", "parameters"].map(ctx.interner.intern))
        var counts: [InternedString: Int] = [:]
        for (index, expr) in ast.arena.exprs.enumerated() {
            let name: InternedString
            let range: SourceRange
            let isSafe: Bool
            switch expr {
            case let .memberCall(_, callee, _, _, sourceRange):
                (name, range, isSafe) = (callee, sourceRange, false)
            case let .safeMemberCall(_, callee, _, _, sourceRange):
                (name, range, isSafe) = (callee, sourceRange, true)
            default:
                continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user, names.contains(name) else { continue }
            counts[name, default: 0] += 1
            let id = ExprID(rawValue: Int32(index))
            let symbol = try #require(sema.bindings.identifierSymbol(for: id))
            let type = try #require(sema.bindings.exprTypes[id])
            #expect(sema.symbols.symbol(symbol)?.fqName == owner + [name])
            #expect(sema.symbols.symbol(symbol)?.kind == .property)
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            #expect((sema.types.nullability(of: type) == .nullable) == isSafe)
        }
        #expect(counts.count == names.count)
        #expect(counts.values.allSatisfy { $0 == 2 })
    }

    @Test
    func reflectionPropertiesCannotBeInvokedAsFunctions() throws {
        let ctx = makeContextFromSource("""
            import kotlin.reflect.KFunction
            fun invalid(f: KFunction<Int>) {
                f.name()
                f.returnType()
                f.isSuspend()
                f.parameters()
            }
            """, includeStdlib: true)
        try runSema(ctx)
        let lines = Set(ctx.errorDiagnostics.compactMap { diagnostic -> Int? in
            guard let location = diagnostic.primaryRange?.start,
                  ctx.sourceManager.origin(of: location.file) == .user else { return nil }
            return ctx.sourceManager.lineColumn(of: location).line
        })
        #expect(lines == Set(3 ... 6))
    }
}

@Suite
struct KFunctionDeclaredCallTests {
    @Test
    func callBindsToInheritedVarargWithProjectedAndSafeReturnTypes() throws {
        let ctx = try semaContext(from: """
            import kotlin.reflect.KCallable
            import kotlin.reflect.KFunction

            fun inspect(f: KFunction<Int>, optional: KFunction<Int>?, projected: KFunction<*>) {
                val positional: Int = f.call(40)
                val spread: Int = f.call(*arrayOf<Any?>(40))
                val nullable: Int? = optional?.call(40)
                val erased: Any? = projected.call(null)
            }

            fun <T> generic(f: KCallable<T>): T = f.call()
            """, includeStdlib: true)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "KCallable", "call"].map(ctx.interner.intern)
        let declaration = try #require(sema.symbols.lookupAll(fqName: fqName).first {
            sema.symbols.functionSignature(for: $0) != nil
        })
        let signature = try #require(sema.symbols.functionSignature(for: declaration))
        #expect(signature.valueParameterIsVararg == [true])
        #expect(sema.symbols.isSourceBackedSymbol(declaration))

        var count = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let callee: InternedString
            let range: SourceRange
            switch expr {
            case let .memberCall(_, member, _, _, r), let .safeMemberCall(_, member, _, _, r):
                (callee, range) = (member, r)
            default:
                continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user, callee == fqName.last else { continue }
            count += 1
            let id = ExprID(rawValue: Int32(index))
            #expect(sema.bindings.callBinding(for: id)?.chosenCallee == declaration)
        }
        #expect(count == 5)
    }

    @Test
    func declaredCallRejectsUnknownLabelAndFunctionTypeArguments() throws {
        let ctx = makeContextFromSource("""
            import kotlin.reflect.KFunction
            fun invalid(f: KFunction<Int>) {
                f.call(unknown = 1)
                f.call<String>()
            }
            """, includeStdlib: true)
        try runSema(ctx)
        let lines = Set(ctx.errorDiagnostics.compactMap { diagnostic -> Int? in
            guard let location = diagnostic.primaryRange?.start,
                  ctx.sourceManager.origin(of: location.file) == .user else { return nil }
            return ctx.sourceManager.lineColumn(of: location).line
        })
        #expect(lines == [3, 4])
    }
}

@Suite
struct ImmediateCallableInvocationTests {
    @Test func callableArgumentsUseExpectedIntegerLiteralTypes() throws {
        let ctx = try semaContext(from: """
        class Holder(val f: (Byte) -> Int)
        fun parity() {
            val byte: (Byte) -> Int = { 0 }
            val short: (Short) -> Int = { 0 }
            val long: (Long) -> Int = { 0 }
            val unsigned: (UShort) -> Int = { 0 }
            byte(-128)
            byte.invoke(127)
            short(-32768)
            long(1)
            unsigned(65535u)
            Holder(byte).f(-1)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let getterContext = annotatedContextPropertyCompilation()
        try runSema(getterContext)
        #expect(!getterContext.diagnostics.hasError, "\(getterContext.diagnostics.diagnostics)")
        let ast = try #require(getterContext.ast)
        let sema = try #require(getterContext.sema)
        let expectedTypes = ["SegmentReadContextImpl": "SegmentReadContext",
            "SegmentWriteContextImpl": "SegmentWriteContext",
            "BufferIterationContextImpl": "BufferIterationContext"]
        var propertyCount = 0
        for declaration in ast.arena.decls {
            guard case let .propertyDecl(property) = declaration,
                  let expectedName = expectedTypes[getterContext.interner.resolve(property.name)] else { continue }
            propertyCount += 1
            let type = try #require(property.type.flatMap { ast.arena.typeRef($0) })
            guard case let .named(path, arguments, nullable) = type else {
                Issue.record("The property type must remain the declared interface")
                continue
            }
            #expect(path.map { getterContext.interner.resolve($0) } == [expectedName])
            #expect(arguments.isEmpty && !nullable)
            #expect(property.getter?.body != nil && property.getter?.body != .unit)
            #expect((property.annotations + (property.getter?.annotations ?? [])).contains {
                $0.name == "kotlin.jvm.JvmSynthetic" && $0.useSiteTarget == "get"
            })
            let fqName = ["kotlinx", "io", "unsafe", getterContext.interner.resolve(property.name)]
                .map { getterContext.interner.intern($0) }
            let symbol = try #require(sema.symbols.lookup(fqName: fqName))
            let semanticType = try #require(sema.symbols.propertyType(for: symbol))
            guard case let .classType(classType) = sema.types.kind(of: semanticType),
                  let classifier = sema.symbols.symbol(classType.classSymbol) else {
                Issue.record("The callable argument must carry the interface's nominal type")
                continue
            }
            #expect(getterContext.interner.resolve(classifier.name) == expectedName)
        }
        #expect(propertyCount == 3)
        let outProperty = try #require(ast.arena.decls.compactMap { declaration -> PropertyDecl? in
            guard case let .propertyDecl(property) = declaration,
                  getterContext.interner.resolve(property.name) == "out" else { return nil }
            return property
        }.first)
        let outType = try #require(outProperty.type.flatMap { ast.arena.typeRef($0) })
        guard case let .named(outPath, outArguments, outNullable) = outType else {
            Issue.record("A soft-keyword property name must retain its explicit type")
            return
        }
        #expect(outPath.map { getterContext.interner.resolve($0) } == ["Long"])
        #expect(outArguments.isEmpty && !outNullable)
    }

    @Test func callableArgumentsDoNotCoerceNonLiteralsOrOutOfRangeValues() throws {
        let ctx = try semaContext(from: """
        fun parity(value: Int) {
            val byte: (Byte) -> Int = { 0 }
            byte(128)
            byte(-129)
            byte(value)
            byte(1L)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 4)

        let getterContext = annotatedContextPropertyCompilation(includeWrongArgument: true)
        try runSema(getterContext)
        let errors = getterContext.errorDiagnostics
        #expect(errors.count == 1 && errors.first?.code == "KSWIFTK-SEMA-0473",
            "Getter typing must not accept an unrelated Int: \(errors)")
        let range = try #require(errors.first?.primaryRange)
        #expect(getterContext.sourceManager.slice(range) == "17")
    }

    @Test func explicitlyTypedCallableReferenceJoinRejectsWrongArgument() throws {
        let ctx = try semaContext(from: """
        fun parseIntValue(value: String): Int = 42
        fun parseBooleanValue(value: String): Boolean = value == "42"
        fun reject() {
            val parser: (String) -> Any = when (true) {
                true -> ::parseIntValue
                false -> ::parseBooleanValue
            }
            parser(42)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)], includeStdlib: true)

        assertHasDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
    }

    @Test(arguments: [
        "fun main() { val value: Int = with(1) { { 2 } }() }",
        "val value: Int = with(1) { { 2 } }()",
        "fun value(): Int = with(1) { { 2 } }()",
    ])
    func trailingLambdaInvocationIsPreservedInDeclaration(source: String) throws {
        let (ast, _) = try buildASTModule(from: source, includeStdlib: false)
        let invocations = ast.arena.exprs.filter { expr in
            guard case let .call(callee, _, args, _) = expr,
                  args.isEmpty,
                  case let .call(_, _, innerArgs, _) = ast.arena.expr(callee)
            else {
                return false
            }
            return innerArgs.count == 2
        }
        #expect(invocations.count == 1)
    }

    @Test func parenthesizedExpressionOnNextLineRemainsSeparate() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun main() {
            val value = with(1) { 2 }
            (3)
        }
        """, includeStdlib: false)
        let main = try #require(topLevelFunction(named: "main", in: ast, interner: ctx.interner))
        guard case let .block(statements, _) = main.body else {
            Issue.record("Expected a block body")
            return
        }
        #expect(statements.count == 2)
        guard case .intLiteral(3, _) = ast.arena.expr(try #require(statements.last)) else {
            Issue.record("Expected the next-line expression to remain a separate statement")
            return
        }
    }

    @Test func genericCallReturningLambdaDoesNotReceiveInvocationResultType() throws {
        let ctx = try semaContext(from: [
            """
            fun main() {
                val value: Int = with(1) { { 2 } }()
                println(value)
            }
            """
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let main = try #require(topLevelFunction(named: "main", in: ast, interner: ctx.interner))
        guard case let .block(statements, _) = main.body,
              let declaration = statements.first,
              case let .localDecl(_, _, _, initializer?, _, _, _) = ast.arena.expr(declaration),
              case let .call(callee, _, args, _) = ast.arena.expr(initializer),
              case .call = ast.arena.expr(callee)
        else {
            Issue.record("Expected a local initializer invoking the result of with")
            return
        }
        #expect(args.isEmpty)
        #expect(sema.bindings.exprType(for: initializer) == sema.types.intType)
        let calleeType = try #require(sema.bindings.exprType(for: callee))
        guard case let .functionType(functionType) = sema.types.kind(of: calleeType) else {
            Issue.record("Expected with to return a function value")
            return
        }
        #expect(functionType.params.isEmpty)
        #expect(functionType.returnType == sema.types.intType)
    }

    @Test func immediateInvocationInGenericAndDeclarationContexts() throws {
        let ctx = try semaContext(from: [
            """
            fun <T> identity(value: T): T = value
            val topLevel: Int = with(1) { { 3 } }()
            fun expressionBody(): Int = with(1) { { 4 } }()
            fun main() {
                val withArgument: Int = with(1) { { x: Int -> x + 1 } }(6)
                val identityResult: Int = identity { 5 }()
                val runResult: Int = run { { 6 } }()
                val memberResult: Int = 1.let { { 7 } }()
                val stored: () -> Int = with(1) { { 8 } }
                val storedResult: Int = stored()
                val nonFunction: Int = with(1) { 9 }
                val direct: Int = { 10 }()
            }
            """
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func invocationResultStillMustMatchExpectedType() throws {
        let ctx = try semaContext(from: [
            """
            fun main() {
                val value: String = with(1) { { 2 } }()
            }
            """
        ], expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func callableReferencesInWhenJoinUseTheJoinedFunctionType() throws {
        let ctx = try semaContext(from: [
            """
            fun parseIntValue(value: String): Int = 42
            fun parseBooleanValue(value: String): Boolean = value == "42"
            fun joined(): String = when (true) {
                true -> ::parseIntValue
                false -> ::parseBooleanValue
            }("42").toString()
            """
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        // The bundled stdlib is compiled alongside the input, so its own
        // callable references also populate the binding table. Scope the
        // assertions to this file's two references.
        let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, member, _) = ast.arena.expr(exprID),
                  ["parseIntValue", "parseBooleanValue"].contains(ctx.interner.resolve(member))
            else {
                return nil
            }
            return exprID
        }
        try #require(references.count == 2)
        let callableReferenceBindings = try references.map {
            try #require(sema.bindings.callableReferenceBindings[$0])
        }
        let allReferencesAdapted = callableReferenceBindings.allSatisfy { $0.isCallableReferenceAdapter }
        #expect(allReferencesAdapted)
    }

    private func annotatedContextPropertyCompilation(includeWrongArgument: Bool = false) -> CompilationContext {
        let positiveSource = """
        package kotlinx.io.unsafe

        import kotlin.PublishedApi

        annotation class UnsafeIoApi

        class Segment(val next: Segment? = null)

        @UnsafeIoApi
        object UnsafeShape {
            fun readFromHead(head: Segment, readAction: (SegmentReadContext, Segment) -> Int): Int =
                readAction(SegmentReadContextImpl, head)
            fun writeToTail(tail: Segment, writeAction: (SegmentWriteContext, Segment) -> Int): Int =
                writeAction(SegmentWriteContextImpl, tail)
            fun iterate(head: Segment?, iterationAction: (BufferIterationContext, Segment?) -> Unit) {
                iterationAction(BufferIterationContextImpl, head)
            }
            fun iterateAt(s: Segment?, o: Long, iterationAction: (BufferIterationContext, Segment?, Long) -> Unit) {
                iterationAction(BufferIterationContextImpl, s, o)
            }
            fun each(first: Segment?, action: (SegmentReadContext, Segment) -> Unit) {
                var curr: Segment? = first
                while (curr != null) {
                    action(SegmentReadContextImpl, curr)
                    curr = curr.next
                }
            }
        }

        @UnsafeIoApi
        interface SegmentReadContext {}
        @UnsafeIoApi
        interface SegmentWriteContext {}
        @UnsafeIoApi
        interface BufferIterationContext : SegmentReadContext {}

        @UnsafeIoApi
        @PublishedApi
        @get:kotlin.jvm.JvmSynthetic
        internal val SegmentReadContextImpl: SegmentReadContext
            get() = SegmentReadContextSingleton
        private object SegmentReadContextSingleton : SegmentReadContext {}

        @UnsafeIoApi
        @PublishedApi
        @get:kotlin.jvm.JvmSynthetic
        internal val SegmentWriteContextImpl: SegmentWriteContext
            get() = SegmentWriteContextSingleton
        private object SegmentWriteContextSingleton : SegmentWriteContext {}

        @UnsafeIoApi
        @PublishedApi
        @get:kotlin.jvm.JvmSynthetic
        internal val BufferIterationContextImpl: BufferIterationContext
            get() = BufferIterationContextSingleton
        private object BufferIterationContextSingleton : BufferIterationContext {}

        public val out: Long get() = 1
        """
        let wrongSource = """
        fun rejectUnrelated(action: (SegmentReadContext, Segment) -> Int, segment: Segment): Int =
            action(17, segment)
        """
        let sources = [
            "package kotlin.jvm\nannotation class JvmSynthetic",
            "package kotlin\nannotation class PublishedApi",
            positiveSource + (includeWrongArgument ? "\n" + wrongSource : ""),
        ]
        let paths = sources.indices.map { "/annotated-getter/part\($0).kt" }
        let context = makeCompilationContext(inputs: paths, includeStdlib: false)
        for (path, contents) in zip(paths, sources) {
            _ = context.sourceManager.addFile(path: path, contents: Data(contents.utf8))
        }
        return context
    }
}
