@testable import CompilerTestSupport
import Testing

extension FieldAnnotationStorageTests {
    @Test
    func acceptsExplicitStorageAndSetterOnlyFieldReferences() throws {
        _ = try semaContext(
            from: """
            @Target(AnnotationTarget.FIELD) annotation class FieldMark

            class Stored {
                @field:FieldMark val explicit: Int
                    field = 1
                    get() = 2

                @FieldMark var setterOnly: Int = 0
                    get() = 1
                    set(value) { field = value }
            }
            """,
            includeStdlib: false
        )
    }
}
