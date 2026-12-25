/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//  NppSnippets - Code Snippets plugin for Notepad++                       //
//  Copyright (C) 2010-2011 Frank Fesevur                                  //
//  macOS port: docked panel (DlgConsole) interface.                       //
//                                                                         //
//  This program is free software; you can redistribute it and/or modify   //
//  it under the terms of the GNU General Public License as published by   //
//  the Free Software Foundation; either version 2 of the License, or      //
//  (at your option) any later version.                                    //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////

#pragma once

void SnippetsConsole();
void FocusSnippetsList();
void FocusLibraryCombo();
void FocusFilterSnippets();
void UpdateSnippetsList();
void InvalidateListbox();

// macOS-side lifecycle hooks called from the plugin shell.
void SnippetsBufferActivated();
void SnippetsShutdown();
