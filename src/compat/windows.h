// windows.h — macOS compatibility shim for the vendored NppSnippets engine
// (Snippets/Library/SnippetsDB/SqliteDB/Options). Provides exactly the Win32
// surface those files use, on top of NppPluginInterfaceMac.h, so they compile
// unchanged. WCHAR is wchar_t (32-bit UTF-32 on macOS); the CP_UTF8/CP_ACP
// conversions both convert to/from UTF-8, which is what the host and
// Scintilla speak.
#pragma once

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cwchar>
#include <string>

#include "Scintilla.h"
#include "NppPluginInterfaceMac.h"

typedef wchar_t        WCHAR;
typedef const WCHAR   *LPCWSTR;
typedef const WCHAR   *LPCWCH;
typedef WCHAR         *LPWSTR;
typedef const char    *LPCSTR;
typedef char          *LPSTR;
typedef uint32_t       DWORD;
typedef void          *HWND;
typedef void          *HINSTANCE;

#ifndef MAX_PATH
#define MAX_PATH  1024
#endif
#ifndef _MAX_PATH
#define _MAX_PATH MAX_PATH
#endif

#define ZeroMemory(p, n) memset((p), 0, (n))
#define UNREFERENCED_PARAMETER(x) (void)(x)
#ifndef _countof
#define _countof(a) (sizeof(a) / sizeof((a)[0]))
#endif
#define _snprintf snprintf

#define CP_ACP  0
#define CP_UTF8 65001

#define ERROR_FILE_NOT_FOUND 2

// UTF-8 <-> wchar_t conversions with MultiByteToWideChar/WideCharToMultiByte
// calling conventions (cb/cch of -1 = NUL-terminated input incl. the NUL in
// the output; out size 0 = return the required count).
int MultiByteToWideChar(unsigned codePage, DWORD flags, const char *mb,
                        int cbMultiByte, WCHAR *wide, int cchWide);
int WideCharToMultiByte(unsigned codePage, DWORD flags, const WCHAR *wide,
                        int cchWide, char *mb, int cbMulti,
                        const char *defaultChar, int *usedDefaultChar);

// std::string/std::wstring helpers used by the macOS-side sources.
std::string  NppUtf8FromW(const std::wstring &w);
std::wstring NppWFromUtf8(const std::string &u);

// INI profile emulation over a UTF-8 file (path is a wide string).
unsigned GetPrivateProfileInt(LPCWSTR section, LPCWSTR key, int def, LPCWSTR file);
DWORD GetPrivateProfileString(LPCWSTR section, LPCWSTR key, LPCWSTR def,
                              LPWSTR out, DWORD cchOut, LPCWSTR file);
int WritePrivateProfileString(LPCWSTR section, LPCWSTR key, LPCWSTR value,
                              LPCWSTR file);

// File helpers.
int   PathFileExists(LPCWSTR path);
int   CopyFile(LPCWSTR from, LPCWSTR to, int failIfExists);
int   DeleteFile(LPCWSTR path);
DWORD GetLastError(void);
