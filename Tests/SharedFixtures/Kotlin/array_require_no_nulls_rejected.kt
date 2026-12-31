fun wrong(values: Array<String?>): Array<Int> = values.requireNoNulls<Int>()
fun projected(values: Array<out String?>): Array<String> = values.requireNoNulls()
fun widened(values: Array<String?>): Array<Any> = values.requireNoNulls<Any>()
