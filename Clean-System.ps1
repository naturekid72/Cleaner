<#
.SYNOPSIS
    Umfassendes, modulares und sicheres PowerShell-Bereinigungsskript für Windows.

.DESCRIPTION
    Bereinigt temporäre Dateien, Caches, Fehlerberichte, Shader, Browser-Caches
    und Update-Reste, ohne Windows-Berechtigungen (ACLs), Benutzerdaten (Passwörter/Cookies)
    oder wichtige Systemdateien zu gefährden.

.PARAMETER All
    Aktiviert alle sicheren Standard-Erweiterungen (RecycleBin, BrowserCache, ShaderCache, ErrorReports, DeliveryOptimization).

.PARAMETER IncludeRecycleBin
    Leert den Papierkorb aller Laufwerke.

.PARAMETER IncludeBrowserCache
    Löscht ausschließlich Web-, Bild- und Code-Caches von Edge, Chrome und Firefox (Passwörter, Cookies und Lesezeichen bleiben erhalten!).

.PARAMETER IncludeShaderCache
    Löscht DirectX-, NVIDIA-, AMD- und Intel-Shader-Caches.

.PARAMETER IncludeErrorReports
    Bereinigt Windows Error Reporting (WER) Absturzberichte und Warteschlangen.

.PARAMETER IncludeDeliveryOptimization
    Bereinigt den Zwischenspeicher der Windows-Übermittlungsoptimierung (P2P-Update-Cache).

.PARAMETER RunDismCleanup
    Führt eine DISM-Komponentenbereinigung (WinSxS) durch, um veraltete Windows-Update-Komponenten zu entfernen (benötigt Administrator-Rechte).

.PARAMETER SkipWindowsUpdate
    Überspringt das Bereinigen des Windows Update Download-Ordners (SoftwareDistribution).

.PARAMETER WhatIf
    Simuliert die Bereinigung und listet alle betroffenen Dateien auf, ohne etwas zu löschen.

.EXAMPLE
    .\Clean-System.ps1 -WhatIf
    Führt eine Simulation der Standardbereinigung durch.

.EXAMPLE
    .\Clean-System.ps1 -All
    Bereinigt Standard-Temp-Dateien plus Papierkorb, Browser-Caches, Shader und Fehlerberichte.

.EXAMPLE
    .\Clean-System.ps1 -All -RunDismCleanup
    Vollständige Maximal-Bereinigung inklusive WinSxS-Systembereinigung.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$All,
    [switch]$IncludeRecycleBin,
    [switch]$IncludeBrowserCache,
    [switch]$IncludeShaderCache,
    [switch]$IncludeErrorReports,
    [switch]$IncludeDeliveryOptimization,
    [switch]$RunDismCleanup,
    [switch]$SkipWindowsUpdate
)

# Wenn -All gewählt wurde, alle sicheren Erweiterungen aktivieren
if ($All) {
    $IncludeRecycleBin            = $true
    $IncludeBrowserCache         = $true
    $IncludeShaderCache          = $true
    $IncludeErrorReports         = $true
    $IncludeDeliveryOptimization = $true
}

# 1. Administrator-Rechte prüfen
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Warning "Skript laeuft NICHT als Administrator. Bereiche wie C:\Windows\Temp, SoftwareDistribution und DISM werden uebersprungen."
    Write-Warning "Fuer die vollstaendige Bereinigung bitte PowerShell 'Als Administrator ausfuehren'."
}

# Groesse einer Datei oder eines Ordners in Bytes (0, wenn nicht vorhanden)
function Get-ItemSize {
    param ([string]$LiteralPath)
    try {
        $sum = (Get-ChildItem -LiteralPath $LiteralPath -Recurse -Force -File -ErrorAction SilentlyContinue |
                Measure-Object -Property Length -Sum -ErrorAction SilentlyContinue).Sum
        if ($sum) { return [long]$sum }
    } catch { }
    return [long]0
}

# Hilfsfunktion zur sicheren Inhalt-Bereinigung (Ordner selbst bleibt immer erhalten!)
function Clear-FolderContent {
    param (
        [string]$Path,
        [string]$Description,
        [string[]]$Exclude = @()
    )

    try {
        if (-not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) {
            return 0
        }
    } catch {
        return 0
    }

    Write-Host "Bereinige: $Description..." -ForegroundColor Cyan

    $items = Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue |
             Where-Object { $Exclude -notcontains $_.Name }
    if (-not $items) {
        return 0
    }

    $totalBytes = 0
    foreach ($item in $items) {
        $before = Get-ItemSize -LiteralPath $item.FullName

        if ($PSCmdlet.ShouldProcess($item.FullName, "Loeschen")) {
            try {
                Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction SilentlyContinue
            } catch { }
            # Nur zaehlen, was wirklich weg ist (gesperrte Dateien bleiben liegen)
            $totalBytes += [math]::Max([long]0, $before - (Get-ItemSize -LiteralPath $item.FullName))
        } elseif ($WhatIfPreference) {
            $totalBytes += $before
        }
    }

    return $totalBytes
}

$totalCleanedBytes = 0

# ==============================================================================
# 1. WINDOWS UPDATE DOWNLOAD CACHE
# ==============================================================================
if ($isAdmin -and -not $SkipWindowsUpdate) {
    Write-Host "`n[1/7] Windows Update Download-Cache" -ForegroundColor Yellow
    $wuauserv = Get-Service -Name wuauserv -ErrorAction SilentlyContinue
    $bits = Get-Service -Name bits -ErrorAction SilentlyContinue

    $needRestartWuauserv = ($wuauserv -and $wuauserv.Status -eq 'Running')
    $needRestartBits = ($bits -and $bits.Status -eq 'Running')

    try {
        if ($needRestartWuauserv) { Stop-Service -Name wuauserv -Force -ErrorAction SilentlyContinue }
        if ($needRestartBits) { Stop-Service -Name bits -Force -ErrorAction SilentlyContinue }

        $swPath = Join-Path $env:WINDIR "SoftwareDistribution\Download"
        $totalCleanedBytes += Clear-FolderContent -Path $swPath -Description "SoftwareDistribution Downloads"
    } finally {
        if ($needRestartWuauserv) { Start-Service -Name wuauserv -ErrorAction SilentlyContinue }
        if ($needRestartBits) { Start-Service -Name bits -ErrorAction SilentlyContinue }
    }
}

# ==============================================================================
# 2. SYSTEM-SPEZIFISCHE TEMP-DATEIEN & CRASHDUMPS
# ==============================================================================
if ($isAdmin) {
    Write-Host "`n[2/7] Systemweite Temp-Dateien" -ForegroundColor Yellow
    $winTemp = Join-Path $env:WINDIR "Temp"
    $totalCleanedBytes += Clear-FolderContent -Path $winTemp -Description "Windows Temp (C:\Windows\Temp)"
    $totalCleanedBytes += Clear-FolderContent -Path (Join-Path $env:WINDIR "Minidump") -Description "Windows Minidumps"
    $totalCleanedBytes += Clear-FolderContent -Path "C:\`$WinREAgent" -Description "Windows Update Recovery Agent Cache (`$WinREAgent)"
}

# ==============================================================================
# 3. BENUTZER-TEMP & HISTORIE
# ==============================================================================
Write-Host "`n[3/7] Benutzer-Temp-Dateien & Explorer-Caches" -ForegroundColor Yellow

$userCleanupTargets = @(
    @{ Path = $env:TEMP; Description = "Benutzer Temp-Verzeichnis ($env:TEMP)" },
    @{ Path = "$env:LOCALAPPDATA\Temp"; Description = "AppData Local Temp" },
    @{ Path = "$env:LOCALAPPDATA\CrashDumps"; Description = "Lokale Absturz-Dumps (CrashDumps)" },
    @{ Path = "$env:LOCALAPPDATA\Microsoft\Terminal Server Client\Cache"; Description = "Remote Desktop Client Cache" },
    @{ Path = "$env:LOCALAPPDATA\Microsoft\Windows\INetCache"; Description = "Internet Cache (INetCache)" },
    @{ Path = "$env:LOCALAPPDATA\Microsoft\Windows\IEDownloadHistory"; Description = "Download Historie" },
    @{ Path = "$env:LOCALAPPDATA\Microsoft\Windows\IECompatCache"; Description = "IE Compat Cache" },
    @{ Path = "$env:LOCALAPPDATA\Microsoft\Windows\IECompatUaCache"; Description = "IE Compat UA Cache" },
    @{ Path = "$env:APPDATA\Microsoft\Windows\Recent"; Description = "Zuletzt verwendete Verknuepfungen (Recent)"; Exclude = @("AutomaticDestinations", "CustomDestinations") } # enthalten angeheftete Schnellzugriff-Ordner und Sprunglisten
)

foreach ($target in $userCleanupTargets) {
    if ($target.Path) {
        $totalCleanedBytes += Clear-FolderContent -Path $target.Path -Description $target.Description -Exclude @($target.Exclude | Where-Object { $_ })
    }
}

# ==============================================================================
# 4. FEHLERBERICHTE (WER) & ZUSTELLUNGSOPTIMIERUNG
# ==============================================================================
if ($IncludeErrorReports) {
    Write-Host "`n[4/7] Windows Fehlerberichte (WER)" -ForegroundColor Yellow
    $werPaths = @(
        "$env:LOCALAPPDATA\Microsoft\Windows\WER\ReportArchive",
        "$env:LOCALAPPDATA\Microsoft\Windows\WER\ReportQueue",
        "$env:LOCALAPPDATA\Microsoft\Windows\WER\Temp",
        "C:\ProgramData\Microsoft\Windows\WER\ReportArchive",
        "C:\ProgramData\Microsoft\Windows\WER\ReportQueue",
        "C:\ProgramData\Microsoft\Windows\WER\Temp"
    )
    foreach ($p in $werPaths) {
        $totalCleanedBytes += Clear-FolderContent -Path $p -Description "WER Berichte ($p)"
    }
}

if ($IncludeDeliveryOptimization) {
    Write-Host "`n[Uebermittlungsoptimierung Cache]" -ForegroundColor Yellow
    $doPaths = @(
        (Join-Path $env:WINDIR "SoftwareDistribution\DeliveryOptimization"),
        "C:\Windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache"
    )
    foreach ($p in $doPaths) {
        $totalCleanedBytes += Clear-FolderContent -Path $p -Description "Delivery Optimization Cache"
    }

    # Falls das Windows-eigene Cmdlet verfuegbar ist
    if (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) {
        try {
            if ($PSCmdlet.ShouldProcess("DeliveryOptimizationCache", "Delete-DeliveryOptimizationCache")) {
                Delete-DeliveryOptimizationCache -Force -ErrorAction SilentlyContinue
            }
        } catch { }
    }
}

# ==============================================================================
# 5. GRAFIK- & SHADER-CACHES
# ==============================================================================
if ($IncludeShaderCache) {
    Write-Host "`n[5/7] Grafik- & Shader-Caches" -ForegroundColor Yellow
    $shaderPaths = @(
        @{ Path = "$env:LOCALAPPDATA\D3DSCache"; Description = "DirectX Shader Cache" },
        @{ Path = "$env:LOCALAPPDATA\NVIDIA\DXCache"; Description = "NVIDIA DirectX Cache" },
        @{ Path = "$env:LOCALAPPDATA\NVIDIA\GLCache"; Description = "NVIDIA OpenGL Cache" },
        @{ Path = "$env:LOCALAPPDATA\AMD\DxCache"; Description = "AMD DirectX Cache" },
        @{ Path = "$env:LOCALAPPDATA\Intel\ShaderCache"; Description = "Intel Shader Cache" }
    )
    foreach ($s in $shaderPaths) {
        $totalCleanedBytes += Clear-FolderContent -Path $s.Path -Description $s.Description
    }
}

# ==============================================================================
# 6. BROWSER-CACHES (NUR Web- & Media-Caches, KEINE Passwoerter/Cookies!)
# ==============================================================================
if ($IncludeBrowserCache) {
    Write-Host "`n[6/7] Browser-Caches (Caches & GPUCache)" -ForegroundColor Yellow

    # Hilfsfunktion fuer Chromium-basierte Profile (Edge, Chrome)
    function Clean-ChromiumCache {
        param([string]$UserDataPath, [string]$BrowserName)
        if (-not (Test-Path -Path $UserDataPath -ErrorAction SilentlyContinue)) { return 0 }

        $bytesCleaned = 0
        $profiles = Get-ChildItem -Path $UserDataPath -Directory -ErrorAction SilentlyContinue | 
                    Where-Object { $_.Name -eq "Default" -or $_.Name -like "Profile *" }
        
        foreach ($profile in $profiles) {
            $cacheSubFolders = @("Cache", "Code Cache", "GPUCache")
            foreach ($sub in $cacheSubFolders) {
                $targetPath = Join-Path $profile.FullName $sub
                $bytesCleaned += Clear-FolderContent -Path $targetPath -Description "$BrowserName $($profile.Name) $sub"
            }
        }
        return $bytesCleaned
    }

    # Microsoft Edge
    $totalCleanedBytes += Clean-ChromiumCache -UserDataPath "$env:LOCALAPPDATA\Microsoft\Edge\User Data" -BrowserName "Edge"

    # Google Chrome
    $totalCleanedBytes += Clean-ChromiumCache -UserDataPath "$env:LOCALAPPDATA\Google\Chrome\User Data" -BrowserName "Chrome"

    # Mozilla Firefox
    $firefoxProfiles = "$env:LOCALAPPDATA\Mozilla\Firefox\Profiles"
    if (Test-Path -Path $firefoxProfiles -ErrorAction SilentlyContinue) {
        $ffDirs = Get-ChildItem -Path $firefoxProfiles -Directory -ErrorAction SilentlyContinue
        foreach ($ffDir in $ffDirs) {
            $ffCache = Join-Path $ffDir.FullName "cache2"
            $ffStartup = Join-Path $ffDir.FullName "startupCache"
            $totalCleanedBytes += Clear-FolderContent -Path $ffCache -Description "Firefox Cache2 ($($ffDir.Name))"
            $totalCleanedBytes += Clear-FolderContent -Path $ffStartup -Description "Firefox StartupCache ($($ffDir.Name))"
        }
    }
}

# ==============================================================================
# 7. PAPIERKORB (RECYCLE BIN)
# ==============================================================================
if ($IncludeRecycleBin) {
    Write-Host "`n[7/7] Papierkorb (Recycle Bin)" -ForegroundColor Yellow
    try {
        if ($PSCmdlet.ShouldProcess("Papierkorb aller Laufwerke", "Leeren")) {
            Clear-RecycleBin -Force -ErrorAction SilentlyContinue
            Write-Host "Papierkorb erfolgreich geleert." -ForegroundColor Cyan
        }
    } catch {
        Write-Warning "Papierkorb konnte nicht vollstaendig geleert werden."
    }
}

# ==============================================================================
# OPTIONAL: DISM WINSXS BEREINIGUNG
# ==============================================================================
if ($RunDismCleanup) {
    if ($isAdmin) {
        Write-Host "`n[DISM WinSxS Komponentenbereinigung]" -ForegroundColor Yellow
        Write-Host "Bereinige veraltete Windows-Update-Komponenten via DISM (dies kann einige Minuten dauern)..." -ForegroundColor Cyan
        if ($PSCmdlet.ShouldProcess("WinSxS", "Dism /Online /Cleanup-Image /StartComponentCleanup")) {
            Start-Process -FilePath "Dism.exe" -ArgumentList "/Online", "/Cleanup-Image", "/StartComponentCleanup", "/NoRestart" -Wait -NoNewWindow
            Write-Host "DISM-Bereinigung abgeschlossen." -ForegroundColor Green
        }
    } else {
        Write-Warning "DISM-Bereinigung uebersprungen: Administrator-Rechte sind erforderlich."
    }
}

# ==============================================================================
# ZUSAMMENFASSUNG
# ==============================================================================
$label = if ($WhatIfPreference) { "Simulation abgeschlossen! Moeglicher Speicherplatz" } else { "Bereinigung abgeschlossen! Freigegebener Speicherplatz" }
$mbCleaned = [math]::Round($totalCleanedBytes / 1MB, 2)
$gbCleaned = [math]::Round($totalCleanedBytes / 1GB, 2)

Write-Host "`n========================================================" -ForegroundColor Green
if ($gbCleaned -ge 1) {
    Write-Host "${label}: ca. $gbCleaned GB ($mbCleaned MB)" -ForegroundColor Green
} else {
    Write-Host "${label}: ca. $mbCleaned MB" -ForegroundColor Green
}
Write-Host "Hinweis: Dateien, die aktuell gesperrt oder in Verwendung sind, wurden sicher uebersprungen." -ForegroundColor Gray
Write-Host "========================================================" -ForegroundColor Green
