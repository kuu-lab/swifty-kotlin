#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {


    @Test
    func rejectsOverridableTailrecMembers() throws {
        for source in [
            "open class A { open tailrec fun f(n:Int):Int = if(n==0) 0 else f(n-1) }; fun main() {}",
            "interface I { tailrec fun f(n:Int):Int = if(n==0) 0 else f(n-1) }; class C:I; fun main() {}",
            "open class A { open fun f(n:Int):Int=0 }; open class B:A(){ tailrec override fun f(n:Int):Int = if(n==0) 0 else f(n-1) }; fun main() {}",
        ] {
            try assertJVMDiagnostics(source, messageContains: "tailrec", severity: .error, mode: .jvmClass)
        }
    }



    @Test
    func tailrecKeepsLambdaFinallyAndNonTailCallsOrdinary() throws {
        try assertJVM("""
        var finalizers = 0
        tailrec fun inFinally(n:Int):Int {
            if(n==0) return 0
            try { return inFinally(n-1) } finally { finalizers++ }
        }
        tailrec fun inLambda(n:Int):Int {
            val call:()->Int = { if(n==0) 0 else inLambda(n-1) }
            return call()+1
        }
        tailrec fun nonTail(n:Int):Int = if(n==0) 0 else nonTail(n-1)+1
        fun main(){println(inFinally(3));println(finalizers);println(inLambda(3));println(nonTail(3))}
        """, "0\n3\n4\n3\n", mode: .jvmClass)
    }

    @Test
    func tailrecMemberLoopsRequireAnEligibleReceiver() throws {
        try withWorkspace { root in
            let result = try compile("""
            class Counter(val value: Int) {
                tailrec fun count(n: Int): Int = if (n == 0) value else this.count(n - 1)
                tailrec fun through(other: Counter?, n: Int): Int? =
                    if (n == 0) value else other?.through(null, n - 1)
            }

            fun main() {
                println(Counter(7).count(100000))
                println(Counter(1).through(Counter(42), 1))
                println(Counter(1).through(null, 1))
            }
            """, root: root, mode: .jvmClass)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let classpath = root.appendingPathComponent("classes").path
            let execution = try java(["-cp", classpath, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "7\n42\nnull\n")
            let disassembly = try javap(["-c", "-classpath", classpath, "Counter"])
            #expect(disassembly.exitCode == 0)
            #expect(disassembly.stdout.contains("Method through:(LCounter;I)Ljava/lang/Integer;"))
        }
    }

}
#endif
