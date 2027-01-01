#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func callableModifiersDistinguishMetadataAndJavaDeclarations() throws {
        try withWorkspace { root in
            let consumer = """
            package flagsprobe

            import kotlin.reflect.KCallable
            import kotlin.reflect.KVisibility

            fun visibilityOf(c: KCallable<*>): KVisibility? = c.visibility
            fun finalOf(c: KCallable<*>): Boolean = c.isFinal
            fun openOf(c: KCallable<*>): Boolean = c.isOpen
            fun abstractOf(c: KCallable<*>): Boolean = c.isAbstract
            fun nameOf(c: KCallable<*>): String = c.name
            fun suspended(c: KCallable<*>): Boolean = c.isSuspend
            """
            let javaHost = """
            public abstract class JavaHost {
                JavaHost() {}
                public JavaHost(int value) {}
                public abstract void abstractMember();
                public final void finalMember() {}
                public void openMember() {}
                void packageMember() {}
                protected void protectedMember() {}
                private void privateMember() {}
                public static void staticMember() {}
            }
            """
            let driver = """
            import flagsprobe.*
            import kotlin.reflect.KCallable
            import kotlin.jvm.internal.FunctionReferenceImpl

            abstract class Host internal constructor() {
                fun finalCall() = 9
                protected open fun protectedCall() = 1
                private fun privateCall() = 2
                internal fun internalCall() = 3
                abstract fun abstractCall(): Int
                open fun openCall() = 4
                open var openValue = 1
                var restricted = 5
                    private set
                open var custom = 2
                    get() = field + 1
                    protected set(value) { field = value }
                internal var internalValue = 3
                abstract var pending: Int
                fun <T> echo(arg: T) = arg
            }
            class Child : Host() {
                override fun abstractCall() = 0
                override var pending = 7
            }
            private fun topCall() = 99
            var topValue = 1
                private set

            fun show(c: KCallable<*>) {
                println(nameOf(c) + ":" + visibilityOf(c) + ":" + finalOf(c) + ":" + openOf(c) + ":" + abstractOf(c))
            }
            fun main() {
                val host = Child()
                show(Host::finalCall)
                show(Host::class.members.single { it.name == "protectedCall" })
                show(Host::class.members.single { it.name == "privateCall" })
                show(Host::internalCall)
                show(Host::abstractCall)
                show(Host::openCall)
                show(Host::openValue)
                show(Host::openValue.getter)
                show(Host::openValue.setter)
                show(::topCall)
                show(Host::class.constructors.single())
                show(host::finalCall)
                show(Host::restricted.getter)
                show((Host::class.members.single { it.name == "restricted" } as kotlin.reflect.KMutableProperty<*>).setter)
                show(Host::custom.getter)
                show((Host::class.members.single { it.name == "custom" } as kotlin.reflect.KMutableProperty<*>).setter)
                show(Host::internalValue)
                show(Host::internalValue.setter)
                show(Host::pending)
                show(Host::pending.getter)
                show(Host::pending.setter)
                show(::topValue.getter)
                show(::topValue.setter)
                show(host::openValue.setter)
                class Local { fun localMember() = 1 }
                show(Local::localMember)
                val generic = Host::class.members.single { it.name == "echo" }
                val token = Any()
                println(nameOf(generic) + ":" + suspended(generic) + ":" + generic.typeParameters.size + ":" + (generic.call(host, token) === token))
                for (name in listOf("abstractMember", "finalMember", "openMember", "packageMember", "protectedMember", "privateMember", "staticMember")) {
                    show(FunctionReferenceImpl(if (name == "staticMember") 0 else 1, JavaHost::class.java, name, name + "()V", 0))
                }
                show(FunctionReferenceImpl(0, JavaHost::class.java, "<init>", "<init>()V", 0))
                show(FunctionReferenceImpl(1, JavaHost::class.java, "<init>", "<init>(I)V", 0))
            }
            """
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try javaHost.write(to: root.appendingPathComponent("JavaHost.java"), atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("wrapper.jar")
            let oracle = root.appendingPathComponent("oracle")
            let host = try jvmTool("javac", ["-d", oracle.path, "JavaHost.java"], root: root)
            try #require(host.exitCode == 0, "\(host.stderr)")
            let wrapper = try jvmTool("kotlinc", ["Consumer.kt", "-d", reference.path], root: root)
            try #require(wrapper.exitCode == 0, "\(wrapper.stderr)")
            let fixture = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path + ":" + oracle.path, "-d", oracle.path], root: root)
            try #require(fixture.exitCode == 0, "\(fixture.stderr)")

            let physical = try jvmTool("javap", ["-classpath", oracle.path, "-p", "Host"], root: root)
            try #require(physical.exitCode == 0, "\(physical.stderr)")
            #expect(physical.stdout.contains("public final int internalCall$main()"))

            func run(_ app: URL, _ runtime: String) throws -> String {
                let cp = [app.path, oracle.path, runtime].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                try #require(result.exitCode == 0, "\(result.stderr)")
                return result.stdout
            }
            let expected = try run(reference, m11Runtime())
            #expect(expected == """
            finalCall:PUBLIC:true:false:false
            protectedCall:PROTECTED:false:true:false
            privateCall:PRIVATE:true:false:false
            internalCall:INTERNAL:true:false:false
            abstractCall:PUBLIC:false:false:true
            openCall:PUBLIC:false:true:false
            openValue:PUBLIC:false:true:false
            <get-openValue>:PUBLIC:false:true:false
            <set-openValue>:PUBLIC:false:true:false
            topCall:PRIVATE:true:false:false
            <init>:INTERNAL:true:false:false
            finalCall:PUBLIC:true:false:false
            <get-restricted>:PUBLIC:true:false:false
            <set-restricted>:PRIVATE:true:false:false
            <get-custom>:PUBLIC:false:true:false
            <set-custom>:PROTECTED:false:true:false
            internalValue:INTERNAL:true:false:false
            <set-internalValue>:INTERNAL:true:false:false
            pending:PUBLIC:false:false:true
            <get-pending>:PUBLIC:false:false:true
            <set-pending>:PUBLIC:false:false:true
            <get-topValue>:PUBLIC:true:false:false
            <set-topValue>:PRIVATE:true:false:false
            <set-openValue>:PUBLIC:false:true:false
            localMember:PUBLIC:true:false:false
            echo:false:1:true
            abstractMember:PUBLIC:false:false:true
            finalMember:PUBLIC:true:false:false
            openMember:PUBLIC:false:true:false
            packageMember:null:false:true:false
            protectedMember:null:false:true:false
            privateMember:PRIVATE:false:true:false
            staticMember:PUBLIC:false:true:false
            <init>:null:true:false:false
            <init>:PUBLIC:true:false:false
            """ + "\n")
            let own = try ownStdlibLibrary()
            #expect(try run(reference, own.path) == expected)
            for type in [
                "kotlin.reflect.KCallable", "kotlin.reflect.jvm.internal.RuntimeCallable",
                "kotlin.reflect.jvm.internal.RuntimePropertyAccessor",
            ] {
                let listing = try jvmTool("javap", ["-classpath", own.path, "-p", "-s", type], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                for name in ["getVisibility", "isFinal", "isOpen", "isAbstract"] {
                    let method = try #require(listing.stdout.components(separatedBy: " " + name + "();").dropFirst().first)
                    let descriptor = name == "getVisibility" ? "()Lkotlin/reflect/KVisibility;" : "()Z"
                    #expect(method.components(separatedBy: "\n\n").first?.contains("descriptor: " + descriptor) == true)
                }
            }
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let (app, status, diagnostics) = try m22Build(
                    root: root, sources: [("Consumer.kt", consumer)],
                    name: mode == .jvmClass ? "classes" : "consumer.jar", mode: mode,
                    classpath: mode == .jvmClass ? [] : [own.path]
                )
                try #require(status == 0, "\(diagnostics.map(\.message))")
                #expect(try run(app, own.path) == expected)
                let calls = try jvmTool("javap", ["-classpath", app.path, "-p", "-c", "flagsprobe.ConsumerKt"], root: root)
                try #require(calls.exitCode == 0, "\(calls.stderr)")
                #expect(calls.stdout.contains("KCallable.getVisibility:()Lkotlin/reflect/KVisibility;"))
                for name in ["isFinal", "isOpen", "isAbstract"] {
                    #expect(calls.stdout.contains("KCallable." + name + ":()Z"))
                }
            }
        }
    }
}
#endif
