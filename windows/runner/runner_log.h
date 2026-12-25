#ifndef RUNNER_RUNNER_LOG_H_
#define RUNNER_RUNNER_LOG_H_

#include <windows.h>

#include <cstdio>
#include <string>

// Appends a line to the same %TEMP%\worshiplyrics_videobg.log file the Dart
// side writes, so presentation/external-display problems can be diagnosed from
// a release build launched from the Start menu.
inline void RunnerLog(const std::string& message) {
  wchar_t temp_path[MAX_PATH];
  DWORD len = GetTempPathW(MAX_PATH, temp_path);
  if (len == 0 || len >= static_cast<DWORD>(MAX_PATH)) {
    return;
  }
  std::wstring path(temp_path);
  path += L"worshiplyrics_videobg.log";

  SYSTEMTIME st;
  GetLocalTime(&st);
  char line[1024];
  int n = std::snprintf(
      line, sizeof(line), "[%04d-%02d-%02dT%02d:%02d:%02d.%03d] [native] %s\r\n",
      st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond,
      st.wMilliseconds, message.c_str());
  if (n <= 0) {
    return;
  }
  if (n >= static_cast<int>(sizeof(line))) {
    n = static_cast<int>(sizeof(line)) - 1;
  }

  HANDLE file =
      CreateFileW(path.c_str(), FILE_APPEND_DATA,
                  FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS,
                  FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    return;
  }
  DWORD written = 0;
  WriteFile(file, line, static_cast<DWORD>(n), &written, nullptr);
  CloseHandle(file);
}

#endif  // RUNNER_RUNNER_LOG_H_
