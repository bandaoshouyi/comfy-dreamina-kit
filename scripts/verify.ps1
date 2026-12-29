[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')

$repoRoot = Split-Path -Parent $PSScriptRoot
$results = New-Object System.Collections.ArrayList

function Add-CheckResult {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][ValidateSet('PASS', 'FAIL', 'WARN', 'SKIP')][string]$Status,
        [string]$Detail = ''
    )
    [void]$results.Add([pscustomobject]@{ Name = $Name; Status = $Status; Detail = $Detail })
}

function Get-ParsedEnvelopeValue {
    param([string]$Text, [string]$Property)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    try {
        $obj = $Text | ConvertFrom-Json
        if ($obj.PSObject.Properties.Name -contains $Property) { return $obj.$Property }
        if ($obj.data -and ($obj.data.PSObject.Properties.Name -contains $Property)) { return $obj.data.$Property }
    } catch { }
    return $null
}

$config = Read-KitConfig

# ---------------------------------------------------------------
# Executables
# ---------------------------------------------------------------
$comfy = $null
if ($config -and $config.comfyExe -and (Test-Path -LiteralPath $config.comfyExe)) { $comfy = [string]$config.comfyExe }
if (-not $comfy) { $comfy = Find-KitTool 'comfy' }
if ($comfy) {
    Add-CheckResult 'comfy-cli executable' 'PASS' $comfy
    $cap = Invoke-KitCapture -FilePath $comfy -ArgumentList @('--version')
    $ver = Get-ParsedEnvelopeValue -Text $cap.Output -Property 'version'
    if ($cap.ExitCode -eq 0 -and $ver) {
        Add-CheckResult 'comfy-cli version' 'PASS' ([string]$ver)
    } else {
        Add-CheckResult 'comfy-cli version' 'FAIL' ("exit $($cap.ExitCode): $($cap.Output)")
    }
} else {
    Add-CheckResult 'comfy-cli executable' 'FAIL' 'not found; run scripts\bootstrap.ps1'
}

$dreamina = $null
if ($config -and $config.dreaminaExe -and (Test-Path -LiteralPath $config.dreaminaExe)) { $dreamina = [string]$config.dreaminaExe }
if (-not $dreamina) { $dreamina = Find-KitTool 'dreamina-canvas' }
if ($dreamina) {
    Add-CheckResult 'dreamina-canvas executable' 'PASS' $dreamina
} else {
    Add-CheckResult 'dreamina-canvas executable' 'FAIL' 'not found; run scripts\bootstrap.ps1 or the official installer'
}

$comfyMcp = $null
if ($config -and $config.comfyMcpExe -and (Test-Path -LiteralPath $config.comfyMcpExe)) { $comfyMcp = [string]$config.comfyMcpExe }
if (-not $comfyMcp) { $comfyMcp = Find-KitTool 'comfy-mcp' }
if ($comfyMcp) {
    Add-CheckResult 'comfy-mcp (optional)' 'PASS' $comfyMcp
} else {
    Add-CheckResult 'comfy-mcp (optional)' 'SKIP' 'not installed; bridge.ps1 does not require MCP'
}

# ---------------------------------------------------------------
# ComfyUI workspace and server
# ---------------------------------------------------------------
$workspace = $null
if ($config -and $config.comfyWorkspace) { $workspace = [string]$config.comfyWorkspace }
if ((-not $workspace) -and $comfy) {
    $cap = Invoke-KitCapture -FilePath $comfy -ArgumentList @('--json', 'which')
    if ($cap.ExitCode -eq 0) {
        try {
            $which = $cap.Output | ConvertFrom-Json
            if ($which.ok -and $which.data -and $which.data.exists) { $workspace = [string]$which.data.workspace_path }
        } catch { }
    }
}
if ($workspace -and (Test-Path -LiteralPath (Join-Path $workspace 'main.py'))) {
    Add-CheckResult 'ComfyUI workspace' 'PASS' $workspace
} else {
    Add-CheckResult 'ComfyUI workspace' 'FAIL' "main.py not found (workspace=$workspace)"
}

$comfyUrl = 'http://127.0.0.1:8188'
if ($config -and $config.comfyUrl) { $comfyUrl = [string]$config.comfyUrl }
if (Test-KitComfyServer -BaseUrl $comfyUrl) {
    Add-CheckResult 'ComfyUI server' 'PASS' ("reachable at {0} (system_stats available)" -f $comfyUrl)
} else {
    Add-CheckResult 'ComfyUI server' 'FAIL' ("not reachable at {0}; run scripts\bootstrap.ps1 or 'comfy launch --background'" -f $comfyUrl)
}

# ---------------------------------------------------------------
# Pinned workflows
# ---------------------------------------------------------------
$templateChecks = @(
    @{ File = 'image_qwen_image_2_1_turbo_t2i.json'; Nodes = @(13, 459, 461); Label = 't2i workflow' },
    @{ File = 'image_qwen_image_2_1_turbo_image_edit.json'; Nodes = @(459, 461, 470); Label = 'edit workflow' },
    @{ File = 'image_qwen_image_2_1_t2i.json'; Nodes = @(13, 459, 461); Label = 'full t2i workflow' },
    @{ File = 'image_qwen_image_2_1_image_edit.json'; Nodes = @(459, 461, 470); Label = 'full edit workflow' }
)
foreach ($check in $templateChecks) {
    $path = Join-Path (Join-Path $repoRoot 'workflows') $check.File
    if (-not (Test-Path -LiteralPath $path)) {
        Add-CheckResult $check.Label 'FAIL' "missing file $path"
        continue
    }
    try {
        $json = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $ids = @($json.nodes | ForEach-Object { [int]$_.id })
        $missingIds = @($check.Nodes | Where-Object { $ids -notcontains $_ })
        if ($missingIds.Count -eq 0) {
            Add-CheckResult $check.Label 'PASS' ("{0} nodes OK" -f $check.File)
        } else {
            Add-CheckResult $check.Label 'FAIL' ("unexpected template structure; missing node ids: {0}" -f ($missingIds -join ', '))
        }
    } catch {
        Add-CheckResult $check.Label 'FAIL' ("cannot parse {0}: {1}" -f $check.File, $_.Exception.Message)
    }
}

# ---------------------------------------------------------------
# Required model weights
# ---------------------------------------------------------------
if ($workspace) {
    $models = @(Get-KitModelManifest)
    $missing = @()
    foreach ($model in $models) {
        $p = Join-Path $workspace (Get-KitModelRelativePath -Model $model)
        if (-not ((Test-Path -LiteralPath $p) -and ((Get-Item -LiteralPath $p).Length -gt 0))) {
            $missing += $model.Name
        }
    }
    if ($missing.Count -eq 0) {
        Add-CheckResult 'Qwen Image 2.1 weights' 'PASS' ("{0}/{0} files present" -f $models.Count)
    } else {
        Add-CheckResult 'Qwen Image 2.1 weights' 'FAIL' ("missing: " + ($missing -join ', '))
    }
}

# ---------------------------------------------------------------
# Dreamina CLI version, auth and account
# ---------------------------------------------------------------
if ($dreamina) {
    $cap = Invoke-KitCapture -FilePath $dreamina -ArgumentList @('--format', 'json', 'version') -MergeStderr
    $ver = Get-ParsedEnvelopeValue -Text $cap.Output -Property 'version'
    if ($cap.ExitCode -eq 0 -and $ver) {
        Add-CheckResult 'dreamina-canvas version' 'PASS' ([string]$ver)
    } else {
        Add-CheckResult 'dreamina-canvas version' 'FAIL' ("exit $($cap.ExitCode): $($cap.Output)")
    }

    $cap = Invoke-KitCapture -FilePath $dreamina -ArgumentList @('auth', 'status', '--format', 'json') -MergeStderr
    $loggedIn = $false
    $expiresAt = ''
    $authDetail = $cap.Output
    if ($cap.Output) {
        try {
            $j = $cap.Output | ConvertFrom-Json
            if ($j.ok -and $j.data) {
                $loggedIn = [bool]$j.data.loggedIn
                $expiresAt = [string]$j.data.expiresAt
                $authDetail = if ($loggedIn) { "loggedIn=true expiresAt=$expiresAt" } else { 'loggedIn=false' }
            }
        } catch { $authDetail = "could not parse auth status (exit $($cap.ExitCode))" }
    } else {
        $authDetail = "empty response (exit $($cap.ExitCode))"
    }
    if ($loggedIn) {
        Add-CheckResult 'Dreamina authorization' 'PASS' $authDetail
    } else {
        Add-CheckResult 'Dreamina authorization' 'FAIL' ("$authDetail; run 'dreamina-canvas auth login' and approve in the browser")
    }

    if ($loggedIn) {
        $cap = Invoke-KitCapture -FilePath $dreamina -ArgumentList @('auth', 'account', '--format', 'json') -MergeStderr
        $acct = $null
        $displayName = $null
        try {
            $acct = $cap.Output | ConvertFrom-Json
            if ($acct.ok -and $acct.data) { $displayName = [string]$acct.data.displayName }
        } catch { }
        if ($cap.ExitCode -eq 0 -and $displayName) {
            Add-CheckResult 'Dreamina account' 'PASS' ("account=$displayName")
        } else {
            Add-CheckResult 'Dreamina account' 'WARN' ("could not read account (exit $($cap.ExitCode))")
        }
    }
}

$officialSkill = Join-Path $env:USERPROFILE '.agents\skills\dreamina-canvas-cli\SKILL.md'
if (Test-Path -LiteralPath $officialSkill) {
    Add-CheckResult 'Dreamina official Skill' 'PASS' $officialSkill
} else {
    Add-CheckResult 'Dreamina official Skill' 'WARN' ("not found at $officialSkill")
}

# ---------------------------------------------------------------
# Report
# ---------------------------------------------------------------
foreach ($r in $results) {
    Write-Output ("[{0}] {1} - {2}" -f $r.Status, $r.Name, $r.Detail)
}
$failed = @($results | Where-Object { $_.Status -eq 'FAIL' })
if ($failed.Count -eq 0) {
    Write-Output 'RESULT: PASS'
    exit 0
}
Write-Output ("RESULT: FAIL ({0} failed)" -f $failed.Count)
exit 1
