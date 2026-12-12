#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct AnonymousExposureLeanMigrationTests {
    private func propertyType(named name: String, in ctx: CompilationContext) throws -> TypeID {
        let sema = try #require(ctx.sema)
        let symbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
        return try #require(sema.symbols.propertyType(for: symbol))
    }

    private func classType(named name: String, in ctx: CompilationContext) throws -> ClassType {
        let sema = try #require(ctx.sema)
        let type = try propertyType(named: name, in: ctx)
        guard case let .classType(classType) = sema.types.kind(of: type) else {
            Issue.record("Expected \(name) to have class type, got \(sema.types.kind(of: type))")
            throw TestFailure()
        }
        return classType
    }

    private struct TestFailure: Error {}

    @Test
    func explicitAnyIsIgnoredAndSelectedSupertypeKeepsTypeArguments() throws {
        let ctx = try semaContext(from: """
        interface Box<T>
        val exposed = object : Any(), Box<Int> {}
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let boxSymbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Box")]))
        let exposed = try classType(named: "exposed", in: ctx)
        #expect(exposed.classSymbol == boxSymbol)
        #expect(exposed.nullability == .nonNull)
        #expect(exposed.args == [.invariant(sema.types.intType)])
    }

    @Test
    func onlyAnySupertypeExposesNonNullAny() throws {
        let ctx = try semaContext(from: """
        val exposed = object {}
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try propertyType(named: "exposed", in: ctx) == sema.types.anyType)
    }

    @Test
    func functionReturnObjectIsExposedThroughFunctionType() throws {
        let ctx = try semaContext(from: """
        interface Marker
        val factory = { object : Marker {} }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let markerSymbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Marker")]))
        let type = try propertyType(named: "factory", in: ctx)
        guard case let .functionType(functionType) = sema.types.kind(of: type),
              case let .classType(returnType) = sema.types.kind(of: functionType.returnType)
        else {
            Issue.record("Expected factory to be a function returning a class type, got \(sema.types.kind(of: type))")
            return
        }
        #expect(returnType.classSymbol == markerSymbol)
        #expect(returnType.nullability == .nonNull)
    }

    @Test
    func objectInsideClassTypeArgumentIsExposed() throws {
        let ctx = try semaContext(from: """
        interface Marker
        class Box<T>(val value: T)
        val boxed = Box(object : Marker {})
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let markerSymbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Marker")]))
        let boxed = try classType(named: "boxed", in: ctx)
        guard let firstArgument = boxed.args.first,
              case let .invariant(argumentType) = firstArgument,
              case let .classType(argumentClass) = sema.types.kind(of: argumentType)
        else {
            Issue.record("Expected boxed to keep an invariant class type argument, got \(boxed.args)")
            return
        }
        #expect(argumentClass.classSymbol == markerSymbol)
    }

    @Test
    func namedObjectIsNotTreatedAsSyntheticObjectLiteral() throws {
        let ctx = try semaContext(from: """
        interface Marker
        object Named : Marker {}
        val exposed = Named
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let namedSymbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Named")]))
        let exposed = try classType(named: "exposed", in: ctx)
        #expect(exposed.classSymbol == namedSymbol)
    }

    @Test
    func innerClassEnclosingTypeArgumentsSurviveReconstruction() throws {
        let ctx = try semaContext(from: """
        class Outer<T> {
            inner class Inner
        }
        fun make(o: Outer<Int>) = o.Inner()
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let innerSymbol = try #require(sema.symbols.lookup(fqName: ["Outer", "Inner"].map(ctx.interner.intern)))
        let makeSymbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("make")]))
        let signature = try #require(sema.symbols.functionSignature(for: makeSymbol))
        guard case let .classType(returnType) = sema.types.kind(of: signature.returnType) else {
            Issue.record("Expected make to return an inner class type, got \(sema.types.kind(of: signature.returnType))")
            return
        }
        #expect(returnType.classSymbol == innerSymbol)
        #expect(returnType.enclosingTypeArgs == [.invariant(sema.types.intType)])
    }

    @Test
    func multiplePublicSupertypesEmitExposureDiagnosticAtProperty() throws {
        let source = """
        interface First
        interface Second
        val exposed = object : First, Second {}
        """
        let ctx = try semaContext(
            from: source,
            expecting: [.error(
                "KSWIFTK-SEMA-0001",
                containing: "An exposed anonymous object with multiple supertypes requires an explicit type."
            )],
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        let diagnostic = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0001", severity: .error).first)
        let propertyRange = try #require(source.range(of: "val exposed"))
        let propertyOffset = source.utf8.distance(from: source.startIndex, to: propertyRange.lowerBound)
        #expect(diagnostic.primaryRange?.start.offset == propertyOffset)
        #expect(try propertyType(named: "exposed", in: ctx) == sema.types.errorType)
    }

    @Test
    func privatePropertyKeepsSyntheticObjectAndSuppressesDiagnostic() throws {
        let ctx = try semaContext(from: """
        interface First
        interface Second
        private val hidden = object : First, Second {}
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let hidden = try classType(named: "hidden", in: ctx)
        #expect(sema.symbols.isObjectLiteralSynthetic(hidden.classSymbol))
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0001", severity: .error).isEmpty)
    }

    @Test
    func nullableObjectExposureUsesNullableAnyFallback() throws {
        let ctx = try semaContext(from: """
        val exposed = if (true) object {} else null
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try propertyType(named: "exposed", in: ctx) == sema.types.nullableAnyType)
    }
}
#endif
