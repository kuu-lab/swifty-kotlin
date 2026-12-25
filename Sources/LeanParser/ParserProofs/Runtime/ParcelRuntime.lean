import ParserProofs.CompilerPluginSelectionPlans

set_option warningAsError true

namespace ParserProofs.Runtime.ParcelMethodSelection

open ParserProofs.ParcelMethodSelection

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readU64 (bytes : List UInt8) (pos : Nat) : Nat :=
  ((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0

-- @describe word ParserProofs.Runtime.ParcelMethodSelection.run
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes.toList
  if bytes.length != 24 then
    ⟨#[0]⟩
  else
    ⟨#[UInt64.ofNat (choose (readU64 bytes 0) (readU64 bytes 8) (readU64 bytes 16))]⟩

end ParserProofs.Runtime.ParcelMethodSelection

namespace ParserProofs.Runtime.ParcelizeEligibility

open ParserProofs.ParcelizeEligibility

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := bytes.toByteArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

private def stringOfByteArray (bytes : Array UInt8) : Option String :=
  String.fromUTF8? (ByteArray.mk bytes)

def readU64 (bytes : Array UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.size then
    some ((List.range 8).foldl (fun acc index =>
      acc + (bytes.getD (pos + index) 0).toNat * 256 ^ index) 0, pos + 8)
  else none

def readString (bytes : Array UInt8) (pos : Nat) : Option (String × Nat) := Id.run do
  match readU64 bytes pos with
  | none => return none
  | some (count, afterLength) =>
    if afterLength + count <= bytes.size then
      let mut stringBytes : Array UInt8 := #[]
      for index in [0:count] do
        stringBytes := stringBytes.push (bytes.getD (afterLength + index) 0)
      match stringOfByteArray stringBytes with
      | some text => return some (text, afterLength + count)
      | none => return none
    else
      return none

def readEdges (bytes : Array UInt8) (pos : Nat) (count : Nat) : Option (List Nat × Nat) := Id.run do
  let mut cursor := pos
  let mut edges : Array Nat := #[]
  for _ in [0:count] do
    match readU64 bytes cursor with
    | none => return none
    | some (edge, next) =>
      edges := edges.push edge
      cursor := next
  return some (edges.toList, cursor)

def readNode (bytes : Array UInt8) (pos : Nat) : Option (GraphNode × Nat) := Id.run do
  match readString bytes pos with
  | none => return none
  | some (fqName, afterFq) =>
    match readString bytes afterFq with
    | none => return none
    | some (simpleName, afterSimple) =>
      match readU64 bytes afterSimple with
      | none => return none
      | some (edgeCount, afterCount) =>
        match readEdges bytes afterCount edgeCount with
        | none => return none
        | some (edges, finish) => return some (⟨fqName, simpleName, edges⟩, finish)

def readNodes (bytes : Array UInt8) (pos : Nat) (count : Nat) : Option (List GraphNode × Nat) := Id.run do
  let mut cursor := pos
  let mut nodes : Array GraphNode := #[]
  for _ in [0:count] do
    match readNode bytes cursor with
    | none => return none
    | some (node, next) =>
      nodes := nodes.push node
      cursor := next
  return some (nodes.toList, cursor)

def parseInput (bytes : Array UInt8) : Option (Bool × Bool × Nat × List GraphNode) := Id.run do
  match readU64 bytes 0 with
  | none => return none
  | some (kind, afterKind) =>
    match readU64 bytes afterKind with
    | none => return none
    | some (inner, afterInner) =>
      match readU64 bytes afterInner with
      | none => return none
      | some (origin, afterOrigin) =>
        match readU64 bytes afterOrigin with
        | none => return none
        | some (nodeCount, afterCount) =>
          match readNodes bytes afterCount nodeCount with
          | none => return none
          | some (nodes, finish) =>
            if finish == bytes.size then
              return some (kind == 1, inner != 0, origin, nodes)
            else
              return none

-- @describe word ParserProofs.Runtime.ParcelizeEligibility.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.data with
  | none => ⟨#[0]⟩
  | some (isClass, isInner, origin, nodes) =>
    ⟨#[UInt64.ofNat (decide isClass isInner origin nodes)]⟩

end ParserProofs.Runtime.ParcelizeEligibility
