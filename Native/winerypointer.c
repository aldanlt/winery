/*
 * winerypointer.dll — mouse input for programs that read the mouse as a "pointer".
 *
 * Programs made with Unity 6 (and some others) call EnableMouseInPointer(TRUE) and then
 * read the mouse only from WM_POINTER* messages and GetPointerInfo(). Wine implements
 * EnableMouseInPointer as a stub that fails, never sends WM_POINTER* for the mouse,
 * and the program ignores every click (Wine bug 53847).
 *
 * Loaded into a program by winerylaunch.exe, this DLL replaces the pointer functions
 * of user32 in the process (import tables of every loaded module, plus user32's export
 * table for modules loaded later) and, once the program turns pointer input on, sends
 * WM_POINTERDOWN/UP/UPDATE/WHEEL for every mouse message, as Windows does. It follows
 * Rémi Bernon's patch on that bug. If Wine's own EnableMouseInPointer works, the DLL
 * steps aside and changes nothing.
 */
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <psapi.h>
#include <tlhelp32.h>

#ifndef WM_POINTERUPDATE
#define WM_POINTERUPDATE 0x0245
#define WM_POINTERDOWN   0x0246
#define WM_POINTERUP     0x0247
#endif
#ifndef WM_POINTERWHEEL
#define WM_POINTERWHEEL  0x024E
#define WM_POINTERHWHEEL 0x024F
#endif

#define MOUSE_POINTER_ID 1

typedef BOOL (WINAPI *EnableMouseInPointer_t)(BOOL);
typedef BOOL (WINAPI *IsMouseInPointerEnabled_t)(void);
typedef BOOL (WINAPI *GetPointerType_t)(UINT32, POINTER_INPUT_TYPE *);
typedef BOOL (WINAPI *GetPointerInfo_t)(UINT32, POINTER_INFO *);
typedef BOOL (WINAPI *GetPointerFrameInfo_t)(UINT32, UINT32 *, POINTER_INFO *);
typedef BOOL (WINAPI *GetPointerInfoHistory_t)(UINT32, UINT32 *, POINTER_INFO *);
typedef BOOL (WINAPI *GetPointerFrameInfoHistory_t)(UINT32, UINT32 *, UINT32 *, POINTER_INFO *);

static EnableMouseInPointer_t       real_EnableMouseInPointer;
static IsMouseInPointerEnabled_t    real_IsMouseInPointerEnabled;
static GetPointerType_t             real_GetPointerType;
static GetPointerInfo_t             real_GetPointerInfo;
static GetPointerFrameInfo_t        real_GetPointerFrameInfo;
static GetPointerInfoHistory_t      real_GetPointerInfoHistory;
static GetPointerFrameInfoHistory_t real_GetPointerFrameInfoHistory;

/* -1: not called yet, 0: off, 1: on (we emulate), 2: Wine handles it itself */
static volatile LONG mode = -1;
static CRITICAL_SECTION lock;
static POINTER_INFO frame;
static BOOL frame_valid;

/* ---------------------------------------------------------------- pointer frames */

static POINTER_FLAGS buttons_from_keys(WPARAM keys)
{
    POINTER_FLAGS f = 0;
    if (keys & MK_LBUTTON)  f |= POINTER_FLAG_FIRSTBUTTON;
    if (keys & MK_RBUTTON)  f |= POINTER_FLAG_SECONDBUTTON;
    if (keys & MK_MBUTTON)  f |= POINTER_FLAG_THIRDBUTTON;
    if (keys & MK_XBUTTON1) f |= POINTER_FLAG_FOURTHBUTTON;
    if (keys & MK_XBUTTON2) f |= POINTER_FLAG_FIFTHBUTTON;
    return f;
}

static DWORD key_states(WPARAM keys)
{
    DWORD k = 0;
    if (keys & MK_SHIFT)   k |= POINTER_MOD_SHIFT;
    if (keys & MK_CONTROL) k |= POINTER_MOD_CTRL;
    return k;
}

/* Builds the pointer frame for a mouse message and sends the matching WM_POINTER* message. */
static void emulate_pointer(const MSG *msg)
{
    UINT message = 0;
    POINTER_BUTTON_CHANGE_TYPE change = POINTER_CHANGE_NONE;
    POINTER_FLAGS flags = POINTER_FLAG_INRANGE | POINTER_FLAG_PRIMARY;
    WPARAM keys = LOWORD(msg->wParam);
    WORD xbutton = HIWORD(msg->wParam);
    INT32 wheel = 0;
    LARGE_INTEGER counter;
    WPARAM wparam;

    switch (msg->message)
    {
    case WM_MOUSEMOVE:
        message = WM_POINTERUPDATE; flags |= POINTER_FLAG_UPDATE; break;
    case WM_LBUTTONDOWN: case WM_LBUTTONDBLCLK:
        message = WM_POINTERDOWN; flags |= POINTER_FLAG_DOWN; change = POINTER_CHANGE_FIRSTBUTTON_DOWN; break;
    case WM_RBUTTONDOWN: case WM_RBUTTONDBLCLK:
        message = WM_POINTERDOWN; flags |= POINTER_FLAG_DOWN; change = POINTER_CHANGE_SECONDBUTTON_DOWN; break;
    case WM_MBUTTONDOWN: case WM_MBUTTONDBLCLK:
        message = WM_POINTERDOWN; flags |= POINTER_FLAG_DOWN; change = POINTER_CHANGE_THIRDBUTTON_DOWN; break;
    case WM_XBUTTONDOWN: case WM_XBUTTONDBLCLK:
        message = WM_POINTERDOWN; flags |= POINTER_FLAG_DOWN;
        change = xbutton == XBUTTON2 ? POINTER_CHANGE_FIFTHBUTTON_DOWN : POINTER_CHANGE_FOURTHBUTTON_DOWN; break;
    case WM_LBUTTONUP:
        message = WM_POINTERUP; flags |= POINTER_FLAG_UP; change = POINTER_CHANGE_FIRSTBUTTON_UP; break;
    case WM_RBUTTONUP:
        message = WM_POINTERUP; flags |= POINTER_FLAG_UP; change = POINTER_CHANGE_SECONDBUTTON_UP; break;
    case WM_MBUTTONUP:
        message = WM_POINTERUP; flags |= POINTER_FLAG_UP; change = POINTER_CHANGE_THIRDBUTTON_UP; break;
    case WM_XBUTTONUP:
        message = WM_POINTERUP; flags |= POINTER_FLAG_UP;
        change = xbutton == XBUTTON2 ? POINTER_CHANGE_FIFTHBUTTON_UP : POINTER_CHANGE_FOURTHBUTTON_UP; break;
    case WM_MOUSEWHEEL:
        message = WM_POINTERWHEEL; flags |= POINTER_FLAG_WHEEL; wheel = (SHORT)HIWORD(msg->wParam); break;
    case WM_MOUSEHWHEEL:
        message = WM_POINTERHWHEEL; flags |= POINTER_FLAG_HWHEEL; wheel = (SHORT)HIWORD(msg->wParam); break;
    default:
        return;
    }
    if (!msg->hwnd) return;

    /* The key state in a mouse message already includes the change it reports. */
    flags |= buttons_from_keys(keys);
    if (flags & (POINTER_FLAG_FIRSTBUTTON | POINTER_FLAG_SECONDBUTTON | POINTER_FLAG_THIRDBUTTON |
                 POINTER_FLAG_FOURTHBUTTON | POINTER_FLAG_FIFTHBUTTON))
        flags |= POINTER_FLAG_INCONTACT;

    QueryPerformanceCounter(&counter);

    EnterCriticalSection(&lock);
    if (!frame_valid) flags |= POINTER_FLAG_NEW;
    frame.pointerType = PT_MOUSE;
    frame.pointerId = MOUSE_POINTER_ID;
    frame.frameId++;
    frame.pointerFlags = flags;
    frame.sourceDevice = INVALID_HANDLE_VALUE;
    frame.hwndTarget = msg->hwnd;
    frame.ptPixelLocation = msg->pt;
    frame.ptHimetricLocation = msg->pt;
    frame.ptPixelLocationRaw = msg->pt;
    frame.ptHimetricLocationRaw = msg->pt;
    frame.dwTime = msg->time;
    frame.historyCount = 1;
    frame.InputData = wheel;
    frame.dwKeyStates = key_states(keys);
    frame.PerformanceCount = counter.QuadPart;
    frame.ButtonChangeType = change;
    frame_valid = TRUE;
    LeaveCriticalSection(&lock);

    /* HIWORD(wParam): the POINTER_MESSAGE_FLAG_* bits (low word of the pointer flags), or the wheel delta. */
    if (message == WM_POINTERWHEEL || message == WM_POINTERHWHEEL)
        wparam = MAKEWPARAM(MOUSE_POINTER_ID, (WORD)(SHORT)wheel);
    else
        wparam = MAKEWPARAM(MOUSE_POINTER_ID, (WORD)(flags & 0xFFFF));
    SendMessageW(msg->hwnd, message, wparam, MAKELPARAM(msg->pt.x, msg->pt.y));
}

static LRESULT CALLBACK getmessage_hook(int code, WPARAM wparam, LPARAM lparam)
{
    if (code == HC_ACTION && wparam == PM_REMOVE && mode == 1)
        emulate_pointer((const MSG *)lparam);
    return CallNextHookEx(NULL, code, wparam, lparam);
}

/* Watches the messages of every thread of the process (thread hooks: nothing is loaded elsewhere). */
static DWORD hooked_threads[256];
static int hooked_count;

static void hook_thread(DWORD tid)
{
    int i;
    EnterCriticalSection(&lock);
    for (i = 0; i < hooked_count; i++) if (hooked_threads[i] == tid) break;
    if (i == hooked_count && hooked_count < (int)ARRAYSIZE(hooked_threads) &&
        SetWindowsHookExW(WH_GETMESSAGE, getmessage_hook, NULL, tid))
        hooked_threads[hooked_count++] = tid;
    LeaveCriticalSection(&lock);
}

static void hook_all_threads(void)
{
    DWORD pid = GetCurrentProcessId();
    THREADENTRY32 te;
    HANDLE snap;

    hook_thread(GetCurrentThreadId());
    snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
    if (snap == INVALID_HANDLE_VALUE) return;
    te.dwSize = sizeof(te);
    if (Thread32First(snap, &te))
        do { if (te.th32OwnerProcessID == pid) hook_thread(te.th32ThreadID); } while (Thread32Next(snap, &te));
    CloseHandle(snap);
}

/* ---------------------------------------------------------------- replacements */

static BOOL WINAPI my_EnableMouseInPointer(BOOL enable)
{
    BOOL ok;
    if (mode != -1) { SetLastError(ERROR_ACCESS_DENIED); return FALSE; }

    /* A Wine that implements it does the work itself. */
    ok = real_EnableMouseInPointer && real_EnableMouseInPointer(enable);
    if (ok) { InterlockedExchange(&mode, 2); return TRUE; }

    if (InterlockedCompareExchange(&mode, enable ? 1 : 0, -1) != -1)
    {
        SetLastError(ERROR_ACCESS_DENIED);
        return FALSE;
    }
    if (enable) hook_all_threads();
    SetLastError(ERROR_SUCCESS);
    return TRUE;
}

static BOOL WINAPI my_IsMouseInPointerEnabled(void)
{
    if (mode == 2) return real_IsMouseInPointerEnabled ? real_IsMouseInPointerEnabled() : FALSE;
    return mode == 1;
}

static BOOL WINAPI my_GetPointerType(UINT32 id, POINTER_INPUT_TYPE *type)
{
    if (mode == 1 && id == MOUSE_POINTER_ID)
    {
        if (!type) { SetLastError(ERROR_INVALID_PARAMETER); return FALSE; }
        *type = PT_MOUSE;
        return TRUE;
    }
    return real_GetPointerType ? real_GetPointerType(id, type) : FALSE;
}

static BOOL copy_frame(UINT32 id, POINTER_INFO *info)
{
    BOOL ok = FALSE;
    EnterCriticalSection(&lock);
    if (info && frame_valid && id == frame.pointerId) { *info = frame; ok = TRUE; }
    LeaveCriticalSection(&lock);
    if (!ok) SetLastError(ERROR_INVALID_PARAMETER);
    return ok;
}

static BOOL WINAPI my_GetPointerInfo(UINT32 id, POINTER_INFO *info)
{
    if (mode == 1 && id == MOUSE_POINTER_ID) return copy_frame(id, info);
    return real_GetPointerInfo ? real_GetPointerInfo(id, info) : FALSE;
}

/* The mouse is the only pointer in its frame, and a frame keeps no history. */
static BOOL WINAPI my_GetPointerFrameInfo(UINT32 id, UINT32 *count, POINTER_INFO *info)
{
    if (mode == 1 && id == MOUSE_POINTER_ID)
    {
        if (!count) { SetLastError(ERROR_INVALID_PARAMETER); return FALSE; }
        if (!info || !*count) { *count = 1; return TRUE; }
        *count = 1;
        return copy_frame(id, info);
    }
    return real_GetPointerFrameInfo ? real_GetPointerFrameInfo(id, count, info) : FALSE;
}

static BOOL WINAPI my_GetPointerInfoHistory(UINT32 id, UINT32 *count, POINTER_INFO *info)
{
    return mode == 1 && id == MOUSE_POINTER_ID ? my_GetPointerFrameInfo(id, count, info)
         : real_GetPointerInfoHistory ? real_GetPointerInfoHistory(id, count, info) : FALSE;
}

static BOOL WINAPI my_GetPointerFrameInfoHistory(UINT32 id, UINT32 *entries, UINT32 *count, POINTER_INFO *info)
{
    if (mode == 1 && id == MOUSE_POINTER_ID)
    {
        if (!entries || !count) { SetLastError(ERROR_INVALID_PARAMETER); return FALSE; }
        if (!info || !*entries || !*count) { *entries = 1; *count = 1; return TRUE; }
        *entries = 1; *count = 1;
        return copy_frame(id, info);
    }
    return real_GetPointerFrameInfoHistory ? real_GetPointerFrameInfoHistory(id, entries, count, info) : FALSE;
}

/* ---------------------------------------------------------------- patching */

struct hook { const char *name; void **real; void *mine; };
static struct hook hooks[] = {
    { "EnableMouseInPointer",       (void **)&real_EnableMouseInPointer,       (void *)my_EnableMouseInPointer },
    { "IsMouseInPointerEnabled",    (void **)&real_IsMouseInPointerEnabled,    (void *)my_IsMouseInPointerEnabled },
    { "GetPointerType",             (void **)&real_GetPointerType,             (void *)my_GetPointerType },
    { "GetPointerInfo",             (void **)&real_GetPointerInfo,             (void *)my_GetPointerInfo },
    { "GetPointerFrameInfo",        (void **)&real_GetPointerFrameInfo,        (void *)my_GetPointerFrameInfo },
    { "GetPointerInfoHistory",      (void **)&real_GetPointerInfoHistory,      (void *)my_GetPointerInfoHistory },
    { "GetPointerFrameInfoHistory", (void **)&real_GetPointerFrameInfoHistory, (void *)my_GetPointerFrameInfoHistory },
};

static void write_ptr(void **where, void *value)
{
    DWORD old;
    if (VirtualProtect(where, sizeof(void *), PAGE_READWRITE, &old))
    {
        *where = value;
        VirtualProtect(where, sizeof(void *), old, &old);
    }
}

/* Points every import of the real functions in a module at the replacements. */
static void patch_imports(HMODULE module)
{
    BYTE *base = (BYTE *)module;
    IMAGE_DOS_HEADER *dos = (IMAGE_DOS_HEADER *)base;
    IMAGE_NT_HEADERS *nt;
    IMAGE_DATA_DIRECTORY *dir;
    IMAGE_IMPORT_DESCRIPTOR *desc;
    size_t i;

    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return;
    nt = (IMAGE_NT_HEADERS *)(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE) return;
    dir = &nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    if (!dir->VirtualAddress || !dir->Size) return;

    for (desc = (IMAGE_IMPORT_DESCRIPTOR *)(base + dir->VirtualAddress); desc->Name; desc++)
    {
        void **iat = (void **)(base + desc->FirstThunk);
        for (; *iat; iat++)
            for (i = 0; i < ARRAYSIZE(hooks); i++)
                if (*hooks[i].real && *iat == *hooks[i].real) write_ptr(iat, hooks[i].mine);
    }
}

/* A jump within 2 GB of user32, since an export table holds 32-bit offsets. */
static void *near_thunk(BYTE *base, SIZE_T image_size, void *target)
{
    static BYTE *page, *next;
    BYTE *t;
    if (!page)
    {
#ifdef _WIN64
        BYTE *addr = (BYTE *)(((ULONG_PTR)base + image_size + 0xFFFF) & ~(ULONG_PTR)0xFFFF);
        int i;
        for (i = 0; i < 4096 && !page; i++, addr += 0x10000)
            page = VirtualAlloc(addr, 4096, MEM_RESERVE | MEM_COMMIT, PAGE_EXECUTE_READWRITE);
#else
        (void)base; (void)image_size;
        page = VirtualAlloc(NULL, 4096, MEM_RESERVE | MEM_COMMIT, PAGE_EXECUTE_READWRITE);
#endif
        if (!page) return NULL;
        next = page;
    }
    if (next + 16 > page + 4096) return NULL;
    t = next;
#ifdef _WIN64
    t[0] = 0xFF; t[1] = 0x25; *(DWORD *)(t + 2) = 0;      /* jmp [rip+0] */
    *(void **)(t + 6) = target;
#else
    t[0] = 0xE9; *(DWORD *)(t + 1) = (DWORD)((BYTE *)target - (t + 5)); /* jmp rel32 */
#endif
    next += 16;
    FlushInstructionCache(GetCurrentProcess(), t, 16);
    return t;
}

/* GetProcAddress and modules loaded later get the replacements too. */
static void patch_exports(HMODULE user32)
{
    BYTE *base = (BYTE *)user32;
    IMAGE_NT_HEADERS *nt = (IMAGE_NT_HEADERS *)(base + ((IMAGE_DOS_HEADER *)base)->e_lfanew);
    IMAGE_DATA_DIRECTORY *dir = &nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];
    IMAGE_EXPORT_DIRECTORY *exp;
    DWORD *names, *functions;
    WORD *ordinals;
    DWORD n;
    size_t i;

    if (!dir->VirtualAddress) return;
    exp = (IMAGE_EXPORT_DIRECTORY *)(base + dir->VirtualAddress);
    names = (DWORD *)(base + exp->AddressOfNames);
    functions = (DWORD *)(base + exp->AddressOfFunctions);
    ordinals = (WORD *)(base + exp->AddressOfNameOrdinals);

    for (n = 0; n < exp->NumberOfNames; n++)
        for (i = 0; i < ARRAYSIZE(hooks); i++)
            if (*hooks[i].real && !lstrcmpA((const char *)(base + names[n]), hooks[i].name))
            {
                DWORD *slot = &functions[ordinals[n]], old;
                BYTE *thunk = near_thunk(base, nt->OptionalHeader.SizeOfImage, hooks[i].mine);
                if (!thunk || thunk < base) continue;
                if (VirtualProtect(slot, sizeof(DWORD), PAGE_READWRITE, &old))
                {
                    *slot = (DWORD)(thunk - base);
                    VirtualProtect(slot, sizeof(DWORD), old, &old);
                }
            }
}

static void install(HMODULE self)
{
    HMODULE user32 = LoadLibraryW(L"user32.dll"), modules[1024];
    DWORD needed = 0, count, i;
    size_t h;

    if (!user32) return;
    for (h = 0; h < ARRAYSIZE(hooks); h++)
        *hooks[h].real = (void *)GetProcAddress(user32, hooks[h].name);

    if (EnumProcessModules(GetCurrentProcess(), modules, sizeof(modules), &needed))
    {
        count = needed / sizeof(HMODULE);
        if (count > ARRAYSIZE(modules)) count = ARRAYSIZE(modules);
        for (i = 0; i < count; i++)
            if (modules[i] != self) patch_imports(modules[i]);
    }
    patch_exports(user32);
}

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, LPVOID reserved)
{
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH)
    {
        InitializeCriticalSection(&lock);
        install(instance);
    }
    /* Threads started after pointer input was turned on (a window may live on one). */
    else if (reason == DLL_THREAD_ATTACH && mode == 1)
        hook_thread(GetCurrentThreadId());
    return TRUE;
}
