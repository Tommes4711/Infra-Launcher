# Dokumentation: Infra-Launcher

Der **Infra-Launcher** ist eine einzelne HTML-Startseite, die alle Zugänge zur vSphere- und Nutanix-Umgebung bündelt: vCenter, Prism Central, ESXi-Hosts, iDRACs, CVMs und Prism Element, jeweils mit Buttons für SSH, Web-Oberfläche und SCP. Ein PowerShell-Skript erzeugt die Seite aus den Daten von vCenter (PowerCLI) und Prism Central (REST v3). Ein zweites Skript richtet einmalig pro Rechner ein, dass die SSH- und SCP-Buttons ohne Rückfrage PuTTY und WinSCP starten.

Diese Dokumentation beschreibt den Launcher. `Infra-Launcher.ps1` kann zusätzlich Chrome-Bookmarks, eine CSV und PuTTY-Sessions erzeugen (`-CreateLauncher`, `-IncludeSshLinks`, `-CreatePuttySessions`); das ist hier nicht beschrieben, die Parameter stehen in der Skripthilfe.

## Inhalt

1. [Überblick](#überblick)
2. [Voraussetzungen](#voraussetzungen)
3. [Konfiguration](#konfiguration)
4. [Launcher erzeugen](#launcher-erzeugen)
5. [Einrichtung auf dem Rechner](#einrichtung-auf-dem-rechner)
6. [Benutzung](#benutzung)
7. [Fehlersuche](#fehlersuche)

## Überblick

| Skript | Zweck |
| --- | --- |
| `Infra-Launcher.ps1` | Liest vCenter und Prism Central aus und erzeugt die Startseite `Infra-Launcher.html` |
| `Setup-Infra-Launcher.ps1` | Einmalig pro Rechner: `ssh://` startet PuTTY, `sftp://` und `scp://` starten WinSCP, Chrome lässt diese Links ohne Rückfrage zu |

Vorgehen in vier Schritten:

1. `.env` mit den Servern anlegen (Abschnitt Konfiguration).
2. Launcher erzeugen: `.\Infra-Launcher.ps1 -LauncherOnly -SkipEmail`.
3. Einmalig pro Rechner: `.\Setup-Infra-Launcher.ps1`, danach Chrome komplett neu starten.
4. Die erzeugte `Infra-Launcher.html` in Chrome als Lesezeichen oder Startseite setzen.

## Voraussetzungen

- Windows PowerShell 5.1 oder PowerShell 7.
- PowerCLI-Modul `VMware.VimAutomation.Core` (das Umbrella-Paket `VMware.PowerCLI` wird nicht benötigt). Prüfung: `Get-Module -ListAvailable VMware.VimAutomation.Core`.
- Netzwerkzugriff auf die vCenter (TCP 443) und Prism Central (TCP 9440) sowie DNS und ICMP-Ping zu ESXi-Hosts, iDRACs und Prism-Element-VIPs, damit die IP-Adressen auf der Seite stehen.
- Ein AD-Konto mit Leserechten auf vCenter und Prism Central. Der Benutzername wird als UPN (`user@domain.tld`) vorbelegt.
- Für die Buttons: Chrome, PuTTY (SSH) und WinSCP (SCP).
- Die Skriptdateien müssen in UTF-8 **mit BOM** gespeichert sein, sonst werden Umlaute in Windows PowerShell 5.1 falsch angezeigt.

## Konfiguration

Die Serverlisten stehen in einer `.env`-Datei im Skriptordner (`KEY=VALUE`, Kommentare mit `#`). Eine Vorlage liegt als [`.env.example`](../.env.example) bei. Heißt die Datei anders, z. B. `Infra.env`, wird sie mit `-ConfigPath` übergeben. Per Parameter übergebene Werte haben Vorrang vor der Datei.

| Key | Inhalt | Beispiel |
| --- | --- | --- |
| `VCENTER_SERVERS` | vCenter, kommagetrennt | `vcenter01.example.local,vcenter02.example.local` |
| `PRISM_CENTRAL_SERVERS` | Prism Central, kommagetrennt | `prism01.example.local,prism02.example.local` |
| `IDRAC_DOMAIN_SUFFIX` | Domäne für die iDRAC-Adressen | `lom.example.local` |
| `LOCATION_CODES` | Standortcodes für den Standort-Filter, in Filterreihenfolge | `HD,WI,MZ` |
| `LOCATION_PATTERN` | Alternative zu den Codes: Regex auf den Host-Kurznamen, Gruppe 1 = Standortcode | `([a-z]{2})\d+$` |
| `LOCATION_NAMES` | Anzeigenamen der Codes | `wi=Wiesbaden,ks=Kassel` |

**Zugangsdaten:** Es erscheint einmal ein Windows-Anmeldedialog. Der Benutzername ist vorbelegt, eingegeben wird nur das Passwort. Dasselbe Konto wird für vCenter und Prism Central verwendet. Ein eigenes Konto für Prism Central lässt sich mit `-PrismCentralCredential` übergeben.

## Launcher erzeugen

```powershell
# Launcher erzeugen, ohne Mail
.\Infra-Launcher.ps1 -LauncherOnly -SkipEmail
```

`-LauncherOnly` erzeugt nur die Startseite, mit vollem Funktionsumfang: der Schalter schließt `-CreateLauncher`, `-IncludeIdracSsh` und `-IncludeWinScp` ein. Es gibt dann keine Bookmarks-Datei und keine CSV. Das Ergebnis ist `Infra-Launcher.html` im `OutputFolder` (Standard: Ordner `Launcher` im Skriptordner), ohne Zeitstempel im Namen, bei jedem Lauf überschrieben.

### Wichtige Parameter

| Parameter | Standard | Wirkung |
| --- | --- | --- |
| `-LauncherOnly` | aus | Nur der Launcher, siehe oben |
| `-ConfigPath` | `.env` im Skriptordner | Pfad zur Konfigurationsdatei |
| `-VCenterServer`, `-PrismCentralServer` | aus `.env` | Server direkt angeben, überschreibt `.env` |
| `-VCenterCredential`, `-PrismCentralCredential` | Abfrage per Dialog | Credential für vCenter bzw. Prism Central. Ohne `-PrismCentralCredential` gilt das vCenter-Konto |
| `-OutputFolder` | Ordner `Launcher` im Skriptordner | Zielordner, wird bei Bedarf angelegt |
| `-LauncherFileName` | `Infra-Launcher.html` | Dateiname des Launchers |
| `-IdracDomainSuffix` | `lom.example.local` | Domäne, die an den Host-Kurznamen für die iDRAC-Adresse gehängt wird |
| `-LocationCodes` | leer | Standortcodes wie `HD,WI,MZ`, aktiviert den Standort-Filter |
| `-LocationPattern` | leer | Alternative zu `-LocationCodes`: Regex, Gruppe 1 = Code |
| `-LocationNames` | leer | Anzeigenamen als Hashtable, z. B. `@{ wi = 'Wiesbaden' }` |
| `-SshUserEsxi`, `-SshUserIdrac`, `-SshUserCvm`, `-SshUserVcenter` | `root`, `root`, `nutanix`, `root` | Benutzer in den SSH- und SCP-Adressen (ESXi, iDRAC, CVM und Prism Central, vCenter-Appliance) |
| `-WinScpProtocol` | `sftp` | Protokoll des SCP-Buttons bei ESXi und vCenter |
| `-WinScpProtocolNutanix` | `scp` | Protokoll des SCP-Buttons bei CVM und Prism Central |
| `-SkipConnectivityCheck` | aus | Schneller Testlauf ohne DNS und Ping, dann ohne IPs für ESXi und iDRAC |
| `-SkipEmail` | aus | Unterdrückt die Benachrichtigungsmail. Ohne `-MailTo` wird ohnehin keine Mail verschickt |

Alle Parameter: `Get-Help .\Infra-Launcher.ps1 -Detailed`.

**SCP-Protokoll:** Der SCP-Button öffnet bei ESXi und vCenter `sftp://`, bei CVM und Prism Central `scp://`. Auf den Nutanix-VMs meldet WinSCP mit SFTP sonst „Kann das SFTP nicht initialisieren“ (Status 127), weil dort kein SFTP-Subsystem angeboten wird.

**vCenter-Appliance:** Der SSH-Button braucht aktiviertes SSH in der VAMI. Für SCP kann auf der Appliance die Shell `bash` nötig sein (nicht getestet).

**Standort-Filter:** Der Code wird je Host aus dem Kurznamen bestimmt, danach aus Clustername und vCenter-Name. Erkannt wird er als eigenes Wort oder direkt vor den Endziffern, etwa `esx-hd-01` oder `srvesxmz01`. Hosts ohne Treffer stehen im Filter unter „(ohne Standort)“. Nach dem Lauf zeigt die Konsole die Hostzahl je Standort und warnt vor Hosts ohne Standort. Passt das Namensschema nicht, hilft `-LocationPattern`.

```powershell
# Standard: Server aus .env, nur das Passwort eingeben
.\Infra-Launcher.ps1 -LauncherOnly -SkipEmail

# Andere Konfigurationsdatei
.\Infra-Launcher.ps1 -ConfigPath C:\Pfad\zu\Infra.env -LauncherOnly -SkipEmail

# Mit Standort-Filter
.\Infra-Launcher.ps1 -LauncherOnly -LocationCodes HD,WI,MZ -SkipEmail

# Schneller Testlauf ohne DNS und Ping
.\Infra-Launcher.ps1 -LauncherOnly -SkipConnectivityCheck -SkipEmail
```

### Ablauf

1. Das Modul `VMware.VimAutomation.Core` wird geprüft und geladen, Zertifikatswarnungen von PowerCLI werden unterdrückt.
2. Die `.env` wird gelesen und mit den Parametern zusammengeführt, die Zugangsdaten werden einmalig abgefragt.
3. Je vCenter werden alle Hosts samt Cluster ausgelesen (ohne Cluster: `Standalone`). Schlägt eine Verbindung fehl, gibt es eine Warnung und der Lauf geht weiter.
4. Je Prism Central werden Cluster und Cluster-VIP über `POST /api/nutanix/v3/clusters/list` auf Port 9440 gelesen, die CVMs über `/hosts/list`.
5. Für jeden ESXi-Host, jeden iDRAC und jeden Prism-Element-Cluster werden DNS-Auflösung und Ping geprüft. Ein Fortschrittsbalken zeigt den Stand.
6. Hosts werden Standorten, CVMs den ESXi-Hosts zugeordnet (über die Hypervisor-IP, ersatzweise über den Hostnamen). Danach wird die HTML-Datei geschrieben.

Bei rund 250 Hosts und zwei Zielen je Host (Host und iDRAC) kann Schritt 5 einige Minuten dauern, vor allem bei nicht erreichbaren Zielen wegen der Timeouts.

## Einrichtung auf dem Rechner

Damit die SSH- und SCP-Buttons ohne Rückfrage starten, wird pro Rechner einmal das Einrichtungsskript ausgeführt, als normaler Benutzer. Für die Chrome-Richtlinie erscheint eine UAC-Abfrage.

```powershell
.\Setup-Infra-Launcher.ps1
```

Das Skript erledigt drei Dinge:

- `ssh://` startet PuTTY (Handler im Benutzerprofil).
- `sftp://` und `scp://` starten WinSCP (Handler im Benutzerprofil). Ein bereits vorhandener Handler, etwa von WinSCP selbst, bleibt unverändert, außer mit `-Force`.
- Die Chrome-Richtlinie `AutoLaunchProtocolsFromOrigins` erlaubt `ssh`, `sftp` und `scp` ohne Rückfrage. Bestehende Richtlinieneinträge bleiben erhalten.

Danach Chrome komplett beenden und neu starten. Die Richtlinie lässt sich unter `chrome://policy` prüfen.

| Parameter | Wirkung |
| --- | --- |
| `-PuttyPath` | Pfad zu `putty.exe`. Ohne Angabe wird in den Programmordnern und im `PATH` gesucht |
| `-WinScpPath` | Pfad zu `WinSCP.exe`, gleiche Suche |
| `-SkipPutty` | Kein `ssh://`-Handler |
| `-SkipWinScp` | Keine `sftp://`- und `scp://`-Handler |
| `-SkipChromePolicy` | Keine Chrome-Richtlinie, dann auch keine UAC-Abfrage |
| `-Force` | Überschreibt auch einen vorhandenen, nicht von diesem Skript angelegten `sftp`-/`scp`-Handler |
| `-Remove` | Entfernt die vom Skript angelegten Handler und Richtlinieneinträge wieder |

```powershell
# PuTTY liegt woanders, Chrome-Richtlinie überspringen
.\Setup-Infra-Launcher.ps1 -PuttyPath 'D:\Tools\putty.exe' -SkipChromePolicy

# Alles rückgängig machen
.\Setup-Infra-Launcher.ps1 -Remove
```

Darf das Skript nicht laufen, erledigen die Dateien in [`tools/registry`](../tools/registry) dasselbe: `ssh-putty.reg` (Pfad zu `putty.exe` ggf. anpassen), `chrome-ssh-autolaunch.reg` (Administrator) und `chrome-ssh-autolaunch-entfernen.reg`.

## Benutzung

Die `Infra-Launcher.html` wird im Browser geöffnet, am besten als Lesezeichen oder Startseite in Chrome. Sie ist eine einzelne Datei, die ohne Server funktioniert. Unter dem Titel steht der Stand, also wann die Seite zuletzt erzeugt wurde.

### Übersicht

Links stehen die vCenter mit ihren Clustern, rechts die Hosts des gewählten Clusters.

![Übersicht mit nummerierten Bedienelementen](images/uebersicht.png)

1. **IPs:** blendet die IP-Adressen unter den Buttons ein und aus (praktisch für Bildschirmfreigaben).
2. **Suche:** über Host, Cluster und IP-Adresse. Fokus mit der Taste `/` oder `Strg+K`.
3. **Filter:** nach vCenter und nach Standort. Der Standort-Filter erscheint, wenn Standortcodes konfiguriert sind.
4. **Ansicht:** Umschalter zwischen Kacheln und Liste.
5. **Navigation:** die Seiten Verwaltung und Favoriten, darunter die Cluster je vCenter mit der Hostzahl.
6. **Cluster-Links:** oben im Cluster der Link auf den vSphere Client (Symbol vC) und auf Prism Element über die Cluster-VIP (Symbol PE).
7. **Buttons:** SSH (blau) öffnet PuTTY, Web (grün) die Weboberfläche, SCP (rosé) WinSCP. Je Host gibt es ESXi (SSH, Web, SCP), iDRAC (SSH, Web) und CVM (SSH, Prism Element, SCP).
8. **Stern:** merkt den Host als Favorit.

### Listenansicht

Die Listenansicht zeigt alle Hosts des Clusters kompakt in einer Tabelle. Die Buttons stehen in festen Spalten untereinander.

![Listenansicht eines Clusters](images/cluster-liste.png)

### Verwaltung

Die Seite Verwaltung bündelt die Management-Instanzen. Je vCenter gibt es eine Karte mit „vCenter öffnen“ und der Zeile Appliance (VAMI) mit SSH, Web (VAMI auf Port 5480) und SCP. Je Prism Central gibt es „Prism Central öffnen“ und darunter die VMs mit SSH, Web und SCP. Instanzen mit gleicher IP erscheinen nur einmal.

![Seite Verwaltung mit vCenter und Prism Central](images/verwaltung.png)

### Favoriten

Mit dem Stern markierte Hosts erscheinen gesammelt unter Favoriten, unabhängig vom Cluster. Favoriten, gewählte Ansicht und die IP-Ausblendung speichert der Browser auf dem jeweiligen Rechner. Sie liegen nicht in der HTML-Datei und überstehen deshalb auch eine neu erzeugte Seite.

![Seite Favoriten mit zwei markierten Hosts](images/favoriten.png)

## Fehlersuche

| Meldung oder Symptom | Ursache | Abhilfe |
| --- | --- | --- |
| `Keine vCenter-Server angegeben` | `.env` nicht gefunden oder leer. Das Skript sucht nur nach `.env` | Datei umbenennen oder `-ConfigPath` angeben |
| `Modul VMware.VimAutomation.Core nicht gefunden` | PowerCLI fehlt | `Install-Module VMware.PowerCLI -Scope CurrentUser` |
| Umlaute erscheinen als `Ã¼` | Skriptdatei ohne UTF-8-BOM gespeichert | Datei als UTF-8 mit BOM speichern |
| vCenter: `Error returned by expat parser` | Passwort mit Umlauten falsch übertragen | Anmeldedialog des Skripts nutzen, nicht `Read-Host` |
| Prism Central: `401 Invalid Credentials` | Benutzername im Format `DOMAIN\user` | UPN-Format `user@domain.tld` verwenden |
| `Keine Hosts gefunden`, Launcher wird nicht erstellt | Die vCenter-Abfrage lieferte keine Hosts | Verbindung, Zugangsdaten und `-VCenterServer` prüfen |
| Lauf dauert lange | Timeouts bei nicht erreichbaren Zielen | `-SkipConnectivityCheck` für einen Schnelltest |
| Standort-Filter zeigt „(ohne Standort)“ oder fehlt | Code steht nicht als Wort oder vor den Endziffern im Namen, oder `-LocationCodes` und `-LocationPattern` fehlen | Konsolenausgabe zu den Standorten prüfen, Codes anpassen oder `-LocationPattern` verwenden |
| Chrome fragt bei SSH- oder SCP-Links nach | Richtlinie nicht gesetzt oder Chrome nicht neu gestartet | `Setup-Infra-Launcher.ps1` ausführen, Chrome komplett beenden, `chrome://policy` prüfen |
| SSH-Button startet PuTTY nicht | `ssh://`-Handler fehlt oder PuTTY liegt woanders | Einrichtungsskript erneut ausführen, ggf. mit `-PuttyPath` |
| Windows meldet, dass für `sftp` eine App nötig ist | WinSCP ist nicht als URL-Handler registriert | Einrichtungsskript ausführen, alternativ in WinSCP unter Einstellungen, Integration, „Make WinSCP default handler“ |
| WinSCP: „Kann das SFTP nicht initialisieren“, Status 127 | Der Server bietet kein SFTP an (Nutanix-VM) | SCP verwenden: `-WinScpProtocolNutanix scp` (Standard) bzw. `-WinScpProtocol scp` |
