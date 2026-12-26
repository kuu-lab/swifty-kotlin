package java.lang

typealias IllegalArgumentException = kotlin.IllegalArgumentException
open class IllegalAccessException: kotlin.Exception { constructor(): super() }

// The JVM stdlib producer has no JDK classpath. Its JVM declaration catalog
// still models the real Class.forName failure type for a typed catch.
open class ReflectiveOperationException: kotlin.Exception { constructor(): super() }
open class ClassNotFoundException: ReflectiveOperationException { constructor(): super() }

open class StringIndexOutOfBoundsException: kotlin.IndexOutOfBoundsException { constructor(): super(); constructor(message: kotlin.String?): super(message); constructor(index: Int): super("String index out of range") }

interface Appendable {
    fun append(value: Char): Appendable
    fun append(value: CharSequence?): Appendable
    fun append(value: CharSequence?, startIndex: Int, endIndex: Int): Appendable
}
