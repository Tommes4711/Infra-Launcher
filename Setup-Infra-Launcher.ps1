<#
.SYNOPSIS
    Richtet einen Rechner für den Infra-Launcher ein (SSH-/SCP-Buttons ohne Rückfrage).

.DESCRIPTION
    Ersetzt den manuellen Import von ssh-putty.reg und chrome-ssh-autolaunch.reg:
      - ssh://   -> PuTTY (Handler im Benutzerprofil, HKCU)
      - sftp://, scp:// -> WinSCP (Handler im Benutzerprofil, HKCU; ein vorhandener WinSCP-Eintrag bleibt unberührt)
      - Chrome-Richtlinie AutoLaunchProtocolsFromOrigins für ssh, sftp, scp (HKLM, benötigt Administrator;
        bestehende Einträge bleiben erhalten). Ohne Administratorrechte fragt das Skript per UAC nach.
    Danach Chrome komplett beenden und neu starten; Prüfung unter chrome://policy.

.PARAMETER PuttyPath
    Pfad zu putty.exe. Ohne Angabe wird in den Programmordnern und im PATH gesucht.

.PARAMETER WinScpPath
    Pfad zu WinSCP.exe. Ohne Angabe wird in den Programmordnern und im PATH gesucht.

.PARAMETER SkipPutty
    Kein ssh://-Handler.

.PARAMETER SkipWinScp
    Keine sftp://- und scp://-Handler.

.PARAMETER SkipChromePolicy
    Keine Chrome-Richtlinie.

.PARAMETER Force
    Überschreibt auch einen bereits vorhandenen, nicht von diesem Skript angelegten sftp-/scp-Handler.

.PARAMETER Remove
    Entfernt Handler und Richtlinieneinträge wieder, die dieses Skript angelegt hat.

.PARAMETER ChromePolicyOnly
    Nur die Chrome-Richtlinie (interner Aufruf für die Administrator-Rückfrage).

.EXAMPLE
    .\Setup-Infra-Launcher.ps1

.EXAMPLE
    .\Setup-Infra-Launcher.ps1 -PuttyPath 'D:\Tools\putty.exe' -SkipChromePolicy

.EXAMPLE
    .\Setup-Infra-Launcher.ps1 -Remove
#>

[CmdletBinding()]
param(
    [string]$PuttyPath,
    [string]$WinScpPath,
    [switch]$SkipPutty,
    [switch]$SkipWinScp,
    [switch]$SkipChromePolicy,
    [switch]$Force,
    [switch]$Remove,
    [switch]$ChromePolicyOnly
)

$ErrorActionPreference = 'Stop'
$policyKey = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
$policyValue = 'AutoLaunchProtocolsFromOrigins'
$protocols = @('ssh', 'sftp', 'scp')

function Find-Executable {
    param([string]$Explicit, [string]$FileName, [string[]]$Folders)

    if ($Explicit) {
        if (Test-Path -LiteralPath $Explicit -PathType Leaf) { return (Resolve-Path -LiteralPath $Explicit).Path }
        throw "Datei nicht gefunden: $Explicit"
    }
    foreach ($folder in $Folders) {
        if (-not $folder) { continue }
        $candidate = Join-Path $folder $FileName
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    $cmd = Get-Command $FileName -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}

function Test-IsAdministrator {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Update-AutoLaunchJson {
    param([string]$Json, [string[]]$Protocol, [switch]$Remove)

    $entries = New-Object System.Collections.Generic.List[object]
    if ($Json) {
        foreach ($e in @($Json | ConvertFrom-Json)) { $entries.Add($e) }
    }
    foreach ($p in $Protocol) {
        $existing = @($entries | Where-Object { $_.protocol -eq $p -and @($_.allowed_origins) -contains '*' })
        if ($Remove) {
            foreach ($e in $existing) { [void]$entries.Remove($e) }
        }
        elseif ($existing.Count -eq 0) {
            $entries.Add([PSCustomObject]@{ allowed_origins = @('*'); protocol = $p })
        }
    }
    if ($entries.Count -eq 0) { return $null }
    return (ConvertTo-Json -InputObject @($entries.ToArray()) -Depth 5 -Compress)
}

function Set-ChromePolicy {
    param([switch]$Remove)

    $current = $null
    if (Test-Path $policyKey) {
        $current = (Get-ItemProperty -Path $policyKey -Name $policyValue -ErrorAction SilentlyContinue).$policyValue
    }
    $json = Update-AutoLaunchJson -Json $current -Protocol $protocols -Remove:$Remove

    if ($Remove) {
        if (-not $json) {
            if (Test-Path $policyKey) { Remove-ItemProperty -Path $policyKey -Name $policyValue -ErrorAction SilentlyContinue }
        }
        else { Set-ItemProperty -Path $policyKey -Name $policyValue -Value $json }
        Write-Host 'Chrome-Richtlinie: ssh, sftp, scp entfernt.' -ForegroundColor Green
    }
    else {
        if (-not (Test-Path $policyKey)) { New-Item -Path $policyKey -Force | Out-Null }
        Set-ItemProperty -Path $policyKey -Name $policyValue -Value $json -Type String
        Write-Host 'Chrome-Richtlinie gesetzt: ssh, sftp, scp (Chrome komplett neu starten, Prüfung: chrome://policy).' -ForegroundColor Green
    }
}

function Set-UrlHandler {
    param([string]$Protocol, [string]$Description, [string]$Command)

    $key = "HKCU:\Software\Classes\$Protocol"
    New-Item -Path $key -Value $Description -Force | Out-Null
    New-ItemProperty -Path $key -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
    New-Item -Path "$key\shell\open\command" -Value $Command -Force | Out-Null
}

function Remove-UrlHandler {
    param([string]$Protocol, [string]$ExeName)

    $key = "HKCU:\Software\Classes\$Protocol"
    $cmdKey = "$key\shell\open\command"
    if (-not (Test-Path $cmdKey)) { return }
    $command = (Get-Item -Path $cmdKey).GetValue('')
    if ($command -like "*$ExeName*") {
        Remove-Item -Path $key -Recurse -Force
        Write-Host "${Protocol}://-Handler entfernt." -ForegroundColor Green
    }
    else {
        Write-Warning "${Protocol}://-Handler stammt nicht von diesem Skript und bleibt bestehen."
    }
}

if ($ChromePolicyOnly) {
    Set-ChromePolicy -Remove:$Remove
    return
}

if (-not $SkipPutty) {
    if ($Remove) { Remove-UrlHandler -Protocol 'ssh' -ExeName 'putty.exe' }
    else {
        $putty = Find-Executable -Explicit $PuttyPath -FileName 'putty.exe' -Folders @(
            (Join-Path $env:ProgramFiles 'PuTTY'), (Join-Path ${env:ProgramFiles(x86)} 'PuTTY'), (Join-Path $env:LOCALAPPDATA 'Programs\PuTTY'))
        if (-not $putty) {
            Write-Warning 'putty.exe nicht gefunden: ssh://-Handler übersprungen (Pfad mit -PuttyPath angeben).'
        }
        else {
            $template = @'
powershell.exe -NoProfile -WindowStyle Hidden -Command "$u=[uri]'%1'; & '{PUTTY}' -ssh ($u.UserInfo+'@'+$u.Host).TrimStart('@')"
'@
            Set-UrlHandler -Protocol 'ssh' -Description 'URL:SSH Protocol' -Command $template.Trim().Replace('{PUTTY}', $putty)
            Write-Host "ssh://  -> PuTTY ($putty)" -ForegroundColor Green
        }
    }
}

if (-not $SkipWinScp) {
    if ($Remove) {
        Remove-UrlHandler -Protocol 'sftp' -ExeName 'WinSCP.exe'
        Remove-UrlHandler -Protocol 'scp' -ExeName 'WinSCP.exe'
    }
    else {
        $winscp = Find-Executable -Explicit $WinScpPath -FileName 'WinSCP.exe' -Folders @(
            (Join-Path ${env:ProgramFiles(x86)} 'WinSCP'), (Join-Path $env:ProgramFiles 'WinSCP'), (Join-Path $env:LOCALAPPDATA 'Programs\WinSCP'))
        if (-not $winscp) {
            Write-Warning 'WinSCP.exe nicht gefunden: sftp://- und scp://-Handler übersprungen (Pfad mit -WinScpPath angeben).'
        }
        else {
            foreach ($p in 'sftp', 'scp') {
                $own = Test-Path "HKCU:\Software\Classes\$p"
                $foreign = (-not $own) -and (Test-Path "Registry::HKEY_CLASSES_ROOT\$p")
                if ($foreign -and -not $Force) {
                    Write-Host "${p}://  bereits registriert (z.B. durch WinSCP), unverändert. Mit -Force überschreiben." -ForegroundColor Yellow
                    continue
                }
                Set-UrlHandler -Protocol $p -Description "URL:$($p.ToUpper()) Protocol" -Command ('"{0}" "%1"' -f $winscp)
                Write-Host "${p}://  -> WinSCP ($winscp)" -ForegroundColor Green
            }
        }
    }
}

if (-not $SkipChromePolicy) {
    if (Test-IsAdministrator) { Set-ChromePolicy -Remove:$Remove }
    else {
        Write-Host 'Chrome-Richtlinie benötigt Administratorrechte, UAC-Abfrage folgt ...' -ForegroundColor Cyan
        $argList = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -ChromePolicyOnly' -f $PSCommandPath
        if ($Remove) { $argList += ' -Remove' }
        try { Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs -Wait }
        catch { Write-Warning 'Chrome-Richtlinie nicht gesetzt (UAC abgebrochen). Als Administrator erneut starten oder -SkipChromePolicy verwenden.' }
    }
}

if (-not $Remove) {
    foreach ($p in $protocols) {
        $choice = Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\$p\UserChoice" -ErrorAction SilentlyContinue
        if ($choice -and $choice.ProgId) {
            Write-Host ("Windows-Standard-App für {0}: {1}" -f $p, $choice.ProgId) -ForegroundColor DarkGray
        }
    }
}
