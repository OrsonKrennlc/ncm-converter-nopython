// 平台相关小工具：打开输出目录、GUI 模式下把 CLI 输出挂到父控制台。

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// 在系统文件管理器中打开目录。
Future<void> revealDirectory(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.run('explorer.exe', <String>[path]);
    } else if (Platform.isMacOS) {
      await Process.run('open', <String>[path]);
    }
  } catch (_) {
    // 打开失败不影响主流程
  }
}

typedef _AttachConsoleNative = Int32 Function(Uint32 dwProcessId);
typedef _AttachConsoleDart = int Function(int dwProcessId);

typedef _GetStdHandleNative = IntPtr Function(Int32 nStdHandle);
typedef _GetStdHandleDart = int Function(int nStdHandle);

typedef _GetConsoleModeNative = Int32 Function(
    IntPtr hConsoleHandle, Pointer<Uint32> lpMode);
typedef _GetConsoleModeDart = int Function(
    int hConsoleHandle, Pointer<Uint32> lpMode);

typedef _WriteConsoleWNative = Int32 Function(
  IntPtr hConsoleOutput,
  Pointer<Uint16> lpBuffer,
  Uint32 nNumberOfCharsToWrite,
  Pointer<Uint32> lpNumberOfCharsWritten,
  Pointer<Void> lpReserved,
);
typedef _WriteConsoleWDart = int Function(
  int hConsoleOutput,
  Pointer<Uint16> lpBuffer,
  int nNumberOfCharsToWrite,
  Pointer<Uint32> lpNumberOfCharsWritten,
  Pointer<Void> lpReserved,
);

typedef _WriteFileNative = Int32 Function(
  IntPtr hFile,
  Pointer<Uint8> lpBuffer,
  Uint32 nNumberOfBytesToWrite,
  Pointer<Uint32> lpNumberOfBytesWritten,
  Pointer<Void> lpOverlapped,
);
typedef _WriteFileDart = int Function(
  int hFile,
  Pointer<Uint8> lpBuffer,
  int nNumberOfBytesToWrite,
  Pointer<Uint32> lpNumberOfBytesWritten,
  Pointer<Void> lpOverlapped,
);

/// 将 GUI 可执行文件的控制台输出挂接到启动它的终端（仅 Windows 需要）。
bool attachParentConsole() {
  if (!Platform.isWindows) return true;
  try {
    final DynamicLibrary k32 = DynamicLibrary.open('kernel32.dll');
    final _AttachConsoleDart attach = k32
        .lookupFunction<_AttachConsoleNative, _AttachConsoleDart>('AttachConsole');
    return attach(0xFFFFFFFF) != 0; // ATTACH_PARENT_PROCESS
  } catch (_) {
    return false;
  }
}

/// 向当前进程的标准输出写一行文本。
/// 若目标是控制台则用 WriteConsoleW 直接输出 UTF-16（不受 GBK 代码页影响），
/// 若是重定向文件/管道则用 WriteFile 写 UTF-8 字节。
void writeConsoleLine(String line) {
  if (!Platform.isWindows) {
    stdout.writeln(line);
    stdout.flush();
    return;
  }
  try {
    final DynamicLibrary k32 = DynamicLibrary.open('kernel32.dll');
    final _GetStdHandleDart getStd = k32
        .lookupFunction<_GetStdHandleNative, _GetStdHandleDart>('GetStdHandle');
    final int handle = getStd(-11); // STD_OUTPUT_HANDLE

    final _GetConsoleModeDart getMode = k32
        .lookupFunction<_GetConsoleModeNative, _GetConsoleModeDart>('GetConsoleMode');
    final Pointer<Uint32> modePtr = calloc<Uint32>();
    bool isConsole = false;
    try {
      isConsole = getMode(handle, modePtr) != 0;
    } finally {
      calloc.free(modePtr);
    }

    if (isConsole) {
      final _WriteConsoleWDart writeW = k32
          .lookupFunction<_WriteConsoleWNative, _WriteConsoleWDart>('WriteConsoleW');
      final String text = '$line\r\n';
      final List<int> units = text.codeUnits;
      final Pointer<Uint16> wbuf = calloc<Uint16>(units.length);
      final Pointer<Uint32> written = calloc<Uint32>();
      try {
        for (int i = 0; i < units.length; i++) {
          wbuf[i] = units[i];
        }
        writeW(handle, wbuf, units.length, written, nullptr);
      } finally {
        calloc.free(wbuf);
        calloc.free(written);
      }
      return;
    }

    final _WriteFileDart writeFile = k32
        .lookupFunction<_WriteFileNative, _WriteFileDart>('WriteFile');
    final List<int> bytes = utf8.encode('$line\r\n');
    final Pointer<Uint8> buf = calloc<Uint8>(bytes.length);
    final Pointer<Uint32> written = calloc<Uint32>();
    try {
      for (int i = 0; i < bytes.length; i++) {
        buf[i] = bytes[i];
      }
      writeFile(handle, buf, bytes.length, written, nullptr);
    } finally {
      calloc.free(buf);
      calloc.free(written);
    }
  } catch (_) {
    // 忽略控制台不可用的情况
  }
}
