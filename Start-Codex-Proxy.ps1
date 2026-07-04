$ErrorActionPreference = "Stop"

trap {
  Write-Host ""
  Write-Host "Unexpected error:"
  Write-Host $_
  Read-Host "Press Enter to exit"
  exit 1
}

################################################################################
# User configuration
################################################################################

# Leave empty to auto-detect common local proxy ports.
# Set this only when auto-detection fails.
# Examples:
#   Phantom HTTP proxy: http://127.0.0.1:65533
#   Clash mixed port:  http://127.0.0.1:7897
$ProxyUrl = ""

# Common local HTTP/mixed proxy ports. The script tries these when $ProxyUrl is empty.
# You can add your own VPN/proxy port here.
$ProxyCandidates = @(
  "http://127.0.0.1:65533",
  "http://127.0.0.1:7897",
  "http://127.0.0.1:7890",
  "http://127.0.0.1:7891",
  "http://127.0.0.1:7898",
  "http://127.0.0.1:7899",
  "http://127.0.0.1:10809",
  "http://127.0.0.1:1087",
  "http://127.0.0.1:1080"
)

# Leave empty to auto-detect the Codex desktop app installed from Microsoft Store.
# If auto-detection fails, set a full path such as:
#   C:\Program Files\WindowsApps\OpenAI.Codex_...\app\Codex.exe
$CodexExeOverride = ""

# URL used to verify that the proxy is actually usable before Codex starts.
$ProbeUrl = "https://chatgpt.com"

# Local/LAN destinations that should not use the proxy.
# Add database hostnames or fixed IPs here if needed.
$BypassHosts = @(
  "localhost",
  "127.0.0.1",
  "::1",
  "*.local",
  "10.*",
  "192.168.*",
  "172.16.*",
  "172.17.*",
  "172.18.*",
  "172.19.*",
  "172.20.*",
  "172.21.*",
  "172.22.*",
  "172.23.*",
  "172.24.*",
  "172.25.*",
  "172.26.*",
  "172.27.*",
  "172.28.*",
  "172.29.*",
  "172.30.*",
  "172.31.*"
)

################################################################################
# Implementation
################################################################################

$NoProxy = ($BypassHosts -join ",")
$ElectronBypassList = (@("<local>") + $BypassHosts | Select-Object -Unique) -join ";"

function Test-LocalProxy {
  param([string]$Url)

  try {
    $status = & curl.exe -sS -o NUL -w "%{http_code}" --connect-timeout 5 --max-time 12 --proxy $Url $ProbeUrl 2>$null
    return ($status -match "^\d{3}$")
  } catch {
    return $false
  }
}

function Resolve-ProxyUrl {
  if ($ProxyUrl.Trim().Length -gt 0) {
    Write-Host "Using configured proxy: $ProxyUrl"
    return $ProxyUrl
  }

  $candidates = $ProxyCandidates | Where-Object { $_ -and $_.Trim().Length -gt 0 } | Select-Object -Unique
  Write-Host "Auto-detecting local proxy..."

  foreach ($candidate in $candidates) {
    Write-Host "Testing $candidate ..."
    if (Test-LocalProxy $candidate) {
      Write-Host "Proxy detected: $candidate"
      return $candidate
    }
  }

  return ""
}

function Resolve-CodexExe {
  if ($CodexExeOverride.Trim().Length -gt 0) {
    if (Test-Path $CodexExeOverride) {
      return (Resolve-Path $CodexExeOverride).Path
    }

    throw "CodexExeOverride was set, but the file does not exist: $CodexExeOverride"
  }

  $pkg = Get-AppxPackage -Name "OpenAI.Codex" | Select-Object -First 1
  if ($pkg) {
    $candidate = Join-Path $pkg.InstallLocation "app\Codex.exe"
    if (Test-Path $candidate) {
      return $candidate
    }
  }

  $candidatePaths = @(
    "$env:LOCALAPPDATA\Programs\Codex\Codex.exe",
    "$env:LOCALAPPDATA\Programs\OpenAI Codex\Codex.exe",
    "$env:LOCALAPPDATA\OpenAI\Codex\Codex.exe",
    "$env:LOCALAPPDATA\OpenAI\Codex\app\Codex.exe"
  )

  foreach ($candidate in $candidatePaths) {
    if ($candidate -and (Test-Path $candidate)) {
      return (Resolve-Path $candidate).Path
    }
  }

  $shortcutDirs = @(
    [Environment]::GetFolderPath("Desktop"),
    [Environment]::GetFolderPath("CommonDesktopDirectory"),
    [Environment]::GetFolderPath("Programs"),
    [Environment]::GetFolderPath("CommonPrograms")
  ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique

  $shell = New-Object -ComObject WScript.Shell
  foreach ($dir in $shortcutDirs) {
    $shortcuts = Get-ChildItem -Path $dir -Filter "*.lnk" -Recurse -ErrorAction SilentlyContinue |
      Where-Object { $_.Name -match "Codex|OpenAI" }

    foreach ($shortcut in $shortcuts) {
      try {
        $target = $shell.CreateShortcut($shortcut.FullName).TargetPath
        if ($target -and (Split-Path $target -Leaf) -ieq "Codex.exe" -and (Test-Path $target)) {
          return (Resolve-Path $target).Path
        }
      } catch {
      }
    }
  }

  $pathCommands = @(Get-Command "Codex.exe" -ErrorAction SilentlyContinue)
  foreach ($command in $pathCommands) {
    if ($command.Source -and (Test-Path $command.Source) -and $command.Source -match "\\app\\Codex\.exe$|\\Codex\.exe$") {
      return $command.Source
    }
  }

  throw "Could not auto-detect Codex.exe. Set `$CodexExeOverride near the top of this script."
}

$ActiveProxyUrl = Resolve-ProxyUrl

if (-not $ActiveProxyUrl) {
  Write-Host ""
  Write-Host "No usable proxy was detected from the candidate list."
  Write-Host "Open your VPN/proxy app, check its HTTP or mixed proxy port, then edit this script:"
  Write-Host '  $ProxyUrl = "http://127.0.0.1:YOUR_PORT"'
}

Write-Host "Checking proxy at $ActiveProxyUrl ..."

$ready = $false
if ($ActiveProxyUrl) {
  for ($attempt = 1; $attempt -le 5; $attempt++) {
    if (Test-LocalProxy $ActiveProxyUrl) {
      $ready = $true
      break
    }

    Write-Host "Attempt $attempt failed. Waiting 3 seconds before retrying..."
    Start-Sleep -Seconds 3
  }
}

while (-not $ready) {
  Write-Host ""
  Write-Host "Proxy is not ready."
  Write-Host "Reconnect your VPN/proxy or switch to another node, then press Enter here to retry."
  if ($ActiveProxyUrl) {
    Write-Host "Proxy: $ActiveProxyUrl"
  } else {
    Write-Host "No proxy has been detected. Edit `$ProxyUrl or add your port to `$ProxyCandidates if auto-detection keeps failing."
  }
  $choice = Read-Host "Press Enter to retry, or type Q to exit"

  if ($choice -match "^[Qq]$") {
    exit 1
  }

  Write-Host "Retrying proxy..."
  if (-not $ActiveProxyUrl) {
    $ActiveProxyUrl = Resolve-ProxyUrl
  }
  if ($ActiveProxyUrl) {
    $ready = Test-LocalProxy $ActiveProxyUrl
  }
}

$codexExe = Resolve-CodexExe

$env:HTTP_PROXY = $ActiveProxyUrl
$env:HTTPS_PROXY = $ActiveProxyUrl
$env:ALL_PROXY = $ActiveProxyUrl
$env:http_proxy = $ActiveProxyUrl
$env:https_proxy = $ActiveProxyUrl
$env:all_proxy = $ActiveProxyUrl
$env:NO_PROXY = $NoProxy
$env:no_proxy = $NoProxy

Write-Host "Starting Codex with proxy for this launch only."
Write-Host "Codex: $codexExe"
Write-Host "Proxy: $ActiveProxyUrl"
Write-Host "Bypass: $NoProxy"

$arguments = @(
  "--proxy-server=$ActiveProxyUrl",
  "--proxy-bypass-list=$ElectronBypassList"
)

Start-Process -FilePath $codexExe -ArgumentList $arguments -WorkingDirectory (Split-Path $codexExe)
Write-Host "Codex launch command was sent. You can close this window after Codex appears."
Read-Host "Press Enter to close this launcher"
