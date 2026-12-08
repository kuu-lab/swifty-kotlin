import ParserProofs.WhenConditionDeduplication

namespace ParserProofs.Runtime.WhenConditionDeduplication

open ParserProofs.WhenConditionDeduplication

structure ScanInput where
  words : Array UInt64
  deduplicate : Bool
  equalityKind : UInt64

structure ScanResult where
  words : Array UInt64

private def flag (flags mask : UInt64) : Bool :=
  flags &&& mask != 0

private def symbolFacts (id flags : UInt64) : SymbolFacts :=
  let kind := match flags &&& 7 with
    | 1 => SymbolKind.qualifier
    | 2 => SymbolKind.local
    | 3 => SymbolKind.property
    | 4 => SymbolKind.field
    | _ => SymbolKind.other
  { kind, id
    isConst := flag flags 0x0008
    isEnumEntry := flag flags 0x0010
    isMutable := flag flags 0x0020
    isLateinit := flag flags 0x0040
    isOpen := flag flags 0x0080
    isAbstract := flag flags 0x0100
    isImported := flag flags 0x0200
    isOverride := flag flags 0x0400
    isFinal := flag flags 0x0800
    hasCustomGetter := flag flags 0x1000
    hasDelegate := flag flags 0x2000
    hasExtensionReceiver := flag flags 0x4000 }

private def decodeFact (tag value flags : UInt64) : Fact :=
  if 1 ≤ tag && tag ≤ 10 then .literal tag value
  else match tag with
    | 11 => .name (symbolFacts value flags)
    | 12 => .member (symbolFacts value flags) (flag flags 0x8000)
    | 13 => .typeTest (if flag flags 1 then some value else none) (flag flags 2) (flag flags 4)
    | _ => .unknown

private def decodeKeys (words : List UInt64) (pureEquality : Bool) : List (Option Key) :=
  go words [] []
where
  go (words : List UInt64) (facts : List Fact) (keys : List (Option Key)) : List (Option Key) :=
    match words with
    | 0 :: rest =>
      let k := match facts with
        | .typeTest .. :: _ => key facts.reverse
        | _ => if pureEquality then key facts.reverse else none
      go rest [] (k :: keys)
    | tag :: value :: flags :: rest => go rest (decodeFact tag value flags :: facts) keys
    | _ => keys.reverse

private def repeatableEquality (kind : UInt64) : Bool :=
  match kind with
  | 0 | 1 | 2 | 3 => true
  | _ => false

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let pureEquality := !input.deduplicate || repeatableEquality input.equalityKind
  let keys := decodeKeys input.words.toList pureEquality
  let result := if input.deduplicate then (keepMask keys).map fun keep => if keep then 1 else 0
    else (keys.head?.join).getD []
  ⟨result.toArray⟩

end ParserProofs.Runtime.WhenConditionDeduplication
