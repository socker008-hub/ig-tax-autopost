<#
  세무사랑 MCP 프로젝트 - Phase 1 X3 PC 환경 조사 (읽기 전용)
  - 어떤 파일도 수정/삭제/이동하지 않는다.
  - 비밀번호·인증정보를 읽거나 기록하지 않는다.
  - 외부로 아무것도 전송하지 않는다. 결과는 $OutDir 에만 저장한다.
  실행:  powershell -ExecutionPolicy Bypass -File .\collect_env_x3.ps1
         (검색 범위 지정) -SearchRoots "C:\","D:\"
#>
param(
  [string]$OutDir = "$env:USERPROFILE\semusarang-mcp\phase1_out",
  [string[]]$SearchRoots = @("C:\"),
  [int]$MaxDepth = 6
)
$ErrorActionPreference = "SilentlyContinue"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$r = [ordered]@{ collected_at = (Get-Date).ToString("s") }

# 1. OS / 하드웨어
$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$r.os = [ordered]@{ caption=$os.Caption; version=$os.Version; build=$os.BuildNumber; arch=$os.OSArchitecture }
$r.hw = [ordered]@{ maker=$cs.Manufacturer; model=$cs.Model; cpu=$cpu.Name; cores=$cpu.NumberOfCores;
                    logical=$cpu.NumberOfLogicalProcessors; ram_gb=[math]::Round($cs.TotalPhysicalMemory/1GB,1) }
$r.gpu = @(Get-CimInstance Win32_VideoController | ForEach-Object { [ordered]@{ name=$_.Name; vram_mb=[math]::Round($_.AdapterRAM/1MB) } })
$r.disks = @(Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
  [ordered]@{ drive=$_.DeviceID; fs=$_.FileSystem; size_gb=[math]::Round($_.Size/1GB,1); free_gb=[math]::Round($_.FreeSpace/1GB,1) } })
$r.python = (& python --version 2>&1) -join " "

# 2. 세무사랑 설치 정보 (레지스트리 Uninstall 키)
$keys = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
          'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
          'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')
$r.installed = @(Get-ItemProperty $keys | Where-Object { $_.DisplayName -match '세무사랑|semusarang|세무사회' } |
  ForEach-Object { [ordered]@{ name=$_.DisplayName; version=$_.DisplayVersion; publisher=$_.Publisher;
                               location=$_.InstallLocation; install_date=$_.InstallDate } })
# 실행 중인 관련 프로세스 (WAL 일관성 판단용: 실행 중이면 파일 복사본이 불완전할 수 있음)
$r.running = @(Get-Process | Where-Object { $_.Path -match '세무사랑|semusarang' -or $_.Description -match '세무사랑' } |
  ForEach-Object { [ordered]@{ name=$_.ProcessName; path=$_.Path; version=$_.FileVersion } })

# 3~4. DBS 파일 목록, 크기, SHA256, 헤더 32바이트 (공유 읽기 모드로 열어 잠금/수정 없음)
$roots = @($SearchRoots) + @($r.installed | ForEach-Object { $_.location } | Where-Object { $_ })
$files = foreach ($root in ($roots | Select-Object -Unique)) {
  Get-ChildItem -Path $root -Recurse -Depth $MaxDepth -File -Include *.DBS,*.DBS-wal,*.DBS-shm,*.dbs-journal
}
$r.dbs_files = @($files | Sort-Object FullName -Unique | ForEach-Object {
  $hex = $null
  try {
    $fs = [System.IO.File]::Open($_.FullName, 'Open', 'Read', 'ReadWrite')
    $buf = New-Object byte[] 32; [void]$fs.Read($buf,0,32); $fs.Close()
    $hex = ($buf | ForEach-Object { $_.ToString("x2") }) -join " "
  } catch { $hex = "read_error" }
  [ordered]@{ path=$_.FullName; size=$_.Length; modified=$_.LastWriteTime.ToString("s");
              sha256=(Get-FileHash -Algorithm SHA256 -LiteralPath $_.FullName).Hash.ToLower(); header32=$hex }
})

$json = $r | ConvertTo-Json -Depth 6
$out = Join-Path $OutDir "env_x3.json"
[System.IO.File]::WriteAllText($out, $json, (New-Object System.Text.UTF8Encoding $true))
Write-Host "완료: $out"
Write-Host ("DBS 관련 파일 {0}개, 세무사랑 설치항목 {1}개, 실행중 프로세스 {2}개" -f $r.dbs_files.Count, $r.installed.Count, $r.running.Count)
