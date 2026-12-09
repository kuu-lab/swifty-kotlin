set_option warningAsError true

namespace ParserProofs.AndroidXMLSerialization

def utf8 (text : String) : List UInt8 := text.toUTF8.data.toList

abbrev XMLAttribute := List UInt8 × List UInt8

inductive XMLEvent where
  | start (depth : Nat) (name : List UInt8) (attributes : List XMLAttribute)
      (text : List UInt8) (childCount : Nat)
  | end (depth : Nat) (name : List UInt8)
  deriving Repr, BEq, DecidableEq

def escapeBytes : List UInt8 → List UInt8
  | [] => []
  | byte :: rest =>
    let escaped :=
      if byte == 38 then utf8 "&amp;"
      else if byte == 60 then utf8 "&lt;"
      else if byte == 62 then utf8 "&gt;"
      else if byte == 34 then utf8 "&quot;"
      else [byte]
    escaped ++ escapeBytes rest

def isXMLWhitespace (char : Char) : Bool :=
  let value := char.toNat
  (value >= 9 && value <= 13) || value == 32 || value == 133 || value == 160 ||
    value == 5760 || (value >= 8192 && value <= 8202) || value == 8232 ||
    value == 8233 || value == 8239 || value == 8287 || value == 12288 || value == 8203

def trimChars (chars : List Char) : List Char :=
  let withoutLeading := chars.dropWhile isXMLWhitespace
  (withoutLeading.reverse.dropWhile isXMLWhitespace).reverse

def trimUTF8 (bytes : List UInt8) : List UInt8 :=
  match String.fromUTF8? bytes.toByteArray with
  | some text => (trimChars text.toList).asString.toUTF8.data.toList
  | none => bytes

def indentBytes (depth : Nat) : List UInt8 :=
  List.replicate (depth * 4) 32

def attributeBytes (attributes : List XMLAttribute) : List UInt8 :=
  attributes.flatMap fun pair =>
    [32] ++ pair.1 ++ [61, 34] ++ escapeBytes pair.2 ++ [34]

def closeBytes (name : List UInt8) : List UInt8 :=
  utf8 "</" ++ name ++ utf8 ">\n"


def eventBytes : XMLEvent → List UInt8
  | .start depth name attributes text childCount =>
    let trimmed := trimUTF8 text
    indentBytes depth ++ [60] ++ name ++ attributeBytes attributes ++
      if childCount == 0 && trimmed == [] then
        utf8 " />\n"
      else
        [62] ++ escapeBytes trimmed ++
          if childCount == 0 then
            closeBytes name
          else
            [10]
  | .end depth name => indentBytes depth ++ closeBytes name

def documentPrefix : List UInt8 :=
  utf8 "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"

def serializeEvents (events : List XMLEvent) : List UInt8 :=
  documentPrefix ++ events.flatMap eventBytes

def textEvent (text : String) (childCount : Nat := 0) : XMLEvent :=
  .start 0 (utf8 "root") [] (utf8 text) childCount

theorem escaping_specials_double_escape_and_non_ascii_instance :
    escapeBytes (utf8 "&amp;< >\" é🙂") = utf8 "&amp;amp;&lt; &gt;&quot; é🙂" := by native_decide

theorem trimmed_text_and_self_closing_instance :
    serializeEvents [textEvent "  a & b\n"] =
      utf8 "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<root>a &amp; b</root>\n" ∧
    serializeEvents [textEvent " \n"] =
      utf8 "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<root />\n" := by native_decide

theorem unicode_whitespace_trim_instance :
    trimChars "\u00a0\u2007\u200b\u2028x\u3000\u00a0\u200b".toList = "x".toList := by native_decide

theorem attribute_order_and_cdata_like_text_instance :
    serializeEvents [
      .start 0 (utf8 "root") [(utf8 "z", utf8 "&"), (utf8 "a", utf8 "<![CDATA[x]]>")]
        (utf8 "<![CDATA[y]]>") 0
    ] = utf8 "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<root z=\"&amp;\" a=\"&lt;![CDATA[x]]&gt;\">&lt;![CDATA[y]]&gt;</root>\n" := by
  native_decide

theorem nested_indentation_instance :
    serializeEvents [
      .start 0 (utf8 "root") [] (utf8 "") 1,
      .start 1 (utf8 "child") [] (utf8 "x") 0,
      .end 0 (utf8 "root")
    ] = utf8 "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<root>\n    <child>x</child>\n</root>\n" := by
  native_decide

end ParserProofs.AndroidXMLSerialization
