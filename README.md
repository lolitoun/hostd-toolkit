# hostd-toolkit

[Français](README.fr.md)

A small toolkit for a [Sia](https://sia.tech) **hostd** node on **Windows**. You start it with one double-click; it gives you:

- a **dashboard** in your browser (English or French), only reachable from your PC:
  - **Disks** tab: what every disk is doing (busy %, MiB/s, GB read and written over the last hour, today and the last 7 days),
    the yearly pace compared with the manufacturer's workload limit, hostd's volumes on each disk, hostd and Windows memory;
  - **Write rotation** tab (off by default): spreads new data across your volumes by setting a few of them read-only in turn;
- **three icons next to the Windows clock**: data sent (blue) and received (pink) by hostd today, over the last 24 h or the
  last hour, and a round light (green, orange, red) that sums up the dashboard.

It replaces [hostd-traffic-tray](https://github.com/lolitoun/hostd-traffic-tray), whose icons are now part of it.

> Windows 10 / 11 only (Windows PowerShell 5.1, already installed). Tested with **hostd 2.12.2**.

![Disks tab](docs/disks.png)

![Write rotation tab](docs/rotation.png)

Tray icons: sent (blue), received (pink), light (round) ![tray icons](docs/tray-icons.png)

<details><summary>More screenshots</summary>

![Memory and last 7 days](docs/disks-history.png)

![Volumes of the write rotation](docs/rotation-volumes.png)

</details>

## Install

1. Download the latest release and unzip it in a folder of its own, for example `C:\hostd-toolkit`.
2. Right-click the zip **before** unzipping it, choose *Properties*, tick **Unblock**, then OK (otherwise Windows may refuse to run the script).
3. Double-click **`hostd-toolkit.bat`**.

At the first start a window asks for:
- hostd's API address: press **Enter** to keep `http://127.0.0.1:9980/api` (hostd on the same PC);
- the **password of hostd's web UI**. It is encrypted by Windows (DPAPI) for your user account and saved in
  `data\hostd-password.dat`; it is never written in clear. To type it again, run `hostd-toolkit.ps1 -ResetPassword`.

Then the dashboard opens in your default browser (`http://127.0.0.1:9970`) and the icons appear next to the clock
(they may be hidden behind the `^` arrow: drag them onto the taskbar to keep them visible).

The black window stays open, minimized in the taskbar: it **is** hostd-toolkit. Closing it stops everything.

## Stop

Use **Quit** (top right of the dashboard, or right-click a tray icon), or press **Q** in the black window. All three do the same:
the volumes set read-only by the rotation are put back, the data is saved, everything stops. hostd itself keeps running.

Closing the black window with its cross also stops hostd-toolkit, but leaves the volumes as they are (at most 3 read-only).
At the next start the rotation goes on where it stopped. If you want to stay without hostd-toolkit for a while, run
`hostd-toolkit.ps1 -Restore` once: it reopens the volumes and exits.

## The dashboard

**The light** at the top shows the worst alert of the moment (same on both tabs); the reasons are written under it, and
*What the light means* at the bottom of the page lists all of them. The tab icon and the round tray icon take its color.

**Disks**: click **Edit disk data** to name your disks (a disk in a USB enclosure often shows the enclosure's name) and to
type each manufacturer's **workload limit** in TB/year (it is in the disk's datasheet: often 55, 180, 300 or 550). *Today's pace*
is today's reads + writes projected over a year: it needs 30 minutes of measurement; until then, yesterday's pace is shown in grey.

The disk figures come from Windows' performance counters: they count what the disks really read and write. They are higher
than hostd's network traffic, because hostd always reads and writes whole 4 MiB sectors (see the help in the page).

**Write rotation** (off by default): hostd decides on its own which volume receives new data. The only lever is a volume's
*read-only* flag. When you turn the rotation on:
- a writable volume that received *N* GB (2.5, 5, 10 or 20) is set read-only;
- **never more than 3 read-only volumes**: the oldest one is reopened first;
- one change at a time, checked in hostd's volume list, then a 30 s wait;
- safety net: if hostd's memory goes over 10 GB, every volume is reopened and the rotation turns itself off.

Why never more than 3: to place each new sector, hostd scans the free slots of *all* volumes and only then skips the read-only
ones. Read-only volumes with lots of free space make that scan very slow (seen: hostd's memory up to 14-24 GB with 9 volumes out
of 10 read-only). You need at least 3 volumes.

## Files

| File | What it is |
|---|---|
| `hostd-toolkit.bat` | the launcher |
| `hostd-toolkit.ps1` | the program (PowerShell, commented) |
| `dashboard.html` | the dashboard page |
| `config.json` | your settings, created at the first start (language, scales, disk names and limits, rotation...) |
| `data\` | password (encrypted), history (14 days), saved charts, rotation state, logs (30 days) |

The data is saved every 5 minutes and when hostd-toolkit stops, so the charts go on at the next start.
To update, replace the three files above and keep `config.json` and `data\`.

## What it talks to

- Windows performance counters (in memory; it does not touch your disks' content);
- hostd's API on the address you gave: `GET /api/volumes`, `GET /api/metrics`, and `PUT /api/volumes/:id` (read-only flag)
  **only** when you turn the write rotation on.

The dashboard listens on `127.0.0.1` only (not reachable from your network) and every call needs a random token.
Nothing is sent anywhere else, nothing is downloaded.

## If your antivirus complains

Some antivirus programs distrust PowerShell scripts. hostd-toolkit avoids what usually triggers them: no hidden window,
no Windows API declarations, no encoded text, no download, readable and commented code. The `.bat` only uses
`-ExecutionPolicy Bypass` so that Windows runs this one script without changing your system settings.

If Windows Defender (or another antivirus) still blocks it:
1. check that the files are the ones of the release: in PowerShell, `Get-FileHash .\hostd-toolkit.ps1` must give the
   **SHA-256** published with the release;
2. unblock the zip (step 2 of *Install*), or allow the file in *Windows Security > Virus & threat protection > Protection history*.

## License

MIT, see [LICENSE](LICENSE). Not affiliated with the Sia Foundation.
