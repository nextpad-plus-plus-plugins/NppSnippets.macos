// Implementation of the Win32 compatibility shim declared in windows.h.
#include <windows.h>

#include <sys/stat.h>
#include <unistd.h>
#include <cerrno>
#include <fstream>
#include <sstream>
#include <vector>

static DWORD s_lastError = 0;

/////////////////////////////////////////////////////////////////////////////
// UTF-8 <-> UTF-32 (wchar_t on macOS)

std::string NppUtf8FromW(const std::wstring &w)
{
    std::string out;
    out.reserve(w.size() * 2);
    for (wchar_t wc : w)
    {
        uint32_t c = (uint32_t)wc;
        if (c < 0x80)
            out += (char)c;
        else if (c < 0x800)
        {
            out += (char)(0xC0 | (c >> 6));
            out += (char)(0x80 | (c & 0x3F));
        }
        else if (c < 0x10000)
        {
            out += (char)(0xE0 | (c >> 12));
            out += (char)(0x80 | ((c >> 6) & 0x3F));
            out += (char)(0x80 | (c & 0x3F));
        }
        else
        {
            out += (char)(0xF0 | (c >> 18));
            out += (char)(0x80 | ((c >> 12) & 0x3F));
            out += (char)(0x80 | ((c >> 6) & 0x3F));
            out += (char)(0x80 | (c & 0x3F));
        }
    }
    return out;
}

std::wstring NppWFromUtf8(const std::string &u)
{
    std::wstring out;
    out.reserve(u.size());
    size_t i = 0, n = u.size();
    while (i < n)
    {
        unsigned char b = (unsigned char)u[i];
        uint32_t c = 0xFFFD;
        size_t len = 1;
        if (b < 0x80)                { c = b; }
        else if ((b & 0xE0) == 0xC0) { len = 2; c = b & 0x1F; }
        else if ((b & 0xF0) == 0xE0) { len = 3; c = b & 0x0F; }
        else if ((b & 0xF8) == 0xF0) { len = 4; c = b & 0x07; }
        if (len > 1)
        {
            if (i + len > n) { out += (wchar_t)0xFFFD; break; }
            bool ok = true;
            for (size_t k = 1; k < len; k++)
            {
                unsigned char cb = (unsigned char)u[i + k];
                if ((cb & 0xC0) != 0x80) { ok = false; break; }
                c = (c << 6) | (cb & 0x3F);
            }
            if (!ok) { c = 0xFFFD; len = 1; }
        }
        out += (wchar_t)c;
        i += len;
    }
    return out;
}

/////////////////////////////////////////////////////////////////////////////
// MultiByteToWideChar / WideCharToMultiByte (CP_ACP treated as UTF-8)

int MultiByteToWideChar(unsigned, DWORD, const char *mb, int cbMultiByte,
                        WCHAR *wide, int cchWide)
{
    if (!mb) return 0;
    std::string in = (cbMultiByte < 0) ? std::string(mb)
                                       : std::string(mb, mb + cbMultiByte);
    // A positive cb that covers the NUL keeps it, matching Windows.
    std::wstring w = NppWFromUtf8(in);
    if (cbMultiByte < 0)
        w += L'\0';
    int needed = (int)w.size();
    if (cchWide == 0)
        return needed;
    int n = needed < cchWide ? needed : cchWide;
    memcpy(wide, w.data(), (size_t)n * sizeof(WCHAR));
    return n;
}

int WideCharToMultiByte(unsigned, DWORD, const WCHAR *wide, int cchWide,
                        char *mb, int cbMulti, const char *, int *)
{
    if (!wide) return 0;
    std::wstring in = (cchWide < 0) ? std::wstring(wide)
                                    : std::wstring(wide, wide + cchWide);
    std::string u = NppUtf8FromW(in);
    if (cchWide < 0)
        u += '\0';
    int needed = (int)u.size();
    if (cbMulti == 0)
        return needed;
    int n = needed < cbMulti ? needed : cbMulti;
    memcpy(mb, u.data(), (size_t)n);
    return n;
}

/////////////////////////////////////////////////////////////////////////////
// INI profile over a UTF-8 text file

namespace {

struct IniLine { std::string raw; };

static std::vector<std::string> ReadIniLines(const std::string &path)
{
    std::vector<std::string> lines;
    std::ifstream f(path, std::ios::binary);
    std::string line;
    while (std::getline(f, line))
    {
        while (!line.empty() && (line.back() == '\r' || line.back() == '\n'))
            line.pop_back();
        lines.push_back(line);
    }
    return lines;
}

static bool IsSectionHeader(const std::string &l, const std::string &section)
{
    if (l.size() < 2 || l[0] != '[') return false;
    size_t end = l.find(']');
    if (end == std::string::npos) return false;
    return l.substr(1, end - 1) == section;
}

static bool KeyOfLine(const std::string &l, std::string &key, std::string &value)
{
    size_t eq = l.find('=');
    if (eq == std::string::npos) return false;
    key = l.substr(0, eq);
    while (!key.empty() && (key.back() == ' ' || key.back() == '\t')) key.pop_back();
    value = l.substr(eq + 1);
    while (!value.empty() && (value.front() == ' ' || value.front() == '\t'))
        value.erase(value.begin());
    return true;
}

static bool IniLookup(const std::string &path, const std::string &section,
                      const std::string &key, std::string &value)
{
    bool inSection = false;
    for (const std::string &l : ReadIniLines(path))
    {
        if (!l.empty() && l[0] == '[')
        {
            inSection = IsSectionHeader(l, section);
            continue;
        }
        if (!inSection) continue;
        std::string k, v;
        if (KeyOfLine(l, k, v) && k == key) { value = v; return true; }
    }
    return false;
}

} // namespace

unsigned GetPrivateProfileInt(LPCWSTR section, LPCWSTR key, int def, LPCWSTR file)
{
    std::string v;
    if (!IniLookup(NppUtf8FromW(file), NppUtf8FromW(section), NppUtf8FromW(key), v))
        return (unsigned)def;
    return (unsigned)atoi(v.c_str());
}

DWORD GetPrivateProfileString(LPCWSTR section, LPCWSTR key, LPCWSTR def,
                              LPWSTR out, DWORD cchOut, LPCWSTR file)
{
    std::string v;
    std::wstring wv;
    if (IniLookup(NppUtf8FromW(file), NppUtf8FromW(section), NppUtf8FromW(key), v))
        wv = NppWFromUtf8(v);
    else
        wv = def ? def : L"";
    if (!out || cchOut == 0) return 0;
    size_t n = wv.size() < (size_t)cchOut - 1 ? wv.size() : (size_t)cchOut - 1;
    memcpy(out, wv.data(), n * sizeof(WCHAR));
    out[n] = 0;
    return (DWORD)n;
}

int WritePrivateProfileString(LPCWSTR section, LPCWSTR key, LPCWSTR value,
                              LPCWSTR file)
{
    std::string path = NppUtf8FromW(file);
    std::string sec = NppUtf8FromW(section);
    std::string k = NppUtf8FromW(key);
    std::string v = value ? NppUtf8FromW(value) : std::string();

    std::vector<std::string> lines = ReadIniLines(path);
    bool inSection = false, done = false;
    size_t sectionEnd = lines.size();
    bool sectionFound = false;

    for (size_t i = 0; i < lines.size() && !done; i++)
    {
        const std::string &l = lines[i];
        if (!l.empty() && l[0] == '[')
        {
            if (inSection) { sectionEnd = i; break; }
            inSection = IsSectionHeader(l, sec);
            if (inSection) sectionFound = true;
            continue;
        }
        if (!inSection) continue;
        std::string lk, lv;
        if (KeyOfLine(l, lk, lv) && lk == k)
        {
            lines[i] = k + "=" + v;
            done = true;
        }
    }
    if (!done)
    {
        if (!sectionFound)
        {
            lines.push_back("[" + sec + "]");
            lines.push_back(k + "=" + v);
        }
        else
        {
            // Append at the end of the found section.
            size_t insertAt = sectionEnd;
            if (!inSection)
            {
                // Section came before a later header; find its real end again.
                insertAt = lines.size();
                bool in2 = false;
                for (size_t i = 0; i < lines.size(); i++)
                {
                    const std::string &l = lines[i];
                    if (!l.empty() && l[0] == '[')
                    {
                        if (in2) { insertAt = i; break; }
                        in2 = IsSectionHeader(l, sec);
                    }
                }
            }
            lines.insert(lines.begin() + (long)insertAt, k + "=" + v);
        }
    }

    std::ofstream f(path, std::ios::binary | std::ios::trunc);
    if (!f.good()) return 0;
    for (const std::string &l : lines)
        f << l << "\n";
    return 1;
}

/////////////////////////////////////////////////////////////////////////////
// File helpers

int PathFileExists(LPCWSTR path)
{
    if (!path) return 0;
    std::string p = NppUtf8FromW(path);
    if (p.empty()) return 0;
    struct stat st{};
    return stat(p.c_str(), &st) == 0 ? 1 : 0;
}

int CopyFile(LPCWSTR from, LPCWSTR to, int failIfExists)
{
    std::string src = NppUtf8FromW(from);
    std::string dst = NppUtf8FromW(to);
    struct stat st{};
    if (failIfExists && stat(dst.c_str(), &st) == 0)
        return 0;
    std::ifstream in(src, std::ios::binary);
    if (!in.good()) return 0;
    std::ofstream out(dst, std::ios::binary | std::ios::trunc);
    if (!out.good()) return 0;
    out << in.rdbuf();
    return out.good() ? 1 : 0;
}

int DeleteFile(LPCWSTR path)
{
    std::string p = NppUtf8FromW(path);
    if (unlink(p.c_str()) == 0)
    {
        s_lastError = 0;
        return 1;
    }
    s_lastError = (errno == ENOENT) ? ERROR_FILE_NOT_FOUND : 1;
    return 0;
}

DWORD GetLastError(void)
{
    return s_lastError;
}
