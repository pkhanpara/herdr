# installed by herdr
# managed by herdr; reinstalling or updating the integration overwrites this file.
# add custom hooks beside this file instead of editing it.
# HERDR_INTEGRATION_ID=qwen-code
# HERDR_INTEGRATION_VERSION=1

param(
    [string]$action = ""
)

if ($action -ne "session") { exit 0 }

$envVar = $env:HERDR_ENV
if ($envVar -ne "1") { exit 0 }

$socketPath = $env:HERDR_SOCKET_PATH
if ([string]::IsNullOrEmpty($socketPath)) { exit 0 }

$paneId = $env:HERDR_PANE_ID
if ([string]::IsNullOrEmpty($paneId)) { exit 0 }

# Read stdin for JSON input
$inputContent = [Console]::In.ReadToEnd()
if ([string]::IsNullOrEmpty($inputContent)) { exit 0 }

try {
    $hookInput = $inputContent | ConvertFrom-Json
} catch {
    exit 0
}

$hookEventName = $hookInput.hook_event_name
$isSubagent = $null -ne $hookInput.agent_id

if ($isSubagent) { exit 0 }

# Map Qwen Code events to Herdr states
$stateMap = @{
    "SessionStart" = "idle"
    "Stop" = "idle"
    "UserPromptSubmit" = "working"
    "PreToolUse" = "working"
    "PostToolUse" = "working"
    "PostToolUseFailure" = "working"
    "SubagentStart" = "working"
    "PermissionRequest" = "blocked"
}

$state = $stateMap[$hookEventName]
if (-not $state) { exit 0 }

$source = "herdr:qwen-code"
$reportSeq = [DateTimeOffset]::Now.ToUnixTimeMilliseconds()
$randomId = Get-Random -Minimum 100000 -Maximum 999999
$requestId = "$source`:$reportSeq`:$randomId"

if ($hookEventName -eq "SessionStart") {
    $sessionId = $hookInput.session_id
    $sessionStartSource = $hookInput.source
    if (-not $sessionStartSource -or $sessionStartSource -eq "") {
        $sessionStartSource = $null
    }

    if ([string]::IsNullOrEmpty($sessionId)) { exit 0 }

    $params = @{
        pane_id = $paneId
        source = $source
        agent = "qwen-code"
        seq = $reportSeq
        agent_session_id = $sessionId
    }
    if ($sessionStartSource) {
        $params.session_start_source = $sessionStartSource
    }

    $request = @{
        id = $requestId
        method = "pane.report_agent_session"
        params = $params
    }
} else {
    $params = @{
        pane_id = $paneId
        source = $source
        agent = "qwen-code"
        state = $state
        seq = $reportSeq
    }

    $request = @{
        id = $requestId
        method = "pane.report_agent"
        params = $params
    }
}

$json = $request | ConvertTo-Json -Depth 10

try {
    $client = New-Object System.Net.Sockets.TcpClient
    $client.Connect($socketPath)
    $stream = $client.GetStream()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json + "`n")
    $stream.Write($bytes, 0, $bytes.Length)
    $stream.Close()
    $client.Close()
} catch {
    # Silently fail
}
