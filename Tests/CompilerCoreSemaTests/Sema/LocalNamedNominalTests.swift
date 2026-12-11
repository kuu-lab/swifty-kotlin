#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct LocalNamedNominalTypingTests {

    private func renderDiagnostics(_ ctx: CompilationContext) -> String {
        ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" }.joined(separator: " | ")
    }

    private func memberFunction(
        named name: String,
        ofClass className: String,
        in ast: ASTModule,
        interner: StringInterner
    ) -> FunDecl? {
        for file in ast.files {
            for declID in file.topLevelDecls {
                guard let decl = ast.arena.decl(declID),
                      case let .classDecl(classDecl) = decl,
                      interner.resolve(classDecl.name) == className
                else {
                    continue
                }
                for memberDeclID in classDecl.memberFunctions {
                    guard let memberDecl = ast.arena.decl(memberDeclID),
                          case let .funDecl(function) = memberDecl,
                          interner.resolve(function.name) == name
                    else {
                        continue
                    }
                    return function
                }
            }
        }
        return nil
    }

    private func localNominalDeclExpr(
        in statements: [ExprID],
        ast: ASTModule
    ) -> (exprID: ExprID, declID: DeclID)? {
        for exprID in statements {
            guard let expr = ast.arena.expr(exprID) else {
                continue
            }
            if case let .localNominalDecl(declID, _) = expr {
                return (exprID, declID)
            }
        }
        return nil
    }

    private func memberCallReceiver(
        for exprID: ExprID,
        ast: ASTModule
    ) -> ExprID? {
        guard let expr = ast.arena.expr(exprID),
              case let .memberCall(receiver, _, _, _, _) = expr
        else {
            return nil
        }
        return receiver
    }

    private func findMemberCall(
        named name: String,
        in exprIDs: [ExprID],
        ast: ASTModule,
        interner: StringInterner
    ) -> ExprID? {
        for exprID in exprIDs {
            if let match = findMemberCall(named: name, exprID: exprID, ast: ast, interner: interner) {
                return match
            }
        }
        return nil
    }

    private func findMemberCall(
        named name: String,
        exprID: ExprID,
        ast: ASTModule,
        interner: StringInterner
    ) -> ExprID? {
        guard let expr = ast.arena.expr(exprID) else {
            return nil
        }
        switch expr {
        case let .memberCall(receiver, callee, _, args, _):
            if args.isEmpty, interner.resolve(callee) == name {
                return exprID
            }
            if let nested = findMemberCall(named: name, exprID: receiver, ast: ast, interner: interner) {
                return nested
            }
            for arg in args {
                if let nested = findMemberCall(named: name, exprID: arg.expr, ast: ast, interner: interner) {
                    return nested
                }
            }
            return nil
        case let .call(callee, _, args, _):
            if let nested = findMemberCall(named: name, exprID: callee, ast: ast, interner: interner) {
                return nested
            }
            for arg in args {
                if let nested = findMemberCall(named: name, exprID: arg.expr, ast: ast, interner: interner) {
                    return nested
                }
            }
            return nil
        case let .blockExpr(statements, trailingExpr, _):
            for statement in statements {
                if let nested = findMemberCall(named: name, exprID: statement, ast: ast, interner: interner) {
                    return nested
                }
            }
            if let trailingExpr,
               let nested = findMemberCall(named: name, exprID: trailingExpr, ast: ast, interner: interner)
            {
                return nested
            }
            return nil
        default:
            return nil
        }
    }

    @Test(arguments: [
        "class Writer { fun write(value: Unit = run { args = Args(null) }) {} }; Writer().write()",
        "class Writer(value: Unit = run { args = Args(null) }); Writer()",
        "class Writer { constructor(value: Unit = kotlin.run { args = Args(null) }) {} }; Writer()",
        "class Writer(value: Unit) { constructor() : this(kotlin.run { args = Args(null) }) }; Writer()",
        "class Writer { fun read(value: Int = run { args = Args(null); 4 }): Int = value }; Writer().read()",
    ])
    func testLocalClassDefaultAndDelegationCapture(_ declaration: String) throws {
        let source = KotlinSourceFixtures.localNamedNominalTypingSource(declaration: declaration)
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            #expect(!diagnosticsForPath(paths[0], in: ctx).contains { $0.severity == .error },
                    "Unexpected diagnostics: \(renderDiagnostics(ctx))")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let probe = try #require(topLevelFunction(named: "probe", in: ast, interner: ctx.interner))
            guard case let .block(statements, _) = probe.body else {
                Issue.record("Expected probe block body.")
                return
            }
            let (_, declID) = try #require(localNominalDeclExpr(in: statements, ast: ast))
            let owner = try #require(sema.bindings.declSymbol(for: declID))
            let captures = sema.bindings.objectLiteralCaptureSymbols(for: owner)
            let args = try #require(captures.first { sema.symbols.symbol($0)?.name == ctx.interner.intern("args") })
            #expect(sema.symbols.symbol(args)?.flags.contains(.mutable) == true)
            #expect(sema.symbols.nominalLayout(for: owner)?.fieldOffsets[args] != nil)
            #expect(sema.bindings.capturedLocalType(for: args) != nil)
        }
    }

    // MARK: - Consolidated runSema clean tests

    @Test
    func testRunSemaClean() throws {
        let sources: [String] = [
            // KUU-555: named local class in a function body must be registered
            // as a statement so `Local(...)` and `l.v` resolve.
            """
            package localnom0

            fun useLocalClass() {
                class Local(val v: Int)
                val l = Local(5)
                println(l.v)
            }
            """,
            // KUU-555: named local object in a function body must resolve as a
            // singleton (`Local.v`), not as an expression. kotlinc rejects the
            // declaration itself (KSWIFTK-SEMA-0429, "named object cannot be
            // local"), but the binding must still work for error recovery.
            """
            package localnom1

            fun useLocalObject() {
                object Local {
                    val v = 5
                }
                println(Local.v)
            }
            """,
            // KUU-555: named local object inside a class member function body —
            // likewise SEMA-0429, while `Local.v` still resolves.
            """
            package localnom2

            class Outer {
                fun probe(): Int {
                    object Local {
                        val v = 9
                    }
                    return Local.v
                }

                fun probeClass(): Int {
                    class LocalC(val c: Int)
                    return LocalC(9).c
                }
            }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let interner = ctx.interner

            // === local class ===
            do {
                let diagnostics = diagnosticsForPath(paths[0], in: ctx)
                let mainDecl = try #require(topLevelFunction(named: "useLocalClass", in: ast, interner: interner))
                guard case let .block(statements, _) = mainDecl.body else {
                    Issue.record("Expected block body for useLocalClass.")
                    return
                }

                let (localNominalExprID, classDeclID) = try #require(
                    localNominalDeclExpr(in: statements, ast: ast),
                    "Expected a localNominalDecl statement for `class Local`."
                )
                guard let decl = ast.arena.decl(classDeclID),
                      case let .classDecl(classDecl) = decl
                else {
                    Issue.record("Expected localNominalDecl to reference a classDecl.")
                    return
                }

                let classSymbol = try #require(sema.bindings.declSymbol(for: classDeclID))
                #expect(sema.symbols.symbol(classSymbol)?.kind == .class)
                #expect(sema.symbols.symbol(classSymbol)?.flags.contains(.localDeclSynthetic) == true)

                let propertyDeclID = try #require(classDecl.memberProperties.first)
                let propertySymbol = sema.bindings.declSymbol(for: propertyDeclID)
                #expect(propertySymbol != nil)

                // A class declaration statement yields Unit; only named
                // `object` statements bind the nominal instance type.
                let classStmtType = try #require(sema.bindings.exprType(for: localNominalExprID))
                #expect(classStmtType == sema.types.unitType)

                let memberExprID = try #require(
                    findMemberCall(named: "v", in: statements, ast: ast, interner: interner)
                )
                let memberSymbol = sema.bindings.identifierSymbol(for: memberExprID)
                #expect(memberSymbol == propertySymbol,
                        "`l.v` should resolve to the local class property. Diagnostics: \(renderDiagnostics(ctx))")

                #expect(!diagnostics.contains { $0.severity == .error },
                        "Unexpected diagnostics: \(renderDiagnostics(ctx))")
            }

            // === local object (top-level function) ===
            do {
                let diagnostics = diagnosticsForPath(paths[1], in: ctx)
                let mainDecl = try #require(topLevelFunction(named: "useLocalObject", in: ast, interner: interner))
                guard case let .block(statements, _) = mainDecl.body else {
                    Issue.record("Expected block body for useLocalObject.")
                    return
                }

                let (localNominalExprID, objectDeclID) = try #require(
                    localNominalDeclExpr(in: statements, ast: ast),
                    "Expected a localNominalDecl statement for `object Local`."
                )
                guard let decl = ast.arena.decl(objectDeclID),
                      case let .objectDecl(objectDecl) = decl
                else {
                    Issue.record("Expected localNominalDecl to reference an objectDecl.")
                    return
                }

                let objectSymbol = try #require(sema.bindings.declSymbol(for: objectDeclID))
                #expect(sema.symbols.symbol(objectSymbol)?.kind == .object)
                #expect(sema.symbols.symbol(objectSymbol)?.flags.contains(.localDeclSynthetic) == true)

                let objectType = try #require(sema.bindings.exprType(for: localNominalExprID))
                guard case .classType = sema.types.kind(of: objectType) else {
                    Issue.record("Expected localNominalDecl to bind the object instance type.")
                    return
                }

                let propertyDeclID = try #require(objectDecl.memberProperties.first)
                let propertySymbol = sema.bindings.declSymbol(for: propertyDeclID)
                #expect(propertySymbol != nil)

                let memberExprID = try #require(
                    findMemberCall(named: "v", in: statements, ast: ast, interner: interner)
                )
                let receiverExprID = try #require(memberCallReceiver(for: memberExprID, ast: ast))
                let receiverType = try #require(
                    sema.bindings.exprType(for: receiverExprID),
                    "Receiver type should be inferred. Diagnostics: \(renderDiagnostics(ctx))"
                )
                #expect(receiverType == objectType)
                #expect(sema.bindings.identifierSymbol(for: memberExprID) == propertySymbol,
                        "`Local.v` should resolve to the object property. Diagnostics: \(renderDiagnostics(ctx))")

                // kotlinc rejects named local objects — the declaration is
                // still bound for error recovery.
                #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-0429" },
                        "Expected a local-object rejection: \(renderDiagnostics(ctx))")
                #expect(!diagnostics.contains { $0.severity == .error && $0.code != "KSWIFTK-SEMA-0429" },
                        "Unexpected diagnostics: \(renderDiagnostics(ctx))")
            }

            // === local object inside a class member function ===
            do {
                let diagnostics = diagnosticsForPath(paths[2], in: ctx)
                let probeDecl = try #require(
                    memberFunction(named: "probe", ofClass: "Outer", in: ast, interner: interner),
                    "Expected member function probe."
                )
                guard case let .block(statements, _) = probeDecl.body else {
                    Issue.record("Expected block body for probe.")
                    return
                }

                let (_, objectDeclID) = try #require(
                    localNominalDeclExpr(in: statements, ast: ast),
                    "Expected a localNominalDecl statement inside a member function."
                )
                let objectSymbol = try #require(sema.bindings.declSymbol(for: objectDeclID))
                #expect(sema.symbols.symbol(objectSymbol)?.kind == .object)
                #expect(sema.symbols.symbol(objectSymbol)?.flags.contains(.localDeclSynthetic) == true)

                #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-0429" },
                        "Expected a local-object rejection: \(renderDiagnostics(ctx))")
                #expect(!diagnostics.contains { $0.severity == .error && $0.code != "KSWIFTK-SEMA-0429" },
                        "Unexpected diagnostics: \(renderDiagnostics(ctx))")
            }

            // === local class ctor call inside a class member function ===
            do {
                let diagnostics = diagnosticsForPath(paths[2], in: ctx)
                let probeDecl = try #require(
                    memberFunction(named: "probeClass", ofClass: "Outer", in: ast, interner: interner),
                    "Expected member function probeClass."
                )
                guard case let .block(statements, _) = probeDecl.body else {
                    Issue.record("Expected block body for probeClass.")
                    return
                }

                let (_, classDeclID) = try #require(
                    localNominalDeclExpr(in: statements, ast: ast),
                    "Expected a localNominalDecl statement inside a member function."
                )
                let classSymbol = try #require(sema.bindings.declSymbol(for: classDeclID))
                #expect(sema.symbols.symbol(classSymbol)?.kind == .class)

                // `LocalC(9)` must reach the synthetic `<init>` via the
                // KSP-CAP-006 class-ctor merge rather than SEMA-0023. The
                // file's `probe()` carries the expected SEMA-0429 rejection.
                #expect(!diagnostics.contains { $0.severity == .error && $0.code != "KSWIFTK-SEMA-0429" },
                        "Unexpected diagnostics: \(renderDiagnostics(ctx))")
            }
        }
    }
}

/// kotlinc rejects named object declarations in every local position with
/// "named object 'X' cannot be local. Try to use an anonymous object
/// instead." (and "modifier 'companion' is not applicable inside …" for
/// companion objects). kswiftc accepted all of them — and in the anonymous
/// object literal case the `companion object` member failed every member
/// parse, silently dropping the literal's whole declaration.
@Suite
struct LocalNamedObjectPositionTests {
    private func diagnosticsFor(_ source: String) throws -> [Diagnostic] {
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [inputPath],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: inputPath, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx.diagnostics.diagnostics
    }

    @Test
    func rejectsObjectInFunctionBody() throws {
        let diagnostics = try diagnosticsFor("""
        fun f() { object O {} }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0429", in: diagnostics)
    }

    @Test
    func rejectsObjectMemberOfLocalClass() throws {
        let diagnostics = try diagnosticsFor("""
        fun f() { class L { object O {} } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0429", in: diagnostics)
    }

    @Test
    func rejectsObjectMemberOfLocalObject() throws {
        let diagnostics = try diagnosticsFor("""
        fun f() { object O { object P {} } }
        """)
        let locals = diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0429"
        }
        #expect(locals.count == 2, "Got: \(diagnostics)")
    }

    @Test
    func rejectsObjectMemberOfAnonymousObject() throws {
        let diagnostics = try diagnosticsFor("""
        val x = object { object N {} }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0429", in: diagnostics)
    }

    @Test
    func rejectsObjectInsideEnumEntry() throws {
        let diagnostics = try diagnosticsFor("""
        enum class En { E1 { object O {} }, E2 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0429", in: diagnostics)
    }

    @Test
    func rejectsCompanionInsideAnonymousObject() throws {
        let diagnostics = try diagnosticsFor("""
        val y = object { companion object {} }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: diagnostics)
    }

    @Test
    func rejectsCompanionInsideEnumEntry() throws {
        let diagnostics = try diagnosticsFor("""
        enum class En { E1 { companion object {} }, E2 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: diagnostics)
    }

    @Test
    func rejectsObjectInObjectMemberFunction() throws {
        let diagnostics = try diagnosticsFor("""
        object Outer { fun m() { object O {} } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0429", in: diagnostics)
    }

    @Test
    func acceptsTopLevelAndMemberObjects() throws {
        let diagnostics = try diagnosticsFor("""
        class Top { object M {} }
        object Outer { object Inner {} }
        enum class En { E1 { val x = 1 }, E2 }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-0429", in: diagnostics)
    }
}
#endif
