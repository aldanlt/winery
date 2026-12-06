/*
 * pointertest.exe — checks winerypointer.dll inside Wine without touching the screen much.
 * Turns pointer input on (as Unity 6 does), clicks its own window with SendInput and
 * prints which WM_POINTER* messages arrived and what GetPointerInfo returned.
 * Exit code 0 when a pointer down and up with the first button arrived.
 */
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <stdio.h>

static int downs, ups, updates, info_ok;

static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    POINTER_INFO info;
    POINTER_INPUT_TYPE type = 0;
    switch (msg)
    {
    case WM_POINTERDOWN: case WM_POINTERUP: case WM_POINTERUPDATE:
        if (msg == WM_POINTERDOWN) downs++;
        if (msg == WM_POINTERUP) ups++;
        if (msg == WM_POINTERUPDATE) updates++;
        if (GetPointerType(GET_POINTERID_WPARAM(wp), &type) && type == PT_MOUSE &&
            GetPointerInfo(GET_POINTERID_WPARAM(wp), &info))
        {
            if (msg != WM_POINTERUPDATE)
                printf("msg %04x id %u flags %08lx change %d pt %ld,%ld\n", msg, GET_POINTERID_WPARAM(wp),
                       (unsigned long)info.pointerFlags, info.ButtonChangeType, info.ptPixelLocation.x, info.ptPixelLocation.y);
            if (msg == WM_POINTERDOWN && (info.pointerFlags & POINTER_FLAG_FIRSTBUTTON) &&
                info.ButtonChangeType == POINTER_CHANGE_FIRSTBUTTON_DOWN) info_ok++;
        }
        return 0;
    case WM_DESTROY: PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int main(void)
{
    WNDCLASSW wc = { 0 };
    HWND hwnd;
    MSG msg;
    RECT r;
    INPUT in[3] = { 0 };
    DWORD start;
    BOOL enabled;

    enabled = EnableMouseInPointer(TRUE);
    printf("EnableMouseInPointer: %d (error %lu), IsMouseInPointerEnabled: %d\n",
           enabled, GetLastError(), IsMouseInPointerEnabled());

    wc.lpfnWndProc = proc; wc.hInstance = GetModuleHandleW(NULL); wc.lpszClassName = L"pointertest";
    wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    RegisterClassW(&wc);
    hwnd = CreateWindowExW(WS_EX_TOPMOST, L"pointertest", L"pointertest", WS_POPUP | WS_VISIBLE,
                           200, 200, 300, 200, NULL, NULL, wc.hInstance, NULL);
    SetForegroundWindow(hwnd);
    GetWindowRect(hwnd, &r);

    start = GetTickCount();
    while (GetTickCount() - start < 800)
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) { TranslateMessage(&msg); DispatchMessageW(&msg); }

    SetCursorPos((r.left + r.right) / 2, (r.top + r.bottom) / 2);
    in[0].type = INPUT_MOUSE; in[0].mi.dwFlags = MOUSEEVENTF_MOVE; in[0].mi.dx = 1;
    in[1].type = INPUT_MOUSE; in[1].mi.dwFlags = MOUSEEVENTF_LEFTDOWN;
    in[2].type = INPUT_MOUSE; in[2].mi.dwFlags = MOUSEEVENTF_LEFTUP;
    SendInput(3, in, sizeof(INPUT));

    start = GetTickCount();
    while (GetTickCount() - start < 1500)
    {
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) { TranslateMessage(&msg); DispatchMessageW(&msg); }
        Sleep(10);
    }
    DestroyWindow(hwnd);

    printf("pointer down %d, up %d, update %d, GetPointerInfo ok %d\n", downs, ups, updates, info_ok);
    fflush(stdout);
    return downs && ups && info_ok ? 0 : 1;
}
