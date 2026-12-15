# Changelog

Alle wesentlichen Änderungen am Infra-Launcher. Format nach [Keep a Changelog](https://keepachangelog.com/de/1.1.0/), Versionierung nach [SemVer](https://semver.org/lang/de/).

## [1.0.0] - 2026-12-15

Erste Veröffentlichung auf GitHub.

### Enthalten
- `Infra-Launcher.ps1` liest vCenter (PowerCLI) und Prism Central (REST v3) aus und erzeugt die Startseite `Infra-Launcher.html` mit Kachel- und Listenansicht, Suche, Filter nach vCenter und Standort, Favoriten, Seite Verwaltung und IP-Ausblendung.
- Buttons je Host: ESXi (SSH, Web, SCP), iDRAC (SSH, Web), CVM (SSH, Prism Element, SCP). Zusätzlich vCenter-Appliance (VAMI) mit SSH, Web und SCP sowie Prism-Central-VMs.
- Neutrale Monogramm-Icons: vC (vCenter), PC (Prism Central), PE (Prism Element). Buttons je Aktion eingefärbt (SSH blau, Web grün, SCP rosé).
- `-WinScpProtocol` (Standard `sftp`, ESXi und vCenter) und `-WinScpProtocolNutanix` (Standard `scp`, CVM und Prism Central), weil Nutanix-VMs kein SFTP-Subsystem anbieten.
- `-SshUserEsxi`, `-SshUserIdrac`, `-SshUserCvm`, `-SshUserVcenter` für die Benutzer in SSH- und SCP-Adressen.
- Standort-Erkennung über `-LocationCodes`, `-LocationPattern` und `-LocationNames` (bzw. `LOCATION_*` in der `.env`).
- `-LauncherOnly` erzeugt nur den Launcher; optional außerdem Chrome-Bookmarks, Connectivity-CSV, PuTTY-Sessions und Benachrichtigungsmail.
- `Setup-Infra-Launcher.ps1` richtet pro Rechner `ssh://` (PuTTY), `sftp://` und `scp://` (WinSCP) und die Chrome-Richtlinie `AutoLaunchProtocolsFromOrigins` ein, inklusive `-Remove`.
- `Install-PrismElementCertificates.ps1` macht die selbstsignierten Prism-Element-Zertifikate vertrauenswürdig.
- Registry-Dateien als Alternative zum Setup-Skript unter `tools/registry`.
