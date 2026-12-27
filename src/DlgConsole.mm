/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//  NppSnippets - Code Snippets plugin for Notepad++                       //
//  Copyright (C) 2010-2020 Frank Fesevur                                  //
//  macOS port: Andrew Letov, 2026 — DlgConsole.cpp ported to AppKit.      //
//  Library combo -> NSPopUpButton, filter -> NSTextField, snippet list    //
//  -> NSTableView; the Win32 context menus become NSMenus on right-click. //
//                                                                         //
//  This program is free software; you can redistribute it and/or modify   //
//  it under the terms of the GNU General Public License as published by   //
//  the Free Software Foundation; either version 2 of the License, or      //
//  (at your option) any later version.                                    //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////

#import <Cocoa/Cocoa.h>

#include <windows.h>
#include <functional>
#include <string>
#include <vector>

#include "NPP/PluginInterface.h"
#include "NppSnippets.h"
#include "Library.h"
#include "Snippets.h"
#include "DlgConsole.h"
#include "SnippetsDialogs.h"
#include "Options.h"
#include "NppOptions.h"

#include <dlfcn.h>

/////////////////////////////////////////////////////////////////////////////
// List zoom (Cmd+/Cmd-/Cmd0): size persisted in NppSnippets.ini [Mac].

class SnpMacPrefs : public NppOptions
{
public:
	int  GetListFontSize() noexcept { return GetInt(L"Mac", L"ListFontSize", 0); }
	void SetListFontSize(int v) noexcept { WriteInt(L"Mac", L"ListFontSize", v); }
};

static const CGFloat SNP_LIST_FONT_DEFAULT = 13;
static CGFloat s_listFontSize = 0;   // 0 = not loaded yet

static CGFloat snpListFontSize()
{
	if (s_listFontSize <= 0)
	{
		SnpMacPrefs prefs;
		int saved = prefs.GetListFontSize();
		s_listFontSize = (saved >= 9 && saved <= 28) ? saved : SNP_LIST_FONT_DEFAULT;
	}
	return s_listFontSize;
}

static void snpApplyListZoom(NSTableView *table)
{
	table.rowHeight = snpListFontSize() + 6;
	[table reloadData];
}

static void snpZoomList(NSTableView *table, int delta)
{
	CGFloat size = (delta == 0) ? SNP_LIST_FONT_DEFAULT : snpListFontSize() + delta;
	size = MAX(9, MIN(28, size));
	if (size == s_listFontSize && delta != 0)
		return;
	s_listFontSize = size;
	SnpMacPrefs prefs;
	prefs.SetListFontSize((int)size);
	snpApplyListZoom(table);
}

@class SnpPanelController;

/////////////////////////////////////////////////////////////////////////////
// Various static variables (DlgConsole.cpp parity)

static SnpPanelController *s_panel = nil;       // The panel controller
static uintptr_t s_panelHandle = 0;             // NPPM_DMM_REGISTERPANEL handle
static bool s_bConsoleInitialized = false;      // Is the console initialized?
static bool s_bConsoleVisible = false;          // Is the console visible?
static Library* s_curLibrary = NULL;            // The currently selected lib
static int s_curLang = -1;                      // The "LangType" of the currently selected lib
static std::vector<Library*> s_libs;            // Combo item data
static std::vector<Snippet*> s_snips;           // List item data
static std::function<void()> s_pendingInsert;   // Deferred insert for a new document

/////////////////////////////////////////////////////////////////////////////
// AppKit plumbing

@interface SnpRootView : NSView
@end

@interface SnpTableView : NSTableView
@end

@interface SnpPopUpButton : NSPopUpButton
@end

@interface SnpPanelController : NSObject <NSTableViewDataSource, NSTableViewDelegate,
                                          NSTextFieldDelegate, NSMenuItemValidation>
@property(strong) SnpRootView *root;
@property(strong) SnpPopUpButton *combo;
@property(strong) NSTextField *filter;
@property(strong) NSScrollView *scroll;
@property(strong) SnpTableView *table;
@property(strong) NSMenu *snippetMenu;
@property(strong) NSMenu *libraryMenu;
@property(strong) NSColor *listFore;
@end

/////////////////////////////////////////////////////////////////////////////
// Forward declarations of the ported handlers

static void OnSnippetInsert();
static void OnSnippetAdd();
static void OnSnippetEdit();
static void OnSnippetDelete();
static void OnSnippetDuplicate();
static void OnSnippetAddClipboard();
static void OnSnippetAddSelection();
static void OnSnippetMoveUp();
static void OnSnippetMoveDown();
static void OnLibraryNew();
static void OnLibraryEdit();
static void OnLibraryDelete();
static void OnLibraryLanguages();
static void OnLibraryImport();
static void OnLibraryExport();
static void OnSelChange_Combo();
static void OnChange_Filter();
static void ApplyListboxTheme();

/////////////////////////////////////////////////////////////////////////////
//

static bool AddLibsToCombo(int lang)
{
	// First get the last used library for this language
	int lastUsed = -1;
	SqliteStatement stmt(g_db, "SELECT LibraryID FROM LangLastUsed WHERE Lang = @langid");
	stmt.Bind("@langid", lang);
	if (stmt.GetNextRecord())
		lastUsed = stmt.GetIntColumn("LibraryID");
	stmt.Finalize();

	// Get all the libraries for this language
	stmt.Prepare("SELECT Library.*, LibraryLang.Lang FROM Library INNER JOIN LibraryLang ON Library.LibraryID = LibraryLang.LibraryID WHERE (LibraryLang.Lang = @langid OR LibraryLang.Lang = -2) ORDER BY Library.Name");
	stmt.Bind("@langid", lang);

	// Go through the rows
	int colLang = stmt.GetColumnCount() - 1;
	bool first = true;
	bool firstLanguage = false;
	bool selectedUsersChoice = false;		// Did the user select a library?
	while (stmt.GetNextRecord())
	{
		// Store the library data
		Library* lib = new Library(&stmt);

		// Add the item to the combo (through the menu: NSPopUpButton's
		// addItemWithTitle silently drops duplicate titles)
		NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle:
			[NSString stringWithUTF8String:NppUtf8FromW(lib->WGetName() ? lib->WGetName() : L"").c_str()] ?: @""
			action:nil keyEquivalent:@""];
		[s_panel.combo.menu addItem:mi];
		s_libs.push_back(lib);
		long item = (long)s_libs.size() - 1;

		// Determine if we need to select this library?
		bool selectThisLib = first;

		// Did we run into the user selected library already?
		if (!selectedUsersChoice)
		{
			if (lib->GetLibraryID() == lastUsed)
			{
				selectedUsersChoice = true;
				selectThisLib = true;
			}
			else
			{
				if (!firstLanguage)
				{
					int libLang = stmt.GetIntColumn(colLang);
					if (libLang >= 0)
					{
						firstLanguage = true;
						selectThisLib = true;
					}
				}
			}
		}

		// Need to select this library?
		if (selectThisLib)
		{
			[s_panel.combo selectItemAtIndex:item];
			s_curLibrary = lib;
		}
		first = false;
	}
	stmt.Finalize();

	return !first;
}

/////////////////////////////////////////////////////////////////////////////
//

static bool AddComboItems()
{
	// Add the Libraries to the Combobox for the documents language
	if (AddLibsToCombo(g_currentLang))
	{
		s_curLang = g_currentLang;
		return true;
	}

	// If no library is found for this language, try for the generic language
	if (AddLibsToCombo(-1))
	{
		s_curLang = -1;
		return true;
	}

	// Not even a generic library found in the database
	s_curLang = -1;
	return false;
}

/////////////////////////////////////////////////////////////////////////////
//

static std::wstring GetFilterText()
{
	return NppWFromUtf8(s_panel.filter.stringValue.UTF8String ?: "");
}

static bool AddListItems()
{
	if (s_curLibrary == NULL)
		return false;

	// Create the proper SQL-statement
	std::string sql = "SELECT * FROM Snippets WHERE LibraryID = @libid ";

	// Need to add the filter?
	std::wstring filter = GetFilterText();
	if (filter.length() >= 0)
		sql += "AND Name LIKE @filter ";

	// Order the list properly
	sql += std::string("ORDER BY ") + (s_curLibrary->GetSortAlphabetic() ? "Name,Sort" : "Sort,Name");

	// Prepare this statement
	SqliteStatement stmt(g_db, sql.c_str());

	// Bind the language-id to the statement
	stmt.Bind("@libid", s_curLibrary->GetLibraryID());

	// Bind the filter
	std::wstring s = std::wstring(L"%") + filter + std::wstring(L"%");
	stmt.Bind("@filter", s.c_str());

	// Go through the rows
	while (stmt.GetNextRecord())
	{
		// Get the snippet from the database and put it in the list
		Snippet* snip = new Snippet(&stmt);
		s_snips.push_back(snip);
	}
	stmt.Finalize();

	[s_panel.table reloadData];
	return true;
}

/////////////////////////////////////////////////////////////////////////////
//

static void ClearComboItems()
{
	for (Library* lib : s_libs)
		delete lib;
	s_libs.clear();
	s_curLibrary = NULL;

	[s_panel.combo.menu removeAllItems];

	// And empty the filter
	s_panel.filter.stringValue = @"";
}

/////////////////////////////////////////////////////////////////////////////
//

static void ClearListItems()
{
	for (Snippet* snip : s_snips)
		delete snip;
	s_snips.clear();
	[s_panel.table reloadData];
}

/////////////////////////////////////////////////////////////////////////////
//

void UpdateSnippetsList()
{
	if (!s_bConsoleVisible)
		return;

	ClearComboItems();
	ClearListItems();

	g_db->Open();
	AddComboItems();
	AddListItems();
	g_db->Close();
}

/////////////////////////////////////////////////////////////////////////////
// Get or construct the filename for the database. On macOS the lookup
// order is: the user-set path from the Options, then the plugins-config
// dir, then first-run: copy resources/Template.sqlite from the plugin's
// own folder into the config dir.

static std::wstring ConfigDirDBFile()
{
	char cfg[MAX_PATH];
	cfg[0] = 0;
	SendNpp(NPPM_GETPLUGINSCONFIGDIR, MAX_PATH, (LPARAM) cfg);
	std::wstring dbFile = NppWFromUtf8(cfg);
	dbFile += L"/NppSnippets.sqlite";
	return dbFile;
}

static std::wstring PluginTemplateFile()
{
	// The folder this dylib was loaded from holds resources/Template.sqlite.
	Dl_info info{};
	if (dladdr((const void *) &SnippetsConsole, &info) && info.dli_fname)
	{
		NSString *dir = [[NSString stringWithUTF8String:info.dli_fname]
		                 stringByDeletingLastPathComponent];
		NSString *tpl = [dir stringByAppendingPathComponent:@"resources/Template.sqlite"];
		return NppWFromUtf8(tpl.UTF8String);
	}
	return L"";
}

static bool GetDatabaseFile()
{
	// First see if there is a user-defined path for the database
	if (PathFileExists(g_Options->GetDBFile().c_str()))
	{
		g_db->SetFilename(g_Options->GetDBFile().c_str());
		return true;
	}

	// Then try in the plugins-config dir. Best place to put the database!!!
	std::wstring dbFile = ConfigDirDBFile();
	if (PathFileExists(dbFile.c_str()))
	{
		g_db->SetFilename(dbFile.c_str());
		return true;
	}

	// Fresh installation: copy the template database next to the dylib into
	// the config dir.
	std::wstring tpl = PluginTemplateFile();
	if (PathFileExists(tpl.c_str()))
	{
		if (CopyFile(tpl.c_str(), dbFile.c_str(), TRUE))
		{
			g_db->SetFilename(dbFile.c_str());
			return true;
		}
	}

	// Still not found
	return false;
}

/////////////////////////////////////////////////////////////////////////////
// Set the focus back on the edit window

static void SetFocusOnEditor()
{
	// Host 1.1.5+; earlier hosts return 0 and keep focus where it is.
	SendNpp(NPPM_FOCUSEDITOR);
}

/////////////////////////////////////////////////////////////////////////////
// Start a new document

static void StartNewDocumentLang(LangType lang)
{
	// Set the language for the new document (host 1.1.5+; a 1.1.4 host
	// returns 0 and the new document keeps the default language)
	if (lang != L_EXTERNAL)
		SendNpp(NPPM_SETCURRENTLANGTYPE, 0, lang);

	// Put the focus on the editor
	SetFocusOnEditor();
}

/////////////////////////////////////////////////////////////////////////////
// Indent the lines where the new snippet has just been inserted

static void IndentSnippet(int firstLine, int lastLine)
{
	// If there was only one line insert, nothing to do
	if (firstLine == lastLine)
		return;

	// If disabled, nothing to do
	if (!g_Options->GetIndentSnippet())
		return;

	// Get the tab width
	const int tabWidth = (int) SendMsg(SCI_GETTABWIDTH);

	// Go through the lines
	for (int line = firstLine; line <= lastLine; line++)
	{
		// Are we inside a folding block?
		const int foldParent = (int) SendMsg(SCI_GETFOLDPARENT, line);
		if (foldParent < 0)
			continue;

		// What is the folding level of this block?
		const int parentIndent = (int) SendMsg(SCI_GETLINEINDENTATION, foldParent);
		const int lastChild = (int) SendMsg(SCI_GETLASTCHILD, foldParent, -1);

		if (foldParent == 0)
		{
			SendMsg(SCI_SETLINEINDENTATION, line, 0);
		}
		else if (line == lastChild)
		{
			SendMsg(SCI_SETLINEINDENTATION, line, parentIndent);
		}
		else
		{
			SendMsg(SCI_SETLINEINDENTATION, line, parentIndent + tabWidth);
		}
	}
}

/////////////////////////////////////////////////////////////////////////////
// Convert a wide Unicode string to an UTF8 string

static std::string utf8_encode(const std::wstring &wstr)
{
	return NppUtf8FromW(wstr);
}

/////////////////////////////////////////////////////////////////////////////
// Insert the snippet into the text in the Scintilla window — the part that
// runs with the destination document active.

static void InsertSnippetBody(const Snippet &snip)
{
	// Start an undo action, to make sure this insert is one action to undo
	SendMsg(SCI_BEGINUNDOACTION);

	// Get the text in current selection
	const int selsize = (int) SendMsg(SCI_GETSELECTIONEND) - (int) SendMsg(SCI_GETSELECTIONSTART);
	char* pszText = NULL;
	if (selsize != 0)
	{
		pszText = new char[selsize + 2];
		if (pszText == NULL)
			return;
		SendMsg(SCI_GETSELTEXT, 0, (LPARAM) pszText);
	}

	// Insert the first part of the snippet
	Snippet &snipRef = const_cast<Snippet &>(snip);
	std::wstring wstr = ConvertLineEnding(snipRef.WGetBeforeSelection());
	std::string strTo = utf8_encode(wstr);
	SendMsg(SCI_REPLACESEL, 0, (LPARAM) strTo.c_str());

	const int beforeSel = (int) SendMsg(SCI_GETCURRENTPOS);
	const int beforeSelLine = (int) SendMsg(SCI_LINEFROMPOSITION, beforeSel);

	// Put back the selection (if any)
	if (pszText != NULL)
	{
		if (!snipRef.GetReplaceSelection())
			SendMsg(SCI_REPLACESEL, 0, (LPARAM) pszText);
		delete [] pszText;
	}

	const int afterSel = (int) SendMsg(SCI_GETCURRENTPOS);

	// Is there a select part of the snippet to add?
	if (snipRef.WGetAfterSelection() != NULL)
	{
		const size_t len = wcslen(snipRef.WGetAfterSelection());
		if (len > 0)
		{
			wstr = ConvertLineEnding(snipRef.WGetAfterSelection());
			strTo = utf8_encode(wstr);
			SendMsg(SCI_REPLACESEL, 0, (LPARAM) strTo.c_str());
		}
	}

	// Get the position and line number after fully inserting the snippet
	const int position = (int) SendMsg(SCI_GETCURRENTPOS);
	const int afterInsertLine = (int) SendMsg(SCI_LINEFROMPOSITION, position);

	// Restore the cursor position and selection
	SendMsg(SCI_SETANCHOR, beforeSel);
	SendMsg(SCI_SETCURRENTPOS, afterSel);

	// Try to indent the inserted snippet
	IndentSnippet(beforeSelLine, afterInsertLine);

	// End the undo action
	SendMsg(SCI_ENDUNDOACTION);

	// Put the focus back on the edit window
	SetFocusOnEditor();
}

/////////////////////////////////////////////////////////////////////////////
// Insert the snippet (selected from the context menu item) into the text.
// Double clicking gets redirected to here as well.

static Snippet* SelectedSnippet()
{
	NSInteger row = s_panel.table.selectedRow;
	if (row < 0 || row >= (NSInteger)s_snips.size())
		return NULL;
	return s_snips[(size_t)row];
}

static void OnSnippetInsert()
{
	Snippet* pSnip = SelectedSnippet();
	if (pSnip == NULL)
		return;

	// Work on a copy, like the Windows build (the list may refresh under us)
	Snippet snipCopy = *pSnip;

	// Do we need to start a new document?
	if (snipCopy.GetNewDocument())
	{
		LangType lang = snipCopy.GetNewDocumentLang();

		// Start a new document, if the current document is not empty
		if (SendMsg(SCI_GETLENGTH) > 0)
		{
			SendNpp(NPPM_MENUCOMMAND, 0, IDM_FILE_NEW);

			if (SendMsg(SCI_GETLENGTH) > 0)
			{
				// The new tab has not activated yet — finish the insert when
				// its NPPN_BUFFERACTIVATED arrives.
				Snippet pending = snipCopy;
				s_pendingInsert = [pending, lang]() {
					StartNewDocumentLang(lang);
					InsertSnippetBody(pending);
				};
				return;
			}
		}
		StartNewDocumentLang(lang);
	}

	InsertSnippetBody(snipCopy);
}

void SnippetsBufferActivated()
{
	if (s_pendingInsert)
	{
		std::function<void()> run;
		run.swap(s_pendingInsert);
		run();
	}
}

/////////////////////////////////////////////////////////////////////////////
// Get the highest used sort number

static long GetMaxSort()
{
	long maxSort = 0;
	for (Snippet* snip : s_snips)
	{
		long sort = snip->GetSort();
		if (sort > maxSort)
			maxSort = sort;
	}
	return maxSort;
}

/////////////////////////////////////////////////////////////////////////////
// Add a new snippet to the current library.

static void OnSnippetAdd()
{
	// Create the new snippet and init some required members
	Snippet* snip = new Snippet();
	snip->SetLibraryID(s_curLibrary->GetLibraryID());
	snip->SetSort(GetMaxSort() + 1);

	// Let the user edit the new snippet
	bool closedOK = ShowEditSnippetDlg(snip);

	// We don't need the object anymore, it was stored in the database if OK was pressed
	delete snip;

	// If the users pressed OK, refresh everything from the database
	if (closedOK)
		UpdateSnippetsList();
}

/////////////////////////////////////////////////////////////////////////////
// Edit the currently selected snippet

static void OnSnippetEdit()
{
	Snippet* snip = SelectedSnippet();
	if (snip == NULL)
		return;

	NSInteger row = s_panel.table.selectedRow;

	// Let the user edit the snippet
	if (ShowEditSnippetDlg(snip))
	{
		// Put the (changed?) name back in the list
		[s_panel.table reloadData];
		[s_panel.table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row]
		           byExtendingSelection:NO];
	}
}

/////////////////////////////////////////////////////////////////////////////
// Delete the snippet from the list and database

static void OnSnippetDelete()
{
	NSInteger row = s_panel.table.selectedRow;
	Snippet* snip = SelectedSnippet();
	if (snip == nullptr)
		return;

	std::wstring msg = L"Are you sure you want to delete the snippet:\r\n";
	msg += snip->WGetName();

	// Ask for confirmation
	if (!MsgBoxYesNo(msg.c_str()))
		return;

	// Delete from the database
	snip->DeleteFromDB();

	// Clean up the item data and delete the entry from the list
	delete snip;
	s_snips.erase(s_snips.begin() + row);
	[s_panel.table reloadData];
}

/////////////////////////////////////////////////////////////////////////////
// Duplicate the currently selected snippet

static void OnSnippetDuplicate()
{
	Snippet* snip = SelectedSnippet();
	if (snip == nullptr)
		return;

	std::wstring s = L"Are you sure you want to duplicate the snippet:\r\n";
	s += snip->WGetName();

	// Ask for confirmation
	if (!MsgBoxYesNo(s.c_str()))
		return;

	// Make a copy of the selected snippet
	Snippet* pNew = new Snippet(*snip);

	// Adjust the name of the duplicate
	s = snip->WGetName();
	s += L" - Dup";
	pNew->WSetName(s.c_str());

	// Save to the database and refresh the list
	pNew->SaveToDB();
	delete pNew;
	UpdateSnippetsList();
}

/////////////////////////////////////////////////////////////////////////////
// Add a new snippet based upon the current content of the clipboard

static std::wstring ClipboardText()
{
	NSString *str = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString];
	return str ? NppWFromUtf8(str.UTF8String) : std::wstring();
}

static void OnSnippetAddClipboard()
{
	std::wstring buffer = ClipboardText();
	if (!buffer.empty())
	{
		std::wstring buf = ConvertLineEnding(buffer.c_str(), SC_EOL_CRLF);

		// Create the new snippet and init some required members
		Snippet* snip = new Snippet();
		snip->SetLibraryID(s_curLibrary->GetLibraryID());
		snip->SetSort(GetMaxSort() + 1);
		snip->WSetBeforeSelection(buf.c_str());
		snip->GuessName();

		// Let the user edit the new snippet
		bool closedOK = ShowEditSnippetDlg(snip);

		// We don't need the object anymore, it was stored in the database if OK was pressed
		delete snip;

		// If the users pressed OK, refresh everything from the database
		if (closedOK)
			UpdateSnippetsList();
	}
}

/////////////////////////////////////////////////////////////////////////////
// Add a new snippet based upon the current selection

static void OnSnippetAddSelection()
{
	// Get the text in current selection
	int selsize = (int) SendMsg(SCI_GETSELECTIONEND) - (int) SendMsg(SCI_GETSELECTIONSTART);
	if (selsize == 0)
	{
		MsgBox("No selection found");
		return;
	}
	char* pszText = new char[selsize + 2];
	SendMsg(SCI_GETSELTEXT, 0, (LPARAM) pszText);

	// Convert to a proper std::wstring (Scintilla is UTF-8 on macOS)
	std::wstring wide = NppWFromUtf8(pszText);
	delete[] pszText;

	// Convert the line ending of the selection
	std::wstring txt = ConvertLineEnding(wide.c_str(), SC_EOL_CRLF);

	// Create the new snippet and init some required members
	Snippet* snip = new Snippet();
	snip->SetLibraryID(s_curLibrary->GetLibraryID());
	snip->SetSort(GetMaxSort() + 1);
	snip->WSetBeforeSelection(txt.c_str());
	snip->GuessName();

	// Let the user edit the new snippet
	const bool closedOK = ShowEditSnippetDlg(snip);

	// We don't need the object anymore, it was stored in the database if OK was pressed
	delete snip;

	// If the users pressed OK, refresh everything from the database
	if (closedOK)
		UpdateSnippetsList();
}

/////////////////////////////////////////////////////////////////////////////
// Update all the items in the database as well, based upon the current list

static void UpdateSortInDB()
{
	g_db->Open();
	g_db->BeginTransaction();

	SqliteStatement stmt(g_db, "UPDATE Snippets SET Sort = @sort WHERE SnippetID = @id");

	int colID = stmt.GetBindParameterIndex("@id");
	int colSort = stmt.GetBindParameterIndex("@sort");

	for (size_t item = 0; item < s_snips.size(); item++)
	{
		Snippet* snip = s_snips[item];
		snip->SetSort((int)item + 1);
		stmt.Bind(colID, snip->GetSnippetID());
		stmt.Bind(colSort, snip->GetSort());
		try
		{
			stmt.SaveRecord();
		}
		catch(SqliteException &)
		{
			g_db->RollbackTransaction();
			g_db->Close();
			return;
		}
	}
	stmt.Finalize();

	g_db->CommitTransaction();
	g_db->Close();
}

/////////////////////////////////////////////////////////////////////////////
//

static void OnSnippetMoveUp()
{
	// Just in case
	if (s_curLibrary->GetSortAlphabetic())
		return;

	NSInteger item = s_panel.table.selectedRow;
	if (item < 0)
		return;

	// Are we at the top of the list?
	if (item == 0)
		return;

	Snippet* snip = s_snips[(size_t)item];
	if (snip == NULL)
		return;

	// Put the selected item one lower
	std::swap(s_snips[(size_t)item], s_snips[(size_t)item - 1]);
	[s_panel.table reloadData];
	[s_panel.table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)(item - 1)]
	           byExtendingSelection:NO];

	UpdateSortInDB();
}

/////////////////////////////////////////////////////////////////////////////
//

static void OnSnippetMoveDown()
{
	// Just in case
	if (s_curLibrary->GetSortAlphabetic())
		return;

	NSInteger item = s_panel.table.selectedRow;
	if (item < 0)
		return;

	// Are we at the end of the list?
	if (item == (NSInteger)s_snips.size() - 1)
		return;

	Snippet* snip = s_snips[(size_t)item];
	if (snip == NULL)
		return;

	// Put the selected item one higher
	std::swap(s_snips[(size_t)item], s_snips[(size_t)item + 1]);
	[s_panel.table reloadData];
	[s_panel.table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)(item + 1)]
	           byExtendingSelection:NO];

	UpdateSortInDB();
}

/////////////////////////////////////////////////////////////////////////////
//

static void OnLibraryNew()
{
	Library* lib = new Library();
	if (!ShowEditLibraryDlg(lib))
	{
		delete lib;
		return;
	}

	NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle:
		[NSString stringWithUTF8String:NppUtf8FromW(lib->WGetName() ? lib->WGetName() : L"").c_str()] ?: @""
		action:nil keyEquivalent:@""];
	[s_panel.combo.menu addItem:mi];
	s_libs.push_back(lib);

	lib->AddLanguageToDB(s_curLang);
}

/////////////////////////////////////////////////////////////////////////////
// Edit the currently selected library

static void OnLibraryEdit()
{
	if (ShowEditLibraryDlg(s_curLibrary))
		UpdateSnippetsList();
}

/////////////////////////////////////////////////////////////////////////////
//

static void OnLibraryDelete()
{
	std::wstring msg = L"Are you sure you want to delete the library:\r\n";
	msg += s_curLibrary->WGetName();

	// Ask for confirmation
	if (!MsgBoxYesNo(msg.c_str()))
		return;

	// Delete from the database
	s_curLibrary->DeleteFromDB();

	// Fill the snippets again
	UpdateSnippetsList();
}

/////////////////////////////////////////////////////////////////////////////
//

static void OnLibraryLanguages()
{
	// Check if we have a version of Nextpad++ that supports NPPM_GETLANGUAGENAME
	if (!g_HasLangMsgs)
	{
		MsgBox("Editing the languages requires a newer version of Nextpad++");
		return;
	}

	if (ShowEditLanguagesDlg(s_curLibrary))
		UpdateSnippetsList();
}

/////////////////////////////////////////////////////////////////////////////
//

static void OnLibraryImport()
{
	NSOpenPanel *panel = [NSOpenPanel openPanel];
	panel.allowedFileTypes = @[@"sqlite"];
	panel.allowsOtherFileTypes = YES;
	panel.title = @"Import library";
	if ([panel runModal] != NSModalResponseOK || !panel.URL)
		return;

	std::wstring file = NppWFromUtf8(panel.URL.path.UTF8String);
	if (ImportLibraryDlg(file.c_str()))
	{
		// Fill the snippets again
		UpdateSnippetsList();
	}
}

/////////////////////////////////////////////////////////////////////////////
//

static void OnLibraryExport()
{
	NSSavePanel *panel = [NSSavePanel savePanel];
	panel.allowedFileTypes = @[@"sqlite"];
	panel.title = @"Export library";
	panel.nameFieldStringValue = @"Export.sqlite";
	if ([panel runModal] != NSModalResponseOK || !panel.URL)
		return;

	std::wstring file = NppWFromUtf8(panel.URL.path.UTF8String);
	s_curLibrary->ExportTo(file.c_str());
}

/////////////////////////////////////////////////////////////////////////////
//

static void OnSelChange_Combo()
{
	// Store the previously used LibraryID
	if (s_curLibrary == NULL)
		return;
	int prevLibID = s_curLibrary->GetLibraryID();

	// Get current LibraryID from the selected item
	NSInteger item = s_panel.combo.indexOfSelectedItem;
	if (item < 0 || item >= (NSInteger)s_libs.size())
		return;
	s_curLibrary = s_libs[(size_t)item];

	// Did the library ID really change?
	if (prevLibID == s_curLibrary->GetLibraryID())
		return;

	// Empty the filter
	s_panel.filter.stringValue = @"";

	// Open the database
	g_db->Open();

	// Update the database
	char szSQL[MAX_PATH];
	snprintf(szSQL, MAX_PATH, "DELETE FROM LangLastUsed WHERE Lang = %d; INSERT INTO LangLastUsed(Lang,LibraryID) VALUES(%d,%d);", s_curLang, s_curLang, s_curLibrary->GetLibraryID());
	g_db->Execute(szSQL);

	// Update the list with snippets
	ClearListItems();
	AddListItems();

	g_db->Close();
}

/////////////////////////////////////////////////////////////////////////////
//

static void OnChange_Filter()
{
	ClearListItems();

	g_db->Open();
	AddListItems();
	g_db->Close();
}

/////////////////////////////////////////////////////////////////////////////
// On a theme change, redraw the listbox so it matches the theme

void InvalidateListbox()
{
	if (s_panel != nil)
		ApplyListboxTheme();
}

static void ApplyListboxTheme()
{
	// Get the colors from the N++ theme (Scintilla colors are 0xBBGGRR)
	int fore = (int) SendMsg(SCI_STYLEGETFORE, (WPARAM) STYLE_DEFAULT);
	int back = (int) SendMsg(SCI_STYLEGETBACK, (WPARAM) STYLE_DEFAULT);

	NSColor *(^toColor)(int) = ^NSColor *(int c) {
		return [NSColor colorWithSRGBRed:((c) & 0xFF) / 255.0
		                           green:((c >> 8) & 0xFF) / 255.0
		                            blue:((c >> 16) & 0xFF) / 255.0
		                           alpha:1.0];
	};

	s_panel.listFore = toColor(fore);
	s_panel.table.backgroundColor = toColor(back);
	[s_panel.table reloadData];
}

/////////////////////////////////////////////////////////////////////////////
// AppKit view classes

@implementation SnpRootView
- (BOOL)isFlipped { return YES; }
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
	[super resizeSubviewsWithOldSize:oldSize];
	[self layoutPanel];
}
- (void)layoutPanel
{
	const CGFloat SPACER = 4;
	CGFloat w = self.bounds.size.width;
	CGFloat h = self.bounds.size.height;
	SnpPanelController *c = s_panel;
	if (!c) return;
	// One row (Andrey's visual pass): filter on the LEFT, growing with the
	// panel; library combo on the RIGHT at a short fixed width.
	CGFloat comboW = 150;
	if (comboW > w) comboW = w;
	c.filter.frame = NSMakeRect(0, 1, MAX(0, w - comboW - SPACER), 24);
	c.combo.frame  = NSMakeRect(w - comboW, 0, comboW, 25);
	CGFloat listY = 25 + SPACER;
	c.scroll.frame = NSMakeRect(0, listY, w, MAX(0, h - listY));
}
@end

@implementation SnpTableView
- (BOOL)performKeyEquivalent:(NSEvent *)event
{
	// Cmd+ / Cmd- / Cmd0 zoom the snippet list (before the host's own
	// editor-zoom menu equivalents, while the list has focus).
	if ((event.modifierFlags & NSEventModifierFlagCommand) &&
	    !(event.modifierFlags & (NSEventModifierFlagControl | NSEventModifierFlagOption)))
	{
		NSString *chars = event.charactersIgnoringModifiers;
		if (chars.length == 1)
		{
			unichar ch = [chars characterAtIndex:0];
			if (ch == '+' || ch == '=') { snpZoomList(self, +1); return YES; }
			if (ch == '-')              { snpZoomList(self, -1); return YES; }
			if (ch == '0')              { snpZoomList(self,  0); return YES; }
		}
	}
	return [super performKeyEquivalent:event];
}
- (void)keyDown:(NSEvent *)event
{
	// Was the Enter-key pressed?
	NSString *chars = event.charactersIgnoringModifiers;
	if (chars.length == 1 &&
	    ([chars characterAtIndex:0] == NSCarriageReturnCharacter ||
	     [chars characterAtIndex:0] == NSEnterCharacter))
	{
		OnSnippetInsert();
		return;
	}
	[super keyDown:event];
}
- (NSMenu *)menuForEvent:(NSEvent *)event
{
	// Select the row under the cursor before showing the context menu
	NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
	NSInteger row = [self rowAtPoint:p];
	if (row >= 0)
		[self selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row]
		  byExtendingSelection:NO];
	return s_panel.snippetMenu;
}
@end

@implementation SnpPopUpButton
- (void)rightMouseDown:(NSEvent *)event
{
	[NSMenu popUpContextMenu:s_panel.libraryMenu withEvent:event forView:self];
}
@end

/////////////////////////////////////////////////////////////////////////////
//

@implementation SnpPanelController

- (instancetype)init
{
	if ((self = [super init]))
	{
		SnpRootView *root = [[SnpRootView alloc] initWithFrame:NSMakeRect(0, 0, 260, 400)];
		root.autoresizesSubviews = YES;
		self.root = root;

		SnpPopUpButton *combo = [[SnpPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 260, 25) pullsDown:NO];
		combo.target = self;
		combo.action = @selector(comboChanged:);
		[root addSubview:combo];
		self.combo = combo;

		NSTextField *filter = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 29, 260, 24)];
		filter.delegate = self;
		filter.placeholderString = @"Filter";
		[root addSubview:filter];
		self.filter = filter;

		NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 57, 260, 343)];
		scroll.hasVerticalScroller = YES;
		scroll.borderType = NSBezelBorder;
		SnpTableView *table = [[SnpTableView alloc] initWithFrame:scroll.bounds];
		NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"name"];
		col.resizingMask = NSTableColumnAutoresizingMask;
		[table addTableColumn:col];
		table.headerView = nil;
		table.dataSource = self;
		table.delegate = self;
		table.doubleAction = @selector(rowDoubleClicked:);
		table.target = self;
		table.allowsEmptySelection = YES;
		table.columnAutoresizingStyle = NSTableViewLastColumnOnlyAutoresizingStyle;
		table.rowHeight = snpListFontSize() + 6;   // restore the saved zoom
		scroll.documentView = table;
		[root addSubview:scroll];
		self.scroll = scroll;
		self.table = table;

		[self buildMenus];
		[root layoutPanel];
	}
	return self;
}

- (void)buildMenus
{
	NSMenu *(^make)(void) = ^{ NSMenu *m = [[NSMenu alloc] init]; m.autoenablesItems = YES; return m; };
	NSMenuItem *(^add)(NSMenu *, NSString *, SEL) = ^(NSMenu *m, NSString *title, SEL sel) {
		NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle:title action:sel keyEquivalent:@""];
		mi.target = self;
		[m addItem:mi];
		return mi;
	};

	NSMenu *snip = make();
	add(snip, @"Insert", @selector(ctxInsert:));
	[snip addItem:[NSMenuItem separatorItem]];
	add(snip, @"Add…", @selector(ctxAdd:));
	add(snip, @"Edit…", @selector(ctxEdit:));
	add(snip, @"Delete…", @selector(ctxDelete:));
	add(snip, @"Duplicate…", @selector(ctxDuplicate:));
	[snip addItem:[NSMenuItem separatorItem]];
	add(snip, @"Add from selection…", @selector(ctxAddSelection:));
	add(snip, @"Add from clipboard…", @selector(ctxAddClipboard:));
	[snip addItem:[NSMenuItem separatorItem]];
	add(snip, @"Move up…", @selector(ctxMoveUp:));
	add(snip, @"Move down…", @selector(ctxMoveDown:));
	self.snippetMenu = snip;

	NSMenu *lib = make();
	add(lib, @"New library…", @selector(ctxLibNew:));
	add(lib, @"Edit library…", @selector(ctxLibEdit:));
	add(lib, @"Delete library…", @selector(ctxLibDelete:));
	[lib addItem:[NSMenuItem separatorItem]];
	add(lib, @"Languages…", @selector(ctxLibLanguages:));
	[lib addItem:[NSMenuItem separatorItem]];
	add(lib, @"Import library…", @selector(ctxLibImport:));
	add(lib, @"Export library…", @selector(ctxLibExport:));
	self.libraryMenu = lib;
}

// Context-menu actions
- (void)ctxInsert:(id)s        { OnSnippetInsert(); }
- (void)ctxAdd:(id)s           { OnSnippetAdd(); }
- (void)ctxEdit:(id)s          { OnSnippetEdit(); }
- (void)ctxDelete:(id)s        { OnSnippetDelete(); }
- (void)ctxDuplicate:(id)s     { OnSnippetDuplicate(); }
- (void)ctxAddSelection:(id)s  { OnSnippetAddSelection(); }
- (void)ctxAddClipboard:(id)s  { OnSnippetAddClipboard(); }
- (void)ctxMoveUp:(id)s        { OnSnippetMoveUp(); }
- (void)ctxMoveDown:(id)s      { OnSnippetMoveDown(); }
- (void)ctxLibNew:(id)s        { OnLibraryNew(); }
- (void)ctxLibEdit:(id)s       { OnLibraryEdit(); }
- (void)ctxLibDelete:(id)s     { OnLibraryDelete(); }
- (void)ctxLibLanguages:(id)s  { OnLibraryLanguages(); }
- (void)ctxLibImport:(id)s     { OnLibraryImport(); }
- (void)ctxLibExport:(id)s     { OnLibraryExport(); }

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
	SEL a = item.action;
	if (a == @selector(ctxMoveUp:) || a == @selector(ctxMoveDown:))
		return s_curLibrary != NULL && !s_curLibrary->GetSortAlphabetic();
	if (a == @selector(ctxAddClipboard:))
		return !ClipboardText().empty();
	if (a == @selector(ctxAddSelection:))
		return SendMsg(SCI_GETSELECTIONEND) != SendMsg(SCI_GETSELECTIONSTART);
	if (a == @selector(ctxLibEdit:) || a == @selector(ctxLibDelete:) ||
	    a == @selector(ctxLibLanguages:) || a == @selector(ctxLibExport:))
		return s_curLibrary != NULL;
	if (a == @selector(ctxAdd:) || a == @selector(ctxInsert:) ||
	    a == @selector(ctxEdit:) || a == @selector(ctxDelete:) ||
	    a == @selector(ctxDuplicate:))
		return s_curLibrary != NULL;
	return YES;
}

- (void)comboChanged:(id)sender
{
	OnSelChange_Combo();
}

- (void)rowDoubleClicked:(id)sender
{
	OnSnippetInsert();
}

// Filter field notifications
- (void)controlTextDidChange:(NSNotification *)note
{
	OnChange_Filter();
}

// VK_UP/VK_DOWN/VK_RETURN handling of the Windows FilterProc
- (BOOL)control:(NSControl *)control textView:(NSTextView *)tv doCommandBySelector:(SEL)sel
{
	if (control != self.filter)
		return NO;

	if (sel == @selector(moveUp:))
	{
		NSInteger item = self.table.selectedRow;
		if (item < 0) item = 0;
		else if (item > 0) item--;
		if ((NSInteger)s_snips.size() > 0)
			[self.table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)item]
			        byExtendingSelection:NO];
		return YES;
	}
	if (sel == @selector(moveDown:))
	{
		NSInteger item = self.table.selectedRow;
		if (item < 0) item = 0;
		else if (item < (NSInteger)s_snips.size() - 1) item++;
		if ((NSInteger)s_snips.size() > 0)
			[self.table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)item]
			        byExtendingSelection:NO];
		return YES;
	}
	if (sel == @selector(insertNewline:))
	{
		OnSnippetInsert();
		return YES;
	}
	return NO;
}

// Table data source / delegate
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv
{
	return (NSInteger)s_snips.size();
}

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)col row:(NSInteger)row
{
	NSTableCellView *cell = [tv makeViewWithIdentifier:@"snipCell" owner:self];
	if (cell == nil)
	{
		cell = [[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 200, 17)];
		cell.identifier = @"snipCell";
		NSTextField *tf = [[NSTextField alloc] initWithFrame:cell.bounds];
		tf.bordered = NO;
		tf.editable = NO;
		tf.drawsBackground = NO;
		tf.lineBreakMode = NSLineBreakByTruncatingTail;
		tf.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
		[cell addSubview:tf];
		cell.textField = tf;
	}
	if (row >= 0 && row < (NSInteger)s_snips.size())
	{
		Snippet *snip = s_snips[(size_t)row];
		WCHAR *name = snip->WGetName();
		cell.textField.stringValue =
			[NSString stringWithUTF8String:NppUtf8FromW(name ? name : L"").c_str()] ?: @"";
		cell.textField.textColor = self.listFore ?: NSColor.textColor;
		cell.textField.font = [NSFont systemFontOfSize:snpListFontSize()];
	}
	return cell;
}

@end

/////////////////////////////////////////////////////////////////////////////
// Entry point of the "Snippets" menu entry

void SnippetsConsole()
{
	if (s_bConsoleVisible)
	{
		// Hide the window and uncheck the menu item
		SendNpp(NPPM_DMM_HIDEPANEL, s_panelHandle);
		SendNpp(NPPM_SETMENUITEMCHECK, (WPARAM) g_funcItem[0]._cmdID, (LPARAM) FALSE);

		// The console is not visible anymore
		s_bConsoleVisible = false;
	}
	else
	{
		// The console window will become visible.
		// Set it now already so other routines work properly
		s_bConsoleVisible = true;

		if (!s_bConsoleInitialized)
		{
			// Get the right database filename
			if (!GetDatabaseFile())
			{
				MsgBox("Unable to find the database, check your installation!");
				return;
			}

			// Create and register the panel
			s_panel = [[SnpPanelController alloc] init];
			s_panelHandle = (uintptr_t) SendNpp(NPPM_DMM_REGISTERPANEL,
			                                    (WPARAM) s_panel.root,
			                                    (LPARAM) "Snippets");
			if (s_panelHandle == 0)
			{
				s_panel = nil;
				s_bConsoleVisible = false;
				return;
			}

			ApplyListboxTheme();

			// It should initialize now
			s_bConsoleInitialized = true;
		}

		// Put the items in the combo and the list
		UpdateSnippetsList();

		// Show the window and check the menu item
		SendNpp(NPPM_DMM_SHOWPANEL, s_panelHandle);
		SendNpp(NPPM_SETMENUITEMCHECK, (WPARAM) g_funcItem[0]._cmdID, (LPARAM) TRUE);

		// Set the focus back on the main window
		SetFocusOnEditor();
	}

	// Store the visibility in the options
	g_Options->SetShowConsoleDlg(s_bConsoleVisible);
}

/////////////////////////////////////////////////////////////////////////////
// Entry points from the "Focus" menu items

void FocusSnippetsList()
{
	if (s_panel)
		[s_panel.table.window makeFirstResponder:s_panel.table];
}

void FocusLibraryCombo()
{
	if (s_panel)
		[s_panel.combo.window makeFirstResponder:s_panel.combo];
}

void FocusFilterSnippets()
{
	if (s_panel)
	{
		[s_panel.filter.window makeFirstResponder:s_panel.filter];
		// Select the old filter text, so the user can easily replace the text
		NSText *editor = [s_panel.filter currentEditor];
		if (editor)
			editor.selectedRange = NSMakeRange(0, editor.string.length);
	}
}

/////////////////////////////////////////////////////////////////////////////
// Cleanup at NPPN_SHUTDOWN

void SnippetsShutdown()
{
	if (s_panelHandle != 0)
	{
		SendNpp(NPPM_DMM_UNREGISTERPANEL, s_panelHandle);
		s_panelHandle = 0;
	}
	ClearComboItems();
	ClearListItems();
	s_panel = nil;
	s_bConsoleInitialized = false;
}
