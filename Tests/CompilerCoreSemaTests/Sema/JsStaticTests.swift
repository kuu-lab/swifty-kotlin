@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

struct JsStaticAnnotationTests {
        // These Sema checks and native calls do not verify Kotlin/JS static-member emission.
        @Test
        func sourceBackedDeclarationsSeparateMarkerAndStaticMemberMetadata() throws {
            let ctx = makeContextFromSource("""
            @file:OptIn(kotlin.js.ExperimentalJsStatic::class)
            package jscontract

            @kotlin.js.JsStatic
            fun topLevel(): String = "top-level"

            class Ordinary {
                companion object {
                    @kotlin.js.JsStatic
                    fun message(): String = "companion"

                    @get:kotlin.js.JsStatic
                    val computed: Int get() = 7

                    @set:kotlin.js.JsStatic
                    var mutable: Int = 1
                }
            }

            interface Contract {
                companion object {
                    @kotlin.js.JsStatic
                    fun message(): String = "interface"
                }
            }

            fun main() {
                println(topLevel())
                println(Ordinary.message())
                println(Ordinary.computed)
                println(Contract.message())
            }
            """, includeStdlib: true)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" }, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-JS-STATIC-NOT-IN-CLASS-COMPANION"
            }, "\(ctx.diagnostics.diagnostics)")

            let sema = try #require(ctx.sema)
            let holder = try #require(ctx.symbol("jscontract.Ordinary"))
            let companion = try #require(sema.symbols.companionObjectSymbol(for: holder))
            let companionFQName = try #require(sema.symbols.symbol(companion)?.fqName)
            let message = try #require(sema.symbols.lookup(fqName: companionFQName + [ctx.interner.intern("message")]))
            let computed = try #require(sema.symbols.lookup(fqName: companionFQName + [ctx.interner.intern("computed")]))
            let mutable = try #require(sema.symbols.lookup(fqName: companionFQName + [ctx.interner.intern("mutable")]))
            #expect(sema.symbols.annotations(for: message).contains {
                $0.annotationFQName == "kotlin.js.JsStatic"
            })
            #expect(sema.symbols.annotations(for: computed).contains {
                $0.annotationFQName == "kotlin.js.JsStatic" && $0.useSiteTarget == "get"
            })
            #expect(sema.symbols.annotations(for: mutable).contains {
                $0.annotationFQName == "kotlin.js.JsStatic" && $0.useSiteTarget == "set"
            })

            let marker = try #require(ctx.symbol("kotlin.js.ExperimentalJsStatic"))
            #expect(sema.symbols.annotations(for: marker).contains {
                $0.annotationFQName == "kotlin.RequiresOptIn" && $0.arguments.contains { $0.contains("WARNING") }
            })
            #expect(sema.symbols.annotations(for: marker).contains {
                $0.annotationFQName == "kotlin.annotation.Retention" && $0.arguments.contains { $0.contains("BINARY") }
            })

            let jsStatic = try #require(sema.symbols.lookup(fqName: ["kotlin", "js", "JsStatic"].map(ctx.interner.intern)))
            #expect(sema.symbols.annotations(for: jsStatic).contains {
                $0.annotationFQName == "kotlin.js.ExperimentalJsStatic"
            })
            #expect(sema.symbols.annotations(for: jsStatic).contains {
                $0.annotationFQName == "kotlin.annotation.Retention" && $0.arguments.contains { $0.contains("BINARY") }
            })
            #expect(sema.symbols.annotations(for: jsStatic).contains { annotation in
                annotation.annotationFQName == "kotlin.annotation.Target"
                    && ["FUNCTION", "PROPERTY", "PROPERTY_GETTER", "PROPERTY_SETTER"].allSatisfy { target in
                        annotation.arguments.contains { $0.contains(target) }
                    }
            })
        }

        @Test
        func markerOnlyUseInObjectDoesNotBecomeJsStaticMember() throws {
            let ctx = try semaContext(from: """
            @file:OptIn(kotlin.js.ExperimentalJsStatic::class)
            package jscontract

            object JsHolder {
                @kotlin.js.ExperimentalJsStatic
                fun message(): String = "marker"
            }

            fun main() {
                println(JsHolder.message())
            }
            """, includeStdlib: true)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let markerOnly = try #require(ctx.symbol("jscontract.JsHolder.message"))
            #expect(sema.symbols.annotations(for: markerOnly).contains {
                $0.annotationFQName == "kotlin.js.ExperimentalJsStatic"
            })
            #expect(!sema.symbols.annotations(for: markerOnly).contains {
                $0.annotationFQName == "kotlin.js.JsStatic"
            })

            let scoped = try semaContext(from: """
            package jscontract

            object JsHolder {
                @kotlin.js.ExperimentalJsStatic
                fun message(): String = "marker"
            }

            @OptIn(kotlin.js.ExperimentalJsStatic::class)
            fun optedInUse(): String = JsHolder.message()

            fun unoptedUse(): String = JsHolder.message()
            """, expecting: [.warning("KSWIFTK-SEMA-OPT-IN", count: 1)], includeStdlib: true)
            let optInWarnings = scoped.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
            }
            #expect(optInWarnings.count == 1, "Only the unopted marker API use should warn: \(scoped.diagnostics.diagnostics)")
            let scopedSema = try #require(scoped.sema)
            let scopedMarkerOnly = try #require(scopedSema.symbols.lookup(
                fqName: ["jscontract", "JsHolder", "message"].map(scoped.interner.intern)
            ))
            #expect(scopedSema.symbols.annotations(for: scopedMarkerOnly).contains {
                $0.annotationFQName == "kotlin.js.ExperimentalJsStatic"
            })
            #expect(!scopedSema.symbols.annotations(for: scopedMarkerOnly).contains {
                $0.annotationFQName == "kotlin.js.JsStatic"
            })
        }

        @Test
        func receiverVisibilityAndConstRulesMatchKotlinJS() throws {
            let ctx = makeContextFromSource("""
            @file:OptIn(kotlin.js.ExperimentalJsStatic::class)

            @kotlin.js.JsStatic
            fun topLevel() {}

            object ObjectHolder {
                @kotlin.js.JsStatic
                fun objectMember() {}
            }

            class Ordinary {
                @kotlin.js.JsStatic
                fun instanceMember() {}
                companion object {
                    @kotlin.js.JsStatic
                    private fun hidden() {}
                    @kotlin.js.JsStatic
                    const val answer: Int = 7
                    @kotlin.js.JsStatic
                    var limited: Int = 7
                        private set
                    @kotlin.js.JsStatic
                    fun valid() {}
                }
            }

            fun main() {}
            """, includeStdlib: true)
            try runSema(ctx)

            let diagnostics = ctx.diagnostics.diagnostics
            let ast = try #require(ctx.ast)
            let limited = try #require(ast.arena.declarations().compactMap { declaration -> PropertyDecl? in
                guard case let .propertyDecl(property) = declaration,
                      ctx.interner.resolve(property.name) == "limited"
                else {
                    return nil
                }
                return property
            }.first)
            #expect(limited.setter?.visibility == .private, "Expected private setter visibility in the AST: \(limited.setter)")
            #expect(diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-JS-STATIC-NOT-IN-CLASS-COMPANION"
            }.count == 2, "\(diagnostics)")
            #expect(diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-JS-STATIC-ON-NON-PUBLIC-MEMBER"
            }.count == 2, "\(diagnostics)")
            #expect(diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-JS-STATIC-ON-CONST"
            }.count == 1, "\(diagnostics)")
        }

        @Test
        func targetArgumentsAndOptInScopesAreChecked() throws {
            let invalid = makeContextFromSource("""
            @file:OptIn(kotlin.js.ExperimentalJsStatic::class)

            @kotlin.js.JsStatic
            class InvalidTarget

            @kotlin.js.ExperimentalJsStatic("unexpected")
            class InvalidMarkerArguments

            @kotlin.js.JsStatic("unexpected")
            fun invalidArguments() {}

            fun main() {}
            """, includeStdlib: true)
            try runSema(invalid)
            #expect(invalid.diagnostics.hasError, "\(invalid.diagnostics.diagnostics)")
            #expect(invalid.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-JS-ANNOTATION-TOO-MANY-ARGUMENTS" && $0.severity == .error
            }.count == 2, "Both JS annotations have zero-argument declarations: \(invalid.diagnostics.diagnostics)")
            #expect(!invalid.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0022" && $0.message == "Unresolved reference 'kotlin'."
            }, "Annotation construction should not re-resolve the qualified package name: \(invalid.diagnostics.diagnostics)")
            #expect(invalid.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" && $0.severity == .error
            }, "\(invalid.diagnostics.diagnostics)")

            let missingOptIn = try semaContext(from: """
            class Holder {
                companion object {
                    @OptIn(kotlin.js.ExperimentalJsStatic::class)
                    @kotlin.js.JsStatic
                    fun optedMessage(): String = "opted"

                    @kotlin.js.JsStatic
                    fun unoptedMessage(): String = "unopted"
                }
            }

            fun useMessage(): String = Holder.optedMessage() + Holder.unoptedMessage()
            """, includeStdlib: true)
            #expect(!missingOptIn.diagnostics.hasError, "\(missingOptIn.diagnostics.diagnostics)")
            #expect(missingOptIn.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
            }.count == 1, "Function-level opt-in should cover one annotation; using JsStatic members should not add marker warnings: \(missingOptIn.diagnostics.diagnostics)")

            let enclosingClassOptIn = try semaContext(from: """
            @OptIn(kotlin.js.ExperimentalJsStatic::class)
            class Holder {
                companion object {
                    @kotlin.js.JsStatic
                    fun message(): String = "opted"
                }
            }

            fun useMessage(): String = Holder.message()
            """, includeStdlib: true)
            #expect(!enclosingClassOptIn.diagnostics.hasError, "\(enclosingClassOptIn.diagnostics.diagnostics)")
            #expect(!enclosingClassOptIn.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" }, "\(enclosingClassOptIn.diagnostics.diagnostics)")
        }
    }

@Suite
struct JsReadonlyArrayViewTests {
    @Test
    func readonlyViewExposesOnlyCopyConversions() throws {
        let sources = [
            """
            package readonlyview.accepted
            @file:OptIn(kotlin.js.ExperimentalJsExport::class, kotlin.js.ExperimentalJsCollectionsApi::class)
            import kotlin.js.collections.toList
            import kotlin.js.collections.toMutableList
            fun probe(values: List<Int>) {
                val view = values.asJsReadonlyArrayView()
                view.toList()
                view.toMutableList().add(5)
            }
            """,
            """
            package readonlyview.rejected
            @file:OptIn(kotlin.js.ExperimentalJsExport::class, kotlin.js.ExperimentalJsCollectionsApi::class)
            fun probe(values: List<Int>) {
                val view = values.asJsReadonlyArrayView()
                view.add(5)
                view.clear()
            }
            """,
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)

        let acceptedErrors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(acceptedErrors.isEmpty, "Expected view read conversions to resolve: \(acceptedErrors)")

        let rejectedErrors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(
            rejectedErrors.filter { $0.code == "KSWIFTK-SEMA-0024" }.count == 2,
            "Expected the readonly view to reject mutation members: \(rejectedErrors)"
        )
    }
}
