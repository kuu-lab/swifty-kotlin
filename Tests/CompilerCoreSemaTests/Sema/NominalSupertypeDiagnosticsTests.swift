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
