# CHANGES - PlaySafe 11

Complete 1:1 reference for `Debloat.ps1` and `Undo.ps1` in **PlaySafe 11** (`strictlynifty/playsafe-11`).

- **Undo (state.json):** restores the exact saved original value and type (including unexpanded
  `REG_EXPAND_SZ`), or deletes the value if it did not exist before. Untouched sections are never
  modified.
- **Undo (defaults / `-UseDefaults`):** what `Undo.ps1` does when `state.json` is absent or
  `-UseDefaults` is passed.

---

## Privacy (30 registry values)

| # | Setting | Registry path | Value name | Type | Set to | Undo (defaults) |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Suggested content master switch | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | ContentDeliveryAllowed | DWord | 0 | 1 |
| 2 | Silent install of promoted apps | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | SilentInstalledAppsEnabled | DWord | 0 | 1 |
| 3 | Promoted preinstalled apps | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | PreInstalledAppsEnabled | DWord | 0 | 1 |
| 4 | OEM promoted apps | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | OemPreInstalledAppsEnabled | DWord | 0 | 1 |
| 5 | Tips pop-ups | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | SoftLandingEnabled | DWord | 0 | 1 |
| 6 | Start suggestions | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | SystemPaneSuggestionsEnabled | DWord | 0 | 1 |
| 7 | Feature management | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | FeatureManagementEnabled | DWord | 0 | delete |
| 8 | Lock screen tips overlay | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | RotatingLockScreenOverlayEnabled | DWord | 0 | 1 |
| 9 | Welcome experience after updates | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | SubscribedContent-310093Enabled | DWord | 0 | 1 |
| 10 | Start suggestions content | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | SubscribedContent-338388Enabled | DWord | 0 | 1 |
| 11 | Tips and suggestions content | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | SubscribedContent-338389Enabled | DWord | 0 | 1 |
| 12 | Suggested content in Settings | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | SubscribedContent-338393Enabled | DWord | 0 | 1 |
| 13 | Suggested content in Settings | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | SubscribedContent-353694Enabled | DWord | 0 | 1 |
| 14 | Suggested content in Settings | HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager | SubscribedContent-353696Enabled | DWord | 0 | 1 |
| 15 | Advertising ID (user) | HKCU\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo | Enabled | DWord | 0 | 1 |
| 16 | Advertising ID (policy) | HKLM\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo | DisabledByGroupPolicy | DWord | 1 | delete |
| 17 | Diagnostic data (Pro/Ent; Home ignores) | HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection | AllowTelemetry | DWord | 0 | delete |
| 18 | Activity history | HKLM\SOFTWARE\Policies\Microsoft\Windows\System | EnableActivityFeed | DWord | 0 | delete |
| 19 | Activity history | HKLM\SOFTWARE\Policies\Microsoft\Windows\System | PublishUserActivities | DWord | 0 | delete |
| 20 | Activity history | HKLM\SOFTWARE\Policies\Microsoft\Windows\System | UploadUserActivities | DWord | 0 | delete |
| 21 | Consumer features | HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent | DisableWindowsConsumerFeatures | DWord | 1 | delete |
| 22 | Account-based consumer content | HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent | DisableConsumerAccountStateContent | DWord | 1 | delete |
| 23 | Tailored experiences (policy) | HKCU\Software\Policies\Microsoft\Windows\CloudContent | DisableTailoredExperiencesWithDiagnosticData | DWord | 1 | delete |
| 24 | Tailored experiences (setting) | HKCU\Software\Microsoft\Windows\CurrentVersion\Privacy | TailoredExperiencesWithDiagnosticDataEnabled | DWord | 0 | 1 |
| 25 | Inking collection | HKCU\Software\Microsoft\InputPersonalization | RestrictImplicitInkCollection | DWord | 1 | 0 |
| 26 | Typing collection | HKCU\Software\Microsoft\InputPersonalization | RestrictImplicitTextCollection | DWord | 1 | 0 |
| 27 | Typing contact harvesting | HKCU\Software\Microsoft\InputPersonalization\TrainedDataStore | HarvestContacts | DWord | 0 | 1 |
| 28 | Inking/typing privacy policy | HKCU\Software\Microsoft\Personalization\Settings | AcceptedPrivacyPolicy | DWord | 0 | 1 |
| 29 | Inking/typing diagnostic data (TIPC) | HKCU\Software\Microsoft\Input\TIPC | Enabled | DWord | 0 | 1 |
| 30 | Inking/typing personalization policy | HKLM\SOFTWARE\Policies\Microsoft\InputPersonalization | AllowInputPersonalization | DWord | 0 | delete |

Not changed: `RotatingLockScreenEnabled` (Windows Spotlight wallpaper).

---

## Copilot / AI (3 registry values + Copilot Appx packages)

| # | Setting | Registry path | Value name | Type | Set to | Undo (defaults) |
| --- | --- | --- | --- | --- | --- | --- |
| 31 | Turn off Copilot (machine) | HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot | TurnOffWindowsCopilot | DWord | 1 | delete |
| 32 | Turn off Copilot (user) | HKCU\Software\Policies\Microsoft\Windows\WindowsCopilot | TurnOffWindowsCopilot | DWord | 1 | delete |
| 33 | Recall snapshots | HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI | DisableAIDataAnalysis | DWord | 1 | delete |

Running `-CopilotAI` (with or without `-Apps`) also removes installed and provisioned copies of
`Microsoft.Copilot` and `Microsoft.Windows.Copilot`.

---

## Start / Taskbar (4 registry values)

| # | Setting | Registry path | Value name | Type | Set to | Undo (defaults) |
| --- | --- | --- | --- | --- | --- | --- |
| 34 | Start recommendations | HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced | Start_IrisRecommendations | DWord | 0 | delete |
| 35 | Task View button | HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced | ShowTaskViewButton | DWord | 0 | delete |
| 36 | Taskbar search box | HKCU\Software\Microsoft\Windows\CurrentVersion\Search | SearchboxTaskbarMode | DWord | 0 | 1 |
| 37 | Bing web results in Start | HKCU\Software\Policies\Microsoft\Windows\Explorer | DisableSearchBoxSuggestions | DWord | 1 | delete |

---

## Optional: Appearance (3 registry values)

| # | Setting | Registry path | Value name | Type | Set to | Undo (defaults) |
| --- | --- | --- | --- | --- | --- | --- |
| 38 | Dark mode apps | HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize | AppsUseLightTheme | DWord | 0 | 1 |
| 39 | Dark mode Windows | HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize | SystemUsesLightTheme | DWord | 0 | 1 |
| 40 | Hide desktop icons | HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced | HideIcons | DWord | 1 | 0 |

---

## Optional: Edge Auto-Launch (2 policies + HKCU Run entry)

| # | Setting | Registry path | Value name | Type | Set to / Action | Undo (defaults) |
| --- | --- | --- | --- | --- | --- | --- |
| 41 | Edge Startup Boost policy | HKLM\SOFTWARE\Policies\Microsoft\Edge | StartupBoostEnabled | DWord | 0 | delete |
| 42 | Edge Background Mode policy | HKLM\SOFTWARE\Policies\Microsoft\Edge | BackgroundModeEnabled | DWord | 0 | delete |
| - | Edge startup entry | HKCU\Software\Microsoft\Windows\CurrentVersion\Run | MicrosoftEdgeAutoLaunch_* | String | delete value (saved to state.json) | Edge recreates when Startup Boost is re-enabled |

Microsoft Edge itself is never uninstalled or disabled.

---

## Notifications

| Setting | Registry path | Value name | Action | Undo |
| --- | --- | --- | --- | --- |
| Per-app banners | HKCU\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\<AppId> | ShowBanner | Set DWord = 0 for existing entries (including existing nested `{GUID}\...` keys), single-segment Start AUMIDs, and common system toasts | Restore saved value; delete value if it did not exist; remove newly created empty key if `KeyExisted` was false |
| Master switch (NOT changed) | HKCU\Software\Microsoft\Windows\CurrentVersion\PushNotifications | ToastEnabled | Read-only check (warns if 0) | n/a |

---

## Apps Removed (per user and provisioned)

Removed with `Remove-AppxPackage` (current user, or `-AllUsers`) and
`Remove-AppxProvisionedPackage -Online` (new users). Undo lists reinstall commands.

| App | Package name | Store ID for reinstall |
| --- | --- | --- |
| Clipchamp | Clipchamp.Clipchamp | 9P1J8S7CCWWT |
| Microsoft News | Microsoft.BingNews | 9WZDNCRFHVFW |
| MSN Weather | Microsoft.BingWeather | 9WZDNCRFJ3Q2 |
| Bing Search | Microsoft.BingSearch | search Store |
| Solitaire Collection | Microsoft.MicrosoftSolitaireCollection | 9WZDNCRFHWD2 |
| Microsoft Teams (personal) | MSTeams / MicrosoftTeams | XP8BT8DW290MPQ |
| New Outlook | Microsoft.OutlookForWindows | 9NRX63209R7B |
| Microsoft To Do | Microsoft.Todos | 9NBLGGH5R558 |
| Power Automate Desktop | Microsoft.PowerAutomateDesktop | 9NFTCH6J7FHV |
| Dev Home | Microsoft.Windows.DevHome | search Store |
| Get Help | Microsoft.GetHelp | 9PKDZBMV1H3T |
| Feedback Hub | Microsoft.WindowsFeedbackHub | 9NBLGGH4R32N |
| Phone Link | Microsoft.YourPhone | 9NMPJ99VJBWV |
| Cross Device Experience | MicrosoftWindows.CrossDevice | search Store |
| Media Player | Microsoft.ZuneMusic | 9WZDNCRFJ3PT |
| Quick Assist | MicrosoftCorporationII.QuickAssist | 9P7BP5VNWKX5 |
| Widgets | MicrosoftWindows.Client.WebExperience | 9MSSGKG348SP |
| Start Experiences | Microsoft.StartExperiencesApp | 9PC1H9VN18CM |
| Microsoft 365 Copilot / Office hub | Microsoft.MicrosoftOfficeHub | 9WZDNCRD29V9 |
| Cortana | Microsoft.549981C3F5F10 | search Store |
| Copilot | Microsoft.Copilot / Microsoft.Windows.Copilot | 9NHT9RB2F4HD |

Protected allow-list keep-check logs: `Microsoft.GamingApp`, `Microsoft.XboxGamingOverlay`,
`Microsoft.XboxIdentityProvider`, `Microsoft.Xbox.TCUI`, `Microsoft.GamingServices`,
`Microsoft.WindowsStore`, `Microsoft.StorePurchaseApp`, `Microsoft.DesktopAppInstaller`.

---

## OneDrive

| Action | Detail | Undo |
| --- | --- | --- |
| Cloud-only placeholder guard | Scans redirected OneDrive folders for `Offline` / `RecallOnOpen` / `RecallOnDataAccess` / `ReparsePoint+SparseFile` placeholders and tracks copy errors; aborts repoint and uninstall on any issue | n/a |
| Folder locations (User Shell Folders) | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders`: `Desktop`, `Personal`, `My Pictures` written as `REG_EXPAND_SZ` (`%USERPROFILE%\Desktop`, `\Documents`, `\Pictures`); also updates Win11 KFM GUID values `{754AC886-DF64-4CBA-86B5-F7FBF4FBCEF5}`, `{F42EE2D3-909F-4907-8871-4C22FC0BF756}`, `{0DDD015D-B06C-45D5-8C4C-F59713854639}` if pointing inside OneDrive | Restored from `state.json` only when OneDrive is installed (or with `-ForceOneDrivePaths`) |
| Legacy Shell Folders | `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders`: updated consistently as `REG_SZ` if pointing inside OneDrive | Restored from `state.json` when OneDrive is installed (or with `-ForceOneDrivePaths`) |
| Uninstall & startup | Stop OneDrive, run `OneDriveSetup.exe /uninstall`, remove `Microsoft.OneDriveSync`, save and remove `HKCU\...\Run\OneDrive` | Reinstall OneDrive from Microsoft or `winget install Microsoft.OneDrive`; `Undo.ps1` restores `Run\OneDrive` when OneDrive is installed |

---

## Power

| Setting | Command | Undo |
| --- | --- | --- |
| High performance plan | Reuses existing `High performance` scheme from `powercfg /list` (no duplicates); if hidden, runs `powercfg /duplicatescheme 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c`, parses the newly generated GUID, and activates it | With `state.json`: restores `PreviousScheme` only if `-Power` was run. Without `state.json` / `-UseDefaults`: sets Balanced (`381b4222-f694-41f0-9685-ff5bb260df2e`) |

---

## Excluded on Purpose

No Windows services, scheduled tasks, Defender/Security settings, Windows Update policies,
VBS/HVCI/TPM/Secure Boot settings, drivers, audio devices, displays, or personal identifiers are
touched or included in this kit.
