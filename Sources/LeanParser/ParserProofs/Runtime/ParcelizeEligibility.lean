import ParserProofs.ParcelizeEligibility

namespace ParserProofs.Runtime.ParcelizeEligibility

open ParserProofs.ParcelizeEligibility

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else none

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (count, afterLength) =>
    if afterLength + count <= bytes.length then
      match stringOfBytes ((bytes.drop afterLength).take count) with
      | some text => some (text, afterLength + count)
      | none => none
    else none

def readEdges (bytes : List UInt8) (pos : Nat) : Nat → Option (List Nat × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readU64 bytes pos with
    | none => none
    | some (edge, next) =>
      match readEdges bytes next count with
      | none => none
      | some (edges, finish) => some (edge :: edges, finish)

def readNode (bytes : List UInt8) (pos : Nat) : Option (GraphNode × Nat) :=
  match readString bytes pos with
  | none => none
  | some (fqName, afterFq) =>
    match readString bytes afterFq with
    | none => none
    | some (simpleName, afterSimple) =>
      match readU64 bytes afterSimple with
      | none => none
      | some (edgeCount, afterCount) =>
        match readEdges bytes afterCount edgeCount with
        | none => none
        | some (edges, finish) => some (⟨fqName, simpleName, edges⟩, finish)

def readNodes (bytes : List UInt8) (pos : Nat) : Nat → Option (List GraphNode × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readNode bytes pos with
    | none => none
    | some (node, next) =>
      match readNodes bytes next count with
      | none => none
      | some (nodes, finish) => some (node :: nodes, finish)

def parseInput (bytes : List UInt8) : Option (Bool × Bool × Nat × List GraphNode) :=
  match readU64 bytes 0 with
  | none => none
  | some (kind, afterKind) =>
    match readU64 bytes afterKind with
    | none => none
    | some (inner, afterInner) =>
      match readU64 bytes afterInner with
      | none => none
      | some (origin, afterOrigin) =>
        match readU64 bytes afterOrigin with
        | none => none
        | some (nodeCount, afterCount) =>
          match readNodes bytes afterCount nodeCount with
          | none => none
          | some (nodes, finish) =>
            if finish == bytes.length then some (kind == 1, inner != 0, origin, nodes) else none

def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[0]⟩
  | some (isClass, isInner, origin, nodes) =>
    ⟨#[UInt64.ofNat (decide isClass isInner origin nodes)]⟩

end ParserProofs.Runtime.ParcelizeEligibility
