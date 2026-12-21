# Changelog

[Français](CHANGELOG.fr.md)

## v1.0.0

First release. hostd-toolkit brings together three tools that were used separately on a hostd node:
the disk dashboard, the write rotation and the tray icons of
[hostd-traffic-tray](https://github.com/lolitoun/hostd-traffic-tray).

- Dashboard in English and French (flags), only reachable from this PC.
- Disks tab: busy %, throughput, GB read / written (hour, today, 7 days), today's pace vs the manufacturer's workload limit,
  hostd's volumes per disk, hostd and Windows memory. Disk names and limits can be edited in the page.
- Write rotation tab, off by default: at most 3 read-only volumes, one change at a time, checked, memory safety net.
- One light for everything (same on both tabs), with its reasons and a description of every alert.
- Tray icons: data sent and received (today, 24 h, 1 h) and a round light; menu to open the dashboard or quit.
- Settings and data kept between starts (saved every 5 minutes and when it stops).
- Hostd password asked once, encrypted by Windows (DPAPI).
