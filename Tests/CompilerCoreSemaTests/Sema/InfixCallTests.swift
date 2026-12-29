@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct InfixCallModifierTests {
    @Test
    func rejectsNonInfixFunctionsAfterResolution() throws {
        TestStdlibCache.shared.prepare()
        let libraryPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let source = """
        class N(val v: Int) { fun add(o: N) = N(v + o.v) }
        fun Int.join(other: Int): Int = this + other
        fun join(a: Int, b: Int): Int = a + b
        fun rejected() {
            N(2) add N(3)
            2 join 3
            setOf(1) plus 2
            2 plus 3
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0307", atLeast: true)], includeStdlib: true, stdlibLibraryPath: libraryPath)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 4, "Unexpected diagnostics: \(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0307" })
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for id in ast.arena.snapshot().infixCallExpressions {
            guard ctx.sourceManager.path(of: try #require(ast.arena.exprRange(id)).start.file) == ctx.inputPath() else { continue }
            #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
        }
    }

    @Test
    func acceptsInfixDeclarationsOverridesAndOrdinaryCalls() throws {
        TestStdlibCache.shared.prepare()
        let libraryPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let source = """
        open class Base { open infix fun add(n: Int): Int = n }
        class Derived : Base() { override fun add(n: Int): Int = n + 1 }
        class N { fun add(n: Int): Int = n }
        infix fun Int.join(other: Int): Int = this + other
        fun accepted() {
            Derived() add 2
            2 join 3
            N().add(3)
            setOf(1).plus(2)
            2.plus(3)
            1 and 2
            1 shl 2
            1u xor 2u
            true and false
            val anonymous = object : Base() { override fun add(n: Int): Int = n }
            anonymous add 2
            1 to 2
            setOf(1) union setOf(2)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: libraryPath)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let data = try JSONEncoder().encode(ast.arena.snapshot())
        let restored = ASTArena(snapshot: try JSONDecoder().decode(ASTArenaSnapshot.self, from: data))
        #expect(restored.snapshot().infixCallExpressions == ast.arena.snapshot().infixCallExpressions)
    }

    @Test
    func primitiveInfixCallsUseTheSelectedDeclarationsModifier() throws {
        let source = """
        infix fun Int.and(other: String): String = other
        infix fun Int.floorDiv(other: String): String = other
        fun declaredOperators(value: UInt): UInt {
            val bit: Int = 1 and 2
            val condition: Boolean = true xor false
            val shift: Long = 1L ushr 2
            val custom: String = 1 and "custom"
            val quotient: String = 1 floorDiv "custom"
            return value shl 2
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.snapshot().infixCallExpressions
        #expect(calls.count == 6)
        var floorDivCalls = 0
        for id in calls {
            let callee = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            #expect(sema.symbols.symbol(callee)?.flags.contains(.infixFunction) == true)
            if case let .memberCall(_, name, _, _, _) = ast.arena.expr(id),
               name == ctx.interner.intern("floorDiv")
            {
                floorDivCalls += 1
                let symbol = try #require(sema.symbols.symbol(callee))
                let site = try #require(symbol.declSite)
                #expect(ctx.sourceManager.origin(of: site.start.file) == .user)
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            }
        }
        #expect(floorDivCalls == 1)
    }

    @Test
    func comparableDeclarationAllowsInfixAndOrdinaryCalls() throws {
        let source = """
        class Ordered(val value: Int): Comparable<Ordered> {
            override fun compareTo(other: Ordered): Int = value.compareTo(other.value)
        }
        class Explicit {
            infix fun compareTo(other: Explicit): Int = 0
        }
        infix fun UInt.sameAs(other: UInt): Boolean = this == other
        fun <T: Comparable<T>> generic(a: T, b: T): Int = a compareTo b
        fun accepted(i: Int, byte: Byte, ub: UByte, us: UShort, ui: UInt, ul: ULong,
                     text: String, ordered: Ordered, explicit: Explicit) {
            i compareTo 1
            byte compareTo byte
            ub compareTo ub
            us compareTo us
            ui compareTo 1u
            ul compareTo 1uL
            text compareTo "a"
            ordered compareTo ordered
            explicit compareTo explicit
            ui.compareTo(1u)
            ul.compareTo(1uL)
            ui sameAs 1u
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let comparable = try #require(sema.types.comparableInterfaceSymbol)
        let compareTo = ctx.interner.intern("compareTo")
        let declaration = try #require(sema.symbols.lookupAll(
            fqName: [ctx.interner.intern("kotlin"), ctx.interner.intern("Comparable"), compareTo]
        ).first)
        #expect(sema.symbols.parentSymbol(for: declaration) == comparable)
        #expect(sema.symbols.isSourceBackedSymbol(declaration))
        #expect(sema.symbols.symbol(declaration)?.flags.contains(.infixFunction) == true)
        var compareCalls = 0
        var inherited = 0
        for id in ast.arena.snapshot().infixCallExpressions {
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .memberCall(_, name, _, _, _) = ast.arena.expr(id),
                  name == compareTo
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.symbol(binding.chosenCallee)?.flags.contains(.infixFunction) == true)
            #expect(sema.bindings.exprType(for: id) == sema.types.intType)
            if sema.symbols.parentSymbol(for: binding.chosenCallee) == comparable { inherited += 1 }
            compareCalls += 1
        }
        #expect(compareCalls == 10)
        #expect(inherited > 0)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(diagnosticsForPath(ctx.inputPath(), in: ctx))")
    }

    @Test
    func comparableInfixEligibilityDoesNotApplyToUnrelatedMethods() throws {
        let source = """
        class Plain { fun compareTo(other: Plain): Int = 0 }
        class OperatorOnly { operator fun compareTo(other: OperatorOnly): Int = 0 }
        fun reverse(l: Long, i: Int) {
            l compareTo i
            l.compareTo(i)
        }
        fun rejected(plain: Plain, op: OperatorOnly, i: Int, l: Long,
                     ub: UByte, us: UShort, ui: UInt, ul: ULong) {
            plain compareTo plain
            op compareTo op
            // Warm dotted numeric compatibility bindings before infix
            // applicability; the receiver-owned anchor must not reuse them.
            i.compareTo(l)
            i compareTo l
            ub.compareTo(us)
            ub compareTo us
            ui.compareTo(ul)
            ui compareTo ul
            ul.compareTo(ui)
            ul compareTo ui
            ui compareTo "not unsigned"
            ui.compareTo("not unsigned")
            ul compareTo "not unsigned"
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0307", atLeast: true)], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 10, "Unexpected diagnostics: \(errors)")
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0307" }.count >= 2)
    }

    @Test
    func topLevelFunctionsRemainRejected() throws {
        let source = """
        fun join(a: Int, b: Int): Int = a + b
        fun rejected() { 2 join 3 }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func softKeywordNamedFunctionStillRequiresInfixModifier() throws {
        let source = """
        class A { fun infix(s: String): String = s }
        fun rejected() { A() infix "K" }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0307", atLeast: true)], includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0307")
    }

    @Test
    func memberExtensionsRequireInfix() throws {
        let source = """
        class Scope {
            fun Int.combine(n: Int): Int = this + n
            infix fun Int.merge(n: Int): Int = this + n
            fun sample() {
                1 combine 2
                1 merge 2
                1.combine(2)
            }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0307", atLeast: true)], includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0307")
    }

    @Test
    func localExtensionsPreserveInfixModifier() throws {
        let source = """
        fun sample() {
            infix fun Int.merge(n: Int): Int = this + n
            fun Int.combine(n: Int): Int = this + n
            1 merge 2
            1 combine 2
            1.combine(2)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0307", atLeast: true)], includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0307")
    }

    @Test
    func anonymousOverridesInheritOnlyFromMatchingOverloads() throws {
        let source = """
        open class Base {
            open infix fun add(n: Int): Int = n
            open fun add(n: String): String = n
        }
        fun sample() {
            val anonymous = object : Base() {
                override fun add(n: Int): Int = n
                override fun add(n: String): String = n
            }
            anonymous add 2
            anonymous add "text"
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)], includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0473")
    }

    @Test
    func excludesNonInfixOverloadsBeforeApplicability() throws {
        let source = """
        class N {
            infix fun add(n: Int): Int = n
            fun add(n: String): String = n
        }
        fun accepted(n: N) { n add 1 }
        fun rejected(n: N) { n add "text" }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)], includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 1)
        #expect(errors.first?.code == "KSWIFTK-SEMA-0473")
    }
}

@Suite
struct InfixCallEligibilityTests {
    @Test
    func infixCalleeGateAcceptsSimpleIdentifierKeywordsOnly() {
        #expect(TokenKind.keyword(.infix).isLabelName)
        #expect(!TokenKind.keyword(.as).isLabelName)
        #expect(!TokenKind.keyword(.in).isLabelName)
        #expect(!TokenKind.keyword(.is).isLabelName)
    }

    @Test
    func resolvesFunctionNamedInfixAsInfixCallee() throws {
        let source = """
        class A {
            infix fun infix(s: String): String = "O" + s
        }
        fun box(): String = A() infix "K"
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.snapshot().infixCallExpressions
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        guard case let .memberCall(_, callee, _, _, _) = ast.arena.expr(call) else {
            Issue.record("Expected the soft-keyword callee to remain an infix member call")
            return
        }
        #expect(ctx.interner.resolve(callee) == "infix")
        let binding = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(ctx.interner.resolve(symbol.name) == "infix")
    }

    @Test
    func selectsEligibleExtensionsBeforeOrdinaryMembers() throws {
        TestStdlibCache.shared.prepare()
        let libraryPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let source = """
        class Token { fun select(other: Token): String = "member" }
        infix fun Token.select(other: Token): String = "extension"
        class InfixToken { infix fun select(other: InfixToken): String = "member" }
        infix fun InfixToken.select(other: InfixToken): String = "extension"
        class ExtensionToken
        infix fun ExtensionToken.select(other: ExtensionToken): String = "extension"
        fun minimal(): String = Token() select Token()
        fun explicit(): String = Token().select(Token())
        fun member(): String = InfixToken() select InfixToken()
        fun extensionOnly(): String = ExtensionToken() select ExtensionToken()
        """
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: libraryPath)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let selected = sema.bindings.callBindings.compactMap { id, binding -> (Int, String)? in
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  ctx.interner.resolve(symbol.name) == "select"
            else { return nil }
            return (range.start.offset, symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }.sorted { $0.0 < $1.0 }.map { $0.1 }
        #expect(selected == ["select", "Token.select", "InfixToken.select", "select"])
    }

    @Test
    func nonInfixLocalAndDispatchExtensionsDoNotHideEligibleOuterExtensions() throws {
        let source = """
        class Token { fun select(other: Token): String = "member" }
        infix fun Token.select(other: Token): String = "outer"
        fun local(): String {
            fun Token.select(other: Token): String = "local"
            return Token() select Token()
        }
        class Scope {
            fun Token.select(other: Token): String = "dispatch"
            fun sample(): String = Token() select Token()
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        for id in ast.arena.snapshot().infixCallExpressions {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["select"])
            #expect(!symbol.flags.contains(.localFunction))
        }
    }

    @Test(arguments: [
        "class Other; infix fun Other.select(other: Token): String = \"wrong receiver\"",
        "infix fun Token.select(other: Int): String = \"wrong argument\"",
        "interface Allowed; infix fun <T : Allowed> Token.select(other: T): String = \"bound\""
    ])
    func rejectsInapplicableOrAmbiguousInfixExtensions(extensionDeclaration: String) throws {
        let source = """
        class Token { fun select(other: Token): String = "member" }
        \(extensionDeclaration)
        fun sample() { Token() select Token() }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.snapshot().infixCallExpressions.first)
        #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
    }

    @Test
    func ambiguousEligibleExtensionsRemainAmbiguous() throws {
        let source = """
        interface Left
        interface Right
        class Token : Left, Right { fun select(other: Token): String = "member" }
        infix fun Left.select(other: Token): String = "left"
        infix fun Right.select(other: Token): String = "right"
        fun sample() { Token() select Token() }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)], includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0003")
    }

    /// KUU-3795: the statement after a call-receiver infix line
    /// (`f() op operand`) used to be merged into the infix's statement
    /// group and dropped from the function body entirely. The local was
    /// never registered, so later references cascaded into
    /// `SEMA-0022` unresolved-reference or `SEMA-0309` reports that
    /// resolved to a same-named member function. The failing initializer
    /// must leave the following local in scope and only report the
    /// primary error.
    @Test
    func localAfterCallReceiverInfixStaysInScopeThroughInitializerErrors() throws {
        let source = """
        class B {
            private fun rootSize() = 0
            fun g(): Int {
                val leafCount = rootSize() shr LOG
                val iter = leafBufferIterator(leafCount)
                return iter
            }
            private fun leafBufferIterator(index: Int): Int = index
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.message.contains("'LOG'") },
                "Expected the primary unresolved-LOG diagnostic, got: \(errors)")
        #expect(!errors.contains { $0.message.contains("'iter'") },
                "iter must stay in scope after the failing initializer, got: \(errors)")
        #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0309" },
                "Following locals must not collapse onto member functions, got: \(errors)")
    }

    /// Same KUU-3795 boundary with the following local shadowing a member
    /// function name: `val leafBufferIterator` was swallowed, so
    /// `return leafBufferIterator` fell back to the member function and
    /// produced `SEMA-0309` instead of returning the local's value.
    @Test
    func shadowingLocalAfterCallReceiverInfixDoesNotResolveToMemberFunction() throws {
        let source = """
        class B {
            private fun rootSize() = 0
            fun g(): Int {
                val leafCount = rootSize() shr LOG
                val leafBufferIterator = leafBufferIterator(1)
                return leafBufferIterator
            }
            private fun leafBufferIterator(index: Int): Int = index
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            let errors = ctx.errorDiagnostics
            #expect(errors.contains { $0.message.contains("'LOG'") },
                    "Expected the primary unresolved-LOG diagnostic, got: \(errors)")
            #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0309" },
                    "leafBufferIterator must resolve to the local, not the member function, got: \(errors)")
            #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0022" && $0.message.contains("'leafBufferIterator'") },
                    "leafBufferIterator must be a visible local, got: \(errors)")
        }
    }

    @Test
    func privateInfixExtensionRemainsInaccessibleAcrossFiles() throws {
        try withTemporaryFile(contents: """
        class Token { fun select(other: Token): String = "member" }
        private infix fun Token.select(other: Token): String = "extension"
        """) { declarations in
            try withTemporaryFile(contents: "fun sample() { Token() select Token() }") { usage in
                let ctx = makeCompilationContext(inputs: [declarations, usage], includeStdlib: false)
                try runSema(ctx)
                #expect(ctx.diagnostics.hasError)
            }
        }
    }
}
