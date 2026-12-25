fun main() {
    val wrapped = java.io.ByteArrayOutputStream()
    val stream = java.io.PrintStream(wrapped)
    stream.print("a")
    stream.close()
    stream.print("dropped")
    System.out.println(wrapped.toString())
    System.out.close()
    System.out.println("dropped-too")
}
