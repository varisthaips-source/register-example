# Registration server — native Windows PowerShell HTTP server, no dependencies.
#
# Run:    powershell -ExecutionPolicy Bypass -File .\server.ps1
# Form:   http://localhost:8080/
# Admin:  http://localhost:8080/admin

param(
  [int]$Port = 8080
)

$ErrorActionPreference = 'Stop'

$root      = Split-Path -Parent $MyInvocation.MyCommand.Definition
$publicDir = Join-Path $root 'public'
$dataDir   = Join-Path $root 'data'
$photosDir = Join-Path $dataDir 'photos'
$dataFile  = Join-Path $dataDir 'registrations.json'

$MaxPhotoBytes = 6MB  # accept up to ~6MB raw (after base64 decode)

if (-not (Test-Path $dataDir))   { New-Item -ItemType Directory -Path $dataDir   | Out-Null }
if (-not (Test-Path $photosDir)) { New-Item -ItemType Directory -Path $photosDir | Out-Null }
if (-not (Test-Path $publicDir)) { New-Item -ItemType Directory -Path $publicDir | Out-Null }
if (-not (Test-Path $dataFile))  { '[]' | Out-File -FilePath $dataFile -Encoding utf8 }

# simple file lock so concurrent posts don't corrupt the json
$lock = New-Object System.Object

function To-JsonArray($list) {
  if ($null -eq $list -or $list.Count -eq 0) { return '[]' }
  $parts = foreach ($i in $list) { ConvertTo-Json -InputObject $i -Depth 5 -Compress }
  return '[' + ($parts -join ',') + ']'
}

# Returns a List[object] — predictable .Count and .Add(), and the
# leading-comma return prevents PowerShell from unwrapping it.
function Read-All {
  $list = New-Object 'System.Collections.Generic.List[object]'
  $raw = Get-Content -Path $dataFile -Raw -Encoding UTF8
  if (-not [string]::IsNullOrWhiteSpace($raw)) {
    $items = $raw | ConvertFrom-Json
    if ($null -ne $items) {
      foreach ($i in @($items)) { [void]$list.Add($i) }
    }
  }
  return ,$list
}

function Write-All($list) {
  $json = To-JsonArray $list
  [System.IO.File]::WriteAllText($dataFile, $json, [System.Text.UTF8Encoding]::new($false))
}

function Send-Json($resp, $statusCode, $obj) {
  $resp.StatusCode = $statusCode
  $resp.ContentType = 'application/json; charset=utf-8'
  $bytes = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $obj -Depth 5 -Compress))
  $resp.ContentLength64 = $bytes.Length
  $resp.OutputStream.Write($bytes, 0, $bytes.Length)
  $resp.OutputStream.Close()
}

function Send-Raw($resp, $statusCode, $contentType, $body) {
  $resp.StatusCode = $statusCode
  $resp.ContentType = $contentType
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
  $resp.ContentLength64 = $bytes.Length
  $resp.OutputStream.Write($bytes, 0, $bytes.Length)
  $resp.OutputStream.Close()
}

function Send-File($resp, $path, $contentType) {
  if (-not (Test-Path $path)) {
    $resp.StatusCode = 404
    $msg = [System.Text.Encoding]::UTF8.GetBytes('Not found')
    $resp.ContentLength64 = $msg.Length
    $resp.OutputStream.Write($msg, 0, $msg.Length)
    $resp.OutputStream.Close()
    return
  }
  $bytes = [System.IO.File]::ReadAllBytes($path)
  $resp.StatusCode = 200
  $resp.ContentType = $contentType
  $resp.Headers.Add('Cache-Control', 'no-cache')
  $resp.ContentLength64 = $bytes.Length
  $resp.OutputStream.Write($bytes, 0, $bytes.Length)
  $resp.OutputStream.Close()
}

function Get-MimeType($path) {
  switch ([System.IO.Path]::GetExtension($path).ToLower()) {
    '.html' { 'text/html; charset=utf-8' }
    '.css'  { 'text/css; charset=utf-8' }
    '.js'   { 'application/javascript; charset=utf-8' }
    '.json' { 'application/json; charset=utf-8' }
    '.svg'  { 'image/svg+xml' }
    '.png'  { 'image/png' }
    '.jpg'  { 'image/jpeg' }
    '.jpeg' { 'image/jpeg' }
    '.ico'  { 'image/x-icon' }
    default { 'application/octet-stream' }
  }
}

function Read-Body($req) {
  $reader = New-Object System.IO.StreamReader($req.InputStream, $req.ContentEncoding)
  $body = $reader.ReadToEnd()
  $reader.Close()
  return $body
}

function Test-Email($s) {
  return $s -match '^[^\s@]+@[^\s@]+\.[^\s@]+$'
}

# Decode a data URL like "data:image/png;base64,iVBORw0..." into bytes + ext.
# Returns @{ bytes = [byte[]]; ext = 'png'|'jpg' } or $null on failure.
function Decode-DataUrl($dataUrl) {
  if ([string]::IsNullOrWhiteSpace($dataUrl)) { return $null }
  if ($dataUrl -notmatch '^data:image/(jpeg|png);base64,(.+)$') { return $null }
  $mime = $matches[1]
  $b64  = $matches[2]
  try {
    $bytes = [Convert]::FromBase64String($b64)
  } catch {
    return $null
  }
  $ext = if ($mime -eq 'jpeg') { 'jpg' } else { 'png' }
  return @{ bytes = $bytes; ext = $ext }
}

# Build prefix
$prefix = "http://localhost:$Port/"
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($prefix)

try {
  $listener.Start()
} catch {
  Write-Host ""
  Write-Host "  Failed to bind to $prefix" -ForegroundColor Red
  Write-Host "  $($_.Exception.Message)" -ForegroundColor Red
  Write-Host ""
  Write-Host "  Try a different port:  powershell -File .\server.ps1 -Port 8090" -ForegroundColor Yellow
  exit 1
}

Write-Host ""
Write-Host "  Registration server is live" -ForegroundColor Green
Write-Host "  ----------------------------------"
Write-Host "  Form   : http://localhost:$Port/"     -ForegroundColor Cyan
Write-Host "  Admin  : http://localhost:$Port/admin" -ForegroundColor Cyan
Write-Host "  Data   : $dataFile" -ForegroundColor DarkGray
Write-Host "  Photos : $photosDir" -ForegroundColor DarkGray
Write-Host "  Press Ctrl+C to stop"
Write-Host ""

try {
  while ($listener.IsListening) {
    $ctx = $listener.GetContext()
    $req = $ctx.Request
    $resp = $ctx.Response
    $path = $req.Url.AbsolutePath
    $method = $req.HttpMethod

    Write-Host "[$((Get-Date).ToString('HH:mm:ss'))] $method $path" -ForegroundColor DarkGray

    try {
      # ---- routing ----
      if ($method -eq 'GET' -and ($path -eq '/' -or $path -eq '/index.html')) {
        Send-File $resp (Join-Path $publicDir 'index.html') 'text/html; charset=utf-8'
        continue
      }
      if ($method -eq 'GET' -and ($path -eq '/admin' -or $path -eq '/admin.html')) {
        Send-File $resp (Join-Path $publicDir 'admin.html') 'text/html; charset=utf-8'
        continue
      }
      if ($method -eq 'GET' -and $path -eq '/api/registrations') {
        $list = Read-All
        $body = '{"count":' + $list.Count + ',"items":' + (To-JsonArray $list) + '}'
        Send-Raw $resp 200 'application/json; charset=utf-8' $body
        continue
      }
      if ($method -eq 'POST' -and $path -eq '/api/register') {
        $body = Read-Body $req
        if ([string]::IsNullOrWhiteSpace($body)) {
          Send-Json $resp 400 @{ error = 'ไม่พบข้อมูล' }; continue
        }
        try { $payload = $body | ConvertFrom-Json } catch {
          Send-Json $resp 400 @{ error = 'รูปแบบข้อมูลไม่ถูกต้อง' }; continue
        }

        $name  = ("" + $payload.name).Trim()
        $email = ("" + $payload.email).Trim()
        $phone = ("" + $payload.phone).Trim()
        $photoDataUrl = "" + $payload.photo

        if ($name.Length -lt 2) {
          Send-Json $resp 400 @{ error = 'กรุณากรอกชื่อ–นามสกุล' }; continue
        }
        if (-not (Test-Email $email)) {
          Send-Json $resp 400 @{ error = 'รูปแบบอีเมลไม่ถูกต้อง' }; continue
        }
        $phoneDigits = ($phone -replace '\D', '')
        if ($phoneDigits.Length -lt 9 -or $phoneDigits.Length -gt 15) {
          Send-Json $resp 400 @{ error = 'หมายเลขโทรศัพท์ไม่ถูกต้อง' }; continue
        }

        $photo = Decode-DataUrl $photoDataUrl
        if ($null -eq $photo) {
          Send-Json $resp 400 @{ error = 'รูปถ่ายไม่ถูกต้อง (รองรับ JPG หรือ PNG)' }; continue
        }
        if ($photo.bytes.Length -gt $MaxPhotoBytes) {
          Send-Json $resp 400 @{ error = 'ไฟล์รูปใหญ่เกินกำหนด' }; continue
        }

        [System.Threading.Monitor]::Enter($lock)
        try {
          $list = Read-All
          $exists = $list | Where-Object { $_.email -ieq $email } | Select-Object -First 1
          if ($exists) {
            Send-Json $resp 409 @{ error = 'อีเมลนี้ถูกลงทะเบียนแล้ว' }; continue
          }

          $id = [guid]::NewGuid().ToString('N').Substring(0, 12)
          $photoFilename = "$id.$($photo.ext)"
          $photoPath = Join-Path $photosDir $photoFilename
          [System.IO.File]::WriteAllBytes($photoPath, $photo.bytes)

          $entry = [pscustomobject][ordered]@{
            id        = $id
            name      = $name
            email     = $email
            phone     = $phone
            photoUrl  = "/photos/$photoFilename"
            photoSize = $photo.bytes.Length
            createdAt = (Get-Date).ToUniversalTime().ToString("o")
          }
          [void]$list.Add($entry)
          Write-All $list
          Send-Json $resp 200 @{ ok = $true; position = $list.Count; id = $id; photoUrl = $entry.photoUrl }
          Write-Host "  +1 registration: $name <$email> ($($photo.bytes.Length) bytes)" -ForegroundColor Green
          continue
        } finally {
          [System.Threading.Monitor]::Exit($lock)
        }
      }

      # serve uploaded photos: /photos/{id}.{ext}
      if ($method -eq 'GET' -and $path -like '/photos/*') {
        $name = $path.Substring('/photos/'.Length)
        if ($name -match '^[a-f0-9]{6,32}\.(jpg|png)$') {
          $candidate = Join-Path $photosDir $name
          if (Test-Path $candidate -PathType Leaf) {
            Send-File $resp $candidate (Get-MimeType $candidate)
            continue
          }
        }
        Send-Json $resp 404 @{ error = 'photo not found' }; continue
      }

      # static file fallback under /public
      if ($method -eq 'GET') {
        $rel = $path.TrimStart('/')
        if ($rel -ne '' -and $rel -notmatch '\.\.') {
          $candidate = Join-Path $publicDir $rel
          if (Test-Path $candidate -PathType Leaf) {
            Send-File $resp $candidate (Get-MimeType $candidate)
            continue
          }
        }
      }

      Send-Json $resp 404 @{ error = 'not found'; path = $path }
    }
    catch {
      Write-Host "  ERROR: $($_.Exception.Message)" -ForegroundColor Red
      try { Send-Json $resp 500 @{ error = 'server error' } } catch { }
    }
  }
}
finally {
  $listener.Stop()
  $listener.Close()
  Write-Host "Server stopped." -ForegroundColor Yellow
}
