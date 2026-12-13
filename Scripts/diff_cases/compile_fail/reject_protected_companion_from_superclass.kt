open class Parent { companion object { protected fun value() = 1 } }
class Child : Parent() { fun read() = value() }
