/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//  NppSnippets - Code Snippets plugin for Notepad++                       //
//  Copyright (C) 2010-2011 Frank Fesevur                                  //
//  macOS port: NPPM_GETLANGUAGENAME/NPPM_GETLANGUAGEDESC take UTF-8       //
//  char* buffers on this host; convert into the WCHAR members.            //
//                                                                         //
//  This program is free software; you can redistribute it and/or modify   //
//  it under the terms of the GNU General Public License as published by   //
//  the Free Software Foundation; either version 2 of the License, or      //
//  (at your option) any later version.                                    //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////

#include <windows.h>
#include <stdio.h>
#include "NPP/PluginInterface.h"
#include "NppSnippets.h"
#include "Language.h"

/////////////////////////////////////////////////////////////////////////////
//

Language::Language(int langid)
{
	_LangID = langid;

	char utf8[1024];

	utf8[0] = 0;
	g_nppData._sendMessage(g_nppData._nppHandle, NPPM_GETLANGUAGENAME, langid, (LPARAM) utf8);
	ZeroMemory(_LangName, sizeof(_LangName));
	wcsncpy(_LangName, NppWFromUtf8(utf8).c_str(), MAX_PATH - 1);

	utf8[0] = 0;
	g_nppData._sendMessage(g_nppData._nppHandle, NPPM_GETLANGUAGEDESC, langid, (LPARAM) utf8);
	ZeroMemory(_LangDescr, sizeof(_LangDescr));
	wcsncpy(_LangDescr, NppWFromUtf8(utf8).c_str(), MAX_PATH - 1);
}

Language::Language(int langid, LPCWSTR langName, LPCWSTR langDescr)
{
	_LangID = langid;
	wcsncpy(_LangName, langName, MAX_PATH);
	wcsncpy(_LangDescr, langDescr, MAX_PATH);
}
