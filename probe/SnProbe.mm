// Throwaway in-app probe for NppSnippets.macos. Log: sn-probe.log.
// Self-driving: finds the plugin's panel views by class name (in-process),
// drives the menu via the NSApp.mainMenu walk, triggers no modal dialogs.
#import <Cocoa/Cocoa.h>
#include "Scintilla.h"
#include "NppPluginInterfaceMac.h"
#include <cstdio>
#include <cstring>
#include <string>
#include <sys/stat.h>

static NppData g_npp;
static FILE *g_log = nullptr;
static int g_fail = 0;

#define DIR_ "/tmp/claude-502/cs-probe"
#define F_SN DIR_ "/sn-test.html"

static void P(bool ok, const char *what) {
    if (!ok) g_fail++;
    fprintf(g_log, "[%s] %s\n", ok ? "PASS" : "FAIL", what);
    fflush(g_log);
}
static intptr_t npp(uint32_t msg, uintptr_t w = 0, intptr_t l = 0) {
    return g_npp._sendMessage(g_npp._nppHandle, msg, w, l);
}
static intptr_t sci(uint32_t msg, uintptr_t w = 0, intptr_t l = 0) {
    return g_npp._sendMessage(g_npp._scintillaMainHandle, msg, w, l);
}
static void touch(const char *p) { FILE *f = fopen(p, "w"); if (f) fclose(f); }

static void runStep(int step);
static void next(int step, double delay) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ runStep(step); });
}

static std::string curText() {
    intptr_t len = sci(SCI_GETTEXTLENGTH);
    std::string s((size_t)len + 1, '\0');
    sci(SCI_GETTEXT, (uintptr_t)len + 1, (intptr_t)s.data());
    s.resize((size_t)len);
    return s;
}

// Find the first view of the given class anywhere in any window.
static NSView *findViewOfClass(NSString *cls) {
    Class k = NSClassFromString(cls);
    if (!k) return nil;
    for (NSWindow *w in [NSApp windows]) {
        if (!w.contentView) continue;
        NSMutableArray *stack = [NSMutableArray arrayWithObject:w.contentView];
        while (stack.count) {
            NSView *v = stack.lastObject;
            [stack removeLastObject];
            if ([v isKindOfClass:k]) return v;
            for (NSView *sub in v.subviews) [stack addObject:sub];
        }
    }
    return nil;
}

static NSTableView *snipTable() { return (NSTableView *)findViewOfClass(@"SnpTableView"); }
static NSPopUpButton *snipCombo() { return (NSPopUpButton *)findViewOfClass(@"SnpPopUpButton"); }
static NSTextField *snipFilter() {
    NSPopUpButton *combo = snipCombo();
    if (!combo) return nil;
    for (NSView *v in combo.superview.subviews)
        if ([v isKindOfClass:[NSTextField class]]) return (NSTextField *)v;
    return nil;
}

static NSString *cellText(NSTableView *tv, NSInteger row) {
    NSView *cell = [tv viewAtColumn:0 row:row makeIfNecessary:YES];
    if ([cell isKindOfClass:[NSTableCellView class]])
        return ((NSTableCellView *)cell).textField.stringValue ?: @"";
    return @"";
}

static NSInteger rowNamed(NSTableView *tv, NSString *name) {
    for (NSInteger r = 0; r < tv.numberOfRows; r++)
        if ([cellText(tv, r) isEqualToString:name]) return r;
    return -1;
}

static void selectComboTitle(NSString *title) {
    NSPopUpButton *combo = snipCombo();
    NSInteger idx = [combo indexOfItemWithTitle:title];
    if (idx < 0) { fprintf(g_log, "  combo item '%s' missing\n", title.UTF8String); return; }
    [combo selectItemAtIndex:idx];
    [NSApp sendAction:combo.action to:combo.target from:combo];
}

static void setFilter(NSString *text) {
    NSTextField *filter = snipFilter();
    filter.stringValue = text;
    NSNotification *note = [NSNotification notificationWithName:NSControlTextDidChangeNotification
                                                          object:filter];
    [(id<NSTextFieldDelegate>)filter.delegate controlTextDidChange:note];
}

static void insertSelectedRow() {
    NSTableView *tv = snipTable();
    [NSApp sendAction:tv.doubleAction to:tv.target from:tv];
}

static std::string cfgPath(const char *leaf) {
    char cfg[1024];
    cfg[0] = 0;
    npp(NPPM_GETPLUGINSCONFIGDIR, 1024, (intptr_t)cfg);
    return std::string(cfg) + "/" + leaf;
}

static void runStep(int step) {
    switch (step) {
    case 0: {
        g_log = fopen(DIR_ "/sn-probe.log", "w");
        if (!g_log) return;

        // Panel should have auto-shown at READY (ini Show default = true),
        // copying the template DB into the config dir on first use.
        struct stat st{};
        P(stat(cfgPath("NppSnippets.sqlite").c_str(), &st) == 0,
          "template DB copied to Config/NppSnippets.sqlite");
        P(snipTable() != nil, "panel visible after NPPN_READY (Show default)");

        // Open the HTML fixture
        FILE *f = fopen(F_SN, "w");
        if (f) { fputs("hello", f); fclose(f); }
        P(npp(NPPM_DOOPEN, 0, (intptr_t)F_SN) == 1, "DOOPEN sn-test.html");
        next(1, 1.2);
        break;
    }
    case 1: {
        // HTML buffer active: combo = 11 libraries, LangLastUsed(8) selects HTML Tags
        NSPopUpButton *combo = snipCombo();
        fprintf(g_log, "  combo count=%ld selected='%s'\n",
                (long)combo.numberOfItems, combo.titleOfSelectedItem.UTF8String);
        P(combo.numberOfItems == 11, "11 libraries listed for the HTML language");
        P([combo.titleOfSelectedItem isEqualToString:@"HTML Tags"],
          "LangLastUsed selects 'HTML Tags'");

        NSTableView *tv = snipTable();
        fprintf(g_log, "  rows=%ld\n", (long)tv.numberOfRows);
        P(tv.numberOfRows == 59, "59 snippets in HTML Tags");

        // Theme: table background equals editor STYLE_DEFAULT background
        int back = (int)sci(SCI_STYLEGETBACK, STYLE_DEFAULT);
        NSColor *c = [tv.backgroundColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        int br = (int)lround(c.redComponent * 255);
        int bg = (int)lround(c.greenComponent * 255);
        int bb = (int)lround(c.blueComponent * 255);
        bool themeOK = br == (back & 0xFF) && bg == ((back >> 8) & 0xFF) && bb == ((back >> 16) & 0xFF);
        fprintf(g_log, "  theme back=0x%06x table=(%d,%d,%d)\n", back, br, bg, bb);
        P(themeOK, "snippet list follows the editor background color");

        // Filter
        setFilter(@"Anchor");
        next(2, 0.5);
        break;
    }
    case 2: {
        NSTableView *tv = snipTable();
        fprintf(g_log, "  filtered rows=%ld: '%s' '%s'\n", (long)tv.numberOfRows,
                tv.numberOfRows > 0 ? cellText(tv, 0).UTF8String : "",
                tv.numberOfRows > 1 ? cellText(tv, 1).UTF8String : "");
        P(tv.numberOfRows == 2, "filter 'Anchor' leaves 2 snippets");
        bool allMatch = true;
        for (NSInteger r = 0; r < tv.numberOfRows; r++)
            if (![cellText(tv, r) containsString:@"Anchor"]) allMatch = false;
        P(allMatch, "filtered rows all match the filter");

        setFilter(@"");
        next(3, 0.5);
        break;
    }
    case 3: {
        NSTableView *tv = snipTable();
        P(tv.numberOfRows == 59, "clearing the filter restores 59 rows");

        // Select all of "hello" and insert "Anchor - Text" around it
        sci(SCI_SETSEL, 0, 5);
        NSInteger r = rowNamed(tv, @"Anchor - Text");
        P(r >= 0, "'Anchor - Text' found in the list");
        [tv selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r]
          byExtendingSelection:NO];
        insertSelectedRow();
        next(4, 0.6);
        break;
    }
    case 4: {
        std::string t = curText();
        fprintf(g_log, "  text='%s' anchor=%ld pos=%ld\n", t.c_str(),
                (long)sci(SCI_GETANCHOR), (long)sci(SCI_GETCURRENTPOS));
        P(t == "<a href=\"#\">hello</a>", "snippet wrapped the selection");
        P(sci(SCI_GETANCHOR) == 12 && sci(SCI_GETCURRENTPOS) == 17,
          "selection restored between before/after parts");

        // The whole insert is one undo action
        sci(SCI_UNDO);
        std::string u = curText();
        P(u == "hello", "insert undoes as a single action");

        // New-document snippet: Templates -> HTML (NewDocument=1, lang 8)
        selectComboTitle(@"Templates");
        next(5, 0.6);
        break;
    }
    case 5: {
        NSTableView *tv = snipTable();
        fprintf(g_log, "  Templates rows=%ld\n", (long)tv.numberOfRows);
        P(tv.numberOfRows == 9, "Templates library lists 9 snippets");
        NSInteger r = rowNamed(tv, @"HTML");
        P(r >= 0, "'HTML' template found");
        [tv selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r]
          byExtendingSelection:NO];
        insertSelectedRow();
        next(6, 1.2);
        break;
    }
    case 6: {
        std::string t = curText();
        int lang = -1;
        npp(NPPM_GETCURRENTLANGTYPE, 0, (intptr_t)&lang);
        fprintf(g_log, "  newdoc len=%zu lang=%d head='%.20s'\n", t.size(), lang, t.c_str());
        P(t.rfind("<!DOCTYPE html>", 0) == 0 && t.find("</html>") != std::string::npos,
          "new-document snippet landed in a fresh buffer");
        P(lang == 8, "new document got the HTML language (1.1.5 host)");

        // Close the new document (not dirty for the host after a savepoint)
        sci(SCI_SETSAVEPOINT);
        npp(NPPM_MENUCOMMAND, 0, 41003 /*IDM_FILE_CLOSE*/);
        next(7, 0.8);
        break;
    }
    case 7: {
        // Re-activate and close the fixture
        npp(NPPM_DOOPEN, 0, (intptr_t)F_SN);
        next(8, 0.6);
        break;
    }
    case 8: {
        sci(SCI_SETSAVEPOINT);
        npp(NPPM_MENUCOMMAND, 0, 41003 /*IDM_FILE_CLOSE*/);
        next(9, 0.8);
        break;
    }
    case 9: {
        // Toggle the panel off through the plugin menu
        NSMenu *plugins = nil;
        for (NSMenuItem *top in [NSApp mainMenu].itemArray)
            if ([top.submenu.title isEqualToString:@"Plugins"]) { plugins = top.submenu; break; }
        NSMenuItem *toggle = nil;
        for (NSMenuItem *mi in plugins.itemArray) {
            NSMenu *sub = mi.submenu;
            if (!sub) continue;
            bool ours = false;
            for (NSMenuItem *s in sub.itemArray)
                if ([s.title isEqualToString:@"Focus Filter Snippets"]) { ours = true; break; }
            if (!ours) continue;
            for (NSMenuItem *s in sub.itemArray)
                if ([s.title isEqualToString:@"Snippets"]) { toggle = s; break; }
            break;
        }
        P(toggle != nil, "Snippets toggle found in the Plugins menu");
        if (toggle)
            [NSApp sendAction:toggle.action to:toggle.target from:toggle];
        next(10, 0.8);
        break;
    }
    case 10: {
        NSTableView *tv = snipTable();
        bool hidden = (tv == nil) || tv.hiddenOrHasHiddenAncestor || tv.window == nil
                      || !tv.window.visible;
        fprintf(g_log, "  after toggle: table=%p hidden=%d\n", tv, hidden ? 1 : 0);
        P(hidden, "menu toggle hides the panel");

        fprintf(g_log, "RESULT: %s\n", g_fail == 0 ? "ALL PASS" : "FAILURES");
        fclose(g_log);
        g_log = nullptr;
        touch(DIR_ "/sn-probe-done");
        break;
    }
    }
}

static void noop(void) {}
static FuncItem g_items[1];

NPP_EXPORT void setInfo(struct NppData d) { g_npp = d; }
NPP_EXPORT const char *getName(void) { return "SnProbe"; }
NPP_EXPORT FuncItem *getFuncsArray(int *count) {
    strncpy(g_items[0]._itemName, "SnProbe noop", sizeof(g_items[0]._itemName) - 1);
    g_items[0]._pFunc = noop;
    *count = 1;
    return g_items;
}
NPP_EXPORT void beNotified(SCNotification *n) {
    if (n && n->nmhdr.code == NPPN_READY) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ runStep(0); });
    }
}
NPP_EXPORT intptr_t messageProc(uint32_t, uintptr_t, intptr_t) { return 1; }
