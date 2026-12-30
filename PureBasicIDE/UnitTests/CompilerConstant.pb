; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the custom constants of the compiler options (CompilerInterface.pb)

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; #TEST = "123" was an integer
; https://www.purebasic.fr/english/viewtopic.php?t=87302
ProcedureUnit CompilerConstant_Quotes()
  CompilerIf Not #SpiderBasic
    AssertString(Compiler_ConstantValue(~" \"123\"", 660), ~"\"123\"", "quoted number")
    AssertString(Compiler_ConstantValue(~"\"-1.5\"", 660), ~"\"-1.5\"")
  CompilerEndIf
  
  AssertString(Compiler_ConstantValue(~"\"123\"", 650), "123", "older compiler")
  AssertString(Compiler_ConstantValue(~"\"text\"", 660), "text")
  AssertString(Compiler_ConstantValue(~"\"1.2.3\"", 660), "1.2.3")
  AssertString(Compiler_ConstantValue("123", 660), "123")
  AssertString(Compiler_ConstantValue(~"\"\"", 660), "")
EndProcedureUnit

; The version info values are texts: their quotes are kept, and a number is a string
ProcedureUnit CompilerConstant_VersionInfo()
  CompilerIf Not #SpiderBasic
    AssertString(Compiler_QuoteConstant("Foo", 660), ~"\"Foo\"")
    AssertString(Compiler_QuoteConstant(~"\"Foo\"", 660), ~"\"\"\"Foo\"\"\"", "quotes are doubled")
    AssertString(Compiler_QuoteConstant("1.0", 660), ~"\"1.0\"")
    AssertString(Compiler_QuoteConstant("", 660), ~"\"\"")
  CompilerEndIf
  
  AssertString(Compiler_QuoteConstant(~"\"Foo\"", 650), ~"\"Foo\"", "older compiler")
EndProcedureUnit
