# Infra-Launcher

Eine einzelne HTML-Startseite, die alle Zugänge zur vSphere- und Nutanix-Umgebung bündelt: vCenter, Prism Central, ESXi-Hosts, iDRACs, CVMs und Prism Element, jeweils mit Buttons für **SSH**, **Web** und **SCP**.

Ein PowerShell-Skript liest vCenter (PowerCLI) und Prism Central (REST v3) aus und erzeugt die Seite. Ein zweites Skript richtet einmalig pro Rechner ein, dass die SSH- und SCP-Buttons ohne Rückfrage PuTTY und WinSCP starten.

![Verwaltung](docs/images/verwaltung.png)

*Die Screenshots zeigen ein Beispiel mit erfundenen Daten (`examples/Infra-Launcher-Beispiel.html`).*

## Funktionen

- Kachel- und Listenansicht, Suche über Host, Cluster und IP (Taste `/` oder `Strg+K`)
- Filter nach vCenter und Standort, Standorte aus dem Host-Namen erkannt
- Favoriten (Stern), Ansicht und IP-Ausblendung werden im Browser gemerkt
- Seite **Verwaltung** mit vCenter (inkl. Appliance/VAMI) und Prism Central
- Je Host: ESXi (SSH, Web, SCP), iDRAC (SSH, Web), CVM (SSH, Prism Element, SCP)
- Je Cluster: Links auf den vSphere Client (`vC`) und Prism Element über die Cluster-VIP (`PE`)
- Eine Datei, keine Abhängigkeiten, läuft ohne Server direkt im Browser

| Kacheln | Liste |
| --- | --- |
| ![Kacheln](docs/images/cluster-kacheln.png) | ![Liste](docs/images/cluster-liste.png) |

## Voraussetzungen

- Windows PowerShell 5.1 oder PowerShell 7
- PowerCLI-Modul `VMware.VimAutomation.Core`
- Netzwerkzugriff auf vCenter (TCP 443), Prism Central (TCP 9440), DNS und ICMP-Ping zu Hosts, iDRACs und Prism-Element-VIPs
- Ein Konto mit Leserechten auf vCenter und Prism Central
- Für die Buttons: Chrome, PuTTY und WinSCP

> **Wichtig:** Die `.ps1`-Dateien enthalten Umlaute und müssen in UTF-8 **mit BOM** gespeichert sein, sonst werden sie von Windows PowerShell 5.1 falsch gelesen. Die Dateien in diesem Repository haben das BOM.

## Schnellstart

```powershell
# 1. Konfiguration anlegen
Copy-Item .env.example .env      # Server eintragen

# 2. Launcher erzeugen (einmalige Passwortabfrage)
.\Infra-Launcher.ps1 -LauncherOnly -SkipEmail

# 3. Einmalig pro Rechner: Buttons aktivieren (UAC-Abfrage für die Chrome-Richtlinie)
.\Setup-Infra-Launcher.ps1
# danach Chrome komplett beenden und neu starten
```

Das Ergebnis ist `Infra-Launcher.html` im `OutputFolder` (Standard: Ordner `Launcher` im Skriptordner, mit `-OutputFolder` änderbar). Die Datei als Lesezeichen oder Startseite in Chrome setzen; sie wird bei jedem Lauf überschrieben.

## Skripte

| Skript | Zweck |
| --- | --- |
| [`Infra-Launcher.ps1`](Infra-Launcher.ps1) | Liest vCenter und Prism Central aus und erzeugt die Startseite. Kann optional auch Chrome-Bookmarks, CSV, PuTTY-Sessions und Mail erzeugen |
| [`Setup-Infra-Launcher.ps1`](Setup-Infra-Launcher.ps1) | Einmalig pro Rechner: `ssh://` startet PuTTY, `sftp://`/`scp://` starten WinSCP, Chrome-Richtlinie für den Start ohne Rückfrage |
| [`Install-PrismElementCertificates.ps1`](Install-PrismElementCertificates.ps1) | Macht die selbstsignierten Prism-Element-Zertifikate vertrauenswürdig (Administrator, Bestätigung je Cluster) |

Alternativ zum Setup-Skript liegen die Registry-Dateien in [`tools/registry`](tools/registry).

## Wichtige Parameter

| Parameter | Standard | Wirkung |
| --- | --- | --- |
| `-LauncherOnly` | aus | Nur der Launcher (schließt `-CreateLauncher`, `-IncludeIdracSsh`, `-IncludeWinScp` ein) |
| `-ConfigPath` | `.env` im Skriptordner | Pfad zur Konfigurationsdatei |
| `-OutputFolder` | Ordner `Launcher` im Skriptordner | Zielordner |
| `-LocationCodes` | leer | Standortcodes, z. B. `HD,WI,MZ`, aktiviert den Standort-Filter |
| `-WinScpProtocol` | `sftp` | Protokoll des SCP-Buttons bei ESXi und vCenter |
| `-WinScpProtocolNutanix` | `scp` | Protokoll des SCP-Buttons bei CVM und Prism Central |
| `-SshUserEsxi`, `-SshUserIdrac`, `-SshUserCvm`, `-SshUserVcenter` | `root`, `root`, `nutanix`, `root` | Benutzer in den SSH-/SCP-Adressen |
| `-SkipConnectivityCheck` | aus | Schnelltest ohne DNS und Ping |
| `-SkipEmail` | aus | Keine Benachrichtigungsmail (ohne `-MailTo` wird ohnehin keine verschickt) |

Die vollständige Beschreibung steht in der [Dokumentation](docs/Dokumentation.md), alle Parameter über `Get-Help .\Infra-Launcher.ps1 -Detailed`.

## Dokumentation

- [Dokumentation (Konfiguration, Parameter, Einrichtung, Benutzung, Fehlersuche)](docs/Dokumentation.md)
- [Changelog](CHANGELOG.md)

## Hinweise

- Das Skript ignoriert Zertifikatsfehler bei PowerCLI und Prism Central (selbstsignierte Zertifikate).
- Der Standardwert von `-IdracDomainSuffix` (`lom.example.local`) ist ein Platzhalter. In der eigenen Umgebung `IDRAC_DOMAIN_SUFFIX` in der `.env` setzen.
- Die erzeugte Seite enthält echte Hostnamen und IP-Adressen. Sie gehört nicht ins Repository (`.gitignore` schließt sie aus).
- vCenter-Appliance: Für SCP kann auf der Appliance die Shell `bash` nötig sein (nicht getestet).

## Autoren

- [Tommes4711](https://github.com/Tommes4711)
- Mit Unterstützung von Claude (Anthropic)
