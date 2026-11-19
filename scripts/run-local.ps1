param([switch]$Headless, [switch]$QuestSmoke, [switch]$QuestResume, [string]$TestRunId, [string]$Distro = 'Ubuntu-22.04')
if ($TestRunId -and $TestRunId -notmatch '^[a-f0-9]{32}$') { throw 'Invalid test run ID' }
if ($QuestResume -and !$TestRunId) { throw 'QuestResume requires TestRunId' }
if ($TestRunId -and !($QuestSmoke -or $QuestResume)) { throw 'TestRunId is only used for quest tests' }
if (($QuestSmoke -and $QuestResume) -or ($Headless -and ($QuestSmoke -or $QuestResume))) { throw 'Select one test mode' }
$ErrorActionPreference = 'Stop'
if ($Distro -notmatch '^[A-Za-z0-9_.-]+$') { throw 'Invalid WSL distribution name' }
$root = Split-Path -Parent $PSScriptRoot
$godot = Get-ChildItem -LiteralPath "$root/.local/godot-4.5.1" -Filter '*console.exe' | Select-Object -First 1
if (!$godot) { throw 'Portable Godot executable missing' }
foreach ($directory in @('.local/godot-appdata', '.local/temp', '.local/logs', 'build')) {
    New-Item -ItemType Directory -Path "$root/$directory" -Force | Out-Null
}
$env:APPDATA = "$root/.local/godot-appdata".Replace('\', '/')
$env:LOCALAPPDATA = $env:APPDATA
$env:TEMP = "$root/.local/temp"
$env:TMP = $env:TEMP
$logs = "$root/.local/logs".Replace('\', '/')
$gamePort = 17860
$mockPort = 17861
$databaseName = if ($TestRunId) { "client-delivery-$TestRunId.sqlite3" } elseif ($QuestSmoke) { 'client-quest-smoke.sqlite3' } elseif ($Headless) { 'client-probe.sqlite3' } else { 'local.sqlite3' }
$testProfile = "$logs/client-delivery-$TestRunId.token"
if (Get-NetTCPConnection -State Listen -LocalPort $gamePort -ErrorAction SilentlyContinue) {
    throw "Windows port $gamePort is already in use"
}
$lock = [IO.File]::Open("$logs/game-run.lock", 'OpenOrCreate', 'ReadWrite', 'None')
try {
    $imported = Get-ChildItem -LiteralPath "$root/client/.godot/imported" -Filter 'quanzhen-courtyard.png-*.ctex' -ErrorAction SilentlyContinue
    if (!$imported) {
        & $godot.FullName --headless --path "$root/client" --editor --import --log-file "$logs/game-import.log"
        if ($LASTEXITCODE) { throw "Godot import failed. See $logs/game-import.log" }
        $imported = Get-ChildItem -LiteralPath "$root/client/.godot/imported" -Filter 'quanzhen-courtyard.png-*.ctex' -ErrorAction SilentlyContinue
        if (!$imported) { throw "Courtyard texture was not imported. See $logs/game-import.log" }
    }
    $linuxRoot = (& wsl.exe -d $Distro --cd $root --exec pwd | Select-Object -Last 1).Trim()
    if ($LASTEXITCODE -or !$linuxRoot.StartsWith('/')) { throw 'Could not locate the project in WSL' }
    $launch = "-d $Distro --cd `"$linuxRoot`" --exec bash scripts/start-services.sh $gamePort $mockPort $databaseName"
    $job = Start-Process -FilePath "$env:SystemRoot/System32/wsl.exe" -ArgumentList $launch -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput "$logs/game-services.log" -RedirectStandardError "$logs/game-services-error.log"
    try {
        for ($attempt = 0; $attempt -lt 60; $attempt++) {
            if ($job.HasExited) { throw "Services failed to start. See $logs/game-services.log" }
            if (Select-String -Path "$logs/game-services.log" -Pattern '^READY$' -Quiet) { break }
            Start-Sleep -Milliseconds 200
        }
        if (!(Select-String -Path "$logs/game-services.log" -Pattern '^READY$' -Quiet)) {
            throw "Services did not become ready. See $logs/game-services.log"
        }
        $gameLog = "$logs/game-godot.log"
        $testArgs = @()
        if ($Headless) { $testArgs = @("--probe=$gamePort") }
        if ($QuestSmoke) { $gameLog = "$logs/game-quest-smoke.log"; $testArgs = @("--quest-smoke=$gamePort") }
        if ($QuestResume) { $gameLog = "$logs/game-quest-resume.log"; $testArgs = @("--resume-smoke=$gamePort") }
        if ($TestRunId) { $testArgs += "--test-profile=$testProfile" }
        $argsForGame = @('--path',"$root/client",'--log-file',$gameLog)
        if ($testArgs.Count) {
            $argsForGame = @('--headless','--max-fps','60','--quit-after','2400') + $argsForGame + @('--') + $testArgs
        }
        & $godot.FullName @argsForGame
        if ($LASTEXITCODE) { throw "Godot exited with code $LASTEXITCODE. See $gameLog" }
        if ($testArgs.Count -and !(Select-String -LiteralPath $gameLog -Pattern 'PASS: Godot|记录已落库' -Quiet)) {
            throw "Godot exited before producing a passing result. See $gameLog"
        }
    } finally {
        New-Item -ItemType File -Path "$logs/game-stop" -Force | Out-Null
        if (!$job.WaitForExit(5000)) { throw "Services are still shutting down. See $logs/game-services.log" }
    }
} finally {
    $lock.Dispose()
}
