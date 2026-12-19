<#
.SYNOPSIS
  PlaySafe 11 (strictlynifty/playsafe-11) - conservative, reversible Windows 11 cleanup
  that turns off ads, suggestions, telemetry policies, Copilot, Recall, bundled promo apps
  and OneDrive while deliberately keeping Xbox sign-in, Xbox Game Bar, Gaming Services,
  the Microsoft Store, App Installer and Minecraft intact.

.DESCRIPTION
  Sections (all default sections run when no section switch is given):
    -Privacy        Tips, suggestions, silent app installs, advertising ID, telemetry,
                    activity history, tailored experiences, inking/typing collection.
    -CopilotAI      Turn off Windows Copilot (policy) and Recall, remove Copilot apps
                    (installed and provisioned).
    -Apps           Remove selected preinstalled apps (per user + provisioned for new users).
    -StartTaskbar   Start recommendations, taskbar search box, Task View button, web results in Start.
    -Notifications  Turn off notification BANNERS per app (notifications still reach the
                    notification center). Does not touch the master Notifications switch.
    -OneDrive       Verify files are local, copy Desktop/Documents/Pictures back to the local
                    profile, update shell/KFM folder keys, and uninstall OneDrive.
    -Power          Switch to the High performance power plan (reusing or duplicating if hidden).
    -Appearance     OPTIONAL (not in the default set): dark mode, hide desktop icons.
    -EdgeAutoLaunch OPTIONAL (not in the default set): stop Microsoft Edge pre-launching at
                    startup via Run entry + official Edge policies (Edge itself stays installed).

  Safety features:
    * Requires an elevated (Run as administrator) PowerShell.
    * -DryRun (or -WhatIf) previews every change without modifying the system or disk.
    * Creates a System Restore point first (skipped in dry runs or with -SkipRestorePoint).
    * Saves original values to state.json (unexpanded REG_EXPAND_SZ preserved) so Undo.ps1
      can put them back exactly; aborts without overwriting if state.json is corrupt.
    * Writes a timestamped log to .\Logs\ on real runs.
    * Idempotent: running twice does not overwrite saved originals or duplicate power plans.
    * App removal uses an explicit removal list AND a protected allow-list.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Debloat.ps1 -DryRun
  powershell -ExecutionPolicy Bypass -File .\Debloat.ps1
  powershell -ExecutionPolicy Bypass -File .\Debloat.ps1 -Privacy -CopilotAI
  powershell -ExecutionPolicy Bypass -File .\Debloat.ps1 -Appearance -EdgeAutoLaunch
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$Privacy,
    [switch]$CopilotAI,
    [switch]$Apps,
    [switch]$StartTaskbar,
    [switch]$Notifications,
    [switch]$OneDrive,
    [switch]$Power,
    [switch]$Appearance,
    [switch]$EdgeAutoLaunch,
    [switch]$DryRun,
    [switch]$SkipRestorePoint,
    # Also remove the apps for every existing user account (Remove-AppxPackage -AllUsers).
    [switch]$AllUsers
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'

# ----------------------------------------------------------------------------
# Setup: dry-run flag, logging, admin check
# ----------------------------------------------------------------------------
$IsDryRun          = [bool]($DryRun -or $WhatIfPreference)
$KitDir            = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogDir            = Join-Path $KitDir 'Logs'
$StateFile         = Join-Path $KitDir 'state.json'
$LogFile           = Join-Path $LogDir ('Debloat_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$script:LogReady   = $false
$script:ErrorCount = 0
$script:StateDirty = $false

function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    if ($Level -eq 'ERROR') { $script:ErrorCount++ }
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    switch ($Level) {
        'WARN'  { Write-Host $line -ForegroundColor Yellow }
        'ERROR' { Write-Host $line -ForegroundColor Red }
        'DRY'   { Write-Host $line -ForegroundColor Cyan }
        'OK'    { Write-Host $line -ForegroundColor Green }
        default { Write-Host $line }
    }
    if ($script:LogReady -and -not $IsDryRun) {
        Add-Content -Path $LogFile -Value $line
    }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Log 'This script must be run from an elevated PowerShell (right-click > Run as administrator). Nothing was changed.' 'ERROR'
    exit 1
}

if (-not $IsDryRun) {
    if (-not (Test-Path -LiteralPath $LogDir)) {
        New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
    }
    $script:LogReady = $true
}

# If no section switch is given, run the default set (optional sections stay off).
$anySection = $Privacy -or $CopilotAI -or $Apps -or $StartTaskbar -or $Notifications -or $OneDrive -or $Power -or $Appearance -or $EdgeAutoLaunch
if (-not $anySection) {
    $Privacy = $CopilotAI = $Apps = $StartTaskbar = $Notifications = $OneDrive = $Power = $true
}

Write-Log ('PlaySafe 11 (Debloat.ps1) starting. DryRun={0}' -f $IsDryRun)
$selected = @()
if ($Privacy)        { $selected += 'Privacy' }
if ($CopilotAI)      { $selected += 'CopilotAI' }
if ($Apps)           { $selected += 'Apps' }
if ($StartTaskbar)   { $selected += 'StartTaskbar' }
if ($Notifications)  { $selected += 'Notifications' }
if ($OneDrive)       { $selected += 'OneDrive' }
if ($Power)          { $selected += 'Power' }
if ($Appearance)     { $selected += 'Appearance' }
if ($EdgeAutoLaunch) { $selected += 'EdgeAutoLaunch' }
Write-Log ('Sections: ' + ($selected -join ', '))

$cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Write-Log ('Windows edition: {0}, build: {1}' -f $cv.EditionID, $cv.CurrentBuild)
if ($cv.EditionID -notmatch 'Professional|Enterprise|Education') {
    Write-Log 'This edition ignores some HKLM policies (for example AllowTelemetry=0 behaves like 1 on Home). See README "Known limits".' 'WARN'
}

# ----------------------------------------------------------------------------
# State: remember original values once, so Undo can restore them exactly
# ----------------------------------------------------------------------------
$State = @{
    Registry        = @()
    RemovedApps     = @()
    Power           = $null
    Notifications   = @()
    OneDriveFolders = @()
    OneDriveRun     = $null
}

if (Test-Path -LiteralPath $StateFile) {
    try {
        $rawState = Get-Content -LiteralPath $StateFile -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($rawState)) {
            throw 'state.json is empty.'
        }
        $loaded = $rawState | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $loaded) {
            throw 'state.json parsed as null.'
        }
        foreach ($n in 'Registry','RemovedApps','Notifications','OneDriveFolders') {
            if ($loaded.PSObject.Properties[$n] -and $null -ne $loaded.$n) {
                $State[$n] = @($loaded.$n)
            }
        }
        if ($loaded.PSObject.Properties['Power'] -and $null -ne $loaded.Power) {
            $State.Power = $loaded.Power
        }
        if ($loaded.PSObject.Properties['OneDriveRun'] -and $null -ne $loaded.OneDriveRun) {
            $State.OneDriveRun = $loaded.OneDriveRun
        }
        Write-Log ('Loaded existing state file: {0}' -f $StateFile)
    } catch {
        Write-Log ('Existing state.json is corrupt or unreadable ({0}). Aborting to protect your saved baseline. Inspect, repair, or back up and remove state.json before re-running.' -f $_) 'ERROR'
        exit 1
    }
}

function Save-State {
    if ($IsDryRun -or -not $script:StateDirty) { return }
    [pscustomobject]$State | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $StateFile -Encoding UTF8
}

function Test-StateHasReg {
    param([string]$Path, [string]$Name)
    foreach ($e in $State.Registry) {
        if ($e.Path -eq $Path -and $e.Name -eq $Name) { return $true }
    }
    return $false
}

function Test-StateHasOneDriveFolder {
    param([string]$Path, [string]$Name)
    foreach ($e in $State.OneDriveFolders) {
        $ep = if ($e.PSObject.Properties['Path'] -and $e.Path) { $e.Path } else { 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' }
        if ($ep -eq $Path -and $e.Name -eq $Name) { return $true }
    }
    return $false
}

function Get-RegValueRaw {
    param([string]$Path, [string]$Name)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $k = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($null -eq $k) { return $null }
    if ($k.GetValueNames() -notcontains $Name) { return $null }
    $val = $k.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    $kind = $k.GetValueKind($Name).ToString()
    return [pscustomobject]@{ Value = $val; Type = $kind }
}

# Set a registry value (creating the key if needed), recording the original first.
function Set-RegValue {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Value,
        [ValidateSet('DWord','String','ExpandString','QWord')][string]$Type = 'DWord',
        [string]$Why = ''
    )
    $keyExists = Test-Path -LiteralPath $Path
    $cur = Get-RegValueRaw -Path $Path -Name $Name
    $existed = ($null -ne $cur)
    $before = if ($existed) { $cur.Value } else { $null }
    $beforeType = if ($existed) { $cur.Type } else { $null }

    if (-not $IsDryRun -and -not (Test-StateHasReg -Path $Path -Name $Name)) {
        $State.Registry += [pscustomobject]@{
            Path    = $Path
            Name    = $Name
            Existed = $existed
            Value   = $before
            Type    = $beforeType
            Removed = $false
        }
        $script:StateDirty = $true
    }

    $beforeText = if ($existed) { "$before" } else { '(not set)' }
    if ($existed -and "$before" -eq "$Value" -and $beforeType -eq $Type) {
        Write-Log ('Already set: {0}\{1} = {2}' -f $Path, $Name, $Value)
        return
    }
    $desc = '{0}\{1}: {2} -> {3}' -f $Path, $Name, $beforeText, $Value
    if ($Why) { $desc += '  (' + $Why + ')' }
    if ($IsDryRun) { Write-Log ('WOULD SET ' + $desc) 'DRY'; return }
    try {
        if (-not $keyExists) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
        Write-Log ('SET ' + $desc) 'OK'
    } catch {
        Write-Log ('FAILED ' + $desc + ' : ' + $_) 'ERROR'
    }
}

# ----------------------------------------------------------------------------
# Restore point
# ----------------------------------------------------------------------------
if (-not $IsDryRun -and -not $SkipRestorePoint) {
    $srCmd = Get-Command -Name 'Checkpoint-Computer' -ErrorAction SilentlyContinue
    if ($null -eq $srCmd) {
        Write-Log 'Checkpoint-Computer is not available in this PowerShell host (run in Windows PowerShell 5.1 for automatic restore points). Continuing without a restore point.' 'WARN'
    } else {
        $srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
        $srPolKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore'
        $srDisabled = $false
        $srItem = Get-Item -LiteralPath $srKey -ErrorAction SilentlyContinue
        if ($null -ne $srItem -and ($srItem.GetValueNames() -contains 'RPSessionInterval')) {
            if ($srItem.GetValue('RPSessionInterval') -eq 0) { $srDisabled = $true }
        }
        $srPolItem = Get-Item -LiteralPath $srPolKey -ErrorAction SilentlyContinue
        if ($null -ne $srPolItem -and ($srPolItem.GetValueNames() -contains 'DisableSR')) {
            if ($srPolItem.GetValue('DisableSR') -eq 1) { $srDisabled = $true }
        }
        if ($srDisabled) {
            Write-Log 'System Protection appears to be disabled on C:. Enable it in System Properties > System Protection if you want automatic restore points.' 'WARN'
        }

        $freqExisted = $false
        $prevFreq = $null
        if ($null -ne $srItem -and ($srItem.GetValueNames() -contains 'SystemRestorePointCreationFrequency')) {
            $freqExisted = $true
            $prevFreq = $srItem.GetValue('SystemRestorePointCreationFrequency')
        }

        $freqChanged = $false
        try {
            if (-not (Test-Path -LiteralPath $srKey)) { New-Item -Path $srKey -Force | Out-Null }
            # Windows allows one restore point per 24h by default; lift that for this call only.
            New-ItemProperty -LiteralPath $srKey -Name 'SystemRestorePointCreationFrequency' -Value 0 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
            $freqChanged = $true
            Checkpoint-Computer -Description 'Before PlaySafe 11' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
            Write-Log 'System Restore point created ("Before PlaySafe 11").' 'OK'
        } catch {
            Write-Log ('Could not create a restore point (System Protection may be disabled on C:): ' + $_) 'WARN'
        } finally {
            if ($freqChanged) {
                try {
                    if (-not $freqExisted) {
                        Remove-ItemProperty -LiteralPath $srKey -Name 'SystemRestorePointCreationFrequency' -ErrorAction SilentlyContinue
                    } else {
                        Set-ItemProperty -LiteralPath $srKey -Name 'SystemRestorePointCreationFrequency' -Value $prevFreq -ErrorAction SilentlyContinue
                    }
                } catch {
                    Write-Log ('Could not restore SystemRestorePointCreationFrequency: ' + $_) 'WARN'
                }
            }
        }
    }
}

# ----------------------------------------------------------------------------
# App lists
# ----------------------------------------------------------------------------
# Apps this kit may remove (Appx package Name / provisioned DisplayName). Exact names.
$RemoveApps = @(
    'Clipchamp.Clipchamp',                    # Clipchamp video editor
    'Microsoft.BingNews',                     # Microsoft News
    'Microsoft.BingWeather',                  # MSN Weather
    'Microsoft.BingSearch',                   # Bing web search app used by Start
    'Microsoft.MicrosoftSolitaireCollection', # Solitaire Collection (ads)
    'MSTeams',                                # personal Microsoft Teams
    'MicrosoftTeams',
    'Microsoft.OutlookForWindows',            # new Outlook
    'Microsoft.Todos',                        # Microsoft To Do
    'Microsoft.PowerAutomateDesktop',
    'Microsoft.Windows.DevHome',
    'Microsoft.GetHelp',
    'Microsoft.WindowsFeedbackHub',
    'Microsoft.YourPhone',                    # Phone Link
    'MicrosoftWindows.CrossDevice',           # Cross Device Experience
    'Microsoft.ZuneMusic',                    # Media Player
    'MicrosoftCorporationII.QuickAssist',
    'MicrosoftWindows.Client.WebExperience',  # Widgets board
    'Microsoft.StartExperiencesApp',          # Start menu promotional content
    'Microsoft.MicrosoftOfficeHub',           # Microsoft 365 Copilot / Office hub
    'Microsoft.549981C3F5F10',                # Cortana
    'Microsoft.Copilot',                      # Copilot app
    'Microsoft.Windows.Copilot'
)
$CopilotApps = @('Microsoft.Copilot', 'Microsoft.Windows.Copilot')

# PROTECTED allow-list: never removed, even if it appeared in the removal list.
# Xbox / Game Bar / Store / installer stack, Minecraft and its dependencies,
# media codecs that games and launchers rely on, and everyday built-in apps.
$KeepApps = @(
    'Microsoft.XboxApp',
    'Microsoft.GamingApp',                    # Xbox app
    'Microsoft.XboxGamingOverlay',            # Xbox Game Bar
    'Microsoft.XboxGameOverlay',
    'Microsoft.XboxIdentityProvider',         # Xbox / Microsoft account sign-in (Minecraft login)
    'Microsoft.XboxSpeechToTextOverlay',
    'Microsoft.Xbox.TCUI',                    # Xbox UI used by sign-in dialogs
    'Microsoft.GamingServices',               # required by the Xbox app / Game Pass / Minecraft installs
    'Microsoft.WindowsStore',
    'Microsoft.StorePurchaseApp',
    'Microsoft.DesktopAppInstaller',          # winget
    'Microsoft.Winget.Source',
    'Microsoft.Services.Store.Engagement',
    'Microsoft.MinecraftUWP',
    'Microsoft.MinecraftWindowsBeta',
    'Microsoft.MinecraftEducationEdition',
    'Microsoft.VCLibs.*',                     # Visual C++ runtime
    'Microsoft.NET.Native.*',
    'Microsoft.UI.Xaml.*',
    'Microsoft.WindowsAppRuntime.*',
    'Microsoft.DirectXRuntime',
    'Microsoft.HEVCVideoExtension',
    'Microsoft.VP9VideoExtensions',
    'Microsoft.AV1VideoExtension',
    'Microsoft.WebMediaExtensions',
    'Microsoft.HEIFImageExtension',
    'Microsoft.WebpImageExtension',
    'Microsoft.RawImageExtension',
    'Microsoft.MPEG2VideoExtension',
    'Microsoft.SecHealthUI',                  # Windows Security
    'Microsoft.MicrosoftStickyNotes',
    'Microsoft.WindowsAlarms',
    'Microsoft.WindowsSoundRecorder',
    'Microsoft.WindowsCamera',
    'Microsoft.Windows.Photos',
    'Microsoft.WindowsNotepad',
    'Microsoft.WindowsCalculator',
    'Microsoft.WindowsTerminal',
    'Microsoft.Paint',
    'Microsoft.ScreenSketch'                  # Snipping Tool
)

function Test-Protected {
    param([string]$Name)
    foreach ($k in $KeepApps) { if ($Name -like $k) { return $true } }
    # Safety net: anything Xbox- or Minecraft-branded is protected.
    if ($Name -like '*Xbox*' -or $Name -like '*Minecraft*') { return $true }
    return $false
}

function Add-RemovedApp {
    param([string]$Name, [string]$Scope)
    foreach ($e in $State.RemovedApps) {
        if ($e.Name -eq $Name -and $e.Scope -eq $Scope) { return }
    }
    $State.RemovedApps += [pscustomobject]@{ Name = $Name; Scope = $Scope }
    $script:StateDirty = $true
}

# ----------------------------------------------------------------------------
# Section: Privacy
# ----------------------------------------------------------------------------
if ($Privacy) {
    Write-Log '===== Privacy ====='
    $cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    Set-RegValue $cdm 'ContentDeliveryAllowed'           0 -Why 'master switch for suggested content'
    Set-RegValue $cdm 'SilentInstalledAppsEnabled'       0 -Why 'stop silent installs of promoted apps'
    Set-RegValue $cdm 'PreInstalledAppsEnabled'          0 -Why 'promoted preinstalled apps'
    Set-RegValue $cdm 'OemPreInstalledAppsEnabled'       0 -Why 'OEM promoted apps'
    Set-RegValue $cdm 'SoftLandingEnabled'               0 -Why 'tips and suggestions pop-ups'
    Set-RegValue $cdm 'SystemPaneSuggestionsEnabled'     0 -Why 'suggestions in Start'
    Set-RegValue $cdm 'FeatureManagementEnabled'         0 -Why 'suggested features / content delivery'
    Set-RegValue $cdm 'RotatingLockScreenOverlayEnabled' 0 -Why 'fun facts / tips on the lock screen'
    Set-RegValue $cdm 'SubscribedContent-310093Enabled'  0 -Why 'welcome experience after updates'
    Set-RegValue $cdm 'SubscribedContent-338388Enabled'  0 -Why 'Start suggestions'
    Set-RegValue $cdm 'SubscribedContent-338389Enabled'  0 -Why 'tips and suggestions'
    Set-RegValue $cdm 'SubscribedContent-338393Enabled'  0 -Why 'suggested content in Settings'
    Set-RegValue $cdm 'SubscribedContent-353694Enabled'  0 -Why 'suggested content in Settings'
    Set-RegValue $cdm 'SubscribedContent-353696Enabled'  0 -Why 'suggested content in Settings'
    # RotatingLockScreenEnabled (Windows Spotlight wallpaper) is intentionally left alone.

    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0 -Why 'advertising ID'
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo' 'DisabledByGroupPolicy' 1 -Why 'advertising ID off by policy'

    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0 -Why 'diagnostic data at minimum (Pro/Enterprise; Home treats 0 as 1)'
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableActivityFeed'    0 -Why 'activity history'
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'PublishUserActivities' 0 -Why 'activity history'
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'UploadUserActivities'  0 -Why 'activity history'

    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures'     1 -Why 'no suggested/promoted apps from Microsoft'
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableConsumerAccountStateContent' 1 -Why 'no account-based tips in Settings/Start'

    Set-RegValue 'HKCU:\Software\Policies\Microsoft\Windows\CloudContent' 'DisableTailoredExperiencesWithDiagnosticData'  1 -Why 'tailored experiences off (policy)'
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled' 0 -Why 'tailored experiences off (setting)'

    # Inking and typing personalization: all five user keys plus machine policy so Windows does not reset them.
    Set-RegValue 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitInkCollection'  1 -Why 'stop inking data collection'
    Set-RegValue 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitTextCollection' 1 -Why 'stop typing data collection'
    Set-RegValue 'HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore' 'HarvestContacts' 0 -Why 'stop contact harvesting for typing personalization'
    Set-RegValue 'HKCU:\Software\Microsoft\Personalization\Settings' 'AcceptedPrivacyPolicy' 0 -Why 'disable inking/typing personalization privacy policy acceptance'
    Set-RegValue 'HKCU:\Software\Microsoft\Input\TIPC' 'Enabled' 0 -Why 'stop sending inking and typing diagnostic data'
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\InputPersonalization' 'AllowInputPersonalization' 0 -Why 'disable inking/typing personalization by policy'
    Save-State
}

# ----------------------------------------------------------------------------
# Section: Copilot / AI
# ----------------------------------------------------------------------------
if ($CopilotAI) {
    Write-Log '===== Copilot / AI ====='
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1 -Why 'Copilot off (machine)'
    Set-RegValue 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1 -Why 'Copilot off (user)'
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' 'DisableAIDataAnalysis'      1 -Why 'Recall snapshots off'
    Save-State
}

# ----------------------------------------------------------------------------
# Section: Apps (per user + provisioned). -CopilotAI alone also removes Copilot apps.
# ----------------------------------------------------------------------------
if ($Apps -or $CopilotAI) {
    Write-Log '===== Apps ====='
    $targets = if ($Apps) { $RemoveApps } else { $CopilotApps }

    # 1) Installed for the current user (or all users with -AllUsers)
    foreach ($name in $targets) {
        if (Test-Protected $name) { Write-Log ('PROTECTED, not removing: ' + $name) 'WARN'; continue }
        if ($AllUsers) { $pkgs = @(Get-AppxPackage -AllUsers -Name $name -ErrorAction SilentlyContinue) }
        else           { $pkgs = @(Get-AppxPackage -Name $name -ErrorAction SilentlyContinue) }
        foreach ($p in $pkgs) {
            if (Test-Protected $p.Name) { Write-Log ('PROTECTED, not removing: ' + $p.Name) 'WARN'; continue }
            if ($IsDryRun) { Write-Log ('WOULD REMOVE app (installed): ' + $p.PackageFullName) 'DRY'; continue }
            try {
                if ($AllUsers) { Remove-AppxPackage -Package $p.PackageFullName -AllUsers -ErrorAction Stop }
                else           { Remove-AppxPackage -Package $p.PackageFullName -ErrorAction Stop }
                Write-Log ('REMOVED app (installed): ' + $p.PackageFullName) 'OK'
                Add-RemovedApp $p.Name 'Installed'
            } catch { Write-Log ('FAILED removing ' + $p.PackageFullName + ' : ' + $_) 'ERROR' }
        }
    }

    # 2) Provisioned copies, which Windows installs for every NEW user account
    if ($Apps -or $CopilotAI) {
        try {
            $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)
            foreach ($pp in $prov) {
                if ($targets -notcontains $pp.DisplayName) { continue }
                if (Test-Protected $pp.DisplayName) { Write-Log ('PROTECTED, not removing provisioned: ' + $pp.DisplayName) 'WARN'; continue }
                if ($IsDryRun) { Write-Log ('WOULD REMOVE app (provisioned): ' + $pp.DisplayName) 'DRY'; continue }
                try {
                    Remove-AppxProvisionedPackage -Online -PackageName $pp.PackageName -ErrorAction Stop | Out-Null
                    Write-Log ('REMOVED app (provisioned): ' + $pp.DisplayName) 'OK'
                    Add-RemovedApp $pp.DisplayName 'Provisioned'
                } catch { Write-Log ('FAILED removing provisioned ' + $pp.DisplayName + ' : ' + $_) 'ERROR' }
            }
        } catch { Write-Log ('Could not list provisioned packages: ' + $_) 'ERROR' }
    }

    # Confirm the protected gaming components are still present.
    $keepCheck = @(
        'Microsoft.GamingApp',
        'Microsoft.XboxGamingOverlay',
        'Microsoft.XboxIdentityProvider',
        'Microsoft.Xbox.TCUI',
        'Microsoft.GamingServices',
        'Microsoft.WindowsStore',
        'Microsoft.StorePurchaseApp',
        'Microsoft.DesktopAppInstaller'
    )
    foreach ($k in $keepCheck) {
        $present = [bool](Get-AppxPackage -Name $k -ErrorAction SilentlyContinue)
        Write-Log ('Keep-check {0}: {1}' -f $k, $(if ($present) { 'installed' } else { 'not installed' }))
    }
    Save-State
}

# ----------------------------------------------------------------------------
# Section: Start / Taskbar
# ----------------------------------------------------------------------------
if ($StartTaskbar) {
    Write-Log '===== Start / Taskbar ====='
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-RegValue $adv 'Start_IrisRecommendations' 0 -Why 'no recommendations/tips in Start'
    Set-RegValue $adv 'ShowTaskViewButton'        0 -Why 'hide Task View button'
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'SearchboxTaskbarMode' 0 -Why 'hide taskbar search box (Win+S or typing in Start still searches)'
    Set-RegValue 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1 -Why 'no Bing web results in Start/Search'
    Save-State
}

# ----------------------------------------------------------------------------
# Section: Notifications (banners only)
# ----------------------------------------------------------------------------
if ($Notifications) {
    Write-Log '===== Notifications (banners) ====='
    $pnKey = Get-Item -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' -ErrorAction SilentlyContinue
    $toast = if ($null -ne $pnKey -and ($pnKey.GetValueNames() -contains 'ToastEnabled')) { $pnKey.GetValue('ToastEnabled') } else { $null }
    if ($null -ne $toast -and $toast -eq 0) {
        Write-Log 'The master Notifications switch (Settings > System > Notifications) is OFF, so nothing reaches the notification center either. This kit does not change it.' 'WARN'
    }

    $base = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings'
    if (-not (Test-Path -LiteralPath $base) -and -not $IsDryRun) { New-Item -Path $base -Force | Out-Null }

    # App IDs: existing notification entries (including existing nested Win32 {GUID}\... leaf keys)
    # + single-segment Start menu AUMIDs + common system toasts.
    # Win32 {GUID}\... paths from shell:AppsFolder are skipped if not already present so New-Item
    # never creates accidental nested subkey trees for apps that never send toasts.
    $ids = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $base) {
        $baseItem = Get-Item -LiteralPath $base
        $basePrefix = $baseItem.Name + '\'
        foreach ($child in @(Get-ChildItem -LiteralPath $base -ErrorAction SilentlyContinue)) {
            if ($child.PSChildName -like '{*') {
                foreach ($sub in @(Get-ChildItem -LiteralPath $child.PSPath -Recurse -ErrorAction SilentlyContinue)) {
                    if ($sub.SubKeyCount -eq 0 -or ($sub.GetValueNames() -contains 'ShowBanner')) {
                        $rel = $sub.Name.Substring($basePrefix.Length)
                        if (-not $ids.Contains($rel)) { $ids.Add($rel) }
                    }
                }
            } else {
                if (-not $ids.Contains($child.PSChildName)) { $ids.Add($child.PSChildName) }
            }
        }
    }
    try {
        $sh = New-Object -ComObject Shell.Application
        foreach ($i in $sh.NameSpace('shell:AppsFolder').Items()) {
            $p = [string]$i.Path
            if ($p -and $p -notmatch '^http' -and $p -notmatch 'AutoGenerated' -and $p -notmatch ';PrivateBrowsing' -and $p -notmatch 'unins' -and $p -notmatch '[\\/]') {
                if (-not $ids.Contains($p)) { $ids.Add($p) }
            }
        }
    } catch { Write-Log ('Could not enumerate installed apps: ' + $_) 'WARN' }

    $sysToasts = @(
        'Windows.SystemToast.SecurityAndMaintenance',
        'Windows.SystemToast.AutoPlay',
        'Windows.SystemToast.StartupApp',
        'Windows.SystemToast.Suggested',
        'Windows.SystemToast.WindowsTip',
        'Windows.SystemToast.LowDisk',
        'Windows.SystemToast.Explorer',
        'Windows.SystemToast.Win32App',
        'Windows.SystemToast.WindowsUpdate.MoNotification',
        'Windows.SystemToast.WindowsUpdate.MoUsoCoreWorker',
        'Windows.SystemToast.BackupReminder',
        'Windows.SystemToast.CapabilityAccess'
    )
    foreach ($s in $sysToasts) {
        if (-not $ids.Contains($s)) { $ids.Add($s) }
    }

    $changed = 0
    foreach ($id in $ids) {
        $k = Join-Path $base $id
        $keyExists = Test-Path -LiteralPath $k
        $cur = Get-RegValueRaw -Path $k -Name 'ShowBanner'
        $existed = ($null -ne $cur)
        $before = if ($existed) { $cur.Value } else { $null }

        $known = $false
        foreach ($e in $State.Notifications) { if ($e.Id -eq $id) { $known = $true; break } }
        if (-not $IsDryRun -and -not $known) {
            $State.Notifications += [pscustomobject]@{
                Id           = $id
                KeyExisted   = $keyExists
                ValueExisted = $existed
                Value        = $before
            }
            $script:StateDirty = $true
        }
        if ($existed -and "$before" -eq '0') { continue }
        if ($IsDryRun) { Write-Log ('WOULD TURN OFF banner: ' + $id) 'DRY'; $changed++; continue }
        try {
            if (-not $keyExists) { New-Item -Path $k -Force | Out-Null }
            New-ItemProperty -LiteralPath $k -Name 'ShowBanner' -Value 0 -PropertyType DWord -Force | Out-Null
            $changed++
        } catch { Write-Log ('FAILED banner setting for ' + $id + ' : ' + $_) 'ERROR' }
    }
    Write-Log ('Notification banners turned off for {0} app entries (of {1} checked).' -f $changed, $ids.Count) 'OK'
    Write-Log 'Apps installed later may still show banners until this section is run again.'
    Save-State
}

# ----------------------------------------------------------------------------
# Section: OneDrive
# ----------------------------------------------------------------------------
if ($OneDrive) {
    Write-Log '===== OneDrive ====='
    $usf = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $sf  = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders'

    $folderSpecs = @(
        @{
            Name        = 'Desktop'
            KfmGuid     = '{754AC886-DF64-4CBA-86B5-F7FBF4FBCEF5}'
            ExpandValue = '%USERPROFILE%\Desktop'
            LocalPath   = (Join-Path $env:USERPROFILE 'Desktop')
        },
        @{
            Name        = 'Personal'
            KfmGuid     = '{F42EE2D3-909F-4907-8871-4C22FC0BF756}'
            ExpandValue = '%USERPROFILE%\Documents'
            LocalPath   = (Join-Path $env:USERPROFILE 'Documents')
        },
        @{
            Name        = 'My Pictures'
            KfmGuid     = '{0DDD015D-B06C-45D5-8C4C-F59713854639}'
            ExpandValue = '%USERPROFILE%\Pictures'
            LocalPath   = (Join-Path $env:USERPROFILE 'Pictures')
        }
    )

    $odRoots = @($env:OneDrive, $env:OneDriveConsumer, (Join-Path $env:USERPROFILE 'OneDrive')) |
               Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
               ForEach-Object { $_.TrimEnd('\') } |
               Select-Object -Unique

    function Test-PathUnderOneDrive {
        param([string]$CandidatePath)
        if ([string]::IsNullOrWhiteSpace($CandidatePath)) { return $false }
        $norm = $CandidatePath.TrimEnd('\')
        foreach ($r in $odRoots) {
            if ($norm -ieq $r -or $norm.StartsWith(($r + '\'), [System.StringComparison]::OrdinalIgnoreCase)) {
                return $true
            }
        }
        return $false
    }

    function Test-HasCloudOnlyPlaceholders {
        param([string]$FolderPath)
        $cloudFiles = New-Object System.Collections.Generic.List[string]
        if (-not (Test-Path -LiteralPath $FolderPath)) { return $cloudFiles }
        # Windows Cloud Files placeholder flags:
        # Offline (0x1000), RecallOnOpen (0x00040000), RecallOnDataAccess (0x00400000),
        # or ReparsePoint (0x0400) combined with SparseFile (0x0200).
        foreach ($item in @(Get-ChildItem -LiteralPath $FolderPath -Recurse -Force -ErrorAction SilentlyContinue)) {
            if ($item.PSIsContainer) { continue }
            $attr = [int]$item.Attributes
            $isOffline  = ($attr -band 0x1000) -ne 0
            $isRecall   = (($attr -band 0x00400000) -ne 0) -or (($attr -band 0x00040000) -ne 0)
            $isSparseRp = (($attr -band 0x0400) -ne 0) -and (($attr -band 0x0200) -ne 0)
            if ($isOffline -or $isRecall -or $isSparseRp) {
                $cloudFiles.Add($item.FullName)
            }
        }
        return $cloudFiles
    }

    $odAbortUninstall = $false
    foreach ($spec in $folderSpecs) {
        $rawUsf = Get-RegValueRaw -Path $usf -Name $spec.Name
        if ($null -eq $rawUsf -or [string]::IsNullOrWhiteSpace([string]$rawUsf.Value)) { continue }
        $currentRaw = [string]$rawUsf.Value
        $expanded = [Environment]::ExpandEnvironmentVariables($currentRaw)
        if (-not (Test-PathUnderOneDrive -CandidatePath $expanded)) {
            Write-Log ('{0} is already local: {1}' -f $spec.Name, $expanded)
            continue
        }

        $placeholders = Test-HasCloudOnlyPlaceholders -FolderPath $expanded
        if ($placeholders.Count -gt 0) {
            Write-Log ('ABORTED OneDrive move for {0}: detected {1} cloud-only Files On-Demand placeholder(s) in {2}. Right-click the folder in OneDrive, select "Always keep on this device", wait for sync to finish, then re-run -OneDrive. Skipping folder repoint and OneDrive uninstall to prevent data loss.' -f $spec.Name, $placeholders.Count, $expanded) 'ERROR'
            $odAbortUninstall = $true
            continue
        }

        $local = $spec.LocalPath
        if ($IsDryRun) {
            Write-Log ('WOULD MOVE {0}: {1} -> {2} (REG_EXPAND_SZ: {3}; hidden files included, nothing deleted)' -f $spec.Name, $expanded, $local, $spec.ExpandValue) 'DRY'
            continue
        }

        try {
            if (-not (Test-Path -LiteralPath $local)) {
                New-Item -ItemType Directory -Path $local -Force -ErrorAction Stop | Out-Null
            }
            $copyErrors = @()
            if (Test-Path -LiteralPath $expanded) {
                # Copy (including hidden items) rather than move so nothing is lost on failure.
                foreach ($child in @(Get-ChildItem -LiteralPath $expanded -Force -ErrorAction SilentlyContinue)) {
                    $err = @()
                    Copy-Item -LiteralPath $child.FullName -Destination $local -Recurse -Force -ErrorVariable err -ErrorAction Continue
                    if ($err.Count -gt 0) { $copyErrors += $err }
                }
            }
            if ($copyErrors.Count -gt 0) {
                Write-Log ('ABORTED OneDrive move for {0}: {1} error(s) occurred while copying files from {2} to {3}. First error: {4}. Skipping folder repoint and OneDrive uninstall to prevent data loss.' -f $spec.Name, $copyErrors.Count, $expanded, $local, $copyErrors[0]) 'ERROR'
                $odAbortUninstall = $true
                continue
            }

            # Record and update User Shell Folders (named value) as REG_EXPAND_SZ
            if (-not (Test-StateHasOneDriveFolder -Path $usf -Name $spec.Name)) {
                $State.OneDriveFolders += [pscustomobject]@{
                    Path     = $usf
                    Name     = $spec.Name
                    Original = $currentRaw
                    Type     = $rawUsf.Type
                }
                $script:StateDirty = $true
            }
            New-ItemProperty -LiteralPath $usf -Name $spec.Name -Value $spec.ExpandValue -PropertyType ExpandString -Force -ErrorAction Stop | Out-Null

            # Record and update Win11 KFM GUID value in User Shell Folders if present and pointing into OneDrive
            $rawKfm = Get-RegValueRaw -Path $usf -Name $spec.KfmGuid
            if ($null -ne $rawKfm -and (Test-PathUnderOneDrive -CandidatePath ([Environment]::ExpandEnvironmentVariables([string]$rawKfm.Value)))) {
                if (-not (Test-StateHasOneDriveFolder -Path $usf -Name $spec.KfmGuid)) {
                    $State.OneDriveFolders += [pscustomobject]@{
                        Path     = $usf
                        Name     = $spec.KfmGuid
                        Original = [string]$rawKfm.Value
                        Type     = $rawKfm.Type
                    }
                    $script:StateDirty = $true
                }
                New-ItemProperty -LiteralPath $usf -Name $spec.KfmGuid -Value $spec.ExpandValue -PropertyType ExpandString -Force -ErrorAction Stop | Out-Null
            }

            # Record and update legacy Shell Folders (expanded string) if present and pointing into OneDrive
            $rawSf = Get-RegValueRaw -Path $sf -Name $spec.Name
            if ($null -ne $rawSf -and (Test-PathUnderOneDrive -CandidatePath ([string]$rawSf.Value))) {
                if (-not (Test-StateHasOneDriveFolder -Path $sf -Name $spec.Name)) {
                    $State.OneDriveFolders += [pscustomobject]@{
                        Path     = $sf
                        Name     = $spec.Name
                        Original = [string]$rawSf.Value
                        Type     = $rawSf.Type
                    }
                    $script:StateDirty = $true
                }
                New-ItemProperty -LiteralPath $sf -Name $spec.Name -Value $local -PropertyType String -Force -ErrorAction Stop | Out-Null
            }

            Write-Log ('MOVED {0} back to {1} (REG_EXPAND_SZ: {2}; original OneDrive copy left in place)' -f $spec.Name, $local, $spec.ExpandValue) 'OK'
        } catch {
            Write-Log ('FAILED moving {0} : {1}' -f $spec.Name, $_) 'ERROR'
            $odAbortUninstall = $true
        }
    }
    Save-State

    $pf86 = ${env:ProgramFiles(x86)}
    $odInstalled = (Test-Path -LiteralPath "$env:LOCALAPPDATA\Microsoft\OneDrive\OneDrive.exe") -or
                   (Test-Path -LiteralPath "$env:ProgramFiles\Microsoft OneDrive\OneDrive.exe") -or
                   ($pf86 -and (Test-Path -LiteralPath "$pf86\Microsoft OneDrive\OneDrive.exe")) -or
                   [bool](Get-AppxPackage -Name 'Microsoft.OneDriveSync' -ErrorAction SilentlyContinue)

    if ($odAbortUninstall) {
        Write-Log 'Skipped OneDrive uninstall because one or more OneDrive folder copies did not complete safely.' 'WARN'
    } elseif (-not $odInstalled) {
        Write-Log 'OneDrive does not appear to be installed.'
    } elseif ($IsDryRun) {
        Write-Log 'WOULD STOP OneDrive, run OneDriveSetup.exe /uninstall, remove Microsoft.OneDriveSync, and remove its HKCU Run startup entry.' 'DRY'
    } else {
        Get-Process -Name 'OneDrive' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        $setup = @("$env:SystemRoot\SysWOW64\OneDriveSetup.exe", "$env:SystemRoot\System32\OneDriveSetup.exe") |
                 Where-Object { Test-Path -LiteralPath $_ } |
                 Select-Object -First 1
        if ($setup) {
            $p = Start-Process -FilePath $setup -ArgumentList '/uninstall' -Wait -PassThru
            Write-Log ('Ran {0} /uninstall (exit {1})' -f $setup, $p.ExitCode)
        } else {
            Write-Log 'OneDriveSetup.exe not found.' 'WARN'
        }
        foreach ($od in @(Get-AppxPackage -Name 'Microsoft.OneDriveSync' -ErrorAction SilentlyContinue)) {
            try {
                Remove-AppxPackage -Package $od.PackageFullName -ErrorAction Stop
                Write-Log ('REMOVED ' + $od.PackageFullName) 'OK'
            } catch {
                Write-Log ('FAILED removing OneDriveSync: ' + $_) 'WARN'
            }
        }
        $runPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
        $rawOdRun = Get-RegValueRaw -Path $runPath -Name 'OneDrive'
        if ($null -ne $rawOdRun) {
            if ($null -eq $State.OneDriveRun) {
                $State.OneDriveRun = [pscustomobject]@{
                    Path  = $runPath
                    Name  = 'OneDrive'
                    Value = $rawOdRun.Value
                    Type  = $rawOdRun.Type
                }
                $script:StateDirty = $true
            }
            try {
                Remove-ItemProperty -LiteralPath $runPath -Name 'OneDrive' -ErrorAction Stop
                Write-Log 'Removed OneDrive startup entry (saved to state.json).' 'OK'
            } catch {
                Write-Log ('FAILED removing OneDrive startup entry: ' + $_) 'ERROR'
            }
        }
        Save-State

        $still = (Test-Path -LiteralPath "$env:LOCALAPPDATA\Microsoft\OneDrive\OneDrive.exe") -or
                 (Test-Path -LiteralPath "$env:ProgramFiles\Microsoft OneDrive\OneDrive.exe") -or
                 ($pf86 -and (Test-Path -LiteralPath "$pf86\Microsoft OneDrive\OneDrive.exe"))
        if ($still) { Write-Log 'OneDrive files still present; a restart may finish the uninstall.' 'WARN' }
        else { Write-Log 'OneDrive uninstalled.' 'OK' }
        Write-Log 'Leftover OneDrive folders (if any) are left for you to review and delete yourself.'
    }
}

# ----------------------------------------------------------------------------
# Section: Power
# ----------------------------------------------------------------------------
if ($Power) {
    Write-Log '===== Power ====='
    $highBuiltin = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
    $activeLine = (powercfg /getactivescheme) -join ' '
    $activeGuid = if ($activeLine -match '([0-9a-fA-F-]{36})') { $matches[1].ToLowerInvariant() } else { $null }

    # Find an existing High performance scheme first so re-runs never create duplicates.
    $listLines = @(powercfg /list)
    $existingHighGuid = $null
    foreach ($line in $listLines) {
        if ($line -match 'Power Scheme GUID:\s+([0-9a-fA-F-]{36})\s+\(([^)]+)\)') {
            $g = $matches[1].ToLowerInvariant()
            $label = $matches[2].Trim()
            if ($g -eq $highBuiltin) {
                $existingHighGuid = $g
                break
            }
            if ($null -eq $existingHighGuid -and $label -ieq 'High performance') {
                $existingHighGuid = $g
            }
        }
    }

    if (-not $IsDryRun -and $null -eq $State.Power -and $activeGuid) {
        $State.Power = [pscustomobject]@{ PreviousScheme = $activeGuid }
        $script:StateDirty = $true
    }

    if ($null -ne $existingHighGuid -and $activeGuid -eq $existingHighGuid) {
        Write-Log ('High performance is already the active power plan ({0}).' -f $existingHighGuid)
    } elseif ($IsDryRun) {
        if ($null -ne $existingHighGuid) {
            Write-Log ('WOULD SWITCH power plan {0} -> High performance ({1})' -f $activeGuid, $existingHighGuid) 'DRY'
        } else {
            Write-Log ('WOULD DUPLICATE hidden High performance scheme and switch from {0}' -f $activeGuid) 'DRY'
        }
    } else {
        $targetGuid = $existingHighGuid
        if ($null -eq $targetGuid) {
            $dupOut = (powercfg /duplicatescheme $highBuiltin) -join ' '
            if ($dupOut -match '([0-9a-fA-F-]{36})') {
                $targetGuid = $matches[1].ToLowerInvariant()
                Write-Log ('The High performance plan was hidden; created copy {0}.' -f $targetGuid)
            } else {
                Write-Log ('Failed to duplicate hidden High performance plan: ' + $dupOut) 'ERROR'
            }
        }
        if ($null -ne $targetGuid) {
            powercfg /setactive $targetGuid | Out-Null
            $now = (powercfg /getactivescheme) -join ' '
            if ($now -match [regex]::Escape($targetGuid)) {
                Write-Log ('Active power plan: High performance ({0}).' -f $targetGuid) 'OK'
            } else {
                Write-Log ('Power plan change did not take (target {0}, active: {1}).' -f $targetGuid, $now) 'ERROR'
            }
        }
    }
    Save-State
}

# ----------------------------------------------------------------------------
# Optional section: Appearance (dark mode, hide desktop icons)
# ----------------------------------------------------------------------------
if ($Appearance) {
    Write-Log '===== Appearance (optional) ====='
    $pers = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    Set-RegValue $pers 'AppsUseLightTheme'    0 -Why 'dark mode for apps'
    Set-RegValue $pers 'SystemUsesLightTheme' 0 -Why 'dark mode for Windows'
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'HideIcons' 1 -Why 'hide desktop icons (files are not deleted)'
    Save-State
}

# ----------------------------------------------------------------------------
# Optional section: Edge auto-launch (Edge itself remains installed and usable)
# ----------------------------------------------------------------------------
if ($EdgeAutoLaunch) {
    Write-Log '===== Edge auto-launch (optional) ====='
    $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $names = @()
    if (Test-Path -LiteralPath $run) {
        $runKey = Get-Item -LiteralPath $run
        $names = @($runKey.GetValueNames() | Where-Object { $_ -like 'MicrosoftEdgeAutoLaunch*' })
    }
    if ($names.Count -eq 0) {
        Write-Log 'Edge HKCU Run auto-launch entry not present.'
    }
    foreach ($n in $names) {
        $rawRun = Get-RegValueRaw -Path $run -Name $n
        if (-not $IsDryRun -and -not (Test-StateHasReg -Path $run -Name $n)) {
            $State.Registry += [pscustomobject]@{
                Path    = $run
                Name    = $n
                Existed = $true
                Value   = $rawRun.Value
                Type    = $rawRun.Type
                Removed = $true
            }
            $script:StateDirty = $true
        }
        if ($IsDryRun) { Write-Log ('WOULD REMOVE startup entry ' + $n) 'DRY'; continue }
        try {
            Remove-ItemProperty -LiteralPath $run -Name $n -ErrorAction Stop
            Write-Log ('REMOVED startup entry ' + $n) 'OK'
        } catch {
            Write-Log ('FAILED removing startup entry ' + $n + ' : ' + $_) 'ERROR'
        }
    }

    # Official Edge policies stop Edge from recreating the startup entry or running in the background.
    $edgePol = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
    Set-RegValue $edgePol 'StartupBoostEnabled'   0 -Why 'prevent Edge Startup Boost pre-launch'
    Set-RegValue $edgePol 'BackgroundModeEnabled' 0 -Why 'prevent Edge background extensions/process after close'
    Write-Log 'Microsoft Edge itself remains installed and works normally when you open it.'
    Save-State
}

if ($IsDryRun) {
    Write-Log 'Finished dry run: nothing was changed on disk or in Windows.' 'DRY'
} else {
    Write-Log ('Finished. Log: {0}' -f $LogFile)
    if ($script:ErrorCount -eq 0) {
        Write-Log 'Sign out and back in, or restart, so all changes take effect.'
    } else {
        Write-Log ('Completed with {0} error(s). Review the log before rebooting.' -f $script:ErrorCount) 'ERROR'
    }
}

if ($script:ErrorCount -gt 0) { exit 1 } else { exit 0 }
