XIncludeFile "common.pbi"

Import "lz32.lib"
       Api(CopyLZFile, .l(arg1, arg2), 8)
  AnsiWide(GetExpandedName, (arg1, arg2), 8)
       Api(LZClose, (arg1), 4)
       Api(LZCopy, .l(arg1, arg2), 8)
       Api(LZDone, (), 0)
       Api(LZInit, .l(arg1), 4)
  AnsiWide(LZOpenFile, .l(arg1, arg2, arg3), 12)
       Api(LZRead, .l(arg1, arg2, arg3), 12)
       Api(LZSeek, .l(arg1, arg2, arg3), 12)
       Api(LZStart, .l(), 0)
EndImport
