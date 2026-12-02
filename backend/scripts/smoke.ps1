# DNK Radio backend — manual smoke test (Invoke-RestMethod / Invoke-WebRequest)
# Boots the real server on http://127.0.0.1:8080 with a fresh SQLite DB and walks
# the main contract flows. Writes the transcript to 05-qa/backend-smoke.log.
param(
  [string]$BaseUrl = 'http://127.0.0.1:8080',
  [switch]$UseRunningServer
)
$ErrorActionPreference = 'Stop'

$backend = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$root = (Resolve-Path (Join-Path $backend '..\..')).Path
$qaDir = Join-Path $root '05-qa'
$dataDir = Join-Path $backend 'data'
$logPath = Join-Path $qaDir 'backend-smoke.log'
$serverOut = Join-Path $dataDir 'smoke-server.log'
$serverErr = Join-Path $dataDir 'smoke-server.err.log'
$base = $BaseUrl.TrimEnd('/')
$suffix = (Get-Date).ToUniversalTime().ToString('HHmmss')

New-Item -ItemType Directory -Force -Path $qaDir, $dataDir | Out-Null
if (-not $UseRunningServer) {
  Remove-Item (Join-Path $dataDir 'dnk.db'), (Join-Path $dataDir 'dnk.db-wal'), (Join-Path $dataDir 'dnk.db-shm') -Force -ErrorAction SilentlyContinue
  Remove-Item (Join-Path $dataDir 'uploads') -Recurse -Force -ErrorAction SilentlyContinue
}

$node = $env:NODE
if (-not $node) { $node = 'node' }
$nodeVersion = (& $node --version) -join ''

$script:lines = New-Object System.Collections.Generic.List[string]
$script:step = 0
$script:ok = 0
$script:bad = 0

function Invoke-Api {
  param(
    [string]$Method,
    [string]$Path,
    $Body = $null,
    [string]$Token = '',
    [hashtable]$ExtraHeaders = @{}
  )
  $uri = "$base$Path"
  $headers = @{}
  foreach ($key in $ExtraHeaders.Keys) { $headers[$key] = $ExtraHeaders[$key] }
  if ($Token) { $headers['Authorization'] = "Bearer $Token" }
  $json = $null
  if ($null -ne $Body) {
    $json = $Body | ConvertTo-Json -Depth 10 -Compress
    $headers['Content-Type'] = 'application/json'
  }

  $status = 0
  $respText = ''
  try {
    if ($null -ne $json) {
      $response = Invoke-WebRequest -Method $Method -Uri $uri -Headers $headers -Body $json -UseBasicParsing -TimeoutSec 25
    } else {
      $response = Invoke-WebRequest -Method $Method -Uri $uri -Headers $headers -UseBasicParsing -TimeoutSec 25
    }
    $status = [int]$response.StatusCode
    $respText = $response.Content
  } catch {
    $exception = $_.Exception
    # Windows PowerShell 5.1: the response body is exposed via ErrorDetails;
    # fall back to the raw response stream if it is not populated.
    if ($_.ErrorDetails -and $_.ErrorDetails.Message) {
      $respText = [string]$_.ErrorDetails.Message
    }
    if ($exception.Response) {
      try { $status = [int]$exception.Response.StatusCode } catch { $status = -1 }
    }
    if (-not $respText) {
      try {
        $stream = $exception.Response.GetResponseStream()
        if ($stream) {
          $reader = New-Object System.IO.StreamReader($stream)
          $respText = $reader.ReadToEnd()
        }
      } catch { $respText = $exception.Message }
    }
    if (-not $respText) { $respText = $exception.Message }
    if (-not $status -or $status -eq 0) { $status = -1 }
  }

  $script:step++
  if ($status -ge 200 -and $status -lt 300) { $script:ok++ } else { $script:bad++ }
  $display = [string]$respText
  if ($display.Length -gt 900) { $display = $display.Substring(0, 900) + '…(truncated)' }
  $bodyLine = ''
  if ($null -ne $json) { $bodyLine = "  request: $json" }
  $script:lines.Add(("### [{0}] {1} {2} -> {3}{4}`n{5}" -f $script:step, $Method, $Path, $status, $(if ($bodyLine) { "`n$bodyLine" } else { '' }), $display))
  Write-Host ("[{0,3}] {1,-6} {2,-58} -> {3}" -f $script:step, $Method, $Path, $status)
  return $respText
}

function As-Json([string]$text) {
  if (-not $text) { return $null }
  try { return ($text | ConvertFrom-Json) } catch { return $null }
}

$server = $null
try {
  if (-not $UseRunningServer) {
    $server = Start-Process -FilePath $node -ArgumentList 'src/main.ts' -WorkingDirectory $backend -PassThru -NoNewWindow `
      -RedirectStandardOutput $serverOut -RedirectStandardError $serverErr
  }

  $ready = $false
  for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Milliseconds 500
    try {
      $health = Invoke-RestMethod -Uri "$base/api/v1/health" -TimeoutSec 2
      if ($health.ok) { $ready = $true; break }
    } catch { }
  }
  if (-not $ready) {
    throw "Server failed to become healthy. stderr: $(Get-Content $serverErr -ErrorAction SilentlyContinue | Select-Object -Last 20)"
  }
  Write-Host "Server healthy; smoke sequence starting."

  # ---- system ----
  $health = As-Json (Invoke-Api 'GET' '/api/v1/health')
  $time = As-Json (Invoke-Api 'GET' '/api/v1/time')
  $config = As-Json (Invoke-Api 'GET' '/api/v1/config')
  $legal = As-Json (Invoke-Api 'GET' '/api/v1/legal/disclaimer')
  $packages = As-Json (Invoke-Api 'GET' '/api/v1/wallet/packages')
  $catalog = As-Json (Invoke-Api 'GET' '/api/v1/gifts/catalog')
  $rooms0 = As-Json (Invoke-Api 'GET' '/api/v1/rooms')

  # ---- auth: both seeded admins ----
  $admin = As-Json (Invoke-Api 'POST' '/api/v1/auth/admin/login' @{ username = 'thuyduy'; password = 'Dnk@ThuyDuy2026'; deviceId = 'smoke-admin-thuyduy' })
  $adminToken = $admin.accessToken
  $admin2 = As-Json (Invoke-Api 'POST' '/api/v1/auth/admin/login' @{ username = 'chubosua'; password = 'Dnk@ChuBoSua2026'; deviceId = 'smoke-admin-chubosua' })
  $admin2Token = $admin2.accessToken
  $badLogin = As-Json (Invoke-Api 'POST' '/api/v1/auth/admin/login' @{ username = 'thuyduy'; password = 'wrong-password'; deviceId = 'smoke-wrong' })

  # ---- dev login ----
  $dj = As-Json (Invoke-Api 'POST' '/api/v1/auth/dev-login' @{ email = "smoke.$suffix.dj@dnk.test"; displayName = 'Smoke DJ'; deviceId = 'smoke-dj-device'; platform = 'web' })
  $djToken = $dj.accessToken
  $listener = As-Json (Invoke-Api 'POST' '/api/v1/auth/dev-login' @{ email = "smoke.$suffix.listener@dnk.test"; displayName = 'Smoke Listener'; deviceId = 'smoke-listener-device'; platform = 'android' })
  $listenerToken = $listener.accessToken
  $me = As-Json (Invoke-Api 'GET' '/api/v1/auth/me' -Token $listenerToken)
  $patched = As-Json (Invoke-Api 'PATCH' '/api/v1/users/me' @{ bio = 'Nghe nhạc mỗi đêm.' } -Token $listenerToken)

  # ---- media upload (JSON base64, 1x1 PNG) ----
  $pngBase64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='
  $upload = As-Json (Invoke-Api 'POST' '/api/v1/media' @{ dataBase64 = $pngBase64; mimeType = 'image/png'; purpose = 'avatar' } -Token $listenerToken)
  $uploadUrl = $upload.url
  $patchedAvatar = As-Json (Invoke-Api 'PATCH' '/api/v1/users/me' @{ avatarUrl = $uploadUrl } -Token $listenerToken)
  $uploadPath = ([System.Uri]$uploadUrl).PathAndQuery
  $staticFile = Invoke-Api 'GET' $uploadPath

  # ---- rooms & presence ----
  $room = As-Json (Invoke-Api 'POST' '/api/v1/rooms' @{ title = 'Đêm nhạc Smoke Test'; topic = 'Nhạc cổ phong'; tags = @('nhaccodien') } -Token $djToken)
  $roomId = $room.id
  $joined = As-Json (Invoke-Api 'POST' "/api/v1/rooms/$roomId/join" $null $listenerToken)
  $viewers = As-Json (Invoke-Api 'GET' "/api/v1/rooms/$roomId/viewers" -Token $djToken)
  $hearts = As-Json (Invoke-Api 'POST' "/api/v1/rooms/$roomId/hearts" @{ count = 12 } -Token $listenerToken)
  $roomDetail = As-Json (Invoke-Api 'GET' "/api/v1/rooms/$roomId" -Token $listenerToken)
  $messages = As-Json (Invoke-Api 'GET' "/api/v1/rooms/$roomId/messages?limit=20" -Token $listenerToken)

  # ---- seats ----
  $seatRequest = As-Json (Invoke-Api 'POST' "/api/v1/rooms/$roomId/seats/0/request" $null $listenerToken)
  $seatAccept = As-Json (Invoke-Api 'POST' "/api/v1/rooms/$roomId/seats/0/accept" @{ userId = $listener.user.id } -Token $djToken)
  $seatMic = As-Json (Invoke-Api 'POST' "/api/v1/rooms/$roomId/seats/0/mic" @{ muted = $true } -Token $listenerToken)

  # ---- wallet: grant + gift ----
  $grant = As-Json (Invoke-Api 'POST' "/api/v1/admin/users/$($listener.user.id)/diamonds" @{ amount = 500; note = 'Smoke test grant' } -Token $adminToken)
  $walletBefore = As-Json (Invoke-Api 'GET' '/api/v1/wallet' -Token $listenerToken)
  $giftHeaders = @{ 'Idempotency-Key' = 'smoke-gift-hangnga-1' }
  $gift = As-Json (Invoke-Api 'POST' "/api/v1/rooms/$roomId/gifts" @{ giftCode = 'hangnga'; receiverId = $dj.user.id } -Token $listenerToken -ExtraHeaders $giftHeaders)
  $giftReplay = As-Json (Invoke-Api 'POST' "/api/v1/rooms/$roomId/gifts" @{ giftCode = 'hangnga'; receiverId = $dj.user.id } -Token $listenerToken -ExtraHeaders $giftHeaders)
  $walletAfter = As-Json (Invoke-Api 'GET' '/api/v1/wallet' -Token $listenerToken)
  $transactions = As-Json (Invoke-Api 'GET' '/api/v1/wallet/transactions?limit=10' -Token $listenerToken)
  $djWallet = As-Json (Invoke-Api 'GET' '/api/v1/wallet' -Token $djToken)
  $topup = As-Json (Invoke-Api 'POST' '/api/v1/wallet/topup' @{ packageId = 'p_60'; method = 'demo'; idempotencyKey = 'smoke-topup-1' } -Token $listenerToken)
  $topupReplay = As-Json (Invoke-Api 'POST' '/api/v1/wallet/topup' @{ packageId = 'p_60'; method = 'demo'; idempotencyKey = 'smoke-topup-1' } -Token $listenerToken)
  $order = As-Json (Invoke-Api 'GET' "/api/v1/wallet/orders/$($topup.order.id)" -Token $listenerToken)

  # ---- social ----
  $post = As-Json (Invoke-Api 'POST' '/api/v1/posts' @{ content = 'Smoke test: đêm nay phòng Hằng Nga nhé!'; mood = 'chill' } -Token $listenerToken)
  $postId = $post.id
  $like = As-Json (Invoke-Api 'POST' "/api/v1/posts/$postId/like" $null $djToken)
  $comment = As-Json (Invoke-Api 'POST' "/api/v1/posts/$postId/comments" @{ content = 'Hẹn gặp tối nay!' } -Token $djToken)
  $feed = As-Json (Invoke-Api 'GET' '/api/v1/feed?limit=5' -Token $djToken)
  $follow = As-Json (Invoke-Api 'POST' "/api/v1/users/$($dj.user.id)/follow" $null $listenerToken)
  $profile = As-Json (Invoke-Api 'GET' "/api/v1/users/$($dj.user.id)" -Token $listenerToken)
  $search = As-Json (Invoke-Api 'GET' '/api/v1/users/search?q=smoke' -Token $listenerToken)
  $followLive = As-Json (Invoke-Api 'GET' '/api/v1/users/following/live' -Token $listenerToken)
  $notifications = As-Json (Invoke-Api 'GET' '/api/v1/notifications?limit=10' -Token $djToken)
  $markRead = As-Json (Invoke-Api 'POST' '/api/v1/notifications/read' @{ all = $true } -Token $djToken)

  # ---- leaderboard + ghost mode ----
  $leaderboard = As-Json (Invoke-Api 'GET' '/api/v1/rooms/leaderboard?period=live&limit=5')
  $ghostOn = As-Json (Invoke-Api 'POST' '/api/v1/admin/ghost-mode' @{ enabled = $true } -Token $adminToken)
  $ghostJoin = As-Json (Invoke-Api 'POST' "/api/v1/rooms/$roomId/join" $null $adminToken)
  $roomAfterGhost = As-Json (Invoke-Api 'GET' "/api/v1/rooms/$roomId" -Token $adminToken)

  # ---- reports ----
  $report = As-Json (Invoke-Api 'POST' '/api/v1/reports' @{ targetType = 'user'; targetId = $dj.user.id; reason = 'spam'; description = 'Spam link trong phòng' } -Token $listenerToken)
  $reportId = $report.report.id
  $adminReports = As-Json (Invoke-Api 'GET' '/api/v1/admin/reports?status=pending' -Token $adminToken)
  $resolve = As-Json (Invoke-Api 'POST' "/api/v1/admin/reports/$reportId/resolve" @{ status = 'resolved'; action = 'warn'; note = 'Cảnh cáo lần đầu' } -Token $adminToken)
  $feedback = As-Json (Invoke-Api 'POST' '/api/v1/feedback' @{ subject = 'Smoke feedback'; content = 'Âm thanh ổn định.' } -Token $listenerToken)
  $adminFeedback = As-Json (Invoke-Api 'GET' '/api/v1/admin/feedback?limit=5' -Token $adminToken)

  # ---- admin control room ----
  $stats = As-Json (Invoke-Api 'GET' '/api/v1/admin/stats' -Token $adminToken)
  $adminUsers = As-Json (Invoke-Api 'GET' '/api/v1/admin/users?q=smoke&limit=10' -Token $adminToken)
  $liveRooms = As-Json (Invoke-Api 'GET' '/api/v1/admin/live-rooms' -Token $adminToken)
  $banTarget = As-Json (Invoke-Api 'POST' '/api/v1/auth/dev-login' @{ email = "smoke.$suffix.ban@dnk.test"; deviceId = 'smoke-ban-device' })
  $ban = As-Json (Invoke-Api 'POST' "/api/v1/admin/users/$($banTarget.user.id)/ban" @{ reason = 'Spam'; permanent = $true } -Token $adminToken)
  $bannedMe = As-Json (Invoke-Api 'GET' '/api/v1/auth/me' -Token $banTarget.accessToken)
  $unban = As-Json (Invoke-Api 'POST' "/api/v1/admin/users/$($banTarget.user.id)/unban" $null $adminToken)

  # ---- force stop stream ----
  $stop = As-Json (Invoke-Api 'POST' "/api/v1/rooms/$roomId/admin-stop" @{ reason = 'Vi phạm quy định cộng đồng' } -Token $adminToken)
  $stopAgain = As-Json (Invoke-Api 'POST' "/api/v1/rooms/$roomId/admin-stop" @{ reason = 'Vi phạm quy định cộng đồng' } -Token $adminToken)
  $roomEnded = As-Json (Invoke-Api 'GET' "/api/v1/rooms/$roomId" -Token $djToken)
  $djNotifications = As-Json (Invoke-Api 'GET' '/api/v1/notifications?limit=20' -Token $djToken)

  # ---- auth lifecycle ----
  $refresh = As-Json (Invoke-Api 'POST' '/api/v1/auth/refresh' @{ refreshToken = $listener.refreshToken })
  $newToken = $refresh.accessToken
  $meAfterRefresh = As-Json (Invoke-Api 'GET' '/api/v1/auth/me' -Token $newToken)
  $logout = As-Json (Invoke-Api 'POST' '/api/v1/auth/logout' @{ refreshToken = $refresh.refreshToken } -Token $newToken)
  $refreshAfterLogout = As-Json (Invoke-Api 'POST' '/api/v1/auth/refresh' @{ refreshToken = $refresh.refreshToken })
  $preflight = Invoke-Api 'OPTIONS' '/api/v1/rooms'
  $finalHealth = As-Json (Invoke-Api 'GET' '/api/v1/health')

  # ---- assertions on the captured data (fail the script if something is off) ----
  $failures = New-Object System.Collections.Generic.List[string]
  if (-not $health.ok) { $failures.Add('health.ok false') }
  if ($time.serverTimeMs -lt 1700000000000) { $failures.Add('server time not epoch ms') }
  $hangnga = $config.gifts | Where-Object { $_.code -eq 'hangnga' }
  if (-not $hangnga) { $failures.Add('missing hangnga gift') }
  if ($hangnga.soundUrl -ne '/assets/audio/chang_e_moon.wav') { $failures.Add('hangnga soundUrl wrong') }
  if ($legal.title -ne 'TUYÊN BỐ MIỄN TRỪ TRÁCH NHIỆM CỦA DNK RADIO') { $failures.Add('legal title wrong') }
  if ($legal.sections.Count -ne 4) { $failures.Add('legal sections count wrong') }
  if ($legal.sections[0].heading -ne 'Trách nhiệm Nội dung Người dùng (UGC)') { $failures.Add('legal section 1 heading wrong') }
  if (-not $adminToken) { $failures.Add('admin login failed') }
  if (-not $admin2Token) { $failures.Add('second admin login failed') }
  if ($badLogin.error.code -ne 'UNAUTHORIZED') { $failures.Add('bad admin login not rejected') }
  if (-not $listenerToken) { $failures.Add('dev-login failed') }
  if ($room.seats.Count -ne 3) { $failures.Add('room does not have 3 seats') }
  if ($joined.room.listenerCount -ne 1) { $failures.Add('listener count wrong on join') }
  if ($viewers.count -ne 1) { $failures.Add('viewer list wrong') }
  if ($hearts.likeTotal -ne 12) { $failures.Add('hearts not counted') }
  if ($seatRequest.seat.state -ne 'requested') { $failures.Add('seat request failed') }
  if ($seatAccept.seats[0].state -ne 'occupied') { $failures.Add('seat accept failed') }
  if ($seatMic.seat.micMuted -ne $true) { $failures.Add('seat mic failed') }
  if ($gift.event.gift.code -ne 'hangnga') { $failures.Add('gift event wrong') }
  if ($gift.transaction.amount -ne -100) { $failures.Add('gift debit wrong') }
  if ($gift.balance -ne 400) { $failures.Add("gift balance unexpected: $($gift.balance)") }
  if ($giftReplay.event.eventId -ne $gift.event.eventId) { $failures.Add('gift idempotency failed') }
  if ($walletAfter.diamonds -ne 400) { $failures.Add("wallet after gift unexpected: $($walletAfter.diamonds)") }
  if ($djWallet.diamonds -ne 60) { $failures.Add("dj wallet unexpected: $($djWallet.diamonds)") }
  if ($topup.balance -ne 460) { $failures.Add("topup balance unexpected: $($topup.balance)") }
  if ($topupReplay.order.id -ne $topup.order.id) { $failures.Add('topup idempotency failed') }
  if ($like.likeCount -ne 1) { $failures.Add('like failed') }
  if ($comment.postId -ne $postId) { $failures.Add('comment failed') }
  if ($follow.followerCount -ne 1) { $failures.Add('follow failed') }
  if ($uploadUrl -notmatch '^https?://[^/]+/uploads/\d{4}/\d{2}/[0-9a-f-]{36}\.png$') { $failures.Add('upload url not absolute/expected') }
  if ($roomAfterGhost.listenerCount -ne 1) { $failures.Add('ghost admin changed listener count') }
  if ($report.report.status -ne 'pending') { $failures.Add('report not created') }
  if ($resolve.report.status -ne 'resolved') { $failures.Add('report not resolved') }
  if ($ban.ok -ne $true) { $failures.Add('ban failed') }
  if ($bannedMe.error.code -ne 'ACCOUNT_BANNED') { $failures.Add('banned user not blocked') }
  if ($unban.ok -ne $true) { $failures.Add('unban failed') }
  if ($stop.ok -ne $true) { $failures.Add('force stop failed') }
  if ($stopAgain.stoppedAt -ne $stop.stoppedAt) { $failures.Add('force stop not idempotent') }
  if ($roomEnded.status -ne 'ended') { $failures.Add('room not ended after force stop') }
  if (-not ($djNotifications.items | Where-Object { $_.type -eq 'warning' })) { $failures.Add('DJ warning notification missing') }
  if (-not $newToken) { $failures.Add('refresh failed') }
  if ($refreshAfterLogout.error.code -ne 'UNAUTHORIZED') { $failures.Add('logout did not revoke refresh token') }

  $stamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
  $header = @"
DNK Radio backend — MANUAL SMOKE TRANSCRIPT
==========================================
Generated: $stamp
Base URL:  $base       (WS: ws://127.0.0.1:8080/rt)
Server:    node $nodeVersion · src/main.ts · $(if ($UseRunningServer) { "pre-started server on $base" } else { "fresh SQLite data/dnk.db (migrate → seed → listen)" })
Client:    PowerShell $($PSVersionTable.PSVersion) Invoke-WebRequest / Invoke-RestMethod
Admin:     thuyduy / Dnk@ThuyDuy2026   chubosua / Dnk@ChuBoSua2026
Steps:     $script:step requests · $script:ok × 2xx · $script:bad × non-2xx (expected 401/403/404 cases included)

"@
  $verification = if ($failures.Count -eq 0) {
    "## Verification: PASS — all $($script:step) smoke checks matched their expected values.`n"
  } else {
    "## Verification: FAIL`n" + (($failures | ForEach-Object { "- $_" }) -join "`n") + "`n"
  }
  [System.IO.File]::WriteAllText($logPath, $header + ($script:lines -join "`n`n") + "`n`n" + $verification, (New-Object System.Text.UTF8Encoding($false)))
  Write-Host ""
  Write-Host ("Smoke summary: {0} requests, {1} x 2xx, {2} x non-2xx, {3} verification failures" -f $script:step, $script:ok, $script:bad, $failures.Count)
  Write-Host "Transcript: $logPath"
  if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Host "FAIL: $_" }
    exit 1
  }
} finally {
  if ($server -and -not $UseRunningServer -and -not $server.HasExited) {
    try { Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue } catch { }
  }
}
