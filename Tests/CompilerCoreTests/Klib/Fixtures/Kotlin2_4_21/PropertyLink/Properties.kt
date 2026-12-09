package klibpropertylink

var topLevel: Int = 10
    get() = field + 1
    set(value) { field = value * 2 }

class Counter {
    var member: Int = 20
        get() = field + 2
        set(value) { field = value * 3 }
}
