@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct ObjectOwnerPositionLeanMigrationTests {
    @Test func fileAndAnnotationClassAcceptNamedObjects() throws {
        let ctx = try semaContext(
            from: """
                object FileObject
                annotation class Marker {
                    object Nested
                    companion object Factory
                }
                """,
            includeStdlib: false
        )
        let ast = try #require(ctx.ast)
        let file = try #require(ast.sortedFiles.first)
        let declarations = file.topLevelDecls.compactMap { ast.arena.decl($0) }
        #expect(declarations.contains {
            guard case .objectDecl(let object) = $0 else { return false }
            return ctx.interner.resolve(object.name) == "FileObject"
        })
        let annotation = try #require(declarations.compactMap { declaration -> ClassDecl? in
            guard case .classDecl(let nominal) = declaration,
                  nominal.modifiers.contains(.annotationClass) else { return nil }
            return nominal
        }.first)
        let factoryID = try #require(annotation.companionObject)
        guard case .objectDecl(let factory) = ast.arena.decl(factoryID) else {
            Issue.record("Expected an annotation class companion object")
            return
        }
        #expect(ctx.interner.resolve(factory.name) == "Factory")
        #expect(annotation.nestedObjects.contains { id in
            guard case .objectDecl(let object) = ast.arena.decl(id) else { return false }
            return ctx.interner.resolve(object.name) == "Nested"
        })
    }

    @Test func fileRejectsCompanionObject() throws {
        _ = try semaContext(
            from: "companion object FileCompanion",
            expecting: [.error("KSWIFTK-SEMA-0401", containing: "inside 'file'.")],
            includeStdlib: false
        )
    }

    @Test func enumEntryRejectsBothKindsOfObjects() throws {
        let ctx = try semaContext(
            from: """
                enum class Signal {
                    On {
                        object Named
                        companion object Factory
                    },
                    Off
                }
                """,
            expecting: [
                .error("KSWIFTK-SEMA-0429", containing: "named object 'Named' cannot be local."),
                .error("KSWIFTK-SEMA-0401", containing: "inside 'enum entry'."),
            ],
            includeStdlib: false
        )
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0429", "KSWIFTK-SEMA-0401"])
    }

    @Test func functionAndLocalClassRejectBothKindsOfObjects() throws {
        _ = try semaContext(
            from: """
                fun run() {
                    class Local {
                        object Nested
                        companion object Factory
                    }
                    object FunctionObject
                    companion object FunctionCompanion
                }
                """,
            expecting: [
                .error("KSWIFTK-SEMA-0429", containing: "named object 'Nested' cannot be local."),
                .error("KSWIFTK-SEMA-0401", containing: "inside 'local class'."),
                .error("KSWIFTK-SEMA-0429", containing: "named object 'FunctionObject' cannot be local."),
                .error("KSWIFTK-SEMA-0401", containing: "inside 'function'."),
            ],
            includeStdlib: false
        )
    }

    @Test func anonymousOwnerRejectsCompanionAtModifier() throws {
        let prefix = "val owner = object { "
        let ctx = try semaContext(
            from: prefix + "companion object Factory }",
            expecting: [.error("KSWIFTK-SEMA-0401", containing: "inside 'local class'.")],
            includeStdlib: false
        )
        let range = try #require(ctx.errorDiagnostics.first?.primaryRange)
        #expect(range.start.offset == prefix.utf8.count)
        #expect(range.end.offset == prefix.utf8.count + "companion".utf8.count)
    }
}
