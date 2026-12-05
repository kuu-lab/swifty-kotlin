#if canImport(Testing)
    @testable import CompilerCore
    @testable import CompilerTestSupport
    import Testing

    struct JsStaticValidationLeanMigrationTests {
        @Test
        func diagnosticsUseTheSelectedSiteAndPreserveTheirOrder() throws {
            let receiver = "KSWIFTK-SEMA-JS-STATIC-NOT-IN-CLASS-COMPANION"
            let visibility = "KSWIFTK-SEMA-JS-STATIC-ON-NON-PUBLIC-MEMBER"
            let constProperty = "KSWIFTK-SEMA-JS-STATIC-ON-CONST"
            let ctx = try semaContext(
                from: [
                    """
                    package kotlin.js
                    @Target(AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY,
                        AnnotationTarget.PROPERTY_GETTER, AnnotationTarget.PROPERTY_SETTER)
                    annotation class JsStatic
                    """,
                    """
                    package samples
                    import kotlin.js.JsStatic as Static

                    @Static
                    fun topLevel() {}

                    object Other {
                        @Static
                        private const val invalid: Int = 1
                    }

                    class Host {
                        companion object {
                            @get:Static
                            var visibleGetter: Int = 1
                                private set

                            @set:Static
                            var hiddenSetter: Int = 1
                                private set

                            @property:Static
                            var wholeProperty: Int = 1
                                private set

                            @get:Static
                            private val implicitGetter: Int = 1

                            private var directSetter: Int = 1
                                @Static
                                set(value) { field = value }
                        }
                    }
                    """,
                ],
                expecting: [
                    .error(receiver, containing: "Only members of class companion objects"),
                    .error(visibility, containing: "Only public members of class companion objects", count: 5),
                    .error(constProperty, containing: "'@JsStatic' annotation is useless for const."),
                ],
                includeStdlib: false
            )
            let ast = try #require(ctx.ast)
            let properties = ast.arena.declarations().compactMap { declaration -> PropertyDecl? in
                guard case let .propertyDecl(property) = declaration else { return nil }
                return property
            }
            func property(_ name: String) throws -> PropertyDecl {
                try #require(properties.first { ctx.interner.resolve($0.name) == name })
            }

            let invalid = try property("invalid")
            let hiddenSetter = try property("hiddenSetter")
            let wholeProperty = try property("wholeProperty")
            let implicitGetter = try property("implicitGetter")
            let directSetter = try property("directSetter")

            let invalidDiagnostics = ctx.errorDiagnostics.filter { $0.primaryRange == invalid.range }
            #expect(invalidDiagnostics.map(\.code) == [receiver, visibility, constProperty])
            #expect(ctx.diagnosticsWithCode(visibility, severity: .error).compactMap(\.primaryRange) == [
                invalid.range,
                try #require(hiddenSetter.setter).range,
                wholeProperty.range,
                implicitGetter.range,
                try #require(directSetter.setter).range,
            ])
        }
    }
#endif
