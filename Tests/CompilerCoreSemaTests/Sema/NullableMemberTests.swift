@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct NullableUpperBoundMemberResolutionTests {
    @Test
    func safeCallAndNullCheckUseNonNullUpperBoundView() throws {
        let source = """
        fun <T : Number?> numberToIntSafely(value: T): Int? = value?.toInt()

        fun <T : Number?> numberToIntAfterNullCheck(value: T): Int? =
            if (value == null) null else value.toInt()

        fun <T : Number?> numberToIntAfterElvis(value: T): Int = (value ?: 42).toInt()

        fun numberToIntAfterNullableElvis(value: Number?): Int = (value ?: 42).toInt()

        fun <T : Number> numberToIntAfterNonNullBoundElvis(value: T): Int = (value ?: 42).toInt()

        fun <T : Number?> numberToIntWithoutNullCheck(value: T): Int = value.toInt()
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)

        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 1, "Expected only the unguarded call to fail: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0002")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let toIntName = ctx.interner.intern("toInt")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else {
                return nil
            }
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return name == toIntName ? id : nil
            default:
                return nil
            }
        }.sorted { left, right in
            ast.arena.exprRange(left)!.start.offset < ast.arena.exprRange(right)!.start.offset
        }
        #expect(calls.count == 6)

        let resolvedCalls = calls.compactMap { id in
            sema.bindings.callBinding(for: id).map { (id, $0.chosenCallee) }
        }
        #expect(resolvedCalls.count == 5, "Only the unguarded nullable type-parameter call should fail")
        for (_, callee) in resolvedCalls {
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "Number", "toInt"])
        }
        if let safeCall = calls.first,
           let type = sema.bindings.exprType(for: safeCall)
        {
            #expect(type == sema.types.makeNullable(sema.types.intType))
        } else {
            Issue.record("Expected a typed safe-call expression")
        }
    }

    @Test
    func comparisonOperatorsUseNonNullUpperBoundView() throws {
        let source = """
        class Box<T : Comparable<T>?>(val v: T?) {
            fun isGreaterAfterNullCheck(o: T?): Boolean = v != null && o != null && v > o

            fun isGreaterAfterAssert(o: T?): Boolean = v!! > o!!

            fun isGreaterWithLocals(o: T?): Boolean {
                val a = v
                val b = o
                return a != null && b != null && a > b
            }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Expected nullable Comparable bound comparisons to resolve: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let comparisons = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  case let .binary(op, _, _, _) = expr,
                  op == .greaterThan
            else {
                return nil
            }
            return id
        }
        #expect(comparisons.count == 3)

        let resolved = comparisons.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        #expect(resolved.count == 3)
        for callee in resolved {
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "Comparable", "compareTo"])
        }
    }

    @Test
    func comparisonOperatorsRejectNullableReceiversOnNullableComparableBound() throws {
        let source = """
        class BareBox<T : Comparable<T>?>(val v: T) {
            fun isGreater(o: T): Boolean = v > o
        }
        class NullableBox<T : Comparable<T>?>(val v: T?) {
            fun isGreater(o: T?): Boolean = v > o
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)

            let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
            #expect(errors.count == 2, "Expected both unguarded nullable-bound operators to fail: \(errors)")
            #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0002" })
            #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0026" })
        }
    }

    @Test
    func callableReferenceChecksConcreteUpperBoundTypeArguments() throws {
        let source = """
        interface Cell<E> { val value: E }
        val Cell<Int>.intText: Int get() = value
        val Cell<String>.stringText: String get() = value
        fun <T : Cell<Int>?> probe(x: T) {
            if (x != null) {
                val ok = x::intText
                val bad = x::stringText
            }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)

        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 1, "Expected only the mismatched stringText reference to fail: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0022")
    }
}

@Suite
struct NullableExtensionPropertyDeclarationTests {
    private func context(from sources: [String]) -> CompilationContext {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let paths = sources.indices.map { index in
            directory.appendingPathComponent("input\(index).kt").path
        }
        let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
        for (path, source) in zip(paths, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        return ctx
    }

    @Test
    func nullableExtensionPropertyRegistersItsGetterAndSetter() throws {
        let ctx = context(from: ["""
        class A
        var A?.bar: Int
            get() = 42
            set(value) {}
        """])
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Nullable extension property should type-check: \(errors)")
        let sema = try #require(ctx.sema)
        let property = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("bar")]).first { id in
            sema.symbols.symbol(id)?.kind == .property
                && sema.symbols.hasExtensionPropertyReceiver(id)
        })
        #expect(sema.symbols.extensionPropertyGetterAccessor(for: property) != nil)
        #expect(sema.symbols.extensionPropertySetterAccessor(for: property) != nil)
    }

    @Test
    func nullableExtensionPropertiesCoexistAcrossReceiversAndWithTopLevelProperty() throws {
        let ctx = context(from: ["""
        class A
        class B
        val marker: Int = 0
        val A?.marker: Int get() = 1
        val B?.marker: Int get() = 2
        """])
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Distinct extension receivers and a top-level property may share a name: \(errors)")
    }

    @Test
    func duplicateNullableExtensionPropertyWithSameReceiverIsRejected() throws {
        let ctx = context(from: ["""
        class A
        val A?.marker: Int get() = 1
        val A?.marker: Int get() = 2
        """])
        try runSema(ctx)

        let duplicates = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0001")
        #expect(duplicates.count == 1, "Expected one duplicate declaration diagnostic, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func matchingExpectAndActualNullableExtensionPropertiesStillLink() throws {
        let ctx = context(from: [
            """
            package sample
            expect class A
            expect val A?.marker: Int
            """,
            """
            package sample
            actual class A
            actual val A?.marker: Int get() = 1
            """,
        ])
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "A matching nullable extension property expect/actual pair should link: \(errors)")
    }

}

@Suite
struct NullableComparableSubtypeTests {
    @Test
    func builtinComparableSubtypingPreservesArgumentAndOuterNullability() {
        let types = TypeSystem()
        let comparable = SymbolID(rawValue: 0)
        types.comparableInterfaceSymbol = comparable
        let primitives: [PrimitiveType] = [
            .boolean, .char, .int, .long, .float, .double,
            .uint, .ulong, .ubyte, .ushort, .byte, .short,
        ]
        let builtins = primitives.map { types.make(.primitive($0, .nonNull)) } + [types.stringType]
        for builtin in builtins {
            let nullable = types.makeNullable(builtin)
            let wrongArgument = builtin == types.stringType ? types.intType : types.stringType
            let projections: [TypeArg] = [.invariant(builtin), .in(builtin), .star]
            for projection in projections {
                let nonNullComparable = types.make(.classType(ClassType(
                    classSymbol: comparable, args: [projection], nullability: .nonNull
                )))
                let nullableComparable = types.makeNullable(nonNullComparable)
                #expect(types.isSubtype(builtin, nonNullComparable))
                #expect(types.isSubtype(builtin, nullableComparable))
                #expect(types.isSubtype(nullable, nullableComparable))
                #expect(!types.isSubtype(nullable, nonNullComparable))
                #expect(types.isSubtype(types.nullableNothingType, nullableComparable))
            }
            for argument in [nullable, wrongArgument] {
                let projections: [TypeArg] = [.invariant(argument), .in(argument)]
                for projection in projections {
                    let target = types.make(.classType(ClassType(
                        classSymbol: comparable, args: [projection], nullability: .nullable
                    )))
                    #expect(!types.isSubtype(nullable, target))
                    #expect(!types.isSubtype(builtin, target))
                }
            }
        }
    }

    @Test
    func issueReproducerAndNullableBuiltinParametersAreAccepted() throws {
        let builtins = [
            "Boolean", "Char", "Int", "Long", "Float", "Double",
            "UInt", "ULong", "UByte", "UShort", "Byte", "Short", "String",
        ]
        let assignments = builtins.map { name in
            """
            fun accept\(name)(value: \(name)?) {
                val typed: Comparable<\(name)>? = value
                val projected: Comparable<in \(name)>? = value
                val star: Comparable<*>? = value
            }
            """
        }.joined(separator: "\n")
        let ctx = try semaContext(from: """
        fun main() {
            val i: Int? = 3
            val c: Comparable<Int>? = i
            val s: String? = "x"
            val d: Comparable<in String>? = s
        }
        \(assignments)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun bad(value: Int?) { val result: Comparable<Int> = value }",
        "fun bad(value: String?) { val result: Comparable<in String> = value }",
        "fun bad(value: Int?) { val result: Comparable<Long>? = value }",
        "fun bad(value: String?) { val result: Comparable<in Int>? = value }",
        "fun bad(value: Int?) { val result: Comparable<Int?>? = value }",
        "fun bad(value: String?) { val result: Comparable<in String?>? = value }",
    ])
    func invalidComparableAssignmentsAreRejected(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0468", atLeast: true)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0468", "\(errors)")
    }
}

#if canImport(Testing)
@Suite
struct DefinitelyNullMemberCallDiagnosticTests {
    @Test(arguments: ["write", "writeX"])
    func reportsUnsafeNullableReceiverForDeclaredMemberAfterNullAssignment(callee: String) throws {
        let ctx = makeContextFromSource("""
        class Buf {
            fun write(c: Long) {}
            fun writeX(c: Long) {}
        }
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.\(callee)(1L)
        }
        """, includeStdlib: false)
        try runSema(ctx)
        let diagnostic = try #require(
            ctx.diagnostics.diagnostics.first { $0.code == "KSWIFTK-SEMA-0026" },
            "Expected KSWIFTK-SEMA-0026, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
        #expect(
            diagnostic.message == "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver."
        )
        #expect(
            !ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0002" || $0.code == "KSWIFTK-SEMA-0480" || $0.code == "KSWIFTK-SEMA-0024"
            },
            "Expected the nullable-receiver diagnostic, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }

    @Test func validNullableExtensionStillResolvesAfterNullAssignment() throws {
        let ctx = try semaContext(from: """
        class Buf {
            fun write(c: Long) {}
        }
        fun Buf?.writeX(c: Long) {}
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.writeX(1L)
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("writeX")
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .memberCall(_, callee, _, _, _) = expr, callee == name else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let extensionSymbol = try #require(ctx.symbol("writeX"))
        #expect(binding.chosenCallee == extensionSymbol)
        #expect(binding.parameterMapping == [0: 0])
    }

    @Test func nullableExtensionMissingArgumentKeepsMissingParameterDiagnostic() throws {
        let ctx = makeContextFromSource("""
        class Buf {
            fun write(c: Long) {}
        }
        fun Buf?.writeY(c: Long, d: Long) {}
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.writeY(1L)
        }
        """, includeStdlib: false)
        try runSema(ctx)
        let diagnostic = try #require(
            ctx.diagnostics.diagnostics.first { $0.code == "KSWIFTK-SEMA-0480" },
            "Expected KSWIFTK-SEMA-0480, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
        #expect(diagnostic.message == "No value passed for parameter 'd'.")
        #expect(
            !ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" },
            "Expected the missing-parameter diagnostic to remain, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }

    @Test func genuineMissingMemberStillReportsUnresolvedMember() throws {
        let ctx = makeContextFromSource("""
        class Buf {
            fun write(c: Long) {}
        }
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.missing(1L)
        }
        """, includeStdlib: false)
        try runSema(ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
        #expect(
            !ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" },
            "Expected the lookup diagnostic to remain, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }

    @Test(arguments: ["write", "writeX"])
    func privateDeclaredMemberStillReportsVisibilityAfterNullAssignment(callee: String) throws {
        let ctx = makeContextFromSource("""
        class Buf {
            private fun write(c: Long) {}
            private fun writeX(c: Long) {}
        }
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.\(callee)(1L)
        }
        """, includeStdlib: false)
        try runSema(ctx)
        let diagnostic = try #require(
            ctx.diagnostics.diagnostics.first { $0.code == "KSWIFTK-SEMA-0040" },
            "Expected KSWIFTK-SEMA-0040, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
        #expect(diagnostic.message == "Cannot access '\(callee)': it is private.")
        #expect(
            !ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0002" || $0.code == "KSWIFTK-SEMA-0026"
            },
            "Expected the visibility diagnostic, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }
}

#endif
