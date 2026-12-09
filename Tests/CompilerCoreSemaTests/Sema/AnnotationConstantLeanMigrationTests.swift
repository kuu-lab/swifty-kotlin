@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AnnotationConstantLeanMigrationTests {
    private static let arrayFactories = """
        package kotlin
        fun <T> arrayOf(vararg elements: T): Array<T> = elements as Array<T>
        fun intArrayOf(vararg elements: Int): IntArray = elements
        """

    @Test
    func acceptsEnumClassLiteralsFactoriesAndFoldedValues() throws {
        _ = try semaContext(from: [Self.arrayFactories, """
            import kotlin.reflect.KClass
            enum class Direction { NORTH }
            const val OFFSET = 1 + 2
            annotation class Inner(val direction: Direction, val types: Array<KClass<*>>)
            annotation class Outer(
                val inner: Inner = Inner(Direction.NORTH, arrayOf(Direction::class)),
                val numbers: IntArray = intArrayOf(OFFSET, 4)
            )
            @Outer(Inner(Direction.NORTH, kotlin.arrayOf(String::class)), intArrayOf(OFFSET))
            class Tagged
            """], includeStdlib: false)
    }

    @Test
    func rejectsNonconstantElementsInsideAnnotationConstructors() throws {
        _ = try semaContext(from: [Self.arrayFactories, """
            fun runtimeValue(): Int = 1
            annotation class Inner(val numbers: IntArray)
            annotation class Outer(val inner: Inner = Inner(intArrayOf(0, runtimeValue())))
            @Outer(Inner(intArrayOf(0, runtimeValue(), 2))) class Tagged
            """], expecting: [
                .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST", containing: "default values"),
                .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST", containing: "arguments"),
            ], includeStdlib: false)
    }

    @Test
    func rejectsSameNamedArrayFactoryOutsideKotlinPackage() throws {
        _ = try semaContext(from: [Self.arrayFactories, """
            package example
            fun intArrayOf(vararg values: Int): IntArray = kotlin.intArrayOf(*values)
            annotation class Tag(val numbers: IntArray = example.intArrayOf(1))
            """], expecting: [
                .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST", containing: "default values"),
            ], includeStdlib: false)
    }
}
