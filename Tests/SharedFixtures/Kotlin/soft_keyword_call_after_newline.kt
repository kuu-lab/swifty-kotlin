fun catch(x: Int) = println("catch fn $x")
fun finally(x: Int) = println("finally fn $x")
fun get(x: Int = 0) = println("get fn $x")
fun set(x: Int) = println("set fn $x")
fun by(x: Int) = println("by fn $x")
fun where(x: Int) = println("where fn $x")
class Box { val v: Int = 1 }
val top = 10

fun afterLocal() {
    val a = 1
    get(a)
    set(2)
    by(3)
    where(4)
    catch(5)
    finally(6)
}
fun afterIf(c: Boolean) {
    if (c) println("then")
    catch(7)
    if (c) println("then2")
    finally(8)
}
fun afterClosedTry() {
    val r = try { 1 } finally { println("real finally") }
    finally(9)
    catch(10)
    println(r)
}
fun afterTryCatch() {
    try { println("body") } catch (e: Exception) { println("h") }
    println(11)
    println("after")
}
fun realTry() {
    try {
        throw IllegalStateException("boom")
    }
    catch (e: IllegalArgumentException) { println("wrong") }
    catch (e: IllegalStateException) { println("caught") }
    finally { println("done") }
    val x = try { 2 }
    catch (e: Exception) { 3 }
    println(x)
    run {
        catch(12)
        finally(13)
    }
}
fun nestedInLambda() {
    val g = {
        try { println("inner") } finally { println("inner finally") }
        finally(18)
    }
    try { g() }

    // handler after a blank line and a comment
    catch (e: Exception) { println("unused") }
    finally { println("outer finally") }
}
fun assigned() {
    var z = 0
    z = try { 4 }
    // comment before catch
    catch (e: Exception) { 5 }
    val y = try { 6 } catch (e: Exception) { 7 }
    println(z + y)
    val w = try { throw IllegalStateException("x") }

    catch (e: Exception) { 8 }
    set(w)
}
class Holder {
    val p: Int = 1
    fun use() {
        get(14)
        set(15)
    }
}
fun main() {
    afterLocal()
    afterIf(true)
    afterClosedTry()
    afterTryCatch()
    realTry()
    Holder().use()
    nestedInLambda()
    assigned()
    val f = { x: Int ->
        println(x)
        catch(16)
        finally(17)
    }
    f(0)
}
