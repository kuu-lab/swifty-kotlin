namespace ParserProofs.CLIArguments

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def readU64 (bytes : List UInt8) (pos : Nat) : Nat :=
  (List.range 8).foldl (fun acc index =>
    acc + (bytes.getD (pos + index) 0).toNat * 256 ^ index) 0

def writeU64 (value : Nat) : List UInt8 :=
  (List.range 8).map fun index => UInt8.ofNat ((value / 256 ^ index) % 256)

def slice (bytes : List UInt8) (start count : Nat) : List UInt8 :=
  (bytes.drop start).take count

def appendU64 (bytes : List UInt8) (value : Nat) : List UInt8 :=
  bytes ++ writeU64 value

def appendFrame (bytes payload : List UInt8) : List UInt8 :=
  appendU64 bytes payload.length ++ payload

/-- An argument count followed by length-prefixed UTF-8 arguments. -/
private def parseFrames (bytes : List UInt8) (acc : List (List UInt8)) :
    Nat → Option (List (List UInt8))
  | 0 => if bytes.isEmpty then some acc.reverse else none
  | remaining + 1 =>
    let header := bytes.take 8
    if header.length != 8 then none else
      let length := readU64 header 0
      let contents := bytes.drop 8
      let argument := contents.take length
      if argument.length != length then none else
        parseFrames (contents.drop length) (argument :: acc) remaining

def parseInput (bytes : List UInt8) : Option (List (List UInt8)) :=
  let header := bytes.take 8
  if header.length != 8 then none else
    parseFrames (bytes.drop 8) [] (readU64 header 0)

def encodeInput (flags : List (List UInt8)) : List UInt8 :=
  flags.foldl (fun acc flag => appendFrame acc flag) (writeU64 flags.length)

end ParserProofs.CLIArguments
