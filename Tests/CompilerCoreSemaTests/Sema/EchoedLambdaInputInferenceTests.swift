@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct EchoedLambdaInputInferenceTests {
    @Test(arguments: [
        """
        interface C<in P>
        class Impl<P>(val r: (P) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ x -> })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: (P) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ })
        """,
        """
        interface C<in P>
        class Box<T>
        class Impl<P>(val r: (Box<P>) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ x -> })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: P.() -> Unit) : C<P>
        fun f(): C<Int> = Impl({ })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: context(P) () -> Unit) : C<P>
        fun f(): C<Int> = Impl({ })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: suspend (P) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ x -> })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: (P, Int) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ x, y: Int -> })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: (P, P) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ x: Int, y -> })
        """,
        """
        interface C<in P>
        fun <P> make(r: (P) -> Unit): C<P> = make(r)
        fun f(): C<Int> = make({ x -> })
        """,
        """
        interface C<in P>
        fun <P> make(r: (P) -> Unit): C<P> {
            val c: C<Int> = make({ x -> })
            return make(r)
        }
        """,
        """
        interface C<in P>
        class Impl<P>(val r: (P) -> Unit) : C<P>
        fun f(): C<Int> = Impl(fun(x) {})
        """,
        """
        interface C<in P>
        class Impl<P>(val r: (P) -> P) : C<P>
        fun f(): C<Int> = Impl({ x -> x })
        """,
        """
        interface C<in P>
        class Outer {
            class Impl<P>(val r: (P) -> Unit) : C<P>
        }
        fun f(): C<Int> = Outer.Impl({ x -> })
        """,
        """
        interface Clause<in P, out Q>
        class ClauseImpl<P, Q>(val ready: (Any, P) -> Boolean, val value: (P) -> Q) : Clause<P, Q>
        fun isReady(status: Int): Boolean = status == 0
        class Lock
        val Lock.onLock: Clause<Any?, Lock>
            get() = ClauseImpl({ token, owner -> isReady(token.hashCode() - token.hashCode()) }, { this })
        """,
        """
        class Impl<P>(val r: (P) -> Unit)
        class Owner<P> {
            fun f() { Impl({ x: P -> }) }
        }
        """,
        """
        fun <P> make(r: (P) -> Unit) {
            make({ x: P -> })
        }
        """,
        """
        interface C<in P, out Q>
        class Impl<P, Q>(val r: (Any, P) -> Boolean, val v: (P) -> Q) : C<P, Q>
        class Foo<T>
        val Foo<*>.clause: C<Any?, Foo<*>>
            get() = Impl({ t, x -> t === x }, { this })
        """,
        """
        interface C<in P, out Q>
        class Impl<P, Q>(val r: (Any, P) -> Boolean, val v: (P) -> Q) : C<P, Q>
        class Lock
        val Lock.clause: C<Any?, Lock>
            get() = Impl({ t, x -> t === x }, { this })
        """,
    ])
    func expectedTypeInfersTypeArgumentOfUnannotatedLambda(source: String) throws {
        _ = try semaContext(from: source)
    }

    @Test(arguments: [
        """
        class Impl<P>(val r: (P) -> Unit)
        fun f() { Impl({ x -> }) }
        """,
        """
        fun <P> make(r: (P) -> Unit) {}
        fun f() { make({ x -> }) }
        """,
    ])
    func echoedLambdaInputAloneIsNotInferenceEvidence(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-INFER")])
    }

    @Test(arguments: [
        (
            """
            interface C<in P>
            fun <P> make(r: (P) -> Unit): C<P> {
                val c: C<Int> = make({ x: P -> })
                return make(r)
            }
            """,
            "KSWIFTK-SEMA-0025"
        ),
        (
            """
            interface C<in P>
            fun <P> make(r: (P, P) -> Unit): C<P> {
                val c: C<Int> = make({ x: P, y -> })
                return make(r)
            }
            """,
            "KSWIFTK-SEMA-0025"
        ),
        (
            """
            fun <P> make(r: (P) -> Unit, p: P) {
                make({ x: P -> }, 1)
            }
            """,
            "KSWIFTK-TYPE-0001"
        ),
        (
            """
            fun <P> make(r: (P, P) -> Unit, p: P) {
                make({ x: P, y -> }, 1)
            }
            """,
            "KSWIFTK-TYPE-0001"
        ),
        (
            """
            interface C<in P>
            class Impl<P>(val r: (P) -> Unit) : C<P>
            fun f(): C<Int> = Impl({ x: String -> })
            """,
            "KSWIFTK-SEMA-0469"
        ),
    ])
    func annotatedLambdaInputRemainsInferenceEvidence(source: String, code: String) throws {
        _ = try semaContext(from: source, expecting: [.error(code)])
    }
}
