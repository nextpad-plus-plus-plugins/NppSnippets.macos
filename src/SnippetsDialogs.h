/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//  NppSnippets - Code Snippets plugin for Notepad++                       //
//  Copyright (C) 2010-2021 Frank Fesevur                                  //
//  macOS port: the five modal dialogs (edit snippet / edit library /      //
//  edit languages / import library / options) and the About box.          //
//                                                                         //
//  This program is free software; you can redistribute it and/or modify   //
//  it under the terms of the GNU General Public License as published by   //
//  the Free Software Foundation; either version 2 of the License, or      //
//  (at your option) any later version.                                    //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////

#pragma once

#include <windows.h>

class Snippet;
class Library;

bool ShowEditSnippetDlg(Snippet* pSnippet);
bool ShowEditLibraryDlg(Library* pLibrary);
bool ShowEditLanguagesDlg(Library* pLibrary);
bool ImportLibraryDlg(LPCWSTR databaseFile);
void ShowOptionsDlg();
void ShowAboutDlg();
