[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateSet('t2i', 'edit')][string]$Kind,
    [Parameter(Mandatory = $true)][string]$Prompt,
    [string]$ProjectId = '',
    [string]$Title = '',
    [ValidateSet('full', 'turbo')][string]$Variant = 'turbo',
    [string]$Aspect = '',
    [double]$Megapixels = 0,
    [int]$Steps = 0,
    [string]$InputImage = '',
    [string]$ReferenceImage = '',
    [string]$OutputDir = '',
    [string]$WorkflowPath = '',
    [string]$ComfyWorkspace = '',
    [string]$ComfyUrl = '',
    [switch]$LocalOnly,
    [switch]$NoAutoStart,
    [int]$TimeoutSeconds = 3600
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')

function Get-BridgeErrorText {
    param($Json)
    if ($Json -and $Json.error) {
        if ($Json.error.message) { return [string]$Json.error.message }
        return [string]$Json.error
    }
    return 'unknown Dreamina CLI error'
}

function Set-BridgeWidget {
    param(
        [Parameter(Mandatory = $true)]$Node,
        [Parameter(Mandatory = $true)][int]$Index,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)]$Value
    )
    $Node.widgets_values[$Index] = $Value
    # Current official templates mirror positional widgets in widgets_values_named.
    # comfy-cli's UI -> API converter prefers the named map when present, so both
    # representations must be kept in sync.
    if ($Node.PSObject.Properties.Name -contains 'widgets_values_named') {
        $named = $Node.widgets_values_named
        if ($named -and ($named.PSObject.Properties.Name -contains $Name)) {
            $named.PSObject.Properties[$Name].Value = $Value
        }
    }
}

function Resolve-BridgeWorkflow {
    param(
        [Parameter(Mandatory = $true)][string]$TemplatePath,
        [Parameter(Mandatory = $true)][string]$Kind,
        [Parameter(Mandatory = $true)][string]$Prompt,
        [Parameter(Mandatory = $true)][string]$OutputPath,
        [string]$Aspect = '',
        [double]$Megapixels = 0,
        [int]$Steps = 0,
        [string]$UploadedImageName = '',
        [string]$UploadedReferenceName = ''
    )
    if (-not (Test-Path -LiteralPath $TemplatePath)) {
        throw "Workflow template not found: $TemplatePath"
    }
    $json = [System.IO.File]::ReadAllText($TemplatePath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json

    $promptNode = $json.nodes | Where-Object { [int]$_.id -eq 459 } | Select-Object -First 1
    if (-not $promptNode) { throw 'Template does not contain prompt subgraph node 459.' }
    # T2I instance starts with "prompt" (index 0); the edit instance starts with
    # "resolution" (index 0) and stores "prompt" at index 1.
    $promptIndex = if ($Kind -eq 'edit') { 1 } else { 0 }
    Set-BridgeWidget -Node $promptNode -Index $promptIndex -Name 'prompt' -Value $Prompt
    if ($Steps -gt 0) {
        $named = $promptNode.widgets_values_named
        if (-not $named -or ($named.PSObject.Properties.Name -notcontains 'steps')) {
            throw 'The selected workflow has no adjustable steps field (Turbo uses a fixed 8-step ManualSigmas schedule). Use -Variant full or a custom full workflow to raise steps.'
        }
        $namedKeys = @($named.PSObject.Properties.Name)
        $stepsIndex = [Array]::IndexOf($namedKeys, 'steps')
        Set-BridgeWidget -Node $promptNode -Index $stepsIndex -Name 'steps' -Value $Steps
    }

    if ($Kind -eq 't2i') {
        $resNode = $json.nodes | Where-Object { [int]$_.id -eq 13 } | Select-Object -First 1
        if (-not $resNode) { throw 'T2I template does not contain ResolutionSelector node 13.' }
        # Only override when explicitly requested; otherwise keep the saved
        # workflow's own resolution settings (for the full workflow this may be
        # 1:1 at 4 megapixels, while Turbo defaults to 1 megapixel).
        if (-not [string]::IsNullOrWhiteSpace($Aspect)) {
            Set-BridgeWidget -Node $resNode -Index 0 -Name 'aspect_ratio' -Value (Get-KitAspectOption -Aspect $Aspect)
        }
        if ($Megapixels -gt 0) {
            Set-BridgeWidget -Node $resNode -Index 1 -Name 'megapixels' -Value $Megapixels
        }
    } else {
        if ([string]::IsNullOrWhiteSpace($UploadedImageName)) {
            throw 'Edit mode requires an uploaded input image name.'
        }
        $imageNode = $json.nodes | Where-Object { [int]$_.id -eq 470 } | Select-Object -First 1
        if (-not $imageNode) { throw 'Edit template does not contain LoadImage node 470.' }
        Set-BridgeWidget -Node $imageNode -Index 0 -Name 'image' -Value $UploadedImageName
        # The full Image Edit template also has LoadImage node 475 (image_2).
        # Use an explicit ReferenceImage when supplied; otherwise reuse image_1
        # so single-input edits remain runnable without a missing example asset.
        $refNode = $json.nodes | Where-Object { [int]$_.id -eq 475 } | Select-Object -First 1
        if ($refNode) {
            $secondaryName = $UploadedImageName
            if (-not [string]::IsNullOrWhiteSpace($UploadedReferenceName)) { $secondaryName = $UploadedReferenceName }
            Set-BridgeWidget -Node $refNode -Index 0 -Name 'image' -Value $secondaryName
        }
    }

    $saveNode = $json.nodes | Where-Object { [int]$_.id -eq 461 } | Select-Object -First 1
    if ($saveNode) { Set-BridgeWidget -Node $saveNode -Index 0 -Name 'filename_prefix' -Value "ComfyDreamina_$Kind" }

    $serialized = $json | ConvertTo-Json -Depth 100
    Write-KitUtf8NoBom -Path $OutputPath -Text $serialized
}

function Send-BridgeImageUpload {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string]$BaseUrl
    )
    $inputFull = [System.IO.Path]::GetFullPath($FilePath)
    if (-not (Test-Path -LiteralPath $inputFull)) { throw "Input image not found: $inputFull" }
    $curl = (Get-Command curl.exe -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if (-not $curl) { throw 'curl.exe is required for uploading edit images (included with Windows 10/11).' }
    $uploadUrl = $BaseUrl.TrimEnd('/') + '/upload/image'
    Write-KitLog "Uploading image to ComfyUI: $inputFull" 'INFO'
    $upCap = Invoke-KitCapture -FilePath $curl -ArgumentList @('-sS', '-X', 'POST', '-F', "image=@$inputFull", '-F', 'type=input', '-F', 'overwrite=true', $uploadUrl) -MergeStderr
    if ($upCap.ExitCode -ne 0) { throw "ComfyUI input upload failed (curl exit $($upCap.ExitCode)): $($upCap.Output)" }
    try {
        $uploadJson = $upCap.Output | ConvertFrom-Json
    } catch {
        throw "ComfyUI input upload returned non-JSON: $($upCap.Output)"
    }
    $uploadedName = [string]$uploadJson.name
    if (-not $uploadedName) { throw "ComfyUI input upload returned no filename: $($upCap.Output)" }
    Write-KitLog "Uploaded image as: $uploadedName" 'INFO'
    return $uploadedName
}

function Resolve-BridgeTemplatePath {
    param(
        [Parameter(Mandatory = $true)][string]$Kind,
        [Parameter(Mandatory = $true)][string]$Variant,
        [string]$ExplicitPath = '',
        [Parameter(Mandatory = $true)][string]$RepoRoot
    )
    if (-not [string]::IsNullOrWhiteSpace($ExplicitPath)) {
        $resolved = [System.IO.Path]::GetFullPath($ExplicitPath)
        if (-not (Test-Path -LiteralPath $resolved)) { throw "Workflow not found: $resolved" }
        return $resolved
    }
    if ($Variant -eq 'full') {
        if ($Kind -eq 't2i') { $fileName = 'image_qwen_image_2_1_t2i.json' } else { $fileName = 'image_qwen_image_2_1_image_edit.json' }
        $bundled = Join-Path (Join-Path $RepoRoot 'workflows') $fileName
        if (Test-Path -LiteralPath $bundled) { return $bundled }
        throw "Bundled official full Qwen workflow '$fileName' was not found in the kit's workflows folder."
    }
    if ($Kind -eq 't2i') { $fileName = 'image_qwen_image_2_1_turbo_t2i.json' } else { $fileName = 'image_qwen_image_2_1_turbo_image_edit.json' }
    $bundledTurbo = Join-Path (Join-Path $RepoRoot 'workflows') $fileName
    if (-not (Test-Path -LiteralPath $bundledTurbo)) { throw "Bundled Turbo workflow not found: $bundledTurbo" }
    return $bundledTurbo
}

function Invoke-BridgeMain {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $config = Read-KitConfig

    if (-not $LocalOnly -and [string]::IsNullOrWhiteSpace($ProjectId)) {
        throw 'ProjectId is required unless -LocalOnly is set.'
    }
    if ($Kind -eq 'edit' -and [string]::IsNullOrWhiteSpace($InputImage)) {
        throw 'InputImage is required for -Kind edit.'
    }
    if (-not [string]::IsNullOrWhiteSpace($Aspect)) { $null = Get-KitAspectOption -Aspect $Aspect }
    if ($Megapixels -lt 0) { throw 'Megapixels must be zero (keep workflow value) or a positive number.' }
    if ($Steps -lt 0) { throw 'Steps must be zero (keep workflow value) or a positive number.' }
    if ($Steps -gt 0 -and $Variant -eq 'turbo') {
        throw 'Turbo uses a fixed 8-step ManualSigmas schedule and cannot change steps. Use -Variant full (optionally with -Steps) or pass a custom full workflow via -WorkflowPath.'
    }

    $comfy = $null
    if ($config -and $config.comfyExe -and (Test-Path -LiteralPath $config.comfyExe)) { $comfy = [string]$config.comfyExe }
    if (-not $comfy) { $comfy = Find-KitTool 'comfy' }
    if (-not $comfy) { throw 'comfy-cli not found. Run scripts\bootstrap.ps1 first.' }

    $dreamina = $null
    if ($config -and $config.dreaminaExe -and (Test-Path -LiteralPath $config.dreaminaExe)) { $dreamina = [string]$config.dreaminaExe }
    if (-not $dreamina) { $dreamina = Find-KitTool 'dreamina-canvas' }
    if (-not $LocalOnly -and -not $dreamina) { throw 'dreamina-canvas not found. Run scripts\bootstrap.ps1 first.' }

    if ([string]::IsNullOrWhiteSpace($ComfyUrl)) {
        if ($config -and $config.comfyUrl) { $ComfyUrl = [string]$config.comfyUrl } else { $ComfyUrl = 'http://127.0.0.1:8188' }
    }

    $workspace = $ComfyWorkspace
    if (-not $workspace -and $config -and $config.comfyWorkspace) { $workspace = [string]$config.comfyWorkspace }
    if (-not $workspace) {
        $cap = Invoke-KitCapture -FilePath $comfy -ArgumentList @('--json', 'which')
        if ($cap.ExitCode -eq 0) {
            try {
                $which = $cap.Output | ConvertFrom-Json
                if ($which.ok -and $which.data -and $which.data.exists) { $workspace = [string]$which.data.workspace_path }
            } catch { }
        }
    }

    # Ensure ComfyUI is reachable, auto-starting from the configured workspace when needed.
    if (-not (Test-KitComfyServer -BaseUrl $ComfyUrl)) {
        if ($NoAutoStart) { throw "ComfyUI is not reachable at $ComfyUrl." }
        if (-not $workspace) { throw "ComfyUI is not reachable at $ComfyUrl and the ComfyUI workspace is unknown. Run scripts\bootstrap.ps1 first." }
        Write-KitLog "ComfyUI is not reachable at $ComfyUrl; starting it in the background..." 'INFO'
        $launchArgs = @('--workspace', $workspace, '--skip-prompt', 'launch', '--background')
        & $comfy @launchArgs 2>&1 | ForEach-Object { Write-KitLog ([string]$_) 'INFO' }
        if ($LASTEXITCODE -ne 0) { throw "Failed to launch ComfyUI (exit $LASTEXITCODE)." }
        $deadline = (Get-Date).AddSeconds(180)
        while ((Get-Date) -lt $deadline) {
            if (Test-KitComfyServer -BaseUrl $ComfyUrl) { break }
            Start-Sleep -Seconds 2
        }
        if (-not (Test-KitComfyServer -BaseUrl $ComfyUrl)) {
            throw "ComfyUI did not become ready at $ComfyUrl within 180 seconds."
        }
    }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $suffix = [guid]::NewGuid().ToString('N').Substring(0, 8)
    if ([string]::IsNullOrWhiteSpace($Title)) {
        $Title = "ComfyUI $Kind $stamp"
    }

    $uploadedImageName = ''
    $uploadedReferenceName = ''
    if ($Kind -eq 'edit') {
        $uploadedImageName = Send-BridgeImageUpload -FilePath $InputImage -BaseUrl $ComfyUrl
        if (-not [string]::IsNullOrWhiteSpace($ReferenceImage)) {
            $uploadedReferenceName = Send-BridgeImageUpload -FilePath $ReferenceImage -BaseUrl $ComfyUrl
        }
    }

    $WorkflowPath = Resolve-BridgeTemplatePath -Kind $Kind -Variant $Variant -ExplicitPath $WorkflowPath -RepoRoot $repoRoot
    Write-KitLog "Using $Variant workflow: $WorkflowPath" 'INFO'

    $runDir = Join-Path (Get-KitStateDir) 'runs'
    Ensure-KitDirectory -Path $runDir
    $baseName = "$stamp-$Kind-$suffix"
    $preparedPath = Join-Path $runDir "$baseName.workflow.json"
    $stdoutLog = Join-Path $runDir "$baseName.stdout.ndjson"
    $stderrLog = Join-Path $runDir "$baseName.stderr.log"

    Resolve-BridgeWorkflow -TemplatePath $WorkflowPath -Kind $Kind -Prompt $Prompt -OutputPath $preparedPath `
        -Aspect $Aspect -Megapixels $Megapixels -Steps $Steps -UploadedImageName $uploadedImageName -UploadedReferenceName $uploadedReferenceName
    Write-KitLog "Prepared workflow: $preparedPath" 'INFO'

    $comfyArgs = @()
    if ($workspace) { $comfyArgs += @('--workspace', $workspace) }
    $comfyArgs += @('run', '--workflow', $preparedPath, '--wait', '--json', '--timeout', [string]$TimeoutSeconds, '--output-node-ids', '461')

    Write-KitLog "Running local ComfyUI workflow ($Kind/$Variant)..." 'INFO'
    & $comfy @comfyArgs 2> $stderrLog | Out-File -FilePath $stdoutLog -Encoding utf8
    $runExit = $LASTEXITCODE

    # Parse NDJSON events and the final envelope.
    $promptId = $null
    $envelope = $null
    if (Test-Path -LiteralPath $stdoutLog) {
        foreach ($line in [System.IO.File]::ReadAllLines($stdoutLog, [System.Text.Encoding]::UTF8)) {
            $trimmed = $line.Trim()
            if (-not $trimmed.StartsWith('{')) { continue }
            try { $obj = $trimmed | ConvertFrom-Json } catch { continue }
            $props = @($obj.PSObject.Properties.Name)
            if ($props -contains 'schema' -and $obj.schema -eq 'envelope/1') { $envelope = $obj }
            if ($props -contains 'type' -and $obj.type -eq 'envelope') { $envelope = $obj }
            if ($props -contains 'prompt_id' -and $obj.prompt_id) { $promptId = [string]$obj.prompt_id }
            if ($props -contains 'data' -and $obj.data -and (@($obj.data.PSObject.Properties.Name) -contains 'prompt_id') -and $obj.data.prompt_id) {
                $promptId = [string]$obj.data.prompt_id
            }
        }
    }

    if ($envelope -and $envelope.ok -eq $false) {
        $errMsg = 'ComfyUI workflow failed.'
        if ($envelope.error -and $envelope.error.message) { $errMsg = [string]$envelope.error.message }
        throw "$errMsg Exit=$runExit. Logs: $stdoutLog ; $stderrLog"
    }
    if ($runExit -ne 0) {
        throw "ComfyUI workflow failed (exit $runExit). Logs: $stdoutLog ; $stderrLog"
    }
    if (-not $promptId -and $envelope -and $envelope.data -and (@($envelope.data.PSObject.Properties.Name) -contains 'prompt_id')) {
        $promptId = [string]$envelope.data.prompt_id
    }
    if (-not $promptId) {
        throw "ComfyUI completed but no prompt_id was found in output. Log: $stdoutLog"
    }

    $outputUrl = $null
    if ($envelope -and $envelope.data -and (@($envelope.data.PSObject.Properties.Name) -contains 'outputs')) {
        foreach ($o in @($envelope.data.outputs)) {
            $u = $null
            if ($o -is [string]) { $u = $o }
            elseif ($o -and (@($o.PSObject.Properties.Name) -contains 'url')) { $u = [string]$o.url }
            if ($u -and $u -match '^https?://' -and $u -notmatch 'type=temp') { $outputUrl = $u; break }
        }
    }
    if (-not $outputUrl) {
        # Read-only fallback query for the terminal job status.
        $statusArgs = @()
        $statusArgs += @('--json')
        if ($workspace) { $statusArgs += @('--workspace', $workspace) }
        $statusArgs += @('jobs', 'status', $promptId, '--where', 'local')
        $cap = Invoke-KitCapture -FilePath $comfy -ArgumentList $statusArgs
        if ($cap.Output) {
            try {
                $statusJson = $cap.Output | ConvertFrom-Json
                if ($statusJson.ok -and $statusJson.data -and (@($statusJson.data.PSObject.Properties.Name) -contains 'outputs')) {
                    foreach ($o in @($statusJson.data.outputs)) {
                        $u = $null
                        if ($o -is [string]) { $u = $o }
                        elseif ($o -and (@($o.PSObject.Properties.Name) -contains 'url')) { $u = [string]$o.url }
                        if ($u -and $u -match '^https?://' -and $u -notmatch 'type=temp') { $outputUrl = $u; break }
                    }
                }
            } catch { }
        }
    }
    if (-not $outputUrl) {
        throw "Workflow completed (prompt_id=$promptId) but no saved output image URL was found. Log: $stdoutLog"
    }

    if ([string]::IsNullOrWhiteSpace($OutputDir)) {
        if ($config -and $config.outputDir) { $OutputDir = [string]$config.outputDir }
        else { $OutputDir = Join-Path $env:USERPROFILE 'comfy-dreamina-kit\outputs' }
    }
    Ensure-KitDirectory -Path $OutputDir
    $localPath = Join-Path $OutputDir ("{0}-{1}-{2}.png" -f $Kind, $stamp, $promptId.Substring(0, [Math]::Min(8, $promptId.Length)))
    Write-KitLog "Downloading output image: $outputUrl" 'INFO'
    try {
        Invoke-WebRequest -Uri $outputUrl -OutFile $localPath -UseBasicParsing -TimeoutSec 180
    } catch {
        throw "Failed to download ComfyUI output: $($_.Exception.Message)"
    }
    if (-not ((Test-Path -LiteralPath $localPath) -and ((Get-Item -LiteralPath $localPath).Length -gt 0))) {
        throw "Downloaded output file is missing or empty: $localPath"
    }
    Write-KitLog "Saved image: $localPath" 'INFO'

    $resourceId = $null
    $nodeId = $null
    if (-not $LocalOnly) {
        Write-KitLog "Uploading image to Dreamina Canvas project $ProjectId ..." 'INFO'
        $uploadCap = Invoke-KitCapture -FilePath $dreamina -ArgumentList @('resource', 'upload', '--project-id', $ProjectId, '--file', $localPath, '--name', $Title) -MergeStderr
        if ($uploadCap.ExitCode -ne 0) {
            throw "Dreamina upload failed (exit $($uploadCap.ExitCode)): $($uploadCap.Output)"
        }
        $uploadJson = $null
        try { $uploadJson = $uploadCap.Output | ConvertFrom-Json } catch { throw "Dreamina upload returned non-JSON: $($uploadCap.Output)" }
        if (-not $uploadJson.ok) { throw "Dreamina upload failed: $(Get-BridgeErrorText -Json $uploadJson)" }
        $resourceId = [string]$uploadJson.data.resourceId
        if (-not $resourceId) { throw "Dreamina upload succeeded but returned no resourceId: $($uploadCap.Output)" }

        Write-KitLog "Creating Dreamina Canvas image node..." 'INFO'
        $nodeCap = Invoke-KitCapture -FilePath $dreamina -ArgumentList @('node', 'create', 'image', '--project-id', $ProjectId, '--title', $Title, '--resource-id', $resourceId, '--import-kind', 'local_upload') -MergeStderr
        if ($nodeCap.ExitCode -ne 0) {
            throw "Dreamina node create failed (exit $($nodeCap.ExitCode)): $($nodeCap.Output). Uploaded resourceId=$resourceId ; image=$localPath"
        }
        $nodeJson = $null
        try { $nodeJson = $nodeCap.Output | ConvertFrom-Json } catch { throw "Dreamina node create returned non-JSON: $($nodeCap.Output). Uploaded resourceId=$resourceId ; image=$localPath" }
        if (-not $nodeJson.ok) { throw "Dreamina node create failed: $(Get-BridgeErrorText -Json $nodeJson). Uploaded resourceId=$resourceId ; image=$localPath" }
        $nodeId = [string]$nodeJson.data.node.nodeId
        if (-not $nodeId) { throw "Dreamina node create succeeded but returned no nodeId: $($nodeCap.Output)" }
    }

    $result = [ordered]@{
        ok             = $true
        kind           = $Kind
        variant        = $Variant
        prompt_id      = $promptId
        image_path     = $localPath
        title          = $Title
        project_id     = if ($LocalOnly) { $null } else { $ProjectId }
        resource_id    = $resourceId
        node_id        = $nodeId
        source_workflow = $WorkflowPath
        workflow_path  = $preparedPath
        log_path       = $stdoutLog
    }
    return $result
}

try {
    $result = Invoke-BridgeMain
    $result | ConvertTo-Json -Depth 8
    exit 0
} catch {
    Write-KitLog ("Bridge failed: " + $_.Exception.Message) 'ERROR'
    exit 1
}
