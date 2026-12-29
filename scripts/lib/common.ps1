# Shared helpers for comfy-dreamina-kit.
# Compatible with Windows PowerShell 5.1+ and PowerShell 7+ on Windows.

function Ensure-KitDirectory {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Force -Path $Path | Out-Null
    }
}

function Get-KitStateDir {
    if ($env:LOCALAPPDATA) {
        return (Join-Path $env:LOCALAPPDATA 'comfy-dreamina-kit')
    }
    return (Join-Path $env:USERPROFILE '.comfy-dreamina-kit')
}

function Get-KitConfigPath {
    return (Join-Path (Get-KitStateDir) 'config.json')
}

function Read-KitConfig {
    $path = Get-KitConfigPath
    if (-not (Test-Path -LiteralPath $path)) {
        return $null
    }
    try {
        $text = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
        return ($text | ConvertFrom-Json)
    } catch {
        return $null
    }
}

function Write-KitUtf8NoBom {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Text
    )
    $parent = Split-Path -Parent $Path
    if ($parent) {
        Ensure-KitDirectory -Path $parent
    }
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Text, $enc)
}

function Add-KitProcessPath {
    param([string]$Dir)
    if ([string]::IsNullOrWhiteSpace($Dir)) { return }
    if (-not (Test-Path -LiteralPath $Dir)) { return }
    $parts = @($env:PATH -split ';' | Where-Object { $_ -ne '' })
    $normalized = $Dir.TrimEnd('\')
    $present = $false
    foreach ($p in $parts) {
        if ($p.TrimEnd('\') -ieq $normalized) { $present = $true; break }
    }
    if (-not $present) {
        $env:PATH = "$Dir;$env:PATH"
    }
}

function Find-KitTool {
    param([Parameter(Mandatory = $true)][string]$Name)
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd -and $cmd.Source) {
        return [string]$cmd.Source
    }
    $candidates = @(
        (Join-Path $env:USERPROFILE ".local\bin\$Name.exe"),
        (Join-Path $env:USERPROFILE ".cargo\bin\$Name.exe"),
        (Join-Path $env:USERPROFILE "bin\$Name.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\$Name\$Name.exe"),
        (Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links\$Name.exe")
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            return $candidate
        }
    }
    return $null
}

function Invoke-KitCapture {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [switch]$MergeStderr
    )
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if ($MergeStderr) {
            $lines = & $FilePath @ArgumentList 2>&1
        } else {
            $lines = & $FilePath @ArgumentList 2>$null
        }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $old
    }
    $normalized = @()
    foreach ($line in @($lines)) {
        if ($null -ne $line) { $normalized += [string]$line }
    }
    $text = ($normalized -join "`n")
    return [pscustomobject]@{
        ExitCode = $code
        Output   = $text
    }
}

function Test-KitComfyServer {
    param([string]$BaseUrl = 'http://127.0.0.1:8188')
    try {
        $url = $BaseUrl.TrimEnd('/') + '/system_stats'
        $resp = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 3
        return ($resp.StatusCode -eq 200)
    } catch {
        return $false
    }
}

function Get-KitAspectOption {
    param([Parameter(Mandatory = $true)][string]$Aspect)
    $map = @{
        '1:1'  = '1:1 (Square)'
        '2:3'  = '2:3 (Portrait Photo)'
        '3:2'  = '3:2 (Photo)'
        '3:4'  = '3:4 (Portrait Standard)'
        '4:3'  = '4:3 (Standard)'
        '9:16' = '9:16 (Portrait Widescreen)'
        '16:9' = '16:9 (Widescreen)'
        '21:9' = '21:9 (Ultrawide)'
    }
    if (-not $map.ContainsKey($Aspect)) {
        throw "Unsupported aspect ratio '$Aspect'. Supported: $((@($map.Keys) | Sort-Object) -join ', ')"
    }
    return $map[$Aspect]
}

function Get-KitModelManifest {
    param([string]$BaseUrl = 'https://huggingface.co/Comfy-Org/Qwen-Image-2.1/resolve/main')
    $base = $BaseUrl.TrimEnd('/')
    $items = @(
        @{ Type = 'diffusion_models'; Name = 'qwen_image_2.1_int8_convrot.safetensors' },
        @{ Type = 'diffusion_models'; Name = 'qwen_image_2.1_turbo_int8_convrot.safetensors' },
        @{ Type = 'text_encoders';    Name = 'qwen3vl_8b_int8_convrot.safetensors' },
        @{ Type = 'text_encoders';    Name = 'qwen3.5_9b_qwen_image_2.1_pe_t2i.int8_convrot.safetensors' },
        @{ Type = 'text_encoders';    Name = 'qwen3.5_9b_qwen_image_2.1_pe_i2i.int8_convrot.safetensors' },
        @{ Type = 'vae';              Name = 'qwen_image_2.1_vae_bf16.safetensors' }
    )
    $out = @()
    foreach ($item in $items) {
        $out += [pscustomobject]@{
            Type = $item.Type
            Name = $item.Name
            Url  = "$base/$($item.Type)/$($item.Name)"
        }
    }
    return $out
}

function Get-KitModelRelativePath {
    param([Parameter(Mandatory = $true)]$Model)
    return (Join-Path (Join-Path 'models' $Model.Type) $Model.Name)
}

function Write-KitLog {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet('INFO', 'STEP', 'WARN', 'ERROR')][string]$Level = 'INFO'
    )
    $line = "[{0}] [{1}] {2}" -f (Get-Date).ToString('HH:mm:ss'), $Level, $Message
    [Console]::Error.WriteLine($line)
    if ($global:KitLogFile) {
        try {
            Add-Content -LiteralPath $global:KitLogFile -Value $line -Encoding UTF8
        } catch {
            # Logging must never hide the primary failure.
        }
    }
}
