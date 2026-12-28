# NCM 转换器（Flutter 版）

**网易云音乐 NCM 格式解密转换工具** —— 用 **Flutter (Dart)** 重构，一套代码同时面向 **Windows** 和 **macOS**。

把 `.ncm` 还原成原始音频（MP3/FLAC/WAV/OGG/M4A），纯解密不重新编码，**音质完全不变**，运行时**不需要 Python**。

---

## 📦 安装包分发格式（不用 zip）

| 平台 | 安装包格式 | 说明 |
|------|-----------|------|
| **Windows** | `dist/NCMConverter-Setup-3.0.0.exe` | **Inno Setup 安装引导程序**：许可协议 → 安装目录 → 桌面快捷方式 → 安装进度 → 完成后直接运行；含开始菜单入口和卸载程序 |
| **macOS** | `dist/NCMConverter-3.0.0-macOS.dmg` | **DMG 安装镜像**：打开后把 `NCMConverter.app` 拖进 `Applications` 即完成安装 |

> 为什么 macOS 的 DMG 需要在 Mac 上生成？Apple 的 Xcode / hdiutil / 代码签名工具链只存在于 macOS，**Windows 本机无法交叉编译出 `.app` 或 DMG**。因此项目提供一键脚本 `build_macos_dmg.sh`，你在 Mac 电脑上跑一下即可拿到 DMG。

---

## 🚀 一、Windows：直接安装使用

仓库 `dist/` 下已经打好了一个安装引导程序（本机实测通过）：

**`dist/NCMConverter-Setup-3.0.0.exe`**（约 10 MB）

- 双击进入安装向导（简体中文界面，也支持 English）。
- **默认「仅当前用户」安装，无需管理员权限**；也可在向导首页切换为「为所有用户安装」（需管理员确认）。
- 安装后桌面/开始菜单可启动「NCM 转换器」，也可在系统「应用和功能」里卸载。
- 用法：打开窗口后把 `.ncm` 文件或文件夹拖进来即可（支持拖多个文件、整个文件夹递归扫描；也支持直接拖 `.flac` / `.wav` 转 MP3）。
- 选项：自定义输出目录（留空则与源文件同目录）、提取封面图、覆盖同名文件、FLAC 自动转 MP3（需 ffmpeg）。

### 命令行模式（同一个 exe）

GUI 程序带参数运行时自动走 CLI 模式（输出到当前终端，退出码语义与旧版一致）：

```bat
NCMConverter.exe song.ncm
NCMConverter.exe D:\Music\NCM -r --cover
NCMConverter.exe *.ncm -o D:\Music\MP3
NCMConverter.exe D:\Music --dry-run
NCMConverter.exe --help
```

| 参数 | 说明 |
|------|------|
| `-o, --output <目录>` | 输出目录（默认与源文件同目录） |
| `-f, --force` | 覆盖已存在的输出文件 |
| `-r, --recursive` | 递归搜索子文件夹 |
| `--cover` | 同时导出封面图 |
| `--to-mp3` | 解密后若是 FLAC/WAV/OGG，用 ffmpeg 转 MP3 (320k) |
| `--dry-run` | 仅列出将要转换的文件，不实际写入 |
| `-q, --quiet` | 静默模式 |
| `-v, --version` / `-h, --help` | 版本 / 帮助 |

退出码：`0` 全部成功，`1` 部分成功，`2` 有失败或未找到文件。

---

## 🍎 二、macOS：在你的 Mac 上打包 DMG

前置条件：Mac 上已安装 **Flutter stable** 和 **Xcode**（首次使用在终端跑过 `sudo xcodebuild -license accept` 和 `flutter doctor`，`flutter doctor -v` 中 macOS toolchain 通过）。

```bash
git clone <仓库地址>
cd ncm-converter-nopython
bash build_macos_dmg.sh
```

脚本会自动完成：
1. `flutter pub get`
2. `flutter analyze` + `flutter test`
3. `flutter build macos --release`（产物为 `NCMConverter.app`）
4. 用 `hdiutil` 生成 **`dist/NCMConverter-3.0.0-macOS.dmg`**（内含 App + `Applications` 拖放快捷方式 + 首次打开说明）。

安装与首次打开：
- 打开 DMG，把 `NCMConverter.app` 拖进 `Applications`。
- 因未购买 Apple 开发者证书公证，首次打开请**右键 → 打开**，或在终端执行 `xattr -cr /Applications/NCMConverter.app`。
- 若要使用「FLAC 转 MP3」，在 Mac 上 `brew install ffmpeg` 即可（程序会自动查找 `/opt/homebrew/bin/ffmpeg`、`/usr/local/bin/ffmpeg` 和 PATH）。

---

## 🔨 三、Windows：从源码重新打包安装包

前置条件（本仓库开发机已全部就绪）：
1. **Flutter SDK (stable)** 加入 `PATH`。
2. **C++ 编译环境**：标准方式是安装 [Visual Studio 2022](https://visualstudio.microsoft.com/)（勾选「使用 C++ 的桌面开发」）；若未安装 VS，`build_windows_installer.bat` 在标准构建失败时会自动尝试便携 MSVC + CMake Ninja 回退构建（`tool/build_windows_ninja_fallback.dart`）。
3. **Inno Setup 6**：脚本找不到时会自动通过 `winget install JRSoftware.InnoSetup --scope user` 免管理员安装到当前用户目录。

双击 **`build_windows_installer.bat`**，它会依次执行：
`flutter pub get` → 插件 Junction 兜底（免开发者模式符号链接报错） → `flutter analyze` → `flutter test` → 构建 Windows Release → ISCC 编译 `installer/windows/NCMConverter.iss` → 输出 `dist/NCMConverter-Setup-3.0.0.exe`。

也可以单独编译一个**不依赖 Flutter 引擎的单文件命令行 exe**（无需 MSVC）：

```bash
dart compile exe bin/ncm_converter.dart -o NCMConverter-cli.exe
```

---

## ✨ 与原 C# 版的对照验证结果

本次重构并非只是代码平移，已在本机完成实测：

- `flutter analyze`：**0 issues**；`flutter test`：**12 项单元测试与 Widget 测试全部通过**（含 FIPS-197 AES 标准向量、跨 1MB 块密钥流对齐、元数据解析、文件名清洗、通配符展开、CLI 退出码、GUI 交互计数更新）。
- **新旧版字节级一致性**：用 AES 按真实容器结构合成多组 `.ncm` 测试样本（MP3/FLAC、多歌手、特殊字符文件名、封面、无 `music:` 前缀元数据、损坏文件头），分别交给旧版 C# 与新版 Flutter 解密，**6 个输出文件（音频 + 封面）的 SHA256 100% 一致**。
- **安装包实测**：`NCMConverter-Setup-3.0.0.exe` 经 Inno Setup 6.7 编译，静默安装到临时目录后运行已安装的 `NCMConverter.exe` 转换样本成功（SHA256 一致），再执行自带卸载程序，目录文件 **0 残留**。
- macOS 侧已生成完整官方 `macos/` 工程（产物名 `NCMConverter`、多分辨率图标已替换）与 DMG 打包脚本；DMG 实编需在你的 Mac 上执行。

---

## 📖 解密原理与架构

```
lib/
├── main.dart                 # Flutter GUI（Material 3，深色主题，拖拽/日志/进度）
├── src/
│   ├── aes.dart              # 纯 Dart AES-128（ECB + PKCS#7），零第三方加密库
│   ├── ncm_crypto.dart       # NCM 头/元数据/封面解析、变体 RC4 密钥流表、流式解密
│   ├── converter.dart        # 转换流程、跨平台 ffmpeg 查找与转码、文件名清洗、输入展开
│   ├── cli.dart              # CLI 参数解析与退出码（与旧版兼容）
│   └── platform_utils.dart   # Win32 控制台挂载与 UTF-16/UTF-8 输出、打开目录
bin/ncm_converter.dart        # 独立 CLI 入口（dart compile exe 可用）
windows/                      # Windows 桌面原生工程（exe 名 NCMConverter，自定义图标）
macos/                        # macOS 桌面原生工程（PRODUCT_NAME=NCMConverter，自定义图标）
installer/windows/            # Inno Setup 脚本 + 简体中文语言文件（随仓库自包含）
tool/                         # Junction 兜底、Ninja 回退构建、测试样本生成器
test/                         # 单元测试与 Widget 测试
legacy-csharp/                # 原 C#/WinForms 实现（完整保留作参考，内含其 build.bat）
legacy-python/                # 最初的 Python 实现（仅作历史参考）
```

音频使用的"变体 RC4"：标准 RC4 KSA 生成 S-Box，但 PRGA 中 `j` 不累积、S-Box 不交换，密钥流以 **256 字节为周期循环**。解密时预计算 256 字节密钥流表，按全局已写字节偏移对齐做流式 XOR，内存占用极小且速度极快。

---

## 🙏 致谢与免责声明

解密算法参考：
- [taurusxin/ncmdump](https://github.com/taurusxin/ncmdump) (C++)
- [allenfrostline/pyNCMDUMP](https://github.com/allenfrostline/pyNCMDUMP) (Python)

本工具仅供学习和研究使用。请尊重版权，仅转换您合法拥有的音乐文件。
