class Owner { var value: String? = "x"; fun read(): String { if (value != null) { val nested = object { fun get() = value }; return nested.get() }; return "" } }
