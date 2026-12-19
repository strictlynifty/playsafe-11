![PlaySafe 11](assets/playsafe-11-readme-hero-1280x420.png)

# PlaySafe 11

Conservative, reversible Windows 11 cleanup that strips ads, suggestions, telemetry policies,
Copilot, Recall, bundled promo apps and OneDrive **without breaking Xbox sign-in, Xbox Game Bar,
Gaming Services, the Microsoft Store, Game Pass or Minecraft.**

Repository: `strictlynifty/playsafe-11`

## Windows 11 Edition Support

> **Verified on Windows 11 Pro.** PlaySafe 11 v1.0.0 was tested live on a clean Windows 11 Pro 26H2 install
> (build 26300), covering `-DryRun`, `-WhatIf`, a full live run, a second run (idempotency) and a 1:1
> `Undo.ps1` rollback to the exact original state.

- **Windows 11 Pro / Enterprise / Education:** fully supported. Every section applies as documented.
- **Windows 11 Home:** all app removals, Shell/Explorer tweaks, Start/Taskbar/Search/Notification settings,
  the power plan, OneDrive removal and user-level (`HKCU`) privacy tweaks work normally. However, Windows 11
  Home ignores certain Group Policy registry keys under `HKLM:\SOFTWARE\Policies\...` (such as some
  Copilot, Recall, Widgets and Edge policies), so those specific policy keys apply on **Pro / Enterprise /
  Education** only. Home has not yet been verified on a clean VM.

Preview with `-DryRun` first.

## Files

| File | Purpose |
| --- | --- |
| Debloat.ps1 | Applies the cleanup. Modular sections, dry run, System Restore point, logging, saves exact originals to `state.json`. |
| Undo.ps1 | Reverts only what `Debloat.ps1` changed (using `state.json`), or restores Windows defaults with `-UseDefaults`. Lists Store/winget reinstall commands for removed apps. |
| CHANGES.md | Complete 1:1 reference of every registry path, value, policy, OneDrive folder key, and Undo behavior. |
| LICENSE | MIT License. |
| state.json | Created on real runs by `Debloat.ps1`. Keeps your exact originals so `Undo.ps1` can restore them. Keep it if you may want to undo. |
| Logs\ | Timestamped logs written on real runs (dry runs write nothing to disk). |

## Before You Run / What to Expect (Fresh Windows 11 Installs)

If you are setting up a brand-new Windows 11 PC, here is what to expect before running `Debloat.ps1`:

- **Microsoft Edge is NOT uninstalled or disabled:** You do **not** need to install another browser
  before running PlaySafe 11. Even if you opt into `-EdgeAutoLaunch`, it only disables Edge's
  silent startup pre-launch and background mode (`HKCU\...\Run` plus official Edge policies).
  Edge stays installed and works normally whenever you open it.
- **OneDrive Files On-Demand safety:** If Desktop, Documents or Pictures are backed up to OneDrive
  with cloud-only placeholders ("Files On-Demand"), right-click those folders in OneDrive and pick
  **"Always keep on this device"**, then wait for sync to finish before running `-OneDrive`.
  `Debloat.ps1` checks for cloud-only placeholders and copy errors and **aborts the folder move
  and OneDrive uninstall** if any are detected so nothing is lost.
- **Built-in Media Player (`Microsoft.ZuneMusic`) is in the default removal list:** If you use
  Windows Media Player as your default audio/video player, either skip `-Apps` or reinstall it
  anytime via `winget install --id 9WZDNCRFJ3PT --source msstore`. (Video/image codecs like
  HEVC, VP9, AV1, HEIF and WebP are on the protected allow-list and are never removed.)
- **System Restore points on fresh installs:** Windows 11 often ships with System Protection turned
  **off** on `C:`. `Debloat.ps1` attempts to create a restore point (`"Before PlaySafe 11"`),
  temporarily lifting the 24-hour throttle and restoring it afterward, and warns you if System
  Protection is off. To guarantee a restore point, turn on System Protection for `C:` first
  (search *Create a restore point* > Configure).
- **Sign out or restart afterward:** Explorer and Start/taskbar policies take full effect after you
  sign out and back in, or restart your PC.
- **Windows 11 Home vs. Pro:** All per-user (`HKCU`) tweaks, app removals, notification banner
  changes, OneDrive cleanup and power plan changes work on both Home and Pro. Some machine-level
  Group Policy keys under `HKLM\SOFTWARE\Policies` (such as `AllowTelemetry = 0` and certain
  `CloudContent` / `WindowsCopilot` policies) are ignored or clamped by Windows 11 Home.
- **Privacy note for bug reports:** `Logs\` and `state.json` contain your local Windows profile
  path (and OneDrive paths if moved). Both are excluded in `.gitignore` - **never attach raw
  `Logs\` or `state.json` files to public GitHub issues** without redacting your username first.

## What It Deliberately Keeps (Gamer-Safe)

Many debloat scripts strip components that games, launchers and anti-cheat depend on. PlaySafe 11
never removes:

- **Xbox app** (`Microsoft.GamingApp`) and **Xbox Console Companion** if present
- **Xbox Game Bar** (`Microsoft.XboxGamingOverlay`) and overlays
- **Xbox Identity Provider** (`Microsoft.XboxIdentityProvider`) and **Xbox TCUI** (`Microsoft.Xbox.TCUI`): required for Microsoft/Xbox account sign-in, including Minecraft
- **Gaming Services** (`Microsoft.GamingServices`): required by the Xbox app, Game Pass and Store-installed games
- **Microsoft Store**, **Store Purchase App**, **App Installer / winget**
- **Minecraft** packages, if installed
- Runtime libraries and media codecs (VCLibs, .NET Native, UI.Xaml, Windows App Runtime, DirectX Runtime, HEVC, VP9, AV1, HEIF, WebP, Raw, MPEG2)
- Everyday built-in apps: Windows Security, Sticky Notes, Clock/Alarms, Sound Recorder, Camera, Photos, Notepad, Calculator, Terminal, Paint, Snipping Tool

App removal uses an explicit removal list **and** a protected allow-list, plus a wildcard safety net
for anything `*Xbox*` or `*Minecraft*`. After removal, the script logs a keep-check confirming
the core gaming and Store packages are still present.

PlaySafe 11 does **not** disable Windows services, scheduled tasks, Windows Update, Windows
Security / Defender, VBS/HVCI, TPM/Secure Boot, Game Mode, drivers, audio devices, or displays.

## What Each Section Does

### Privacy (default)
- **Suggested content (`ContentDeliveryManager`):** stops Windows silently installing promoted
  apps, showing tips/suggestions in Start and Settings, and showing fun facts/ads on the lock
  screen. Windows Spotlight wallpaper (`RotatingLockScreenEnabled`) is left alone.
- **Advertising ID:** turns off the user Advertising ID and sets the machine policy.
- **Diagnostic data (`AllowTelemetry = 0`):** requests minimum diagnostic data (Enterprise/Education
  honour 0; Pro treats 0 as 1 / Required; Home ignores the policy).
- **Activity history:** disables Activity Feed and activity publishing/uploading.
- **Consumer features:** disables Microsoft suggested/promoted apps and account-based tips.
- **Tailored experiences:** turns off diagnostic-data-based personalised tips and ads.
- **Inking and typing:** sets all five user keys plus the machine policy together so Windows does
  not silently reset implicit ink/text collection back to default.

### Copilot / AI (default)
- Turns off Windows Copilot via machine and user policy.
- Turns off Recall snapshots (`DisableAIDataAnalysis = 1`) on PCs that support Recall.
- Removes Copilot Appx packages (both installed and provisioned for new user accounts), even when
  `-CopilotAI` is run by itself without `-Apps`.

### Apps (default)
Removes selected preinstalled apps for your user account (or all accounts with `-AllUsers`) **and**
their provisioned copies so they do not return for new accounts: Clipchamp, News, Weather, Bing
Search, Solitaire Collection, personal Microsoft Teams, new Outlook, To Do, Power Automate Desktop,
Dev Home, Get Help, Feedback Hub, Phone Link, Cross Device, Media Player, Quick Assist, Widgets,
Start Experiences, Microsoft 365 Copilot / Office hub, Cortana, and Copilot.

### Start / Taskbar (default)
- Hides Start menu recommendations.
- Hides the Task View button (`Win+Tab` still works).
- Hides the taskbar search box (`Win+S` or pressing Start and typing still searches).
- Disables Bing web results and search suggestions in Start/Search.

### Notifications (default)
- Turns off **pop-up banners** (`ShowBanner = 0`) per app while leaving the notification center
  intact, so notifications still arrive without popping over games.
- Handles existing notification entries (including existing nested Win32 `{GUID}\...` keys) and
  does not create accidental nested subkey trees for Win32 shortcuts that never send toasts.
- Leaves the master Notifications switch (`ToastEnabled`) untouched.

### OneDrive (default)
- Checks whether Desktop, Documents or Pictures are redirected inside OneDrive (exact path boundary
  check so sibling folders like `OneDrive - Work` are not matched by mistake).
- Scans for cloud-only Files On-Demand placeholders; if any are found or any file copy fails, aborts
  the folder repoint and OneDrive uninstall so no data is lost.
- Copies files (including hidden items) to the local profile, updates `User Shell Folders` as
  `REG_EXPAND_SZ` (`%USERPROFILE%\Desktop`, `\Documents`, `\Pictures`), updates Windows 11
  Known Folder Move GUID keys and legacy `Shell Folders`, and leaves the original OneDrive folder
  in place for you to review.
- Stops OneDrive, runs `OneDriveSetup.exe /uninstall`, removes `Microsoft.OneDriveSync`, and
  saves + removes the `HKCU\...\Run\OneDrive` startup entry.

### Power (default)
- Checks `powercfg /list` for an existing High performance plan first so re-runs never create
  duplicates.
- If High performance is hidden (common on Modern Standby PCs), duplicates the built-in scheme,
  captures the newly created GUID, and activates it.
- Saves the previously active plan GUID to `state.json` so `Undo.ps1` can switch back.

### Appearance (optional, `-Appearance`)
- Enables dark mode for Windows and apps.
- Hides desktop icons (files remain in your Desktop folder; right-click Desktop > View > Show
  desktop icons to show them again).

### Edge Auto-Launch (optional, `-EdgeAutoLaunch`)
- Removes `MicrosoftEdgeAutoLaunch*` entries from `HKCU\...\Run` (saved to `state.json`).
- Sets Edge's official `StartupBoostEnabled = 0` and `BackgroundModeEnabled = 0` policies under
  `HKLM\SOFTWARE\Policies\Microsoft\Edge` so Edge does not recreate the startup entry after
  launching or updating.
- Does **not** uninstall or break Microsoft Edge.

## How to Run

1. Download or clone the folder locally (for example `%USERPROFILE%\Downloads\playsafe-11`).
2. Open **Windows PowerShell as administrator** (right-click Start > Terminal (Admin) or Windows
   PowerShell (Admin)).
3. Preview first (makes zero system or disk changes):

       cd "$env:USERPROFILE\Downloads\playsafe-11"
       powershell -ExecutionPolicy Bypass -File .\Debloat.ps1 -DryRun

4. Apply the default set:

       powershell -ExecutionPolicy Bypass -File .\Debloat.ps1

   Or run specific sections:

       powershell -ExecutionPolicy Bypass -File .\Debloat.ps1 -Privacy -CopilotAI -StartTaskbar
       powershell -ExecutionPolicy Bypass -File .\Debloat.ps1 -Appearance -EdgeAutoLaunch
       powershell -ExecutionPolicy Bypass -File .\Debloat.ps1 -Apps -AllUsers

5. Sign out and back in, or restart your PC.

Run elevated **from the Windows account you want to configure**: per-user (`HKCU`) changes apply
to the account running the script.

## How to Undo

    powershell -ExecutionPolicy Bypass -File .\Undo.ps1 -DryRun
    powershell -ExecutionPolicy Bypass -File .\Undo.ps1

- **With `state.json` present:** `Undo.ps1` restores **only** the sections and values recorded in
  `state.json` back to their exact saved originals (and removes newly created empty notification
  subkeys). Partial runs never clobber untouched settings or the power plan.
- **Without `state.json` (or with `-UseDefaults`):** deletes policy values, resets all 42
  registry settings to Windows defaults, clears `ShowBanner=0` overrides, and sets the power plan
  to **Balanced**.
- **OneDrive paths:** if OneDrive is still uninstalled, `Undo.ps1` skips pointing Desktop,
  Documents and Pictures back into OneDrive so your user folders stay working. Reinstall OneDrive
  first (or pass `-ForceOneDrivePaths`) to restore those paths.
- **Corrupt `state.json`:** both scripts abort with exit code 1 instead of silently overwriting
  your saved baseline.
- **Removed apps:** `Undo.ps1` prints Microsoft Store / `winget` commands to reinstall any
  removed app (including Solitaire Collection and Media Player).
- **OneDrive reinstall:** https://www.microsoft.com/microsoft-365/onedrive/download or
  `winget install Microsoft.OneDrive`.
- `state.json` is only archived (`state.undone_<timestamp>.json`) when `Undo.ps1` completes
  with zero errors.

## Known Limits

- **Windows 11 Home vs. Pro:** `AllowTelemetry = 0` is treated as 1 (Required) on Pro and ignored
  on Home; several other `HKLM\SOFTWARE\Policies` keys may also be ignored on Home depending on
  build. All `HKCU` settings, app removals, notifications, OneDrive and power changes apply on both.
- **Windows feature updates:** major Windows updates can re-apply defaults or reinstall inbox apps.
  Re-running `Debloat.ps1` is idempotent and preserves your original `state.json` baseline.
- **Apps installed later:** Windows has no single global "no banners" switch; apps installed later
  may show banners until you re-run `Debloat.ps1 -Notifications`.
- **`-AllUsers` app removal:** removes apps across all existing user accounts and is not tracked
  per user; reinstall via Microsoft Store / `winget` if needed.
- **Elevated as a different admin account:** `HKCU` settings apply to the elevated account.
- **PowerShell 7 restore points:** `Checkpoint-Computer` is a Windows PowerShell 5.1 cmdlet; run
  under `powershell.exe` (5.1) for automatic restore points.

## Credits and Comparison

Well-known community tools cover similar ground:

- **Win11Debloat** by Raphire: https://github.com/Raphire/Win11Debloat
- **Chris Titus Tech WinUtil**: https://github.com/ChrisTitusTech/winutil
- **O&O ShutUp10++**: https://www.oo-software.com/en/shutup10

PlaySafe 11 is not trying to replace them. Its focus is narrower: a conservative, **gamer-safe**
default that protects the Xbox/Store/Minecraft stack, documents every setting in plain English,
saves exact originals for clean per-section undo, and stays short enough to read in five minutes.

## License

MIT License. See [LICENSE](LICENSE).
