package klibexternal.declarations

class Unique {
    constructor(value: Int)
    constructor(value: String)
    constructor(value: String, extra: Int)
}

class Ambiguous {
    constructor(value: Int)
    constructor(value: Any?)
    constructor(value: String?)
}
