<#
.SYNOPSIS
    Infra-Launcher: Startseite und Chrome-Bookmarks für vCenter- und Nutanix-Umgebungen.

.DESCRIPTION
    Liest vCenter (PowerCLI) und Nutanix Prism Central (REST API v3) aus und erzeugt:
      - den Infra-Launcher: eine HTML-Seite mit allen Links (vSphere Client, VAMI, ESXi, iDRAC,
        CVM/Prism Element, Cluster-VIP, Prism Central), SSH-/SCP-Buttons, Suche, Favoriten, Filter
        nach vCenter und Standort, Karten- und Listenansicht (-CreateLauncher / -LauncherOnly)
      - eine importierbare Bookmarks-Datei (Netscape-Format) und eine Connectivity-CSV
      - optional PuTTY-Sessions und eine Benachrichtigungsmail
    Ausgabedateien erhalten einen Zeitstempel, der Launcher nicht (wird überschrieben).

.PARAMETER VCenterServer
    vCenter-FQDNs/IPs. Alternativ VCENTER_SERVERS in der Config-Datei; der Parameter hat Vorrang.

.PARAMETER PrismCentralServer
    Prism-Central-FQDNs/IPs. Alternativ PRISM_CENTRAL_SERVERS in der Config-Datei.

.PARAMETER ConfigPath
    KEY=VALUE-Datei (Standard: .env im Skriptordner). Keys: VCENTER_SERVERS, PRISM_CENTRAL_SERVERS,
    IDRAC_DOMAIN_SUFFIX, LOCATION_CODES, LOCATION_PATTERN, LOCATION_NAMES.

.PARAMETER VCenterCredential
    Credential für vCenter und (ohne -PrismCentralCredential) Prism Central. Ohne Angabe wird abgefragt.

.PARAMETER PrismCentralCredential
    Separates Credential für Prism Central.

.PARAMETER IdracDomainSuffix
    Domäne für die iDRAC-Namen (Kurzname + Suffix). Standard: lom.example.local

.PARAMETER SkipConnectivityCheck
    Überspringt DNS-/Ping-Prüfung (schneller; keine CSV, keine IPs für ESXi/iDRAC im Launcher).

.PARAMETER OutputFolder
    Ablageordner für alle Ausgabedateien. Standard: Ordner "Launcher" im Skriptordner.

.PARAMETER OutputFileName
    Basisname der Bookmarks-Datei. Standard: InfraBookmarks.html

.PARAMETER LogFileName
    Basisname der Connectivity-CSV. Standard: InfraBookmarks-Connectivity.csv

.PARAMETER CreateLauncher
    Erzeugt zusätzlich den Infra-Launcher und verlinkt ihn als ersten Eintrag im Bookmark-Ordner.

.PARAMETER LauncherOnly
    Erzeugt nur den Launcher mit vollem Funktionsumfang (schließt -CreateLauncher, -IncludeIdracSsh und
    -IncludeWinScp ein). Keine Bookmarks-Datei, keine CSV.

.PARAMETER LauncherFileName
    Dateiname des Launchers. Standard: Infra-Launcher.html

.PARAMETER IncludeSshLinks
    Legt in den Bookmarks den Ordner "SSH" mit ssh://-Links an.

.PARAMETER CreatePuttySessions
    Legt PuTTY-Sessions in HKCU an (vCenter/<Name>, ESXi/<Host>, iDRAC/<Host>, CVM/<Name>); bestehende Einstellungen bleiben.

.PARAMETER IncludeIdracSsh
    Nimmt iDRACs in SSH-Links, PuTTY-Sessions und Launcher auf.

.PARAMETER IncludeWinScp
    Dritter Button "SCP" (WinSCP) bei ESXi, CVM und Prism Central im Launcher. Benötigt WinSCP mit
    registriertem sftp://- bzw. scp://-Handler.

.PARAMETER WinScpProtocol
    Protokoll des SCP-Buttons bei ESXi und vCenter: sftp (Standard) oder scp.

.PARAMETER WinScpProtocolNutanix
    Protokoll des SCP-Buttons bei CVM und Prism Central: scp (Standard) oder sftp. Standard scp, weil diese
    Server SFTP teils nicht anbieten (WinSCP-Meldung "Kann das SFTP nicht initialisieren", Status 127).

.PARAMETER SshUserEsxi
    SSH-Benutzer ESXi. Standard: root

.PARAMETER SshUserIdrac
    SSH-Benutzer iDRAC. Standard: root

.PARAMETER SshUserCvm
    SSH-Benutzer CVM/Prism Central. Standard: nutanix

.PARAMETER SshUserVcenter
    SSH-Benutzer vCenter-Appliance. Standard: root (SSH muss in der VAMI aktiviert sein; für SCP/SFTP muss die Shell
    des Benutzers auf bash stehen).

.PARAMETER LocationCodes
    Standortcodes (z.B. HD,WI,MZ) für den Standort-Filter. Gesucht wird der Code als eigenes Wort oder direkt
    vor den Endziffern (z.B. *MZ01) im ESXi-Kurznamen, dann im Cluster- und vCenter-Namen. Die Reihenfolge bestimmt die Filterreihenfolge.

.PARAMETER LocationPattern
    Alternative zu -LocationCodes: Regex auf den Kurznamen, Gruppe 1 = Standortcode.

.PARAMETER LocationNames
    Anzeigenamen je Code, z.B. @{ wi = 'Wiesbaden' }.

.PARAMETER SmtpServer
    SMTP-Server für die Benachrichtigungsmail.

.PARAMETER MailFrom
    Absenderadresse.

.PARAMETER MailTo
    Empfänger. Ohne Angabe wird keine Mail gesendet.

.PARAMETER MailSubject
    Betreff der Mail.

.PARAMETER SkipEmail
    Unterdrückt den Mailversand.

.EXAMPLE
    .\Infra-Launcher.ps1 -LauncherOnly -SkipEmail
	.\Infra-Launcher.ps1 -ConfigPath C:\Pfad\zu\Infra.env -LauncherOnly -SkipEmail

.EXAMPLE
    .\Infra-Launcher.ps1 -LauncherOnly -LocationCodes HD,WI,MZ -SkipEmail

.EXAMPLE
    .\Infra-Launcher.ps1 -CreateLauncher -IncludeSshLinks -CreatePuttySessions

.EXAMPLE
    .\Infra-Launcher.ps1 -VCenterServer vcenter01 -PrismCentralServer pc01 -SkipConnectivityCheck

.NOTES
    Benötigt PowerCLI (VMware.VimAutomation.Core). Zertifikatsprüfung wird für Prism-Central-Aufrufe
    ignoriert. Prism Central API v3.
#>

[CmdletBinding()]
param(
    [string[]]$VCenterServer,

    [string[]]$PrismCentralServer,

    [string]$ConfigPath = $(if ($PSScriptRoot) { Join-Path $PSScriptRoot '.env' } else { '.env' }),

    [PSCredential]$VCenterCredential,

    [PSCredential]$PrismCentralCredential,

    [string]$IdracDomainSuffix = 'lom.example.local',

    [switch]$SkipConnectivityCheck,

    [string]$OutputFolder = $(if ($PSScriptRoot) { Join-Path $PSScriptRoot 'Launcher' } else { 'Launcher' }),

    [string]$OutputFileName = 'InfraBookmarks.html',

    [string]$LogFileName = 'InfraBookmarks-Connectivity.csv',

    [string]$SmtpServer = '',

    [string]$MailFrom = '',

    [string[]]$MailTo = @(),

    [string]$MailSubject,

    [switch]$SkipEmail,

    [switch]$IncludeSshLinks,

    [switch]$CreatePuttySessions,

    [switch]$IncludeIdracSsh,

    [string]$SshUserEsxi = 'root',

    [string]$SshUserIdrac = 'root',

    [string]$SshUserCvm = 'nutanix',

    [string]$SshUserVcenter = 'root',

    [switch]$CreateLauncher,

    [switch]$LauncherOnly,

    [switch]$IncludeWinScp,

    [ValidateSet('sftp', 'scp')]
    [string]$WinScpProtocol = 'sftp',

    [ValidateSet('sftp', 'scp')]
    [string]$WinScpProtocolNutanix = 'scp',

    [string]$LocationPattern,

    [hashtable]$LocationNames,

    [string[]]$LocationCodes,

    [string]$LauncherFileName = 'Infra-Launcher.html'
)

#region Kompatibilität: TLS-Zertifikatsprüfung deaktivieren (PS 5.1 und PS7)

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

    try {
        $upn = (whoami /upn 2>$null | Out-String).Trim()
        if ($upn -match '^[^@\s]+@[^@\s]+\.[^@\s]+$') {
            return $upn
        }
    }
    catch {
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

#region DNS-Auflösung / Ping

function Test-PingOk {
    param([string]$ComputerName)
    try {
        if ($PSVersionTable.PSVersion.Major -ge 6) {
            return [bool](Test-Connection -TargetName $ComputerName -Count 1 -Quiet -ErrorAction Stop)
        }
        else {
            return [bool](Test-Connection -ComputerName $ComputerName -Count 1 -Quiet -ErrorAction Stop)
        }
    }
    catch {
        return $false
    }
}

function Test-TargetReachability {
    param(
        [Parameter(Mandatory)][string]$ComputerName,
        [switch]$SkipConnectivityCheck,
        [switch]$SkipDnsResolution,
        [string]$KnownIPAddress
    )

    if ($SkipConnectivityCheck) {
        return [PSCustomObject]@{
            ComputerName = $ComputerName
            IPAddress    = $KnownIPAddress
            DnsResolved  = [bool]$KnownIPAddress
            PingChecked  = $false
            PingOk       = $false
        }
    }

    $ipAddress   = $KnownIPAddress
    $dnsResolved = [bool]$KnownIPAddress

    if (-not $SkipDnsResolution) {
        try {
            if (Get-Command Resolve-DnsName -ErrorAction SilentlyContinue) {
                $dns = Resolve-DnsName -Name $ComputerName -Type A -ErrorAction Stop | Where-Object { $_.Type -eq 'A' } | Select-Object -First 1
                if ($dns) {
                    $ipAddress = $dns.IPAddress
                    $dnsResolved = $true
                }
            }
            else {
                $addr = [System.Net.Dns]::GetHostAddresses($ComputerName) | Select-Object -First 1
                if ($addr) {
                    $ipAddress = $addr.IPAddressToString
                    $dnsResolved = $true
                }
            }
        }
        catch {
        }
    }

    if (-not $dnsResolved) {
        return [PSCustomObject]@{
            ComputerName = $ComputerName
            IPAddress    = $null
            DnsResolved  = $false
            PingChecked  = $false
            PingOk       = $false
        }
    }

    $pingOk = Test-PingOk -ComputerName $ComputerName

    return [PSCustomObject]@{
        ComputerName = $ComputerName
        IPAddress    = $ipAddress
        DnsResolved  = $true
        PingChecked  = $true
        PingOk       = $pingOk
    }
}

#endregion

#region Bookmark-Baum (interne Datenstruktur)

function New-BookmarkFolder {
    param([string]$Name)
    [PSCustomObject]@{
        Type     = 'Folder'
        Name     = $Name
        Children = [System.Collections.Generic.List[object]]::new()
    }
}

function New-BookmarkLink {
    param([string]$Name, [string]$Url)
    [PSCustomObject]@{
        Type = 'Link'
        Name = $Name
        Url  = $Url
    }
}

function Add-BookmarkChild {
    param($Parent, $Child)
    $Parent.Children.Add($Child) | Out-Null
    return $Child
}

#endregion

#region HTML-Export (Netscape Bookmark Format)

function ConvertTo-NetscapeHtml {
    param([Parameter(Mandatory)]$RootFolder)

    $sb = [System.Text.StringBuilder]::new()
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

    [void]$sb.AppendLine('<!DOCTYPE NETSCAPE-Bookmark-file-1>')
    [void]$sb.AppendLine('<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">')
    [void]$sb.AppendLine('<TITLE>Bookmarks</TITLE>')
    [void]$sb.AppendLine('<H1>Bookmarks</H1>')
    [void]$sb.AppendLine('<DL><p>')

    function Write-Node {
        param($Node, [int]$Indent)
        $pad = ' ' * ($Indent * 4)

        if ($Node.Type -eq 'Folder') {
            $encName = [System.Net.WebUtility]::HtmlEncode($Node.Name)
            [void]$sb.AppendLine("$pad<DT><H3 ADD_DATE=`"$now`" LAST_MODIFIED=`"$now`">$encName</H3>")
            [void]$sb.AppendLine("$pad<DL><p>")
            foreach ($child in $Node.Children) {
                Write-Node -Node $child -Indent ($Indent + 1)
            }
            [void]$sb.AppendLine("$pad</DL><p>")
        }
        else {
            $encName = [System.Net.WebUtility]::HtmlEncode($Node.Name)
            $encUrl  = [System.Net.WebUtility]::HtmlEncode($Node.Url)
            [void]$sb.AppendLine("$pad<DT><A HREF=`"$encUrl`" ADD_DATE=`"$now`">$encName</A>")
        }
    }

    foreach ($child in $RootFolder.Children) {
        Write-Node -Node $child -Indent 1
    }

    [void]$sb.AppendLine('</DL><p>')
    return $sb.ToString()
}

#endregion

#region E-Mail-Benachrichtigung

function Send-BookmarksNotificationMail {
    param(
        [Parameter(Mandatory)][string]$SmtpServer,
        [Parameter(Mandatory)][string]$MailFrom,
        [Parameter(Mandatory)][string[]]$MailTo,
        [Parameter(Mandatory)][string]$Subject,
        [string]$BookmarksPath,
        [string]$LogPath,
        [string]$LauncherPath
    )

    if ($BookmarksPath) {
        $body = "Die Infrastruktur-Bookmarks wurden neu erstellt.`r`n`r`nBookmarks-Datei: $BookmarksPath"
    }
    else {
        $body = "Der Infra-Launcher wurde neu erstellt."
    }
    if ($LogPath) {
        $body += "`r`nConnectivity-Log: $LogPath"
    }
    if ($LauncherPath) {
        $body += "`r`nInfra-Launcher: $LauncherPath"
    }

    try {
        Send-MailMessage -SmtpServer $SmtpServer -From $MailFrom -To $MailTo -Subject $Subject -Body $body -ErrorAction Stop
        Write-Host "Benachrichtigungsmail versendet an: $($MailTo -join ', ')" -ForegroundColor Green
    }
    catch {
        Write-Warning "Benachrichtigungsmail konnte nicht versendet werden: $($_.Exception.Message)"
    }
}

#endregion

#region SSH-Ziele, ssh://-Links und PuTTY-Sessions

function Get-SshUrl {
    param([Parameter(Mandatory)]$Target)

    if ($Target.User) { return "ssh://$($Target.User)@$($Target.Address)" }
    return "ssh://$($Target.Address)"
}

function Get-WinScpUrl {
    param([string]$Protocol = 'sftp', [string]$User, [Parameter(Mandatory)][string]$Address)

    if ($User) { return "$($Protocol)://$([System.Uri]::EscapeDataString($User))@$($Address)/" }
    return "$($Protocol)://$($Address)/"
}

function ConvertTo-PuttySessionKeyName {
    param([Parameter(Mandatory)][string]$Name)

    $sb = [System.Text.StringBuilder]::new()
    foreach ($ch in $Name.ToCharArray()) {
        $code = [int]$ch
        $escape = ($code -lt 33) -or ($code -gt 126) -or ('\*?%'.Contains([string]$ch)) -or ($ch -eq '.' -and $sb.Length -eq 0)
        if ($escape) {
            foreach ($b in [System.Text.Encoding]::UTF8.GetBytes([string]$ch)) {
                [void]$sb.AppendFormat('%{0:X2}', $b)
            }
        }
        else {
            [void]$sb.Append($ch)
        }
    }
    return $sb.ToString()
}

function Get-LocationDisplayName {
    param([string]$Code, [hashtable]$Names)
    if (-not $Code) { return $null }
    if ($Names) {
        foreach ($k in $Names.Keys) {
            if ([string]$k -ieq $Code) { return [string]$Names[$k] }
        }
    }
    return $Code
}

function New-LauncherModel {
    param(
        [Parameter(Mandatory)][hashtable]$VcResults,
        [Parameter(Mandatory)][hashtable]$PcResults,
        [string]$SshUserEsxi,
        [string]$SshUserIdrac,
        [string]$SshUserCvm,
        [string]$SshUserVcenter = 'root',
        [switch]$IncludeIdracSsh,
        [string]$LocationPattern,
        [hashtable]$LocationNames,
        [string[]]$LocationCodes,
        [switch]$IncludeWinScp,
        [string]$WinScpProtocol = 'sftp',
        [string]$WinScpProtocolNutanix = 'scp'
    )

    function New-ScpLink {
        param([string]$User, [string]$Address, [string]$Protocol = $WinScpProtocol)
        if (-not $IncludeWinScp -or -not $Address) { return $null }
        return Get-WinScpUrl -Protocol $Protocol -User $User -Address $Address
    }

    function New-SshLink {
        param([string]$User, [string]$Address)
        if (-not $Address) { return $null }
        return Get-SshUrl -Target ([PSCustomObject]@{ User = $User; Address = $Address })
    }

    $pcIpSet = @{}
    foreach ($pc in $PcResults.Keys) {
        if ($PcResults[$pc].ContainsKey('Ips')) { foreach ($i in @($PcResults[$pc].Ips)) { $pcIpSet[[string]$i] = $true } }
    }
    $pcInstances = @{}

    $allCvms = [System.Collections.Generic.List[object]]::new()
    foreach ($pc in $PcResults.Keys) {
        foreach ($cvm in @($PcResults[$pc].Cvms)) {
            if (-not $cvm) { continue }

            $isPc = ($cvm.PSObject.Properties['IsPrismCentral'] -and $cvm.IsPrismCentral) -or $pcIpSet.ContainsKey([string]$cvm.CvmIp)
            if ($isPc) {
                if (-not $pcInstances.ContainsKey($pc)) { $pcInstances[$pc] = [System.Collections.Generic.List[object]]::new() }
                $pcInstances[$pc].Add([PSCustomObject]@{
                    Name = $cvm.HostName
                    Ip   = $cvm.CvmIp
                    Ssh  = New-SshLink -User $SshUserCvm -Address $cvm.CvmIp
                    Scp  = New-ScpLink -User $SshUserCvm -Address $cvm.CvmIp -Protocol $WinScpProtocolNutanix
                    Url  = "https://$($cvm.CvmIp):9440/console/"
                })
                continue
            }

            $allCvms.Add([PSCustomObject]@{
                Pc           = $pc
                ClusterName  = $cvm.ClusterName
                HostName     = $cvm.HostName
                CvmIp        = $cvm.CvmIp
                HypervisorIp = $cvm.HypervisorIp
            })
        }
    }

    $cvmByIp = @{}
    $cvmByName = @{}
    foreach ($c in $allCvms) {
        if ($c.HypervisorIp) { $cvmByIp[[string]$c.HypervisorIp] = $c }
        if ($c.HostName -and $c.HostName -ne $c.CvmIp -and $c.HostName -notmatch '^\d+\.\d+\.\d+\.\d+$') {
            $cvmByName[(([string]$c.HostName -split '\.')[0]).ToLowerInvariant()] = $c
        }
    }

    function Get-PrismElementLinks {
        param([string[]]$Names)
        $links = [System.Collections.Generic.List[object]]::new()
        foreach ($n in ($Names | Where-Object { $_ } | Sort-Object -Unique)) {
            foreach ($pc in $PcResults.Keys) {
                foreach ($cl in @($PcResults[$pc].Clusters)) {
                    if ($cl.Name -eq $n) {
                        $links.Add([PSCustomObject]@{ Name = $cl.Name; Vip = $cl.Vip; Url = "https://$($cl.Vip):9440/console/" })
                    }
                }
            }
        }
        return $links
    }

    $clusters = [System.Collections.Generic.List[object]]::new()
    $matchedCvmIps = @{}
    $hostCount = 0

    foreach ($vc in ($VcResults.Keys | Sort-Object)) {
        $data = $VcResults[$vc]

        foreach ($clusterGroup in ($data.Hosts | Group-Object -Property ClusterName | Sort-Object Name)) {
            $hostModels = [System.Collections.Generic.List[object]]::new()
            $nutanixNames = [System.Collections.Generic.List[string]]::new()

            foreach ($h in ($clusterGroup.Group | Sort-Object HostFqdn)) {
                $ip = $null
                if ($h.PSObject.Properties['HostInfo'] -and $h.HostInfo) { $ip = $h.HostInfo.IPAddress }

                $cvm = $null
                if ($ip -and $cvmByIp.ContainsKey([string]$ip)) {
                    $cvm = $cvmByIp[[string]$ip]
                }
                elseif ($cvmByName.ContainsKey($h.ShortName.ToLowerInvariant())) {
                    $cvm = $cvmByName[$h.ShortName.ToLowerInvariant()]
                }

                if ($cvm) {
                    $matchedCvmIps[[string]$cvm.CvmIp] = $true
                    $nutanixNames.Add([string]$cvm.ClusterName)
                }

                $idracFqdn = if ($h.PSObject.Properties['IdracFqdn']) { $h.IdracFqdn } else { $null }
                $idracIp = $null
                if ($h.PSObject.Properties['IdracInfo'] -and $h.IdracInfo) { $idracIp = $h.IdracInfo.IPAddress }

                $locCode = $null
                if ($LocationPattern) {
                    $m = [regex]::Match([string]$h.ShortName, $LocationPattern)
                    if ($m.Success -and $m.Groups.Count -gt 1 -and $m.Groups[1].Value) { $locCode = $m.Groups[1].Value }
                }
                elseif ($LocationCodes) {
                    $bestPos = [int]::MaxValue
                    foreach ($src in @($h.ShortName, $clusterGroup.Name, $vc)) {
                        foreach ($code in $LocationCodes) {
                            $ce = [regex]::Escape($code)
                            $m = [regex]::Match([string]$src, "(?<![A-Za-z])$ce(?![A-Za-z])|$ce\d+$", 'IgnoreCase')
                            if ($m.Success -and $m.Index -lt $bestPos) { $locCode = $code; $bestPos = $m.Index }
                        }
                        if ($locCode) { break }
                    }
                }
                $location = Get-LocationDisplayName -Code $locCode -Names $LocationNames

                $hostModels.Add([PSCustomObject]@{
                    Location  = $location
                    Short     = $h.ShortName
                    Fqdn      = $h.HostFqdn
                    EsxiUrl   = "https://$($h.HostFqdn)/ui/"
                    EsxiSsh   = New-SshLink -User $SshUserEsxi -Address $h.HostFqdn
                    EsxiScp   = New-ScpLink -User $SshUserEsxi -Address $h.HostFqdn
                    EsxiIp    = $ip
                    IdracIp   = $idracIp
                    IdracFqdn = $idracFqdn
                    IdracUrl  = if ($idracFqdn) { "https://$idracFqdn/" } else { $null }
                    IdracSsh  = if ($IncludeIdracSsh) { New-SshLink -User $SshUserIdrac -Address $idracFqdn } else { $null }
                    CvmName   = if ($cvm) { "$($cvm.HostName)-CVM" } else { $null }
                    CvmIp     = if ($cvm) { $cvm.CvmIp } else { $null }
                    CvmSsh    = if ($cvm) { New-SshLink -User $SshUserCvm -Address $cvm.CvmIp } else { $null }
                    CvmUrl    = if ($cvm) { "https://$($cvm.CvmIp):9440/console/" } else { $null }
                    CvmScp    = if ($cvm) { New-ScpLink -User $SshUserCvm -Address $cvm.CvmIp -Protocol $WinScpProtocolNutanix } else { $null }
                })
                $hostCount++
            }

            $peNames = @($nutanixNames)
            if ($peNames.Count -eq 0) { $peNames = @($clusterGroup.Name) }

            $clusters.Add([PSCustomObject]@{
                Group      = $vc
                Cluster    = $clusterGroup.Name
                VcUrl      = $data.VCenterUrl
                VcName     = $vc
                PeLinks    = @(Get-PrismElementLinks -Names $peNames)
                Hosts      = $hostModels
            })
        }
    }

    $unmatched = @($allCvms | Where-Object { -not $matchedCvmIps.ContainsKey([string]$_.CvmIp) })
    $noCluster = @($unmatched | Where-Object { $_.ClusterName -match '^(Unbekannt|Cluster [0-9a-fA-F-]{36})$' })
    if ($noCluster.Count -gt 0) {
        Write-Warning ("Einträge ohne Cluster-Zuordnung, die auch keiner Prism-Central-Adresse entsprechen: " +
            (($noCluster | ForEach-Object { "$($_.HostName) ($($_.CvmIp))" }) -join ', '))
    }
    foreach ($g in ($unmatched | Group-Object -Property Pc, ClusterName | Sort-Object Name)) {
        $first = $g.Group[0]
        $hostModels = [System.Collections.Generic.List[object]]::new()
        foreach ($c in ($g.Group | Sort-Object HostName)) {
            $hostModels.Add([PSCustomObject]@{
                Location = $null
                Short = $c.HostName; Fqdn = $null
                EsxiUrl = $null; EsxiSsh = $null; EsxiScp = $null; EsxiIp = $null; IdracIp = $null
                IdracFqdn = $null; IdracUrl = $null; IdracSsh = $null
                CvmName = "$($c.HostName)-CVM"; CvmIp = $c.CvmIp
                CvmSsh = New-SshLink -User $SshUserCvm -Address $c.CvmIp
                CvmUrl = "https://$($c.CvmIp):9440/console/"
                CvmScp = New-ScpLink -User $SshUserCvm -Address $c.CvmIp -Protocol $WinScpProtocolNutanix
            })
        }
        $clusters.Add([PSCustomObject]@{
            Group   = "$($first.Pc) (Nutanix, ohne vCenter-Zuordnung)"
            Cluster = $first.ClusterName
            VcUrl   = $null
            VcName  = $null
            PeLinks = @(Get-PrismElementLinks -Names @($first.ClusterName))
            Hosts   = $hostModels
        })
    }

    return [PSCustomObject]@{
        Vcs       = @($VcResults.Keys | Sort-Object | ForEach-Object {
            [PSCustomObject]@{
                Name = $_; Url = $VcResults[$_].VCenterUrl; VamiUrl = "https://$($_):5480/login"
                Ssh = New-SshLink -User $SshUserVcenter -Address $_
                Scp = New-ScpLink -User $SshUserVcenter -Address $_
            }
        })
        Pcs       = @($PcResults.Keys | Sort-Object | ForEach-Object {
            [PSCustomObject]@{
                Name      = $_
                Url       = $PcResults[$_].PrismCentralUrl
                Instances = @($(if ($pcInstances.ContainsKey($_)) { $pcInstances[$_] | Group-Object Ip | ForEach-Object { $_.Group[0] } | Sort-Object Name }))
            }
        })
        Locations = @(& {
            $found = @($clusters | ForEach-Object { $_.Hosts } | ForEach-Object { $_.Location } | Where-Object { $_ } | Select-Object -Unique)
            if ($LocationCodes -and -not $LocationPattern) {
                $ordered = @($LocationCodes | ForEach-Object { Get-LocationDisplayName -Code $_ -Names $LocationNames } | Where-Object { $found -contains $_ })
                $ordered + @($found | Where-Object { $ordered -notcontains $_ })
            }
            else { $found | Sort-Object }
        })
        WinScpProtocol = $WinScpProtocol
        WinScpProtocolNutanix = $WinScpProtocolNutanix
        AnyWithoutLocation = [bool](@($clusters | ForEach-Object { $_.Hosts } | Where-Object { $_.Fqdn -and -not $_.Location }).Count)
        Clusters  = $clusters
        HostCount = $hostCount
    }
}

function ConvertTo-InfraLauncherHtml {
    param(
        [Parameter(Mandatory)]$Model,
        [Parameter(Mandatory)][string]$Generated
    )

    function Enc { param($Text) [System.Net.WebUtility]::HtmlEncode([string]$Text) }

    $iconPaths = @{
        term   = '<polyline points="4 17 10 11 4 5"/><line x1="12" y1="19" x2="20" y2="19"/>'
        ext    = '<path d="M15 3h6v6"/><path d="M10 14 21 3"/><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/>'
        server = '<rect x="2" y="2" width="20" height="8" rx="2"/><rect x="2" y="14" width="20" height="8" rx="2"/><line x1="6" y1="6" x2="6.01" y2="6"/><line x1="6" y1="18" x2="6.01" y2="18"/>'
        star   = '<polygon points="12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26 12 2"/>'
        search = '<circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/>'
        pin    = '<path d="M20 10c0 6-8 12-8 12S4 16 4 10a8 8 0 0 1 16 0Z"/><circle cx="12" cy="10" r="3"/>'
        rack   = '<rect x="3" y="4" width="18" height="4.5" rx="1.5"/><rect x="3" y="10" width="18" height="4.5" rx="1.5"/><rect x="3" y="16" width="18" height="4.5" rx="1.5"/><path d="M6.5 6.3h.01M6.5 12.3h.01M6.5 18.3h.01"/>'
        layers = '<path d="m12 2 9 5-9 5-9-5 9-5Z"/><path d="m3 12 9 5 9-5"/><path d="m3 17 9 5 9-5"/>'
        cpu    = '<rect x="4" y="4" width="16" height="16" rx="2"/><rect x="9" y="9" width="6" height="6"/><path d="M9 1v3M15 1v3M9 20v3M15 20v3M20 9h3M20 14h3M1 9h3M1 14h3"/>'
        db     = '<ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M3 5v14a9 3 0 0 0 18 0V5"/><path d="M3 12a9 3 0 0 0 18 0"/>'
        home   = '<path d="m3 9 9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><polyline points="9 22 9 12 15 12 15 22"/>'
        eye    = '<path d="M2 12s3-7 10-7 10 7 10 7-3 7-10 7-10-7-10-7Z"/><circle cx="12" cy="12" r="3"/>'
        cloud  = '<path d="M17.5 19H9a7 7 0 1 1 6.71-9h1.79a4.5 4.5 0 1 1 0 9Z"/>'
        grid   = '<rect x="3" y="3" width="7" height="7"/><rect x="14" y="3" width="7" height="7"/><rect x="14" y="14" width="7" height="7"/><rect x="3" y="14" width="7" height="7"/>'
        folder = '<path d="M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"/>'
        list   = '<line x1="8" y1="6" x2="21" y2="6"/><line x1="8" y1="12" x2="21" y2="12"/><line x1="8" y1="18" x2="21" y2="18"/><line x1="3" y1="6" x2="3.01" y2="6"/><line x1="3" y1="12" x2="3.01" y2="12"/><line x1="3" y1="18" x2="3.01" y2="18"/>'
        wrench = '<path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"/>'
    }
    function Ico {
        param([string]$Name, [int]$Size = 16, [string]$Class = '')
        return "<svg class='ic $Class' width='$Size' height='$Size' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'>$($iconPaths[$Name])</svg>"
    }

    $scpTitle = "WinSCP ($($Model.WinScpProtocol))"
    $scpTitleNx = "WinSCP ($($Model.WinScpProtocolNutanix))"
    $head = @'
<!DOCTYPE html>
<html lang="de">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Infra-Launcher</title>
<style>
:root {
  --bg: #0b0d12; --side: #10131a; --card: #141922; --card2: #171d28; --line: #222a37; --line2: #2d3748;
  --text: #e2e8f0; --mut: #8493a8; --acc: #38bdf8; --acc-text: #04121d; --star: #fbbf24;
}
* { box-sizing: border-box; }
html, body { height: 100%; }
body { margin: 0; color: var(--text); font-family: "Segoe UI", Inter, Arial, sans-serif; font-size: 13px;
  background: radial-gradient(1200px 500px at 70% -10%, #12233a 0%, transparent 60%), var(--bg); background-attachment: fixed; }
a { color: inherit; text-decoration: none; }
.ic { flex: none; vertical-align: middle; }
[hidden] { display: none !important; }
.app { display: flex; height: 100%; }

aside { width: 280px; flex: none; display: flex; flex-direction: column; gap: 12px; background: var(--side); border-right: 1px solid var(--line); padding: 18px 14px 0; }
.brand { display: flex; align-items: center; gap: 8px; }
.logo { width: 34px; height: 34px; flex: none; border-radius: 10px; display: grid; place-items: center; color: #06101c; background: linear-gradient(135deg, #38bdf8, #6366f1); }
.brand b { font-size: 14px; white-space: nowrap; }
.meta { color: var(--mut); font-size: 11.5px; margin-top: -6px; }
.tog { margin-left: auto; display: inline-flex; align-items: center; gap: 6px; font: inherit; font-size: 12px; color: var(--mut); background: transparent; border: 1px solid var(--line2); border-radius: 999px; padding: 4px 10px; cursor: pointer; }
.tog:hover { color: var(--text); border-color: var(--acc); }
.tog.off { color: var(--acc); border-color: #24557f; background: #10243a; }
.inp { display: flex; align-items: center; gap: 8px; background: #0b0e14; border: 1px solid var(--line2); border-radius: 12px; padding: 0 12px; color: var(--mut); }
.inp:focus-within { border-color: var(--acc); }
.inp input { flex: 1; min-width: 0; font: inherit; font-size: 13px; color: var(--text); background: transparent; border: 0; padding: 9px 0; }
.inp input:focus { outline: none; }
.inp kbd { font: 11px Consolas, monospace; border: 1px solid var(--line2); border-radius: 5px; padding: 1px 6px; }
.filters { display: flex; gap: 6px; }
.filters select { flex: 1; min-width: 0; font: inherit; font-size: 12px; color: var(--text); background: #0b0e14; border: 1px solid var(--line2); border-radius: 10px; padding: 7px 8px; }
.filters select:focus { outline: none; border-color: var(--acc); }
.views { display: flex; background: #0b0e14; border: 1px solid var(--line2); border-radius: 12px; padding: 3px; gap: 3px; }
.views button { flex: 1; display: inline-flex; align-items: center; justify-content: center; gap: 6px; font: inherit; font-size: 12px; color: var(--mut); background: transparent; border: 0; border-radius: 9px; padding: 6px 4px; cursor: pointer; }
.views button:hover { color: var(--text); }
.views button.on { background: #1b2433; color: #fff; }
nav { flex: 1; overflow: auto; margin: 0 -14px; padding: 0 14px 18px; }
nav a { display: flex; align-items: center; gap: 10px; padding: 8px 10px; border-radius: 11px; color: #b9c4d4; cursor: pointer; }
nav a .ic { color: var(--mut); }
nav a .cnt { margin-left: auto; color: var(--mut); font-size: 12px; }
nav a:hover { background: #151b25; }
nav a.act { color: #fff; background: linear-gradient(90deg, #16304a, #14202f); box-shadow: 0 0 0 1px #24557f; }
nav a.act .ic { color: var(--acc); }
nav a.nx .ic { color: #a78bfa; }
nav a.top { margin-top: 2px; }
.grp { margin: 14px 8px 4px; color: var(--mut); font-size: 11.5px; font-weight: 600; }

main { flex: 1; overflow: auto; padding: 22px 28px 36px; }
.head { display: flex; align-items: flex-end; gap: 14px; flex-wrap: wrap; }
h2 { margin: 0; font-size: 24px; letter-spacing: -.01em; }
.sub { display: flex; flex-wrap: wrap; gap: 6px 16px; color: var(--mut); margin-top: 5px; }
.sub span { display: inline-flex; align-items: center; gap: 6px; }
.links { display: flex; flex-wrap: wrap; gap: 8px; margin-left: auto; }
.lk { display: inline-flex; align-items: center; gap: 8px; padding: 8px 13px; border-radius: 11px; border: 1px solid var(--line2); background: #111722; }
.lk:hover, .lk:focus-visible { border-color: var(--acc); color: #fff; outline: none; }

.grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(430px, 1fr)); gap: 14px; margin-top: 20px; }
.hcard { background: linear-gradient(180deg, var(--card2), #131822); border: 1px solid var(--line); border-radius: 16px; padding: 14px 16px 6px; box-shadow: 0 8px 24px rgba(0,0,0,.25); }
.ch { display: flex; align-items: center; gap: 10px; margin-bottom: 8px; }
.ch > .ic { color: var(--mut); }
.ci { min-width: 0; }
.ci b { display: block; font-size: 15px; }
.ci small { display: block; color: var(--mut); font-size: 12px; overflow: hidden; text-overflow: ellipsis; }
.ci small.ctx { color: #6b7a8f; }
.star { margin-left: auto; background: none; border: 0; padding: 4px; color: var(--mut); cursor: pointer; border-radius: 8px; }
.star:hover { color: var(--text); background: #1b2433; }
.star.on { color: var(--star); }
.star.on svg { fill: var(--star); }
.row { display: flex; align-items: center; gap: 12px; padding: 9px 0; border-top: 1px solid var(--line); }
.tile { width: 34px; height: 34px; flex: none; border-radius: 10px; display: grid; place-items: center; }
.t-e { background: #12263d; color: #60a5fa; }
.t-i { background: #33270f; color: #fbbf24; }
.t-c { background: #0f2f2c; color: #2dd4bf; }
.t-p { background: #231a3b; color: #a78bfa; }
.lk .mk { width: 24px; height: 24px; border-radius: 7px; display: grid; place-items: center; font-weight: 700; font-size: 11px; letter-spacing: -.02em; flex: none; }
.tile .mono { font-weight: 700; font-size: 13px; letter-spacing: -.02em; }
.lab { min-width: 70px; }
.lab .ln { font-weight: 600; }
.ip { color: var(--mut); font: 11.5px Consolas, "Courier New", monospace; }
body.noip .ip { display: none; }
.acts { margin-left: auto; display: grid; grid-template-columns: repeat(3, 76px); gap: 6px; }
.bt { display: inline-flex; align-items: center; justify-content: center; gap: 6px; padding: 6px 11px; border-radius: 9px; font-size: 12px; font-weight: 600; background: #1c2432; border: 1px solid var(--line2); color: #dbe5f2; }
.bt.p { background: var(--acc); border-color: var(--acc); color: var(--acc-text); }
.bt.a-ssh { --c: 56,189,248; --cl: 125,211,252; }
.bt.a-web { --c: 52,211,153; --cl: 110,231,183; }
.bt.a-scp { --c: 244,114,182; --cl: 249,168,212; }
.bt.a-ssh, .bt.a-web, .bt.a-scp { background: rgba(var(--c), .14); border-color: rgba(var(--c), .45); color: rgb(var(--cl)); }
.bt.a-ssh.p, .bt.a-web.p, .bt.a-scp.p { background: rgba(var(--c), .30); border-color: rgba(var(--c), .55); color: rgb(var(--cl)); }
.bt.a-ssh:hover, .bt.a-web:hover, .bt.a-scp:hover { border-color: rgb(var(--cl)); }
.bt:hover, .bt:focus-visible { border-color: var(--acc); outline: none; filter: brightness(1.15); }

.lh { display: none; }
.row.empty { display: none; }
body.list .grid { grid-template-columns: 1fr; gap: 6px; margin-top: 16px; }
body.list .lh, body.list .hcard { display: grid; grid-template-columns: minmax(190px, 1.2fr) repeat(3, minmax(252px, 1fr)); column-gap: 14px; align-items: center; }
body.list .lh { padding: 0 16px 4px; color: var(--mut); font-size: 11.5px; font-weight: 600; letter-spacing: .05em; text-transform: uppercase; }
body.list .hcard { padding: 8px 16px; border-radius: 12px; box-shadow: none; }
body.list .hcard:hover { border-color: var(--line2); background: #171e2a; }
body.list .ch { margin: 0; }
body.list .ch > .ic { display: none; }
body.list .ci small.ctx { display: none; }
body.list .star { order: -1; margin: 0 2px 0 -6px; }
body.list .hcard .row { display: flex; flex-direction: column-reverse; align-items: flex-start; gap: 4px; padding: 0; border: 0; }
body.list .hcard .row.empty { display: block; }
body.list .hcard .row .tile, body.list .hcard .row .ln { display: none; }
body.list .hcard .row .lab { min-width: 0; }
body.list .hcard .acts { margin-left: 0; }
body.list .hcard .bt { padding: 4px 9px; }
.sec { margin-top: 22px; }
.sh { display: flex; align-items: center; gap: 10px; margin-bottom: 10px; font-size: 12px; font-weight: 600; letter-spacing: .08em; text-transform: uppercase; color: var(--mut); }
.sh .n { background: #1b2433; border: 1px solid var(--line2); border-radius: 999px; padding: 1px 9px; font-size: 11px; letter-spacing: 0; color: var(--text); }
.sh .bar { flex: 1; height: 1px; background: var(--line); }
.mgrid { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(420px, 100%), 1fr)); gap: 14px; }
.mgrid.one { grid-template-columns: minmax(0, 1fr); }
.mcard { background: linear-gradient(180deg, var(--card2), #131822); border: 1px solid var(--line); border-radius: 16px; padding: 14px 16px; box-shadow: 0 8px 24px rgba(0,0,0,.25); }
.mh { display: flex; align-items: center; flex-wrap: wrap; gap: 12px; }
.mh b { display: block; font-size: 15px; }
.mh small { color: var(--mut); font-size: 12px; }
.mh .grow { flex: 1; }
.mcard .btnrow { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 12px; }
.mcard .row { margin-top: 10px; padding: 10px 0 0; }
.mcard .row { flex-wrap: wrap; }
.empty { color: var(--mut); padding: 14px 0; }

@media (max-width: 820px) {
  .app { flex-direction: column; height: auto; }
  aside { width: auto; border-right: 0; border-bottom: 1px solid var(--line); padding-bottom: 12px; }
  nav { max-height: 240px; }
  .grid { grid-template-columns: 1fr; }
}
</style>
</head>
<body>
'@

    $script = @'
<script>
(function () {
  'use strict';
  var STORE = 'infra-launcher-fav';
  var IPKEY = 'infra-launcher-hideip';
  var VIEWKEY = 'infra-launcher-view';
  var q = document.getElementById('q');
  var selV = document.getElementById('fv');
  var selL = document.getElementById('fl');
  var pages = Array.prototype.slice.call(document.querySelectorAll('.page'));
  var navs = Array.prototype.slice.call(document.querySelectorAll('nav a[data-page]'));
  var clusterPages = pages.filter(function (p) { return p.classList.contains('cl'); });
  var cardsById = {};
  Array.prototype.forEach.call(document.querySelectorAll('.hcard[data-id]'), function (c) {
    var id = c.getAttribute('data-id');
    if (!cardsById[id]) { cardsById[id] = c; }
  });
  var listHead = document.querySelector('.lh');
  var current = 'home';
  var favs = [];

  try {
    var stored = JSON.parse(localStorage.getItem(STORE) || '[]');
    if (Array.isArray(stored)) { favs = stored; }
  } catch (e) { favs = []; }

  function saveFavs() {
    try { localStorage.setItem(STORE, JSON.stringify(favs)); } catch (e) { }
  }

  function renderFavs() {
    var grid = document.getElementById('favgrid');
    grid.innerHTML = '';
    if (listHead) { grid.appendChild(listHead.cloneNode(true)); }
    favs.forEach(function (id) {
      var src = cardsById[id];
      if (!src) { return; }
      var c = src.cloneNode(true);
      c.hidden = false;
      var ctx = document.createElement('small');
      ctx.className = 'ctx';
      ctx.textContent = src.getAttribute('data-ctx');
      c.querySelector('.ci').appendChild(ctx);
      grid.appendChild(c);
    });
    var favCards = grid.querySelectorAll('.hcard').length;
    document.getElementById('favempty').hidden = favCards > 0;
    grid.hidden = favCards === 0;
    document.getElementById('favcount').textContent = favs.length ? String(favs.length) : '';
    var stars = document.querySelectorAll('.star');
    for (var i = 0; i < stars.length; i++) {
      stars[i].classList.toggle('on', favs.indexOf(stars[i].getAttribute('data-id')) !== -1);
    }
  }

  function toggleFav(id) {
    var i = favs.indexOf(id);
    if (i === -1) { favs.push(id); } else { favs.splice(i, 1); }
    saveFavs();
    renderFavs();
  }

  function render() {
    var t = q.value.trim().toLowerCase();
    var fv = selV ? selV.value : '';
    var fl = selL ? selL.value : '';
    var groups = document.querySelectorAll('.ng');
    var hits = {};
    var i;

    clusterPages.forEach(function (p) {
      var vcOk = (fv === '' || p.getAttribute('data-vc') === fv);
      var headMatch = (t === '' || p.getAttribute('data-q').indexOf(t) !== -1);
      var n = 0;
      Array.prototype.forEach.call(p.querySelectorAll('.hcard[data-q]'), function (c) {
        var m = vcOk &&
          (fl === '' || c.getAttribute('data-loc') === fl) &&
          (headMatch || c.getAttribute('data-q').indexOf(t) !== -1);
        c.hidden = !m;
        if (m) { n++; }
      });
      hits[p.id] = n;
    });

    var show = {};
    var active = '';
    if (t !== '') {
      clusterPages.forEach(function (p) { show[p.id] = hits[p.id] > 0; });
    } else {
      active = current;
      var cur = document.getElementById(active);
      if (cur && cur.classList.contains('cl') && hits[active] === 0) {
        active = 'home';
        for (i = 0; i < clusterPages.length; i++) {
          if (hits[clusterPages[i].id] > 0) { active = clusterPages[i].id; break; }
        }
      }
      show[active] = true;
    }
    pages.forEach(function (p) { p.hidden = !show[p.id]; });

    navs.forEach(function (a) {
      var id = a.getAttribute('data-page');
      var isCl = a.getAttribute('data-cl') === '1';
      a.hidden = isCl && hits[id] === 0;
      a.classList.toggle('act', id === active);
    });
    for (i = 0; i < groups.length; i++) {
      var anyVisible = false;
      var links = groups[i].querySelectorAll('a[data-page]');
      for (var j = 0; j < links.length; j++) { if (!links[j].hidden) { anyVisible = true; } }
      groups[i].hidden = !anyVisible;
    }
  }

  function select(id) {
    if (!document.getElementById(id)) { id = 'home'; }
    current = id;
    try { history.replaceState(null, '', '#' + id); } catch (e) { }
    render();
    var main = document.querySelector('main');
    if (main) { main.scrollTop = 0; }
  }

  document.addEventListener('click', function (e) {
    var s = e.target.closest ? e.target.closest('.star') : null;
    if (s) { toggleFav(s.getAttribute('data-id')); return; }
    var n = e.target.closest ? e.target.closest('nav a[data-page]') : null;
    if (n) { e.preventDefault(); q.value = ''; select(n.getAttribute('data-page')); }
  });

  document.addEventListener('keydown', function (e) {
    if (e.key === 'Escape' && document.activeElement === q) {
      q.value = ''; render(); q.blur();
    } else if ((e.key === '/' && document.activeElement !== q && !(document.activeElement && document.activeElement.tagName === 'SELECT')) || ((e.key === 'k' || e.key === 'K') && (e.ctrlKey || e.metaKey))) {
      e.preventDefault(); q.focus(); q.select();
    }
  });

  q.addEventListener('input', render);
  if (selV) { selV.addEventListener('change', render); }
  if (selL) { selL.addEventListener('change', render); }

  var viewBtns = Array.prototype.slice.call(document.querySelectorAll('.views button'));
  function applyView(v) {
    document.body.classList.toggle('list', v === 'list');
    viewBtns.forEach(function (b) { b.classList.toggle('on', b.getAttribute('data-view') === v); });
    try { localStorage.setItem(VIEWKEY, v); } catch (e) { }
  }
  viewBtns.forEach(function (b) { b.addEventListener('click', function () { applyView(b.getAttribute('data-view')); }); });
  var view = 'cards';
  try { view = localStorage.getItem(VIEWKEY) === 'list' ? 'list' : 'cards'; } catch (e) { view = 'cards'; }
  document.body.classList.toggle('list', view === 'list');
  viewBtns.forEach(function (b) { b.classList.toggle('on', b.getAttribute('data-view') === view); });

  var tog = document.getElementById('togip');
  function applyIp(hide) {
    document.body.classList.toggle('noip', hide);
    tog.classList.toggle('off', hide);
    tog.setAttribute('title', hide ? 'IP-Adressen einblenden' : 'IP-Adressen ausblenden');
    try { localStorage.setItem(IPKEY, hide ? '1' : '0'); } catch (e) { }
  }
  var hideIp = false;
  try { hideIp = localStorage.getItem(IPKEY) === '1'; } catch (e) { hideIp = false; }
  tog.addEventListener('click', function () { applyIp(!document.body.classList.contains('noip')); });
  document.body.classList.toggle('noip', hideIp);
  tog.classList.toggle('off', hideIp);
  tog.setAttribute('title', hideIp ? 'IP-Adressen einblenden' : 'IP-Adressen ausblenden');

  renderFavs();
  var start = (location.hash || '').replace('#', '');
  select(start && document.getElementById(start) ? start : 'home');
})();
</script>
</body>
</html>
'@

    function New-Btn {
        param([string]$Text, [string]$Url, [string]$Icon, [switch]$Primary, [switch]$NewTab, [string]$Class = 'bt', [string]$Title, [string]$Kind)
        if (-not $Url) { return '' }
        $target = if ($NewTab) { " target='_blank' rel='noopener'" } else { '' }
        $titleAttr = if ($Title) { " title='$(Enc $Title)'" } else { '' }
        $cls = if ($Primary) { "$Class p" } else { $Class }
        if ($Kind) { $cls += " a-$Kind" }
        return "<a class='$cls' href='$(Enc $Url)'$target$titleAttr>$(Ico $Icon 14)$(Enc $Text)</a>"
    }

    function New-CardRow {
        param([string]$TileClass, [string]$Icon, [string]$Label, [string]$Ip, [string]$Buttons, [string]$Mono)
        if (-not $Buttons.Trim()) { return "<div class='row empty'></div>" }
        $ipHtml = if ($Ip) { "<div class='ip'>$(Enc $Ip)</div>" } else { '' }
        return "<div class='row'><div class='tile $TileClass'>$(if ($Mono) { "<span class='mono'>$Mono</span>" } else { Ico $Icon 18 })</div><div class='lab'><div class='ln'>$(Enc $Label)</div>$ipHtml</div><div class='acts'>$Buttons</div></div>"
    }

    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine($head)
    [void]$sb.AppendLine("<div class='app'>")

    [void]$sb.AppendLine('<aside>')
    [void]$sb.AppendLine("<div class='brand'><div class='logo'>$(Ico 'grid' 18)</div><b>Infra-Launcher</b><button type='button' id='togip' class='tog' title='IP-Adressen ausblenden'>$(Ico 'eye' 14) IPs</button></div>")
    [void]$sb.AppendLine("<div class='meta'>$($Model.HostCount) Hosts &middot; Stand $(Enc $Generated)</div>")
    [void]$sb.AppendLine("<label class='inp'>$(Ico 'search' 15)<input id='q' type='search' placeholder='Suchen (Host, Cluster, IP)' autofocus><kbd>/</kbd></label>")
    $filterHtml = ''
    if (@($Model.Vcs).Count -gt 1) {
        $opts = (@($Model.Vcs | ForEach-Object { "<option value='$(Enc $_.Name)'>$(Enc $_.Name)</option>" }) -join '')
        $filterHtml += "<select id='fv' title='vCenter'><option value=''>vCenter: alle</option>$opts</select>"
    }
    if (@($Model.Locations).Count -gt 0) {
        $opts = (@($Model.Locations | ForEach-Object { "<option value='$(Enc $_)'>$(Enc $_)</option>" }) -join '')
        if ($Model.AnyWithoutLocation) { $opts += "<option value='__none'>(ohne Standort)</option>" }
        $filterHtml += "<select id='fl' title='Standort'><option value=''>Standort: alle</option>$opts</select>"
    }
    if ($filterHtml) { [void]$sb.AppendLine("<div class='filters'>$filterHtml</div>") }
    [void]$sb.AppendLine("<div class='views' role='group' aria-label='Ansicht'><button type='button' data-view='cards' title='Kachelansicht'>$(Ico 'grid' 14) Kacheln</button><button type='button' data-view='list' title='Listenansicht'>$(Ico 'list' 14) Liste</button></div>")
    [void]$sb.AppendLine('<nav>')
    [void]$sb.AppendLine("<a class='top' data-page='home' href='#home'>$(Ico 'home')Verwaltung</a>")
    [void]$sb.AppendLine("<a class='top' data-page='fav' href='#fav'>$(Ico 'star')Favoriten<span class='cnt' id='favcount'></span></a>")

    $index = 0
    $pageHtml = [System.Text.StringBuilder]::new()
    $groupNames = @($Model.Clusters | ForEach-Object { $_.Group } | Select-Object -Unique)
    foreach ($groupName in $groupNames) {
        [void]$sb.AppendLine("<div class='ng'><div class='grp'>$(Enc $groupName)</div>")

        foreach ($cl in @($Model.Clusters | Where-Object { $_.Group -eq $groupName })) {
            $pageId = "c$index"
            $index++
            $hostCount = @($cl.Hosts).Count
            $navClass = if ($cl.Group -like '*Nutanix, ohne vCenter*') { " class='nx'" } else { '' }
            [void]$sb.AppendLine("<a$navClass data-page='$pageId' data-cl='1' href='#$pageId'>$(Ico 'rack')$(Enc $cl.Cluster)<span class='cnt'>$hostCount</span></a>")

            $clLocations = @($cl.Hosts | ForEach-Object { $_.Location } | Where-Object { $_ } | Select-Object -Unique)
            $headQ = ("$($cl.Cluster) $($cl.Group) " + (($cl.PeLinks | ForEach-Object { $_.Name }) -join ' ')).ToLowerInvariant()
            [void]$pageHtml.AppendLine("<section class='page cl' id='$pageId' data-q='$(Enc $headQ)' data-vc='$(Enc $cl.VcName)' hidden>")

            $sub = "<span>$(Ico 'cloud' 14)$(Enc $cl.Group)</span>"
            if ($clLocations.Count -gt 0) { $sub += "<span>$(Ico 'pin' 14)$(Enc ($clLocations -join ', '))</span>" }
            $sub += "<span>$(Ico 'server' 14)$hostCount Hosts</span>"

            $links = ''
            if ($cl.VcUrl) {
                $links += "<a class='lk' href='$(Enc $cl.VcUrl)' target='_blank' rel='noopener'><span class='mk t-e'>vC</span>vCenter $(Enc $cl.VcName)$(Ico 'ext' 13)</a>"
            }
            $peMulti = (@($cl.PeLinks).Count -gt 1)
            foreach ($pe in $cl.PeLinks) {
                $peText = if ($peMulti) { "Prism Element $($pe.Name) &middot; VIP $($pe.Vip)" } else { "Prism Element &middot; VIP $($pe.Vip)" }
                $links += "<a class='lk' href='$(Enc $pe.Url)' target='_blank' rel='noopener'><span class='mk t-p'>PE</span>$peText$(Ico 'ext' 13)</a>"
            }
            [void]$pageHtml.AppendLine("<div class='head'><div><h2>$(Enc $cl.Cluster)</h2><div class='sub'>$sub</div></div><div class='links'>$links</div></div>")

            [void]$pageHtml.AppendLine("<div class='grid'><div class='lh'><span>Host</span><span>ESXi</span><span>iDRAC</span><span>CVM</span></div>")
            foreach ($h in $cl.Hosts) {
                $rowId = if ($h.Fqdn) { $h.Fqdn } else { $h.CvmIp }
                $title = if ($h.Short) { $h.Short } else { $rowId }
                $rowQ = "$($h.Location) $($h.Short) $($h.Fqdn) $($h.EsxiIp) $($h.IdracFqdn) $($h.IdracIp) $($h.CvmName) $($h.CvmIp) $($cl.Cluster) $($cl.Group)".ToLowerInvariant()
                $ctx = "$($cl.Cluster) · $($cl.Group)"
                $locAttr = if ($h.Location) { $h.Location } elseif (@($Model.Locations).Count -gt 0 -and $h.Fqdn) { '__none' } else { '' }

                $rows = ''
                $rows += New-CardRow -TileClass 't-e' -Icon 'server' -Label 'ESXi' -Ip $h.EsxiIp -Buttons ((New-Btn -Kind ssh -Text 'SSH' -Url $h.EsxiSsh -Icon 'term' -Primary) + (New-Btn -Kind web -Text 'Web' -Url $h.EsxiUrl -Icon 'ext' -NewTab) + (New-Btn -Kind scp -Text 'SCP' -Url $h.EsxiScp -Icon 'folder' -Title $scpTitle))
                $rows += New-CardRow -TileClass 't-i' -Icon 'cpu' -Label 'iDRAC' -Ip $h.IdracIp -Buttons ((New-Btn -Kind ssh -Text 'SSH' -Url $h.IdracSsh -Icon 'term' -Primary) + (New-Btn -Kind web -Text 'Web' -Url $h.IdracUrl -Icon 'ext' -NewTab))
                $rows += New-CardRow -TileClass 't-c' -Icon 'db' -Label 'CVM' -Ip $h.CvmIp -Buttons ((New-Btn -Kind ssh -Text 'SSH' -Url $h.CvmSsh -Icon 'term' -Primary) + (New-Btn -Kind web -Text 'Web' -Url $h.CvmUrl -Icon 'ext' -NewTab) + (New-Btn -Kind scp -Text 'SCP' -Url $h.CvmScp -Icon 'folder' -Title $scpTitleNx))

                $fqdnHtml = if ($h.Fqdn) { "<small>$(Enc $h.Fqdn)</small>" } else { '' }
                [void]$pageHtml.AppendLine("<div class='hcard' data-id='$(Enc $rowId)' data-q='$(Enc $rowQ)' data-ctx='$(Enc $ctx)' data-loc='$(Enc $locAttr)'><div class='ch'>$(Ico 'server' 20)<div class='ci'><b>$(Enc $title)</b>$fqdnHtml</div><button type='button' class='star' data-id='$(Enc $rowId)' title='Favorit'>$(Ico 'star' 18)</button></div>$rows</div>")
            }
            [void]$pageHtml.AppendLine('</div>')
            [void]$pageHtml.AppendLine('</section>')
        }
        [void]$sb.AppendLine('</div>')
    }
    [void]$sb.AppendLine('</nav>')
    [void]$sb.AppendLine('</aside>')

    [void]$sb.AppendLine('<main>')

    [void]$sb.AppendLine("<section class='page' id='home'>")
    $vcCount = @($Model.Vcs).Count
    $pcCount = @($Model.Pcs).Count
    [void]$sb.AppendLine("<div class='head'><div><h2>Verwaltung</h2><div class='sub'><span>$vcCount vCenter &middot; $pcCount Prism Central</span></div></div></div>")
    if ($vcCount -gt 0) {
        [void]$sb.AppendLine("<div class='sec'><div class='sh'>vCenter <span class='n'>$vcCount</span><span class='bar'></span></div><div class='mgrid'>")
        foreach ($v in $Model.Vcs) {
            $open = New-Btn -Text 'vCenter öffnen' -Url $v.Url -Icon 'ext' -Primary -NewTab
            $app = New-CardRow -TileClass 't-e' -Mono 'vC' -Label 'Appliance (VAMI)' -Buttons ((New-Btn -Kind ssh -Text 'SSH' -Url $v.Ssh -Icon 'term' -Primary) + (New-Btn -Kind web -Text 'Web' -Url $v.VamiUrl -Icon 'ext' -NewTab -Title 'VAMI (Port 5480)') + (New-Btn -Kind scp -Text 'SCP' -Url $v.Scp -Icon 'folder' -Title $scpTitle))
            [void]$sb.AppendLine("<div class='mcard'><div class='mh'><div class='tile t-e'><span class='mono'>vC</span></div><div><b>$(Enc $v.Name)</b><small>vCenter Server</small></div><div class='grow'></div>$open</div>$app</div>")
        }
        [void]$sb.AppendLine('</div></div>')
    }
    if ($pcCount -gt 0) {
        [void]$sb.AppendLine("<div class='sec'><div class='sh'>Prism Central <span class='n'>$pcCount</span><span class='bar'></span></div><div class='mgrid one'>")
        foreach ($p in $Model.Pcs) {
            $instances = @($p.Instances)
            $vmText = if ($instances.Count -eq 1) { ' &middot; 1 VM' } elseif ($instances.Count -gt 1) { " &middot; $($instances.Count) VMs" } else { '' }
            $inner = ''
            foreach ($i in $instances) {
                $ipShown = if ($i.Ip -and ([string]$i.Ip).Trim().ToLowerInvariant() -ne ([string]$i.Name).Trim().ToLowerInvariant()) { $i.Ip } else { '' }
                $inner += New-CardRow -TileClass 't-p' -Mono 'PC' -Label $i.Name -Ip $ipShown -Buttons ((New-Btn -Kind ssh -Text 'SSH' -Url $i.Ssh -Icon 'term' -Primary) + (New-Btn -Kind web -Text 'Web' -Url $i.Url -Icon 'ext' -NewTab) + (New-Btn -Kind scp -Text 'SCP' -Url $i.Scp -Icon 'folder' -Title $scpTitleNx))
            }
            $open = New-Btn -Text 'Prism Central öffnen' -Url $p.Url -Icon 'ext' -Primary -NewTab
            [void]$sb.AppendLine("<div class='mcard'><div class='mh'><div class='tile t-p'><span class='mono'>PC</span></div><div><b>$(Enc $p.Name)</b><small>Prism Central$vmText</small></div><div class='grow'></div>$open</div>$inner</div>")
        }
        [void]$sb.AppendLine('</div></div>')
    }
    [void]$sb.AppendLine('</section>')

    [void]$sb.AppendLine("<section class='page' id='fav' hidden>")
    [void]$sb.AppendLine("<div class='head'><div><h2>Favoriten</h2><div class='sub'><span>Im Browser gespeichert</span></div></div></div>")
    [void]$sb.AppendLine("<p class='empty' id='favempty'>Noch keine Favoriten. Mit dem Stern an einer Host-Karte legst du einen an.</p>")
    [void]$sb.AppendLine("<div class='grid' id='favgrid' hidden><div class='lh'><span>Host</span><span>ESXi</span><span>iDRAC</span><span>CVM</span></div></div>")
    [void]$sb.AppendLine('</section>')

    [void]$sb.AppendLine($pageHtml.ToString())
    [void]$sb.AppendLine('</main>')
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine($script)
    return $sb.ToString()
}

function Set-PuttySessions {
    param([Parameter(Mandatory)][object[]]$Targets)

    if ([Environment]::OSVersion.Platform -ne 'Win32NT') {
        Write-Warning 'PuTTY-Sessions können nur unter Windows angelegt werden - übersprungen.'
        return
    }

    $basePath = 'Software\SimonTatham\PuTTY\Sessions'
    $created = 0
    $updated = 0
    $failed = 0

    foreach ($t in $Targets) {
        $keyName = ConvertTo-PuttySessionKeyName -Name "$($t.Category)/$($t.Name)"
        $fullPath = "$basePath\$keyName"

        try {
            $existing = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($fullPath)
            $isNew = ($null -eq $existing)
            if ($existing) { $existing.Close() }

            $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($fullPath)
            try {
                $key.SetValue('HostName', $t.Address, [Microsoft.Win32.RegistryValueKind]::String)
                $key.SetValue('Protocol', 'ssh', [Microsoft.Win32.RegistryValueKind]::String)
                $key.SetValue('PortNumber', 22, [Microsoft.Win32.RegistryValueKind]::DWord)
                if ($isNew -and $t.User) {
                    $key.SetValue('UserName', $t.User, [Microsoft.Win32.RegistryValueKind]::String)
                }
            }
            finally {
                $key.Close()
            }

            if ($isNew) { $created++ } else { $updated++ }
        }
        catch {
            $failed++
            Write-Warning "PuTTY-Session '$($t.Category)/$($t.Name)' konnte nicht angelegt werden: $($_.Exception.Message)"
        }
    }

    Write-Host "PuTTY-Sessions: $created neu angelegt, $updated aktualisiert, $failed fehlgeschlagen." -ForegroundColor Green
}

#endregion

#region vCenter: Datensammlung (liefert Host-Rohdaten, keine Bookmarks direkt)

function Get-VCenterHostData {
    param(
        [string]$Server,
        [PSCredential]$Credential
    )

    Write-Host "Verbinde zu vCenter '$Server' ..." -ForegroundColor Cyan

    $connectParams = @{ Server = $Server; ErrorAction = 'Stop' }
    if ($Credential) { $connectParams['Credential'] = $Credential }

    try {
        $conn = Connect-VIServer @connectParams
    }
    catch {
        Write-Warning "Verbindung zu $Server fehlgeschlagen: $_"
        return $null
    }

    $hostData = [System.Collections.Generic.List[object]]::new()

    try {
        $vmHosts = Get-VMHost -Server $conn | Sort-Object Name
        foreach ($esxHost in $vmHosts) {
            $clusterName = try { (Get-Cluster -VMHost $esxHost -Server $conn -ErrorAction Stop).Name } catch { 'Standalone' }
            $hostData.Add([PSCustomObject]@{
                VCenter     = $Server
                ClusterName = $clusterName
                HostFqdn    = $esxHost.Name
                ShortName   = ($esxHost.Name -split '\.')[0]
                State       = $esxHost.ConnectionState
            })
        }
    }
    finally {
        Disconnect-VIServer -Server $conn -Confirm:$false -ErrorAction SilentlyContinue
    }

    return @{ VCenterUrl = "https://$Server/ui/"; Hosts = $hostData }
}

#endregion

#region Prism Central: Datensammlung

function Get-PrismCentralData {
    param(
        [string]$Server,
        [PSCredential]$Credential,
        [switch]$IncludeCvms
    )

    Write-Host "Frage Prism Central '$Server' ab ..." -ForegroundColor Cyan

    if (-not $Credential) {
        $Credential = Get-Credential -Message "Zugangsdaten für Prism Central $Server"
    }

    $pair = "$($Credential.UserName):$($Credential.GetNetworkCredential().Password)"
    $basicAuth = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes($pair))
    $headers = @{ Authorization = "Basic $basicAuth"; 'Content-Type' = 'application/json' }

    $body = @{ kind = 'cluster'; length = 200 } | ConvertTo-Json

    $clusters = [System.Collections.Generic.List[object]]::new()

    $clusterNameByUuid = @{}
    $pcClusterUuids = @{}

    try {
        $response = Invoke-InsecureRestMethod -Uri "https://$($Server):9440/api/nutanix/v3/clusters/list" -Method 'Post' -Headers $headers -Body $body

        foreach ($entity in $response.entities) {
            $clusterUuid = $entity.metadata.uuid
            if ($clusterUuid -and $entity.spec.name) {
                $clusterNameByUuid[([string]$clusterUuid).ToLowerInvariant()] = $entity.spec.name
            }

            if ($entity.spec.resources.config.service_list -contains 'PRISM_CENTRAL') {
                if ($clusterUuid) { $pcClusterUuids[([string]$clusterUuid).ToLowerInvariant()] = $true }
                continue
            }

            $vip = $entity.spec.resources.network.external_ip
            if (-not $vip) {
                Write-Verbose "Kein Cluster-VIP für '$($entity.spec.name)' konfiguriert - übersprungen."
                continue
            }

            $clusters.Add([PSCustomObject]@{
                Name = $entity.spec.name
                Vip  = $vip
            })
        }
    }
    catch {
        Write-Warning "Abfrage von $Server fehlgeschlagen: $_"
    }

    $cvms = [System.Collections.Generic.List[object]]::new()

    $unresolvedClusterCount = 0

    if ($IncludeCvms) {
        try {
            $offset = 0
            $pageSize = 500
            do {
                $hostBody = @{ kind = 'host'; length = $pageSize; offset = $offset } | ConvertTo-Json
                $hostResponse = Invoke-InsecureRestMethod -Uri "https://$($Server):9440/api/nutanix/v3/hosts/list" -Method 'Post' -Headers $headers -Body $hostBody

                foreach ($entity in $hostResponse.entities) {
                    $cvmIp = $entity.status.resources.controller_vm.ip
                    if (-not $cvmIp) { continue }

                    $hostName = $entity.status.name
                    if (-not $hostName) { $hostName = $cvmIp }

                    $refUuid = $entity.status.cluster_reference.uuid
                    if (-not $refUuid) { $refUuid = $entity.spec.cluster_reference.uuid }

                    $clusterName = $null
                    if ($refUuid) {
                        $lookupKey = ([string]$refUuid).ToLowerInvariant()
                        if ($clusterNameByUuid.ContainsKey($lookupKey)) { $clusterName = $clusterNameByUuid[$lookupKey] }
                    }
                    if (-not $clusterName) { $clusterName = $entity.status.cluster_reference.name }
                    if (-not $clusterName) { $clusterName = $entity.spec.cluster_reference.name }

                    if (-not $clusterName) {
                        $unresolvedClusterCount++
                        if ($unresolvedClusterCount -eq 1) {
                            $refJson = ($entity.status.cluster_reference | ConvertTo-Json -Compress -Depth 4)
                            Write-Warning "CVM-Cluster nicht ermittelbar (Host '$hostName', cluster_reference: $refJson). Es wird ein Ersatzname verwendet."
                        }
                        $clusterName = if ($refUuid) { "Cluster $refUuid" } else { 'Unbekannt' }
                    }

                    $cvms.Add([PSCustomObject]@{
                        ClusterName = $clusterName
                        HostName    = $hostName
                        CvmIp       = $cvmIp
                        HypervisorIp = $entity.status.resources.hypervisor.ip
                        IsPrismCentral = [bool]($refUuid -and $pcClusterUuids.ContainsKey(([string]$refUuid).ToLowerInvariant()))
                    })
                }

                $offset += $pageSize
                $totalMatches = [int]$hostResponse.metadata.total_matches
            } while ($offset -lt $totalMatches)
        }
        catch {
            Write-Warning "CVM-Abfrage von $Server fehlgeschlagen: $_"
        }
    }

    return @{ PrismCentralUrl = "https://$($Server):9440/console/"; Clusters = $clusters; Cvms = $cvms }
}

#endregion

#region Hauptlogik

if (-not (Get-Module -ListAvailable -Name VMware.VimAutomation.Core)) {
    throw "Modul VMware.VimAutomation.Core nicht gefunden. Bitte PowerCLI installieren: Install-Module VMware.PowerCLI -Scope CurrentUser"
}

Import-Module VMware.VimAutomation.Core -ErrorAction Stop | Out-Null
Set-PowerCLIConfiguration -InvalidCertificateAction Ignore -ParticipateInCEIP $false -Confirm:$false | Out-Null

if ($LauncherOnly) {
    $CreateLauncher = [System.Management.Automation.SwitchParameter]::new($true)
    $IncludeIdracSsh = [System.Management.Automation.SwitchParameter]::new($true)
    $IncludeWinScp = [System.Management.Automation.SwitchParameter]::new($true)
}

$outputDir = $OutputFolder
if (-not (Test-Path $outputDir)) {
    New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
}

$RunTimestamp = Get-Date -Format 'yyyyMMdd_HHmmss'

$outputFileBase = [System.IO.Path]::GetFileNameWithoutExtension($OutputFileName)
$outputFileExt  = [System.IO.Path]::GetExtension($OutputFileName)
$OutputPath     = Join-Path $outputDir "$($outputFileBase)_$($RunTimestamp)$($outputFileExt)"

$LogPath = $null
if (-not $SkipConnectivityCheck -and -not $LauncherOnly) {
    $logFileBase = [System.IO.Path]::GetFileNameWithoutExtension($LogFileName)
    $logFileExt  = [System.IO.Path]::GetExtension($LogFileName)
    $LogPath     = Join-Path $outputDir "$($logFileBase)_$($RunTimestamp)$($logFileExt)"
}

$envConfigResult = Import-EnvConfig -Path $ConfigPath
$envConfig = $envConfigResult.Values

if (-not $VCenterServer -or $VCenterServer.Count -eq 0) {
    if ($envConfig.ContainsKey('VCENTER_SERVERS') -and $envConfig['VCENTER_SERVERS']) {
        $VCenterServer = $envConfig['VCENTER_SERVERS'] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    }
}

if (-not $PrismCentralServer -or $PrismCentralServer.Count -eq 0) {
    if ($envConfig.ContainsKey('PRISM_CENTRAL_SERVERS') -and $envConfig['PRISM_CENTRAL_SERVERS']) {
        $PrismCentralServer = $envConfig['PRISM_CENTRAL_SERVERS'] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    }
}

if (-not $LocationPattern -and $envConfig.ContainsKey('LOCATION_PATTERN') -and $envConfig['LOCATION_PATTERN']) {
    $LocationPattern = $envConfig['LOCATION_PATTERN']
}
if ($LocationPattern) {
    try { [void][regex]::new($LocationPattern) }
    catch { throw "LocationPattern ist kein gültiger regulärer Ausdruck: $($_.Exception.Message)" }
}
if (-not $LocationCodes -and $envConfig.ContainsKey('LOCATION_CODES') -and $envConfig['LOCATION_CODES']) {
    $LocationCodes = @($envConfig['LOCATION_CODES'] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}
if (-not $LocationNames -and $envConfig.ContainsKey('LOCATION_NAMES') -and $envConfig['LOCATION_NAMES']) {
    $LocationNames = @{}
    foreach ($pair in ($envConfig['LOCATION_NAMES'] -split ',')) {
        $kv = $pair -split '=', 2
        if ($kv.Count -eq 2 -and $kv[0].Trim()) { $LocationNames[$kv[0].Trim()] = $kv[1].Trim() }
    }
}

if (-not $PSBoundParameters.ContainsKey('IdracDomainSuffix') -and $envConfig.ContainsKey('IDRAC_DOMAIN_SUFFIX') -and $envConfig['IDRAC_DOMAIN_SUFFIX']) {
    $IdracDomainSuffix = $envConfig['IDRAC_DOMAIN_SUFFIX']
}

if (-not $VCenterServer -or $VCenterServer.Count -eq 0) {
    $diagnose = if (-not $envConfigResult.Found) {
        "Die Config-Datei '$ConfigPath' wurde nicht gefunden (Name/Pfad pruefen, z.B. mit 'dir -Force')."
    }
    elseif ($envConfig.Count -eq 0) {
        "Die Config-Datei '$ConfigPath' wurde gefunden, enthaelt aber keine gueltigen KEY=VALUE Zeilen (leer oder nur Kommentare?)."
    }
    elseif (-not $envConfig.ContainsKey('VCENTER_SERVERS')) {
        "Die Config-Datei '$ConfigPath' wurde gefunden, enthaelt aber keinen Key 'VCENTER_SERVERS'. Gefundene Keys: $($envConfig.Keys -join ', ')."
    }
    else {
        "Der Key 'VCENTER_SERVERS' in '$ConfigPath' ist vorhanden, aber leer."
    }
    throw "Keine vCenter-Server angegeben. $diagnose Bitte per -VCenterServer oder in der Config-Datei (VCENTER_SERVERS=...) hinterlegen."
}

Write-Host "vCenter: $($VCenterServer -join ', ')" -ForegroundColor DarkCyan
if ($PrismCentralServer) { Write-Host "Prism Central: $($PrismCentralServer -join ', ')" -ForegroundColor DarkCyan }

$currentUserName = Get-DefaultUpnUserName

if (-not $VCenterCredential) {
    $VCenterCredential = Get-InteractiveCredential -Purpose 'vCenter / Prism Central' -DefaultUserName $currentUserName
}

if ($PrismCentralServer -and $PrismCentralServer.Count -gt 0 -and -not $PrismCentralCredential) {
    $PrismCentralCredential = $VCenterCredential
}

$vcResults = @{}
foreach ($vc in $VCenterServer) {
    $data = Get-VCenterHostData -Server $vc -Credential $VCenterCredential
    if ($data) { $vcResults[$vc] = $data }
}

$pcResults = @{}
foreach ($pc in $PrismCentralServer) {
    $pcResults[$pc] = Get-PrismCentralData -Server $pc -Credential $PrismCentralCredential `
        -IncludeCvms:($IncludeSshLinks -or $CreatePuttySessions -or $CreateLauncher)
}

if ($CreateLauncher) {
    foreach ($pc in @($pcResults.Keys)) {
        $pcIps = @()
        try {
            $parsed = $null
            if ([System.Net.IPAddress]::TryParse($pc, [ref]$parsed)) {
                $pcIps = @($parsed.IPAddressToString)
            }
            else {
                $pcIps = @([System.Net.Dns]::GetHostAddresses($pc) |
                    Where-Object { $_.AddressFamily -eq 'InterNetwork' } |
                    ForEach-Object { $_.IPAddressToString })
            }
        }
        catch {
            Write-Warning "DNS-Auflösung für Prism Central '$pc' fehlgeschlagen: $($_.Exception.Message)"
        }
        $pcResults[$pc]['Ips'] = $pcIps
    }
}

$dnsFailCount = 0
$pingFailCount = 0
$totalChecked = 0
$connectivityLog = [System.Collections.Generic.List[object]]::new()

$totalHostTargets = ($vcResults.Values | ForEach-Object { $_.Hosts.Count } | Measure-Object -Sum).Sum
if (-not $totalHostTargets) { $totalHostTargets = 0 }
$totalPeTargets = ($pcResults.Values | ForEach-Object { $_.Clusters.Count } | Measure-Object -Sum).Sum
if (-not $totalPeTargets) { $totalPeTargets = 0 }
$totalProgressTargets = ($totalHostTargets * 2) + $totalPeTargets
$progressCounter = 0

function Update-CheckProgress {
    param([Parameter(Mandatory)][string]$CurrentLabel)

    $script:progressCounter++
    $percent = if ($totalProgressTargets -gt 0) { [Math]::Min(100, [Math]::Round(($script:progressCounter / $totalProgressTargets) * 100)) } else { 100 }
    Write-Progress -Activity 'Pruefe Erreichbarkeit (ESXi, iDRAC, Prism Element)' `
        -Status "$CurrentLabel  ($script:progressCounter / $totalProgressTargets)" `
        -PercentComplete $percent
}

foreach ($vc in $vcResults.Keys) {
    foreach ($h in $vcResults[$vc].Hosts) {
        Update-CheckProgress -CurrentLabel "[ESXi] $($h.HostFqdn)"
        $hostInfo = Test-TargetReachability -ComputerName $h.HostFqdn -SkipConnectivityCheck:$SkipConnectivityCheck

        $connectivityLog.Add([PSCustomObject]@{
            Zeitstempel   = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
            Kategorie     = 'ESXi'
            VCenter       = $vc
            Cluster       = $h.ClusterName
            Ziel          = $h.HostFqdn
            IPAdresse     = $hostInfo.IPAddress
            DnsAufgeloest = $hostInfo.DnsResolved
            PingOk        = $hostInfo.PingOk
        })

        $idracFqdn = "$($h.ShortName).$IdracDomainSuffix"
        Update-CheckProgress -CurrentLabel "[iDRAC] $idracFqdn"
        $idracInfo = Test-TargetReachability -ComputerName $idracFqdn -SkipConnectivityCheck:$SkipConnectivityCheck

        $connectivityLog.Add([PSCustomObject]@{
            Zeitstempel   = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
            Kategorie     = 'iDRAC'
            VCenter       = $vc
            Cluster       = $h.ClusterName
            Ziel          = $idracFqdn
            IPAdresse     = $idracInfo.IPAddress
            DnsAufgeloest = $idracInfo.DnsResolved
            PingOk        = $idracInfo.PingOk
        })

        $h | Add-Member -NotePropertyName HostInfo -NotePropertyValue $hostInfo
        $h | Add-Member -NotePropertyName IdracFqdn -NotePropertyValue $idracFqdn
        $h | Add-Member -NotePropertyName IdracInfo -NotePropertyValue $idracInfo

        if (-not $SkipConnectivityCheck) {
            $totalChecked += 2
            if (-not $hostInfo.DnsResolved) { $dnsFailCount++ }
            elseif (-not $hostInfo.PingOk) { $pingFailCount++ }
            if (-not $idracInfo.DnsResolved) { $dnsFailCount++ }
            elseif (-not $idracInfo.PingOk) { $pingFailCount++ }
        }
    }
}

foreach ($pc in $pcResults.Keys) {
    foreach ($cluster in $pcResults[$pc].Clusters) {
        Update-CheckProgress -CurrentLabel "[PE] $($cluster.Name)"
        $peInfo = Test-TargetReachability -ComputerName $cluster.Vip `
            -SkipConnectivityCheck:$SkipConnectivityCheck -SkipDnsResolution -KnownIPAddress $cluster.Vip

        $cluster | Add-Member -NotePropertyName PingInfo -NotePropertyValue $peInfo

        $connectivityLog.Add([PSCustomObject]@{
            Zeitstempel   = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
            Kategorie     = 'Prism Element'
            VCenter       = $pc
            Cluster       = $cluster.Name
            Ziel          = $cluster.Vip
            IPAdresse     = $peInfo.IPAddress
            DnsAufgeloest = $peInfo.DnsResolved
            PingOk        = $peInfo.PingOk
        })

        if (-not $SkipConnectivityCheck) {
            $totalChecked += 1
            if (-not $peInfo.PingOk) { $pingFailCount++ }
        }
    }
}

Write-Progress -Activity 'Pruefe Erreichbarkeit (ESXi, iDRAC, Prism Element)' -Completed

if (-not $SkipConnectivityCheck) {
    Write-Host ""
    Write-Host "Connectivity-Check abgeschlossen: $totalChecked Ziele geprüft, $dnsFailCount DNS-Fehler, $pingFailCount nicht erreichbar (Ping)." -ForegroundColor Yellow

    if ($LogPath) {
        $connectivityLog | Export-Csv -Path $LogPath -NoTypeInformation -Encoding UTF8 -Delimiter ';'
    }
}

$root = New-BookmarkFolder -Name 'Root'
$infraFolder = New-BookmarkFolder -Name 'Infrastruktur'
Add-BookmarkChild -Parent $root -Child $infraFolder | Out-Null

$applianceFolder = New-BookmarkFolder -Name 'vCenter-Appliance'
$vcenterFolder = New-BookmarkFolder -Name 'vCenter'
$prismcentralFolder = New-BookmarkFolder -Name 'PRISM'
foreach ($vc in $vcResults.Keys) {
    Add-BookmarkChild -Parent $vcenterFolder -Child (New-BookmarkLink -Name "vCenter: $vc" -Url $vcResults[$vc].VCenterUrl) | Out-Null
	$applianceurl = "https://$($vc):5480/login"
    Add-BookmarkChild -Parent $applianceFolder -Child (New-BookmarkLink -Name "VMware Appliance: $vc" -Url $applianceurl) | Out-Null
}
foreach ($pc in $pcResults.Keys) {
    Add-BookmarkChild -Parent $prismcentralFolder -Child (New-BookmarkLink -Name "Prism Central: $pc" -Url $pcResults[$pc].PrismCentralUrl) | Out-Null
}
Add-BookmarkChild -Parent $infraFolder -Child $vcenterFolder | Out-Null
Add-BookmarkChild -Parent $infraFolder -Child $prismcentralFolder | Out-Null
Add-BookmarkChild -Parent $infraFolder -Child $applianceFolder | Out-Null

$esxiFolder = New-BookmarkFolder -Name 'ESXi-Hosts'
foreach ($vc in $vcResults.Keys) {
    $vcSubfolder = New-BookmarkFolder -Name $vc

    $hostsByCluster = $vcResults[$vc].Hosts | Group-Object -Property ClusterName | Sort-Object Name
    foreach ($clusterGroup in $hostsByCluster) {
        $clusterFolder = New-BookmarkFolder -Name $clusterGroup.Name
        foreach ($h in ($clusterGroup.Group | Sort-Object HostFqdn)) {
            $url = "https://$($h.HostFqdn)/ui/"
            Add-BookmarkChild -Parent $clusterFolder -Child (New-BookmarkLink -Name $h.HostFqdn -Url $url) | Out-Null
        }
        Add-BookmarkChild -Parent $vcSubfolder -Child $clusterFolder | Out-Null
    }

    Add-BookmarkChild -Parent $esxiFolder -Child $vcSubfolder | Out-Null
}
Add-BookmarkChild -Parent $infraFolder -Child $esxiFolder | Out-Null

$idracFolder = New-BookmarkFolder -Name 'iDRAC'
foreach ($vc in $vcResults.Keys) {
    $vcSubfolder = New-BookmarkFolder -Name $vc

    $hostsByCluster = $vcResults[$vc].Hosts | Group-Object -Property ClusterName | Sort-Object Name
    foreach ($clusterGroup in $hostsByCluster) {
        $clusterFolder = New-BookmarkFolder -Name $clusterGroup.Name
        foreach ($h in ($clusterGroup.Group | Sort-Object HostFqdn)) {
            $url = "https://$($h.IdracFqdn)/"
            Add-BookmarkChild -Parent $clusterFolder -Child (New-BookmarkLink -Name $h.IdracFqdn -Url $url) | Out-Null
        }
        Add-BookmarkChild -Parent $vcSubfolder -Child $clusterFolder | Out-Null
    }

    Add-BookmarkChild -Parent $idracFolder -Child $vcSubfolder | Out-Null
}
Add-BookmarkChild -Parent $infraFolder -Child $idracFolder | Out-Null

$peFolder = New-BookmarkFolder -Name 'PRISM Element Cluster'
foreach ($pc in $pcResults.Keys) {
    $pcSubfolder = New-BookmarkFolder -Name $pc
    foreach ($cluster in ($pcResults[$pc].Clusters | Sort-Object Name)) {
        Add-BookmarkChild -Parent $pcSubfolder -Child (New-BookmarkLink -Name $cluster.Name -Url "https://$($cluster.Vip):9440/console/") | Out-Null
    }
    Add-BookmarkChild -Parent $peFolder -Child $pcSubfolder | Out-Null
}
Add-BookmarkChild -Parent $infraFolder -Child $peFolder | Out-Null

$sshTargets = [System.Collections.Generic.List[object]]::new()

if ($IncludeSshLinks -or $CreatePuttySessions) {
    foreach ($vc in $vcResults.Keys) {
        $sshTargets.Add([PSCustomObject]@{
            Category = 'vCenter'; Source = $vc; Cluster = 'Appliance'
            Name = $vc; Address = $vc; User = $SshUserVcenter
        })
        foreach ($h in $vcResults[$vc].Hosts) {
            $sshTargets.Add([PSCustomObject]@{
                Category = 'ESXi'; Source = $vc; Cluster = $h.ClusterName
                Name = $h.HostFqdn; Address = $h.HostFqdn; User = $SshUserEsxi
            })
            if ($IncludeIdracSsh) {
                $sshTargets.Add([PSCustomObject]@{
                    Category = 'iDRAC'; Source = $vc; Cluster = $h.ClusterName
                    Name = $h.IdracFqdn; Address = $h.IdracFqdn; User = $SshUserIdrac
                })
            }
        }
    }

    foreach ($pc in $pcResults.Keys) {
        foreach ($cvm in $pcResults[$pc].Cvms) {
            $sshTargets.Add([PSCustomObject]@{
                Category = 'CVM'; Source = $pc; Cluster = $cvm.ClusterName
                Name = "$($cvm.HostName)-CVM"; Address = $cvm.CvmIp; User = $SshUserCvm
            })
        }
    }
}

if ($IncludeSshLinks -and $sshTargets.Count -gt 0) {
    $sshFolder = New-BookmarkFolder -Name 'SSH'

    foreach ($categoryGroup in ($sshTargets | Group-Object -Property Category | Sort-Object Name)) {
        $categoryFolder = New-BookmarkFolder -Name $categoryGroup.Name

        foreach ($sourceGroup in ($categoryGroup.Group | Group-Object -Property Source | Sort-Object Name)) {
            $sourceFolder = New-BookmarkFolder -Name $sourceGroup.Name

            foreach ($clusterGroup in ($sourceGroup.Group | Group-Object -Property Cluster | Sort-Object Name)) {
                $clusterFolder = New-BookmarkFolder -Name $clusterGroup.Name
                foreach ($t in ($clusterGroup.Group | Sort-Object Name)) {
                    Add-BookmarkChild -Parent $clusterFolder -Child (New-BookmarkLink -Name $t.Name -Url (Get-SshUrl -Target $t)) | Out-Null
                }
                Add-BookmarkChild -Parent $sourceFolder -Child $clusterFolder | Out-Null
            }
            Add-BookmarkChild -Parent $categoryFolder -Child $sourceFolder | Out-Null
        }
        Add-BookmarkChild -Parent $sshFolder -Child $categoryFolder | Out-Null
    }
    Add-BookmarkChild -Parent $infraFolder -Child $sshFolder | Out-Null
}
elseif ($IncludeSshLinks) {
    Write-Warning 'Keine SSH-Ziele gefunden - Ordner "SSH" wird nicht angelegt.'
}

if ($CreateLauncher) {
    $launcherModel = New-LauncherModel -VcResults $vcResults -PcResults $pcResults `
        -SshUserEsxi $SshUserEsxi -SshUserIdrac $SshUserIdrac -SshUserCvm $SshUserCvm -SshUserVcenter $SshUserVcenter `
        -IncludeIdracSsh:$IncludeIdracSsh -LocationPattern $LocationPattern -LocationNames $LocationNames -LocationCodes $LocationCodes `
        -IncludeWinScp:$IncludeWinScp -WinScpProtocol $WinScpProtocol -WinScpProtocolNutanix $WinScpProtocolNutanix

    if ($LocationPattern -or $LocationCodes) {
        $esxiModels = @($launcherModel.Clusters | ForEach-Object { $_.Hosts } | Where-Object { $_.Fqdn })
        if ($LocationCodes -and -not $LocationPattern) {
            Write-Host "Standort-Codes: $($LocationCodes -join ', ') (gesucht als eigenes Wort oder vor den Endziffern in Host-Kurzname, Clustername, vCenter-Name)" -ForegroundColor Cyan
        }
        Write-Host 'Standorte im Launcher:' -ForegroundColor Cyan
        foreach ($loc in $launcherModel.Locations) {
            Write-Host ("  {0}: {1} Hosts" -f $loc, @($esxiModels | Where-Object { $_.Location -eq $loc }).Count)
        }
        $noLoc = @($esxiModels | Where-Object { -not $_.Location })
        if ($esxiModels.Count -gt 0 -and $noLoc.Count -eq $esxiModels.Count) {
            Write-Warning 'Es wurde für KEINEN Host ein Standort erkannt. Erkannt wird der Code als eigenes Wort oder direkt vor den Endziffern (z.B. "esx-hd-01", "esxhd01"); bei anderen Schemata -LocationPattern bzw. LOCATION_PATTERN mit einem passenden Regex verwenden.'
        }
        if ($noLoc.Count -gt 0) {
            $listed = ($noLoc | Select-Object -First 15 | ForEach-Object { $_.Short }) -join ', '
            $more = if ($noLoc.Count -gt 15) { " ... (+$($noLoc.Count - 15))" } else { '' }
            Write-Warning "$($noLoc.Count) Hosts ohne erkannten Standort (im Filter unter '(ohne Standort)'): $listed$more"
        }
    }
    else {
        Write-Host 'Hinweis: Kein Standort-Filter im Launcher (LocationCodes bzw. LocationPattern nicht gesetzt).' -ForegroundColor DarkYellow
    }

    if ($launcherModel.Clusters.Count -gt 0) {
        $LauncherPath = [System.IO.Path]::GetFullPath((Join-Path $outputDir $LauncherFileName))
        $launcherHtml = ConvertTo-InfraLauncherHtml -Model $launcherModel -Generated (Get-Date -Format 'yyyy-MM-dd HH:mm')
        Set-Content -Path $LauncherPath -Value $launcherHtml -Encoding UTF8

        $launcherLink = New-BookmarkLink -Name 'Infra-Launcher' -Url ([System.Uri]::new($LauncherPath).AbsoluteUri)
        $infraFolder.Children.Insert(0, $launcherLink)
    }
    else {
        Write-Warning 'Keine Hosts gefunden - der Infra-Launcher wird nicht erstellt.'
    }
}

if ($CreatePuttySessions -and $sshTargets.Count -gt 0) {
    Set-PuttySessions -Targets $sshTargets
}
elseif ($CreatePuttySessions) {
    Write-Warning 'Keine SSH-Ziele gefunden - es werden keine PuTTY-Sessions angelegt.'
}

if (-not $LauncherOnly) {
    $html = ConvertTo-NetscapeHtml -RootFolder $root
    Set-Content -Path $OutputPath -Value $html -Encoding UTF8
}

Write-Host ""
if (-not $LauncherOnly) {
    Write-Host "Bookmarks-Datei erstellt: $OutputPath" -ForegroundColor Green
}
if ($LogPath) {
    Write-Host "Connectivity-Log erstellt: $LogPath" -ForegroundColor Green
}
if ($LauncherPath) {
    Write-Host "Infra-Launcher erstellt: $LauncherPath" -ForegroundColor Green
}

if (-not $SkipEmail -and $MailTo -and $MailTo.Count -gt 0) {
    if (-not $SmtpServer -or -not $MailFrom) {
        Write-Warning "Mail-Versand übersprungen: -SmtpServer und/oder -MailFrom sind nicht konfiguriert (siehe Parameter-Block)."
    }
    else {
        $defaultSubject = if ($LauncherOnly) { "Infra-Launcher erstellt: $RunTimestamp" } else { "Infra-Launcher: Bookmarks erstellt $RunTimestamp" }
        $subject = if ($MailSubject) { $MailSubject } else { $defaultSubject }
        $mailArgs = @{
            SmtpServer    = $SmtpServer
            MailFrom      = $MailFrom
            MailTo        = $MailTo
            Subject       = $subject
        }
        if (-not $LauncherOnly) { $mailArgs['BookmarksPath'] = $OutputPath }
        if ($LogPath) { $mailArgs['LogPath'] = $LogPath }
        if ($LauncherPath) { $mailArgs['LauncherPath'] = $LauncherPath }
        Send-BookmarksNotificationMail @mailArgs
    }
}

#endregion
