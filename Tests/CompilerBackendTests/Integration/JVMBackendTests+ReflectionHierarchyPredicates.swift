#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar], [false, true])
    func callableSuspendFlagUsesItsDeclaredJvmOwner(mode: EmitMode, officialClasspath: Bool) throws {
        let source = """
            import kotlin.reflect.KCallable
            import kotlin.reflect.KFunction
            import kotlin.reflect.KProperty0

            fun ordinary(): Int = 1
            suspend fun suspended(): Int = 2
            val property: Int get() = 3

            fun callableFlag(value: KCallable<*>): Boolean = value.isSuspend
            fun functionFlag(value: KFunction<*>): Boolean = value.isSuspend
            fun propertyFlag(value: KProperty0<*>): Boolean = value.isSuspend
            class Local { val isSuspend: Boolean = true }
            fun localFlag(value: Local): Boolean = value.isSuspend

            fun main() {
                println(callableFlag(::ordinary))
                println(callableFlag(::suspended))
                println(callableFlag(::property))
                println(functionFlag(::ordinary))
                println(functionFlag(::suspended))
                println(propertyFlag(::property))
                println(callableFlag((::property).getter))
                println(localFlag(Local()))
            }
            """
        try withWorkspace { root in
            try runM11(source, expected: "false\ntrue\nfalse\nfalse\ntrue\nfalse\nfalse\ntrue\n", mode: mode, root: root, useOfficialClasspath: officialClasspath)
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", artifact.path, "HelloKt"], root: root)
            try #require(listing.exitCode == 0)
            for (method, owner) in [("callableFlag", "KCallable"), ("functionFlag", "KFunction"), ("propertyFlag", "KCallable")] {
                let body = try #require(listing.stdout.components(separatedBy: " " + method + "(").dropFirst().first?
                    .components(separatedBy: "  public static ").first)
                #expect(body.contains("InterfaceMethod kotlin/reflect/\(owner).isSuspend:()Z"))
                if owner == "KCallable" {
                    #expect(!body.contains("kotlin/reflect/KFunction"))
                }
            }
        }

        // This receiver spelling enters the broad reflection prefix gate, but
        // the selected authored class/interface property must remain ordinary.
        try withWorkspace { root in
            let lookalike = """
                package kotlin.reflect
                interface KAuthoredFlag { val isSuspend: Boolean }
                class KAuthoredFlagImpl : KAuthoredFlag { override val isSuspend: Boolean = true }
                class KAuthoredClassFlag { val isSuspend: Boolean = false }
                fun readInterface(value: KAuthoredFlag): Boolean = value.isSuspend
                fun readClass(value: KAuthoredClassFlag): Boolean = value.isSuspend
                fun main() {
                    println(readInterface(KAuthoredFlagImpl()))
                    println(readClass(KAuthoredClassFlag()))
                }
                """
            let runtime = try m11Runtime()
            let classpath = officialClasspath ? runtime.components(separatedBy: ":") : []
            let compiled = try compile(lookalike, root: root, mode: mode, classpath: classpath)
            try #require(compiled.0 == 0, "\(compiled.1)")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let listing = try jvmTool("javap", ["-c", "-p", "-classpath", artifact.path, "kotlin.reflect.HelloKt"], root: root)
            try #require(listing.exitCode == 0)
            #expect(!listing.stdout.contains("kotlin/reflect/KCallable.isSuspend"))
            #expect(!listing.stdout.contains("kotlin/reflect/KFunction.isSuspend"))
            let execution = try java(["-cp", artifact.path + ":" + runtime, "kotlin.reflect.HelloKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "true\nfalse\n")
            #expect(execution.stderr.isEmpty)
        }
    }


    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func callableTypeParametersUseDeclaredClassfileGetter(mode: EmitMode) throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let consumer = """
                package probe
                import kotlin.reflect.KCallable
                import kotlin.reflect.KFunction
                import kotlin.reflect.KProperty0
                import kotlin.reflect.KTypeParameter
                fun base(value: KCallable<*>): List<KTypeParameter> = value.typeParameters
                fun function(value: KFunction<*>): List<KTypeParameter> = value.typeParameters
                fun property(value: KProperty0<*>): List<KTypeParameter> = value.typeParameters
                class Local { val typeParameters: Int = 13 }
                fun local(value: Local): Int = value.typeParameters
                """
            let driver = """
                import probe.*
                import kotlin.reflect.KFunction1
                import kotlin.reflect.KFunction2
                import kotlin.reflect.KTypeParameter
                fun ordinary(value: Int): Int = value
                fun <T : CharSequence> generic(value: T): T = value
                fun <A, B : Comparable<B>> two(a: A, b: B): B = b
                val property: Int get() = 3
                fun render(value: List<KTypeParameter>): String = value.joinToString(";") {
                    "${it.name}:${it.variance}:${it.isReified}:${it.upperBounds.joinToString(",")}"
                }
                fun main() {
                    val one: KFunction1<String, String> = ::generic
                    val pair: KFunction2<Int, String, String> = ::two
                    println("ordinary:${render(base(::ordinary))}")
                    println("generic:${render(base(one))}")
                    println("pair:${render(base(pair))}")
                    println("property:${render(base(::property))}")
                    println("getter:${render(base((::property).getter))}")
                    println("count:${function(one).size}:${function(pair).size}:${function(::ordinary).size}")
                    println("propertyCount:${probe.property(::property).size}")
                    println("local:${local(Local())}")
                }
                """
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let oracle = root.appendingPathComponent("oracle.jar")
            let oracleBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", oracle.path], root: root)
            try #require(oracleBuild.exitCode == 0, "\(oracleBuild.stderr)")
            let referenceCP = ([reference.path, oracle.path] + runtime).joined(separator: ":")
            let referenceRun = try java(["-cp", referenceCP, "OracleKt"])
            try #require(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
            #expect(referenceRun.stdout == "ordinary:\ngeneric:T:INVARIANT:false:kotlin.CharSequence\npair:A:INVARIANT:false:kotlin.Any?;B:INVARIANT:false:kotlin.Comparable<B>\nproperty:\ngetter:\ncount:1:2:0\npropertyCount:0\nlocal:13\n")
            let (app, exit, diagnostics) = try m22Build(root: root,
                sources: [("Consumer.kt", consumer)], name: mode == .jvmJar ? "consumer.jar" : "consumer-classes",
                mode: mode, classpath: runtime)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let appCP = ([app.path, oracle.path] + runtime).joined(separator: ":")
            let run = try java(["-cp", appCP, "OracleKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == referenceRun.stdout)
            #expect(run.stderr.isEmpty)
            let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", appCP, "probe.ConsumerKt"], root: root)
            try #require(listing.exitCode == 0, "\(listing.stderr)")
            for method in ["base", "function", "property"] {
                let body = try #require(listing.stdout.components(separatedBy: " " + method + "(").dropFirst().first?
                    .components(separatedBy: "  public static ").first)
                #expect(body.contains("InterfaceMethod kotlin/reflect/KCallable.getTypeParameters:()Ljava/util/List;"))
            }
            let local = try #require(listing.stdout.components(separatedBy: " local(").dropFirst().first)
            #expect(!local.contains("kotlin/reflect/KCallable.getTypeParameters"))
        }
    }

    @Test(arguments: [
        "import kotlin.reflect.full.*",
        "import kotlin.reflect.full.isSubclassOf\nimport kotlin.reflect.full.isSuperclassOf",
        "import kotlin.reflect.full.isSubclassOf as derivesFrom\nimport kotlin.reflect.full.isSuperclassOf as ancestorOf",
    ])
    func kuu4640JVMReflectionHierarchyPredicatesResolveAndRun(imports: String) throws {
        try withWorkspace { root in
            let subclassName = imports.contains(" as derivesFrom") ? "derivesFrom" : "isSubclassOf"
            let superclassName = imports.contains(" as ancestorOf") ? "ancestorOf" : "isSuperclassOf"
            let source = """
            \(imports)
            open class Animal
            class Dog : Animal()

            fun main() {
                println(Dog::class.\(subclassName)(Animal::class))
                println(Animal::class.\(subclassName)(Dog::class))
                println(Animal::class.\(superclassName)(Dog::class))
                println(Int::class.\(subclassName)(Any::class))
                println(Int::class.\(subclassName)(Number::class))
                println(Any::class.\(superclassName)(Int::class))
                println(Number::class.\(superclassName)(Int::class))
                val boxedIntValue: Any = 1
                val boxedInt = boxedIntValue::class
                println(Int::class.\(subclassName)(boxedInt))
                println(boxedInt.\(superclassName)(Int::class))
                val stringArray = arrayOf("dog")::class
                val anyArray = arrayOf<Any>(Any())::class
                println(stringArray.\(subclassName)(anyArray))
                println(anyArray.\(superclassName)(stringArray))
                println(stringArray.\(subclassName)(Any::class))
                println(stringArray.\(subclassName)(stringArray))
            }
            """
            let expected = "true\nfalse\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\nfalse\ntrue\ntrue\n"
            let app = root.appendingPathComponent("hello.jar").path
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmJar, runtimeClasspath: m11Runtime().components(separatedBy: ":"), useJarLauncher: false)

            let ownStdlib = try ownStdlibLibrary()
            let own = try java(["-cp", app + ":" + ownStdlib.path, "HelloKt"])
            #expect(own.exitCode == 0, "\(own.stderr)")
            #expect(own.stdout == expected)
            #expect(own.stderr.isEmpty)
        }
    }

    @Test
    func kuu4640JVMReflectionAliasesAndCallableReferencesResolve() throws {
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.KClass
            import kotlin.reflect.full.isSubclassOf as derivesFrom
            import kotlin.reflect.full.isSuperclassOf as ancestorOf

            open class Animal
            class Dog : Animal()

            fun main() {
                val subclass: (KClass<*>) -> Boolean = Dog::class::derivesFrom
                val superclass: (KClass<*>) -> Boolean = Animal::class::ancestorOf
                println(subclass(Animal::class))
                println(superclass(Dog::class))
            }
            """
            let expected = "true\ntrue\n"
            let app = root.appendingPathComponent("hello.jar").path
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmJar, runtimeClasspath: m11Runtime().components(separatedBy: ":"), useJarLauncher: false)

            let ownStdlib = try ownStdlibLibrary()
            let own = try java(["-cp", app + ":" + ownStdlib.path, "HelloKt"])
            #expect(own.exitCode == 0, "\(own.stderr)")
            #expect(own.stdout == expected)
            #expect(own.stderr.isEmpty)
        }
    }

    @Test
    func kuu4640OfficialKotlinConsumerLinksToBundledHierarchyPredicates() throws {
        let ownStdlib = try ownStdlibLibrary()
        let officialRuntime = try m11Runtime()
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.full.isSubclassOf
            import kotlin.reflect.full.isSuperclassOf

            fun main() {
                println(Int::class.isSubclassOf(Any::class))
                println(Number::class.isSuperclassOf(Int::class))
            }
            """
            try source.write(to: root.appendingPathComponent("OfficialConsumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", [
                "-cp", officialRuntime,
                "OfficialConsumer.kt", "-d", "official.jar",
            ], root: root)
            #expect(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java([
                "-cp", root.appendingPathComponent("official.jar").path + ":" + ownStdlib.path,
                "OfficialConsumerKt",
            ])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "true\ntrue\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func accessorlessJvmFieldsUseDeclaredReflectionFields(mode: EmitMode) throws {
        let source = """
        class Holder {
            @JvmField var actual: Int = 3
            @JvmField val fixed: Int = 4
            var ordinary: Int = 5
            var custom: Int
                get() = ordinary + 1
                set(value) { ordinary = value - 1 }
        }
        object Obj {
            @JvmField var mutable: Int = 7
            @JvmField val value: Int = 42
        }
        class Outer { companion object { @JvmField var exposed: Int = 8 } }
        interface Face { companion object { @JvmField val fixed: Int = 13 } }
        class PrivateControl {
            private var secret: Int = 6
            val publicValue: Int get() = secret
            @JvmField val fixed: Int = 4
            @JvmField var nullable: String? = "before"
        }
        class Collision {
            @JvmField var x: Int = 1
            fun getX(): Int = 42
            fun setX(value: Int) { println(value + 100) }
        }
        """
        let probe = #"""
        import kotlin.jvm.internal.*;
        public class ReflectionProbe {
            public static void main(String[] args) throws Exception {
                Class<?> holderClass = Class.forName("Holder");
                Object holder = holderClass.getDeclaredConstructor().newInstance();
                MutablePropertyReference0Impl bound = new MutablePropertyReference0Impl(holder, holderClass, "actual", "getActual()I", 0);
                MutablePropertyReference1Impl unbound = new MutablePropertyReference1Impl(holderClass, "actual", "getActual()I", 0);
                System.out.println(bound.get());
                bound.set(9);
                System.out.println(unbound.get(holder));
                unbound.set(holder, 10);
                System.out.println(unbound.get(holder));
                System.out.println(unbound.getParameters().size());
                PropertyReference1Impl fixed = new PropertyReference1Impl(holderClass, "fixed", "getFixed()I", 0);
                System.out.println(fixed.get(holder));
                System.out.println(fixed.getParameters().size());
                try {
                    new MutablePropertyReference1Impl(holderClass, "fixed", "getFixed()I", 0).set(holder, 100);
                    throw new AssertionError("final field modified");
                } catch (Exception expected) {
                    System.out.println(fixed.get(holder));
                }
                MutablePropertyReference0Impl custom = new MutablePropertyReference0Impl(holder, holderClass, "custom", "getCustom()I", 0);
                custom.set(20);
                System.out.println(custom.get());
                System.out.println(holderClass.getMethod("getOrdinary").invoke(holder));
                Class<?> objectClass = Class.forName("Obj");
                Object object = objectClass.getField("INSTANCE").get(null);
                MutablePropertyReference0Impl objectRef = new MutablePropertyReference0Impl(object, objectClass, "mutable", "getMutable()I", 0);
                objectRef.set(11);
                System.out.println(objectRef.get());
                Class<?> companionClass = Class.forName("Outer$Companion");
                Object companion = Class.forName("Outer").getField("Companion").get(null);
                MutablePropertyReference0Impl companionRef = new MutablePropertyReference0Impl(companion, companionClass, "exposed", "getExposed()I", 0);
                companionRef.set(12);
                System.out.println(companionRef.get());
                Class<?> faceClass = Class.forName("Face$Companion");
                Object face = Class.forName("Face").getField("Companion").get(null);
                PropertyReference0Impl faceRef = new PropertyReference0Impl(face, faceClass, "fixed", "getFixed()I", 0);
                System.out.println(faceRef.get());
                Class<?> collisionClass = Class.forName("Collision");
                Object c = collisionClass.getDeclaredConstructor().newInstance();
                MutablePropertyReference0Impl collisionRef = new MutablePropertyReference0Impl(c, collisionClass, "x", "getX()I", 0);
                System.out.println(collisionRef.get());
                collisionRef.set(5);
                System.out.println(collisionRef.get());
                System.out.println(collisionClass.getField("x").get(c));
                System.out.println(collisionClass.getMethod("getX").invoke(c));
                Class<?> controlClass = Class.forName("PrivateControl");
                Object control = controlClass.getDeclaredConstructor().newInstance();
                MutablePropertyReference1Impl hidden = new MutablePropertyReference1Impl(controlClass, "secret", "getSecret()I", 0);
                try {
                    hidden.set(control, 99);
                    throw new AssertionError("private field modified");
                } catch (Exception expected) {
                    System.out.println("hidden rejected");
                }
                System.out.println(controlClass.getMethod("getPublicValue").invoke(control));
                MutablePropertyReference1Impl frozen = new MutablePropertyReference1Impl(controlClass, "fixed", "getFixed()I", 0);
                try {
                    frozen.set(control, 100);
                    throw new AssertionError("final field modified");
                } catch (Exception expected) {
                    System.out.println("fixed rejected");
                }
                System.out.println(controlClass.getField("fixed").get(control));
                MutablePropertyReference1Impl nullable = new MutablePropertyReference1Impl(controlClass, "nullable", "getNullable()Ljava/lang/String;", 0);
                nullable.set(control, null);
                System.out.println(nullable.get(control));
                nullable.set(control, "after");
                System.out.println(nullable.get(control));
                try {
                    nullable.get(new Object());
                    throw new AssertionError("unrelated receiver accepted");
                } catch (Exception expected) {
                    System.out.println("receiver rejected");
                }
            }
        }
        """#
        let expected = "3\n9\n10\n1\n4\n1\n4\n20\n19\n11\n12\n13\n1\n5\n5\n42\nhidden rejected\n6\nfixed rejected\n4\nnull\nafter\nreceiver rejected\n"
        let official = try m11Runtime()
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: mode, classpath: official.components(separatedBy: ":"))
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let reference = root.appendingPathComponent(mode == .jvmJar ? "reference.jar" : "reference-classes").path
            _ = try jvmTool("kotlinc", ["-cp", official, "hello.kt", "-d", reference], root: root)
            try checkJvmFieldSignatures(root: root, artifact: artifact, reference: reference, runtime: official)
            try probe.write(to: root.appendingPathComponent("ReflectionProbe.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", official, "ReflectionProbe.java"], root: root)
            for (provider, runtime) in [(reference, official), (reference, own.path), (artifact, official), (artifact, own.path)] {
                let execution = try java(["-cp", [root.path, provider, runtime].joined(separator: ":"), "ReflectionProbe"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == expected)
                #expect(execution.stderr.isEmpty)
            }
        }
    }

    private func checkJvmFieldSignatures(root: URL, artifact: String, reference: String, runtime: String) throws {
        let metadata = try kotlinMetadataJar()
        try #"""
        import kotlin.metadata.*
        import kotlin.metadata.jvm.*

        fun read(owner: Class<*>): KmClass =
            (KotlinClassMetadata.readStrict(owner.getAnnotation(Metadata::class.java)) as KotlinClassMetadata.Class).kmClass

        fun field(owner: Class<*>, name: String, mutable: Boolean) {
            val property = read(owner).properties.single { it.name == name }
            check(property.isVar == mutable && (property.setter != null) == mutable)
            check(property.modality == Modality.FINAL)
            check(property.fieldSignature == JvmFieldSignature(name, "I"))
            check(property.getterSignature == null && property.setterSignature == null)
            val suffix = name.replaceFirstChar { it.uppercase() }
            check(owner.declaredMethods.none { it.name == "get$suffix" || it.name == "set$suffix" })
        }

        fun main() {
            field(Holder::class.java, "actual", true)
            field(Holder::class.java, "fixed", false)
            field(Obj::class.java, "mutable", true)
            field(Obj::class.java, "value", false)
            field(Outer.Companion::class.java, "exposed", true)
            val holder = read(Holder::class.java)
            for (suffix in listOf("Ordinary", "Custom")) {
                val property = holder.properties.single { it.name == suffix.lowercase() }
                check(property.getterSignature == JvmMethodSignature("get$suffix", "()I"))
                check(property.setterSignature == JvmMethodSignature("set$suffix", "(I)V"))
            }
            val collision = read(Collision::class.java)
            check(collision.properties.single().getterSignature == null)
            check(collision.properties.single().setterSignature == null)
            check(collision.functions.map { it.name }.toSet() == setOf("getX", "setX"))
            val explicit = Collision()
            explicit.x = 5
            check(explicit.x == 5 && explicit.getX() == 42)
            val h = Holder()
            h.actual += 11
            Obj.mutable += 12
            Outer.exposed += 13
            h.custom = 23
            check(h.actual == 14 && h.fixed == 4 && Obj.mutable == 19 && Obj.value == 42)
            check(Outer.exposed == 21 && h.ordinary == 22 && h.custom == 23)
            println("OK")
        }
        """#.write(to: root.appendingPathComponent("Fields.kt"), atomically: true, encoding: .utf8)
        let consumer = root.appendingPathComponent("consumer.jar").path
        let compilation = try jvmTool("kotlinc", ["Fields.kt", "-cp", [artifact, runtime, metadata].joined(separator: ":"), "-d", consumer], root: root)
        try #require(compilation.exitCode == 0, "\(compilation.stderr)")
        for provider in [reference, artifact] {
            let execution = try java(["-cp", [consumer, provider, runtime, metadata].joined(separator: ":"), "FieldsKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "OK\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func functionModifierFlagsUseDeclaredClassfileGetters(mode: EmitMode) throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let consumer = """
                package flagprobe
                import kotlin.reflect.KFunction
                fun infixFlag(value: KFunction<*>): Boolean = value.isInfix
                fun externalFlag(value: KFunction<*>): Boolean = value.isExternal
                fun inlineFlag(value: KFunction<*>): Boolean = value.isInline
                fun operatorFlag(value: KFunction<*>): Boolean = value.isOperator
                class Local { val isInfix: Boolean = true; val isExternal: Boolean = false }
                fun localInfix(value: Local): Boolean = value.isInfix
                fun localExternal(value: Local): Boolean = value.isExternal
                """
            let driver = """
                import flagprobe.*
                fun ordinary(value: Int): Int = value
                infix fun Int.mark(value: Int): Int = this + value
                external fun nativeFlag(value: Int): Int
                inline fun inlined(value: Int): Int = value
                class Operator { operator fun plus(value: Int): Int = value }
                val property: Int get() = 3
                fun main() {
                    println("ordinary:${infixFlag(::ordinary)}:${externalFlag(::ordinary)}")
                    println("infix:${infixFlag(Int::mark)}:${externalFlag(Int::mark)}")
                    println("external:${infixFlag(::nativeFlag)}:${externalFlag(::nativeFlag)}")
                    println("getter:${infixFlag((::property).getter)}:${externalFlag((::property).getter)}")
                    println("inline:${inlineFlag(::inlined)}:${infixFlag(::inlined)}")
                    println("operator:${operatorFlag(Operator::plus)}:${externalFlag(Operator::plus)}")
                    println("local:${localInfix(Local())}:${localExternal(Local())}")
                }
                """
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let oracle = root.appendingPathComponent("oracle.jar")
            let oracleBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", oracle.path], root: root)
            try #require(oracleBuild.exitCode == 0, "\(oracleBuild.stderr)")
            let referenceCP = ([reference.path, oracle.path] + runtime).joined(separator: ":")
            let referenceRun = try java(["-cp", referenceCP, "OracleKt"])
            try #require(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
            #expect(referenceRun.stdout == "ordinary:false:false\ninfix:true:false\nexternal:false:true\ngetter:false:false\ninline:true:false\noperator:true:false\nlocal:true:false\n")
            let (app, exit, diagnostics) = try m22Build(root: root,
                sources: [("Consumer.kt", consumer)], name: mode == .jvmJar ? "flags.jar" : "flags-classes",
                mode: mode, classpath: runtime)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let appCP = ([app.path, oracle.path] + runtime).joined(separator: ":")
            let run = try java(["-cp", appCP, "OracleKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == referenceRun.stdout)
            #expect(run.stderr.isEmpty)
            let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", appCP, "flagprobe.ConsumerKt"], root: root)
            try #require(listing.exitCode == 0, "\(listing.stderr)")
            for (method, member) in [("infixFlag", "isInfix"), ("externalFlag", "isExternal"),
                                     ("inlineFlag", "isInline"), ("operatorFlag", "isOperator")] {
                let body = try #require(listing.stdout.components(separatedBy: " " + method + "(").dropFirst().first?
                    .components(separatedBy: "  public static ").first)
                #expect(body.contains("InterfaceMethod kotlin/reflect/KFunction." + member + ":()Z"))
            }
            for method in ["localInfix", "localExternal"] {
                let body = try #require(listing.stdout.components(separatedBy: " " + method + "(").dropFirst().first?
                    .components(separatedBy: "  public static ").first)
                #expect(!body.contains("kotlin/reflect/KFunction"))
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kFunctionInheritsItsDeclaredFunctionMarker(mode: EmitMode) throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let consumer = """
                package functionmarker
                import kotlin.reflect.KFunction
                fun direct(function: KFunction<Int>): Function<Int> = function
                fun widened(function: KFunction<Int>): Function<Number> = function
                fun nullable(function: KFunction<String?>?): Function<String?>? = function
                fun callable(function: KFunction<Int>): Int = function.call()
                fun ordinary(function: Function<Int>): Function<Int> = function
                """
            let driver = """
                import functionmarker.*
                fun number(): Int = 7
                fun text(): String? = null
                fun main() {
                    val n = ::number
                    val t = ::text
                    println(direct(n) === n)
                    println(widened(n) === n)
                    println(nullable(t) === t)
                    println(nullable(null) == null)
                    println(callable(n))
                    println(ordinary(n) === n)
                }
                """
            let wrong = """
                import kotlin.reflect.KFunction
                fun wrong(function: KFunction<Int>): Function<String> = function
                """
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            try wrong.write(to: root.appendingPathComponent("Wrong.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let oracle = root.appendingPathComponent("oracle.jar")
            let oracleBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", oracle.path], root: root)
            try #require(oracleBuild.exitCode == 0, "\(oracleBuild.stderr)")
            let referenceCP = ([reference.path, oracle.path] + runtime).joined(separator: ":")
            let referenceRun = try java(["-Xverify:all", "-cp", referenceCP, "OracleKt"])
            try #require(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
            #expect(referenceRun.stdout == "true\ntrue\ntrue\ntrue\n7\ntrue\n")
            let (app, exit, diagnostics) = try m22Build(root: root,
                sources: [("Consumer.kt", consumer)], name: mode == .jvmJar ? "marker.jar" : "marker-classes",
                mode: mode, classpath: runtime)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let appCP = ([app.path, oracle.path] + runtime).joined(separator: ":")
            let run = try java(["-Xverify:all", "-cp", appCP, "OracleKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == referenceRun.stdout)
            #expect(run.stderr.isEmpty)
            let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", appCP, "functionmarker.ConsumerKt"], root: root)
            try #require(listing.exitCode == 0, "\(listing.stderr)")
            for method in ["direct", "widened", "nullable"] {
                let body = try #require(listing.stdout.components(separatedBy: " " + method + "(").dropFirst().first?
                    .components(separatedBy: "  public static ").first)
                #expect(body.contains("descriptor: (Lkotlin/reflect/KFunction;)Lkotlin/Function;"))
            }

            let officialNegative: CommandResult
            do {
                officialNegative = try jvmTool("kotlinc", ["Wrong.kt", "-d", "wrong-reference.jar"], root: root)
            } catch let CommandRunnerError.nonZeroExit(result) {
                officialNegative = result
            }
            try #require(officialNegative.exitCode != 0)
            #expect(officialNegative.stderr.contains("return type mismatch"), "\(officialNegative.stderr)")
            let (_, negativeExit, negativeDiagnostics) = try m22Build(root: root,
                sources: [("Wrong.kt", wrong)], name: mode == .jvmJar ? "wrong.jar" : "wrong-classes",
                mode: mode, classpath: runtime)
            #expect(negativeExit != 0)
            #expect(negativeDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" })
        }
    }

}
#endif
