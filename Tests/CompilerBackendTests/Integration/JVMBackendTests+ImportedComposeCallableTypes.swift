#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedGenericComposableDiscardsUnitCarrier() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let runtime = try composeJVMFixture(root, stdlib: stdlib)
            // Metadata from kotlinc with the Compose plugin for
            // @Composable fun <T> group(content: @Composable () -> T): T = content()
            let dependency = #"""
            package fixture;

            import androidx.compose.runtime.Composable;
            import androidx.compose.runtime.Composer;
            import kotlin.jvm.functions.Function2;

            @kotlin.Metadata(mv = {2, 4, 0}, k = 2, xi = 48,
                d1 = {"\000\026\012\002\010\003\012\002\030\002\012\002\030\002\012\000\012\002\030\002\012\002\010\002\0328\020\000\032\002H\001\"\004\010\000\020\0012\021\020\002\032\015\022\004\022\002H\0010\003¢\006\002\010\004H\007b\002\010\004b\014\010\006\022\010\010\007\022\004\010\010(\010¢\006\002\020\005"},
                d2 = {"group", "T", "content", "Lkotlin/Function0;", "Landroidx/compose/runtime/Composable;",
                      "(Lkotlin/jvm/functions/Function2;Landroidx/compose/runtime/Composer;I)Ljava/lang/Object;",
                      "Landroidx/compose/runtime/ComposableInferredTarget;", "scheme", "[0[0]]"})
            public final class ProducerKt {
                @Composable public static <T> T group(Function2<Composer, Integer, T> content, Composer composer, int changed) {
                    if (composer != Bridge.COMPOSER || changed != 0) throw new AssertionError("wrong composer");
                    return content.invoke(composer, changed);
                }
            }
            """#
            try dependency.write(to: root.appendingPathComponent("ProducerKt.java"), atomically: true, encoding: .utf8)
            let dependencyClasspath = [runtime.path, stdlib.path].joined(separator: ":")
            let producer = try jvmTool("javac", ["--release", "8", "-cp", dependencyClasspath,
                                                 "-d", "fixture", "ProducerKt.java"], root: root)
            try #require(producer.exitCode == 0, "\(producer.stderr)")

            let consumer = """
            import androidx.compose.runtime.Composable
            import fixture.group

            @Composable fun Screen() {
                group { println("session") }
            }
            """
            let classpath = [root.appendingPathComponent("fixture").path, runtime.path, stdlib.path]
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Screen.kt", consumer)], name: "app.jar", classpath: classpath
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let driver = """
            import fixture.Bridge;
            public final class Driver {
                public static void main(String[] args) {
                    ScreenKt.Screen(Bridge.COMPOSER, 0);
                    Bridge.checkClosed(2);
                }
            }
            """
            try driver.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            let runClasspath = ([app.path] + classpath).joined(separator: ":")
            let compiled = try jvmTool("javac", ["-cp", runClasspath, "-d", "driver", "Driver.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", runClasspath + ":" + root.appendingPathComponent("driver").path, "Driver"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "session\n")
        }
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension JVMBackendTests {
    @Test
    func importedComposableCallbackTypesMatchKClassAndArrayProjections() throws {
        let context = try semaContext(from: """
        fun kClassString(callback: (kotlin.reflect.KClass<String>) -> Unit) {}
        fun kClassInt(callback: (kotlin.reflect.KClass<Int>) -> Unit) {}
        fun arrayInString(callback: (Array<in String>) -> Unit) {}
        fun arrayString(callback: (Array<String>) -> Unit) {}
        """, includeStdlib: true)
        let sema = try #require(context.sema)

        func callbackType(_ functionName: String) throws -> TypeID {
            let symbol = try #require(sema.symbols.allSymbols().first {
                $0.kind == .function && context.interner.resolve($0.name) == functionName
            })
            let signature = try #require(sema.symbols.functionSignatureIfKnown(for: symbol.id))
            return try #require(signature.parameterTypes.first)
        }

        let kClassString = try callbackType("kClassString")
        let kClassInt = try callbackType("kClassInt")
        let arrayInString = try callbackType("arrayInString")
        let arrayString = try callbackType("arrayString")
        let owner = "fixture/CallbackTypes"
        let descriptor = "(Lkotlin/jvm/functions/Function3;)V"

        func named(_ name: String, arguments: [JVMKotlinTypeArgument] = []) -> JVMKotlinType {
            .named(name, arguments, nullable: false)
        }

        func callback(_ input: JVMKotlinType) -> JVMKotlinType {
            .function([input], named("kotlin/Unit"), receiver: nil, nullable: false, isComposable: true)
        }

        func function(_ jvmName: String, _ type: JVMKotlinType) -> JVMKotlinFunctionInfo {
            JVMKotlinFunctionInfo(
                name: "render", jvmName: jvmName, descriptor: descriptor, flags: 6,
                typeParameters: [], receiver: nil,
                parameters: [.init(name: "callback", type: type, varargType: nil, hasDefault: false)],
                result: named("kotlin/Unit")
            )
        }

        func method(_ name: String) -> JVMForeignMethod {
            JVMForeignMethod(
                owner: owner, name: name, descriptor: descriptor,
                parameters: [.reference("kotlin/jvm/functions/Function3", nullable: false)],
                result: .unit, isStatic: false, isInterface: true, isAbstract: true
            )
        }

        let functions = [
            function("renderKClassString", callback(named("kotlin/reflect/KClass", arguments: [
                .init(type: named("kotlin/String"), variance: 2)
            ]))),
            function("renderKClassInt", callback(named("kotlin/reflect/KClass", arguments: [
                .init(type: named("kotlin/Int"), variance: 2)
            ]))),
            function("renderArrayInString", callback(named("kotlin/Array", arguments: [
                .init(type: named("kotlin/String"), variance: 0)
            ]))),
            function("renderArrayString", callback(named("kotlin/Array", arguments: [
                .init(type: named("kotlin/String"), variance: 2)
            ])))
        ]
        let methods = functions.map { method($0.jvmName) }
        let index = JVMClasspathIndex()
        index.classes[owner] = JVMClassInfo(
            name: owner, flags: 0x0200, superclass: "java/lang/Object", interfaces: [], methods: methods
        )
        index.kotlinMetadataByClass[owner] = JVMKotlinClassMetadata(
            classFlags: 0, companion: nil, typeParameters: [], functions: functions,
            properties: [], typeAliases: [], isPackage: false
        )

        func matches(_ methodName: String, _ sourceType: TypeID) -> Bool {
            guard let method = methods.first(where: { $0.name == methodName }) else { return false }
            return index.matchesComposableCallbackTypes(
                method, sourceTypes: [sourceType], callbackParameters: [0], sema: sema, ctx: context
            )
        }

        #expect(matches("renderKClassString", kClassString))
        #expect(!matches("renderKClassString", kClassInt))
        #expect(matches("renderKClassInt", kClassInt))
        #expect(!matches("renderKClassInt", kClassString))
        #expect(matches("renderArrayInString", arrayInString))
        #expect(!matches("renderArrayInString", arrayString))
        #expect(matches("renderArrayString", arrayString))
        #expect(!matches("renderArrayString", arrayInString))
    }

    @Test
    func methodLevelComposableOverloadsMatchCallbackArity() throws {
        let context = try semaContext(from: """
        fun oneArgument(callback: (String) -> Unit) {}
        fun twoArguments(callback: (String, Int) -> Unit) {}
        fun threeArguments(callback: (String, Int, Boolean) -> Unit) {}
        """, includeStdlib: true)
        let sema = try #require(context.sema)

        func callbackType(_ functionName: String) throws -> TypeID {
            let symbol = try #require(sema.symbols.allSymbols().first {
                $0.kind == .function && context.interner.resolve($0.name) == functionName
            })
            let signature = try #require(sema.symbols.functionSignatureIfKnown(for: symbol.id))
            return try #require(signature.parameterTypes.first)
        }

        let oneArgument = try callbackType("oneArgument")
        let twoArguments = try callbackType("twoArguments")
        let threeArguments = try callbackType("threeArguments")
        let owner = "fixture/MethodComposable"
        let descriptor = "(Lkotlin/jvm/functions/Function1;Landroidx/compose/runtime/Composer;I)V"
        let physicalParameters: [JVMValueType] = [
            .reference("kotlin/jvm/functions/Function1", nullable: false),
            JVMCompose.composerType,
            .int
        ]

        func functionType(_ inputs: [JVMKotlinType]) -> JVMKotlinType {
            .function(inputs, .named("kotlin/Unit", [], nullable: false), receiver: nil, nullable: false)
        }

        func info(_ jvmName: String, _ type: JVMKotlinType, descriptor: String) -> JVMKotlinFunctionInfo {
            JVMKotlinFunctionInfo(
                name: "render", jvmName: jvmName, descriptor: descriptor, flags: 6,
                typeParameters: [], receiver: nil,
                parameters: [.init(name: "callback", type: type, varargType: nil, hasDefault: false)],
                result: .named("kotlin/Unit", [], nullable: false)
            )
        }

        func method(_ jvmName: String, _ sourceType: String) -> JVMForeignMethod {
            var method = JVMForeignMethod(
                owner: owner, name: jvmName, descriptor: descriptor, parameters: physicalParameters,
                result: .unit, isStatic: false, isInterface: true, isAbstract: true
            )
            method.annotations = [JVMAnnotation(descriptor: "Landroidx/compose/runtime/Composable;", visible: false)]
            method.kotlinFunction = JVMKotlinFunction(
                name: "render", jvmName: jvmName, descriptor: descriptor, result: "kotlin.Unit",
                parameters: [.init(name: "callback", sourceType: sourceType, isVararg: false, hasDefaultValue: false,
                                   containsFunctionType: true)],
                typeParameters: [], contextParameters: [], receiver: nil, isSuspend: false
            )
            return method
        }

        let firstInfo = info("renderOne", functionType([.named("kotlin/String", [], nullable: false)]), descriptor: descriptor)
        let secondInfo = info("renderTwo", functionType([
            .named("kotlin/String", [], nullable: false), .named("kotlin/Int", [], nullable: false)
        ]), descriptor: descriptor)
        let plainDescriptor = "(Lkotlin/jvm/functions/Function3;)V"
        let plainInfo = info("renderPlain", functionType([
            .named("kotlin/String", [], nullable: false), .named("kotlin/Int", [], nullable: false),
            .named("kotlin/Boolean", [], nullable: false)
        ]), descriptor: plainDescriptor)
        var methods = [
            method("renderOne", "(kotlin.String) -> kotlin.Unit"),
            method("renderTwo", "(kotlin.String, kotlin.Int) -> kotlin.Unit"),
            JVMForeignMethod(
                owner: owner, name: "renderPlain", descriptor: plainDescriptor,
                parameters: [.reference("kotlin/jvm/functions/Function3", nullable: false)],
                result: .unit, isStatic: false, isInterface: true, isAbstract: true
            )
        ]
        methods[2].kotlinFunction = JVMKotlinFunction(
            name: "render", jvmName: "renderPlain", descriptor: plainDescriptor, result: "kotlin.Unit",
            parameters: [.init(
                name: "callback", sourceType: "(kotlin.String, kotlin.Int, kotlin.Boolean) -> kotlin.Unit",
                isVararg: false, hasDefaultValue: false, containsFunctionType: true
            )],
            typeParameters: [], contextParameters: [], receiver: nil, isSuspend: false
        )
        let index = JVMClasspathIndex()
        index.classes[owner] = JVMClassInfo(
            name: owner, flags: 0x0200, superclass: "java/lang/Object", interfaces: [], methods: methods
        )
        index.kotlinMetadataByClass[owner] = JVMKotlinClassMetadata(
            classFlags: 0, companion: nil, typeParameters: [], functions: [firstInfo, secondInfo, plainInfo],
            properties: [], typeAliases: [], isPackage: false
        )

        #expect(index.matchesComposeMemberStub(
            methods[0], sourceName: "render", sourceTypes: [oneArgument], composableParameters: [], sema: sema, ctx: context
        ))
        #expect(!index.matchesComposeMemberStub(
            methods[1], sourceName: "render", sourceTypes: [oneArgument], composableParameters: [], sema: sema, ctx: context
        ))
        #expect(!index.matchesComposeMemberStub(
            methods[0], sourceName: "render", sourceTypes: [twoArguments], composableParameters: [], sema: sema, ctx: context
        ))
        #expect(index.matchesComposeMemberStub(
            methods[1], sourceName: "render", sourceTypes: [twoArguments], composableParameters: [], sema: sema, ctx: context
        ))
        #expect(!index.matchesComposeMemberStub(
            methods[0], sourceName: "render", sourceTypes: [threeArguments], composableParameters: [], sema: sema, ctx: context
        ))
        #expect(!index.matchesComposeMemberStub(
            methods[2], sourceName: "render", sourceTypes: [threeArguments], composableParameters: [], sema: sema, ctx: context
        ))
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedTopLevelComposablePreservesContextReceiver() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let runtime = try composeJVMFixture(root)
            let classBytes = try #require(Data(base64Encoded: """
            yv66vgAAADQAPAEAFGZpeHR1cmUvQ29udGV4dEFwaUt0BwABAQAQamF2YS9sYW5nL09iamVjdAcAAwEABWxhYmVsAQBHKExmaXh0
            dXJlL1Rva2VuO0xhbmRyb2lkeC9jb21wb3NlL3J1bnRpbWUvQ29tcG9zZXI7SSlMamF2YS9sYW5nL1N0cmluZzsBACVMYW5kcm9p
            ZHgvY29tcG9zZS9ydW50aW1lL0NvbXBvc2FibGU7AQAjTG9yZy9qZXRicmFpbnMvYW5ub3RhdGlvbnMvTm90TnVsbDsBACRMb3Jn
            L2pldGJyYWlucy9hbm5vdGF0aW9ucy9OdWxsYWJsZTsBAAV0b2tlbggACgEAHmtvdGxpbi9qdm0vaW50ZXJuYWwvSW50cmluc2lj
            cwcADAEAFWNoZWNrTm90TnVsbFBhcmFtZXRlcgEAJyhMamF2YS9sYW5nL09iamVjdDtMamF2YS9sYW5nL1N0cmluZzspVgwADgAP
            CgANABADp91FLgEAIWFuZHJvaWR4L2NvbXBvc2UvcnVudGltZS9Db21wb3NlcgcAEwEAFXN0YXJ0UmVwbGFjZWFibGVHcm91cAEA
            BChJKVYMABUAFgsAFAAXAQANZml4dHVyZS9Ub2tlbgcAGQEACGdldFZhbHVlAQAUKClMamF2YS9sYW5nL1N0cmluZzsMABsAHAoA
            GgAdAQATZW5kUmVwbGFjZWFibGVHcm91cAEAAygpVgwAHwAgCwAUACEBAA9MZml4dHVyZS9Ub2tlbjsBAAkkY29tcG9zZXIBACNM
            YW5kcm9pZHgvY29tcG9zZS9ydW50aW1lL0NvbXBvc2VyOwEACCRjaGFuZ2VkAQABSQEAEUxrb3RsaW4vTWV0YWRhdGE7AQACbXYD
            AAAAAgMAAAAEAwAAAAABAAFrAQACeGkDAAAAMAEAAmQxAQA3wIASCsCACgIQDgoCGAIKAggCCgIYAhodEMCAGgIwAUgHUgIwAmIC
            CAVqBhADGgIwAsKiBgIQBAEAAmQyAQAAAQANQ29udGV4dEFwaS5rdAEABENvZGUBAA9MaW5lTnVtYmVyVGFibGUBABJMb2NhbFZh
            cmlhYmxlVGFibGUBABtSdW50aW1lSW52aXNpYmxlQW5ub3RhdGlvbnMBACRSdW50aW1lSW52aXNpYmxlUGFyYW1ldGVyQW5ub3Rh
            dGlvbnMBAApTb3VyY2VGaWxlAQAZUnVudGltZVZpc2libGVBbm5vdGF0aW9ucwAxAAIABAAAAAAAAQAZAAUABgADADUAAABZAAIA
            BAAAABsqEgu4ABErEhK5ABgCACq2AB5OK7kAIgEALbAAAAACADYAAAAGAAEABgAIADcAAAAgAAMAAAAbAAoAIwAAAAAAGwAkACUA
            AQAAABsAJgAnAAIAOAAAAAoAAgAHAAAACAAAADkAAAAPAwABAAgAAAABAAkAAAAAAAIAOgAAAAIANAA7AAAAPQABACgABQApWwAD
            SQAqSQArSQAsAC1JACoALkkALwAwWwABcwAxADJbAAZzAAVzADNzACNzAApzAAZzAAc=
            """, options: .ignoreUnknownCharacters))
            let provider = root.appendingPathComponent("provider/fixture")
            try FileManager.default.createDirectory(at: provider, withIntermediateDirectories: true)
            try classBytes.write(to: provider.appendingPathComponent("ContextApiKt.class"))
            try """
            package fixture;
            public final class Token {
                private final String value;
                public Token(String value) { this.value = value; }
                public String getValue() { return value; }
            }
            """.write(to: root.appendingPathComponent("Token.java"), atomically: true, encoding: .utf8)
            let tokenBuild = try jvmTool("javac", ["--release", "8", "-d", "provider", "Token.java"], root: root)
            try #require(tokenBuild.exitCode == 0, "\(tokenBuild.stderr)")

            let consumer = """
            import androidx.compose.runtime.Composable
            import fixture.Token
            import fixture.label

            context(token: Token)
            @Composable fun Screen(): String = label()
            """
            let classpath = [root.appendingPathComponent("provider").path, runtime.path, stdlib.path]
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Screen.kt", consumer)], name: "app.jar", classpath: classpath
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")

            try """
            import fixture.Bridge;
            import fixture.Token;
            public final class Driver {
                public static void main(String[] args) {
                    System.out.println(ScreenKt.Screen(new Token("context-value"), Bridge.COMPOSER, 0));
                }
            }
            """.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            let runClasspath = ([app.path] + classpath).joined(separator: ":")
            let compiled = try jvmTool("javac", ["-cp", runClasspath, "-d", "driver", "Driver.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let driver = root.appendingPathComponent("driver").path
            let run = try java(["-Xverify:all", "-cp", runClasspath + ":" + driver, "Driver"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "context-value\n")
        }
    }
}
#endif
