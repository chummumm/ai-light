param([Parameter(Mandatory)][string]$Setup)
$ErrorActionPreference = 'Stop'
$registration = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AI Light'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
if ((Test-Path -LiteralPath $registration) -or (Get-ItemProperty $runKey -Name AILightRust -ErrorAction SilentlyContinue)) {
    throw 'Run with a disposable user without an AI Light installation.'
}
$root = Join-Path ([IO.Path]::GetTempPath()) ('AILight-' + [guid]::NewGuid())
$target = Join-Path $root '程序 Files'
$other = Join-Path $root 'Other'
[IO.Directory]::CreateDirectory($root) | Out-Null
$priorName = 'AI-Light-0.3.7-windows-x64-setup.exe'
$prior = Join-Path $root $priorName
Invoke-WebRequest "https://github.com/chummumm/ai-light/releases/download/v0.3.7/$priorName" -OutFile $prior
if ((Get-FileHash $prior).Hash -ne '9c5c6920dc70fc33c125b74cfdd99e76a8e23a7bb36b701e4cede2c8bc94907d') {
    throw 'Published baseline checksum mismatch.'
}

function Run-Installer([string]$file, [string]$arguments) {
    $process = Start-Process $file -ArgumentList $arguments -PassThru
    if (-not $process.WaitForExit(90000)) { $process.Kill($true); throw "Installer timed out: $file" }
    $process.ExitCode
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

if ((Run-Installer $prior "/S /D=$target") -ne 0) { throw 'Published baseline install failed.' }
$old = Get-ItemProperty -LiteralPath $registration
if ($old.DisplayVersion -ne '0.3.7' -or $old.InstallLocation.Trim('"') -ne $target) { throw 'Baseline path/version mismatch.' }
$marker = Join-Path $target 'user-file.txt'
[IO.File]::WriteAllText($marker, 'keep')
$startup = '"' + (Join-Path $target $old.MainBinaryName) + '" --background'
if (-not (Test-Path -LiteralPath $runKey)) { New-Item -Path $runKey -Force | Out-Null }
Set-ItemProperty -LiteralPath $runKey -Name AILightRust -Value $startup
Invoke-UpgradeWizard
$installed = Get-ItemProperty -LiteralPath $registration
if ($installed.DisplayVersion -eq '0.3.7' -or $installed.InstallLocation.Trim('"') -ne $target -or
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
[IO.File]::Delete($prior)
[IO.File]::Delete($marker)
[IO.Directory]::Delete($target)
[IO.Directory]::Delete($other)
[IO.Directory]::Delete($root)
Write-Host 'Published install, interactive in-place upgrade and registered uninstall passed.'
