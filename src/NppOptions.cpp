/////////////////////////////////////////////////////////////////////////////
//                                                                         //
//  NppSnippets - Code Snippets plugin for Notepad++                       //
//  Copyright (C) 2010-2020 Frank Fesevur                                  //
//  macOS port: the constructor asks NPPM_GETPLUGINSCONFIGDIR with a       //
//  UTF-8 buffer (the macOS host writes char*, and it has no NULL-lParam   //
//  length query); the Get/Write profile helpers are otherwise verbatim    //
//  over the shim's INI implementation.                                    //
//                                                                         //
//  This program is free software; you can redistribute it and/or modify   //
//  it under the terms of the GNU General Public License as published by   //
//  the Free Software Foundation; either version 2 of the License, or      //
//  (at your option) any later version.                                    //
//                                                                         //
/////////////////////////////////////////////////////////////////////////////

#include <windows.h>
#include "NppOptions.h"
#include "NPP/PluginInterface.h"
#include "NppSnippets.h"

/////////////////////////////////////////////////////////////////////////////
// Constructor

NppOptions::NppOptions() noexcept
{
	// Get the directory from NP++ and add the filename of the settings file
	char szPath[MAX_PATH];
	szPath[0] = 0;
	g_nppData._sendMessage(g_nppData._nppHandle, NPPM_GETPLUGINSCONFIGDIR, MAX_PATH, (LPARAM) szPath);

	_IniPath = NppWFromUtf8(szPath);
	_IniPath += L"/";
	_IniPath += NppWFromUtf8(getName());
	_IniPath += L".ini";
}

//////////////////////////////////////////////////////////////////////////////
// Constructor with .ini filename

NppOptions::NppOptions(std::wstring filename)
{
	// Get the directory from NP++ and add the filename of the settings file
	char szPath[MAX_PATH];
	szPath[0] = 0;
	g_nppData._sendMessage(g_nppData._nppHandle, NPPM_GETPLUGINSCONFIGDIR, MAX_PATH, (LPARAM) szPath);

	_IniPath = NppWFromUtf8(szPath);
	_IniPath += L"/";
	_IniPath += filename;
}

/////////////////////////////////////////////////////////////////////////////
// Read a boolean from the ini file

bool NppOptions::GetBool(const WCHAR* szAppName, const WCHAR* szKeyName, const bool def) noexcept
{
	return(GetPrivateProfileInt(szAppName, szKeyName, def ? 1 : 0, _IniPath.c_str()) > 0);
}

/////////////////////////////////////////////////////////////////////////////
// Read a int from the ini file

int NppOptions::GetInt(const WCHAR* szAppName, const WCHAR* szKeyName, const int def) noexcept
{
	return GetPrivateProfileInt(szAppName, szKeyName, def, _IniPath.c_str());
}

/////////////////////////////////////////////////////////////////////////////
// Read a string from the ini file

std::wstring NppOptions::GetString(const WCHAR* szAppName, const WCHAR* szKeyName, const WCHAR* def) noexcept
{
	WCHAR szRet[_MAX_PATH];
	GetPrivateProfileString(szAppName, szKeyName, def, szRet, _MAX_PATH, _IniPath.c_str());
	return szRet;
}

/////////////////////////////////////////////////////////////////////////////
// Write a boolean to the ini file

void NppOptions::WriteBool(const WCHAR* szAppName, const WCHAR* szKeyName, const bool val) noexcept
{
	WritePrivateProfileString(szAppName, szKeyName, val ? L"1" : L"0", _IniPath.c_str());
}

/////////////////////////////////////////////////////////////////////////////
// Write an integer to the ini file

void NppOptions::WriteInt(const WCHAR* szAppName, const WCHAR* szKeyName, const int val) noexcept
{
	WCHAR temp[256];
	swprintf(temp, _countof(temp), L"%d", val);
	WritePrivateProfileString(szAppName, szKeyName, temp, _IniPath.c_str());
}

/////////////////////////////////////////////////////////////////////////////
// Write a string to the ini file

void NppOptions::WriteString(const WCHAR* szAppName, const WCHAR* szKeyName, const WCHAR* val) noexcept
{
	WritePrivateProfileString(szAppName, szKeyName, val, _IniPath.c_str());
}
