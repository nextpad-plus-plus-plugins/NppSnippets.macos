/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//  NppSnippets - Code Snippets plugin for Notepad++                       //
//  Copyright (C) 2010-2016 Frank Fesevur                                  //
//  macOS port: Andrew Letov, 2026. Shared declarations adapted to the     //
//  Nextpad++ macOS plugin interface (UTF-8 host strings, NppHandle).      //
//                                                                         //
//  This program is free software; you can redistribute it and/or modify   //
//  it under the terms of the GNU General Public License as published by   //
//  the Free Software Foundation; either version 2 of the License, or      //
//  (at your option) any later version.                                    //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////

#pragma once

#include <string>
#include <windows.h>
#include "NPP/PluginInterface.h"

extern NppHandle getCurrentScintilla();
extern LRESULT SendMsg(UINT Msg, WPARAM wParam = 0, LPARAM lParam = 0, int count = 1);
extern LRESULT SendNpp(UINT Msg, WPARAM wParam = 0, LPARAM lParam = 0);
extern void MsgBox(const WCHAR* msg);
extern void MsgBox(const char* msg);
extern bool MsgBoxYesNo(const WCHAR* msg);
extern std::wstring ConvertLineEnding(LPCWSTR from, int toLineEnding = -1);

extern "C" const char* getName(void);

extern struct NppData g_nppData;
extern enum LangType g_currentLang;
extern struct FuncItem g_funcItem[];
extern bool g_HasLangMsgs;

class Options;
extern Options *g_Options;
