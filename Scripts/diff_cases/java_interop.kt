import java.util.ArrayDeque
import java.lang.IllegalArgumentException as JavaIllegalArgumentException
import java.lang.IllegalArgumentException
import java.security.MessageDigest
import java.security.NoSuchAlgorithmException
import java.util.NoSuchElementException
import java.util.NoSuchElementException as JavaNoSuchElementException

import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReferenceArray
import java.util.ArrayList
import java.util.Arrays
import java.util.Collections
import java.util.Comparator
import java.util.Optional
import java.util.Random
import java.util.stream.IntStream
import java.util.stream.Stream
import java.util.UUID
import kotlin.uuid.Uuid
import kotlin.uuid.toKotlinUuid
import kotlin.uuid.getUuid
import kotlin.uuid.putUuid
import java.nio.ByteBuffer
import kotlin.reflect.KClass

@OptIn(kotlin.uuid.ExperimentalUuidApi::class)
private fun caseMigratedJavaUuidToKotlinUuidPreservesBothHalvesAndNil() {
    val high = UUID(Long.MIN_VALUE, -1L).toKotlinUuid()
    val low = UUID(0x0102030405060708L, Long.MIN_VALUE).toKotlinUuid()
    val nil = UUID(0L, 0L).toKotlinUuid()
    println(high.toHexString())
    println(low.toHexString())
    println(nil == Uuid.NIL)
}

@OptIn(kotlin.uuid.ExperimentalUuidApi::class)
private fun caseMigratedUuidAtReadsNilUuidFromByteBuffer() {
    val nilBytes = Uuid.NIL.toByteArray()
    val buf = ByteBuffer.wrap(nilBytes)
    val readback = buf.getUuid(0)
    println(readback.toString())
}

@OptIn(kotlin.uuid.ExperimentalUuidApi::class)
private fun caseMigratedUuidPutUuidRoundTripPreservesValue() {
    val original = Uuid.fromLongs(0L, 1L)
    val buf = ByteBuffer.wrap(Uuid.NIL.toByteArray())
    buf.putUuid(0, original)
    val readback = buf.getUuid(0)
    println(readback.toString())
}

@OptIn(kotlin.uuid.ExperimentalUuidApi::class)
private fun caseMigratedUuidPutUuidOverwritesBuffer() {
    val uuid = Uuid.fromLongs(0x0102030405060708L, 0x090a0b0c0d0e0f10L)
    val buf = ByteBuffer.wrap(Uuid.NIL.toByteArray())
    buf.putUuid(0, uuid)
    println(buf.get(0))
    println(buf.get(15))
    val readback = buf.getUuid(0)
    println(readback.toString())
}

private class AtomicArrayBoundsToken(val value: Int)
private fun caseJavaAtomicReferenceArrayCheckedBounds() {
    println("[java_atomic_reference_array_bounds]")
    val a = AtomicReferenceArray<AtomicArrayBoundsToken>(1)
    val token = AtomicArrayBoundsToken(7)
    a[0] = token
    val replacement = AtomicArrayBoundsToken(9)
    var calls = 0
    val lower = -1
    try { a[lower]; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a[lower] = replacement; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndSet(lower, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.compareAndSet(lower, token, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.weakCompareAndSet(lower, token, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.lazySet(lower, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndUpdate(lower) { calls++; replacement }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.updateAndGet(lower) { calls++; replacement }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndAccumulate(lower, replacement) { old, x -> calls++; x }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.accumulateAndGet(lower, replacement) { old, x -> calls++; x }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    val upper = 1
    try { a[upper]; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a[upper] = replacement; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndSet(upper, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.compareAndSet(upper, token, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.weakCompareAndSet(upper, token, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.lazySet(upper, replacement); println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndUpdate(upper) { calls++; replacement }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.updateAndGet(upper) { calls++; replacement }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.getAndAccumulate(upper, replacement) { old, x -> calls++; x }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    try { a.accumulateAndGet(upper, replacement) { old, x -> calls++; x }; println(false) } catch (e: IndexOutOfBoundsException) { println(true) }
    println(calls)
    println(a[0] === token)
}

private fun <T> javaAtomicArrayUpdate(a: AtomicReferenceArray<T>, value: T?): T? =
    a.getAndUpdate(0, { value })
private fun caseJavaAtomicReferenceArrayUpdates() {
    println("[java_atomic_reference_array_updates]")
    val a = AtomicReferenceArray<AtomicArrayBoundsToken>(2)
    val first = AtomicArrayBoundsToken(1)
    val next = AtomicArrayBoundsToken(2)
    val forced = AtomicArrayBoundsToken(3)
    println(javaAtomicArrayUpdate(a, first) == null)
    var calls = 0
    println(a.getAndUpdate(0, { old ->
        calls++
        if (calls == 1) a[0] = forced
        next
    }) === forced)
    println(calls)
    println(a[0] === next)
    calls = 0
    println(a.updateAndGet(0, {
        calls++
        if (calls == 1) a[0] = forced
        null
    }) == null)
    println(calls)
    println(a[0] == null)
    calls = 0
    println(a.getAndAccumulate(0, first, { old, x ->
        calls++
        if (calls == 1) a[0] = forced
        x
    }) === forced)
    println(calls)
    println(a[0] === first)
    calls = 0
    println(a.accumulateAndGet(0, next, { old, x ->
        calls++
        if (calls == 1) a[0] = forced
        x
    }) === next)
    println(calls)
    println(a[0] === next)
    println(a.getAndUpdate(0) { null } === next)
    println(a.updateAndGet(0) { first } === first)
    println(a.getAndAccumulate(0, null) { old, x -> x } === first)
    println(a.accumulateAndGet(0, next) { old, x -> x } === next)
    println(a[1] == null)
    val b = AtomicReferenceArray<Long>(1)
    println(b.getAndUpdate(0) { 4294967297L } == null)
    println(b.updateAndGet(0) { 4294967298L } == 4294967298L)
    println(b.getAndAccumulate(0, -4294967297L) { old, x -> x } == 4294967298L)
    println(b.accumulateAndGet(0, null) { old, x -> x } == null)
}
private fun caseJavaAtomicIntegerDirectConstruction() {
    val counter = AtomicInteger(0)
    counter.incrementAndGet()
    counter.incrementAndGet()
    counter.addAndGet(3)
    println(counter.get())
}

fun caseJavaCollectionSort(): String {
    val values = ArrayList<Int>()
    values.add(3)
    values.add(1)
    values.add(2)
    Collections.sort(values)
    return "${values.joinToString(",")}|${values.javaClass.simpleName}"
}

private class CopyList<E>(initial: Collection<E>) : ArrayList<E>(initial)
private class CopyLinkedSet<E>(initial: Collection<E>) : LinkedHashSet<E>(initial)
private class CopyTreeSet<E : Comparable<E>>(initial: Collection<E>) : java.util.TreeSet<E>(initial)
private class CopyHashMap<K, V>(initial: Map<K, V>) : HashMap<K, V>(initial)
private class CopyLinkedMap<K, V>(initial: Map<K, V>) : LinkedHashMap<K, V>(initial)

private fun caseCollectionCopyConstructorDelegation() {
    val list = CopyList(listOf("a", "b"))
    println(list.size)
    println(list[1])
    list.add("c")
    println(list.size)

    val set = CopyLinkedSet(listOf("x", "y"))
    println(set.size)
    println(set.contains("y"))

    val tree = CopyTreeSet(listOf("b", "a"))
    println(tree.size)
    println(tree.first())

    val map = CopyHashMap(mapOf("k" to 1, "j" to 2))
    println(map.size)
    println(map["j"])
    map["i"] = 3
    println(map.size)

    val linkedMap = CopyLinkedMap(mapOf("m" to 4))
    println(linkedMap.size)
    println(linkedMap["m"])
}

fun caseIntStreamAverageOverflow(): String {
    val maximumAverage = IntStream.of(Int.MAX_VALUE, Int.MAX_VALUE).average().getAsDouble()
    val wrappedSum = IntStream.of(Int.MAX_VALUE, Int.MAX_VALUE).sum()
    val minimumAverage = IntStream.of(Int.MIN_VALUE, Int.MIN_VALUE).average().getAsDouble()
    val mixedAverage = IntStream.of(Int.MAX_VALUE, Int.MIN_VALUE).average().getAsDouble()
    return "$maximumAverage|$wrappedSum|$minimumAverage|$mixedAverage"
}

private fun caseJavaSystemOutputFormatting() {
    System.out.println(42)
    System.out.println(4.5)
    System.out.println(true)
    System.out.println('Z')
    System.out.println(charArrayOf('a', 'b'))
    System.out.println(null as Any?)
    System.out.print("x")
    System.out.print(7)
    System.out.println()
    System.out.printf("n=%d s=%s%n", 1, "two")
    System.out.printf("%5d|%-5d|%05d%n", 42, 42, 42)
    System.out.format("f=%d%n", 9)
    System.out.printf("%s", "chained").println()
}

fun caseJavaStreamPipelineSingleUse(): String {
    val stream = IntStream.of(1, 2, 2, 3).mapToObj { "value$it" }.distinct()
    val result = stream.toList().joinToString(",")
    val secondUse = try {
        stream.count().toString()
    } catch (failure: IllegalStateException) {
        failure.javaClass.simpleName
    }
    return "$result|$secondUse"
}

private fun <T> streamFirst(s: Stream<T>): Optional<T> = s.findFirst()
private fun <T> streamAny(s: Stream<T>): Optional<T> = s.findAny()
private fun <T> streamReduce(s: Stream<T>, op: java.util.function.BinaryOperator<T>): Optional<T> = s.reduce(op)
private fun <T> streamMax(s: Stream<T>, comparator: Comparator<in T>): Optional<T> = s.max(comparator)
private fun <T> streamMin(s: Stream<T>, comparator: Comparator<in T>): Optional<T> = s.min(comparator)

private fun streamTerminalNpe(label: String, f: () -> Unit) {
    try { f(); println("$label: missed") }
    catch (e: NullPointerException) { println("$label: NPE") }
}
private fun caseJavaStreamOptionalBounds() {
    val nullsFirst = Comparator<String?> { a, b ->
        if (a == null) { if (b == null) 0 else -1 }
        else if (b == null) 1 else a.compareTo(b)
    }
    println(streamFirst(Stream.of<String?>("x", null)).get())
    println(streamAny(Stream.empty<String?>()).isEmpty())
    println(Stream.ofNullable<String?>(null).count())
    println(Stream.of<String?>(null, "x").map { it ?: "fallback" }.toList())
    println(streamReduce(Stream.of("x", "y")) { a, b -> a + b }.get())
    println(streamReduce(Stream.empty<String?>()) { a, _ -> a }.isEmpty())
    println(streamMax(Stream.of<String?>("a", null), nullsFirst).get())
    println(streamMin(Stream.empty<String?>(), nullsFirst).isEmpty())
    streamTerminalNpe("first") { streamFirst(Stream.of<String?>(null, "x")) }
    streamTerminalNpe("any") { streamAny(Stream.of<String?>(null)) }
    streamTerminalNpe("reduce") { streamReduce(Stream.of<String?>("x", "y")) { _, _ -> null } }
    streamTerminalNpe("max") { streamMax(Stream.of<String?>(null), nullsFirst) }
    streamTerminalNpe("min") { streamMin(Stream.of<String?>("a", null), nullsFirst) }
    val present = streamFirst(Stream.of<String?>("x", null))
    println(present.filter { it == "x" }.get())
    println(present.filter { false }.isEmpty())
    println(streamFirst(Stream.empty<String?>()).filter { error("empty predicate") }.isEmpty())
    println(Optional.empty<String>().isEmpty())
    println(Optional.ofNullable<String>(null).isEmpty())
}

private fun <T> arraySliceStream(values: Array<out T>, start: Int, end: Int): Stream<T> =
    Arrays.stream(values, start, end)

private fun <T> materializeStream(stream: Stream<T>): Array<Any?> = stream.toArray()

private fun caseJavaGenericStreamArrayMaterialization() {
    val values = arrayOf<String?>("before", null, "inside", "after")
    val selected = arraySliceStream(values, 1, 3)
    println(materializeStream(selected).joinToString())
    try {
        selected.count()
        println("second: missed")
    } catch (e: IllegalStateException) {
        println("second: rejected")
    }
    println(materializeStream(arraySliceStream(values, 2, 2)).size)
    try {
        arraySliceStream(values, -1, 2)
        println("bounds: missed")
    } catch (e: IndexOutOfBoundsException) {
        println("bounds: rejected")
    }
    val boxed: Array<Any?> = materializeStream(Stream.of<Any?>(Long.MIN_VALUE, 17, null, "tail"))
    println(boxed.joinToString())
    println(boxed[0] is Long)
    println(boxed[1] is Int)
    println(boxed[2] == null)
    println(materializeStream(Stream.empty<String>()).size)
}

open class JavaClassBase {
    fun inheritedVisible(): String = "base"
    private fun inheritedHidden(): String = "hidden"
}

class JavaClassDerived : JavaClassBase() {
    fun declaredVisible(): String = "derived"
    private fun declaredHidden(): String = "hidden"
}

class JavaClassUnrelated

private fun hasJavaClassMethod(methods: Array<java.lang.reflect.Method>, name: String): Boolean {
    for (method in methods) {
        if (method.getName() == name) return true
    }
    return false
}

private fun caseJavaClassAssignabilityAndInheritedMethods() {
    println(JavaClassBase::class.java.isAssignableFrom(JavaClassDerived::class.java))
    println(JavaClassDerived::class.java.isAssignableFrom(JavaClassBase::class.java))
    println(JavaClassDerived::class.java.isAssignableFrom(JavaClassDerived::class.java))
    println(JavaClassBase::class.java.isAssignableFrom(JavaClassUnrelated::class.java))
    println(Any::class.java.isAssignableFrom(JavaClassDerived::class.java))

    val methods = JavaClassDerived::class.java.getMethods()
    println(hasJavaClassMethod(methods, "declaredVisible"))
    println(hasJavaClassMethod(methods, "inheritedVisible"))
    println(!hasJavaClassMethod(methods, "declaredHidden"))
    println(!hasJavaClassMethod(methods, "inheritedHidden"))

    println("x".javaClass.isInstance("y"))
    println("x".javaClass.simpleName)
    println("x".javaClass.getSimpleName())
}

private class JavaClassAssignabilityShadow {
    fun isAssignableFrom(other: JavaClassAssignabilityShadow): Int = if (other === this) 7 else 9
}
private fun typedJavaClassAssignable(base: java.lang.Class<*>, derived: java.lang.Class<*>): kotlin.Boolean = base.isAssignableFrom(derived)
private fun nullableJavaClassAssignable(base: java.lang.Class<*>?, derived: java.lang.Class<*>): kotlin.Boolean? = base?.isAssignableFrom(derived)
private fun caseJavaClassAssignabilityBooleanType() {
    val a: kotlin.Boolean = JavaClassBase::class.java.isAssignableFrom(JavaClassDerived::class.java)
    val b: kotlin.Boolean = JavaClassDerived::class.java.isAssignableFrom(JavaClassBase::class.java)
    println(a)
    println(b)
    println(typedJavaClassAssignable(JavaClassBase::class.java, JavaClassDerived::class.java))
    println(typedJavaClassAssignable(JavaClassBase::class.java, JavaClassUnrelated::class.java))
    println(!b && a)
    println(if (a) "yes" else "no")
    println(nullableJavaClassAssignable(null, JavaClassBase::class.java))
    println(nullableJavaClassAssignable(JavaClassBase::class.java, JavaClassDerived::class.java))
    val boxed: Any = a
    println(boxed)
    val shadow = JavaClassAssignabilityShadow()
    println(shadow.isAssignableFrom(shadow))
    println(shadow.isAssignableFrom(JavaClassAssignabilityShadow()))
}

private fun caseJavaLangWrapperStaticSurface() {
    println("[java_lang_wrapper_static_surface]")
    println(java.lang.Float.parseFloat("1.5"))
    println(java.lang.Float.toHexString(1.5F))
    println(java.lang.Float.toHexString(Float.MIN_VALUE))
    println(java.lang.Float.toHexString(-0.0F))

    println(java.lang.Boolean.parseBoolean("TrUe"))
    println(java.lang.Boolean.parseBoolean("yes"))
    println(java.lang.Boolean.hashCode(true))

    println(java.lang.Byte.parseByte("5"))
    println(java.lang.Byte.parseByte("7f", 16))
    println(java.lang.Byte.toUnsignedInt((-1).toByte()))

    println(java.lang.Short.parseShort("5"))
    println(java.lang.Short.parseShort("7fff", 16))
    println(java.lang.Short.toUnsignedInt((-1).toShort()))

    println(java.lang.Integer.toHexString(255))
    println(java.lang.Integer.toHexString(-1))
    println(java.lang.Integer.toUnsignedLong(-1))
    println(java.lang.Integer.hashCode(-1))
    println(java.lang.Integer.sum(20, 22))

    println(java.lang.Double.toHexString(1.5))
    println(java.lang.Double.toHexString(-0.0))
    println(java.lang.Double.hashCode(1.5))

    println(java.lang.Long.toHexString(255L))
    println(java.lang.Long.toHexString(-1L))
    println(java.lang.Long.hashCode(-1L))
}

private fun caseKUU2296JavaNoSuchElementException() {
    val noArgument = NoSuchElementException()
    check(noArgument.message == null)

    val created = JavaNoSuchElementException("empty")
    val kotlinType: kotlin.NoSuchElementException = created
    check(kotlinType === created)
    check(kotlinType.message == "empty")
    check(kotlinType.toString() == "java.util.NoSuchElementException: empty")

    try {
        throw created
    } catch (caught: NoSuchElementException) {
        check(caught === created)
        println(caught.message)
    }
}

private fun ClassMappingProbemapped(type: java.lang.Class<String>): KClass<String> = type.kotlin
private fun ClassMappingProbeprimitive(type: KClass<Int>): java.lang.Class<Int>? = type.javaPrimitiveType
private fun <T : Any> ClassMappingProbegeneric(type: java.lang.Class<T>): KClass<T> = type.kotlin

private class ClassMappingProbeMappingSample

private fun caseJvmClassMappingIssue2062() {
    println(ClassMappingProbemapped("value".javaClass) == String::class)
    val integer = ClassMappingProbeprimitive(Int::class)
    println(integer != null)
    println(integer!!.kotlin == Int::class)
    println(integer === ClassMappingProbeprimitive(Int::class))
    println(ClassMappingProbegeneric(integer) == Int::class)
    val erased: Any = integer
    println(erased is java.lang.Class<*>)
    println((erased as java.lang.Class<Int>).kotlin == Int::class)
    println(Boolean::class.javaPrimitiveType!!.kotlin == Boolean::class)
    println(Byte::class.javaPrimitiveType!!.kotlin == Byte::class)
    println(Short::class.javaPrimitiveType!!.kotlin == Short::class)
    println(Long::class.javaPrimitiveType!!.kotlin == Long::class)
    println(Char::class.javaPrimitiveType!!.kotlin == Char::class)
    println(Float::class.javaPrimitiveType!!.kotlin == Float::class)
    println(Double::class.javaPrimitiveType!!.kotlin == Double::class)
    println(String::class.javaPrimitiveType == null)
    println(Unit::class.javaPrimitiveType == null)
    println(UInt::class.javaPrimitiveType == null)
    println(ClassMappingProbeMappingSample::class.javaPrimitiveType == null)
    println(ClassMappingProbeMappingSample().javaClass.kotlin == ClassMappingProbeMappingSample::class)
    println(Nothing::class.javaPrimitiveType != null)
    println(Nothing::class.javaPrimitiveType!!.kotlin == Nothing::class)
    try {
        String::class.javaPrimitiveType!!
        println("unexpected")
    } catch (e: NullPointerException) {
        println("null rejected")
    }
}

private class ClassMappingProbeJavaClassIdentityBox(val value: Int)

private fun caseJavaClassHandlesAreInternedForSameRuntimeType() {
    println(ClassMappingProbeJavaClassIdentityBox(5).javaClass == ClassMappingProbeJavaClassIdentityBox(6).javaClass)
    println(ClassMappingProbeJavaClassIdentityBox(5).javaClass === ClassMappingProbeJavaClassIdentityBox(6).javaClass)
    println(5.javaClass == 6.javaClass)
    println(5.javaClass === 6.javaClass)
    println("x".javaClass == "y".javaClass)
    println("x".javaClass === "y".javaClass)
}

private fun ClassMappingProbebox(): String {
    val voidClass = Void::class
    val primitiveClass = voidClass.javaPrimitiveType
    val nothingClass = Nothing::class
    val nothingPrimitiveClass = nothingClass.javaPrimitiveType
    return if (primitiveClass?.kotlin == voidClass && nothingPrimitiveClass?.kotlin == nothingClass) {
        "OK"
    } else {
        "FAIL"
    }
}

private fun caseJvmClassMappingIssue2391() {
    println(ClassMappingProbebox())
}

private fun digestContractHexSha1(bytes: ByteArray): String = bytes.joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

private fun caseDigestSha1() {
    val md = MessageDigest.getInstance("SHA-1")
    println(md.algorithm)
    println(md.digestLength)
    println(digestContractHexSha1(md.digest("abc".encodeToByteArray())))
    println(digestContractHexSha1(MessageDigest.getInstance("SHA-1").digest()))

    val incremental = MessageDigest.getInstance("SHA-1")
    incremental.update("a".encodeToByteArray())
    incremental.update('b'.code.toByte())
    incremental.update("c".encodeToByteArray())
    println(digestContractHexSha1(incremental.digest()))
    println(digestContractHexSha1(incremental.digest()))

    // JDK digest(data) appends to buffered input rather than resetting.
    incremental.update("zzz".encodeToByteArray())
    println(digestContractHexSha1(incremental.digest("abc".encodeToByteArray())))

    val multiBlock = ByteArray(200) { (it % 256).toByte() }
    println(digestContractHexSha1(MessageDigest.getInstance("SHA-1").digest(multiBlock)))

    // Inputs straddling the 56-byte padding boundary and the
    // 64-byte block edge.
    for (size in listOf(55, 56, 64, 65)) {
        val boundary = ByteArray(size) { (it * 7 + 3).toByte() }
        println(digestContractHexSha1(MessageDigest.getInstance("SHA-1").digest(boundary)))
    }

    val output = ByteArray(30)
    val written = MessageDigest.getInstance("SHA-1").digest(output, 4, 20)
    println(written)
    println(digestContractHexSha1(output))

    println(MessageDigest.getInstance("sha-1").digestLength)
    println(digestContractHexSha1(MessageDigest.getInstance("SHA1").digest("abc".encodeToByteArray())))
    println(digestContractHexSha1(MessageDigest.getInstance("SHA").digest("abc".encodeToByteArray())))

    val sliced = MessageDigest.getInstance("SHA-1")
    val wrapped = "xxabcxx".encodeToByteArray()
    sliced.update(wrapped, 2, 3)
    println(digestContractHexSha1(sliced.digest()))

    println(digestContractHexSha1(MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())))
    println(MessageDigest.getInstance("MD5").digestLength)
    println(digestContractHexSha1(MessageDigest.getInstance("SHA-256").digest("abc".encodeToByteArray())))

    try {
        MessageDigest.getInstance("FOO")
    } catch (e: NoSuchAlgorithmException) {
        println(e.message)
    }
}

private fun digestContractHexSha256(bytes: ByteArray): String = bytes.joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

private fun caseDigestSha256() {
    val md = MessageDigest.getInstance("SHA-256")
    println(md.algorithm)
    println(md.digestLength)
    println(digestContractHexSha256(md.digest("abc".encodeToByteArray())))
    println(digestContractHexSha256(MessageDigest.getInstance("SHA-256").digest()))

    val incremental = MessageDigest.getInstance("SHA-256")
    incremental.update("a".encodeToByteArray())
    incremental.update('b'.code.toByte())
    incremental.update("c".encodeToByteArray())
    println(digestContractHexSha256(incremental.digest()))
    println(digestContractHexSha256(incremental.digest()))

    // JDK digest(data) appends to buffered input rather than resetting.
    incremental.update("zzz".encodeToByteArray())
    println(digestContractHexSha256(incremental.digest("abc".encodeToByteArray())))

    val multiBlock = ByteArray(200) { (it % 256).toByte() }
    println(digestContractHexSha256(MessageDigest.getInstance("SHA-256").digest(multiBlock)))

    val output = ByteArray(40)
    val written = MessageDigest.getInstance("SHA-256").digest(output, 4, 32)
    println(written)
    println(digestContractHexSha256(output))

    println(MessageDigest.getInstance("sha-256").digestLength)
    println(digestContractHexSha256(MessageDigest.getInstance("SHA256").digest("abc".encodeToByteArray())))

    println(digestContractHexSha256(MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())))
    println(MessageDigest.getInstance("MD5").digestLength)

    try {
        MessageDigest.getInstance("FOO")
    } catch (e: NoSuchAlgorithmException) {
        println(e.message)
    }
}

private fun digestContractHexMessageDigestSha2(bytes: ByteArray): String = bytes.joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

private fun caseDigestMessageDigestSha2() {
    // JDK canonical vectors for "abc" and the empty message across
    // the SHA-2 family, MD2, and the SHA-3 family.
    val algorithms = listOf(
        "SHA-224", "SHA-384", "SHA-512", "SHA-512/224", "SHA-512/256",
        "MD2", "SHA3-224", "SHA3-256", "SHA3-384", "SHA3-512"
    )
    for (name in algorithms) {
        val md = MessageDigest.getInstance(name)
        println(name + "|" + md.digestLength + "|" + digestContractHexMessageDigestSha2(md.digest("abc".encodeToByteArray())) + "|" + digestContractHexMessageDigestSha2(md.digest()))
    }

    // Incremental update and the JDK digest(data) append contract.
    val incremental = MessageDigest.getInstance("SHA-512")
    incremental.update("ab".encodeToByteArray())
    incremental.update(byteArrayOf('c'.code.toByte()))
    incremental.update("d".encodeToByteArray())
    println(digestContractHexMessageDigestSha2(incremental.digest()))

    val appended = MessageDigest.getInstance("SHA3-256")
    appended.update("zzz".encodeToByteArray())
    println(digestContractHexMessageDigestSha2(appended.digest("abc".encodeToByteArray())))

    // JDK-accepted alias spellings.
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA512").digest("abc".encodeToByteArray())))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA512/224").digest("abc".encodeToByteArray())))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA512/256").digest("abc".encodeToByteArray())))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("sha3-256").digest("abc".encodeToByteArray())))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("md2").digest("abc".encodeToByteArray())))

    // Inputs straddling the SHA-512 128-byte block edge and the
    // SHA-3 rate boundaries.
    for (size in listOf(111, 112, 113, 127, 128, 129)) {
        val boundary = ByteArray(size) { (it * 7 + 3).toByte() }
        println("SHA-512|" + size + "|" + digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA-512").digest(boundary)))
        println("SHA3-256|" + size + "|" + digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA3-256").digest(boundary)))
    }

    // Multi-block input.
    val multiBlock = ByteArray(200) { (it % 256).toByte() }
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("MD2").digest(multiBlock)))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA-384").digest(multiBlock)))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA3-512").digest(multiBlock)))

    // digest(output, offset, length) writes digestLength bytes.
    val output = ByteArray(80)
    val written = MessageDigest.getInstance("SHA-512").digest(output, 8, 64)
    println(written)
    println(digestContractHexMessageDigestSha2(output))

    // Existing algorithms keep working.
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())))
    println(MessageDigest.getInstance("MD5").digestLength)
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA-1").digest("abc".encodeToByteArray())))
    println(digestContractHexMessageDigestSha2(MessageDigest.getInstance("SHA-256").digest("abc".encodeToByteArray())))

    for (name in listOf("SHA3", "FOO", "SHA_512", "SHA-512-256", "SHA512256", "SHAKE-128", "SHAKE128256")) {
        try {
            MessageDigest.getInstance(name)
            println(name + "|NO-THROW")
        } catch (e: NoSuchAlgorithmException) {
            println(name + "|" + e.message)
        }
    }
}

private fun caseMessageDigestIsEqualComparisonContract() {
    val digest = java.security.MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())
    val copy = digest.copyOf()
    val differentFirst = digest.copyOf()
    differentFirst[0] = (differentFirst[0] + 1).toByte()
    val differentLast = digest.copyOf()
    differentLast[15] = (differentLast[15] + 1).toByte()
    val shorter = digest.copyOfRange(0, 15)
    val longer = digest + byteArrayOf(0)

    println(java.security.MessageDigest.isEqual(digest, copy))
    println(java.security.MessageDigest.isEqual(digest, digest))
    println(java.security.MessageDigest.isEqual(digest, differentFirst))
    println(java.security.MessageDigest.isEqual(digest, differentLast))
    println(java.security.MessageDigest.isEqual(digest, shorter))
    println(java.security.MessageDigest.isEqual(digest, longer))
    println(java.security.MessageDigest.isEqual(null, null))
    println(java.security.MessageDigest.isEqual(digest, null))
    println(java.security.MessageDigest.isEqual(null, digest))
    println(java.security.MessageDigest.isEqual(ByteArray(0), ByteArray(0)))
}

fun main() {
    println("[jvm_class_mapping]")
    caseJvmClassMappingIssue2062()
    println("[java_class_identity]")
    caseJavaClassHandlesAreInternedForSameRuntimeType()
    println("[java_void_primitive_type]")
    caseJvmClassMappingIssue2391()
    println("[sha1_message_digest_contract]")
    caseDigestSha1()
    println("[sha256_message_digest_contract]")
    caseDigestSha256()
    println("[sha2_family_message_digest_contract]")
    caseDigestMessageDigestSha2()

    println("[kuu_2296_java_no_such_element_exception]")
    caseKUU2296JavaNoSuchElementException()
    println("[migrated_java_uuid_to_kotlin_uuid_preserves_both_halves_and_nil]")
    caseMigratedJavaUuidToKotlinUuidPreservesBothHalvesAndNil()
    println("[migrated_uuid_at_reads_nil_uuid_from_byte_buffer]")
    caseMigratedUuidAtReadsNilUuidFromByteBuffer()
    println("[migrated_uuid_put_uuid_round_trip_preserves_value]")
    caseMigratedUuidPutUuidRoundTripPreservesValue()
    println("[migrated_uuid_put_uuid_overwrites_buffer]")
    caseMigratedUuidPutUuidOverwritesBuffer()
    caseJavaLangWrapperStaticSurface()
    println("[JavaAtomicIntegerDirectConstruction]")
    caseJavaAtomicIntegerDirectConstruction()
    caseJavaAtomicReferenceArrayCheckedBounds()
    caseJavaAtomicReferenceArrayUpdates()
    println("[java_collection_sort] ${caseJavaCollectionSort()}")
    println("[java_system_output_formatting]")
    caseJavaSystemOutputFormatting()
    println("[int_stream_average_overflow] ${caseIntStreamAverageOverflow()}")
    println("[JavaUtilRandomMembers]")
    caseJavaUtilRandomMembers()
    println("[java_stream_pipeline_single_use] ${caseJavaStreamPipelineSingleUse()}")
    println("[java_stream_optional_bounds]")
    caseJavaStreamOptionalBounds()
    println("[java_generic_stream_array_materialization]")
    caseJavaGenericStreamArrayMaterialization()
    println("[java_class_assignability_and_inherited_methods]")
    caseJavaClassAssignabilityAndInheritedMethods()
    println("[java_class_assignability_boolean_type]")
    caseJavaClassAssignabilityBooleanType()
    println("[collection_copy_constructor_delegation]")
    caseCollectionCopyConstructorDelegation()
    println("[artifact_java_illegal_argument_alias]")
    caseArtifactJavaIllegalArgumentAlias()
    println("[artifact_java_array_deque]")
    caseArtifactJavaArrayDeque()
    println("[message_digest_is_equal]")
    caseMessageDigestIsEqualComparisonContract()
}

private fun caseJavaUtilRandomMembers() {
    println(Random().nextInt(100) in 0..99)
    val r = Random(42)
    println(r.nextInt(100))
    println(r.nextInt(100))
    println(Random(42).nextInt())
    println(Random(42L).nextLong())
    println(Random(42).nextDouble())
    println(Random(42).nextBoolean())
    println(Random(42).nextInt(5, 10))
}


private fun caseArtifactJavaIllegalArgumentAlias() {
    val cause = Throwable("cause")
    val noArgument = IllegalArgumentException()
    check(noArgument.message == null)

    val messageOnly = IllegalArgumentException("message")
    check(messageOnly.message == "message")

    val causeOnly = JavaIllegalArgumentException(cause)
    check(causeOnly.cause === cause)
    check(causeOnly.message == cause.toString())

    val messageAndCause = JavaIllegalArgumentException("message and cause", cause)
    val kotlinType: kotlin.IllegalArgumentException = messageAndCause
    val importedType: IllegalArgumentException = kotlinType
    val aliasedType: JavaIllegalArgumentException = importedType
    check(aliasedType.message == "message and cause")
    check(aliasedType.cause === cause)
    check(aliasedType is kotlin.IllegalArgumentException)
    check(aliasedType.toString() == "java.lang.IllegalArgumentException: message and cause")

    try { require(false) { "bad argument" } }
    catch (e: IllegalArgumentException) { println(e.message) }
}

fun llvmArtifactHailstone(n: Int): ArrayDeque<Int> {
    val hails = ArrayDeque<Int>()
    hails.addFirst(n)
    return hails
}

private fun caseArtifactJavaArrayDeque() {
    val deque = ArrayDeque<Int>()
    deque.addFirst(2)
    deque.addLast(3)
    println(deque.first)
    println(deque.last)
    println(deque.peekFirst())
    println(deque.peekLast())
    println(deque.offerFirst(1))
    println(deque.offerLast(4))
    println(deque)
    println(deque.pollFirst())
    println(deque.pollLast())
    println(deque)
    println(deque.removeFirstOccurrence(3))
    println(deque.first)
    println(deque.removeLastOccurrence(2))
    println(deque.isEmpty())

    val copied = ArrayDeque<Int>(listOf(5, 6))
    println("${copied.remove()} ${copied.element()} ${copied.peek()}")
    copied.push(4)
    println("${copied.pop()} ${copied.poll()}")
    println(llvmArtifactHailstone(7).first)
}
