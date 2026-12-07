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

function Invoke-UpgradeWizard {
    Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
    $process = Start-Process $Setup -ArgumentList "/D=$other" -PassThru
    $desktop = [System.Windows.Automation.AutomationElement]::RootElement
    $filter = [System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $process.Id)
    $upgraded = $false
    $deadline = [datetime]::UtcNow.AddSeconds(90)
    $labels = @()
    try {
        while (-not $process.HasExited -and [datetime]::UtcNow -lt $deadline) {
            Start-Sleep -Milliseconds 200
            foreach ($window in $desktop.FindAll([System.Windows.Automation.TreeScope]::Children, $filter)) {
                $items = @($window.FindAll([System.Windows.Automation.TreeScope]::Descendants,
                    [System.Windows.Automation.Condition]::TrueCondition) | Where-Object { -not $_.Current.IsOffscreen })
                $labels = @($items | ForEach-Object { $_.Current.Name })
                $buttons = @($items | Where-Object { $_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button })
                $button = $null
                if (-not $upgraded -and $labels -contains $target) {
                    $button = $buttons | Where-Object { $_.Current.Name -match '^(Upgrade$|升级)' } | Select-Object -First 1
                    if (-not $button -or ($items | Where-Object { $_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Edit })) {
                        throw 'Upgrade location was editable or upgrade action was missing.'
                    }
                    $upgraded = $true
                } elseif ($upgraded) {
                    $button = $buttons | Where-Object { $_.Current.Name -match '^(Finish$|完成)' } | Select-Object -First 1
                    if ($button) {
                        foreach ($box in ($items | Where-Object { $_.Current.ControlType -eq [System.Windows.Automation.ControlType]::CheckBox })) {
                            $toggle = $box.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern)
                            if ($toggle.Current.ToggleState -eq [System.Windows.Automation.ToggleState]::On) { $toggle.Toggle() }
                        }
                    }
                } elseif ($items | Where-Object { $_.Current.ControlType -eq [System.Windows.Automation.ControlType]::ComboBox }) {
                    $button = $buttons | Where-Object { $_.Current.Name -match '^(OK$|确定)' } | Select-Object -First 1
                }
                if ($button -and $button.Current.IsEnabled) {
                    $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
                    break
                }
            }
        }
        if (-not $upgraded -or -not $process.HasExited -or $process.ExitCode -ne 0) {
            throw "Upgrade wizard did not finish. Visible controls: $($labels -join ', ')"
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
