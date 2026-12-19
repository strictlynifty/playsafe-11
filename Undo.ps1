<#
.SYNOPSIS
  Undo.ps1 - reverses the registry, policy, notification-banner, OneDrive-folder and
  power-plan changes made by Debloat.ps1 from PlaySafe 11 (strictlynifty/playsafe-11).

.DESCRIPTION
  * If state.json (written by Debloat.ps1 in this folder) exists and -UseDefaults is not set,
    ONLY the sections and values recorded in state.json are restored to their exact saved
    originals (values that did not exist before are deleted; newly created empty notification
    keys are removed). Untouched sections are never clobbered.
  * If state.json is missing (or -UseDefaults is specified), the script falls back to Windows
    defaults: policy values are deleted, user settings are reset to their usual defaults
    (see CHANGES.md), notification ShowBanner=0 overrides are cleared, and the power plan
    goes back to Balanced.
  * If OneDrive is still uninstalled, Undo skips pointing Desktop/Documents/Pictures back to
    OneDrive (pass -ForceOneDrivePaths or reinstall OneDrive first to override).
  * Removed apps are not reinstalled automatically; Undo lists the Microsoft Store / winget
    command for each app.

  Requires an elevated PowerShell. Supports -DryRun / -WhatIf. Writes a log to .\Logs\ on real runs.
  Idempotent: running it twice does no harm.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\Undo.ps1 -DryRun
  powershell -ExecutionPolicy Bypass -File .\Undo.ps1
  powershell -ExecutionPolicy Bypass -File .\Undo.ps1 -UseDefaults
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$DryRun,
    # Ignore state.json and restore Windows defaults instead.
    [switch]$UseDefaults,
    # Restore saved OneDrive folder paths / Run entry even if OneDrive is not currently installed.
    [switch]$ForceOneDrivePaths
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'

$IsDryRun          = [bool]($DryRun -or $WhatIfPreference)
$KitDir            = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogDir            = Join-Path $KitDir 'Logs'
$StateFile         = Join-Path $KitDir 'state.json'
$LogFile           = Join-Path $LogDir ('Undo_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$script:LogReady   = $false
$script:ErrorCount = 0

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
    Write-Log 'Undo.ps1 must be run from an elevated PowerShell (right-click > Run as administrator). Nothing was changed.' 'ERROR'
    exit 1
}

if (-not $IsDryRun) {
    if (-not (Test-Path -LiteralPath $LogDir)) {
        New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
    }
    $script:LogReady = $true
}

Write-Log ('PlaySafe 11 (Undo.ps1) starting. DryRun={0}, UseDefaults={1}' -f $IsDryRun, [bool]$UseDefaults)

# Helpers -------------------------------------------------------------------
function Get-RegValueInfo {
    param([string]$Path, [string]$Name)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $k = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($null -eq $k) { return $null }
    if ($k.GetValueNames() -notcontains $Name) { return $null }
    $val = $k.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    return [pscustomobject]@{ Value = $val; Type = $k.GetValueKind($Name).ToString() }
}

function Remove-RegValueSafe {
    param([string]$Path, [string]$Name)
    $cur = Get-RegValueInfo -Path $Path -Name $Name
    if ($null -eq $cur) { Write-Log ('Already absent: {0}\{1}' -f $Path, $Name); return }
    if ($IsDryRun) { Write-Log ('WOULD DELETE {0}\{1} (currently {2})' -f $Path, $Name, $cur.Value) 'DRY'; return }
    try {
        Remove-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop
        Write-Log ('DELETED {0}\{1}' -f $Path, $Name) 'OK'
    } catch {
        Write-Log ('FAILED deleting {0}\{1} : {2}' -f $Path, $Name, $_) 'ERROR'
    }
}

function Set-RegValueSafe {
    param([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord')
    $cur = Get-RegValueInfo -Path $Path -Name $Name
    if ($null -ne $cur -and "$($cur.Value)" -eq "$Value" -and $cur.Type -eq $Type) {
        Write-Log ('Already restored: {0}\{1} = {2}' -f $Path, $Name, $Value)
        return
    }
    if ($IsDryRun) { Write-Log ('WOULD RESTORE {0}\{1} = {2} ({3})' -f $Path, $Name, $Value, $Type) 'DRY'; return }
    try {
        if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
        Write-Log ('RESTORED {0}\{1} = {2}' -f $Path, $Name, $Value) 'OK'
    } catch {
        Write-Log ('FAILED restoring {0}\{1} : {2}' -f $Path, $Name, $_) 'ERROR'
    }
}

function Remove-EmptyRegKeySafe {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $k = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($null -eq $k) { return }
    if ($k.ValueCount -eq 0 -and $k.SubKeyCount -eq 0) {
        if ($IsDryRun) { Write-Log ('WOULD REMOVE empty key: ' + $Path) 'DRY'; return }
        try {
            Remove-Item -LiteralPath $Path -ErrorAction Stop
            Write-Log ('REMOVED empty key: ' + $Path) 'OK'
        } catch {
            Write-Log ('FAILED removing empty key {0} : {1}' -f $Path, $_) 'ERROR'
        }
    }
}

# Load state ----------------------------------------------------------------
$state = $null
$hasState = $false
if ((Test-Path -LiteralPath $StateFile) -and -not $UseDefaults) {
    try {
        $rawState = Get-Content -LiteralPath $StateFile -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($rawState)) { throw 'state.json is empty.' }
        $state = $rawState | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $state) { throw 'state.json parsed as null.' }
        $hasState = $true
        Write-Log ('Using saved originals from ' + $StateFile)
    } catch {
        Write-Log ('state.json is corrupt or unreadable ({0}). Aborting so untouched settings are not overwritten. Repair state.json or re-run with -UseDefaults to restore Windows defaults.' -f $_) 'ERROR'
        exit 1
    }
} else {
    Write-Log 'No state.json used; falling back to Windows defaults (policies deleted, settings reset, power plan Balanced).' 'WARN'
}

# 1) Registry values ----------------------------------------------------------
Write-Log '===== Registry / policy values ====='
if ($hasState) {
    $regItems = @()
    if ($state.PSObject.Properties['Registry'] -and $null -ne $state.Registry) {
        $regItems = @($state.Registry)
    }
    if ($regItems.Count -eq 0) {
        Write-Log 'No registry values were recorded in state.json; skipping.'
    } else {
        foreach ($e in $regItems) {
            if ($e.Existed) {
                $t = if ($e.PSObject.Properties['Type'] -and $e.Type) { [string]$e.Type } else { 'DWord' }
                Set-RegValueSafe -Path $e.Path -Name $e.Name -Value $e.Value -Type $t
            } else {
                Remove-RegValueSafe -Path $e.Path -Name $e.Name
            }
        }
    }
} else {
    # Fallback defaults (exact 1:1 parity with every Set-RegValue in Debloat.ps1).
    # $null means "delete the value" (policies and settings that are unset by default).
    $cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    $defaults = @(
        @{ P = $cdm; N = 'ContentDeliveryAllowed';           V = 1 },
        @{ P = $cdm; N = 'SilentInstalledAppsEnabled';       V = 1 },
        @{ P = $cdm; N = 'PreInstalledAppsEnabled';          V = 1 },
        @{ P = $cdm; N = 'OemPreInstalledAppsEnabled';       V = 1 },
        @{ P = $cdm; N = 'SoftLandingEnabled';               V = 1 },
        @{ P = $cdm; N = 'SystemPaneSuggestionsEnabled';     V = 1 },
        @{ P = $cdm; N = 'FeatureManagementEnabled';         V = $null },
        @{ P = $cdm; N = 'RotatingLockScreenOverlayEnabled'; V = 1 },
        @{ P = $cdm; N = 'SubscribedContent-310093Enabled';  V = 1 },
        @{ P = $cdm; N = 'SubscribedContent-338388Enabled';  V = 1 },
        @{ P = $cdm; N = 'SubscribedContent-338389Enabled';  V = 1 },
        @{ P = $cdm; N = 'SubscribedContent-338393Enabled';  V = 1 },
        @{ P = $cdm; N = 'SubscribedContent-353694Enabled';  V = 1 },
        @{ P = $cdm; N = 'SubscribedContent-353696Enabled';  V = 1 },
        @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo'; N = 'Enabled'; V = 1 },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo'; N = 'DisabledByGroupPolicy'; V = $null },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; N = 'AllowTelemetry'; V = $null },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; N = 'EnableActivityFeed';    V = $null },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; N = 'PublishUserActivities'; V = $null },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; N = 'UploadUserActivities';  V = $null },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; N = 'DisableWindowsConsumerFeatures';     V = $null },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; N = 'DisableConsumerAccountStateContent'; V = $null },
        @{ P = 'HKCU:\Software\Policies\Microsoft\Windows\CloudContent'; N = 'DisableTailoredExperiencesWithDiagnosticData';  V = $null },
        @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy'; N = 'TailoredExperiencesWithDiagnosticDataEnabled'; V = 1 },
        @{ P = 'HKCU:\Software\Microsoft\InputPersonalization'; N = 'RestrictImplicitInkCollection';  V = 0 },
        @{ P = 'HKCU:\Software\Microsoft\InputPersonalization'; N = 'RestrictImplicitTextCollection'; V = 0 },
        @{ P = 'HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore'; N = 'HarvestContacts'; V = 1 },
        @{ P = 'HKCU:\Software\Microsoft\Personalization\Settings'; N = 'AcceptedPrivacyPolicy'; V = 1 },
        @{ P = 'HKCU:\Software\Microsoft\Input\TIPC'; N = 'Enabled'; V = 1 },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\InputPersonalization'; N = 'AllowInputPersonalization'; V = $null },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; N = 'TurnOffWindowsCopilot'; V = $null },
        @{ P = 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; N = 'TurnOffWindowsCopilot'; V = $null },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; N = 'DisableAIDataAnalysis'; V = $null },
        @{ P = $adv; N = 'Start_IrisRecommendations'; V = $null },
        @{ P = $adv; N = 'ShowTaskViewButton';        V = $null },
        @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'; N = 'SearchboxTaskbarMode'; V = 1 },
        @{ P = 'HKCU:\Software\Policies\Microsoft\Windows\Explorer'; N = 'DisableSearchBoxSuggestions'; V = $null },
        @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; N = 'AppsUseLightTheme';    V = 1 },
        @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; N = 'SystemUsesLightTheme'; V = 1 },
        @{ P = $adv; N = 'HideIcons'; V = 0 },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; N = 'StartupBoostEnabled';   V = $null },
        @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; N = 'BackgroundModeEnabled'; V = $null }
    )
    foreach ($d in $defaults) {
        if ($null -eq $d.V) { Remove-RegValueSafe -Path $d.P -Name $d.N }
        else { Set-RegValueSafe -Path $d.P -Name $d.N -Value $d.V }
    }
    Write-Log 'Edge auto-launch policies cleared. Edge will recreate its HKCU Run entry automatically if Startup Boost is enabled in Edge settings.'
}

# 2) Notification banners -----------------------------------------------------
Write-Log '===== Notification banners ====='
$nbase = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings'
if ($hasState) {
    $notifItems = @()
    if ($state.PSObject.Properties['Notifications'] -and $null -ne $state.Notifications) {
        $notifItems = @($state.Notifications)
    }
    if ($notifItems.Count -eq 0) {
        Write-Log 'No notification changes were recorded in state.json; skipping.'
    } else {
        foreach ($e in $notifItems) {
            $k = Join-Path $nbase $e.Id
            if ($e.ValueExisted) {
                Set-RegValueSafe -Path $k -Name 'ShowBanner' -Value $e.Value
            } else {
                Remove-RegValueSafe -Path $k -Name 'ShowBanner'
                if ($e.PSObject.Properties['KeyExisted'] -and (-not $e.KeyExisted)) {
                    Remove-EmptyRegKeySafe -Path $k
                }
            }
        }
    }
} elseif (Test-Path -LiteralPath $nbase) {
    # Default: banners on. Remove ShowBanner=0 from every app entry.
    $count = 0
    foreach ($k in @(Get-ChildItem -LiteralPath $nbase -Recurse -ErrorAction SilentlyContinue)) {
        $cur = Get-RegValueInfo -Path $k.PSPath -Name 'ShowBanner'
        if ($null -ne $cur -and "$($cur.Value)" -eq '0') {
            Remove-RegValueSafe -Path $k.PSPath -Name 'ShowBanner'
            $count++
        }
    }
    Write-Log ('Banner setting cleared on {0} entries.' -f $count)
} else {
    Write-Log 'No per-app notification settings found.'
}

# 3) OneDrive folder locations & Run entry ------------------------------------
$pf86 = ${env:ProgramFiles(x86)}
$odInstalled = (Test-Path -LiteralPath "$env:LOCALAPPDATA\Microsoft\OneDrive\OneDrive.exe") -or
               (Test-Path -LiteralPath "$env:ProgramFiles\Microsoft OneDrive\OneDrive.exe") -or
               ($pf86 -and (Test-Path -LiteralPath "$pf86\Microsoft OneDrive\OneDrive.exe")) -or
               [bool](Get-AppxPackage -Name 'Microsoft.OneDriveSync' -ErrorAction SilentlyContinue)

if ($hasState) {
    $odFolders = @()
    if ($state.PSObject.Properties['OneDriveFolders'] -and $null -ne $state.OneDriveFolders) {
        $odFolders = @($state.OneDriveFolders)
    }
    if ($odFolders.Count -gt 0) {
        Write-Log '===== OneDrive folder locations ====='
        if (-not $odInstalled -and -not $ForceOneDrivePaths) {
            Write-Log 'OneDrive is currently uninstalled; skipping OneDrive folder path restore so Desktop/Documents/Pictures stay pointed at your local profile. Reinstall OneDrive first or re-run with -ForceOneDrivePaths.' 'WARN'
        } else {
            $defaultUsf = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
            foreach ($f in $odFolders) {
                $targetPath = if ($f.PSObject.Properties['Path'] -and $f.Path) { [string]$f.Path } else { $defaultUsf }
                $targetType = if ($f.PSObject.Properties['Type'] -and $f.Type) { [string]$f.Type } else { 'ExpandString' }
                Set-RegValueSafe -Path $targetPath -Name $f.Name -Value $f.Original -Type $targetType
            }
        }
    }

    if ($state.PSObject.Properties['OneDriveRun'] -and $null -ne $state.OneDriveRun) {
        Write-Log '===== OneDrive startup entry ====='
        if (-not $odInstalled -and -not $ForceOneDrivePaths) {
            Write-Log 'OneDrive is currently uninstalled; skipping HKCU Run OneDrive startup restore.' 'WARN'
        } else {
            $odRun = $state.OneDriveRun
            $rType = if ($odRun.PSObject.Properties['Type'] -and $odRun.Type) { [string]$odRun.Type } else { 'String' }
            Set-RegValueSafe -Path $odRun.Path -Name $odRun.Name -Value $odRun.Value -Type $rType
        }
    }
}

# 4) Power plan ---------------------------------------------------------------
Write-Log '===== Power plan ====='
$balanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
$shouldRestorePower = $false
$target = $balanced

if ($hasState) {
    if ($state.PSObject.Properties['Power'] -and $null -ne $state.Power -and $state.Power.PSObject.Properties['PreviousScheme'] -and $state.Power.PreviousScheme) {
        $target = [string]$state.Power.PreviousScheme
        $shouldRestorePower = $true
    } else {
        Write-Log 'No power plan change was recorded in state.json; leaving current power plan unchanged.'
    }
} else {
    $shouldRestorePower = $true
}

if ($shouldRestorePower) {
    $active = (powercfg /getactivescheme) -join ' '
    if ($active -match [regex]::Escape($target)) {
        Write-Log ('Power plan already ' + $target)
    } elseif ($IsDryRun) {
        Write-Log ('WOULD SET power plan to ' + $target) 'DRY'
    } else {
        powercfg /setactive $target | Out-Null
        if ($LASTEXITCODE -ne 0 -and $target -ne $balanced) {
            Write-Log 'Previous plan unavailable; falling back to Balanced.' 'WARN'
            powercfg /setactive $balanced | Out-Null
            $target = $balanced
        }
        $now = (powercfg /getactivescheme) -join ' '
        if ($now -match [regex]::Escape($target)) {
            Write-Log ('Active power plan now: ' + $now) 'OK'
        } else {
            Write-Log ('Power plan restore did not take: ' + $now) 'ERROR'
        }
    }
}

# 5) Removed apps and OneDrive: manual reinstall ------------------------------
Write-Log '===== Removed apps (reinstall manually) ====='
$storeIds = [ordered]@{
    'Clipchamp.Clipchamp'                    = '9P1J8S7CCWWT'
    'Microsoft.BingNews'                     = '9WZDNCRFHVFW'
    'Microsoft.BingWeather'                  = '9WZDNCRFJ3Q2'
    'Microsoft.BingSearch'                   = ''
    'Microsoft.MicrosoftSolitaireCollection' = '9WZDNCRFHWD2'
    'MSTeams'                                = 'XP8BT8DW290MPQ'
    'MicrosoftTeams'                         = 'XP8BT8DW290MPQ'
    'Microsoft.OutlookForWindows'            = '9NRX63209R7B'
    'Microsoft.Todos'                        = '9NBLGGH5R558'
    'Microsoft.PowerAutomateDesktop'         = '9NFTCH6J7FHV'
    'Microsoft.Windows.DevHome'              = ''
    'Microsoft.GetHelp'                      = '9PKDZBMV1H3T'
    'Microsoft.WindowsFeedbackHub'           = '9NBLGGH4R32N'
    'Microsoft.YourPhone'                    = '9NMPJ99VJBWV'
    'MicrosoftWindows.CrossDevice'           = ''
    'Microsoft.ZuneMusic'                    = '9WZDNCRFJ3PT'
    'MicrosoftCorporationII.QuickAssist'     = '9P7BP5VNWKX5'
    'MicrosoftWindows.Client.WebExperience'  = '9MSSGKG348SP'
    'Microsoft.StartExperiencesApp'          = '9PC1H9VN18CM'
    'Microsoft.MicrosoftOfficeHub'           = '9WZDNCRD29V9'
    'Microsoft.549981C3F5F10'                = ''
    'Microsoft.Copilot'                      = '9NHT9RB2F4HD'
    'Microsoft.Windows.Copilot'              = '9NHT9RB2F4HD'
}

$removed = @()
if ($hasState) {
    if ($state.PSObject.Properties['RemovedApps'] -and $null -ne $state.RemovedApps) {
        $removed = @($state.RemovedApps | ForEach-Object { $_.Name } | Select-Object -Unique)
    }
    if ($removed.Count -eq 0) {
        Write-Log 'No apps were recorded as removed in state.json.'
    }
} else {
    Write-Log 'No state.json used; listing every app the kit can remove that is currently missing:'
    $removed = @($storeIds.Keys | Where-Object { -not (Get-AppxPackage -Name $_ -ErrorAction SilentlyContinue) -and $_ -notin 'MicrosoftTeams','Microsoft.Windows.Copilot' })
}

foreach ($n in $removed) {
    $id = if ($storeIds.Contains($n)) { $storeIds[$n] } else { '' }
    if ($id) { Write-Log ('  {0}: winget install --id {1} --source msstore   (or search the Microsoft Store)' -f $n, $id) }
    else     { Write-Log ('  {0}: reinstall from the Microsoft Store, or it returns with a Windows feature update' -f $n) }
}
Write-Log 'OneDrive: reinstall from https://www.microsoft.com/microsoft-365/onedrive/download or run: winget install Microsoft.OneDrive'

# Rename state ONLY on a clean real run so a later Debloat run records fresh originals.
if ($hasState -and -not $IsDryRun) {
    if ($script:ErrorCount -eq 0) {
        $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
        Rename-Item -LiteralPath $StateFile -NewName ('state.undone_{0}.json' -f $stamp) -ErrorAction SilentlyContinue
        Write-Log 'state.json archived so a future Debloat run records fresh originals.'
    } else {
        Write-Log 'state.json was NOT archived because one or more errors occurred. Fix the errors and re-run Undo.ps1.' 'WARN'
    }
}

if ($IsDryRun) {
    Write-Log 'Finished dry run: nothing was changed on disk or in Windows.' 'DRY'
} else {
    Write-Log ('Undo finished. Log: ' + $LogFile)
    if ($script:ErrorCount -eq 0) {
        Write-Log 'Sign out and back in, or restart, so all changes take effect.'
    } else {
        Write-Log ('Undo completed with {0} error(s). Review the log before rebooting.' -f $script:ErrorCount) 'ERROR'
    }
}

if ($script:ErrorCount -gt 0) { exit 1 } else { exit 0 }
