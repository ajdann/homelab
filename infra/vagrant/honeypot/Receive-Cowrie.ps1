#requires -Version 7.2
# Start before the optional lab VM. Never write back to the untrusted peer.
[CmdletBinding()]
param([switch]$Send)

$ErrorActionPreference = 'Stop'
$pipe = [IO.Pipes.NamedPipeServerStream]::new(
    'homelab-cowrie', [IO.Pipes.PipeDirection]::InOut, 1,
    [IO.Pipes.PipeTransmissionMode]::Byte, [IO.Pipes.PipeOptions]::CurrentUserOnly)
$clock = [Diagnostics.Stopwatch]::StartNew()
$window = -1
$records = 0
$line = [Text.StringBuilder]::new(128)
$events = @('session.connect','login.failed','login.success','command.input',
            'command.failed','session.file_download','session.file_upload','session.closed')
try {
    Write-Host 'Waiting for the local lab serial port'
    $pipe.WaitForConnection()
    while (($byte = $pipe.ReadByte()) -ge 0) {
        if ($byte -ne 10) {
            if ($line.Length -lt 129) { [void]$line.Append([char]$byte) }
            continue
        }
        $frame = $line.ToString().TrimEnd([char]13)
        [void]$line.Clear()
        if ($frame.Length -gt 127 -or $frame -cnotmatch '\A([0-9a-f]{12,32}) (cowrie\.[a-z._]{3,32})\z') { continue }
        $eventId = $Matches[2]
        $sessionId = $Matches[1]
        if ($events -cnotcontains $eventId.Substring(7)) { continue }

        $second = [math]::Floor($clock.Elapsed.TotalSeconds)
        if ($second -ne $window) { $records = 0; $window = $second }
        if (++$records -gt 5) { continue }
        $digest = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::ASCII.GetBytes($sessionId))
        $record = @{ session = [Convert]::ToHexString($digest).Substring(0,16); event = $eventId } |
            ConvertTo-Json -Compress
        if (!$Send) { Write-Output $record; continue }
        $stamp = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds().ToString() + '000000'
        $payload = @{ streams = @(@{ stream = @{job='cowrie-lab'}; values = @(, @($stamp,$record)) }) } |
            ConvertTo-Json -Depth 6 -Compress
        $response = Invoke-WebRequest -Method Post -NoProxy -MaximumRedirection 0 -TimeoutSec 5 -ContentType 'application/json' -Body $payload -Uri 'http://127.0.0.1:13100/loki/api/v1/push'
        if ($response.StatusCode -ne 204) { throw 'Loki did not acknowledge this event' }
    }
} finally {
    $pipe.Dispose()
}
