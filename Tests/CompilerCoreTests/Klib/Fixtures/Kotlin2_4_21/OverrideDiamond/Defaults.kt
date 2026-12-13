package klibdiamond

interface Root {
    fun score(value: Int = 7, scale: Int = 3): Int
}

interface Left : Root {
    override fun score(value: Int, scale: Int): Int
}

interface Right : Root {
    override fun score(value: Int, scale: Int): Int
}
