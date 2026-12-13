package klibpropertylink

var Int.offset: Int
    get() = topLevel + this
    set(value) { topLevel = value - this }

val Int.preview: Int
    get() = topLevel - this
