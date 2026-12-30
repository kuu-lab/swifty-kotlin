import Foundation

extension JVMClasspathIndex {
    func injectJDKStreamPlatformDeclarations(into ctx: CompilationContext) throws {
        func reference(_ name: String) -> JVMValueType {
            .reference(name, nullable: false)
        }
        func method(
            _ owner: String,
            _ name: String,
            _ parameters: [JVMValueType],
            _ result: JVMValueType,
            isStatic: Bool = false,
            isInterface: Bool = false,
            isAbstract: Bool = true
        ) -> JVMForeignMethod {
            JVMForeignMethod(
                owner: owner,
                name: name,
                descriptor: "(" + parameters.map(\.descriptor).joined() + ")" + result.descriptor,
                parameters: parameters,
                result: result,
                isStatic: isStatic,
                isInterface: isInterface,
                isAbstract: isAbstract
            )
        }

        let stream = reference("java/util/stream/Stream")
        let intStream = reference("java/util/stream/IntStream")
        let longStream = reference("java/util/stream/LongStream")
        let doubleStream = reference("java/util/stream/DoubleStream")
        let collector = reference("java/util/stream/Collector")
        let spliterator = reference("java/util/Spliterator")
        let optional = reference("java/util/Optional")
        let optionalInt = reference("java/util/OptionalInt")
        let optionalLong = reference("java/util/OptionalLong")
        let optionalDouble = reference("java/util/OptionalDouble")
        let function = reference("java/util/function/Function")
        let predicate = reference("java/util/function/Predicate")
        let consumer = reference("java/util/function/Consumer")
        let supplier = reference("java/util/function/Supplier")
        let toIntFunction = reference("java/util/function/ToIntFunction")
        let toLongFunction = reference("java/util/function/ToLongFunction")
        let toDoubleFunction = reference("java/util/function/ToDoubleFunction")
        let intFunction = reference("java/util/function/IntFunction")
        let intConsumer = reference("java/util/function/IntConsumer")
        let intPredicate = reference("java/util/function/IntPredicate")
        let intUnaryOperator = reference("java/util/function/IntUnaryOperator")
        let longConsumer = reference("java/util/function/LongConsumer")
        let longPredicate = reference("java/util/function/LongPredicate")
        let longUnaryOperator = reference("java/util/function/LongUnaryOperator")
        let doubleConsumer = reference("java/util/function/DoubleConsumer")
        let doublePredicate = reference("java/util/function/DoublePredicate")
        let doubleUnaryOperator = reference("java/util/function/DoubleUnaryOperator")

        let declarations: [(String, String, UInt16, String?, [String], [JVMForeignMethod])] = [
            ("java/util/function/ToLongFunction", """
            package java.util.function
            fun interface ToLongFunction<T> { fun applyAsLong(value: T): Long }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/ToLongFunction", "applyAsLong", [.reference("java/lang/Object", nullable: true)], .long, isInterface: true),
            ]),
            ("java/util/function/ToDoubleFunction", """
            package java.util.function
            fun interface ToDoubleFunction<T> { fun applyAsDouble(value: T): Double }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/ToDoubleFunction", "applyAsDouble", [.reference("java/lang/Object", nullable: true)], .double, isInterface: true),
            ]),
            ("java/util/function/LongConsumer", """
            package java.util.function
            fun interface LongConsumer { fun accept(value: Long) }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/LongConsumer", "accept", [.long], .unit, isInterface: true),
            ]),
            ("java/util/function/LongPredicate", """
            package java.util.function
            fun interface LongPredicate { fun test(value: Long): Boolean }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/LongPredicate", "test", [.long], .boolean, isInterface: true),
            ]),
            ("java/util/function/LongUnaryOperator", """
            package java.util.function
            fun interface LongUnaryOperator { fun applyAsLong(value: Long): Long }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/LongUnaryOperator", "applyAsLong", [.long], .long, isInterface: true),
            ]),
            ("java/util/function/DoubleConsumer", """
            package java.util.function
            fun interface DoubleConsumer { fun accept(value: Double) }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/DoubleConsumer", "accept", [.double], .unit, isInterface: true),
            ]),
            ("java/util/function/DoublePredicate", """
            package java.util.function
            fun interface DoublePredicate { fun test(value: Double): Boolean }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/DoublePredicate", "test", [.double], .boolean, isInterface: true),
            ]),
            ("java/util/function/DoubleUnaryOperator", """
            package java.util.function
            fun interface DoubleUnaryOperator { fun applyAsDouble(value: Double): Double }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/DoubleUnaryOperator", "applyAsDouble", [.double], .double, isInterface: true),
            ]),
            ("java/util/function/Function", """
            package java.util.function
            fun interface Function<T, R> { fun apply(value: T): R }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/Function", "apply", [.reference("java/lang/Object", nullable: true)], .reference("java/lang/Object", nullable: true), isInterface: true),
            ]),
            ("java/util/function/Predicate", """
            package java.util.function
            fun interface Predicate<T> { fun test(value: T): Boolean }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/Predicate", "test", [.reference("java/lang/Object", nullable: true)], .boolean, isInterface: true),
            ]),
            ("java/util/function/Consumer", """
            package java.util.function
            fun interface Consumer<T> { fun accept(value: T) }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/Consumer", "accept", [.reference("java/lang/Object", nullable: true)], .unit, isInterface: true),
            ]),
            ("java/util/function/Supplier", """
            package java.util.function
            fun interface Supplier<T> { fun get(): T }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/Supplier", "get", [], .reference("java/lang/Object", nullable: true), isInterface: true),
            ]),
            ("java/util/function/IntConsumer", """
            package java.util.function
            fun interface IntConsumer { fun accept(value: Int) }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/IntConsumer", "accept", [.int], .unit, isInterface: true),
            ]),
            ("java/util/function/IntPredicate", """
            package java.util.function
            fun interface IntPredicate { fun test(value: Int): Boolean }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/IntPredicate", "test", [.int], .boolean, isInterface: true),
            ]),
            ("java/util/function/IntUnaryOperator", """
            package java.util.function
            fun interface IntUnaryOperator { fun applyAsInt(value: Int): Int }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/function/IntUnaryOperator", "applyAsInt", [.int], .int, isInterface: true),
            ]),
            ("java/util/Spliterator", """
            package java.util
            interface Spliterator<T> {
                interface OfLong
                interface OfDouble
            }
            """, 0x0601, "java/lang/Object", [], []),
            ("java/util/Spliterators", """
            package java.util
            class Spliterators private constructor() {
                companion object {
                    external fun <T> spliteratorUnknownSize(iterator: kotlin.collections.Iterator<T>, characteristics: Int): java.util.Spliterator<T>
                }
            }
            """, 0x0031, "java/lang/Object", [], [
                method("java/util/Spliterators", "spliteratorUnknownSize", [.reference("java/util/Iterator", nullable: false), .int], spliterator, isStatic: true, isAbstract: false),
            ]),
            ("java/util/Optional", """
            package java.util
            class Optional<T> private constructor() {
                external fun get(): T
            }
            """, 0x0031, "java/lang/Object", [], [
                method("java/util/Optional", "get", [], .reference("java/lang/Object", nullable: true), isAbstract: false),
            ]),
            ("java/util/OptionalInt", """
            package java.util
            class OptionalInt private constructor() {
                external fun getAsInt(): Int
            }
            """, 0x0031, "java/lang/Object", [], [
                method("java/util/OptionalInt", "getAsInt", [], .int, isAbstract: false),
            ]),
            ("java/util/OptionalLong", """
            package java.util
            class OptionalLong private constructor() {
                external fun getAsLong(): Long
            }
            """, 0x0031, "java/lang/Object", [], [
                method("java/util/OptionalLong", "getAsLong", [], .long, isAbstract: false),
            ]),
            ("java/util/OptionalDouble", """
            package java.util
            class OptionalDouble private constructor() {
                external fun getAsDouble(): Double
            }
            """, 0x0031, "java/lang/Object", [], [
                method("java/util/OptionalDouble", "getAsDouble", [], .double, isAbstract: false),
            ]),
            ("java/util/stream/Collector", """
            package java.util.stream
            interface Collector<T, A, R>
            """, 0x0601, "java/lang/Object", [], []),
            ("java/util/stream/Stream", """
            package java.util.stream
            import java.util.function.Consumer
            import java.util.function.Function
            import java.util.function.Predicate
            import java.util.function.ToDoubleFunction
            import java.util.function.ToLongFunction
            import java.util.function.ToIntFunction
            interface Stream<T> {
                fun <R> map(mapper: Function<in T, out R>): Stream<R>
                fun filter(predicate: Predicate<in T>): Stream<T>
                fun forEach(action: Consumer<in T>)
                fun count(): Long
                fun findFirst(): java.util.Optional<T>
                fun <R> collect(collector: Collector<in T, *, R>): R
                fun mapToInt(mapper: ToIntFunction<in T>): IntStream
                fun mapToLong(mapper: ToLongFunction<in T>): java.util.stream.LongStream
                fun mapToDouble(mapper: ToDoubleFunction<in T>): java.util.stream.DoubleStream
            }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/stream/Stream", "map", [function], stream, isInterface: true),
                method("java/util/stream/Stream", "filter", [predicate], stream, isInterface: true),
                method("java/util/stream/Stream", "forEach", [consumer], .unit, isInterface: true),
                method("java/util/stream/Stream", "count", [], .long, isInterface: true),
                method("java/util/stream/Stream", "findFirst", [], optional, isInterface: true),
                method("java/util/stream/Stream", "collect", [collector], .reference("java/lang/Object", nullable: true), isInterface: true),
                method("java/util/stream/Stream", "mapToInt", [toIntFunction], intStream, isInterface: true),
                method("java/util/stream/Stream", "mapToLong", [toLongFunction], longStream, isInterface: true),
                method("java/util/stream/Stream", "mapToDouble", [toDoubleFunction], doubleStream, isInterface: true),
            ]),
            ("java/util/stream/IntStream", """
            package java.util.stream
            import java.util.function.IntConsumer
            import java.util.function.IntFunction
            import java.util.function.IntPredicate
            import java.util.function.IntUnaryOperator
            interface IntStream {
                fun sum(): Int
                fun count(): Long
                fun findFirst(): java.util.OptionalInt
                fun map(mapper: IntUnaryOperator): IntStream
                fun filter(predicate: IntPredicate): IntStream
                fun forEach(action: IntConsumer)
                fun <R> mapToObj(mapper: IntFunction<out R>): Stream<R>
                fun boxed(): Stream<Int>
                companion object {
                    external fun range(startInclusive: Int, endExclusive: Int): IntStream
                }
            }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/stream/IntStream", "sum", [], .int, isInterface: true),
                method("java/util/stream/IntStream", "count", [], .long, isInterface: true),
                method("java/util/stream/IntStream", "findFirst", [], optionalInt, isInterface: true),
                method("java/util/stream/IntStream", "map", [intUnaryOperator], intStream, isInterface: true),
                method("java/util/stream/IntStream", "filter", [intPredicate], intStream, isInterface: true),
                method("java/util/stream/IntStream", "forEach", [intConsumer], .unit, isInterface: true),
                method("java/util/stream/IntStream", "mapToObj", [intFunction], stream, isInterface: true),
                method("java/util/stream/IntStream", "boxed", [], stream, isInterface: true),
                method("java/util/stream/IntStream", "range", [.int, .int], intStream, isStatic: true, isInterface: true, isAbstract: false),
            ]),
            ("java/util/stream/LongStream", """
            package java.util.stream
            import java.util.function.LongConsumer
            import java.util.function.LongPredicate
            import java.util.function.LongUnaryOperator
            interface LongStream {
                fun sum(): Long
                fun count(): Long
                fun findFirst(): java.util.OptionalLong
                fun map(mapper: LongUnaryOperator): LongStream
                fun filter(predicate: LongPredicate): LongStream
                fun forEach(action: LongConsumer)
            }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/stream/LongStream", "sum", [], .long, isInterface: true),
                method("java/util/stream/LongStream", "count", [], .long, isInterface: true),
                method("java/util/stream/LongStream", "findFirst", [], optionalLong, isInterface: true),
                method("java/util/stream/LongStream", "map", [longUnaryOperator], longStream, isInterface: true),
                method("java/util/stream/LongStream", "filter", [longPredicate], longStream, isInterface: true),
                method("java/util/stream/LongStream", "forEach", [longConsumer], .unit, isInterface: true),
            ]),
            ("java/util/stream/DoubleStream", """
            package java.util.stream
            import java.util.function.DoubleConsumer
            import java.util.function.DoublePredicate
            import java.util.function.DoubleUnaryOperator
            interface DoubleStream {
                fun sum(): Double
                fun count(): Long
                fun findFirst(): java.util.OptionalDouble
                fun map(mapper: DoubleUnaryOperator): DoubleStream
                fun filter(predicate: DoublePredicate): DoubleStream
                fun forEach(action: DoubleConsumer)
            }
            """, 0x0601, "java/lang/Object", [], [
                method("java/util/stream/DoubleStream", "sum", [], .double, isInterface: true),
                method("java/util/stream/DoubleStream", "count", [], .long, isInterface: true),
                method("java/util/stream/DoubleStream", "findFirst", [], optionalDouble, isInterface: true),
                method("java/util/stream/DoubleStream", "map", [doubleUnaryOperator], doubleStream, isInterface: true),
                method("java/util/stream/DoubleStream", "filter", [doublePredicate], doubleStream, isInterface: true),
                method("java/util/stream/DoubleStream", "forEach", [doubleConsumer], .unit, isInterface: true),
            ]),
            ("java/util/stream/Collectors", """
            package java.util.stream
            class Collectors private constructor() {
                companion object {
                    external fun <T> toList(): Collector<T, *, kotlin.collections.List<T>>
                    external fun <T> toSet(): Collector<T, *, kotlin.collections.Set<T>>
                }
            }
            """, 0x0031, "java/lang/Object", [], [
                method("java/util/stream/Collectors", "toList", [], collector, isStatic: true, isAbstract: false),
                method("java/util/stream/Collectors", "toSet", [], collector, isStatic: true, isAbstract: false),
            ]),
            ("java/util/stream/StreamSupport", """
            package java.util.stream
            import java.util.Spliterator
            class StreamSupport private constructor() {
                companion object {
                    external fun <T> stream(spliterator: Spliterator<T>, parallel: Boolean): Stream<T>
                    external fun <T> stream(supplier: java.util.function.Supplier<Spliterator<T>>, characteristics: Int, parallel: Boolean): Stream<T>
                }
            }
            """, 0x0031, "java/lang/Object", [], [
                method("java/util/stream/StreamSupport", "stream", [spliterator, .boolean], stream, isStatic: true, isAbstract: false),
                method("java/util/stream/StreamSupport", "stream", [supplier, .int, .boolean], stream, isStatic: true, isAbstract: false),
            ]),
        ]

        let jdkClassesWithFallbackDeclarations: Set<String> = [
            "java/util/function/ToLongFunction",
            "java/util/function/ToDoubleFunction",
            "java/util/function/LongConsumer",
            "java/util/function/LongPredicate",
            "java/util/function/LongUnaryOperator",
            "java/util/function/DoubleConsumer",
            "java/util/function/DoublePredicate",
            "java/util/function/DoubleUnaryOperator",
            "java/util/Optional",
            "java/util/OptionalInt",
            "java/util/OptionalLong",
            "java/util/OptionalDouble",
            "java/util/stream/LongStream",
            "java/util/stream/DoubleStream",
        ]
        for (name, source, flags, superclass, interfaces, methods) in declarations {
            if jdkClassesWithFallbackDeclarations.contains(name), classes[name] != nil { continue }
            let info = JVMClassInfo(name: name, flags: flags, superclass: superclass, interfaces: interfaces, methods: methods)
            let path = "<kswiftk-jvm>/stream/" + name + ".kt"
            guard !ctx.sourceManager.containsFile(path: path) else { throw JVMClassfileFormatError() }
            guard let file = ctx.sourceManager.addGeneratedJVMDeclaration(
                path: path, contents: Data(source.utf8), provenance: .jdkStreamPlatform
            ) else { throw JVMClassfileFormatError() }
            ctx.jvmJDKPlatformDeclarationFiles.insert(file)
            sourceClasses[file] = info
            if classes[name] == nil { classes[name] = info }
        }
    }
}
