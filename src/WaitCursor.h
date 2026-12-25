// WaitCursor — no-op on macOS (AppKit has no application-wide wait cursor;
// the engine's uses are all sub-second). Keeps the vendored call sites
// unchanged.
#pragma once

class WaitCursor
{
public:
    WaitCursor(bool show = true) { (void)show; }
    void Show() {}
};
