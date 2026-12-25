/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//  NppSnippets - Code Snippets plugin for Notepad++                       //
//  Copyright (C) 2010-2020 Frank Fesevur                                  //
//  macOS port: Andrew Letov, 2026 — plugin shell (NppSnippets.cpp port).  //
//                                                                         //
//  This program is free software; you can redistribute it and/or modify   //
//  it under the terms of the GNU General Public License as published by   //
//  the Free Software Foundation; either version 2 of the License, or      //
//  (at your option) any later version.                                    //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////

#import <Cocoa/Cocoa.h>

#include <windows.h>
#include <cassert>

#include "NPP/PluginInterface.h"
#include "NppSnippets.h"
#include "DlgConsole.h"
#include "SnippetsDialogs.h"
#include "Options.h"
#include "SnippetsDB.h"

static const char PLUGIN_NAME[] = "Snippets";
static const int nbFunc = 11;

NppData g_nppData;
LangType g_currentLang = L_TEXT;		// Current language of the N++ text window
FuncItem g_funcItem[nbFunc];
Options *g_Options = NULL;
bool g_HasLangMsgs = false;

/////////////////////////////////////////////////////////////////////////////
//

NPP_EXPORT void setInfo(struct NppData notpadPlusData)
{
	g_nppData = notpadPlusData;
}

/////////////////////////////////////////////////////////////////////////////
//

NPP_EXPORT const char* getName(void)
{
	return PLUGIN_NAME;
}

/////////////////////////////////////////////////////////////////////////////
//

NppHandle getCurrentScintilla()
{
	int current = -1;
	g_nppData._sendMessage(g_nppData._nppHandle, NPPM_GETCURRENTSCINTILLA, 0, (LPARAM)&current);
	return (current == 0) ? g_nppData._scintillaMainHandle : g_nppData._scintillaSecondHandle;
}

/////////////////////////////////////////////////////////////////////////////
// Send a simple message to the current Scintilla 'count' times and return
// the last result.

LRESULT SendMsg(UINT Msg, WPARAM wParam, LPARAM lParam, int count)
{
	LRESULT res = 0;
	for (int i = 0; i < count; i++)
		res = g_nppData._sendMessage(getCurrentScintilla(), Msg, wParam, lParam);
	return res;
}

LRESULT SendNpp(UINT Msg, WPARAM wParam, LPARAM lParam)
{
	return g_nppData._sendMessage(g_nppData._nppHandle, Msg, wParam, lParam);
}

/////////////////////////////////////////////////////////////////////////////
// VERY simple LF -> CRLF conversion

std::wstring ConvertLineEnding(LPCWSTR from, int toLineEnding)
{
	// Is there a string anyway?
	std::wstring to;
	if (from == NULL)
		return to;

	// Get the line ending of the current document
	if (toLineEnding < 0)
		toLineEnding = (int) SendMsg(SCI_GETEOLMODE);

	// Determine the new line ending
	std::wstring lineend = L"\r\n";
	switch (toLineEnding)
	{
		case SC_EOL_CRLF:
			lineend = L"\r\n";
			break;
		case SC_EOL_CR:
			lineend = L"\r";
			break;
		case SC_EOL_LF:
			lineend = L"\n";
			break;
	}

	// Iterate through the text we were given
	size_t len = wcslen(from);
	for (size_t i = 0; i < len; i++)
	{
		if (from[i] == '\r')
		{
			if (i + 1 < len)
			{
				// is the next a \n, skip it
				if (from[i + 1] == '\n')
					i++;

				// Add the new line ending
				to += lineend;
				continue;
			}
		}

		if (from[i] == '\n')
		{
			to += lineend;
			continue;
		}

		to += from[i];
	}

	return to;
}

/////////////////////////////////////////////////////////////////////////////
// Easy access to the MessageBox functions

void MsgBox(const char* msg)
{
	NSAlert *alert = [[NSAlert alloc] init];
	alert.messageText = @(PLUGIN_NAME);
	alert.informativeText = [NSString stringWithUTF8String:msg] ?: @"";
	[alert runModal];
}

void MsgBox(const WCHAR* msg)
{
	MsgBox(NppUtf8FromW(msg ? msg : L"").c_str());
}

bool MsgBoxYesNo(const WCHAR* msg)
{
	NSAlert *alert = [[NSAlert alloc] init];
	alert.messageText = @(PLUGIN_NAME);
	alert.informativeText = [NSString stringWithUTF8String:NppUtf8FromW(msg ? msg : L"").c_str()] ?: @"";
	[alert addButtonWithTitle:@"Yes"];
	[alert addButtonWithTitle:@"No"];
	return [alert runModal] == NSAlertFirstButtonReturn;
}

/////////////////////////////////////////////////////////////////////////////
// Open the on-line manual

static void OpenOnlineManual()
{
	[[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"https://nppsnippets.readthedocs.io"]];
}

/////////////////////////////////////////////////////////////////////////////
//

NPP_EXPORT FuncItem* getFuncsArray(int *nbF)
{
	int index = 0;

	// The most important menu entry
	g_funcItem[index]._pFunc = SnippetsConsole;
	strncpy(g_funcItem[index]._itemName, "Snippets", NPP_MENU_ITEM_SIZE - 1);
	g_funcItem[index]._init2Check = false;
	g_funcItem[index]._pShKey = NULL;
	index++;

	// Seperator
	g_funcItem[index]._pFunc = NULL;
	strncpy(g_funcItem[index]._itemName, "-SEPARATOR-", NPP_MENU_ITEM_SIZE - 1);
	g_funcItem[index]._init2Check = false;
	g_funcItem[index]._pShKey = NULL;
	index++;

	// Focus the items in the snippets panel
	g_funcItem[index]._pFunc = FocusLibraryCombo;
	strncpy(g_funcItem[index]._itemName, "Focus List of Libraries", NPP_MENU_ITEM_SIZE - 1);
	g_funcItem[index]._init2Check = false;
	g_funcItem[index]._pShKey = NULL;
	index++;

	g_funcItem[index]._pFunc = FocusFilterSnippets;
	strncpy(g_funcItem[index]._itemName, "Focus Filter Snippets", NPP_MENU_ITEM_SIZE - 1);
	g_funcItem[index]._init2Check = false;
	g_funcItem[index]._pShKey = NULL;
	index++;

	g_funcItem[index]._pFunc = FocusSnippetsList;
	strncpy(g_funcItem[index]._itemName, "Focus List of Snippets", NPP_MENU_ITEM_SIZE - 1);
	g_funcItem[index]._init2Check = false;
	g_funcItem[index]._pShKey = NULL;
	index++;

	// Seperator
	g_funcItem[index]._pFunc = NULL;
	strncpy(g_funcItem[index]._itemName, "-SEPARATOR-", NPP_MENU_ITEM_SIZE - 1);
	g_funcItem[index]._init2Check = false;
	g_funcItem[index]._pShKey = NULL;
	index++;

	// Open Options dialog
	g_funcItem[index]._pFunc = ShowOptionsDlg;
	strncpy(g_funcItem[index]._itemName, "Options...", NPP_MENU_ITEM_SIZE - 1);
	g_funcItem[index]._init2Check = false;
	g_funcItem[index]._pShKey = NULL;
	index++;

	// Seperator
	g_funcItem[index]._pFunc = NULL;
	strncpy(g_funcItem[index]._itemName, "-SEPARATOR-", NPP_MENU_ITEM_SIZE - 1);
	g_funcItem[index]._init2Check = false;
	g_funcItem[index]._pShKey = NULL;
	index++;

	// Open Online Manual
	g_funcItem[index]._pFunc = OpenOnlineManual;
	strncpy(g_funcItem[index]._itemName, "Open Online Manual", NPP_MENU_ITEM_SIZE - 1);
	g_funcItem[index]._init2Check = false;
	g_funcItem[index]._pShKey = NULL;
	index++;

	// Seperator
	g_funcItem[index]._pFunc = NULL;
	strncpy(g_funcItem[index]._itemName, "-SEPARATOR-", NPP_MENU_ITEM_SIZE - 1);
	g_funcItem[index]._init2Check = false;
	g_funcItem[index]._pShKey = NULL;
	index++;

	// Show About Dialog
	g_funcItem[index]._pFunc = ShowAboutDlg;
	strncpy(g_funcItem[index]._itemName, "About...", NPP_MENU_ITEM_SIZE - 1);
	g_funcItem[index]._init2Check = false;
	g_funcItem[index]._pShKey = NULL;
	index++;
	assert(index == nbFunc);

	*nbF = nbFunc;
	return g_funcItem;
}

/////////////////////////////////////////////////////////////////////////////
//

NPP_EXPORT void beNotified(SCNotification* notifyCode)
{
	if (notifyCode == NULL)
		return;

	switch (notifyCode->nmhdr.code)
	{
		case NPPN_READY:
		{
			// This host fires NPPN_READY before NPPN_TBMODIFICATION (Windows
			// is the other way round), so the options may not exist yet.
			if (g_Options == NULL)
				g_Options = new Options(L"NppSnippets.ini");

			// Initialize the database
			g_db = new SnippetsDB();

			// Capability probe replacing the Windows version check (never
			// NPPM_GETNPPVERSION here): hosts with language queries answer
			// NPPM_GETLANGUAGENAME for L_TEXT with a non-zero length.
			char langName[1024];
			langName[0] = 0;
			g_HasLangMsgs = SendNpp(NPPM_GETLANGUAGENAME, L_TEXT, (LPARAM) langName) > 0;

			if (g_Options->GetShowConsoleDlg())
				SnippetsConsole();
			break;
		}

		case NPPN_SHUTDOWN:
		{
			SnippetsShutdown();

			// Writes the options back to the ini (Options destructor)
			delete g_Options;
			g_Options = NULL;

			delete g_db;
			g_db = NULL;
			break;
		}

		case NPPN_TBMODIFICATION:
		{
			// First initialize the options
			if (g_Options == NULL)
				g_Options = new Options(L"NppSnippets.ini");

			// Do we need to load the toolbar icon?
			if (g_Options->GetToolbarIcon())
				SendNpp(NPPM_ADDTOOLBARICON_FORDARKMODE, (WPARAM) g_funcItem[0]._cmdID, (LPARAM) "snippets.png");
			break;
		}

		case NPPN_LANGCHANGED:
		case NPPN_BUFFERACTIVATED:
		{
			SnippetsBufferActivated();

			int lang = 0;
			SendNpp(NPPM_GETCURRENTLANGTYPE, 0, (LPARAM) &lang);
			if (g_currentLang != (LangType) lang)
			{
				g_currentLang = (LangType) lang;
				UpdateSnippetsList();
			}
			break;
		}

		case NPPN_WORDSTYLESUPDATED:
		{
			InvalidateListbox();
			break;
		}
	}
}

/////////////////////////////////////////////////////////////////////////////
//

NPP_EXPORT intptr_t messageProc(uint32_t uMsg, uintptr_t wParam, intptr_t lParam)
{
	UNREFERENCED_PARAMETER(uMsg);
	UNREFERENCED_PARAMETER(wParam);
	UNREFERENCED_PARAMETER(lParam);
	return TRUE;
}
