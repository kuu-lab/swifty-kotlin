import CompilerSyntaxModel

// Internal JVM spelling policy is shared independently of the program builder.
typealias JVMPortableIdentifier = CompilerSyntaxModel.JVMPortableIdentifier

// Keep import CompilerCore and CompilerCore.<type> source spellings valid.
public typealias RawInt32ID = CompilerSyntaxModel.RawInt32ID
public typealias TokenID = CompilerSyntaxModel.TokenID
public typealias NodeID = CompilerSyntaxModel.NodeID
public typealias DeclID = CompilerSyntaxModel.DeclID
public typealias FileID = CompilerSyntaxModel.FileID
public typealias SourceLocation = CompilerSyntaxModel.SourceLocation
public typealias SourceRange = CompilerSyntaxModel.SourceRange
public typealias LineColumn = CompilerSyntaxModel.LineColumn
public typealias InternedString = CompilerSyntaxModel.InternedString
public typealias Keyword = CompilerSyntaxModel.Keyword
public typealias SoftKeyword = CompilerSyntaxModel.SoftKeyword
public typealias Symbol = CompilerSyntaxModel.Symbol
public typealias TriviaPiece = CompilerSyntaxModel.TriviaPiece
public typealias TokenKind = CompilerSyntaxModel.TokenKind
public typealias Token = CompilerSyntaxModel.Token
public typealias PrimitiveType = CompilerSyntaxModel.PrimitiveType
