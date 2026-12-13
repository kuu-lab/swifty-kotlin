#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct DeclarationVisibilityTests {
    @Test(arguments: [
        (Modifiers([]), Visibility.public),
        (Modifiers([.public]), Visibility.public),
        (Modifiers([.internal]), Visibility.internal),
        (Modifiers([.private]), Visibility.private),
        (Modifiers([.protected]), Visibility.protected),
        (Modifiers([.private, .public]), Visibility.private),
        (Modifiers([.internal, .protected]), Visibility.internal),
        (Modifiers([.protected, .final]), Visibility.protected),
        (Modifiers([.final]), Visibility.public),
    ])
    func effectiveVisibilityDecodesLeanPlanAndIgnoresNonVisibilityBits(
        modifiers: Modifiers,
        expected: Visibility
    ) {
        #expect(Visibility(modifiers: modifiers) == expected)
    }

    @Test func topLevelPropertyVisibilityConflictsAndProtectedApplicability() throws {
        let source = """
        protected var p0: Int = 0
        protected private var p1: Int = 0
        protected internal public private var p2: Int = 0
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        let file = try #require(ast.sortedFiles.first)
        try #require(file.topLevelDecls.count == 3)
        #expect(ctx.diagnostics.diagnostics.isEmpty)

        func validateProperty(at index: Int) throws -> (PropertyDecl, [Diagnostic]) {
            let declID = file.topLevelDecls[index]
            guard case let .propertyDecl(property)? = ast.arena.decl(declID) else {
                Issue.record("Expected property p\(index)")
                throw CancellationError()
            }
            let diagnostics = DiagnosticEngine()
            DeclarationPositionValidator(astArena: ast.arena, interner: ctx.interner, diagnostics: diagnostics)
                .validate(declID: declID, site: .file)
            return (property, diagnostics.diagnostics)
        }

        let (p0, d0) = try validateProperty(at: 0)
        #expect(d0 == [
            error(
                "KSWIFTK-SEMA-0400",
                "modifier 'protected' is not applicable to 'top level property with backing field'.",
                p0.range
            ),
        ])

        let (p1, d1) = try validateProperty(at: 1)
        #expect(d1 == [
            error("KSWIFTK-SEMA-0402", "modifier 'private' is incompatible with 'protected'.", p1.range),
            error("KSWIFTK-SEMA-0402", "modifier 'protected' is incompatible with 'private'.", p1.range),
        ])

        let (p2, d2) = try validateProperty(at: 2)
        #expect(d2 == [
            error("KSWIFTK-SEMA-0402", "modifier 'private' is incompatible with 'public'.", p2.range),
            error("KSWIFTK-SEMA-0402", "modifier 'public' is incompatible with 'private'.", p2.range),
            error("KSWIFTK-SEMA-0402", "modifier 'internal' is incompatible with 'private'.", p2.range),
            error("KSWIFTK-SEMA-0402", "modifier 'protected' is incompatible with 'private'.", p2.range),
        ])
    }

    @Test func overrideAccessorVisibilityAndDeclarationBoundary() throws {
        let source = """
        class C {
            override var p0: Int = 0
                private get() = field
                public set(value) { field = value }
            override var p1: Int = 0
                public get() = field
                internal set(value) { field = value }
            override var p2: Int = 0
                protected get() = field
                private set(value) { field = value }
            fun after() = 1
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)

        let classID = try #require(ast.sortedFiles.first?.topLevelDecls.first)
        guard case let .classDecl(owner)? = ast.arena.decl(classID),
              let afterID = owner.memberFunctions.first,
              case let .funDecl(after)? = ast.arena.decl(afterID) else {
            Issue.record("Expected class C and its following function")
            return
        }
        #expect(ctx.interner.resolve(after.name) == "after")
        try #require(owner.memberProperties.count == 3)

        func validate(
            propertyAt index: Int,
            inherited: Visibility?
        ) throws -> (PropertyDecl, [Diagnostic]) {
            let declID = owner.memberProperties[index]
            guard case let .propertyDecl(property)? = ast.arena.decl(declID) else {
                Issue.record("Expected property p\(index)")
                throw CancellationError()
            }
            let diagnostics = DiagnosticEngine()
            DeclarationPositionValidator(
                astArena: ast.arena,
                interner: ctx.interner,
                diagnostics: diagnostics,
                inheritedPropertyVisibility: { _ in inherited }
            ).validate(declID: declID, site: .nominal(.init(kind: .class, isLocal: false, ownerModifiers: [])))
            return (property, diagnostics.diagnostics)
        }

        let (p0, d0Unresolved) = try validate(propertyAt: 0, inherited: nil)
        let p0Getter = try #require(p0.getter)
        let p0Setter = try #require(p0.setter)
        #expect(p0Getter.visibility == .private)
        #expect(p0Setter.visibility == .public)
        #expect(d0Unresolved == [
            error("KSWIFTK-SEMA-0476", "getter visibility must be the same as property visibility.", p0Getter.range),
        ])

        let (p1, d1Unresolved) = try validate(propertyAt: 1, inherited: nil)
        #expect(d1Unresolved.isEmpty)

        let (_, d1Protected) = try validate(propertyAt: 1, inherited: .protected)
        let p1Getter = try #require(p1.getter)
        let p1Setter = try #require(p1.setter)
        #expect(d1Protected == [
            error("KSWIFTK-SEMA-0476", "getter visibility must be the same as property visibility.", p1Getter.range),
            error("KSWIFTK-SEMA-0477", "setter visibility cannot be more permissive than property visibility.", p1Setter.range),
        ])

        let (p2, d2Protected) = try validate(propertyAt: 2, inherited: .protected)
        let p2Setter = try #require(p2.setter)
        #expect(d2Protected.isEmpty)
        #expect(p2Setter.range.end.offset < after.range.start.offset)
    }

    private func error(_ code: String, _ message: String, _ range: SourceRange) -> Diagnostic {
        Diagnostic(severity: .error, code: code, message: message, primaryRange: range, secondaryRanges: [])
    }
}
#endif
