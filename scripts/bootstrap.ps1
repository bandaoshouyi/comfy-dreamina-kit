[CmdletBinding()]
param(
    [string]$Workspace = '',
    [ValidateSet('Auto', 'Nvidia', 'Cpu')][string]$Gpu = 'Auto',
    [string]$ComfyVersion = '0.50.0',
    [string]$ModelBaseUrl = 'https://huggingface.co/Comfy-Org/Qwen-Image-2.1/resolve/main',
    [switch]$SkipModels,
    [switch]$SkipComfyMcp,
    [switch]$SkipComfyLaunch,
    [switch]$Upgrade
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')

$kitStateDir = Get-KitStateDir
$kitLogDir = Join-Path $kitStateDir 'logs'
$global:KitLogFile = Join-Path $kitLogDir ("bootstrap-{0}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
Ensure-KitDirectory -Path $kitLogDir

$repoRoot = Split-Path -Parent $PSScriptRoot
$comfyUrl = 'http://127.0.0.1:8188'

function Test-NvidiaGpu {
    if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) { return $true }
    try {
        $adapters = @(Get-CimInstance Win32_VideoController -ErrorAction Stop)
        foreach ($adapter in $adapters) {
            if ($adapter.Name -match 'NVIDIA') { return $true }
        }
    } catch {
        # Detection is best-effort; the caller can pass -Gpu explicitly.
    }
    return $false
}

function Invoke-PowerShellText {
    param([Parameter(Mandatory = $true)][string]$Text)
    $hostExe = Find-KitTool 'pwsh'
    if (-not $hostExe) { $hostExe = Find-KitTool 'powershell' }
    if (-not $hostExe) { throw 'Could not find pwsh.exe or powershell.exe.' }
    & $hostExe -NoProfile -ExecutionPolicy Bypass -Command $Text
    return $LASTEXITCODE
}

try {
    Write-KitLog "comfy-dreamina-kit bootstrap started. Repo: $repoRoot" 'STEP'
    Write-KitLog "Log file: $global:KitLogFile"

    if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
        throw 'This bootstrap currently supports Windows only.'
    }
    if ($PSVersionTable.PSVersion.Major -lt 5) {
        throw 'PowerShell 5.1 or newer is required.'
    }
    try {
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
    } catch { }

    Add-KitProcessPath (Join-Path $env:USERPROFILE '.local\bin')
    Add-KitProcessPath (Join-Path $env:USERPROFILE 'bin')
    Add-KitProcessPath (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links')

    # ------------------------------------------------------------------
    # 1. uv (used to install comfy-cli and optionally comfy-mcp)
    # ------------------------------------------------------------------
    $uv = Find-KitTool 'uv'
    if (-not $uv) {
        Write-KitLog 'uv not found. Installing uv...' 'STEP'
        $code = Invoke-PowerShellText 'irm https://astral.sh/uv/install.ps1 | iex'
        if ($code -ne 0) {
            Write-KitLog "uv official installer exited $code; trying winget..." 'WARN'
            $winget = Find-KitTool 'winget'
            if ($winget) {
                & $winget install --id astral-sh.uv -e --accept-source-agreements --accept-package-agreements --disable-interactivity
            }
        }
        Add-KitProcessPath (Join-Path $env:USERPROFILE '.local\bin')
        Add-KitProcessPath (Join-Path $env:USERPROFILE '.cargo\bin')
        $uv = Find-KitTool 'uv'
    }
    if (-not $uv) {
        throw 'uv is not available. Install it from https://docs.astral.sh/uv/ and rerun bootstrap.ps1.'
    }
    Write-KitLog "uv: $uv"

    # ------------------------------------------------------------------
    # 2. comfy-cli and optional comfy-mcp
    # ------------------------------------------------------------------
    $comfy = Find-KitTool 'comfy'
    if ((-not $comfy) -or $Upgrade) {
        if ($comfy -and $Upgrade) {
            Write-KitLog 'Upgrading comfy-cli via uv...' 'STEP'
            & $uv tool upgrade comfy-cli
        } else {
            Write-KitLog 'Installing comfy-cli via uv...' 'STEP'
            & $uv tool install comfy-cli
        }
        if ($LASTEXITCODE -ne 0) { throw "uv failed to install/upgrade comfy-cli (exit $LASTEXITCODE)." }
        Add-KitProcessPath (Join-Path $env:USERPROFILE '.local\bin')
        $comfy = Find-KitTool 'comfy'
    }
    if (-not $comfy) { throw 'comfy-cli was installed but comfy.exe could not be located.' }
    Write-KitLog "comfy-cli: $comfy"

    $comfyMcp = $null
    if (-not $SkipComfyMcp) {
        $comfyMcp = Find-KitTool 'comfy-mcp'
        if ((-not $comfyMcp) -or $Upgrade) {
            if ($comfyMcp -and $Upgrade) {
                Write-KitLog 'Upgrading comfy-mcp via uv...' 'STEP'
                & $uv tool upgrade comfy-mcp
            } else {
                Write-KitLog 'Installing optional comfy-mcp via uv...' 'STEP'
                & $uv tool install comfy-mcp
            }
            if ($LASTEXITCODE -ne 0) { Write-KitLog "comfy-mcp install/upgrade failed (exit $LASTEXITCODE); continuing without MCP." 'WARN' }
            Add-KitProcessPath (Join-Path $env:USERPROFILE '.local\bin')
            $comfyMcp = Find-KitTool 'comfy-mcp'
        }
        if ($comfyMcp) { Write-KitLog "comfy-mcp (optional): $comfyMcp" } else { Write-KitLog 'comfy-mcp not installed; the bridge does not need MCP.' 'WARN' }
    } else {
        Write-KitLog 'Skipping comfy-mcp installation (-SkipComfyMcp).'
    }

    # ------------------------------------------------------------------
    # 3. Dreamina Canvas CLI + official Skill (official installer)
    # ------------------------------------------------------------------
    $dreamina = Find-KitTool 'dreamina-canvas'
    $dreaminaSkill = Join-Path $env:USERPROFILE '.agents\skills\dreamina-canvas-cli\SKILL.md'
    if ($Upgrade -or (-not $dreamina) -or (-not (Test-Path -LiteralPath $dreaminaSkill))) {
        Write-KitLog 'Installing or updating Dreamina Canvas CLI and its official Skill...' 'STEP'
        $installed = $false
        $lastMessage = ''
        for ($attempt = 1; $attempt -le 2 -and -not $installed; $attempt++) {
            $code = Invoke-PowerShellText 'irm https://jimeng.jianying.com/canvas-cli/install.ps1 | iex'
            Add-KitProcessPath (Join-Path $env:USERPROFILE 'bin')
            $dreamina = Find-KitTool 'dreamina-canvas'
            if ($code -eq 0 -and $dreamina) {
                $installed = $true
            } else {
                $lastMessage = "installer exit code $code"
                Write-KitLog "Dreamina installer attempt $attempt failed ($lastMessage)." 'WARN'
                if ($attempt -lt 2) { Start-Sleep -Seconds 3 }
            }
        }
        if (-not $installed) { throw "Dreamina CLI installation failed: $lastMessage" }
    } else {
        Write-KitLog 'Dreamina CLI already present; reusing existing installation.'
    }
    Add-KitProcessPath (Join-Path $env:USERPROFILE 'bin')
    $dreamina = Find-KitTool 'dreamina-canvas'
    if (-not $dreamina) { throw 'dreamina-canvas executable was not found after installation.' }
    Write-KitLog "dreamina-canvas: $dreamina"
    if (Test-Path -LiteralPath $dreaminaSkill) {
        Write-KitLog "Dreamina official Skill: $dreaminaSkill"
    } else {
        Write-KitLog "Dreamina official Skill not found at $dreaminaSkill" 'WARN'
    }

    # ------------------------------------------------------------------
    # 4. Determine ComfyUI workspace and detect GPU
    # ------------------------------------------------------------------
    $currentWorkspace = $null
    $cap = Invoke-KitCapture -FilePath $comfy -ArgumentList @('--json', 'which')
    if ($cap.ExitCode -eq 0) {
        try {
            $which = $cap.Output | ConvertFrom-Json
            if ($which.ok -and $which.data -and $which.data.exists -and $which.data.workspace_path) {
                $currentWorkspace = [string]$which.data.workspace_path
            }
        } catch { }
    }

    if ($Workspace) {
        $targetWorkspace = [System.IO.Path]::GetFullPath($Workspace)
    } elseif ($currentWorkspace) {
        $targetWorkspace = $currentWorkspace
    } else {
        $targetWorkspace = Join-Path $env:USERPROFILE 'ComfyUI'
    }

    $gpuMode = $Gpu
    if ($gpuMode -eq 'Auto') {
        if (Test-NvidiaGpu) { $gpuMode = 'Nvidia' } else { $gpuMode = 'Cpu' }
    }
    Write-KitLog "ComfyUI workspace: $targetWorkspace"
    Write-KitLog "ComfyUI GPU mode: $gpuMode"

    $hasMain = Test-Path -LiteralPath (Join-Path $targetWorkspace 'main.py')
    $hasVenv = Test-Path -LiteralPath (Join-Path $targetWorkspace '.venv')
    if (-not ($hasMain -and $hasVenv)) {
        Write-KitLog "Installing ComfyUI $ComfyVersion into $targetWorkspace (this can take a while)..." 'STEP'
        $installArgs = @('--workspace', $targetWorkspace, '--skip-prompt', 'install', '--version', $ComfyVersion)
        if ($gpuMode -eq 'Nvidia') { $installArgs += '--nvidia' } else { $installArgs += '--cpu' }
        & $comfy @installArgs
        if ($LASTEXITCODE -ne 0) { throw "ComfyUI installation failed (exit $LASTEXITCODE)." }
    } else {
        Write-KitLog 'ComfyUI workspace already present; reusing it.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $targetWorkspace 'main.py'))) {
        throw "ComfyUI main.py not found under $targetWorkspace after install."
    }

    # ------------------------------------------------------------------
    # 5. Required models for the pinned Qwen Image 2.1 Turbo workflows
    # ------------------------------------------------------------------
    $models = @(Get-KitModelManifest -BaseUrl $ModelBaseUrl)
    $missingModels = @()
    if ($SkipModels) {
        Write-KitLog 'Model downloads skipped (-SkipModels). bridge.ps1 will not run until models are present.' 'WARN'
    } else {
        foreach ($model in $models) {
            $localModel = Join-Path $targetWorkspace (Get-KitModelRelativePath -Model $model)
            if ((Test-Path -LiteralPath $localModel) -and ((Get-Item -LiteralPath $localModel).Length -gt 0)) {
                Write-KitLog "Model present: $($model.Type)/$($model.Name)"
                continue
            }
            Write-KitLog "Downloading model $($model.Type)/$($model.Name) (large file)..." 'STEP'
            & $comfy --workspace $targetWorkspace --skip-prompt model download --url $model.Url --type $model.Type --filename $model.Name
            if ($LASTEXITCODE -ne 0) {
                $missingModels += $model.Name
                Write-KitLog "Download failed for $($model.Name). You can retry with -ModelBaseUrl https://hf-mirror.com/Comfy-Org/Qwen-Image-2.1/resolve/main" 'WARN'
                continue
            }
            if (-not ((Test-Path -LiteralPath $localModel) -and ((Get-Item -LiteralPath $localModel).Length -gt 0))) {
                $missingModels += $model.Name
            }
        }
    }
    if ($missingModels.Count -gt 0) {
        Write-KitLog ("Some models are still missing: " + ($missingModels -join ', ')) 'WARN'
    }

    # ------------------------------------------------------------------
    # 6. Ensure ComfyUI local server is reachable
    # ------------------------------------------------------------------
    if (-not (Test-KitComfyServer -BaseUrl $comfyUrl)) {
        if ($SkipComfyLaunch) {
            Write-KitLog 'ComfyUI is not running on 127.0.0.1:8188 and -SkipComfyLaunch was set.' 'WARN'
        } else {
            Write-KitLog 'Starting ComfyUI in the background...' 'STEP'
            & $comfy --workspace $targetWorkspace --skip-prompt launch --background 2>&1 | ForEach-Object { Write-KitLog ([string]$_) 'INFO' }
            if ($LASTEXITCODE -ne 0) { throw "ComfyUI launch failed (exit $LASTEXITCODE)." }
            $deadline = (Get-Date).AddSeconds(180)
            while ((Get-Date) -lt $deadline) {
                if (Test-KitComfyServer -BaseUrl $comfyUrl) { break }
                Start-Sleep -Seconds 2
            }
            if (-not (Test-KitComfyServer -BaseUrl $comfyUrl)) {
                throw 'ComfyUI did not become ready at http://127.0.0.1:8188 within 180 seconds.'
            }
        }
    } else {
        Write-KitLog "ComfyUI is already running at $comfyUrl"
    }

    # ------------------------------------------------------------------
    # 7. Save local (non-secret) kit configuration
    # ------------------------------------------------------------------
    $config = [ordered]@{
        schemaVersion  = 1
        installedAt    = (Get-Date).ToString('o')
        comfyWorkspace = $targetWorkspace
        comfyUrl       = $comfyUrl
        comfyExe       = $comfy
        comfyMcpExe    = $comfyMcp
        dreaminaExe    = $dreamina
        outputDir      = (Join-Path $env:USERPROFILE 'comfy-dreamina-kit\outputs')
    }
    $configPath = Get-KitConfigPath
    Ensure-KitDirectory -Path (Split-Path -Parent $configPath)
    Write-KitUtf8NoBom -Path $configPath -Text ($config | ConvertTo-Json -Depth 5)
    Write-KitLog "Saved local config: $configPath"

    # ------------------------------------------------------------------
    # 8. Check Dreamina login state (does not start login automatically)
    # ------------------------------------------------------------------
    $authOk = $false
    $authNote = 'not checked'
    $authCap = Invoke-KitCapture -FilePath $dreamina -ArgumentList @('auth', 'status', '--format', 'json') -MergeStderr
    if ($authCap.Output) {
        try {
            $authJson = $authCap.Output | ConvertFrom-Json
            if ($authJson.ok -and $authJson.data -and $authJson.data.loggedIn) {
                $authOk = $true
                $authNote = "logged in, expiresAt=$($authJson.data.expiresAt)"
            } else {
                $authNote = 'login required'
            }
        } catch {
            $authNote = 'could not parse auth status'
        }
    }
    if ($authOk) {
        Write-KitLog "Dreamina auth: $authNote"
    } else {
        Write-KitLog "Dreamina auth: $authNote" 'WARN'
        Write-KitLog "Human action needed: run 'dreamina-canvas auth login' and approve in the browser, then run scripts\verify.ps1" 'WARN'
    }

    Write-KitLog "Bootstrap finished. Next: run scripts\verify.ps1" 'STEP'
    exit 0
} catch {
    Write-KitLog ("Bootstrap failed: " + $_.Exception.Message) 'ERROR'
    exit 1
}
