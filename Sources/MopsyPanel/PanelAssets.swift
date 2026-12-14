import Foundation

/// The panel's page, styles and script, compiled in so the CLI stays a single file. The script builds every element
/// with `textContent`: process names, paths and agents' reasons are shown as text and never parsed as HTML.
enum PanelAssets {
    static func response(for path: String) -> HTTPResponse? {
        let security = ["Content-Security-Policy": "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self' data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
                        "X-Frame-Options": "DENY", "Referrer-Policy": "no-referrer"]
        switch path {
        case "/", "/index.html":
            return HTTPResponse(status: 200, headers: security.merging(["Content-Type": "text/html; charset=utf-8"]) { a, _ in a }, body: Data(html.utf8))
        case "/app.css": return HTTPResponse(status: 200, headers: ["Content-Type": "text/css; charset=utf-8"], body: Data(css.utf8))
        case "/app.js": return HTTPResponse(status: 200, headers: ["Content-Type": "text/javascript; charset=utf-8"], body: Data(js.utf8))
        default: return nil
        }
    }

    static let html = #"""
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="color-scheme" content="light dark">
    <title>Mopsy</title>
    <link rel="stylesheet" href="/app.css">
    <script src="/app.js" defer></script>
    </head>
    <body>
    <header class="top">
      <div class="brand"><span class="logo" aria-hidden="true"></span><h1>Mopsy</h1></div>
      <p id="risk" class="chip" role="status"></p>
    </header>
    <main>
      <section id="machine" class="card" aria-labelledby="machine-h"><h2 id="machine-h" class="sr-only"></h2><div id="bars"></div><p id="headline" class="headline"></p></section>
      <section id="pending" aria-labelledby="pending-h" hidden><h2 id="pending-h"></h2><ul id="pending-list" class="rows"></ul></section>
      <div id="groups"></div>
      <section id="tasks" aria-labelledby="tasks-h" hidden><h2 id="tasks-h"></h2><ul id="task-list" class="rows"></ul></section>
      <p id="empty" class="muted" hidden></p>
    </main>
    <footer><p id="foot" class="muted"></p></footer>
    <div id="toast" class="toast" role="status" aria-live="polite"></div>
    </body>
    </html>
    """#

    static let css = #"""
    :root { --bg:#f6f7f9; --card:#fff; --fg:#16181d; --muted:#626a76; --line:#e3e6ea; --accent:#2f6fde; --warn:#b26a00; --bad:#c62828; --ok:#1d7a46; --bar:#e8ebef; }
    @media (prefers-color-scheme: dark) { :root { --bg:#14161a; --card:#1d2026; --fg:#e8eaed; --muted:#9aa3ad; --line:#2c3038; --accent:#6ea0ff; --warn:#f0a43a; --bad:#ff6b6b; --ok:#4cc38a; --bar:#2a2e36; } }
    * { box-sizing: border-box; }
    body { margin:0; background:var(--bg); color:var(--fg); font:14px/1.45 system-ui, -apple-system, "Segoe UI", Ubuntu, "Noto Sans", sans-serif; }
    .top { display:flex; align-items:center; justify-content:space-between; padding:14px 20px; border-bottom:1px solid var(--line); background:var(--card); position:sticky; top:0; z-index:1; }
    .brand { display:flex; align-items:center; gap:10px; }
    .brand h1 { font-size:17px; margin:0; letter-spacing:.2px; }
    .logo { width:22px; height:22px; border-radius:6px; background:
      linear-gradient(var(--accent),var(--accent)) 3px 3px/7px 7px no-repeat, linear-gradient(var(--accent),var(--accent)) 12px 3px/7px 7px no-repeat,
      linear-gradient(var(--accent),var(--accent)) 3px 12px/7px 7px no-repeat, linear-gradient(var(--muted),var(--muted)) 12px 12px/7px 7px no-repeat; opacity:.95; }
    main { max-width:920px; margin:0 auto; padding:18px 20px 40px; }
    h2 { font-size:13px; text-transform:uppercase; letter-spacing:.6px; color:var(--muted); margin:26px 0 8px; font-weight:600; }
    .card { background:var(--card); border:1px solid var(--line); border-radius:12px; padding:14px 16px; }
    .bar { display:grid; grid-template-columns:90px 1fr auto; gap:10px; align-items:center; margin:6px 0; }
    .bar .track { height:8px; background:var(--bar); border-radius:6px; overflow:hidden; }
    .bar .fill { height:100%; background:var(--accent); border-radius:6px; }
    .bar .fill.warn { background:var(--warn); } .bar .fill.bad { background:var(--bad); }
    .bar .val { font-variant-numeric:tabular-nums; color:var(--muted); min-width:190px; text-align:right; }
    .headline { margin:10px 0 0; } .headline:empty { display:none; } .headline .detail { display:block; color:var(--muted); font-size:13px; margin-top:2px; }
    .chip { margin:0; padding:3px 10px; border-radius:999px; font-size:12px; font-weight:600; background:var(--bar); }
    .chip.high { color:var(--warn); } .chip.critical { color:var(--bad); } .chip.none { color:var(--ok); }
    .rows { list-style:none; margin:0; padding:0; background:var(--card); border:1px solid var(--line); border-radius:12px; }
    .rows > li { display:grid; grid-template-columns:1fr auto; gap:4px 14px; padding:11px 14px; border-top:1px solid var(--line); }
    .rows > li:first-child { border-top:0; }
    .title { font-weight:600; overflow-wrap:anywhere; }
    .sub, .why { color:var(--muted); font-size:12.5px; overflow-wrap:anywhere; }
    .why.blocked { color:var(--warn); }
    .cost { text-align:right; font-variant-numeric:tabular-nums; white-space:nowrap; }
    .acts { grid-column:1 / -1; display:flex; flex-wrap:wrap; gap:6px; margin-top:4px; }
    button { font:inherit; font-size:12.5px; padding:4px 11px; border-radius:7px; border:1px solid var(--line); background:var(--card); color:var(--fg); cursor:pointer; }
    button:hover { border-color:var(--accent); }
    button:focus-visible { outline:2px solid var(--accent); outline-offset:2px; }
    button:disabled { opacity:.5; cursor:default; }
    button.primary { background:var(--accent); border-color:var(--accent); color:#fff; }
    button.danger { color:var(--bad); }
    .badge { font-size:11px; color:var(--muted); border:1px solid var(--line); border-radius:6px; padding:0 6px; margin-left:6px; font-weight:500; }
    .muted { color:var(--muted); }
    footer { max-width:920px; margin:0 auto; padding:0 20px 30px; font-size:12px; }
    .toast { position:fixed; left:50%; bottom:22px; transform:translateX(-50%); background:var(--fg); color:var(--bg); padding:8px 14px; border-radius:9px; font-size:13px; max-width:80vw; }
    .toast:empty { display:none; }
    .sr-only { position:absolute; width:1px; height:1px; overflow:hidden; clip:rect(0 0 0 0); white-space:nowrap; }
    @media (max-width:600px) { .bar { grid-template-columns:70px 1fr; } .bar .val { grid-column:1 / -1; text-align:left; } }
    """#
}
