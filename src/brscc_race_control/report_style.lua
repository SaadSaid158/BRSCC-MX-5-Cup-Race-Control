-- Shared offline style for both generated race weekend documents.
return [[
:root{color-scheme:dark;--bg:#090c14;--panel:#111723;--strip:#1c2434;--ink:#f8f9fd;--mute:#bbc3d2;--rule:#d60835;--row:#161e2b;--me:#fff;--amber:#ffbd55;--red:#ff657a}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.55 "Segoe UI",system-ui,sans-serif}
main{max-width:1120px;margin:auto;padding:clamp(16px,4vw,50px) 16px}
header{display:flex;align-items:center;gap:1em;font:700 22px/1.25 Barlow,sans-serif;text-transform:uppercase;background:var(--panel);border-bottom:3px solid var(--rule);margin-bottom:24px}
header b{padding:9px 30px 9px 20px;background:var(--rule);clip-path:polygon(0 0,100% 0,calc(100% - 11px) 100%,0 100%)}
header:after,h2:after{content:"";margin-left:auto;margin-right:14px;width:25px;align-self:stretch;flex-shrink:0;transform:skew(-13deg);background:repeating-linear-gradient(90deg,var(--rule) 0 5px,transparent 5px 10px)}
h1,h2,th{font-family:Barlow,"Arial Narrow",sans-serif;text-transform:uppercase}
h1{font-size:clamp(32px,5vw,55px);line-height:1.05;margin:0 0 10px}
.sub{color:var(--mute);margin:0 0 26px}
section{background:var(--panel);margin:0 0 22px}
h2{display:flex;margin:0;background:var(--strip);font-size:23px;line-height:42px;padding-left:16px;border-left:5px solid var(--rule)}
.in{padding:10px 12px 16px;overflow-x:auto}
table{border-collapse:collapse;width:100%;white-space:nowrap}
th{color:var(--mute);font-size:16px;text-align:left;letter-spacing:.02em}
th,td{padding:7px 10px}
td{border-top:1px solid #ffffff14}
tbody tr:nth-child(odd){background:var(--row)}
tr.me{box-shadow:inset 4px 0 var(--rule);background:#402037!important}
tbody tr:hover{background:#253047}
td.n,th.n{text-align:right}
td.n{font:15px/1.55 Mono,monospace}
.tag{font-size:12px;color:var(--mute);margin-left:8px}
.done,.note{color:var(--mute)}.next,.amber{color:var(--amber)}.red{color:var(--red)}
.note{font-size:14px;margin:12px 0 0}
ul{padding:6px 22px 12px 36px;margin:0}
li{padding:8px 0}li::marker{color:var(--red)}li+li{border-top:1px solid #ffffff15}
@media(max-width:600px){header{font-size:18px;gap:10px}header b{padding:10px 18px 10px 10px}.in{padding:6px}th,td{padding:6px 8px}}
@media print{:root{color-scheme:light;--bg:white;--ink:black;--strip:white;--panel:white;--row:white;--mute:#333;--red:#980024;--amber:#753700}header b,tr.me{background:white!important}h2{break-after:avoid}tr,li{break-inside:avoid}.in{overflow:visible}table{white-space:normal}td,th,td.n{font-size:9pt;padding:3px}}
]] .. require("report_fonts")
