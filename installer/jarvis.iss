; J.A.R.V.I.S. for Windows: built by installer/build.py with Inno Setup 6.
; Installs for the current user only (no administrator rights), into
; %LOCALAPPDATA%\Programs\JARVIS. The program's libraries are downloaded by
; bootstrap.ps1 at the end of the installation (uv sync).

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{6F2A8C1E-4B7D-4E39-9A5C-3D7A1B9E5157}
AppName=J.A.R.V.I.S.
AppVersion={#AppVersion}
AppVerName=J.A.R.V.I.S. {#AppVersion}
AppPublisher=OpenJarvis
AppPublisherURL=https://github.com/LEWINSTON1/OpenJarvis
DefaultDirName={localappdata}\Programs\JARVIS
DisableDirPage=auto
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=Output
OutputBaseFilename=JARVIS-Setup-{#AppVersion}
SetupIconFile=jarvis.ico
UninstallDisplayIcon={app}\installer\jarvis.ico
UninstallDisplayName=J.A.R.V.I.S.
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
CloseApplications=no
RestartApplications=no

[Languages]
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "startmenu"; Description: "Ярлык в меню «Пуск»"
Name: "desktopicon"; Description: "Ярлык на рабочем столе"
Name: "autostart"; Description: "Запускать J.A.R.V.I.S. при входе в Windows"
Name: "ollama"; Description: "Установить Ollama и модель qwen3.5:4b, если их нет (около 3,4 ГБ)"; Flags: unchecked

[Files]
Source: "build\payload\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[InstallDelete]
; a new version replaces the program's code wholesale (no stale modules)
Type: filesandordirs; Name: "{app}\src"

[Icons]
Name: "{userprograms}\J.A.R.V.I.S."; Filename: "{app}\.venv\Scripts\pythonw.exe"; Parameters: "-m openjarvis.assistant.app.launcher"; WorkingDir: "{app}"; IconFilename: "{app}\installer\jarvis.ico"; Comment: "Голосовой помощник J.A.R.V.I.S."; Tasks: startmenu
Name: "{userdesktop}\J.A.R.V.I.S."; Filename: "{app}\.venv\Scripts\pythonw.exe"; Parameters: "-m openjarvis.assistant.app.launcher"; WorkingDir: "{app}"; IconFilename: "{app}\installer\jarvis.ico"; Comment: "Голосовой помощник J.A.R.V.I.S."; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "JarvisAssistant"; ValueData: """{app}\.venv\Scripts\pythonw.exe"" -m openjarvis.assistant.app.launcher --autostart"; Flags: uninsdeletevalue; Tasks: autostart

[Run]
Filename: "{app}\.venv\Scripts\pythonw.exe"; Parameters: "-m openjarvis.assistant.app.launcher"; WorkingDir: "{app}"; Description: "Запустить J.A.R.V.I.S."; Flags: postinstall nowait skipifsilent skipifdoesntexist

[UninstallDelete]
; everything the program made in its own folder (libraries, caches);
; your data in %USERPROFILE%\.openjarvis is kept
Type: filesandordirs; Name: "{app}"

[Code]
function AppPython(): String;
begin
  Result := ExpandConstant('{app}\.venv\Scripts\python.exe');
end;

// Quit a Jarvis that runs from this folder (another copy is left alone).
procedure StopOurJarvis();
var
  Code: Integer;
begin
  if FileExists(AppPython()) then
    Exec(AppPython(), '-m openjarvis.assistant.app.updater stop-if-ours --dir "' +
      ExpandConstant('{app}') + '"', ExpandConstant('{app}'), SW_HIDE,
      ewWaitUntilTerminated, Code);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  StopOurJarvis();
  Result := '';
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Code: Integer;
  Params: String;
begin
  if CurStep <> ssPostInstall then
    exit;
  Params := '-NoProfile -ExecutionPolicy Bypass -File "' +
    ExpandConstant('{app}\installer\bootstrap.ps1') + '" -AppDir "' +
    ExpandConstant('{app}') + '"';
  if WizardIsTaskSelected('ollama') then
    Params := Params + ' -Ollama';
  WizardForm.StatusLabel.Caption :=
    'Скачиваю и устанавливаю библиотеки, распознавание и голос (5–20 минут)...';
  if not Exec('powershell.exe', Params, ExpandConstant('{app}'), SW_SHOWMINIMIZED,
      ewWaitUntilTerminated, Code) or (Code <> 0) then
  begin
    SuppressibleMsgBox('Не удалось установить библиотеки J.A.R.V.I.S. (код ' +
      IntToStr(Code) + ').' + #13#10 + 'Подробности: ' +
      ExpandConstant('{app}\install.log') + #13#10 +
      'Проверьте интернет и запустите установщик ещё раз.', mbError, MB_OK, IDOK);
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then
    StopOurJarvis();
end;
