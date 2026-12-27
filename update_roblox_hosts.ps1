param([switch]$Install)

# ============================================================
#  Roblox Images Fix - обновляет hosts рабочими IP для всех
#  CDN-доменов картинок Roblox (tr, t0-t7, c0-c7 и др.).
#  IP берутся только из доверенных DNS (DoH) и проверяются
#  по TLS-сертификату rbxcdn.com / roblox.com.
# ============================================================

$LogFile   = 'C:\ProgramData\RobloxHostsFix\log.txt'
$HostsPath = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$MarkStart = '# === ROBLOX IMAGES FIX START ==='
$MarkEnd   = '# === ROBLOX IMAGES FIX END ==='

$Domains = @(
    'tr.rbxcdn.com',
    't0.rbxcdn.com','t1.rbxcdn.com','t2.rbxcdn.com','t3.rbxcdn.com',
    't4.rbxcdn.com','t5.rbxcdn.com','t6.rbxcdn.com','t7.rbxcdn.com',
    'c0.rbxcdn.com','c1.rbxcdn.com','c2.rbxcdn.com','c3.rbxcdn.com',
    'c4.rbxcdn.com','c5.rbxcdn.com','c6.rbxcdn.com','c7.rbxcdn.com',
    'images.rbxcdn.com','css.rbxcdn.com','js.rbxcdn.com',
    'sc0.rbxcdn.com','sc1.rbxcdn.com',
    'thumbnails.roblox.com','assetdelivery.roblox.com'
)

# Известные адреса CDN Roblox (Akamai/CloudFront), которыми делятся
# пользователи. Каждый всё равно проверяется по сертификату перед записью.
$StaticFallback = @(
    '2.20.245.170','18.64.211.78','18.64.211.88','18.64.211.103',
    '18.64.211.77','18.65.39.105','23.47.124.101'
)

$ValidatedIps = New-Object System.Collections.Generic.List[string]
$Entries      = New-Object System.Collections.Generic.List[string]

function Log {
    param([string]$Message)
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    try { Add-Content -Path $LogFile -Value $line -ErrorAction SilentlyContinue } catch { }
    Write-Host $Message
}

New-Item -Path (Split-Path $LogFile -Parent) -ItemType Directory -Force | Out-Null

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Log 'Скрипту нужны права администратора. Запустите update_roblox_hosts.bat.'
    exit 1
}

# ---------- Получение IP ----------

function Get-DohIps {
    # DNS-over-HTTPS: ответ зашифрован, подменить его на пути нельзя
    param([string]$Domain)
    $urls = @(
        ('https://cloudflare-dns.com/dns-query?name={0}&type=A' -f $Domain),
        ('https://dns.google/resolve?name={0}&type=A' -f $Domain),
        ('https://dns.quad9.net:5053/dns-query?name={0}&type=A' -f $Domain)
    )
    foreach ($u in $urls) {
        try {
            $r = Invoke-RestMethod -Uri $u -Headers @{ Accept = 'application/dns-json' } -TimeoutSec 8
            if ($r -and $r.Answer) {
                $ips = @($r.Answer | Where-Object { $_.type -eq 1 } | ForEach-Object { $_.data } | Select-Object -Unique)
                if ($ips.Count -gt 0) { return [string[]]$ips }
            }
        } catch { }
    }
    return @()
}

function Get-DnsIps {
    param([string]$Domain, [string]$Server)
    try {
        $answers = Resolve-DnsName -Name $Domain -Server $Server -Type A -DnsOnly -ErrorAction Stop
        $ips = @($answers | Where-Object { $_.Type -eq 1 -and $_.IPAddress } | ForEach-Object { $_.IPAddress } | Select-Object -Unique)
        if ($ips.Count -gt 0) { return [string[]]$ips }
    } catch { }
    return @()
}

# ---------- Проверка IP по TLS-сертификату ----------

$script:LastPolicyError = $null

function Test-IpForDomain {
    # Возвращает $true, только если сервер на этом IP предъявил
    # доверенный сертификат, действующий именно для $Domain.
    param([string]$Ip, [string]$Domain)
    $tcp = New-Object System.Net.Sockets.TcpClient
    try {
        $ar = $tcp.BeginConnect($Ip, 443, $null, $null)
        if (-not $ar.AsyncWaitHandle.WaitOne(4000)) { return $false }
        $tcp.EndConnect($ar)
    } catch { return $false }
    try {
        $script:LastPolicyError = $null
        $cb = [System.Net.Security.RemoteCertificateValidationCallback]{
            param($sender, $cert, $chain, $err)
            $script:LastPolicyError = $err
            return $true
        }
        $ssl = New-Object System.Net.Security.SslStream($tcp.GetStream(), $false, $cb)
        try {
            $ssl.AuthenticateAsClient($Domain)
        } catch { return $false }
        $ok = ($script:LastPolicyError -eq [System.Net.Security.SslPolicyErrors]::None)
        $ssl.Dispose()
        return $ok
    } catch { return $false }
    finally { $tcp.Close() }
}

# ---------- Основной проход по доменам ----------

Log '=== Roblox Images Fix: запуск ==='

foreach ($d in $Domains) {
    $chosen = $null
    $source = ''

    # 1. Системный DNS: если домен и так работает - не трогаем
    # 1. Системный DNS: если домен и так работает - не трогаем
    $systemIps = @()
    try {
        $answers = Resolve-DnsName -Name $d -Type A -DnsOnly -ErrorAction Stop
        $systemIps = @($answers | Where-Object { $_.Type -eq 1 -and $_.IPAddress } | ForEach-Object { $_.IPAddress } | Select-Object -Unique)
    } catch { }
    foreach ($ip in $systemIps) {
        if (Test-IpForDomain -Ip $ip -Domain $d) {
            Log ('OK   {0} - уже работает через системный DNS, запись не нужна' -f $d)
            $chosen = '__system__'
            break
        }
    }

    # 2. DNS-over-HTTPS (зашифрованный, не подделать)
    if (-not $chosen) {
        foreach ($ip in (Get-DohIps -Domain $d)) {
            if (Test-IpForDomain -Ip $ip -Domain $d) { $chosen = $ip; $source = 'DoH'; break }
        }
    }

    # 3. OpenDNS (резерв; подделка всё равно отсечётся проверкой сертификата)
    if (-not $chosen) {
        foreach ($ip in (Get-DnsIps -Domain $d -Server '208.67.222.222')) {
            if (Test-IpForDomain -Ip $ip -Domain $d) { $chosen = $ip; $source = 'OpenDNS'; break }
        }
    }

    # 4. Уже проверенные IP + запасной список проверенных адресов
    if (-not $chosen) {
        $pool = @($ValidatedIps + $StaticFallback | Select-Object -Unique)
        foreach ($ip in $pool) {
            if (Test-IpForDomain -Ip $ip -Domain $d) { $chosen = $ip; $source = 'проверенный IP'; break }
        }
    }

    if ($chosen -eq '__system__') {
        continue
    }
    if ($chosen) {
        $Entries.Add("$chosen $d")
        if (-not $ValidatedIps.Contains($chosen)) { $ValidatedIps.Add($chosen) }
        Log ('OK   {0} -> {1} (источник: {2})' -f $d, $chosen, $source)
    } else {
        Log ('FAIL {0}: ни один IP не прошёл проверку сертификата' -f $d)
    }
}

# ---------- Запись в hosts ----------

try {
    $content = [System.IO.File]::ReadAllText($HostsPath, [System.Text.Encoding]::Default)
} catch {
    Log ('Не удалось прочитать hosts: {0}' -f $_.Exception.Message)
    exit 1
}

# Удаляем прежний блок и случайные старые строки про наши домены
$blockPattern = '(?s)' + [regex]::Escape($MarkStart) + '.*?' + [regex]::Escape($MarkEnd)
$content = [regex]::Replace($content, $blockPattern, '')
$managed = ($Domains | ForEach-Object { [regex]::Escape($_) }) -join '|'
$lines = $content -split "`r?`n" | Where-Object { $_ -notmatch ('(?i)\b(' + $managed + ')\b') }
$content = ($lines -join "`r`n").TrimEnd()

if ($Entries.Count -gt 0) {
    $block = $MarkStart + "`r`n" + (($Entries -join "`r`n")) + "`r`n" + $MarkEnd + "`r`n"
    $content = $content + "`r`n`r`n" + $block
    try {
        [System.IO.File]::WriteAllText($HostsPath, $content, [System.Text.Encoding]::Default)
        Log ('hosts обновлён: добавлено записей - {0}' -f $Entries.Count)
    } catch {
        Log ('Не удалось записать hosts: {0}' -f $_.Exception.Message)
        exit 1
    }
} else {
    Log 'Рабочих IP не найдено - hosts не изменён.'
    exit 2
}

# ---------- Сброс кэшей ----------

Start-Process -FilePath 'ipconfig' -ArgumentList '/flushdns' -WindowStyle Hidden -Wait

# Если Roblox закрыт - чистим кэш, где могут лежать битые заглушки картинок
$robloxProcs = Get-Process -Name RobloxPlayerBeta, RobloxStudioBeta -ErrorAction SilentlyContinue
if (-not $robloxProcs) {
    foreach ($cacheDir in @((Join-Path $env:LOCALAPPDATA 'Roblox\http'), (Join-Path $env:LOCALAPPDATA 'Roblox\Downloads'))) {
        if (Test-Path $cacheDir) {
            try {
                Get-ChildItem -Path $cacheDir -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                Log ('Кэш очищен: {0}' -f $cacheDir)
            } catch { }
        }
    }
} else {
    Log 'Roblox запущен - кэш не чистил. Закройте Roblox и запустите скрипт ещё раз.'
}

# ---------- Контрольная проверка ----------

try {
    $resp = Invoke-WebRequest -Uri 'https://tr.rbxcdn.com/' -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop
    Log ('Проверка tr.rbxcdn.com: HTTP {0} - CDN отвечает' -f [int]$resp.StatusCode)
} catch {
    if ($_.Exception.Response) {
        Log ('Проверка tr.rbxcdn.com: HTTP {0} - CDN отвечает' -f [int]$_.Exception.Response.StatusCode)
    } else {
        Log ('Проверка tr.rbxcdn.com не удалась: {0}' -f $_.Exception.Message)
    }
}

Log 'Готово. Перезапустите Roblox полностью.'

# ---------- Установка задачи в Планировщик ----------

if ($Install) {
    $taskName = 'RobloxHostsFix'
    schtasks /Delete /TN $taskName /F 2>$null | Out-Null
    $tr = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f $PSCommandPath
    $out = schtasks /Create /F /TN $taskName /SC ONLOGON /RL HIGHEST /TR $tr 2>&1
    if ($LASTEXITCODE -eq 0) {
        Log ('Задача "{0}" создана: скрипт будет сам обновлять hosts при каждом входе в Windows.' -f $taskName)
    } else {
        Log ('Не удалось создать задачу: {0}' -f ($out -join ' '))
    }

    # Папка со скриптом: писать могут только администраторы и система
    $dir = Split-Path $PSCommandPath -Parent
    icacls $dir /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-11:(OI)(CI)RX' | Out-Null
    Log ('Права на папку ограничены: {0}' -f $dir)
}
