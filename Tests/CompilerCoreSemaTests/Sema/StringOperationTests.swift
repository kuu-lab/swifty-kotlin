@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

/// KUU-568 / KUU-654: String.replaceFirstChar keeps both Char and CharSequence transform overloads.
@Suite
struct StringReplaceFirstCharOverloadTests {
    private let sourcePath = "__bundled_kotlin/text/StringCaseConversion.kt"

    @Test
    func declarationsExposeBothTransformReturnTypes() throws {
        let ctx = try semaContext(from: "fun noop() {}", includeStdlib: true)
        let diagnosticSummary = ctx.diagnostics.diagnostics
            .map { "\($0.code): \($0.message)" }
            .joined(separator: "; ")
        #expect(
            !ctx.diagnostics.hasError,
            "diagnostics: \(diagnosticSummary)"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let charSequenceSymbol = try #require(
            sema.symbols.lookup(fqName: ["kotlin", "CharSequence"].map(interner.intern))
        )
        let charSequenceType = sema.types.make(.classType(ClassType(
            classSymbol: charSequenceSymbol,
            args: [],
            nullability: .nonNull
        )))
        let declarations = sema.symbols.lookupAll(
            fqName: ["kotlin", "text", "replaceFirstChar"].map(interner.intern)
        ).filter { symbolID in
            guard let symbol = sema.symbols.symbol(symbolID),
                  symbol.kind == .function,
                  !symbol.flags.contains(.synthetic),
                  let fileID = sema.symbols.sourceFileID(for: symbolID),
                  let signature = sema.symbols.functionSignature(for: symbolID),
                  signature.receiverType == sema.types.stringType,
                  signature.returnType == sema.types.stringType,
                  signature.parameterTypes.count == 1,
                  case .functionType = sema.types.kind(of: signature.parameterTypes[0])
            else {
                return false
            }
            return ctx.sourceManager.path(of: fileID) == sourcePath
        }

        #expect(declarations.count == 2, "Expected both source-backed replaceFirstChar overloads")
        let transformReturnTypes = Set(declarations.compactMap { symbolID -> TypeID? in
            guard let parameterType = sema.symbols.functionSignature(for: symbolID)?.parameterTypes.first,
                  case let .functionType(transformType) = sema.types.kind(of: parameterType)
            else {
                return nil
            }
            return transformType.returnType
        })
        #expect(transformReturnTypes == Set([sema.types.charType, charSequenceType]))
        #expect(declarations.allSatisfy { symbolID in
            sema.symbols.annotations(for: symbolID).contains {
                KnownCompilerAnnotation.overloadResolutionByLambdaReturnType.matches($0.annotationFQName)
            }
        })
        #expect(declarations.allSatisfy { sema.symbols.externalLinkName(for: $0) == nil })
    }

    @Test
    func callsSelectCharAndCharSequenceTransformOverloads() throws {
        let source = """
        fun uppercase(value: String): String = value.replaceFirstChar { it.uppercase() }
        fun uppercaseChar(value: String): String = value.replaceFirstChar { it.uppercaseChar() }
        fun titlecase(value: String): String = value.replaceFirstChar(Char::titlecase)
        fun lowercase(value: String): String = value.replaceFirstChar { it.lowercase() }
        fun lowercaseChar(value: String): String = value.replaceFirstChar { it.lowercaseChar() }
        fun multiChar(value: String): String = value.replaceFirstChar { "YY" }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let diagnosticSummary = ctx.diagnostics.diagnostics
            .map { "\($0.code): \($0.message)" }
            .joined(separator: "; ")
        #expect(
            !ctx.diagnostics.hasError,
            "diagnostics: \(diagnosticSummary)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFileID = try #require(ctx.sourceManager.fileIDs().first {
            ctx.sourceManager.origin(of: $0) == .user
        })
        let titlecaseRefExprID = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, member, range) = ast.arena.expr(exprID),
                  ctx.interner.resolve(member) == "titlecase",
                  range.start.file == userFileID
            else {
                return nil
            }
            return exprID
        }.first)
        guard case let .symbol(titlecaseTargetID)? = sema.bindings.callableTargets[titlecaseRefExprID],
              let titlecaseTarget = sema.symbols.symbol(titlecaseTargetID)
        else {
            Issue.record("Char::titlecase should bind to a callable target")
            return
        }
        guard let titlecaseRefTypeID = sema.bindings.exprType(for: titlecaseRefExprID),
              case let .functionType(titlecaseRefType) = sema.types.kind(of: titlecaseRefTypeID)
        else {
            Issue.record("Char::titlecase should retain its concrete function type")
            return
        }
        #expect(titlecaseRefType.returnType == sema.types.stringType)
        #expect(titlecaseTarget.fqName.map(ctx.interner.resolve) == ["kotlin", "text", "titlecase"])
        #expect(sema.symbols.functionSignature(for: titlecaseTargetID)?.receiverType == sema.types.charType)
        let charSequenceSymbol = try #require(
            sema.symbols.lookup(fqName: ["kotlin", "CharSequence"].map(ctx.interner.intern))
        )
        let charSequenceType = sema.types.make(.classType(ClassType(
            classSymbol: charSequenceSymbol,
            args: [],
            nullability: .nonNull
        )))
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(exprID),
                  callee == ctx.interner.intern("replaceFirstChar"),
                  range.start.file == userFileID
            else {
                return nil
            }
            return exprID
        }
        let expectedTransformReturnTypes = [
            charSequenceType,
            sema.types.charType,
            charSequenceType,
            charSequenceType,
            sema.types.charType,
            charSequenceType,
        ]

        #expect(calls.count == expectedTransformReturnTypes.count, "Expected six replaceFirstChar calls")
        for (call, expectedReturnType) in zip(calls, expectedTransformReturnTypes) {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let transformParameter = try #require(signature.parameterTypes.first)
            guard case let .functionType(transformType) = sema.types.kind(of: transformParameter) else {
                Issue.record("replaceFirstChar transform should be a function type")
                continue
            }
            #expect(transformType.params == [sema.types.charType])
            #expect(transformType.returnType == expectedReturnType)
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let fileID = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            #expect(ctx.sourceManager.path(of: fileID) == sourcePath)
            #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
        }
    }
}

@Suite
struct StringPlusReceiverTests {
    // KUU-1124: a textual RHS does not provide plus on a primitive receiver.
    @Test(arguments: ["1", "true", "1.5", "1L"])
    func rejectsNonStringReceiver(lhs: String) throws {
        let source = """
        fun literal() = \(lhs) + "x"
        fun string(s: String) = \(lhs) + s
        fun nullableString(s: String?) = \(lhs) + s
        fun sequence(s: CharSequence) = \(lhs) + s
        fun nullableSequence(s: CharSequence?) = \(lhs) + s
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0002" && $0.message.contains("operator 'plus'")
        }
        #expect(errors.count == 5, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = Set(["literal", "string", "nullableString", "sequence", "nullableSequence"])
        let expressions = ast.files.flatMap(\.topLevelDecls).compactMap { declID -> ExprID? in
            guard case let .funDecl(function) = ast.arena.decl(declID),
                  names.contains(ctx.interner.resolve(function.name)),
                  case let .expr(expr, _) = function.body
            else { return nil }
            return expr
        }
        #expect(expressions.count == 5)
        for expr in expressions {
            #expect(sema.bindings.exprTypes[expr] == sema.types.errorType)
        }
    }

    @Test
    func acceptsStringCharAndDeclaredExtensionReceivers() throws {
        let source = """
        fun string(n: Int, b: Boolean, d: Double, l: Long, a: Any?, s: CharSequence): String =
            "x" + n + b + d + l + a + s
        fun nullableString(s: String?): String = s + 1
        fun char(c: Char, s: String): String = c + s
        operator fun Int.plus(s: String): String = s
        fun extension(n: Int, s: String): String = n + s
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nullableStringPlusSelectsApplicableUserOperator() throws {
        let ctx = try semaContext(from: """
        operator fun String?.plus(other: String): String = "CUSTOM"
        fun combine(left: String?, right: String): String = left + right
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let userPlus = try #require(sema.symbols.allSymbols().first { symbol in
            symbol.kind == .function
                && symbol.name == ctx.interner.intern("plus")
                && sema.symbols.sourceFileID(for: symbol.id).map(ctx.sourceManager.origin(of:)) == .user
        })
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == userPlus.id })
    }
}

@Suite
struct StringIndexSearchResolutionTests {
    @Test(arguments: [
        #"value.indexOf(42)"#,
        #"value.lastIndexOf("x", true)"#,
        #"value.lastIndexOf(bogus = "x")"#,
        #"value.indexOf("x")"#,
    ])
    func sourceFreeSearchRequiresAnActualDeclaration(call: String) throws {
        let ctx = try semaContext(
            from: "fun probe(value: String): Int = \(call)",
            expecting: [.anySeverity("KSWIFTK-SEMA-0024")],
            includeStdlib: false
        )
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test
    func sourceFreeSearchStillSelectsLexicalExtensions() throws {
        let ctx = try semaContext(from: """
        fun String.indexOf(marker: Int): Int = marker + 10
        fun String.lastIndexOf(marker: Int): Int = marker + 20
        fun probe(value: String): Int = value.indexOf(marker = 1) + value.lastIndexOf(marker = 2)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let selected = Set(sema.bindings.callBindings.values.compactMap { binding -> String? in
            guard let callee = sema.symbols.symbol(binding.chosenCallee),
                  sema.symbols.sourceFileID(for: callee.id).map(ctx.sourceManager.origin(of:)) == .user
            else {
                return nil
            }
            return ctx.interner.resolve(callee.name)
        })
        #expect(selected == ["indexOf", "lastIndexOf"])
    }
}

@Suite
struct StringBuilderParityTests {
    @Test
    func searchComparableAndTypedNullOverloadsResolve() throws {
        let ctx = try semaContext(from: """
        fun <T : Comparable<T>> compare(first: T, second: T): Int = first.compareTo(second)
        fun parity(builder: StringBuilder) {
            builder.indexOf('b')
            builder.indexOf('B', startIndex = 1, ignoreCase = true)
            builder.lastIndexOf('c')
            builder.lastIndexOf('C', startIndex = 2, ignoreCase = true)
            builder.indexOf("bc")
            builder.lastIndexOf("bc", 2)
            val comparable: Comparable<StringBuilder> = builder
            comparable.compareTo(StringBuilder("xyz"))
            compare(builder, StringBuilder("xyz"))
            listOf(builder, StringBuilder("xyz")).sorted()
            builder.append(null as String?)
            builder.append(null as CharSequence?)
            builder.append(null as Any?)
            builder.append(null as CharArray?)
            builder.append(charArrayOf('x', 'y'))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func bareNullAppendIsAmbiguousWithoutBreakingNullableStringSpecificity() throws {
        let ctx = try semaContext(from: """
        class NullableOverloads {
            fun append(value: String?): Int = 1
            fun append(value: CharSequence?): Int = 2
        }
        fun parity() {
            NullableOverloads().append(null)
            StringBuilder().append(null)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0003")
        #expect(errors.first?.message == "Ambiguous overload resolution.")
    }

    @Test
    func ambiguousMembersDoNotFallBackToApplicableExtensions() throws {
        let ctx = try semaContext(from: """
        class NullableOverloads {
            fun accept(value: String?): Int = 1
            fun accept(value: CharArray?): Int = 2
        }
        fun NullableOverloads.accept(value: Any?): Int = 3
        fun parity() {
            NullableOverloads().accept(null)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0003")
    }
}

@Suite
struct StringMapIndexedNotNullMixedResultTests {
    @Test
    func preservesCharAndNullableIntBranchTypes() throws {
        // Keep the branch types explicit; the nested generic reproducer is
        // covered by the backend and kotlinc differential tests.
        let source = """
        fun main() {
            val digits = mapOf("six" to 6)
            val number: Int? = digits["six"]
            val inferred = "7s".mapIndexedNotNull { _, c ->
                if (c.isDigit()) c else number
            }
            val explicit: List<Any> = "7s".mapIndexedNotNull { _, c ->
                if (c.isDigit()) c else number
            }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let branches = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { id, expr in
            guard sema.bindings.exprType(for: id) != nil else { return false }
            if case .ifExpr = expr { return true }
            return false
        }
        #expect(branches.count == 2)
        for id in branches {
            guard case let .ifExpr(_, thenExpr, elseExpr?, _) = ast.arena.expr(id) else { continue }
            #expect(sema.bindings.exprType(for: thenExpr) == sema.types.charType)
            #expect(sema.bindings.exprType(for: elseExpr) == sema.types.makeNullable(sema.types.intType))
            #expect(sema.bindings.exprType(for: id) == sema.types.nullableAnyType)
        }
    }
}

/// SLOP-010: the source-backed CharSequence iterator is an implementation
/// detail, while the public conversion and iteration extensions remain usable.
@Suite
struct StringCollectionIteratorVisibilityTests {
    @Test
    func testCharSequenceIteratorIsPrivateAndOldNameIsAbsent() throws {
        let ctx = try semaContext(from: """
        fun countCharacters(value: CharSequence): Int {
            var count = 0
            for (character in value) {
                count++
            }
            return count + value.toList().size + value.asIterable().toList().size + value.asSequence().toList().size
        }
        """, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected CharSequence collection conversions to resolve cleanly, got: \(ctx.diagnostics.diagnostics)"
        )

        let sema = try #require(ctx.sema)
        let oldName = ["kotlin", "text", "Ksp409CharSequenceIterator"].map { ctx.interner.intern($0) }
        #expect(sema.symbols.lookupAll(fqName: oldName).isEmpty)

        let newName = ["kotlin", "text", "CharSequenceCharIterator"].map { ctx.interner.intern($0) }
        let iteratorSymbol = try #require(sema.symbols.lookup(fqName: newName))
        let symbol = try #require(sema.symbols.symbol(iteratorSymbol))
        #expect(symbol.kind == .class)
        #expect(symbol.visibility == .private)
        #expect(sema.symbols.externalLinkName(for: iteratorSymbol) == nil)
    }
}

@Suite
struct StringReplaceOverloadShapeTests {
    @Test
    func rejectsMixedCharAndStringArguments() throws {
        let ctx = try semaContext(from: """
        fun invalid(): String = "aXb".replace('X', "Y")
        fun replaceStrings(): String = "aXb".replace("X", "Y")
        fun replaceChars(): String = "aXb".replace('X', 'Y')
        """, expecting: [.error(count: 1)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(!errors.isEmpty, "Expected replace(Char, String) to be rejected")
        #expect(errors.count == 1, "Expected valid String/String and Char/Char controls to remain accepted: \(errors.map { "\($0.code): \($0.message)" })")
    }
}

@Suite
struct StringBlanknessResolutionTests {
    @Test
    func isNullOrBlankRequiresAVisibleDeclaration() throws {
        _ = try semaContext(
            from: "fun probe(value: String?) = value.isNullOrBlank()",
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "isNullOrBlank")],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
    }
}

/// All extension overloads are Kotlin declarations. The JVM bootstrap
/// String.Companion.format member is intentionally a different owner.
@Suite
struct StringFormatDeclarationTests {
    @Test(arguments: [false, true])
    func bootstrapDoesNotRegisterTextFormatExtensions(jvm: Bool) {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        DataFlowSemaPhase().registerSyntheticStringStubs(
            symbols: symbols, types: types, interner: interner, isJVMTarget: jvm
        )
        let extensions = symbols.lookupAll(fqName: ["kotlin", "text", "format"].map(interner.intern))
        #expect(extensions.isEmpty)
        let companion = symbols.lookupAll(fqName: ["kotlin", "String", "Companion", "format"].map(interner.intern))
        #expect(companion.isEmpty == !jvm)
    }

    @Test
    func ordinaryFormatOverloadsKeepLocaleAndVarargSelection() throws {
        let ctx = makeContextFromSources([
            """
            package kotlin.text
            fun String.format(vararg args: Any?): String = "plain"
            fun String.format(locale: java.util.Locale?, vararg args: Any?): String = "locale"
            """,
            """
            import java.util.Locale
            fun ordinary(s: String): String = s.format(1, "a")
            fun positional(s: String, locale: Locale): String = s.format(locale, "a")
            fun named(s: String, locale: Locale?): String = s.format(locale = locale, "a")
            fun safe(s: String?, locale: Locale?): String? = s?.format(locale, "a")
            fun spread(s: String, locale: Locale, items: Array<Any?>): String = s.format(locale, *items)
            """,
        ], includeStdlib: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        var plain = 0
        var withLocale = 0
        for binding in sema.bindings.callBindings.values {
            guard let name = sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve),
                  name == ["kotlin", "text", "format"]
            else { continue }
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            switch signature.parameterTypes.count {
            case 1: plain += 1
            case 2: withLocale += 1
            default: Issue.record("Unexpected format overload")
            }
        }
        #expect(plain == 1)
        #expect(withLocale == 4)
    }
}
