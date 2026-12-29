@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct DeclarationTypeParameterWhereTests {
    @Test
    func classInterfacePropertyAndAliasKeepTypeParameterBounds() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface Root
        interface Marker
        class Box<T : Root> where T : Marker {}
        interface Host<T : Root> where T : Marker {}
        val <T : Root> T.value: T get() = this
        typealias Alias<T> = Box<T>
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        var bounds: [String: [String]] = [:]
        for file in ast.files where ctx.sourceManager.origin(of: file.fileID) == .user {
            for id in file.topLevelDecls {
                let name: InternedString
                let typeParams: [TypeParamDecl]
                switch ast.arena.decl(id) {
                case let .classDecl(decl)?:
                    name = decl.name
                    typeParams = decl.typeParams
                case let .interfaceDecl(decl)?:
                    name = decl.name
                    typeParams = decl.typeParams
                case let .propertyDecl(decl)?:
                    name = decl.name
                    typeParams = decl.typeParams
                case let .typeAliasDecl(decl)?:
                    name = decl.name
                    typeParams = decl.typeParams
                default:
                    continue
                }
                guard let parameter = typeParams.first else { continue }
                #expect(typeParams.count == 1)
                #expect(ctx.interner.resolve(parameter.name) == "T")
                bounds[ctx.interner.resolve(name)] = try parameter.upperBounds.map { bound in
                    let type = try #require(ast.arena.typeRef(bound)?.namedType)
                    let first = try #require(type.path.first)
                    return ctx.interner.resolve(first)
                }
            }
        }
        #expect(bounds["Box"] == ["Root", "Marker"])
        #expect(bounds["Host"] == ["Root", "Marker"])
        #expect(bounds["value"] == ["Root"])
        #expect(bounds["Alias"] == [])
    }
}
