const val CONST_CODE = 'A'.code
annotation class Code(val value: Int)
@Code('\uffff'.code) class C
fun main(){
    println(CONST_CODE)
    val chars = charArrayOf('\u0000', 'A', '\ud800', '\udfff', '\uffff')
    println(chars.map { it.code }.joinToString())
    val ref: (Char) -> Int = Char::code
    println(ref('\uffff'))
    println((null as Char?)?.code)
}
