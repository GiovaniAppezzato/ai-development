param(
  [Parameter(Mandatory = $true)][string]$Url,
  [int]$Seconds = 10,
  [int]$Width = 1440,
  [int]$Height = 900,
  [switch]$Mobile,
  [string]$Action = '',
  [int]$ActionAt = 5,
  [string]$Action2 = '',
  [int]$Action2At = 9,
  [string]$Shot = '',
  [string]$Check = '',
  [int]$Port = 9333,
  [string]$Chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe',
  [string]$NetworkFilter = ''
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Read-Script([string]$value) {
  if ($value -like 'file:*') { return Get-Content -Raw -Encoding UTF8 $value.Substring(5) }
  return $value
}

$Action = Read-Script $Action
$Action2 = Read-Script $Action2
$Check = Read-Script $Check

$profileDir = Join-Path $env:TEMP ('cdp-profile-' + (Get-Random))
$chromeProcess = Start-Process $Chrome -ArgumentList '--headless=new', '--disable-gpu', "--remote-debugging-port=$Port", "--user-data-dir=$profileDir", 'about:blank' -PassThru

try {
  $target = $null
  for ($i = 0; $i -lt 30 -and -not $target; $i++) {
    try { $target = Invoke-RestMethod -Method Put -Uri "http://127.0.0.1:$Port/json/new?about:blank" } catch { Start-Sleep -Milliseconds 300 }
  }
  if (-not $target) { throw 'Chrome did not open the DevTools port.' }

  $socket = New-Object System.Net.WebSockets.ClientWebSocket
  $socket.ConnectAsync([Uri]$target.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()

  $script:messageId = 0
  function Send([string]$method, $params) {
    $script:messageId++
    $json = @{ id = $script:messageId; method = $method; params = $params } | ConvertTo-Json -Depth 10 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    $socket.SendAsync([ArraySegment[byte]]$bytes, 'Text', $true, [Threading.CancellationToken]::None).Wait()
    return $script:messageId
  }

  [void](Send 'Runtime.enable' @{})
  [void](Send 'Log.enable' @{})
  [void](Send 'Network.enable' @{})
  [void](Send 'Emulation.setDeviceMetricsOverride' @{ width = $Width; height = $Height; deviceScaleFactor = 1; mobile = [bool]$Mobile })
  [void](Send 'Page.navigate' @{ url = $Url })

  $buffer = New-Object byte[] 8388608
  $message = New-Object Text.StringBuilder
  $pending = $null
  $start = Get-Date
  $actionDone = $false
  $action2Done = $false
  $shotId = -1
  $checkId = -1

  while ($true) {
    $elapsed = ((Get-Date) - $start).TotalSeconds

    if ($Action -and -not $actionDone -and $elapsed -ge $ActionAt) { [void](Send 'Runtime.evaluate' @{ expression = $Action; awaitPromise = $true }); $actionDone = $true }
    if ($Action2 -and -not $action2Done -and $elapsed -ge $Action2At) { [void](Send 'Runtime.evaluate' @{ expression = $Action2; awaitPromise = $true }); $action2Done = $true }
    if ($elapsed -ge $Seconds) {
      if ($Shot -and $shotId -lt 0) { $shotId = Send 'Page.captureScreenshot' @{ format = 'png' } }
      elseif ($Check -and $checkId -lt 0 -and (-not $Shot -or $shotId -eq 0)) { $checkId = Send 'Runtime.evaluate' @{ expression = $Check; returnByValue = $true; awaitPromise = $true } }
      elseif ((-not $Shot -or $shotId -eq 0) -and (-not $Check -or $checkId -eq 0)) { break }
    }
    if ($elapsed -ge $Seconds + 15) { 'TIMEOUT waiting for the screenshot or check'; break }

    if ($null -eq $pending) { $pending = $socket.ReceiveAsync([ArraySegment[byte]]$buffer, [Threading.CancellationToken]::None) }
    if (-not $pending.Wait(250)) { continue }
    $result = $pending.Result
    $pending = $null
    [void]$message.Append([Text.Encoding]::UTF8.GetString($buffer, 0, $result.Count))
    if (-not $result.EndOfMessage) { continue }

    $event = $message.ToString() | ConvertFrom-Json
    [void]$message.Clear()

    if ($event.id -eq $shotId) {
      [IO.File]::WriteAllBytes($Shot, [Convert]::FromBase64String($event.result.data))
      'SHOT ' + $Shot
      $shotId = 0
      continue
    }
    if ($event.id -eq $checkId) {
      'CHECK ' + ($event.result.result.value | ConvertTo-Json -Compress -Depth 10)
      $checkId = 0
      continue
    }

    switch ($event.method) {
      'Runtime.consoleAPICalled' { 'console.' + $event.params.type + ': ' + (($event.params.args | ForEach-Object { if ($null -ne $_.value) { $_.value } else { $_.description } }) -join ' ') }
      'Runtime.exceptionThrown' { 'EXCEPTION: ' + $event.params.exceptionDetails.exception.description }
      'Log.entryAdded' { 'log.' + $event.params.entry.level + ': ' + $event.params.entry.text + ' ' + $event.params.entry.url }
      'Network.requestWillBeSent' { if ($NetworkFilter -and $event.params.request.url -match $NetworkFilter) { 'REQUEST ' + $event.params.request.method + ' ' + $event.params.request.url } }
      'Network.responseReceived' { if ($NetworkFilter -and $event.params.response.url -match $NetworkFilter) { 'RESPONSE ' + $event.params.response.status + ' ' + $event.params.response.url + ' fromServiceWorker=' + $event.params.response.fromServiceWorker } }
      'Network.loadingFailed' { 'FAILED ' + $event.params.errorText + ' ' + $event.params.type }
    }
  }
} finally {
  Stop-Process -Id $chromeProcess.Id -Force -ErrorAction SilentlyContinue
  Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" | Where-Object { $_.CommandLine -like "*$profileDir*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 500
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
}
