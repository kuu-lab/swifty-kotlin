public func runtimeJVMExceptionFQName(from kotlinFQName: String) -> String {
    switch kotlinFQName {
    case "kotlin.Exception":
        return "java.lang.Exception"
    case "kotlin.RuntimeException":
        return "java.lang.RuntimeException"
    case "kotlin.IllegalArgumentException":
        return "java.lang.IllegalArgumentException"
    case "kotlin.IllegalStateException":
        return "java.lang.IllegalStateException"
    case "kotlin.ArithmeticException":
        return "java.lang.ArithmeticException"
    case "kotlin.AssertionError":
        return "java.lang.AssertionError"
    case "kotlin.ClassCastException":
        return "java.lang.ClassCastException"
    case "kotlin.IndexOutOfBoundsException":
        return "java.lang.IndexOutOfBoundsException"
    case "kotlin.ArrayIndexOutOfBoundsException":
        return "java.lang.ArrayIndexOutOfBoundsException"
    case "kotlin.StringIndexOutOfBoundsException":
        return "java.lang.StringIndexOutOfBoundsException"
    case "kotlin.NegativeArraySizeException":
        return "java.lang.NegativeArraySizeException"
    case "kotlin.NullPointerException":
        return "java.lang.NullPointerException"
    case "kotlin.NumberFormatException":
        return "java.lang.NumberFormatException"
    case "kotlin.UnsupportedOperationException":
        return "java.lang.UnsupportedOperationException"
    case "kotlin.Error":
        return "java.lang.Error"
    case "kotlin.OutOfMemoryError":
        return "java.lang.OutOfMemoryError"
    case "kotlin.StackOverflowError":
        return "java.lang.StackOverflowError"
    case "kotlin.ConcurrentModificationException":
        return "java.util.ConcurrentModificationException"
    case "kotlin.NoSuchElementException":
        return "java.util.NoSuchElementException"
    case "kotlin.io.IOException":
        return "java.io.IOException"
    case "kotlin.Throwable":
        return "java.lang.Throwable"
    default:
        return kotlinFQName
    }
}
