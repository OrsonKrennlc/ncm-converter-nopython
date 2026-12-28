#define MyAppName "NCM 转换器"
#define MyAppEnglishName "NCMConverter"
#define MyAppVersion "3.0.0"
#define MyAppPublisher "NCM Converter"
#define MyAppExeName "NCMConverter.exe"
#define MyBuildDir "..\..\build\windows\x64\runner\Release"

[Setup]
; 固定 AppId，确保后续版本升级覆盖安装
AppId={{A7E4B6C1-9D2F-4E8A-B3C5-6F1D2E9A8B7C}}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription={#MyAppName} 安装程序
VersionInfoVersion=3.0.0.3

; 默认当前用户安装，无需管理员权限；向导首页也允许选择“为所有用户安装”
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
DefaultDirName={autopf}\{#MyAppEnglishName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
AllowNoIcons=yes

LicenseFile=..\..\LICENSE
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}

OutputDir=..\..\dist
OutputBaseFilename=NCMConverter-Setup-{#MyAppVersion}
WizardStyle=modern

ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

; 压缩与磁盘占用优化
Compression=lzma2/max
SolidCompression=yes

[Languages]
Name: "chinesesimp"; MessagesFile: "ChineseSimplified.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加任务:"

[Files]
; 排除 CMake 中间构建目录与脚本，只安装运行所需文件
Source: "{#MyBuildDir}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
; 可选：若用户在源码根目录放了 LICENSE，一并安装
Source: "..\..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\卸载 {#MyAppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "立即运行 {#MyAppName}"; Flags: nowait postinstall skipifsilent
