@testable import CompilerCore
import Testing

@Suite
struct SuperArgumentReceiverExecutionTests {
    @Test
    func headerAndSecondarySuperArguments() throws {
        try assertKotlinOutput(
            """
            open class S(val s: String)
            fun <T> T.me(): T = this
            fun <T> T.kind(): String = "" + this
            class O {
                val ok = "OK"
                fun twice() = ok + ok
                override fun toString() = "O"
                inner class Header : S(kind()) { override fun toString() = "I" }
                inner class Member : S(me().ok)
                inner class Secondary : S {
                    constructor() : super(kind() + run { me().ok })
                    override fun toString() = "I"
                }
                inner class Param(p: String) : S(p + run { p + kind() })
                inner class Sibling : S(Member().s)
            }

            fun main() {
                val o = O()
                println(o.Header().s)
                println(o.Member().s)
                println(o.Secondary().s)
                println(o.Param("p").s)
                println(o.Sibling().s)
            }
            """,
            moduleName: "SuperArgumentReceiver",
            expected: """
            O
            OK
            OOK
            ppO
            OK\n
            """
        )
    }

    @Test
    func thisDelegationArguments() throws {
        try assertKotlinOutput(
            """
            open class S(val s: String)
            fun <T> T.me(): T = this
            fun <T> T.kind(): String = "" + this
            class O {
                val ok = "OK"
                fun twice() = ok + ok
                override fun toString() = "O"
                inner class Delegating(val d: String) {
                    constructor() : this(kind() + run { me().ok })
                    override fun toString() = "I"
                }
            }

            fun main() {
                println(O().Delegating().d)
            }
            """,
            moduleName: "SuperArgumentReceiver",
            expected: """
            OOK\n
            """
        )
    }

    @Test
    func nestedScopesInsideArguments() throws {
        try assertKotlinOutput(
            """
            open class S(val s: String)
            fun <T> T.me(): T = this
            fun <T> T.kind(): String = "" + this
            class O {
                val ok = "OK"
                fun twice() = ok + ok
                override fun toString() = "O"
                inner class Lambdas : S(run { run { me().ok + kind() } })
                inner class Local : S(run {
                    fun f(): String { return kind() + ok }
                    f()
                })
                inner class Anon : S(object {
                    override fun toString() = "anon"
                    fun f() = kind() + ok
                }.f())
            }

            fun main() {
                val o = O()
                println(o.Lambdas().s)
                println(o.Local().s)
                println(o.Anon().s)
            }
            """,
            moduleName: "SuperArgumentReceiver",
            expected: """
            OKO
            OOK
            anonOK\n
            """
        )
    }

    @Test
    func nearestOuterOfNestedInnerClasses() throws {
        try assertKotlinOutput(
            """
            open class S(val s: String)
            fun <T> T.me(): T = this
            fun <T> T.kind(): String = "" + this
            class O {
                val ok = "OK"
                fun twice() = ok + ok
                override fun toString() = "O"
                inner class Middle {
                    val mid = "M"
                    override fun toString() = "Middle"
                    inner class Deep : S(kind() + run { mid + ok + me().mid }) { override fun toString() = "Deep" }
                }
            }

            fun main() {
                println(O().Middle().Deep().s)
            }
            """,
            moduleName: "SuperArgumentReceiver",
            expected: """
            MiddleMOKM\n
            """
        )
    }

    @Test
    func genericOuterClass() throws {
        try assertKotlinOutput(
            """
            open class S(val s: String)
            fun <T> Box<T>.ext(): String = "ext" + v
            class Box<E>(val v: E) {
                inner class I : S(run { v.toString() })
                inner class J : S(ext())
            }

            fun main() {
                println(Box("g").I().s)
                println(Box("h").J().s)
            }
            """,
            moduleName: "SuperArgumentReceiver",
            expected: """
            g
            exth\n
            """
        )
    }

    @Test
    func localClassesKeepTheirEnclosingReceivers() throws {
        try assertKotlinOutput(
            """
            open class S(val s: String)
            fun <T> T.me(): T = this
            fun <T> T.kind(): String = "" + this
            class O {
                val ok = "OK"
                fun twice() = ok + ok
                override fun toString() = "O"
                fun member(): String {
                    class L : S(kind() + ok)
                    val o = object : S(run { kind() + ok }) {}
                    return L().s + o.s
                }
            }
            fun O.extension(): String {
                class L : S(kind() + ok)
                val o = object : S(run { kind() + ok }) {}
                return L().s + o.s
            }
            class Plain(val n: String) : S(n + n.me())

            fun main() {
                val o = O()
                println(o.member())
                println(o.extension())
                println(Plain("x").s)
            }
            """,
            moduleName: "SuperArgumentReceiver",
            expected: """
            OOKOOK
            OOKOOK
            xx\n
            """
        )
    }

    @Test
    func initializersAfterDelegationSeeTheInstance() throws {
        try assertKotlinOutput(
            """
            open class S(val s: String)
            fun <T> T.me(): T = this
            fun <T> T.kind(): String = "" + this
            class O {
                val ok = "OK"
                fun twice() = ok + ok
                override fun toString() = "O"
                inner class Prop(val p: String) : S(p + twice()) {
                    val t = kind()
                    var u = ""
                    init { u = kind() + me().t }
                    override fun toString() = "P"
                }
            }

            fun main() {
                val prop = O().Prop("q")
                println(prop.s + "," + prop.t + "," + prop.u)
            }
            """,
            moduleName: "SuperArgumentReceiver",
            expected: """
            qOKOK,P,PP\n
            """
        )
    }
}
