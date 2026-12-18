#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension ObjectLiteralAccessorCallTests {
    @Test
    func propertyRoutesPreserveReceiversAnnotationsAndDelegates() throws {
        let (ast, ctx) = try buildASTModule(from: """
        annotation class Mark

        fun main() {
            val item = object {
                val Map<String, sample.Nested>?.extensionValue: Int get() = 1
                val <T> T.genericValue: Int get() = 2
                @Mark val annotated: Int get() = 3
                val delegated by factory(get(4))
                val stored: Map<String, sample.Nested> = sample.value
            }
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let object = try #require(firstObject(in: ast))
        let properties = object.memberProperties.compactMap { id -> PropertyDecl? in
            guard case let .propertyDecl(property)? = ast.arena.decl(id) else { return nil }
            return property
        }
        #expect(properties.map { ctx.interner.resolve($0.name) } == [
            "extensionValue", "genericValue", "annotated", "delegated", "stored",
        ])

        let receiverID = try #require(properties.first?.receiverType)
        let receiver = try #require(ast.arena.typeRef(receiverID)?.namedType)
        #expect(receiver.nullable)
        #expect(receiver.path.map { ctx.interner.resolve($0) } == ["Map"])
        #expect(receiver.segments.last?.args.count == 2)
        let getter = try #require(properties.first?.getter)
        #expect(getter.body != .unit)

        let generic = try #require(properties.first { ctx.interner.resolve($0.name) == "genericValue" })
        #expect(generic.typeParams.map { ctx.interner.resolve($0.name) } == ["T"])
        #expect(generic.receiverType != nil)
        #expect(generic.getter != nil)

        let annotated = try #require(properties.first { ctx.interner.resolve($0.name) == "annotated" })
        #expect(annotated.annotations.count == 1)
        #expect(annotated.getter != nil)
        #expect(annotated.initializer == nil)
        let delegated = try #require(properties.first { ctx.interner.resolve($0.name) == "delegated" })
        #expect(delegated.delegateExpression != nil)
        #expect(delegated.initializer == nil)
        #expect(delegated.getter == nil)
        let stored = try #require(properties.first { ctx.interner.resolve($0.name) == "stored" })
        #expect(stored.receiverType == nil)
        #expect(stored.initializer != nil)
    }
}
#endif
