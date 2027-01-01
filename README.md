# Windows System & Cache Cleaner (PowerShell)

Ein sicheres, modulares und ressourcenschonendes PowerShell-Bereinigungsskript für Windows 10, Windows 11 und Windows Server.

Dieses Skript ersetzt veraltete, fehleranfällige Batch-Befehle (wie `del /f /s /q %systemdrive%\*.tmp`) durch moderne PowerShell-Befehle mit umfassender Fehlerbehandlung, Sicherheitsprüfungen und Speicherplatz-Statistik.

---

## 🚀 Warum PowerShell statt alter Batch-Dateien?

Alte `.bat`-Skripte bergen erhebliche Risiken für moderne Windows-Systeme:
* **Gefahr von Datenverlust:** `del /s %systemdrive%\*.log` durchsucht die gesamte Festplatte und löscht auch benötigte Log- und Konfigurationsdateien von Windows, SQL-Servern oder installierter Software.
* **Zerstörung von Zugriffsrechten:** `rd /s /q C:\Windows\Temp & md C:\Windows\Temp` löscht die speziellen Windows-Sicherheitsberechtigungen (ACLs). Dies führt zu Fehlern bei Hintergrunddiensten. Das PowerShell-Skript löscht **nur den Inhalt**, der Ordner selbst bleibt mit seinen Berechtigungen unangetastet.
* **Gesperrte Dateien:** Geöffnete Dateien werden dank `-ErrorAction SilentlyContinue` sicher übersprungen, ohne das Skript abbrechen zu lassen.
* **Fehlerhafte Pfade:** Umgebungsvariablen wie `%appdata%\Local\...` existieren in Batch nicht (ergeben `Roaming\Local`). PowerShell greift präzise auf `$env:LOCALAPPDATA` und `$env:APPDATA` zu.

---

## 📦 Features

- **Sicherheitsmodus (`-WhatIf`):** Testlauf ohne Datenlöschung zur exakten Vorschau aller Aktionen.
- **Speicherplatz-Kalkulation:** Zeigt am Ende die genaue Summe des freigegebenen Speicherplatzes in MB bzw. GB an.
- **Browser-Caches:** Bereinigt Web-, Medien- und GPU-Caches von Edge, Chrome und Firefox. **Passwörter, Cookies, Sitzungen und Lesezeichen bleiben vollständig erhalten!**
- **Grafik- & Shader-Caches:** Bereinigt DirectX-, NVIDIA-, AMD- und Intel-Shader.
- **Windows Update & Delivery Optimization:** Leert Download-Archive und P2P-Zwischenspeicher unter temporärem, sicherem Dienst-Stopp (`wuauserv`, `bits`).
- **Papierkorb:** Zentrale Entleerung über alle angeschlossenen Laufwerke.
- **Optionale WinSxS-Bereinigung:** Sichere Bereinigung alter Windows-Update-Komponenten über Microsoft DISM.

---

## ⚙️ Parameter-Übersicht

| Parameter | Beschreibung | Admin erforderlich? |
| :--- | :--- | :---: |
| *(Standard)* | Bereinigt Standard-Temp-Dateien, Minidumps, RDP-Cache und Recent-Verknüpfungen. | Nein *(System-Temp erfordert Admin)* |
| `-All` | Aktiviert alle sicheren Standard-Erweiterungen gleichzeitig (1–5). | Nein *(empfohlen mit Admin)* |
| `-IncludeRecycleBin` | Leert den Windows-Papierkorb auf allen Laufwerken. | Nein |
| `-IncludeBrowserCache` | Bereinigt Cache & GPU-Cache von Edge, Chrome und Firefox (keine Cookies/Passwörter). | Nein |
| `-IncludeShaderCache` | Löscht DirectX, NVIDIA, AMD und Intel Shader-Caches. | Nein |
| `-IncludeErrorReports` | Bereinigt Absturzberichte und Archive von Windows Error Reporting (WER). | Nein *(teilweise Admin)* |
| `-IncludeDeliveryOptimization` | Bereinigt den Zwischenspeicher der Windows-Übermittlungsoptimierung. | Ja |
| `-RunDismCleanup` | Führt `Dism.exe ... /StartComponentCleanup` aus, um alte Windows-Update-Dateien im Komponenten-Store (WinSxS) zu bereinigen. | **Ja** |
| `-SkipWindowsUpdate` | Überspringt den Ordner `SoftwareDistribution\Download`. | - |
| `-WhatIf` | Simulationsmodus: Listet betroffene Dateien auf, ohne etwas zu löschen. | - |

---

## 💻 Anwendungsbeispiele

### 1. Testlauf (Simulation / Vorschau)
Zeigt an, was gelöscht werden würde, und berechnet den potenziellen Speicherplatzgewinn:
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\Clean-System.ps1 -All -WhatIf
```

### 2. Schnelle Standard-Bereinigung (ohne Browser / Papierkorb)
Bereinigt die temporären Windows- und Benutzerordner:
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\Clean-System.ps1
```

### 3. Vollständige Bereinigung (Empfohlen)
Bereinigt Temp-Dateien, Browser-Caches, Shader, Fehlerberichte und den Papierkorb:
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\Clean-System.ps1 -All
```

### 4. Maximale Systembereinigung (Als Administrator)
Führt zusätzlich zur Komplettbereinigung die offizielle DISM-Komponentenbereinigung durch:
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\Clean-System.ps1 -All -RunDismCleanup
```

---

## 🔒 Sicherheitshinweise

Folgende Verzeichnisse werden **bewusst nicht** berührt:
* `C:\Windows\Installer`: Enthält MSI-Caches. Das manuelle Löschen würde spätere Updates und Deinstallationen von Programmen dauerhaft beschädigen.
* `C:\Windows\Prefetch`: Beschleunigt den Start häufig genutzter Programme. Das Löschen verlangsamt das System unnötig.
* Browser-Cookies / Kennwörter: Es werden ausschließlich temporäre Cache-Verzeichnisse (`Cache`, `Code Cache`, `GPUCache`) geleert.
* Angeheftete Schnellzugriff-Ordner und Sprunglisten: Im Ordner `Recent` werden nur die Verknüpfungen gelöscht.

## Lizenz
MIT, siehe [LICENSE](LICENSE)
