/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//  NppSnippets - Code Snippets plugin for Notepad++                       //
//  Copyright (C) 2010-2021 Frank Fesevur                                  //
//  macOS port: Andrew Letov, 2026 — the DlgEditSnippet / DlgEditLibrary / //
//  DlgEditLanguages / DlgImportLibrary / DlgOptions / DlgAbout dialogs    //
//  rebuilt as programmatic AppKit modal panels.                           //
//                                                                         //
//  This program is free software; you can redistribute it and/or modify   //
//  it under the terms of the GNU General Public License as published by   //
//  the Free Software Foundation; either version 2 of the License, or      //
//  (at your option) any later version.                                    //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////

#import <Cocoa/Cocoa.h>

#include <windows.h>
#include <string>
#include <vector>

#include "NPP/PluginInterface.h"
#include "NppSnippets.h"
#include "SnippetsDialogs.h"
#include "Snippets.h"
#include "Library.h"
#include "Language.h"
#include "Options.h"
#include "SnippetsDB.h"
#include "version_git.h"
#include "sqlite3.h"

/////////////////////////////////////////////////////////////////////////////
// Small builders shared by the dialogs

static NSString *NSFromW(const WCHAR *w)
{
	return [NSString stringWithUTF8String:NppUtf8FromW(w ? w : L"").c_str()] ?: @"";
}

static std::wstring WFromNS(NSString *s)
{
	return NppWFromUtf8(s.UTF8String ?: "");
}

static NSPanel *MakeDialog(NSString *title, CGFloat w, CGFloat h)
{
	NSPanel *panel = [[NSPanel alloc]
		initWithContentRect:NSMakeRect(0, 0, w, h)
		          styleMask:NSWindowStyleMaskTitled
		            backing:NSBackingStoreBuffered
		              defer:NO];
	panel.title = title;
	NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, w, h)];
	panel.contentView = content;
	return panel;
}

// Flipped coordinates helper: place a frame measured from the top edge.
static NSRect TopRect(NSView *content, CGFloat x, CGFloat yFromTop, CGFloat w, CGFloat h)
{
	return NSMakeRect(x, content.frame.size.height - yFromTop - h, w, h);
}

static NSTextField *AddLabel(NSView *v, NSString *text, CGFloat x, CGFloat yTop, CGFloat w)
{
	NSTextField *l = [NSTextField labelWithString:text];
	l.frame = TopRect(v, x, yTop, w, 18);
	[v addSubview:l];
	return l;
}

static NSTextField *AddField(NSView *v, CGFloat x, CGFloat yTop, CGFloat w)
{
	NSTextField *f = [[NSTextField alloc] initWithFrame:TopRect(v, x, yTop, w, 24)];
	[v addSubview:f];
	return f;
}

static NSButton *AddCheckbox(NSView *v, NSString *title, CGFloat x, CGFloat yTop, CGFloat w)
{
	NSButton *b = [NSButton checkboxWithTitle:title target:nil action:nil];
	b.frame = TopRect(v, x, yTop, w, 20);
	[v addSubview:b];
	return b;
}

static NSScrollView *AddTextView(NSView *v, CGFloat x, CGFloat yTop, CGFloat w, CGFloat h)
{
	NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:TopRect(v, x, yTop, w, h)];
	scroll.hasVerticalScroller = YES;
	scroll.borderType = NSBezelBorder;
	NSTextView *tv = [[NSTextView alloc] initWithFrame:
		NSMakeRect(0, 0, scroll.contentSize.width, scroll.contentSize.height)];
	tv.richText = NO;
	tv.automaticQuoteSubstitutionEnabled = NO;
	tv.automaticDashSubstitutionEnabled = NO;
	tv.automaticTextReplacementEnabled = NO;
	tv.font = [NSFont userFixedPitchFontOfSize:[NSFont smallSystemFontSize] + 1];
	tv.minSize = NSMakeSize(0, 0);
	tv.maxSize = NSMakeSize(FLT_MAX, FLT_MAX);
	tv.verticallyResizable = YES;
	tv.horizontallyResizable = NO;
	tv.autoresizingMask = NSViewWidthSizable;
	tv.textContainer.widthTracksTextView = YES;
	scroll.documentView = tv;
	[v addSubview:scroll];
	return scroll;
}

// A tiny target that ends the modal session for OK/Cancel buttons.
@interface SnpModalTarget : NSObject
@property(weak) NSPanel *panel;
@property(copy) BOOL (^onOK)(void);       // returns YES to close
@property(copy) void (^onExtra)(id);      // auxiliary button action
@property(copy) void (^onToggle)(id);     // checkbox toggles
@end

@implementation SnpModalTarget
- (void)okClicked:(id)sender
{
	if (self.onOK == nil || self.onOK())
		[NSApp stopModalWithCode:NSModalResponseOK];
}
- (void)cancelClicked:(id)sender
{
	[NSApp stopModalWithCode:NSModalResponseCancel];
}
- (void)extraClicked:(id)sender
{
	if (self.onExtra)
		self.onExtra(sender);
}
- (void)toggled:(id)sender
{
	if (self.onToggle)
		self.onToggle(sender);
}
@end

static NSButton *AddButton(NSView *v, NSString *title, SnpModalTarget *target, SEL sel,
                           CGFloat x, CGFloat yTop, CGFloat w)
{
	NSButton *b = [NSButton buttonWithTitle:title target:target action:sel];
	b.frame = TopRect(v, x, yTop, w, 28);
	b.bezelStyle = NSBezelStyleRounded;
	[v addSubview:b];
	return b;
}

static NSModalResponse RunDialog(NSPanel *panel)
{
	[panel center];
	NSModalResponse r = [NSApp runModalForWindow:panel];
	[panel orderOut:nil];
	return r;
}

static NSTextView *DocView(NSScrollView *scroll)
{
	return (NSTextView *)scroll.documentView;
}

/////////////////////////////////////////////////////////////////////////////
// Edit Snippet dialog (DlgEditSnippet.cpp)

bool ShowEditSnippetDlg(Snippet* pSnippet)
{
	if (pSnippet == NULL)
		return false;

	const CGFloat W = 560, H = 470;
	NSPanel *panel = MakeDialog(@"Edit Snippet", W, H);
	NSView *v = panel.contentView;
	SnpModalTarget *target = [[SnpModalTarget alloc] init];
	target.panel = panel;

	AddLabel(v, @"Snippet name:", 14, 16, 110);
	NSTextField *name = AddField(v, 130, 13, 270);
	name.stringValue = NSFromW(pSnippet->WGetName());

	NSButton *replaceSel = AddCheckbox(v, @"Replace selection", 412, 15, 140);
	replaceSel.state = pSnippet->GetReplaceSelection() ? NSControlStateValueOn : NSControlStateValueOff;

	NSTextField *beforeLabel = AddLabel(v, @"Before cursor:", 14, 50, 110);
	NSScrollView *before = AddTextView(v, 14, 72, W - 28, 170);
	DocView(before).string = NSFromW(pSnippet->WGetBeforeSelection());

	NSTextField *afterLabel = AddLabel(v, @"After cursor:", 14, 252, 110);
	NSScrollView *after = AddTextView(v, 14, 274, W - 28, 110);
	DocView(after).string = NSFromW(pSnippet->WGetAfterSelection());

	NSButton *newDoc = AddCheckbox(v, @"Start new document", 14, 396, 170);
	newDoc.state = pSnippet->GetNewDocument() ? NSControlStateValueOn : NSControlStateValueOff;

	AddLabel(v, @"Language for doc:", 220, 397, 130);
	NSPopUpButton *langCombo = [[NSPopUpButton alloc]
		initWithFrame:TopRect(v, 352, 393, 194, 25) pullsDown:NO];
	[v addSubview:langCombo];

	// Fill the language combo (only when the host answers language names)
	if (g_HasLangMsgs)
	{
		for (int langid = L_TEXT; langid <= L_EXTERNAL; langid++)
		{
			NSString *title;
			if (langid != L_EXTERNAL)
			{
				char langName[1024];
				langName[0] = 0;
				SendNpp(NPPM_GETLANGUAGENAME, langid, (LPARAM) langName);
				if (langName[0] == 0)
					continue;
				title = [NSString stringWithUTF8String:langName] ?: @"";
			}
			else
			{
				title = @"Use default";
			}
			NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
			mi.tag = langid;
			[langCombo.menu addItem:mi];

			// Need to select the current language?
			if (langid == pSnippet->GetNewDocumentLang())
				[langCombo selectItem:mi];
		}
	}

	// IDC_REPLACE_SEL click behavior
	void (^applyReplaceSel)(void) = ^{
		if (replaceSel.state == NSControlStateValueOn)
		{
			beforeLabel.stringValue = @"Replace with:";
			afterLabel.stringValue = @"After selection:";
			DocView(after).editable = NO;
			DocView(after).textColor = NSColor.disabledControlTextColor;
		}
		else
		{
			beforeLabel.stringValue = @"Before cursor:";
			afterLabel.stringValue = @"After cursor:";
			DocView(after).editable = YES;
			DocView(after).textColor = NSColor.textColor;
		}
	};
	// IDC_NEW_DOC click behavior
	void (^applyNewDoc)(void) = ^{
		langCombo.enabled = g_HasLangMsgs && newDoc.state == NSControlStateValueOn;
	};
	target.onToggle = ^(id sender) {
		applyReplaceSel();
		applyNewDoc();
	};
	replaceSel.target = target;
	replaceSel.action = @selector(toggled:);
	newDoc.target = target;
	newDoc.action = @selector(toggled:);
	applyReplaceSel();
	applyNewDoc();

	target.onOK = ^BOOL {
		// Validate
		if (name.stringValue.length == 0)
		{
			MsgBox("Name needs to be entered!");
			return NO;
		}
		if (DocView(before).string.length == 0)
		{
			MsgBox("Before Selection needs to be entered!");
			return NO;
		}

		// Get the new data from the dialog
		std::wstring wname = WFromNS(name.stringValue);
		std::wstring wbefore = WFromNS(DocView(before).string);
		std::wstring wafter = WFromNS(DocView(after).string);

		pSnippet->WSetName(wname.c_str());
		pSnippet->WSetBeforeSelection(wbefore.c_str());
		pSnippet->WSetAfterSelection(wafter.c_str());
		pSnippet->SetReplaceSelection(replaceSel.state == NSControlStateValueOn);
		pSnippet->SetNewDocument(newDoc.state == NSControlStateValueOn);

		// Get the selected language from the combo
		if (g_HasLangMsgs && langCombo.selectedItem != nil)
			pSnippet->SetNewDocumentLang((int) langCombo.selectedItem.tag);

		// Save the snippet to the database
		try
		{
			pSnippet->SaveToDB();
		}
		catch (SqliteException &ex)
		{
			std::string msg = "Failed to save the snippet to the database!\n\n";
			msg += ex.what();
			MsgBox(msg.c_str());
		}
		return YES;
	};

	AddButton(v, @"Cancel", target, @selector(cancelClicked:), W - 200, H - 42, 85);
	NSButton *ok = AddButton(v, @"OK", target, @selector(okClicked:), W - 105, H - 42, 85);
	ok.keyEquivalent = @"\r";

	return RunDialog(panel) == NSModalResponseOK;
}

/////////////////////////////////////////////////////////////////////////////
// Edit Library dialog (DlgEditLibrary.cpp)

bool ShowEditLibraryDlg(Library* pLibrary)
{
	if (pLibrary == NULL)
		return false;

	const CGFloat W = 420, H = 280;
	NSPanel *panel = MakeDialog(@"Edit library", W, H);
	NSView *v = panel.contentView;
	SnpModalTarget *target = [[SnpModalTarget alloc] init];
	target.panel = panel;

	AddLabel(v, @"Library name:", 14, 16, 100);
	NSTextField *name = AddField(v, 120, 13, W - 134);
	name.stringValue = NSFromW(pLibrary->WGetName());

	AddLabel(v, @"Created by:", 14, 50, 100);
	NSTextField *createdBy = AddField(v, 120, 47, W - 134);
	createdBy.stringValue = NSFromW(pLibrary->WGetCreatedBy());

	AddLabel(v, @"Comments:", 14, 84, 100);
	NSScrollView *comments = AddTextView(v, 120, 84, W - 134, 90);
	DocView(comments).string = NSFromW(pLibrary->WGetComments());

	NSButton *sortAlpha = AddCheckbox(v, @"Sort alphabetic", 120, 186, 160);
	sortAlpha.state = pLibrary->GetSortAlphabetic() ? NSControlStateValueOn : NSControlStateValueOff;

	target.onOK = ^BOOL {
		// Check required fields
		if (name.stringValue.length == 0)
		{
			MsgBox("Name needs to be entered!");
			return NO;
		}

		std::wstring wname = WFromNS(name.stringValue);
		std::wstring wcreated = WFromNS(createdBy.stringValue);
		std::wstring wcomments = WFromNS(DocView(comments).string);

		pLibrary->WSetName(wname.c_str());
		pLibrary->WSetCreatedBy(wcreated.c_str());
		pLibrary->WSetComments(wcomments.c_str());
		pLibrary->SetSortAlphabetic(sortAlpha.state == NSControlStateValueOn);

		// Save the library to the database
		try
		{
			pLibrary->SaveToDB();
		}
		catch (SqliteException &ex)
		{
			std::string msg = "Failed to save the library to the database!\n\n";
			msg += ex.what();
			MsgBox(msg.c_str());
		}
		return YES;
	};

	AddButton(v, @"Cancel", target, @selector(cancelClicked:), W - 200, H - 42, 85);
	NSButton *ok = AddButton(v, @"OK", target, @selector(okClicked:), W - 105, H - 42, 85);
	ok.keyEquivalent = @"\r";

	return RunDialog(panel) == NSModalResponseOK;
}

/////////////////////////////////////////////////////////////////////////////
// Edit Languages dialog (DlgEditLanguages.cpp)

@interface SnpLangListSource : NSObject <NSTableViewDataSource, NSTableViewDelegate>
{
@public
	std::vector<Language*> langs;
	std::vector<bool> checked;
}
@end

@implementation SnpLangListSource
- (void)dealloc
{
	for (Language* l : langs)
		delete l;
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv
{
	return (NSInteger)langs.size();
}
- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)col row:(NSInteger)row
{
	if (row < 0 || row >= (NSInteger)langs.size())
		return nil;
	Language *lang = langs[(size_t)row];

	if ([col.identifier isEqualToString:@"check"])
	{
		NSButton *b = [NSButton checkboxWithTitle:@"" target:self action:@selector(checkToggled:)];
		b.state = checked[(size_t)row] ? NSControlStateValueOn : NSControlStateValueOff;
		b.tag = row;
		return b;
	}

	NSTextField *tf = [NSTextField labelWithString:
		NSFromW([col.identifier isEqualToString:@"lang"] ? lang->GetLangName()
		                                                 : lang->GetLangDescr())];
	tf.lineBreakMode = NSLineBreakByTruncatingTail;
	return tf;
}
- (void)checkToggled:(NSButton *)sender
{
	NSInteger row = sender.tag;
	if (row >= 0 && row < (NSInteger)checked.size())
		checked[(size_t)row] = (sender.state == NSControlStateValueOn);
}
@end

bool ShowEditLanguagesDlg(Library* pLibrary)
{
	if (pLibrary == NULL)
		return false;

	const CGFloat W = 440, H = 480;
	NSPanel *panel = MakeDialog(@"Edit languages", W, H);
	NSView *v = panel.contentView;
	SnpModalTarget *target = [[SnpModalTarget alloc] init];
	target.panel = panel;

	AddLabel(v, @"Library name:", 14, 16, 100);
	NSTextField *nameLabel = AddLabel(v, NSFromW(pLibrary->WGetName()), 120, 16, W - 134);
	(void)nameLabel;

	SnpLangListSource *src = [[SnpLangListSource alloc] init];

	// First add the special languages to the list
	src->langs.push_back(new Language(-2, L"All", L"All languages"));
	src->langs.push_back(new Language(-1, L"No Lib for lang", L"No other library for this language"));

	// Then add all the normal supported languages (skip ids this host has no
	// name for — the Windows build shows every id because its host knows all)
	for (int langid = L_TEXT; langid < L_EXTERNAL; langid++)
	{
		Language *lang = new Language(langid);
		if (lang->GetLangName()[0] == 0)
		{
			delete lang;
			continue;
		}
		src->langs.push_back(lang);
	}
	src->checked.assign(src->langs.size(), false);

	// Set the checkboxes for the right languages
	g_db->Open();
	SqliteStatement stmt(g_db, "SELECT Lang FROM LibraryLang WHERE LibraryID = @langid ORDER BY Lang");
	stmt.Bind("@langid", pLibrary->GetLibraryID());
	while (stmt.GetNextRecord())
	{
		int langid = stmt.GetIntColumn("Lang");
		for (size_t item = 0; item < src->langs.size(); item++)
		{
			if (src->langs[item]->GetLangID() == langid)
			{
				src->checked[item] = true;
				break;
			}
		}
	}
	stmt.Finalize();
	g_db->Close();

	NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:TopRect(v, 14, 44, W - 28, H - 100)];
	scroll.hasVerticalScroller = YES;
	scroll.borderType = NSBezelBorder;
	NSTableView *table = [[NSTableView alloc] initWithFrame:
		NSMakeRect(0, 0, scroll.contentSize.width, scroll.contentSize.height)];
	NSTableColumn *cCheck = [[NSTableColumn alloc] initWithIdentifier:@"check"];
	cCheck.width = 24;
	cCheck.title = @"";
	NSTableColumn *cLang = [[NSTableColumn alloc] initWithIdentifier:@"lang"];
	cLang.width = 130;
	cLang.title = @"Language";
	NSTableColumn *cDescr = [[NSTableColumn alloc] initWithIdentifier:@"descr"];
	cDescr.width = 230;
	cDescr.title = @"Description";
	[table addTableColumn:cCheck];
	[table addTableColumn:cLang];
	[table addTableColumn:cDescr];
	table.dataSource = src;
	table.delegate = src;
	scroll.documentView = table;
	[v addSubview:scroll];
	[table reloadData];

	target.onOK = ^BOOL {
		// Validate: collect checked rows
		bool negative = false;
		int checkedCount = 0;
		for (size_t i = 0; i < src->langs.size(); i++)
		{
			if (src->checked[i])
			{
				checkedCount++;
				if (src->langs[i]->GetLangID() < 0)
					negative = true;
			}
		}
		if (checkedCount == 0)
		{
			MsgBox("No language selected");
			return NO;
		}
		if (negative && checkedCount > 1)
		{
			MsgBox("A general language has been choosen,\r\nbut there is more then one language selected.");
			return NO;
		}

		try
		{
			// Save the changes to the database
			g_db->Open();
			g_db->BeginTransaction();

			// First delete all the current items
			SqliteStatement del(g_db, "DELETE FROM LibraryLang WHERE LibraryID = @libid");
			const int libid = pLibrary->GetLibraryID();
			del.Bind("@libid", libid);
			del.SaveRecord();
			del.Finalize();

			// Now add records for all selected languages
			SqliteStatement ins(g_db, "INSERT INTO LibraryLang(LibraryID, Lang) VALUES (@libid, @lang)");
			for (size_t i = 0; i < src->langs.size(); i++)
			{
				if (src->checked[i])
				{
					ins.Bind("@libid", libid);
					ins.Bind("@lang", src->langs[i]->GetLangID());
					ins.SaveRecord();
				}
			}
			ins.Finalize();

			g_db->CommitTransaction();
			g_db->Close();
		}
		catch (SqliteException &)
		{
			g_db->RollbackTransaction();
			g_db->Close();
		}
		return YES;
	};

	AddButton(v, @"Cancel", target, @selector(cancelClicked:), W - 200, H - 42, 85);
	NSButton *ok = AddButton(v, @"OK", target, @selector(okClicked:), W - 105, H - 42, 85);
	ok.keyEquivalent = @"\r";

	return RunDialog(panel) == NSModalResponseOK;
}

/////////////////////////////////////////////////////////////////////////////
// Import Library dialog (DlgImportLibrary.cpp)

bool ImportLibraryDlg(LPCWSTR databaseFile)
{
	const CGFloat W = 420, H = 140;
	NSPanel *panel = MakeDialog(@"Import library", W, H);
	NSView *v = panel.contentView;
	SnpModalTarget *target = [[SnpModalTarget alloc] init];
	target.panel = panel;

	AddLabel(v, @"Library name:", 14, 20, 100);
	NSPopUpButton *combo = [[NSPopUpButton alloc]
		initWithFrame:TopRect(v, 120, 16, W - 134, 25) pullsDown:NO];
	[v addSubview:combo];

	// Add the libraries in the attached database to the combobox
	std::vector<int> libIDs;
	{
		g_db->Open();
		g_db->Attach(databaseFile, L"Import");

		SqliteStatement stmt(g_db, "SELECT * FROM Import.Library ORDER BY Name");
		while (stmt.GetNextRecord())
		{
			Library lib(&stmt);
			NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle:NSFromW(lib.WGetName())
			                                            action:nil keyEquivalent:@""];
			[combo.menu addItem:mi];
			libIDs.push_back(lib.GetLibraryID());
		}
		stmt.Finalize();

		g_db->Detach(L"Import");
		g_db->Close();
	}
	if (!libIDs.empty())
		[combo selectItemAtIndex:0];

	std::wstring dbFile = databaseFile;
	target.onOK = ^BOOL {
		NSInteger item = combo.indexOfSelectedItem;
		if (item < 0 || item >= (NSInteger)libIDs.size())
		{
			MsgBox("No library selected");
			return NO;
		}

		// Import the data
		g_db->Open();
		g_db->ImportLibrary(dbFile.c_str(), libIDs[(size_t)item]);
		g_db->Close();
		return YES;
	};

	AddButton(v, @"Cancel", target, @selector(cancelClicked:), W - 200, H - 42, 85);
	NSButton *ok = AddButton(v, @"Import", target, @selector(okClicked:), W - 105, H - 42, 85);
	ok.keyEquivalent = @"\r";

	return RunDialog(panel) == NSModalResponseOK;
}

/////////////////////////////////////////////////////////////////////////////
// Options dialog (DlgOptions.cpp)

void ShowOptionsDlg()
{
	const CGFloat W = 430, H = 220;
	NSPanel *panel = MakeDialog(@"Options", W, H);
	NSView *v = panel.contentView;
	SnpModalTarget *target = [[SnpModalTarget alloc] init];
	target.panel = panel;

	NSButton *toolbarIcon = AddCheckbox(v, @"Show Toolbox icon", 14, 16, 200);
	toolbarIcon.state = g_Options->GetToolbarIcon() ? NSControlStateValueOn : NSControlStateValueOff;

	NSButton *indent = AddCheckbox(v, @"Indent snippet", 14, 42, 200);
	indent.state = g_Options->GetIndentSnippet() ? NSControlStateValueOn : NSControlStateValueOff;

	AddLabel(v, @"Path to database:", 14, 78, 200);
	NSTextField *dbFile = AddField(v, 14, 100, W - 70);
	dbFile.stringValue = NSFromW(g_Options->GetDBFile().c_str());

	target.onExtra = ^(id sender) {
		NSOpenPanel *open = [NSOpenPanel openPanel];
		open.allowedFileTypes = @[@"sqlite"];
		open.allowsOtherFileTypes = YES;
		if ([open runModal] == NSModalResponseOK && open.URL != nil)
			dbFile.stringValue = open.URL.path;
	};
	AddButton(v, @"…", target, @selector(extraClicked:), W - 50, 98, 36);

	const bool wasToolbarIcon = g_Options->GetToolbarIcon();
	target.onOK = ^BOOL {
		// Do we need to show a warning that N++ may need to be restarted?
		// (The Windows build compares against the Indent checkbox here — an
		// upstream slip; the toolbar checkbox is what the message is about.)
		const bool nowToolbarIcon = (toolbarIcon.state == NSControlStateValueOn);
		if (wasToolbarIcon != nowToolbarIcon)
			MsgBox("Note that changing the toolbar icon only takes effect after restarting Nextpad++");

		// Put the items back in the options
		g_Options->SetToolbarIcon(nowToolbarIcon);
		g_Options->SetIndentSnippet(indent.state == NSControlStateValueOn);
		g_Options->SetDBFile(WFromNS(dbFile.stringValue));
		return YES;
	};

	AddButton(v, @"Cancel", target, @selector(cancelClicked:), W - 200, H - 42, 85);
	NSButton *ok = AddButton(v, @"OK", target, @selector(okClicked:), W - 105, H - 42, 85);
	ok.keyEquivalent = @"\r";

	RunDialog(panel);
}

/////////////////////////////////////////////////////////////////////////////
// About dialog (DlgAbout.cpp)

void ShowAboutDlg()
{
	NSAlert *alert = [[NSAlert alloc] init];
	alert.messageText = @"Code Snippets plug-in";
	alert.informativeText = [NSString stringWithFormat:
		@"Author: Frank Fesevur\n"
		@"macOS port: Andrew Letov\n"
		@"Version: %s\n"
		@"Using SQLite: %s\n"
		@"Licence: GPL-2\n"
		@"Site: https://www.fesevur.com/nppsnippets",
		VERSION_GIT_STR, sqlite3_libversion()];
	[alert addButtonWithTitle:@"Close"];
	[alert addButtonWithTitle:@"Visit Website"];
	if ([alert runModal] == NSAlertSecondButtonReturn)
		[[NSWorkspace sharedWorkspace] openURL:
			[NSURL URLWithString:@"https://www.fesevur.com/nppsnippets"]];
}
