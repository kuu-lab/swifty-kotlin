import CompilerJVMABI

// Decoded class metadata records retain their original Core reader names.
typealias JVMKotlinClassMetadata = CompilerJVMABI.JVMKotlinClassMetadata
typealias JVMKotlinFunctionInfo = CompilerJVMABI.JVMKotlinFunctionInfo
typealias JVMKotlinParameterInfo = CompilerJVMABI.JVMKotlinParameterInfo
typealias JVMKotlinPropertyInfo = CompilerJVMABI.JVMKotlinPropertyInfo
typealias JVMKotlinTypeAliasInfo = CompilerJVMABI.JVMKotlinTypeAliasInfo

// Package clients retain the original Core metadata names.
typealias JVMKotlinCallableTypeParameter = CompilerJVMABI.JVMKotlinCallableTypeParameter
typealias JVMKotlinSuspendFunction = CompilerJVMABI.JVMKotlinSuspendFunction
typealias JVMKotlinTopLevelProperty = CompilerJVMABI.JVMKotlinTopLevelProperty
typealias JVMKotlinFunction = CompilerJVMABI.JVMKotlinFunction
typealias JVMKotlinValueConstructor = CompilerJVMABI.JVMKotlinValueConstructor

// Keep both import CompilerCore and CompilerCore.<type> client spellings.
public typealias JVMConstant = CompilerJVMABI.JVMConstant
public typealias JVMKotlinType = CompilerJVMABI.JVMKotlinType
public typealias JVMKotlinTypeArgument = CompilerJVMABI.JVMKotlinTypeArgument
public typealias JVMTypeParameter = CompilerJVMABI.JVMTypeParameter
public typealias JVMAnnotation = CompilerJVMABI.JVMAnnotation
public typealias JVMAnnotationValue = CompilerJVMABI.JVMAnnotationValue
public typealias JVMFieldKey = CompilerJVMABI.JVMFieldKey
public typealias JVMField = CompilerJVMABI.JVMField
public typealias JVMRecordComponent = CompilerJVMABI.JVMRecordComponent
public typealias JVMEnclosingMethod = CompilerJVMABI.JVMEnclosingMethod
public typealias JVMMethodParameter = CompilerJVMABI.JVMMethodParameter
public typealias JVMForeignMethod = CompilerJVMABI.JVMForeignMethod

// Decoder/reader clients in this package retain their existing Core names.
typealias JVMKotlinClassProperty = CompilerJVMABI.JVMKotlinClassProperty
typealias JVMKotlinFieldProperty = CompilerJVMABI.JVMKotlinFieldProperty

// Raw classfile inventory retained under the existing package reader names.
typealias JVMClassInfo = CompilerJVMABI.JVMClassInfo
typealias JVMInnerClassInfo = CompilerJVMABI.JVMInnerClassInfo
typealias JVMForeignField = CompilerJVMABI.JVMForeignField
typealias JVMFieldConstant = CompilerJVMABI.JVMFieldConstant
