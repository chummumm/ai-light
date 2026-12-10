param([Parameter(Mandatory)][string]$Setup, [string]$LegacyBaseline)
$ErrorActionPreference = 'Stop'
if ($LegacyBaseline) {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'The per-user fixture requires a standard user.'
    }
    # Windows shell folders can expand the runner's inherited USERPROFILE.
    # Read the profile assigned to the process token by -LoadUserProfile.
    $profileKey = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$($identity.User.Value)"
    $env:USERPROFILE = Get-ItemPropertyValue -LiteralPath $profileKey -Name ProfileImagePath
    $env:LOCALAPPDATA = Join-Path $env:USERPROFILE 'AppData\Local'
    $env:APPDATA = Join-Path $env:USERPROFILE 'AppData\Roaming'
    $env:TEMP = Join-Path $env:LOCALAPPDATA 'Temp'
    $env:TMP = $env:TEMP
    $env:TMPDIR = $env:TEMP
    [IO.Directory]::CreateDirectory($env:TEMP) | Out-Null
}
$registration = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AI Light'
$userRegistration = $registration.Replace('HKLM:', 'HKCU:')
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
if ((Test-Path -LiteralPath $registration) -or (Test-Path -LiteralPath $userRegistration) -or
    (Get-ItemProperty $runKey -Name AILightRust -ErrorAction SilentlyContinue)) {
    throw 'Run with a disposable user without an AI Light installation.'
}
$expectedVersion = '0.3.10'
$root = Join-Path ([IO.Path]::GetTempPath()) ('AILight-' + [guid]::NewGuid())
$target = Join-Path $root '程序 Files'
$other = Join-Path $root 'Other'
[IO.Directory]::CreateDirectory($root) | Out-Null

function Run-Installer([string]$file, [string]$arguments) {
    $process = Start-Process $file -ArgumentList $arguments -PassThru
    if (-not $process.WaitForExit(90000)) { $process.Kill($true); throw "Installer timed out: $file" }
    $process.ExitCode
}

function Remove-TestInstallation([string]$key) {
    $record = Get-ItemProperty -LiteralPath $key
    $uninstaller = $record.UninstallString.Trim('"')
    if ((Run-Installer $uninstaller '/S') -ne 0) { throw 'Registered uninstall failed.' }
    $deadline = [datetime]::UtcNow.AddSeconds(45)
    while (((Test-Path -LiteralPath $key) -or (Test-Path -LiteralPath $uninstaller)) -and
           [datetime]::UtcNow -lt $deadline) {
        Start-Sleep -Milliseconds 200
    }
    if ((Test-Path -LiteralPath $key) -or (Test-Path -LiteralPath $uninstaller)) {
        $registered = Test-Path -LiteralPath $key
        $binaryPresent = Test-Path -LiteralPath (Join-Path (Split-Path -Parent $uninstaller) $record.MainBinaryName)
        $uninstallerPresent = Test-Path -LiteralPath $uninstaller
        $diagnosticCode = 'unavailable'
        if ($uninstallerPresent) {
            $workerCopy = Join-Path $root 'diagnose-uninstall.exe'
            Copy-Item -LiteralPath $uninstaller -Destination $workerCopy
            try {
                $diagnosticCode = Run-Installer $workerCopy ("/S _?=" + (Split-Path -Parent $uninstaller))
            } finally {
                Remove-Item -LiteralPath $workerCopy -Force
            }
        }
        throw "Registered uninstall did not finish. Key=$key Registration=$registered Binary=$binaryPresent Uninstaller=$uninstallerPresent WorkerExit=$diagnosticCode"
    }
}

if ($LegacyBaseline) {
    try {
        if ((Run-Installer $LegacyBaseline "/S /D=$target") -ne 0) { throw 'Published per-user install failed.' }
        Write-Host 'Published per-user installation verified.'
        try {
            if ((Run-Installer $Setup "/S /D=$other") -ne 0) { throw 'Per-user update failed.' }
            $legacy = Get-ItemProperty -LiteralPath $userRegistration
            if ($legacy.DisplayVersion -ne $expectedVersion -or $legacy.InstallLocation.Trim('"') -ne $target -or
                (Test-Path -LiteralPath $registration) -or (Test-Path -LiteralPath $other)) {
                throw 'Per-user update changed the scope or directory.'
            }
        } finally {
            Remove-TestInstallation $userRegistration
        }
        Write-Host 'Published per-user upgrade and uninstall verified.'
        exit 0
    } catch {
        Write-Error -ErrorAction Continue $_
        exit 1
    } finally {
        Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Continue
    }
}

. (Join-Path $PSScriptRoot 'installer-dialog.ps1')

function Invoke-UpgradeWizard {
    $process = Start-Process $setup -ArgumentList "/D=$other" -PassThru
    $clicked = $false
    $advanced = $false
    $finished = $false
    $deadline = [datetime]::UtcNow.AddSeconds(100)
    $previous = ''
    try {
        while (-not $process.HasExited -and [datetime]::UtcNow -lt $deadline) {
            $controls = @(Get-InstallerControls $process.Id)
            $buttons = @($controls | Where-Object { $_.ClassName -like '*Button' })
            $labels = ($controls | Where-Object Text | ForEach-Object { $_.Text }) -join ' | '
            if ($labels -and $labels -ne $previous) {
                Write-Host ('Wizard: ' + $labels.Substring(0, [Math]::Min(700, $labels.Length)))
                $previous = $labels
            }
            if (-not $clicked) {
                $action = $buttons | Where-Object { $_.Text.Replace('&','') -match '^(Upgrade$|升级)' } | Select-Object -First 1
                if ($action -and $labels.IndexOf($target, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    if ($controls | Where-Object Editable) { throw 'The existing location is editable.' }
                    $clicked = [InstallerDialog]::Click($action.Handle)
                }
            } elseif (-not $finished) {
                $action = $buttons | Where-Object { $_.Text.Replace('&','') -match '^(Finish$|完成)' } | Select-Object -First 1
                if ($action) {
                    foreach ($box in ($controls | Where-Object CheckBox)) { [InstallerDialog]::Uncheck($box.Handle) }
                    $finished = [InstallerDialog]::Click($action.Handle)
                } elseif (-not $advanced -and $labels -match 'Installation Complete|安装完成|安装完毕|安装已完成') {
                    $next = $buttons | Where-Object { $_.Text.Replace('&','') -match '^(Next|下一步)' } | Select-Object -First 1
                    if ($next) { $advanced = [InstallerDialog]::Click($next.Handle) }
                }
            }
            Start-Sleep -Milliseconds 350
        }
        if (-not $clicked -or -not $process.HasExited -or $process.ExitCode -ne 0) {
            throw "Upgrade wizard did not finish. Update clicked: $clicked. Finish clicked: $finished. Last page: $previous"
        }
    } finally {
        if (-not $process.HasExited) { $process.Kill($true) }
    }
}

$defaultTarget = Join-Path $env:ProgramFiles 'AI Light'
if ((Run-Installer $Setup '/S') -ne 0) { throw 'Default machine install failed.' }
try {
    $default = Get-ItemProperty -LiteralPath $registration
    if ($default.InstallLocation.Trim('"') -ne $defaultTarget -or
        -not (Test-Path -LiteralPath (Join-Path $defaultTarget $default.MainBinaryName)) -or
        (Test-Path -LiteralPath $userRegistration)) { throw 'Incorrect default path or installation scope.' }
    Write-Host 'Default machine installation verified.'
} finally {
    Remove-TestInstallation $registration
}

[IO.Directory]::CreateDirectory($target) | Out-Null
if ((Run-Installer $Setup "/S /D=$target") -ne 0) { throw 'Custom machine install failed.' }
$old = Get-ItemProperty -LiteralPath $registration
if ($old.DisplayVersion -ne $expectedVersion -or $old.InstallLocation.Trim('"') -ne $target) { throw 'Custom machine path/version mismatch.' }
# There is no prior machine-scope release. Exercise its upgrade wizard using
# the new installer and a lower version in the otherwise real registration.
Set-ItemProperty -LiteralPath $registration -Name DisplayVersion -Value '0.3.9'
$marker = Join-Path $target 'user-file.txt'
[IO.File]::WriteAllText($marker, 'keep')
$startup = '"' + (Join-Path $target $old.MainBinaryName) + '" --background'
if (-not (Test-Path -LiteralPath $runKey)) { New-Item -Path $runKey -Force | Out-Null }
Set-ItemProperty -LiteralPath $runKey -Name AILightRust -Value $startup
Invoke-UpgradeWizard
$installed = Get-ItemProperty -LiteralPath $registration
if ($installed.DisplayVersion -ne $expectedVersion -or $installed.InstallLocation.Trim('"') -ne $target -or
    $installed.UninstallString -ne $old.UninstallString -or (Test-Path -LiteralPath $other) -or
    (Get-ItemPropertyValue $runKey AILightRust) -ne $startup) { throw 'Upgrade changed the installation identity or preferences.' }

$uninstaller = $installed.UninstallString.Trim('"')
if ((Split-Path -Parent $uninstaller) -ne $target) { throw 'Windows registered the wrong uninstaller.' }
[IO.Directory]::CreateDirectory($other) | Out-Null
$copy = Join-Path $other 'uninstall.exe'
[IO.File]::Copy($uninstaller, $copy)
if ((Run-Installer $copy "/S _?=$other") -eq 0 -or -not (Test-Path -LiteralPath $registration)) {
    throw 'An uninstaller in another directory could remove this installation.'
}
if ((Run-Installer $uninstaller '/S') -ne 0) { throw 'Registered uninstall failed.' }
$deadline = [datetime]::UtcNow.AddSeconds(45)
while (((Test-Path -LiteralPath $registration) -or (Test-Path -LiteralPath $uninstaller) -or
        (Get-ItemProperty $runKey -Name AILightRust -ErrorAction SilentlyContinue)) -and [datetime]::UtcNow -lt $deadline) {
    Start-Sleep -Milliseconds 200
}
if ((Test-Path -LiteralPath $registration) -or (Test-Path -LiteralPath (Join-Path $target $installed.MainBinaryName)) -or
    (Get-ItemProperty $runKey -Name AILightRust -ErrorAction SilentlyContinue) -or -not (Test-Path -LiteralPath $marker)) {
    throw 'Uninstall did not remove the installed copy and preserve the user file.'
}
[IO.File]::Delete($copy)
[IO.File]::Delete($marker)
[IO.Directory]::Delete($target)
[IO.Directory]::Delete($other)
[IO.Directory]::Delete($root)

# Exercise the old per-user branch with a real non-administrator token.
$fixtureRoot = Join-Path $env:ProgramData ('AILight-Test-' + [guid]::NewGuid())
[IO.Directory]::CreateDirectory($fixtureRoot) | Out-Null
$user = 'ailight-' + [guid]::NewGuid().ToString('N').Substring(0, 10)
$password = ConvertTo-SecureString ('T1a!' + [guid]::NewGuid().ToString('N')) -AsPlainText -Force
$account = $null
try {
    $account = New-LocalUser -Name $user -Password $password
    Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $account
    & icacls.exe $fixtureRoot /grant '*S-1-5-32-545:(OI)(CI)RX' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not grant read access to the test fixture.' }
    $priorName = 'AI-Light-0.3.9-windows-x64-setup.exe'
    $prior = Join-Path $fixtureRoot $priorName
    Invoke-WebRequest "https://github.com/chummumm/ai-light/releases/download/v0.3.9/$priorName" -OutFile $prior
    if ((Get-FileHash $prior).Hash -ne '09e8660863c5ee05ffb6c602f776eb932e7eb41efe59d4b73c1161a35ee80c31') {
        throw 'Published baseline checksum mismatch.'
    }
    $worker = Join-Path $fixtureRoot 'test-installer.ps1'
    $candidate = Join-Path $fixtureRoot 'candidate.exe'
    Copy-Item -LiteralPath $PSCommandPath -Destination $worker
    Copy-Item -LiteralPath $Setup -Destination $candidate
    $credential = [pscredential]::new("$env:COMPUTERNAME\$user", $password)
    $arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$worker`" -Setup `"$candidate`" -LegacyBaseline `"$prior`""
    $stdout = Join-Path $fixtureRoot 'legacy-stdout.log'
    $stderr = Join-Path $fixtureRoot 'legacy-stderr.log'
    $process = Start-Process (Get-Process -Id $PID).Path -ArgumentList $arguments -WorkingDirectory $fixtureRoot -Credential $credential -LoadUserProfile -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    if (-not $process.WaitForExit(180000)) { $process.Kill($true); throw 'Per-user installer test timed out.' }
    Get-Content -LiteralPath $stdout, $stderr | Write-Host
    if ($process.ExitCode -ne 0) { throw "Per-user installer test failed with exit code $($process.ExitCode)." }
} finally {
    if ($account) { Remove-LocalUser -InputObject $account }
    Remove-Item -LiteralPath $fixtureRoot -Recurse -Force
}
Write-Host 'Default Program Files, custom machine install, interactive in-place upgrade, uninstall and published per-user upgrade passed.'
