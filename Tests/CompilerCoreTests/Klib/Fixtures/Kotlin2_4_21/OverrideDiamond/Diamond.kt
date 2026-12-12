package klibdiamond

class Diamond : Left, Right {
    override fun score(value: Int, scale: Int): Int = value * 10 + scale
}
