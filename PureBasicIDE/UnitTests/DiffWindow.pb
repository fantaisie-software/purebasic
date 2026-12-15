; --------------------------------------------------------------------------------------------
;  Copyright (c) Fantaisie Software. All rights reserved.
;  Dual licensed under the GPL and Fantaisie Software licenses.
;  See LICENSE and LICENSE-FANTAISIE in the project root for license information.
; --------------------------------------------------------------------------------------------

; Tests of the diff window (DiffWindow.pb), without opening it

PureUnitOptions(MainCode, ThreadOnly)
XIncludeFile "TestEnvironment.pbi"

; The buffers given to SetDiffBuffer() belong to the diff window, which has to free them
ProcedureUnit DiffWindow_SetDiffBuffer()
  Protected *Left = AllocateMemory(8), *Right = AllocateMemory(8)
  PokeA(*Right, $EF): PokeA(*Right+1, $BB): PokeA(*Right+2, $BF) ; UTF-8 BOM
  
  SetDiffBuffer(#True, *Left, 4, "left", #False)
  SetDiffBuffer(#False, *Right, 4, "right", #False)
  
  Assert(*DiffA_Buffer = *Left, "kept to be freed")
  Assert(*DiffA_Start = *Left)
  Assert(*DiffB_Buffer = *Right, "the buffer to free includes the BOM")
  Assert(*DiffB_Start = *Right + 3)
  Assert(DiffB_Size = 1)
  
  SetDiffBuffer(#True, 0, 0, "", #False) ; frees the previous buffers
  SetDiffBuffer(#False, 0, 0, "", #False)
  Assert(*DiffA_Buffer = 0 And *DiffB_Buffer = 0)
EndProcedureUnit
