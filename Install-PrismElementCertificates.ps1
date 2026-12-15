<#
.SYNOPSIS
    Holt die (selbstsignierten) TLS-Zertifikate aller Prism-Element-Cluster ab und
    importiert sie nach Bestaetigung in den Windows Trusted-Root-Zertifikatsspeicher
    (LocalMachine\Root), damit Chrome/Browser keine Zertifikatswarnung mehr anzeigen.

.DESCRIPTION
    Nutanix Prism Element generiert standardmaessig pro Cluster ein eigenes,
    selbstsigniertes Zertifikat (kein gemeinsames Root-CA-Zertifikat wie bei vCenter/
    VMCA). Ein einzelner CA-Import reicht hier also nicht - jedes Cluster-Zertifikat
    muss einzeln als vertrauenswuerdig hinterlegt werden.

    Das Skript:
      1. Liest die Prism-Central-Server aus der .env-Datei (wie Infra-Launcher.ps1)
         oder aus -PrismCentralServer.
      2. Fragt einmalig Zugangsdaten ab (aktueller Benutzer vorausgefuellt).
      3. Ruft je Prism Central alle Prism-Element-Cluster inkl. VIP ab (REST API v3).
      4. Holt fuer jede VIP das TLS-Server-Zertifikat per direktem TLS-Handshake
         (Port 9440) - dafuer ist KEINE Prism-Authentifizierung noetig, das Zertifikat
         wird schon beim Handshake uebertragen.
      5. Zeigt je Zertifikat Subject, Issuer, Thumbprint (SHA1) und Gueltigkeit an und
         fragt VOR jedem Import einzeln nach Bestaetigung (StandardPowerShell
         ShouldProcess -> funktioniert mit -WhatIf und -Confirm:$false fuer
         automatisierte Laeufe).
      6. Importiert bestaetigte Zertifikate nach Cert:\LocalMachine\Root.
      7. Protokolliert alle Aktionen (Importiert/Bereits vertrauenswuerdig/
         Abgelehnt/Fehler) in eine CSV-Logdatei.

    Empfehlung: Den angezeigten Thumbprint vor der Bestaetigung mit der Anzeige in der
    Prism-UI abgleichen (Settings -> SSL Certificate -> Fingerprint), um sicherzustellen,
    dass wirklich das Cluster-eigene Zertifikat importiert wird und kein Zertifikat einer
    Machine-in-the-Middle-Verbindung.

.PARAMETER PrismCentralServer
    Ein oder mehrere Prism Central FQDNs/IPs. Optional, wenn PRISM_CENTRAL_SERVERS in
    der Config-Datei (-ConfigPath) hinterlegt ist.

.PARAMETER ConfigPath
    Pfad zur .env-Konfigurationsdatei (gleiches Format wie bei Infra-Launcher.ps1).
    Standard: ".env" im Skriptordner.

.PARAMETER PrismCentralCredential
    Credential-Objekt fuer Prism Central. Ohne Angabe interaktive Abfrage (aktueller
    Benutzer vorausgefuellt, editierbar).

.PARAMETER Port
    TCP-Port, auf dem das TLS-Zertifikat des Clusters abgeholt wird. Standard: 9440.

.PARAMETER OutputSubfolder
    Unterordnername relativ zum Skriptverzeichnis fuer die Logdatei. Standard: Bookmarks

.PARAMETER LogFileName
    Dateiname der CSV-Logdatei. Standard: PrismElement-CertImport.csv

.EXAMPLE
    # Interaktiv, mit Rueckfrage je Zertifikat
    .\Install-PrismElementCertificates.ps1

.EXAMPLE
    # Alle Zertifikate ohne Rueckfrage importieren (Automatisierung)
    .\Install-PrismElementCertificates.ps1 -Confirm:$false

.EXAMPLE
    # Nur anzeigen, was passieren wuerde, nichts importieren
    .\Install-PrismElementCertificates.ps1 -WhatIf

.NOTES
    - Muss als Administrator ausgefuehrt werden (Schreibzugriff auf
      Cert:\LocalMachine\Root).
    - Zertifikatspruefung wird NUR fuer den einmaligen Abruf des Server-Zertifikats
      selbst uebergangen (das ist ja der Zweck des Skripts) - danach greift fuer diesen
      Host wieder die normale, jetzt erfolgreiche Validierung durch Chrome/Windows.
    - Nutzt dieselbe .env-Datei wie Infra-Launcher.ps1 (nur PRISM_CENTRAL_SERVERS
      wird ausgewertet).
#>

[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    [string[]]$PrismCentralServer,

    [string]$ConfigPath = $(if ($PSScriptRoot) { Join-Path $PSScriptRoot '.env' } else { '.env' }),

    [PSCredential]$PrismCentralCredential,

    [int]$Port = 9440,

    [string]$OutputSubfolder = 'Bookmarks',

    [string]$LogFileName = 'PrismElement-CertImport.csv'
)

#region Voraussetzung: Administrator-Rechte

$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltinRole]::Administrator)) {
    throw "Dieses Skript muss als Administrator ausgefuehrt werden (Import nach Cert:\LocalMachine\Root erfordert erhoehte Rechte)."
}

#endregion

#region Kompatibilitaet: TLS-Zertifikatsprüfung deaktivieren (nur für den REST-Aufruf der Cluster-Liste)

function Disable-SslValidation {
    if ($PSVersionTable.PSVersion.Major -lt 6) {
        if (-not ([System.Management.Automation.PSTypeName]'TrustAllCertsPolicy').Type) {
            Add-Type @"
using System.Net;
using System.Security.Cryptography.X509Certificates;
public class TrustAllCertsPolicy : ICertificatePolicy {
    public bool CheckValidationResult(ServicePoint sp, X509Certificate cert, WebRequest req, int problem) {
        return true;
    }
}
"@
            [System.Net.ServicePointManager]::CertificatePolicy = New-Object TrustAllCertsPolicy
        }
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
    }
}

function Invoke-InsecureRestMethod {
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)][string]$Method,
        [Parameter(Mandatory)][hashtable]$Headers,
        [string]$Body
    )

    if ($PSVersionTable.PSVersion.Major -ge 6) {
        return Invoke-RestMethod -Uri $Uri -Method $Method -Headers $Headers -Body $Body -SkipCertificateCheck -ErrorAction Stop
    }
    else {
        Disable-SslValidation
        return Invoke-RestMethod -Uri $Uri -Method $Method -Headers $Headers -Body $Body -ErrorAction Stop
    }
}

#endregion

#region Config-Datei (.env) und Credential-Abfrage

function Import-EnvConfig {
    param([Parameter(Mandatory)][string]$Path)

    $result = @{ Found = $false; Values = @{} }

    if (-not (Test-Path -Path $Path -PathType Leaf)) {
        return $result
    }

    $result.Found = $true

    Get-Content -Path $Path | ForEach-Object {
        $line = $_.TrimStart([char]0xFEFF).Trim()
        if (-not $line -or $line.StartsWith('#')) { return }

        $idx = $line.IndexOf('=')
        if ($idx -lt 1) { return }

        $key = $line.Substring(0, $idx).Trim()
        $value = $line.Substring($idx + 1).Trim()

        if ($value.Length -ge 2) {
            if (($value.StartsWith('"') -and $value.EndsWith('"')) -or ($value.StartsWith("'") -and $value.EndsWith("'"))) {
                $value = $value.Substring(1, $value.Length - 2)
            }
        }

        $result.Values[$key] = $value
    }

    return $result
}

function Get-DefaultUpnUserName {
    <#
        Ermittelt den aktuell angemeldeten Benutzer im UPN-Format (user@domain.tld)
        statt im NetBIOS-Format (DOMAIN\user) - Nutanix Prism erwartet bei AD-
        integrierten Verzeichnisdiensten haeufig das UPN-Format.

        Bevorzugt wird der tatsaechliche UPN direkt aus AD (per whoami /upn), da das
        auch abweichende UPN-Suffixe korrekt beruecksichtigt. Fallback: Benutzername@
        DNS-Domaene zusammensetzen. Letzter Fallback: NetBIOS-Format.
    #>

    try {
        $upn = (whoami /upn 2>$null | Out-String).Trim()
        if ($upn -match '^[^@\s]+@[^@\s]+\.[^@\s]+$') {
            return $upn
        }
    }
    catch {
        # whoami /upn nicht verfuegbar oder fehlgeschlagen - Fallback verwenden
    }

    if ($env:USERDNSDOMAIN) {
        return "$env:USERNAME@$($env:USERDNSDOMAIN.ToLower())"
    }

    return "$env:USERDOMAIN\$env:USERNAME"
}

function Get-InteractiveCredential {
    param(
        [Parameter(Mandatory)][string]$Purpose,
        [Parameter(Mandatory)][string]$DefaultUserName
    )

    return Get-Credential -UserName $DefaultUserName -Message "Zugangsdaten fuer $Purpose (Benutzername ist vorausgefuellt, bei Bedarf anpassen)"
}

#endregion

#region Prism Central: Cluster-Liste abrufen

function Get-PrismElementClusters {
    param(
        [string]$Server,
        [PSCredential]$Credential
    )

    Write-Host "Frage Prism Central '$Server' ab ..." -ForegroundColor Cyan

    $pair = "$($Credential.UserName):$($Credential.GetNetworkCredential().Password)"
    $basicAuth = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes($pair))
    $headers = @{ Authorization = "Basic $basicAuth"; 'Content-Type' = 'application/json' }
    $body = @{ kind = 'cluster'; length = 200 } | ConvertTo-Json

    $clusters = [System.Collections.Generic.List[object]]::new()

    try {
        $response = Invoke-InsecureRestMethod -Uri "https://$($Server):9440/api/nutanix/v3/clusters/list" -Method 'Post' -Headers $headers -Body $body

        foreach ($entity in $response.entities) {
            if ($entity.spec.resources.config.service_list -contains 'PRISM_CENTRAL') { continue }

            $vip = $entity.spec.resources.network.external_ip
            if (-not $vip) { continue }

            $clusters.Add([PSCustomObject]@{
                PrismCentral = $Server
                Name         = $entity.spec.name
                Vip          = $vip
            })
        }
    }
    catch {
        Write-Warning "Abfrage von $Server fehlgeschlagen: $_"
    }

    return $clusters
}

#endregion

#region TLS-Zertifikat direkt per Handshake abholen (ohne Validierung)

function Get-RemoteCertificate {
    param(
        [Parameter(Mandatory)][string]$ComputerName,
        [int]$Port = 9440,
        [int]$TimeoutMs = 5000
    )

    $tcpClient = New-Object System.Net.Sockets.TcpClient
    try {
        $connectTask = $tcpClient.ConnectAsync($ComputerName, $Port)
        if (-not $connectTask.Wait($TimeoutMs)) {
            throw "Timeout beim Verbindungsaufbau zu ${ComputerName}:${Port}"
        }

        # Validierung bewusst uebersprungen (return $true) - genau das Zertifikat wollen
        # wir ja erst einsehen und danach explizit bestaetigen, bevor es vertrauenswuerdig
        # gemacht wird.
        $validationCallback = { param($senderObj, $certificate, $chain, $errors) return $true }

        $sslStream = New-Object System.Net.Security.SslStream($tcpClient.GetStream(), $false, $validationCallback)
        try {
            $sslStream.AuthenticateAsClient($ComputerName)
            $rawCert = $sslStream.RemoteCertificate
            if (-not $rawCert) {
                throw "Kein Zertifikat vom Server erhalten."
            }
            return New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($rawCert)
        }
        finally {
            $sslStream.Dispose()
        }
    }
    finally {
        $tcpClient.Close()
    }
}

function Test-CertificateAlreadyTrusted {
    param([Parameter(Mandatory)][string]$Thumbprint)
    return [bool](Get-ChildItem -Path 'Cert:\LocalMachine\Root' -ErrorAction SilentlyContinue | Where-Object { $_.Thumbprint -eq $Thumbprint })
}

function Install-TrustedCertificate {
    param([Parameter(Mandatory)][System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)

    $store = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root', 'LocalMachine')
    $store.Open('ReadWrite')
    try {
        $store.Add($Certificate)
    }
    finally {
        $store.Close()
    }
}

#endregion

#region Hauptlogik

$scriptRoot = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$outputDir  = Join-Path $scriptRoot $OutputSubfolder
if (-not (Test-Path $outputDir)) {
    New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
}
$LogPath = Join-Path $outputDir $LogFileName

# --- Server aus Config-Datei ergaenzen, falls nicht per Parameter angegeben ---
$envConfigResult = Import-EnvConfig -Path $ConfigPath
$envConfig = $envConfigResult.Values

if (-not $PrismCentralServer -or $PrismCentralServer.Count -eq 0) {
    if ($envConfig.ContainsKey('PRISM_CENTRAL_SERVERS') -and $envConfig['PRISM_CENTRAL_SERVERS']) {
        $PrismCentralServer = $envConfig['PRISM_CENTRAL_SERVERS'] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    }
}

if (-not $PrismCentralServer -or $PrismCentralServer.Count -eq 0) {
    throw "Keine Prism-Central-Server angegeben. Bitte per -PrismCentralServer oder in der Config-Datei '$ConfigPath' (PRISM_CENTRAL_SERVERS=...) hinterlegen."
}

Write-Host "Prism Central: $($PrismCentralServer -join ', ')" -ForegroundColor DarkCyan

# --- Zugangsdaten ---
if (-not $PrismCentralCredential) {
    $currentUserName = Get-DefaultUpnUserName
    $PrismCentralCredential = Get-InteractiveCredential -Purpose 'Prism Central' -DefaultUserName $currentUserName
}

# --- Cluster-Liste einsammeln ---
$allClusters = [System.Collections.Generic.List[object]]::new()
foreach ($pc in $PrismCentralServer) {
    Get-PrismElementClusters -Server $pc -Credential $PrismCentralCredential | ForEach-Object { $allClusters.Add($_) }
}

if ($allClusters.Count -eq 0) {
    Write-Warning "Keine Prism-Element-Cluster gefunden - nichts zu tun."
    return
}

Write-Host ""
Write-Host "$($allClusters.Count) Prism-Element-Cluster gefunden. Hole Zertifikate ab ..." -ForegroundColor Cyan
Write-Host ""

# --- Je Cluster: Zertifikat holen, anzeigen, bei Bestaetigung importieren ---
$importLog = [System.Collections.Generic.List[object]]::new()
$importedCount = 0
$skippedCount = 0
$alreadyTrustedCount = 0
$errorCount = 0

foreach ($cluster in $allClusters) {
    $logEntry = [PSCustomObject]@{
        Zeitstempel  = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        PrismCentral = $cluster.PrismCentral
        Cluster      = $cluster.Name
        Vip          = $cluster.Vip
        Subject      = $null
        Issuer       = $null
        Thumbprint   = $null
        GueltigBis   = $null
        Aktion       = $null
    }

    Write-Host "=== $($cluster.Name) ($($cluster.Vip)) ===" -ForegroundColor White

    try {
        $cert = Get-RemoteCertificate -ComputerName $cluster.Vip -Port $Port

        $logEntry.Subject    = $cert.Subject
        $logEntry.Issuer     = $cert.Issuer
        $logEntry.Thumbprint = $cert.Thumbprint
        $logEntry.GueltigBis = $cert.NotAfter

        Write-Host "  Subject     : $($cert.Subject)"
        Write-Host "  Issuer      : $($cert.Issuer)"
        Write-Host "  Thumbprint  : $($cert.Thumbprint)"
        Write-Host "  Gueltig bis : $($cert.NotAfter)"

        if (Test-CertificateAlreadyTrusted -Thumbprint $cert.Thumbprint) {
            Write-Host "  -> Bereits im Trusted-Root-Store vorhanden, kein Import noetig." -ForegroundColor DarkGray
            $logEntry.Aktion = 'BereitsVertrauenswuerdig'
            $alreadyTrustedCount++
        }
        elseif ($PSCmdlet.ShouldProcess("$($cluster.Name) ($($cluster.Vip))", "Zertifikat (Thumbprint $($cert.Thumbprint)) in Cert:\LocalMachine\Root importieren")) {
            Install-TrustedCertificate -Certificate $cert
            Write-Host "  -> Importiert." -ForegroundColor Green
            $logEntry.Aktion = 'Importiert'
            $importedCount++
        }
        else {
            Write-Host "  -> Uebersprungen (nicht bestaetigt)." -ForegroundColor Yellow
            $logEntry.Aktion = 'AbgelehntOderWhatIf'
            $skippedCount++
        }
    }
    catch {
        Write-Warning "  Fehler bei $($cluster.Vip): $_"
        $logEntry.Aktion = "Fehler: $_"
        $errorCount++
    }

    $importLog.Add($logEntry)
    Write-Host ""
}

$importLog | Export-Csv -Path $LogPath -NoTypeInformation -Encoding UTF8 -Delimiter ';'

Write-Host "Zusammenfassung: $importedCount importiert, $alreadyTrustedCount bereits vertrauenswuerdig, $skippedCount uebersprungen, $errorCount Fehler." -ForegroundColor Yellow
Write-Host "Log erstellt: $LogPath" -ForegroundColor Green

#endregion
