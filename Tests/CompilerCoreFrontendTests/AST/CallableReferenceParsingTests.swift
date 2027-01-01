#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CallableReferenceParsingTests {
    @Test(arguments: [
        "Array<Int>?::class", "Array<Int>? ::class", "BooleanArray?::contentToString",
        "BooleanArray? ::contentEquals", "kotlin.IntArray?::contentToString",
        "String??::toString", "String? ?::toString", "String?\n::toString",
        "String???::toString", "List<Int>??::toString", "kotlin.String? /*c*/ ?\n::toString",
    ])
    func nullableTypeReceiverPreservesQuestionMark(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        let expr = try #require(parser.parse())
        let ref = try #require(arena.callableRefReceiverTypeRef(for: expr))
        guard case let .named(_, _, nullable) = arena.typeRef(ref) else {
            Issue.record("Expected a named type receiver")
            return
        }
        #expect(nullable)
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: ["String??::toString", "String? ?::toString", "String?\n::toString", "List<Int>??\n::toString"])
    func nullableReferenceStaysInLocalInitializer(_ spelling: String) throws {
        let source = "fun test() {\nval f = \(spelling)\nprintln(f.name)\n}"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: context.interner))
        guard case let .block(statements, _) = function.body, statements.count == 2,
              case let .localDecl(_, _, _, initializer?, _, _, _) = ast.arena.expr(statements[0]),
              case let .callableRef(receiver?, member, _) = ast.arena.expr(initializer)
        else {
            Issue.record("Expected a single callable reference followed by println")
            return
        }
        #expect(context.interner.resolve(member) == "toString")
        let type = try #require(ast.arena.callableRefReceiverTypeRef(for: initializer))
        guard case let .named(_, _, nullable) = ast.arena.typeRef(type) else {
            Issue.record("Expected a nullable named type")
            return
        }
        #expect(nullable)
        let range = try #require(ast.arena.exprRange(receiver))
        let receiverText = spelling.prefix(while: { $0 != ":" }).trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(range.end.offset - range.start.offset == receiverText.utf8.count)
    }

    @Test(arguments: [
        "val uninitialized: String?", "val typed = value as String?", "val safe = value as? kotlin.String?",
        "val matches = value is List<*>?", "val ordinary = value",
    ])
    func nullableTypeUseDoesNotCaptureNextReference(_ declaration: String) throws {
        let source = "fun test(value: Any) {\n\(declaration)\n::named\nprintln(value)\n}"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: context.interner))
        guard case let .block(statements, _) = function.body, statements.count == 3,
              case let .callableRef(nil, member, _) = ast.arena.expr(statements[1])
        else {
            Issue.record("Expected a separate unbound callable reference after \(declaration)")
            return
        }
        #expect(context.interner.resolve(member) == "named")
    }

    @Test(arguments: [
        "Box<String>::echo", "pkg.Box<String>::echo", "Outer.Box<List<String?>>::echo",
        "Box<*>::echo", "Box<out String>::echo", "Box<(Int) -> String>::echo",
    ])
    func explicitTypeReceiverPreservesTypeArguments(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        let exprID = try #require(parser.parse())
        guard case let .callableRef(receiver, member, range) = arena.expr(exprID) else {
            Issue.record("Expected a callable reference, not a comparison.")
            return
        }
        #expect(receiver != nil)
        #expect(member == lexed.interner.intern("echo"))
        #expect(range.start.offset == 0)
        #expect(range.end.offset == source.utf8.count)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(parser.current() == nil)
        let typeRef = try #require(arena.callableRefReceiverTypeRef(for: exprID))
        guard case let .named(path, args, nullable) = arena.typeRef(typeRef) else {
            Issue.record("Expected a named type receiver.")
            return
        }
        let typeName = try #require(path.last)
        #expect(typeName == lexed.interner.intern("Box"))
        #expect(args.count == 1)
        #expect(!nullable)
        let encoded = try JSONEncoder().encode(arena.snapshot())
        let restored = ASTArena(snapshot: try JSONDecoder().decode(ASTArenaSnapshot.self, from: encoded))
        #expect(restored.callableRefReceiverTypeRef(for: exprID) == typeRef)
        #expect(restored.typeRef(typeRef) == arena.typeRef(typeRef))
    }

    @Test
    func explicitFunctionTypeReceiverIsPreserved() throws {
        let source = "(Int.() -> String)::baz"
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        let exprID = try #require(parser.parse())
        guard case let .callableRef(receiver, member, range) = arena.expr(exprID) else {
            Issue.record("Expected a callable reference to the function type.")
            return
        }

        #expect(receiver == nil)
        #expect(member == lexed.interner.intern("baz"))
        #expect(range.start.offset == 0)
        #expect(range.end.offset == source.utf8.count)
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        let typeRef = try #require(arena.callableRefReceiverTypeRef(for: exprID))
        guard case let .functionType(_, receiverType?, params, returnType, _, nullable) = arena.typeRef(typeRef) else {
            Issue.record("Expected the function receiver type to be retained by the callable reference.")
            return
        }
        #expect(params.isEmpty)
        #expect(!nullable)
        guard case let .named(receiverPath, _, _) = arena.typeRef(receiverType),
              case let .named(returnPath, _, _) = arena.typeRef(returnType)
        else {
            Issue.record("Expected named types inside the receiver function type.")
            return
        }
        #expect(receiverPath.last == lexed.interner.intern("Int"))
        #expect(returnPath.last == lexed.interner.intern("String"))
    }

    @Test(arguments: ["a < b", "a > b", "a < b && c > d", "Box<String>()::echo", "box::echo", "(box)::echo"])
    func ordinaryExpressionsDoNotAcquireTypeReceivers(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        _ = try #require(parser.parse())
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(parser.current() == nil)
        #expect(arena.snapshot().callableRefReceiverTypeRefs.isEmpty)
    }

    @Test
    func labeledThisCallableReferenceKeepsItsValueReceiver() throws {
        let source = "this@Outer::greet"
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        let exprID = try #require(parser.parse())
        guard case let .callableRef(receiver?, member, _) = arena.expr(exprID) else {
            Issue.record("Expected a labeled-this callable reference.")
            return
        }

        #expect(member == lexed.interner.intern("greet"))
        #expect(arena.callableRefReceiverTypeRef(for: exprID) == nil)
        guard case let .thisRef(label, _) = arena.expr(receiver) else {
            Issue.record("Expected the receiver to remain a `this@Outer` expression.")
            return
        }
        #expect(label == lexed.interner.intern("Outer"))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [
        "::", "x::", "println(\"d\")::",
        "(::)", "(x::)", "consume(x::)",
        "consume(x::, 1)", "(:: + 1)", "(x:: + 1)",
    ])
    func missingMemberReportsParseError(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        _ = parser.parse()

        #expect(lexed.diagnostics.diagnostics.count == 1)
        let diagnostic = try #require(lexed.diagnostics.diagnostics.first)
        let opToken = try #require(lexed.tokens.first { $0.kind == .symbol(.doubleColon) })
        #expect(diagnostic.code == "KSWIFTK-PARSE-0014")
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "Expected an identifier after '::'.")
        #expect(diagnostic.primaryRange == opToken.range)
        #expect(!arena.exprs.contains { if case .callableRef = $0 { true } else { false } })
    }

    @Test(arguments: ["consume(::)", "consume(::, 1)"])
    func missingMemberInsideArgumentListReportsOnce(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        _ = parser.parse()

        let diagnostic = try #require(lexed.diagnostics.diagnostics.first)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0014")
        #expect(lexed.diagnostics.diagnostics.count == 1)
    }

    @Test(arguments: ["::", "x::"])
    func missingMemberAtEOFReportsOnce(_ source: String) {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens,
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()

        #expect(lexed.diagnostics.diagnostics.count == 1)
        #expect(lexed.diagnostics.diagnostics.first?.code == "KSWIFTK-PARSE-0014")
        #expect(parser.current()?.kind == .eof)
    }

    @Test(arguments: ["::)", "::,", "::+", "::42"])
    func missingMemberLeavesUnexpectedTokenForRecovery(_ source: String) {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens,
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

        #expect(parser.parseCallableReference() == nil)
        #expect(parser.index == 1)
        #expect(parser.current() == lexed.tokens[1])
        #expect(lexed.diagnostics.diagnostics.count == 1)
    }

    @Test(arguments: [
        ("::target", true, "target"), ("receiver::target", false, "target"),
        ("::`when`", true, "when"), ("receiver::`when`", false, "when"),
        ("::get", true, "get"), ("receiver::get", false, "get"),
        ("::suspend", true, "suspend"), ("receiver::suspend", false, "suspend"),
        ("String::class", false, "class"),
    ])
    func validMemberPreservesCallableReference(_ source: String, expectsNoReceiver: Bool, expectedMember: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        let exprID = try #require(parser.parse())
        guard case let .callableRef(receiver, member, range) = arena.expr(exprID) else {
            Issue.record("Expected a callable reference.")
            return
        }

        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect((receiver == nil) == expectsNoReceiver)
        #expect(member == lexed.interner.intern(expectedMember))
        #expect(range.start.offset == 0)
        #expect(range.end.offset == source.utf8.count)
        #expect(parser.current() == nil)
    }

    @Test(arguments: [
        "fun main() { :: }",
        "fun main() { println(\"d\"):: }",
        "fun main() { val x = 1; x:: }",
        "fun main() { val r = :: }",
        "fun main() { val x = 1; val r = x:: }",
        "fun main() { consume(::) }",
        "fun main() { println(\"d\")\n:: }",
        "fun main() { val r = { :: } }",
        "fun main() { val f = { val r = :: } }",
        "fun ref() = ::",
        "val r = ::",
        "fun main() {\n::\nprintln(\"d\")::\nval r = ::\n}",
    ])
    func frontendRejectsMissingMember(_ source: String) throws {
        let (_, ctx) = try buildASTModule(from: source, includeStdlib: false)

        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0014" && $0.severity == .error
        })
    }

    @Test(arguments: [
        "x::f()", "x::f(1, 2)", "::f()", "a.b::c(0)", "x::f()()",
    ])
    func directCallOnCallableReferenceReportsReservedSyntax(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        _ = parser.parse()

        #expect(lexed.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0002" &&
                $0.severity == .error &&
                $0.message.hasPrefix("This syntax is reserved for future use")
        })
    }

    @Test(arguments: [
        "(x::f)()", "(x::f)(1, 2)", "x::f", "x::f.invoke()", "(x::f).invoke(1)",
        "consume(x::f)", "x::f + 1",
    ])
    func parenthesizedOrNonCallCallableReferenceStaysLegal(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        _ = try #require(parser.parse())

        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(parser.current() == nil)
    }

    @Test(arguments: [
        ("Tgt::class.findAssociatedObject<AOK>()", false),
        ("Foo::class.findAssociatedObject<Associated1>()", false),
        ("I1ImplHolder()::class.findAssociatedObject<Associated1>()", false),
        ("10::class.findAssociatedObject<Associated2>()", false),
        ("Tgt::class.findAnnotation<AOK>()", false),
        ("Tgt::class.member<AOK>", false),
        ("a.b<T>::c.d<E>::f", true),
    ])
    func memberTypeArgsAfterCallableReferenceDoNotRewind(_ source: String, expectsCallableReference: Bool) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        let exprID = try #require(parser.parse())
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)

        if expectsCallableReference {
            guard case let .callableRef(receiver, member, _) = arena.expr(exprID) else {
                Issue.record("Expected a callable reference")
                return
            }
            #expect(member == lexed.interner.intern("f"))
            guard case .memberCall = arena.expr(try #require(receiver)) else {
                Issue.record("Expected a member-call receiver")
                return
            }
            return
        }

        guard case let .memberCall(receiver, callee, typeArgs, _, _) = arena.expr(exprID) else {
            Issue.record("Expected a member call")
            return
        }
        #expect(typeArgs.count == 1)
        let className = KnownCompilerNames(interner: lexed.interner).className
        #expect(callee != className)
        guard case let .callableRef(_, classMember, _) = arena.expr(receiver) else {
            Issue.record("Expected a callable-ref receiver")
            return
        }
        #expect(classMember == className)
    }

    @Test
    func infixLessThanAfterCallableReferenceDoesNotRewind() throws {
        let lexed = lex("A::class < B::class")
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        let exprID = try #require(parser.parse())
        guard case let .binary(op, lhs, rhs, _) = arena.expr(exprID) else {
            Issue.record("Expected a binary comparison")
            return
        }
        #expect(op == .lessThan)
        let className = KnownCompilerNames(interner: lexed.interner).className
        for side in [lhs, rhs] {
            guard case let .callableRef(_, member, _) = arena.expr(side) else {
                Issue.record("Expected callable-ref operands")
                return
            }
            #expect(member == className)
        }
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(arena.snapshot().callableRefReceiverTypeRefs.isEmpty)
    }
}
#endif
