#include <process.h>
#include <windows.h>

#include <filesystem>
#include <string>
#include <vector>

// The bundle can be extracted into paths containing spaces or non-ASCII characters.
std::wstring quoted(const std::wstring& value) {
    std::wstring result = L"\"";
    std::size_t slashes = 0;
    for (const wchar_t character : value) {
        if (character == L'\\') {
            ++slashes;
            continue;
        }
        result.append(character == L'\"' ? 2 * slashes + 1 : slashes, L'\\');
        slashes = 0;
        result += character;
    }
    result.append(2 * slashes, L'\\');
    return result + L"\"";
}

int wmain(int argc, wchar_t** argv) {
    std::vector<wchar_t> module(32768);
    const auto size = GetModuleFileNameW(nullptr, module.data(), static_cast<DWORD>(module.size()));
    if (size == 0 || size >= module.size()) return 1;
    const auto root = std::filesystem::path(std::wstring(module.data(), size)).parent_path();
    const auto runtime = root / L"runtime";
    const auto python = runtime / L"python.exe";
    auto command = quoted(python.wstring()) + L" -s -B -m jianghu --portable";
    for (int i = 1; i < argc; ++i) command += L" " + quoted(argv[i]);

    SetEnvironmentVariableW(L"PYTHONHOME", runtime.c_str());
    SetEnvironmentVariableW(L"PYTHONPATH", nullptr);
    SetEnvironmentVariableW(L"PYTHONUTF8", L"1");
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION child{};
    if (!CreateProcessW(python.c_str(), command.data(), nullptr, nullptr, FALSE, 0, nullptr,
                        root.c_str(), &startup, &child)) {
        MessageBoxW(nullptr, L"Could not start the bundled game. Extract the entire ZIP first.",
                    L"Jianghu", MB_ICONERROR);
        return 1;
    }
    CloseHandle(child.hThread);
    const auto waited = WaitForSingleObject(child.hProcess, INFINITE);
    DWORD status = 1;
    if (waited == WAIT_OBJECT_0) GetExitCodeProcess(child.hProcess, &status);
    CloseHandle(child.hProcess);
    if (status && argc == 1) {
        MessageBoxW(nullptr, L"Startup failed. Run Play.exe from PowerShell to view the error.",
                    L"Jianghu", MB_ICONERROR);
    }
    return static_cast<int>(status);
}
