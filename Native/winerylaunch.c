/*
 * winerylaunch.exe <program> [arguments…]
 *
 * Starts a program with winerypointer.dll (from this launcher's folder) loaded into it,
 * waits for it and returns its exit code. The DLL is queued as an APC on the program's
 * first thread, so it loads once the program's own DLLs are ready and before its code
 * runs; if that has not happened after a few seconds it is loaded with a remote thread.
 * If neither works the program still runs, only without the DLL.
 * Built 64-bit (system32) and 32-bit (syswow64): it must match the program it starts.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <psapi.h>

static const WCHAR dll_name[] = L"winerypointer.dll";

/* The command line after this launcher's own name. */
static WCHAR *rest_of_command_line(void)
{
    WCHAR *p = GetCommandLineW();
    if (*p == L'"') { p++; while (*p && *p != L'"') p++; if (*p) p++; }
    else while (*p && *p != L' ' && *p != L'\t') p++;
    while (*p == L' ' || *p == L'\t') p++;
    return p;
}

static BOOL has_module(HANDLE process, const WCHAR *path)
{
    HMODULE modules[1024];
    DWORD needed, i;
    WCHAR name[MAX_PATH];
    if (!EnumProcessModules(process, modules, sizeof(modules), &needed)) return FALSE;
    for (i = 0; i < needed / sizeof(HMODULE) && i < ARRAYSIZE(modules); i++)
        if (GetModuleFileNameExW(process, modules[i], name, MAX_PATH) && !lstrcmpiW(name, path)) return TRUE;
    return FALSE;
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE prev, PWSTR cmd, int show)
{
    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    WCHAR dll[MAX_PATH], *slash, *command;
    SIZE_T size;
    void *remote = NULL;
    void *load = (void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "LoadLibraryW");
    DWORD code = 1;
    int i;
    (void)instance; (void)prev; (void)cmd; (void)show;

    command = rest_of_command_line();
    if (!*command) return 87; /* ERROR_INVALID_PARAMETER */

    GetModuleFileNameW(NULL, dll, MAX_PATH);
    slash = wcsrchr(dll, L'\\');
    if (slash) lstrcpyW(slash + 1, dll_name);
    size = (lstrlenW(dll) + 1) * sizeof(WCHAR);

    GetStartupInfoW(&si);
    /* Hand the program this launcher's output, so Winery's log still shows what it prints. */
    si.dwFlags |= STARTF_USESTDHANDLES;
    si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    si.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE);
    si.hStdError = GetStdHandle(STD_ERROR_HANDLE);
    if (!CreateProcessW(NULL, command, NULL, NULL, TRUE, CREATE_SUSPENDED, NULL, NULL, &si, &pi))
        return (int)GetLastError();

    if (GetFileAttributesW(dll) != INVALID_FILE_ATTRIBUTES && load)
    {
        remote = VirtualAllocEx(pi.hProcess, NULL, size, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
        if (remote && WriteProcessMemory(pi.hProcess, remote, dll, size, NULL))
            QueueUserAPC((PAPCFUNC)load, pi.hThread, (ULONG_PTR)remote);
        else
            remote = NULL;
    }
    ResumeThread(pi.hThread);

    if (remote)
    {
        for (i = 0; i < 50 && !has_module(pi.hProcess, dll); i++)
            if (WaitForSingleObject(pi.hProcess, 100) != WAIT_TIMEOUT) break;
        if (i == 50 && !has_module(pi.hProcess, dll))
        {
            HANDLE thread = CreateRemoteThread(pi.hProcess, NULL, 0, (LPTHREAD_START_ROUTINE)load, remote, 0, NULL);
            if (thread) { WaitForSingleObject(thread, 5000); CloseHandle(thread); }
        }
    }

    WaitForSingleObject(pi.hProcess, INFINITE);
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return (int)code;
}
