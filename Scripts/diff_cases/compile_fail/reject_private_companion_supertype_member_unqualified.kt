open class Parent { private fun hidden() = 1 }
class Child { companion object : Parent(); fun read() = hidden() }
