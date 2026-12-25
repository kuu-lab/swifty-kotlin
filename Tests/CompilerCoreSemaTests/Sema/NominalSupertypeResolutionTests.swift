@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NominalSupertypeDiagnosticsTests {}

#if canImport(Testing)
extension NominalSupertypeDiagnosticsTests {
    @Test
    func enumMayImplementInterface() throws {
        let ctx = try makeContext(for: """
            interface Marker
            enum class State : Marker { Ready }
            """)

        assertNoDiagnostic("KSWIFTK-SEMA-0405", in: ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func enumRejectsResolvedClassSupertypeAtItsSourceRange() throws {
        let source = """
            open class Base()
            enum class State : Base() { Ready }
            """
        let ctx = try makeContext(for: source)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0405")
        let declarationStart = try #require(source.range(of: "enum class State")).lowerBound
        let expectedOffset = source.utf8.distance(
            from: source.startIndex,
            to: try #require(source.range(of: "Base()", range: declarationStart ..< source.endIndex)).lowerBound
        )

        #expect(diagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.first?.primaryRange?.start.offset == expectedOffset, "\(diagnostics)")
    }

    @Test
    func enumRejectsEnumClassSupertype() throws {
        let ctx = try makeContext(for: """
            enum class Parent { First }
            enum class Child : Parent { Second }
            """)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0405")

        #expect(diagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.first?.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line } == 2)
    }

    @Test
    func interfaceRejectsClassObjectAndEnumInSourceOrder() throws {
        let source = """
            open class Base
            object Singleton
            enum class Kind { First }
            interface Marker
            interface Invalid :
                Base,
                Marker,
                Singleton,
                Kind
            """
        let ctx = try makeContext(for: source)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0438")
        let lines = diagnostics.compactMap { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        }

        #expect(diagnostics.count == 3, "\(ctx.diagnostics.diagnostics)")
        #expect(lines == [6, 8, 9], "\(diagnostics)")
    }

    @Test
    func unresolvedSupertypeKeepsItsRegularDiagnosticWithoutSupertypeRuleNoise() throws {
        let ctx = try makeContext(for: """
            interface Invalid : Missing
            """)

        assertNoDiagnostic("KSWIFTK-SEMA-0438", in: ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.message.contains("Missing")
        }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func interfaceWithMoreThan4096SupertypesStillReportsTheClassEntry() throws {
        let interfaceNames = (0 ..< 4_096).map { "I\($0)" }
        let source = interfaceNames.map { "interface \($0)" }.joined(separator: "\n") + """

            open class Base
            interface Wide : \(interfaceNames.joined(separator: ", ")), Base
            """
        let ctx = try makeContext(for: source)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0438")
        let expectedOffset = source.utf8.distance(
            from: source.startIndex,
            to: try #require(source.range(of: ", Base", options: .backwards)).lowerBound
        ) + 2

        #expect(diagnostics.count == 1, "\(diagnostics)")
        #expect(diagnostics.first?.primaryRange?.start.offset == expectedOffset, "\(diagnostics)")
    }

    private func makeContext(for source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }
}
#endif

extension NominalSupertypeDiagnosticsTests {

    @Test
    func enumEntryDiagnosticsKeepTheirParentOrderAndDeclarationRanges() throws {
        let source = """
        interface Contract {
            fun nearest(): Int
            fun accepted(): Int
            fun sourceNamesake(value: Int): Int = value
        }
        enum class Choice : Contract {
            ENTRY {
                override val label: Int = 4
                override fun nearest(): Int = 1
                override fun sourceNamesake(): Int = 2
                override fun accepted(): Int = 3
            };
            final override fun nearest(): Int = 5
            override fun accepted(): Int = 6
            val label: Int = 7
        }
        """
        let final = "KSWIFTK-SEMA-FINAL"
        let overridesNothing = "KSWIFTK-SEMA-OVERRIDE-NOTHING"
        let ctx = try semaContext(
            from: source,
            expecting: [.error(final, count: 2), .error(overridesNothing, count: 2)],
            includeStdlib: false
        )
        let diagnostics = ctx.errorDiagnostics
        #expect(diagnostics.map(\.code) == [final, overridesNothing, final, overridesNothing])
        #expect(diagnostics.map(\.message) == [
            "'nearest' in 'Choice' is final and cannot be overridden.",
            "'sourceNamesake' overrides nothing.",
            "'label' in 'Choice' is final and cannot be overridden.",
            "'sourceNamesake' overrides nothing.",
        ])
        let declarations = [
            "override fun nearest(): Int = 1",
            "override fun sourceNamesake(): Int = 2",
            "override val label: Int = 4",
        ]
        var expectedRanges = try declarations.map { declaration in
            let range = try #require(source.range(of: declaration))
            let start = source.utf8.distance(from: source.utf8.startIndex, to: range.lowerBound)
            return start..<(start + declaration.utf8.count)
        }
        let namesakeStart = expectedRanges[1].lowerBound
        expectedRanges.append(namesakeStart..<(namesakeStart + "override".utf8.count))
        let actualRanges = diagnostics.map { $0.primaryRange.map { $0.start.offset..<$0.end.offset } }
        #expect(actualRanges == expectedRanges.map(Optional.some))
    }
}

#if canImport(Testing)
@Suite struct SuperReferenceLeanTests {
    @Test func bindsClassAndQualifiedInterfacesWithLiftedTypeArguments() throws {
        let ctx = try semaContext(from: """
        interface Left<T> { fun leftValue(x: T): T = x }
        interface Right { fun rightValue(): Int = 4 }
        open class Base<T> {
            fun baseValue(x: T): T = x
            fun qualifiedBaseValue(x: T): T = x
        }
        class Child : Left<String>, Base<Int>(), Right {
            fun bareClass(): Int = super.baseValue(1)
            fun qualifiedClass(): Int = super<Base>.qualifiedBaseValue(2)
            fun qualifiedLeft(): String = super<Left>.leftValue("left")
            fun qualifiedRight(): Int = super<Right>.rightValue()
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        try assertSuperReceiver(of: "baseValue", in: ctx, owner: "Base", arguments: [.invariant(sema.types.intType)])
        try assertSuperReceiver(of: "qualifiedBaseValue", in: ctx, owner: "Base", arguments: [.invariant(sema.types.intType)])
        try assertSuperReceiver(of: "leftValue", in: ctx, owner: "Left", arguments: [.invariant(sema.types.stringType)])
        try assertSuperReceiver(of: "rightValue", in: ctx, owner: "Right")
    }

    @Test func selectsTheSuperReceiverBeforeMemberLookup() throws {
        let ctx = try semaContext(from: """
        interface Left
        interface Right
        open class Base<T>
        class Mixed : Left, Base<Int>(), Right {
            fun test() = super.missingOnBase()
        }
        interface InterfacesOnly : Left, Right {
            fun test() = super.missingOnInterface()
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "Unresolved member function 'missingOnBase'"),
            .error("KSWIFTK-SEMA-0024", containing: "Unresolved member function 'missingOnInterface'"),
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        try assertSuperReceiver(of: "missingOnBase", in: ctx, owner: "Base", arguments: [.invariant(sema.types.intType)])
        try assertSuperReceiver(of: "missingOnInterface", in: ctx, owner: "InterfacesOnly")
    }

    @Test func bindsBareAndQualifiedSuperToTheEnumOwningTheEntry() throws {
        let ctx = try semaContext(from: """
        enum class Mode {
            ONLY {
                override fun value(): Int = super.value()
                override fun other(): Int = super<Mode>.other()
            };
            open fun value(): Int = 1
            open fun other(): Int = 2
        }
        """, includeStdlib: false)
        try assertSuperReceiver(of: "value", in: ctx, owner: "Mode")
        try assertSuperReceiver(of: "other", in: ctx, owner: "Mode")
    }

    @Test func reportsMissingClassAndNonDirectQualifier() throws {
        _ = try semaContext(from: """
        interface Root { fun test() = super.missing() }

        open class Ancestor { fun value(): Int = 1 }
        open class Parent : Ancestor()
        class Child : Parent() {
            fun test() = super<Ancestor>.value()
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0052", containing: "Class has no superclass."),
            .error("KSWIFTK-SEMA-0054", containing: "No type 'Ancestor' found in direct supertypes"),
        ], includeStdlib: false)
    }

    @Test func rejectsTheEnumAsItsOwnQualifiedSuperOutsideAnEntry() throws {
        _ = try semaContext(from: """
        enum class Mode {
            ONLY;
            fun test() = super<Mode>.value()
            fun value(): Int = 1
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0054", containing: "No type 'Mode' found in direct supertypes"),
        ], includeStdlib: false)
    }

    private func assertSuperReceiver(
        of member: String,
        in ctx: CompilationContext,
        owner: String,
        arguments: [TypeArg] = []
    ) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let receivers = memberCallExprIDs(named: member, in: ast, interner: ctx.interner).compactMap { call -> ExprID? in
            guard case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(call),
                  case .superRef = ast.arena.expr(receiver)
            else { return nil }
            return receiver
        }
        try #require(receivers.count == 1)
        let type = try #require(sema.bindings.exprType(for: receivers[0]))
        guard case let .classType(receiver) = sema.types.kind(of: type) else {
            Issue.record("Expected a nominal super receiver for \(member)")
            return
        }
        let symbol = try #require(sema.symbols.symbol(receiver.classSymbol))
        #expect(ctx.interner.resolve(symbol.name) == owner)
        #expect(receiver.args == arguments)
    }
}
#endif
