# SketchUp MCP installer for Claude Desktop (Windows).
# Run it by double-clicking install.bat, or with the one-line command in the README.
# It installs uv if missing, puts the bridge extension into every SketchUp version on this PC,
# installs the small MCP server and adds it to Claude Desktop's config (with a backup).
$ErrorActionPreference = 'Stop'
$Name    = 'sketchup'
$Repo    = 'Abdelrahman-Eissawy/sketchup-mcp'
$Branch  = 'main'
$Target  = Join-Path $env:USERPROFILE 'mcp-servers\sketchup-mcp'

function Step($text) { Write-Host "`n== $text" -ForegroundColor Cyan }

# 1. uv (sets up Python and the packages)
Step 'Checking uv'
$uvCmd = Get-Command uv -ErrorAction SilentlyContinue
if ($uvCmd) { $uv = $uvCmd.Source }
else {
    Write-Host 'uv not found. Installing it from astral.sh ...'
    Invoke-RestMethod https://astral.sh/uv/install.ps1 | Invoke-Expression
    $uv = Join-Path $env:USERPROFILE '.local\bin\uv.exe'
    if (-not (Test-Path $uv)) { throw 'uv was installed but uv.exe was not found. Close this window, open a new one and run the installer again.' }
}
Write-Host "uv: $uv"

# 2. Files: from this folder if the script sits next to them, otherwise downloaded from GitHub
Step "Copying the files to $Target"
New-Item -ItemType Directory -Force -Path $Target | Out-Null
$here = if ($PSScriptRoot) { $PSScriptRoot } else { '' }
if ($here -and (Test-Path (Join-Path $here 'plugin'))) { $src = $here }
else {
    $zip = Join-Path $env:TEMP 'sketchup-mcp.zip'
    $tmp = Join-Path $env:TEMP 'sketchup-mcp-unzip'
    Invoke-WebRequest "https://github.com/$Repo/archive/refs/heads/$Branch.zip" -OutFile $zip -UseBasicParsing
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    Expand-Archive $zip -DestinationPath $tmp
    $src = (Get-ChildItem $tmp -Directory | Select-Object -First 1).FullName
}
if ((Resolve-Path $src).Path.TrimEnd('\') -ne (Resolve-Path $Target).Path.TrimEnd('\')) {
    Copy-Item (Join-Path $src 'server'), (Join-Path $src 'plugin') -Destination $Target -Recurse -Force
}
try { Get-ChildItem $Target -Recurse -File | Unblock-File -ErrorAction SilentlyContinue } catch { }

# 3. Python packages
Step 'Installing Python packages (mcp)'
& $uv sync --directory (Join-Path $Target 'server')
if ($LASTEXITCODE -ne 0) { throw 'uv sync failed. Read the message above, then run the installer again.' }

# 4. The bridge extension, into the Plugins folder of every SketchUp found on this PC
Step 'Installing the bridge extension into SketchUp'
$count = 0
Get-ChildItem (Join-Path $env:APPDATA 'SketchUp') -Directory -Filter 'SketchUp 20*' -ErrorAction SilentlyContinue | ForEach-Object {
    $plugins = Join-Path $_.FullName 'SketchUp\Plugins'
    New-Item -ItemType Directory -Force -Path $plugins | Out-Null
    Copy-Item (Join-Path $Target 'plugin\sketchup_mcp_bridge.rb') -Destination $plugins -Force
    Write-Host "$($_.Name) : installed"
    $count++
}
if ($count -eq 0) { Write-Host 'No SketchUp was found for this Windows user. Open SketchUp once, close it, then run this installer again.' -ForegroundColor Yellow }

# 5. Claude Desktop config. The Microsoft Store / MSIX build keeps its own copy, so both places are updated.
Step 'Adding the server to Claude Desktop'
$configs = @((Join-Path $env:APPDATA 'Claude\claude_desktop_config.json'))
Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Packages') -Directory -Filter 'Claude_*' -ErrorAction SilentlyContinue | ForEach-Object {
    $configs += (Join-Path $_.FullName 'LocalCache\Roaming\Claude\claude_desktop_config.json')
}
$entry = [pscustomobject]@{ command = $uv; args = @('--directory', (Join-Path $Target 'server'), 'run', 'server.py') }
$done = 0
foreach ($path in $configs) {
    $dir = Split-Path $path
    if (-not (Test-Path $dir)) { continue }   # that build of Claude Desktop isn't installed
    $cfg = [pscustomobject]@{}
    if (Test-Path $path) {
        $raw = [IO.File]::ReadAllText($path)
        if ($raw.Trim()) {
            try { $cfg = $raw | ConvertFrom-Json } catch { throw "Could not read $path (it is not valid JSON). Fix or delete it, then run the installer again." }
            Copy-Item $path "$path.backup-$(Get-Date -Format yyyyMMdd-HHmmss)"
        }
    }
    if (-not $cfg.PSObject.Properties['mcpServers']) { $cfg | Add-Member -NotePropertyName mcpServers -NotePropertyValue ([pscustomobject]@{}) }
    if ($cfg.mcpServers.PSObject.Properties[$Name]) { $cfg.mcpServers.PSObject.Properties.Remove($Name) }
    $cfg.mcpServers | Add-Member -NotePropertyName $Name -NotePropertyValue $entry
    [IO.File]::WriteAllText($path, ($cfg | ConvertTo-Json -Depth 32), (New-Object Text.UTF8Encoding($false)))
    Write-Host "Updated $path"
    $done++
}
if ($done -eq 0) {
    Write-Host 'Claude Desktop was not found on this PC. Install it from https://claude.ai/download, open it once, then run this installer again.' -ForegroundColor Yellow
    exit 1
}

Step 'Done'
Write-Host '1) Close SketchUp if it is open, then start it. Check with the menu Extensions > Claude MCP Bridge status.'
Write-Host '2) Quit Claude Desktop fully (right-click its icon near the clock, Quit) and open it again.'
Write-Host '3) In a Claude chat, ask: "Check the SketchUp connection."'
