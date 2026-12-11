class_name SysMon
extends RefCounted
## What the computer is doing while the benchmark runs: the processor (all its threads, the busiest
## one, its clock speed, and how many threads' worth the game itself uses), the graphics card (load,
## memory, temperature, power), memory (the game's and what the system has left) and the disk (read,
## written, busy; and what the game itself reads and writes).
##
## The game engine can't read these itself, so a small script of the system's own runs beside the game
## (PowerShell on Windows, a shell script on Linux; nothing on other systems) and writes a line of
## readings about once a second to user://benchmarks/system-readings.csv. The benchmark asks for the
## readings between two moments (window) and for the whole run (overall). The script stops with the
## benchmark, and by itself if the game goes away.
##
## Every reading is optional: one the system won't give is left blank and reported as such.

const FIELDS := ["ms", "cpu", "cpu_max", "cpu_busy", "cpu_clock", "game_cpu", "game_mb", "game_private_mb", "free_mb",
	"disk_read", "disk_write", "disk_busy", "game_read", "game_write", "gpu", "gpu_game", "gpu_mem", "gpu_temp", "gpu_w", "cpu_temp"]

## Windows: the system's own counters through CIM (their names are the same in every language of
## Windows, unlike Get-Counter's), the game's process, and nvidia-smi when the driver brought it.
const WINDOWS := """$ErrorActionPreference = 'SilentlyContinue'
$gamePid = __PID__
$out = '__OUT__'
trap { "$_" | Out-File -FilePath ($out + '.err') -Append -Encoding ascii; continue }
$smi = $null
$c = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
if ($c) { $smi = $c.Source }
if (-not $smi) { $p = Join-Path $env:SystemRoot 'System32\\nvidia-smi.exe'; if (Test-Path $p) { $smi = $p } }
$lastCpu = $null; $lastT = $null; $lastR = $null; $lastW = $null
$tryTemp = $true
'__HEAD__' | Out-File -FilePath $out -Encoding ascii
while ($true) {
  $g = Get-Process -Id $gamePid -ErrorAction SilentlyContinue
  if (-not $g) { break }
  $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  $cpu = ''; $cpuMax = ''; $busy = ''; $clock = ''
  try {
    $pi = @(Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -ErrorAction Stop)
    $tot = $pi | Where-Object { $_.Name -eq '_Total' } | Select-Object -First 1
    $each = @($pi | Where-Object { $_.Name -notlike '*_Total' })
    $cpu = $tot.PercentProcessorTime
    $clock = $tot.PercentProcessorPerformance
    $cpuMax = ($each | Measure-Object -Property PercentProcessorTime -Maximum).Maximum
    $busy = @($each | Where-Object { $_.PercentProcessorTime -ge 90 }).Count
  } catch {}
  $gameCpu = ''
  $tp = $g.TotalProcessorTime.TotalMilliseconds
  if ($lastCpu -ne $null -and $now -gt $lastT) { $gameCpu = [math]::Round(($tp - $lastCpu) * 100.0 / ($now - $lastT)) }
  $gameMb = [math]::Round($g.WorkingSet64 / 1MB)
  $privMb = [math]::Round($g.PrivateMemorySize64 / 1MB)
  $free = ''
  try { $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop; $free = [math]::Round($os.FreePhysicalMemory / 1024) } catch {}
  $dr = ''; $dw = ''; $db = ''
  try {
    $d = Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'" -ErrorAction Stop
    $dr = $d.DiskReadBytesPersec; $dw = $d.DiskWriteBytesPersec; $db = $d.PercentDiskTime
  } catch {}
  $gr = ''; $gw = ''
  try {
    $wp = Get-CimInstance Win32_Process -Filter "ProcessId=$gamePid" -ErrorAction Stop
    $r = [double]$wp.ReadTransferCount; $w = [double]$wp.WriteTransferCount
    if ($lastR -ne $null -and $now -gt $lastT) {
      $gr = [math]::Round(($r - $lastR) * 1000.0 / ($now - $lastT))
      $gw = [math]::Round(($w - $lastW) * 1000.0 / ($now - $lastT))
    }
    $lastR = $r; $lastW = $w
  } catch {}
  $lastCpu = $tp; $lastT = $now
  $gpuGame = ''
  try {
    $ge = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop | Where-Object { $_.Name -like "pid_$($gamePid)_*engtype_3D*" })
    if ($ge.Count -gt 0) { $gpuGame = [math]::Round(($ge | Measure-Object -Property UtilizationPercentage -Sum).Sum) }
  } catch {}
  $gpu = ''; $gpuMem = ''; $gpuTemp = ''; $gpuW = ''
  if ($smi) {
    try {
      $line = & $smi --query-gpu=utilization.gpu,memory.used,temperature.gpu,power.draw --format=csv,noheader,nounits 2>$null | Select-Object -First 1
      if ($line) {
        $q = $line -split ','
        if ($q.Count -ge 4) { $gpu = $q[0].Trim(); $gpuMem = $q[1].Trim(); $gpuTemp = $q[2].Trim(); $gpuW = $q[3].Trim() }
      }
    } catch {}
  }
  $cpuTemp = ''
  if ($tryTemp) {
    try {
      $z = @(Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)
      if ($z.Count -gt 0) { $cpuTemp = [math]::Round((($z | Measure-Object -Property CurrentTemperature -Maximum).Maximum / 10.0) - 273.15) } else { $tryTemp = $false }
    } catch { $tryTemp = $false }
  }
  (@($now, $cpu, $cpuMax, $busy, $clock, $gameCpu, $gameMb, $privMb, $free, $dr, $dw, $db, $gr, $gw, $gpu, $gpuGame, $gpuMem, $gpuTemp, $gpuW, $cpuTemp) -join ',') | Add-Content -Path $out -Encoding ascii
  Start-Sleep -Milliseconds 600
}
"""

## One-off facts for the report's heading (Windows): mains or battery, the power plan, the disks.
const WINDOWS_FACTS := """$ErrorActionPreference = 'SilentlyContinue'
$b = Get-CimInstance Win32_Battery | Select-Object -First 1
if ($b) { if ($b.BatteryStatus -eq 1) { "Power:    on battery ($($b.EstimatedChargeRemaining)%)" } else { "Power:    plugged in (battery $($b.EstimatedChargeRemaining)%)" } } else { "Power:    no battery (desktop)" }
$s = (powercfg /getactivescheme) -join ' '
if ($s -match '\\((.+)\\)') { "Plan:     $($Matches[1])" }
Get-PhysicalDisk | ForEach-Object { "Disk:     $($_.FriendlyName), $($_.MediaType) on $($_.BusType), $([math]::Round($_.Size / 1GB)) GB" }
$m = @(Get-CimInstance Win32_PhysicalMemory)
if ($m.Count -gt 0) { "Memory:   $($m.Count) x $([math]::Round($m[0].Capacity / 1GB)) GB at $($m[0].ConfiguredClockSpeed) MHz" }
"""

## Linux (where the game's own tests run): the same file from /proc. No graphics card or disk readings.
const LINUX := """#!/bin/sh
pid=__PID__
out='__OUT__'
echo '__HEAD__' > "$out"
n=$(nproc)
tck=$(getconf CLK_TCK)
lt=0; li=0; lg=0; lms=0
while kill -0 $pid 2>/dev/null; do
  ms=$(($(date +%s%N) / 1000000))
  set -- $(head -1 /proc/stat)
  idle=$(($5 + $6)); tot=$(($2 + $3 + $4 + $5 + $6 + $7 + $8))
  set -- $(sed 's/.*) //' /proc/$pid/stat)
  g=$((${12} + ${13}))
  cpu=''; gc=''
  if [ $lms -gt 0 ] && [ $tot -gt $lt ]; then
    cpu=$((100 - 100 * (idle - li) / (tot - lt)))
    gc=$((100 * (g - lg) * 1000 / tck / (ms - lms)))
  fi
  lt=$tot; li=$idle; lg=$g; lms=$ms
  rss=$(awk '/VmRSS/ {print int($2 / 1024)}' /proc/$pid/status)
  free=$(awk '/MemAvailable/ {print int($2 / 1024)}' /proc/meminfo)
  echo "$ms,$cpu,,,,$gc,$rss,,$free,,,,,,,,,,," >> "$out"
  sleep 0.5
done
"""

var path := ""             # the readings file
var pid := -1              # the script's process
var why := ""              # when it could not be started: the reason, for the report
var _script := ""


## Starts the script beside the game. False (and `why`) when this system has none or it won't start.
func start() -> bool:
	DirAccess.make_dir_recursive_absolute("user://benchmarks")
	path = ProjectSettings.globalize_path("user://benchmarks/system-readings.csv")
	for old in [path, path + ".err"]:
		if FileAccess.file_exists(old):
			DirAccess.remove_absolute(old)
	var os_name := OS.get_name()
	var body := ""
	var exe := ""
	var args := PackedStringArray()
	if os_name == "Windows":
		_script = ProjectSettings.globalize_path("user://benchmarks/system-readings.ps1")
		body = WINDOWS
		exe = "powershell.exe"
		args = PackedStringArray(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden", "-File", _script])
	elif os_name == "Linux":
		_script = ProjectSettings.globalize_path("user://benchmarks/system-readings.sh")
		body = LINUX
		exe = "sh"
		args = PackedStringArray([_script])
	else:
		why = "no system readings on %s" % os_name
		return false
	body = body.replace("__PID__", str(OS.get_process_id())).replace("__OUT__", path.replace("'", "''")).replace("__HEAD__", ",".join(FIELDS))
	var f := FileAccess.open(_script, FileAccess.WRITE)
	if f == null:
		why = "could not write the readings script"
		return false
	f.store_string(body)
	f.close()
	pid = OS.create_process(exe, args)
	if pid <= 0:
		why = "could not start %s" % exe
		return false
	return true


func stop() -> void:
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
	pid = -1


## What the script said went wrong, if anything (for the report, when no readings arrived).
func trouble() -> String:
	if path != "" and FileAccess.file_exists(path + ".err"):
		return FileAccess.get_file_as_string(path + ".err").strip_edges().left(400)
	return ""


## The one-off facts for the report's heading (power, plan, disks, memory sticks), as lines. Windows only.
func facts() -> PackedStringArray:
	var lines := PackedStringArray()
	if OS.get_name() != "Windows":
		return lines
	var out := []
	DirAccess.make_dir_recursive_absolute("user://benchmarks")
	var script := ProjectSettings.globalize_path("user://benchmarks/system-facts.ps1")
	var f := FileAccess.open(script, FileAccess.WRITE)
	if f == null:
		return lines
	f.store_string(WINDOWS_FACTS)
	f.close()
	if OS.execute("powershell.exe", PackedStringArray(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script]), out) != 0 or out.is_empty():
		return lines
	for l in str(out[0]).split("\n"):
		l = l.strip_edges()
		if l != "":
			lines.append(l)
	return lines


## The readings so far: one dictionary a line, a field left out where the system gave nothing.
func rows() -> Array:
	var out := []
	if path == "" or not FileAccess.file_exists(path):
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var text := f.get_as_text()
	f.close()
	for line in text.split("\n").slice(1):
		var cells := line.strip_edges().split(",")
		if cells.size() < FIELDS.size() or not cells[0].is_valid_float():
			continue                     # (a line still being written)
		var row := {}
		for i in FIELDS.size():
			if cells[i].strip_edges().is_valid_float():
				row[FIELDS[i]] = cells[i].to_float()
		out.append(row)
	return out


static func now_ms() -> float:
	return Time.get_unix_time_from_system() * 1000.0


## The readings taken between two moments (now_ms() values), averaged ("<field>") with their highest
## ("<field>_hi") and lowest ("<field>_lo"), and how many readings there were ("n"). With none in
## the span (a view shorter than a reading takes), the one reading nearest its end.
func window(from_ms: float, to_ms: float) -> Dictionary:
	var all := rows()
	var inside := all.filter(func(r): return r.ms > from_ms + 400.0 and r.ms <= to_ms + 300.0)
	if inside.is_empty() and not all.is_empty():
		var best = null
		for r in all:
			if best == null or absf(r.ms - to_ms) < absf(best.ms - to_ms):
				best = r
		if absf(best.ms - to_ms) < 3000.0:
			inside = [best]
	return _fold(inside)


## The whole run.
func overall() -> Dictionary:
	return _fold(rows())


static func _fold(list: Array) -> Dictionary:
	var out := {"n": list.size()}
	for k in FIELDS:
		if k == "ms":
			continue
		var sum := 0.0
		var n := 0
		var hi := -INF
		var lo := INF
		for r in list:
			if r.has(k):
				sum += r[k]
				n += 1
				hi = maxf(hi, r[k])
				lo = minf(lo, r[k])
		if n > 0:
			out[k] = sum / n
			out[k + "_hi"] = hi
			out[k + "_lo"] = lo
	return out


## The lines of a report for one span's readings (see window()).
static func describe(w: Dictionary, threads: int) -> PackedStringArray:
	var lines := PackedStringArray()
	if int(w.get("n", 0)) == 0:
		return lines
	var cpu := []
	if w.has("cpu"):
		cpu.append("%.0f%% of all %d threads" % [w.cpu, threads])
	if w.has("cpu_max"):
		cpu.append("busiest thread %.0f%%" % w.cpu_max_hi)
	if w.has("cpu_busy"):
		cpu.append("%.0f threads over 90%%" % w.cpu_busy_hi)
	if w.has("game_cpu"):
		cpu.append("the game itself uses %.2f threads' worth" % (w.game_cpu / 100.0))
	if w.has("cpu_clock"):
		cpu.append("clock %.0f%% of its rated speed (lowest %.0f%%)" % [w.cpu_clock, w.cpu_clock_lo])
	if w.has("cpu_temp"):
		cpu.append("%.0f C" % w.cpu_temp_hi)
	if not cpu.is_empty():
		lines.append("processor: " + ", ".join(cpu))
	var gpu := []
	if w.has("gpu"):
		gpu.append("%.0f%% busy (highest %.0f%%)" % [w.gpu, w.gpu_hi])
	if w.has("gpu_game"):
		gpu.append("%.0f%% from the game" % w.gpu_game)
	if w.has("gpu_mem"):
		gpu.append("%.0f MB of its memory in use" % w.gpu_mem_hi)
	if w.has("gpu_temp"):
		gpu.append("%.0f C" % w.gpu_temp_hi)
	if w.has("gpu_w"):
		gpu.append("%.0f W" % w.gpu_w)
	if not gpu.is_empty():
		lines.append("graphics card: " + ", ".join(gpu))
	var mem := []
	if w.has("game_mb"):
		mem.append("the game %.0f MB%s" % [w.game_mb_hi, (" (%.0f MB its own)" % w.game_private_mb_hi) if w.has("game_private_mb") else ""])
	if w.has("free_mb"):
		mem.append("%.0f MB free on the system" % w.free_mb_lo)
	var disk := []
	if w.has("disk_read"):
		disk.append("read %.1f MB/s, written %.1f MB/s" % [w.disk_read / 1048576.0, w.get("disk_write", 0.0) / 1048576.0])
	if w.has("disk_busy"):
		disk.append("busy %.0f%% (highest %.0f%%)" % [w.disk_busy, w.disk_busy_hi])
	if w.has("game_read"):
		disk.append("the game read %.2f MB/s, wrote %.2f MB/s" % [w.game_read / 1048576.0, w.get("game_write", 0.0) / 1048576.0])
	if not mem.is_empty() or not disk.is_empty():
		lines.append(("memory: " + ", ".join(mem) if not mem.is_empty() else "") + ("; " if not mem.is_empty() and not disk.is_empty() else "")
			+ ("disk: " + ", ".join(disk) if not disk.is_empty() else ""))
	return lines
