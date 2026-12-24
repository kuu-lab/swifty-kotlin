import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func decimalNullableIntHandleAndOrdinaryParsersAcceptKotlinDigits() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
      let result = arena.appendExpr(.unit)
      body.append(
        .call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
      return result
    }
    func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
      declarations.append(
        arena.appendDecl(
          .function(
            makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
    }
    func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }
    func param(_ n: Int) -> [KIRParameter] {
      (0..<n).map { KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type) }
    }
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_string_toIntOrNull", argumentCount: 1))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_string_toIntOrNull", argumentCount: 2))
    let wrappers: [(String, String, Int)] = [
      ("direct", "__kk_string_toIntOrNull", 1), ("ordinary", "__kk_wasm_string_to_int_or_null", 1),
      ("flat", "__kk_string_toIntOrNull_flat", 1), ("char", "__kk_wasm_char_to_string", 1),
      ("length", "kk_string_length", 1), ("get", "kk_string_get", 2),
      ("digit", "__kk_char_digit_value", 1),
    ]
    for (i, w) in wrappers.enumerated() {
      let p = param(w.2)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var b: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result = call(w.1, a, &b)
      b.append(.returnValue(result))
      function(Int32(i + 1), w.0, p, b)
    }
    let samples = [
      "", "0", "-0", "+0", "+", "-", "2147483647", "2147483648", "-2147483648", "-2147483649",
      "000000000000000000000001", "000000000000000000000000", "99999999999999999999", " 1", "1 ",
      "1_2", "0x10", "١٢٣", "-१२३", "＋１２３", "１２３", "−1", "²", "𝟙", "1😀", "١2３", "١٢a",
      "-٢١٤٧٤٨٣٦٤٨", "٢١٤٧٤٨٣٦٤٨", "00-1", "2\u{0000}3",
    ]
    for (i, sample) in samples.enumerated() {
      let k = KIRExprKind.stringLiteral(interner.intern(sample))
      let v = arena.appendExpr(k)
      function(
        Int32(50 + i), "sample" + String(i), [],
        [.constValue(result: v, value: k), .returnValue(v)])
    }
    let module = KIRModule(
      files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    guard nodePath() != nil else { return }
    let run = try runUnderNode(
      emission.bytes,
      script: """
        import fs from 'node:fs';
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        const nil=-9223372036854775808n;const format=v=>v===nil?'null':String(v);

        const check=(ok,msg)=>{if(!ok)throw Error(msg)};

        for(let i=0;i<31;i++){
         const s=e['sample'+i](),d=e.direct(s),o=e.ordinary(s),f=e.flat(s);

         check(d===o&&o===f,'entry disagreement sample '+i);
         console.log(i+':'+format(d));
        }

        const accepted=[];
        for(let i=0;i<=65535;i++){
         const s=e.char(BigInt(i));const d=e.direct(s),o=e.ordinary(s),f=e.flat(s);
         check(d===o&&o===f,'entry disagreement char '+i);
         if(d!==nil)accepted.push(i+':'+String(d));
        }
        let hash=14695981039346656037n;
        for(const byte of new TextEncoder().encode(accepted.join(',')))hash=BigInt.asUintN(64,(hash^BigInt(byte))*1099511628211n);
        check(accepted.length===370 && hash===3393354858969052847n,'all UTF16 code units against official digit table');
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        0:null
        1:0
        2:0
        3:0
        4:null
        5:null
        6:2147483647
        7:null
        8:-2147483648
        9:null
        10:1
        11:0
        12:null
        13:null
        14:null
        15:null
        16:null
        17:123
        18:-123
        19:null
        20:123
        21:null
        22:null
        23:null
        24:null
        25:123
        26:null
        27:-2147483648
        28:null
        29:null
        30:null
        """)
  }
}
