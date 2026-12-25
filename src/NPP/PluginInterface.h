// NPP/PluginInterface.h — adapter so the vendored engine sources keep their
// Windows include path. Pulls in the macOS plugin interface and defines the
// LangType enum with THIS HOST's values: the host language table ends at
// L_SAS = 93, L_ERRORLIST = 94, so L_EXTERNAL is 95 here (current upstream
// Windows has L_ESCSEQ/L_STTXT before L_EXTERNAL = 97). NewDocumentLang
// values stored in the database round-trip through
// NPPM_GETCURRENTLANGTYPE/NPPM_SETCURRENTLANGTYPE, so the host's numbering
// is authoritative.
#pragma once

#include "Scintilla.h"
#include "NppPluginInterfaceMac.h"

enum LangType {
    L_TEXT = 0, L_PHP, L_C, L_CPP, L_CS, L_OBJC, L_JAVA, L_RC,
    L_HTML, L_XML, L_MAKEFILE, L_PASCAL, L_BATCH, L_INI, L_ASCII, L_USER,
    L_ASP, L_SQL, L_VB, L_JS, L_CSS, L_PERL, L_PYTHON, L_LUA,
    L_TEX, L_FORTRAN, L_BASH, L_FLASH, L_NSIS, L_TCL, L_LISP, L_SCHEME,
    L_ASM, L_DIFF, L_PROPS, L_PS, L_RUBY, L_SMALLTALK, L_VHDL, L_KIX,
    L_AU3, L_CAML, L_ADA, L_VERILOG, L_MATLAB, L_HASKELL, L_INNO,
    L_SEARCHRESULT, L_CMAKE, L_YAML, L_COBOL, L_GUI4CLI, L_D, L_POWERSHELL,
    L_R, L_JSP, L_COFFEESCRIPT, L_JSON, L_JAVASCRIPT, L_FORTRAN_77, L_BAANC,
    L_SREC, L_IHEX, L_TEHEX, L_SWIFT, L_ASN1, L_AVS, L_BLITZBASIC,
    L_PUREBASIC, L_FREEBASIC, L_CSOUND, L_ERLANG, L_ESCRIPT, L_FORTH,
    L_LATEX, L_MMIXAL, L_NIM, L_NNCRONTAB, L_OSCRIPT, L_REBOL, L_REGISTRY,
    L_RUST, L_SPICE, L_TXT2TAGS, L_VISUALPROLOG, L_TYPESCRIPT, L_JSON5,
    L_MSSQL, L_GDSCRIPT, L_HOLLYWOOD, L_GOLANG, L_RAKU, L_TOML, L_SAS,
    L_ERRORLIST, L_EXTERNAL
};

#define IDM_FILE_NEW 41001
