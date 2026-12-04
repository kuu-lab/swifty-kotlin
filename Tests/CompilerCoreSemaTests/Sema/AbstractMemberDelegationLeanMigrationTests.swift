#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct AbstractMemberDelegationLeanMigrationTests {
    @Test func delegationMatchesSpecializedSuspendMemberExtension() throws {
        _ = try semaContext(from: """
        interface Provided<R> { suspend fun R.read(index: Int): String }
        interface Required { suspend fun String.read(index: Int): String }
        class Delegating(delegate: Provided<String>) : Provided<String> by delegate, Required
        """, includeStdlib: false)
    }

    @Test func delegationDiagnosesMismatchedMemberExtensionShapes() throws {
        _ = try semaContext(from: """
        interface Provided { suspend fun String.read(index: Int): String }
        interface DifferentReceiver { suspend fun Int.read(index: Int): String }
        interface NoReceiver { suspend fun read(index: Int): String }
        interface NonSuspend { fun String.read(index: Int): String }
        class WrongReceiver(delegate: Provided) : Provided by delegate, DifferentReceiver
        class MissingReceiver(delegate: Provided) : Provided by delegate, NoReceiver
        class WrongSuspension(delegate: Provided) : Provided by delegate, NonSuspend
        """, expecting: [
            .error("KSWIFTK-SEMA-ABSTRACT", containing: "'WrongReceiver'"),
            .error("KSWIFTK-SEMA-ABSTRACT", containing: "'MissingReceiver'"),
            .error("KSWIFTK-SEMA-ABSTRACT", containing: "'WrongSuspension'"),
        ], includeStdlib: false)
    }
}
#endif
