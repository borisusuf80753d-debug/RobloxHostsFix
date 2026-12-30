# RobloxHostsFix
UPDATE (5. After that there is nothing left to do: the scheduled task verifies and refreshes the addresses automatically on every sign-in.) - Auto reg Not work
A small Windows script that restores image loading in Roblox (game icons, avatars, thumbnails) when your ISP's DNS servers fail to resolve IP addresses for Roblox CDN domains (`*.rbxcdn.com`).

## How it works

- The script collects up-to-date CDN IP addresses from trusted sources only: Cloudflare and Google via DNS-over-HTTPS (the query is encrypted, so the ISP cannot spoof the response), plus OpenDNS and Quad9.
- Every discovered IP is verified over TLS: the script connects to port 443 and requires a valid certificate for the corresponding domain. Only genuine Roblox servers make it into the `hosts` file — spoofed addresses are rejected.
- The verified addresses are written to `hosts` (old CDN lines are removed), and the DNS cache is flushed (`ipconfig /flushdns`).
- If the Roblox client is closed at the time, the script also clears the `%localappdata%\Roblox` cache (the `http` and `Downloads` folders), where 0-byte placeholder files accumulate after failures and keep showing as broken images even after the network is fixed.
- The installer batch file registers a **RobloxHostsFix** task in Windows Task Scheduler: it runs on every Windows sign-in with highest privileges, hidden, with no UAC prompts. The script folder is write-protected from third-party programs, so malware cannot modify the `.ps1`.
- All 24 Roblox CDN domains are handled: `tr`, `t0`–`t7`, `c0`–`c7`, `images`, `sc0`–`sc1`, `sim` (`*.rbxcdn.com`).

## Setup

1. Put `update_roblox_hosts.bat` and `update_roblox_hosts.ps1` in the same folder, for example `C:\RobloxHostsFix`.
2. Double-click `update_roblox_hosts.bat` and confirm the administrator rights prompt.
3. Check the log at `C:\ProgramData\RobloxHostsFix\log.txt`: for each domain there will be an `OK` line (with the address or a "already works" note) or a `FAIL` line.
4. Close Roblox completely (make sure there is no `RobloxPlayerBeta` process in Task Manager) and start it again.
5. After that there is nothing left to do: the scheduled task verifies and refreshes the addresses automatically on every sign-in.

## Files

| File | Purpose |
|------|---------|
| `update_roblox_hosts.bat` | Installer: runs the script and registers the Task Scheduler job |
| `update_roblox_hosts.ps1` | Main script: IP discovery, certificate verification, `hosts` editing |
| `.gitignore` | Git service file |
| `LICENSE` | MIT license |

## Limitations

- If the ISP blocks not only DNS but also the connections to the CDN itself, `hosts` will not help — this is indicated by `FAIL` lines for all domains.
- The "account theft via hosts" scenario is impossible: `hosts` can only redirect requests by domain, and Roblox login goes over HTTPS with certificate verification.

## License

This project is distributed under the MIT license — see the [LICENSE](LICENSE) file.
