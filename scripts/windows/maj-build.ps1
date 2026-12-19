# Met a jour le depot TFStudio sur une branche donnee et compile un executable
# release Windows x64, sans installeur (commande "Build a release executable"
# du README).
#
# Usage normal, depuis PowerShell ouvert dans le dossier local du depot :
#   scripts\windows\maj-build.bat <nom-de-branche>
# (le .bat appelle ce script avec -Destination = racine du depot).
#
# Appele seul, sans -Destination, il clone le depot dans %USERPROFILE%\TFStudio
# (ou propose un autre dossier si celui-ci existe deja sans etre un depot Git).
#
# Prerequis (le script propose de les installer avec WinGet s'ils manquent) :
# Git, Node.js 24 (>= 24.15) avec npm, Rust x64 MSVC via rustup,
# Visual Studio C++ Build Tools avec un SDK Windows, Microsoft Edge WebView2.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Branch,
    [string]$Destination = (Join-Path $HOME 'TFStudio'),
    [string]$Repo = 'https://github.com/hervyadrien/TFStudio.git',
    [switch]$NonInteractive
)
$ErrorActionPreference = 'Stop'
$Destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)

function Step([string]$Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Run([string]$Label, [scriptblock]$Command) {
    & $Command
    if ($LASTEXITCODE -ne 0) { throw "Echec de l'etape '$Label' (code $LASTEXITCODE)." }
}
function Add-ToolPath([string]$Location) {
    $item = Get-Item -LiteralPath $Location.Trim('"')
    $folder = if ($item.PSIsContainer) { $item.FullName } else { $item.DirectoryName }
    $env:Path = "$folder;$env:Path"
}
function Refresh-Path {
    $env:Path = "$env:Path;$([Environment]::GetEnvironmentVariable('Path','Machine'));$([Environment]::GetEnvironmentVariable('Path','User'))"
}
function Ensure-Tool($Label, $Probe, $Package, [string[]]$Extra = @()) {
    while (!(& $Probe)) {
        if ($NonInteractive -or [Console]::IsInputRedirected) { throw "$Label est introuvable. Installez-le ou ajoutez-le au PATH." }
        $choice = Read-Host "$Label est introuvable. [D] Installer avec WinGet, [P] indiquer son chemin, [Q] quitter"
        switch ($choice) {
            'P' { Add-ToolPath (Read-Host "Chemin de l'executable ou de son dossier") }
            'D' {
                if (!(Get-Command winget.exe -ErrorAction SilentlyContinue)) { Write-Host "WinGet est absent : installez 'App Installer' depuis le Microsoft Store, ou choisissez P."; continue }
                & winget.exe install --id $Package --exact --accept-source-agreements --accept-package-agreements @Extra
                if ($LASTEXITCODE -ne 0) { throw "L'installation de $Package a echoue (code $LASTEXITCODE)." }
                Refresh-Path
            }
            'Q' { throw 'Compilation annulee.' }
        }
    }
}
function Find-VsDevCmd {
    if ($env:VSINSTALLDIR) {
        $dev = Join-Path $env:VSINSTALLDIR 'Common7\Tools\VsDevCmd.bat'
        if (Test-Path -LiteralPath $dev) { return $dev }
    }
    $dev = Get-Command VsDevCmd.bat -ErrorAction SilentlyContinue
    if ($dev) { return $dev.Source }
    $locator = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path -LiteralPath $locator) {
        & $locator -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -find 'Common7\Tools\VsDevCmd.bat' | Select-Object -First 1
    }
}

# 1. Git
Step 'Verification de Git'
Ensure-Tool 'Git' { Get-Command git.exe -ErrorAction SilentlyContinue } 'Git.Git'

# 2. Depot : clone ou mise a jour sur la branche demandee
# Un dossier existant qui n'est pas un depot Git n'est jamais modifie : s'il est
# vide on clone dedans, sinon on propose un autre dossier.
function Test-Clonable([string]$Path) {
    if (!(Test-Path -LiteralPath $Path)) { return $true }
    $item = Get-Item -LiteralPath $Path
    return $item.PSIsContainer -and !(Get-ChildItem -LiteralPath $Path -Force | Select-Object -First 1)
}
function Test-GitRepo([string]$Path) { return Test-Path -LiteralPath (Join-Path $Path '.git') }
while (!(Test-Clonable $Destination) -and !(Test-GitRepo $Destination)) {
    $suggestion = "$Destination-git"; $n = 2
    while (!(Test-Clonable $suggestion) -and !(Test-GitRepo $suggestion)) { $suggestion = "$Destination-git$n"; $n++ }
    Write-Host "$Destination existe deja et n'est pas un depot Git : son contenu ne sera pas touche." -ForegroundColor Yellow
    if ($NonInteractive -or [Console]::IsInputRedirected) { throw "Relancez avec -Destination '$suggestion' (ou un autre dossier vide)." }
    $answer = Read-Host "Dossier a utiliser a la place [Entree = $suggestion, Q = quitter]"
    if ($answer -match '^[qQ]$') { throw 'Compilation annulee.' }
    $Destination = if ($answer) { $answer.Trim('"') } else { $suggestion }
}
if (Test-Clonable $Destination) {
    Step "Clonage de $Repo (branche $Branch) dans $Destination"
    Run 'git clone' { git clone --branch $Branch $Repo $Destination }
} else {
    Step "Mise a jour de $Destination sur la branche $Branch"
    # Seuls les fichiers suivis comptent : les fichiers non suivis ne bloquent pas un checkout.
    $dirty = git -C $Destination status --porcelain --untracked-files=no
    if ($dirty) { throw "Le depot $Destination contient des modifications locales non commitees. Enregistrez-les ou annulez-les, puis relancez le script." }
    Run 'git fetch' { git -C $Destination fetch origin $Branch }
    Run 'git checkout' { git -C $Destination checkout -B $Branch "origin/$Branch" }
}
Set-Location -LiteralPath $Destination
Write-Host ("Commit : " + (git log --oneline -1))

# 3. Outils de compilation
Step 'Verification de Node.js, Rust et Visual Studio Build Tools'
Ensure-Tool 'Node.js avec npm (24.15 ou plus recent)' {
    if ((Get-Command node.exe -ErrorAction SilentlyContinue) -and (Get-Command npm.cmd -ErrorAction SilentlyContinue)) {
        & node.exe (Join-Path $Destination 'tools/check-build-node.cjs')
        return $LASTEXITCODE -eq 0
    }
} 'OpenJS.NodeJS.LTS'
Ensure-Tool 'Rust avec Cargo (x64 MSVC)' {
    if ((Get-Command rustc.exe -ErrorAction SilentlyContinue) -and (Get-Command cargo.exe -ErrorAction SilentlyContinue)) {
        return [bool](& rustc.exe -vV | Select-String '^host: x86_64-pc-windows-msvc$')
    }
} 'Rustlang.Rustup'
Ensure-Tool 'Visual Studio C++ Build Tools avec le SDK Windows (VsDevCmd.bat)' { Find-VsDevCmd } 'Microsoft.VisualStudio.2022.BuildTools' @('--override', '--passive --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended')
Push-Location -LiteralPath (Split-Path -Parent (Find-VsDevCmd))
try {
    $vars = & cmd.exe /d /c 'call .\VsDevCmd.bat -arch=x64 -host_arch=x64 >nul && set'
    if ($LASTEXITCODE -ne 0) { throw "L'environnement Visual Studio n'a pas pu etre initialise." }
    foreach ($line in $vars) {
        if ($line -match '^([^=]+)=(.*)$') { [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process') }
    }
} finally { Pop-Location }

# 4. Compilation
Step 'Installation des dependances de l''application (npm ci)'
Run 'npm ci app' { npm.cmd --prefix app ci }
Step 'Installation des dependances du manuel (npm ci)'
Run 'npm ci docs-site' { npm.cmd --prefix docs-site ci }
Step 'Compilation de l''executable release (plusieurs minutes la premiere fois)'
Run 'tauri build' { npm.cmd --prefix app run tauri build -- --no-bundle -- --locked }

# 5. Resultat
$exe = @('TFStudio.exe', 'tf-app.exe') | ForEach-Object { Join-Path $Destination "target\release\$_" } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (!$exe) { throw "Compilation terminee, mais l'executable est introuvable dans $Destination\target\release." }
Step 'Termine'
Write-Host "Executable : $exe" -ForegroundColor Green
if (!$NonInteractive -and ![Console]::IsInputRedirected) {
    if ((Read-Host 'Lancer TFStudio maintenant ? [O/N]') -match '^[oO]') { Start-Process -FilePath $exe }
}
