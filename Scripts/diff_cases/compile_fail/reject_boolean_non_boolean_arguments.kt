fun wrongExplicit(flag: Boolean): Boolean = flag.and(other = "wrong")
fun wrongSafe(flag: Boolean?, value: Boolean?): Boolean? = flag?.or(value)
