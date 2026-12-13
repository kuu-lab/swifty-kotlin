import klibdiamond.*

fun main() {
    val diamond = Diamond()
    val left: Left = diamond
    val right: Right = diamond
    println(diamond.score())
    println(left.score(scale = 5))
    println(right.score(2))
    println(diamond.score(4, 6))
}
