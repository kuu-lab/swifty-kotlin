@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [false, true], [nil, false, true] as [Bool?])
    func valueCoroutineReturnPlan(isAbstract: Bool, initialBoxNullable: Bool?) {
        let expected: JVMValueCoroutineReturnPlan = if isAbstract {
            .preserve
        } else {
            switch initialBoxNullable {
            case .some(false): .markerThenUnbox
            case .some(true): .markerThenNullThenUnbox
            case nil: .preserve
            }
        }
        #expect(JVMValueCoroutineReturnPlan.authoritative(
            isAbstract: isAbstract, initialBoxNullable: initialBoxNullable
        ) == expected)
    }

    @Test
    func nullableValueCoroutineInitialReturnAndResumeABI() throws {
        try withWorkspace { root in
            let result = try compile("""
            import kotlin.coroutines.*

            @JvmInline value class Text(val value: String)

            class Gate {
                var pending: Continuation<Text?>? = null
                suspend fun await(): Text? = suspendCoroutine { pending = it }
                fun release(value: String?) {
                    pending!!.resume(if (value == null) null else Text(value))
                }
            }

            @JvmName("initialText")
            suspend fun text(gate: Gate?, absent: Boolean): Text? {
                if (gate != null) return gate.await()
                return if (absent) null else Text("initial")
            }
            """, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let classpath = root.appendingPathComponent("hello.jar").path + ":" + (try m11Runtime())
            try """
            import kotlin.coroutines.*;
            import kotlin.coroutines.intrinsics.IntrinsicsKt;

            public class Caller {
                public static void main(String[] args) {
                    Continuation<Object> completion = new Continuation<Object>() {
                        public CoroutineContext getContext() { return EmptyCoroutineContext.INSTANCE; }
                        public void resumeWith(Object result) {
                            kotlin.ResultKt.throwOnFailure(result);
                            System.out.println(result == null ? "resumed null" : result.getClass().getName() + " " + result);
                        }
                    };
                    Object initial = HelloKt.initialText(null, false, completion);
                    System.out.println(initial.getClass().getName() + " " + initial);
                    System.out.println(HelloKt.initialText(null, true, completion) == null);
                    Gate gate = new Gate();
                    System.out.println(HelloKt.initialText(gate, false, completion) == IntrinsicsKt.getCOROUTINE_SUSPENDED());
                    gate.release("later");
                    System.out.println(HelloKt.initialText(gate, false, completion) == IntrinsicsKt.getCOROUTINE_SUSPENDED());
                    gate.release(null);
                }
            }
            """.write(to: root.appendingPathComponent("Caller.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", classpath, "Caller.java"], root: root)
            let run = try java(["-cp", root.path + ":" + classpath, "Caller"])
            #expect(run.stdout == "java.lang.String initial\ntrue\ntrue\nText Text(value=later)\ntrue\nresumed null\n")
            #expect(run.stderr.isEmpty)
        }
    }
}
