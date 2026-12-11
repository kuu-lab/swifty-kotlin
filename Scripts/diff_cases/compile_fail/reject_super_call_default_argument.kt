open class Parent { open fun value(input: Int = 1) = input }
class Child : Parent() { override fun value(input: Int) = input; fun call() = super.value() }
