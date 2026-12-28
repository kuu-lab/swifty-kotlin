#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func m13JavaAndKotlinValueConstructorConsumers() throws {
        try withWorkspace { root in
            let result = try compile("""
            package abi
            @JvmInline value class I(val value: Int = 11) { constructor(s: String, offset: Int = 1): this((if (s == "abc") 3 else 4) + offset) }
            @JvmInline value class Outer(val value: I = I())
            class Carrier(var first: I, var second: Outer)
            @JvmInline value class Numbers(val value: IntArray = intArrayOf(4, 5))
            @JvmInline value class Items<T>(val value: Array<T>) { fun first(): T = value[0] }
            @JvmInline value class Values<T>(val value: List<T>)
            @JvmInline value class Nested<T>(val value: Values<T>)
            @JvmName("javaNested") fun nested(v: Nested<String>): Nested<String> = v
            @JvmName("javaEcho") fun echo(v: Outer): Outer = v
            """, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path, runtime = try m11Runtime()
            try """
            import abi.*
            fun main() {
                println(I()); println(I("abc")); println(I("abc", 2)); println(Outer()); println(Numbers())
                println(echo(Outer(I(21))).value.value)
                println(nested(Nested(Values(listOf("nested")))).value.value[0])
                val items = Items(arrayOf("a", "b")); val raw: Array<String> = items.value; println(raw[1])
                val ctor = I::class.constructors.first { it.parameters.size == 2 }
                println(ctor.parameters[1].isOptional); println(ctor.call("abcd", 3))
                println(Outer::class.constructors.first().call(I(42)))
                val carrier = Carrier(I(3), Outer(I(4)))
                carrier.first = I(7)
                carrier.second = Outer(I(9))
                check(carrier.first.value == 7 && carrier.second.value.value == 9)
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", jar + ":" + runtime, "-d", "consumer.jar"], root: root)
            for cp in [jar + ":" + runtime, runtime + ":" + jar] {
                #expect(try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + cp, "ConsumerKt"]).stdout == "I(value=11)\nI(value=4)\nI(value=5)\nOuter(value=I(value=11))\nNumbers(value=[4, 5])\n21\nnested\nb\ntrue\nI(value=7)\nOuter(value=I(value=42))\n")
            }
            try """
            public class Consumer {
                public static void main(String[] args) throws Exception {
                    if (!java.lang.reflect.Modifier.isPublic(abi.Carrier.class.getDeclaredConstructor(int.class, int.class, kotlin.jvm.internal.DefaultConstructorMarker.class).getModifiers())) throw new AssertionError("missing value-class marker constructor");
                    System.out.println(abi.HelloKt.javaEcho(21));
                    System.out.println(abi.Outer.class.getDeclaredField("value").getType().getName());
                    System.out.println(abi.I.class.getMethod("constructor-impl$default", int.class, int.class, kotlin.jvm.internal.DefaultConstructorMarker.class).invoke(null, 0, 1, null));
                    System.out.println(abi.I.class.getMethod("constructor-impl$default", String.class, int.class, int.class, kotlin.jvm.internal.DefaultConstructorMarker.class).invoke(null, "abc", 0, 2, null));
                    System.out.println(abi.Numbers.class.getMethod("constructor-impl$default", int[].class, int.class, kotlin.jvm.internal.DefaultConstructorMarker.class).getReturnType().getName());
                    System.out.println(abi.Items.class.getDeclaredField("value").getGenericType().getTypeName());
                    System.out.println(abi.Items.class.getMethod("constructor-impl", Object[].class).getGenericReturnType().getTypeName());
                    System.out.println(abi.Items.class.getMethod("first-impl", Object[].class).getGenericParameterTypes()[0].getTypeName());
                    System.out.println(abi.Nested.class.getDeclaredField("value").getType().getName());
                    System.out.println(abi.Nested.class.getDeclaredField("value").getGenericType().getTypeName());
                    System.out.println(abi.Nested.class.getMethod("constructor-impl", java.util.List.class).getGenericReturnType().getTypeName());
                    System.out.println(abi.HelloKt.class.getMethod("javaNested", java.util.List.class).getGenericReturnType().getTypeName());
                }
            }
            """.write(to: root.appendingPathComponent("Consumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar + ":" + runtime, "Consumer.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar + ":" + runtime, "Consumer"]).stdout == "21\nint\n11\n4\n[I\nT[]\njava.lang.Object[]\njava.lang.Object[]\njava.util.List\njava.util.List<T>\njava.util.List<T>\njava.util.List<java.lang.String>\n")
        }
    }
}
#endif
