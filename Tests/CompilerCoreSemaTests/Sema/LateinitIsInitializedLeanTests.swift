@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LateinitIsInitializedLeanTests {
    @Test func acceptsSameFileAndEnclosingClass() throws {
        let ctx = try kirContext(from: """
        package flags

        lateinit var top: String
        fun topReady(): Boolean = ::top.isInitialized

        class Owner {
            lateinit var text: String
            inner class Nested {
                fun ready(other: Owner): Boolean = other::text.isInitialized
            }
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        for name in ["topReady", "ready"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            #expect(kirCalls(to: .lateinitIsInitialized, in: body, interner: ctx.interner).count == 1)
        }
    }

    @Test func rejectsBackingFieldsOutsideTheirFileOrEnclosingClass() throws {
        _ = try semaContext(
            from: [
                """
                package flags
                lateinit var top: String
                class Owner { lateinit var text: String }
                """,
                """
                package flags
                fun topReady(): Boolean = ::top.isInitialized
                fun memberReady(owner: Owner): Boolean = owner::text.isInitialized
                """,
            ],
            expecting: [
                .error("KSWIFTK-SEMA-LATEINIT", containing: "backing field of 'top' is not accessible"),
                .error("KSWIFTK-SEMA-LATEINIT", containing: "backing field of 'text' is not accessible"),
            ],
            includeStdlib: false
        )
    }

    @Test func distinguishesValueAndNonLateinitLiteralDiagnostics() throws {
        _ = try semaContext(
            from: """
            import kotlin.reflect.KProperty0

            val top = "ready"
            fun checkLiteral(): Boolean = ::top.isInitialized
            fun checkValue(property: KProperty0<*>): Boolean = property.isInitialized
            """,
            expecting: [
                .error("KSWIFTK-SEMA-LATEINIT", containing: "only available on lateinit property references"),
                .error("KSWIFTK-SEMA-LATEINIT", containing: "only available on property literals"),
            ],
            includeStdlib: false
        )
    }

    @Test func preservesOrdinaryMemberResolution() throws {
        _ = try semaContext(from: """
        class Status {
            fun isInitialized(): Int = 1
            fun isInitialized(value: Int): Int = value
        }

        fun noArguments(status: Status): Int = status.isInitialized()
        fun oneArgument(status: Status): Int = status.isInitialized(2)
        """, includeStdlib: false)
    }

    @Test func defersUnboundReferencesToOrdinaryExtensionLookup() throws {
        _ = try semaContext(from: """
        import kotlin.reflect.KProperty1

        class Owner { lateinit var text: String }
        val KProperty1<Owner, String>.isInitialized: Int get() = 7
        fun ready(): Int = Owner::text.isInitialized
        """, includeStdlib: false)
    }

    @Test func walksOnlyAsFarAsTheEnclosingOwner() {
        var queries: [LeanParser.LateinitQuery] = []
        let decision = LeanParser.lateinitIsInitializedDecision(
            literal: true, file: FileID(rawValue: 0), enclosingClass: SymbolID(rawValue: 2), symbolCount: 3
        ) { query, id in
            queries.append(query)
            switch query {
            case .isUnbound: return 0
            case .propertyFlags: return 3
            case .owner: return 1
            case .parent:
                #expect(id == 2)
                return 1
            case .valueIsKProperty0, .declaringFile:
                Issue.record("Unexpected \(query) query")
                return 0
            }
        }

        #expect(decision == .accept)
        #expect(queries == [.isUnbound, .propertyFlags, .owner, .parent])
    }
}
