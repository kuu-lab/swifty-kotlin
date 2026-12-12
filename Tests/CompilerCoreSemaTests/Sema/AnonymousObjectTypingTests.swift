#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct AnonymousObjectLocalTypingTests {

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

    private func renderDiagnostics(_ ctx: CompilationContext) -> String {
        ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" }.joined(separator: " | ")
    }

    @Test
    func testRunSemaClean() throws {

        let sources: [String] = [
            """
            package sample0

                    fun main() {
                        val local = object {
                            val value = 7
                        }
                        println(local.value)
                    }

            """,
            """
            package sample1

                    interface First
                    interface Second
                    fun main() {
                        val local = object : First, Second {
                            val marker = 1
                        }
                        println(local)
                    }

            """,
            """
            package sample2

                    interface Runner {
                        fun run(value: Int): Int
                    }

                    fun main() {
                        val local = object : Runner {
                            val callback: (Int) -> Int = { value -> value + 1 }
                            override fun run(value: Int): Int = this.callback(value)
                        }
                        println(local.run(41))
                    }

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in

            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)

            try runSema(ctx)

            let ast = try #require(ctx.ast)

            let sema = try #require(ctx.sema)

            let interner = ctx.interner

            do {

                let sample0Path = paths[0]


                let sample0Diagnostics = diagnosticsForPath(sample0Path, in: ctx)

                let mainDecl = try #require(topLevelFunction(named: "main", in: ast, interner: interner))
                guard case let .block(statements, _) = mainDecl.body else {
                    Issue.record("Expected block body for main.")
                    return
                }

                let localDeclExprID = try #require(statements.first)
                guard let localDeclExpr = ast.arena.expr(localDeclExprID),
                      case let .localDecl(_, _, _, initializer, _, _, _) = localDeclExpr,
                      let initializer
                else {
                    Issue.record("Expected local declaration with object literal initializer.")
                    return
                }

                guard let objectExpr = ast.arena.expr(initializer),
                      case let .objectLiteral(_, declID, _) = objectExpr,
                      let declID,
                      let decl = ast.arena.decl(declID),
                      case let .objectDecl(objectDecl) = decl
                else {
                    Issue.record("Expected object literal to retain a synthetic object declaration.")
                    return
                }

                #expect(objectDecl.memberProperties.count == 1)
                let objectSymbol = try #require(sema.bindings.declSymbol(for: declID))
                #expect(sema.symbols.symbol(objectSymbol) != nil)

                let propertyDeclID = try #require(objectDecl.memberProperties.first)
                let propertySymbol = sema.bindings.declSymbol(for: propertyDeclID)
                #expect(
                    propertySymbol != nil,
                    "Anonymous object property should be bound. Diagnostics: \(renderDiagnostics(ctx))"
                )

                let objectType = try #require(sema.bindings.exprType(for: initializer))
                guard case .classType = sema.types.kind(of: objectType) else {
                    Issue.record("Expected anonymous object initializer to infer a nominal class type.")
                    return
                }

                let memberExprID = try #require(
                    findMemberCall(named: "value", in: statements, ast: ast, interner: interner)
                )
                let receiverExprID = try #require(memberCallReceiver(for: memberExprID, ast: ast))
                let receiverType = try #require(
                    sema.bindings.exprType(for: receiverExprID),
                    "Receiver type should be inferred. Diagnostics: \(renderDiagnostics(ctx))"
                )
                #expect(receiverType == objectType)

                let memberSymbol = sema.bindings.identifierSymbol(for: memberExprID)
                #expect(
                    memberSymbol != nil,
                    "Member access should resolve to the anonymous object property. Diagnostics: \(renderDiagnostics(ctx))"
                )
                #expect(!sample0Diagnostics.contains { $0.severity == .error }, "Unexpected diagnostics: \(renderDiagnostics(ctx))")

            }

            do {

                let sample1Path = paths[1]


                let sample1Diagnostics = diagnosticsForPath(sample1Path, in: ctx)

                guard let declID = firstUserObjectLiteralDeclID(in: ast, path: sample1Path, sourceManager: ctx.sourceManager)
                else {
                    Issue.record("Expected object literal declaration.")
                    return
                }

                let objectSymbol = try #require(sema.bindings.declSymbol(for: declID))
                let directSupertypes = sema.symbols.directSupertypes(for: objectSymbol)
                let supertypeNames = Set(
                    directSupertypes.compactMap { symbolID in
                        sema.symbols.symbol(symbolID)?.fqName.last.map(interner.resolve)
                    }
                )

                #expect(supertypeNames == ["First", "Second"])
                assertNoDiagnostic("KSWIFTK-SEMA-0170", in: sample1Diagnostics)
                #expect(!sample1Diagnostics.contains { $0.severity == .error }, "Unexpected diagnostics: \(renderDiagnostics(ctx))")

            }

            do {

                let sample2Path = paths[2]


                let sample2Diagnostics = diagnosticsForPath(sample2Path, in: ctx)

                #expect(!sample2Diagnostics.contains { $0.severity == .error }, "Unexpected diagnostics: \(renderDiagnostics(ctx))")

            }

        }
    }

    @Test
    func testGenericAnonymousObjectMethodsRetainCapturedTypeParameters() throws {
        let source = """
            package genericobject

            class Test {
                private fun <T : Any> T.self() = object {
                    fun calc(): T = this@self
                }

                fun extensionValue(): Int = 1.self().calc() + 1
            }

            private class Factory {
                private fun <T : Any> makeMember(value: T) = object {
                    fun calc(): T = value
                }

                fun memberValue(): Int = makeMember(2).calc()
            }

            private fun <T : Any> makeTopLevel(value: T) = object {
                fun calc(): T = value
            }

            private fun fixedObject() = object {
                fun calc(): Int = 1
            }

            private fun <T : Any> T.identity(): T = this

            class Holder<T>(val value: T) {
                fun get(): T = value
            }

            fun box(): String {
                val extension: Int = Test().extensionValue()
                val member: Int = Factory().memberValue()
                val topLevel: Int = makeTopLevel(3).calc()
                val fixed: Int = fixedObject().calc()
                val directExtension: Int = 1.identity()
                val namedGeneric: Int = Holder(4).get()
                return if (extension + member + topLevel + fixed + directExtension + namedGeneric == 13) "OK" else "FAIL"
            }
            """

        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            let diagnostics = diagnosticsForPath(paths[0], in: ctx)
            #expect(
                !diagnostics.contains { $0.severity == .error },
                "Unexpected diagnostics: \(renderDiagnostics(ctx))"
            )
        }
    }

}

@Suite(.serialized)
struct AnonymousObjectFinalInheritanceTests {

    private func compile(_ source: String, usesLibraryArtifact: Bool = false) throws -> CompilationContext {
        if usesLibraryArtifact {
            TestStdlibCache.shared.prepare()
        }

        var result: CompilationContext?
        try withTemporaryFile(contents: source) { path in
            let libraryPath: String?
            if usesLibraryArtifact {
                guard let path = CompilerOptions.defaultStdlibLibraryPath else {
                    throw CompilerPipelineError.invalidInput("Expected TestStdlibCache to prepare a .kklib")
                }
                libraryPath = path
            } else {
                libraryPath = nil
            }
            let ctx = makeCompilationContext(
                inputs: [path],
                emit: usesLibraryArtifact ? .executable : .kirDump,
                includeStdlib: true,
                stdlibLibraryPath: libraryPath,
                allowDefaultStdlibLibrary: usesLibraryArtifact
            )
            try runSema(ctx)
            result = ctx
        }
        return try #require(result)
    }

    @Test
    func namedAndAnonymousGenericTypeAliasInheritancesKeepFinalDiagnostics() throws {
        let ctx = try compile("""
        class FinalBase<T>
        typealias FinalAlias<T> = FinalBase<T>

        class Named : FinalAlias<String>()
        fun anonymous() = object : FinalAlias<String>() {}
        """)

        let finalDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-FINAL"
        }
        #expect(
            finalDiagnostics.count == 2,
            "Expected the named-class and anonymous-object checks, got: \(ctx.diagnostics.diagnostics)"
        )
        #expect(
            finalDiagnostics.allSatisfy {
                $0.message == "Cannot inherit from final class 'FinalBase'. Mark it as 'open' to allow subclassing."
            }
        )
    }

    @Test
    func directAnonymousObjectCannotInheritFinalClass() throws {
        let ctx = try compile("""
        class A
        fun directAnonymous() = object : A() {}
        """)

        let finalDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-FINAL"
        }
        #expect(
            finalDiagnostics.count == 1,
            "Expected the direct object-literal reproduction to be rejected, got: \(ctx.diagnostics.diagnostics)"
        )
        #expect(
            finalDiagnostics.first?.message
                == "Cannot inherit from final class 'A'. Mark it as 'open' to allow subclassing."
        )
    }

    @Test(arguments: [false, true])
    func anonymousObjectsStillCannotInheritFinalLocalOrTopLevelClasses(usesLibraryArtifact: Bool) throws {
        let ctx = try compile(
            """
            class TopLevelFinal
            fun topLevelAnonymous() = object : TopLevelFinal() {}

            fun localAnonymous() {
                class LocalFinal
                val instance = object : LocalFinal() {}
            }
            """,
            usesLibraryArtifact: usesLibraryArtifact
        )

        let finalDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-FINAL"
        }
        #expect(
            finalDiagnostics.count == 2,
            "Expected top-level and local final classes to be rejected with stdlib artifact=\(usesLibraryArtifact), got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func namedAndAnonymousDataClassInheritancesAreRejected() throws {
        let ctx = try compile("""
        data class DataBase(val value: Int)

        class Named : DataBase(1)
        fun anonymous() = object : DataBase(2) {}
        """)

        let dataDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-DATA-INHERIT"
        }
        #expect(
            dataDiagnostics.count == 2,
            "Expected the named-class and anonymous-object checks, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func objectLiteralsAllowOpenAbstractInterfaceAndAnySupertypes() throws {
        let ctx = try compile("""
        open class OpenBase<T>
        typealias OpenAlias<T> = OpenBase<T>
        abstract class AbstractBase {
            fun implemented(): Int = 1
        }
        interface Contract

        fun allowed() {
            val open = object : OpenAlias<String>() {}
            val abstract = object : AbstractBase() {}
            val contract = object : Contract {}
            val any = object : Any() {}
        }
        """)

        #expect(
            !ctx.diagnostics.hasError,
            "Unexpected diagnostics for subclassable supertypes: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func objectLiteralStillRejectsMultipleConcreteClassSupertypes() throws {
        let ctx = try compile("""
        open class FirstBase
        open class SecondBase

        fun invalid() = object : FirstBase(), SecondBase() {}
        """)

        let multipleClassDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0170"
        }
        #expect(
            multipleClassDiagnostics.count == 1,
            "Expected the existing multiple-class diagnostic, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test(arguments: [false, true])
    func bundledFinalDeepRecursiveFunctionIsRejectedInBothStdlibModes(usesLibraryArtifact: Bool) throws {
        let ctx = try compile(
            """
            fun illegal() =
                object : kotlin.DeepRecursiveFunction<Int, Int>({ n -> n * 2 }) {}
            """,
            usesLibraryArtifact: usesLibraryArtifact
        )

        let finalDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-FINAL"
        }
        #expect(
            finalDiagnostics.count == 1,
            "Expected KSWIFTK-SEMA-FINAL with stdlib artifact=\(usesLibraryArtifact), got: \(ctx.diagnostics.diagnostics)"
        )
        #expect(
            finalDiagnostics.first?.message
                == "Cannot inherit from final class 'kotlin.DeepRecursiveFunction'. Mark it as 'open' to allow subclassing."
        )
    }
}
#endif
