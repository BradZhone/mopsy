extension PanelAssets {
    static let js = #"""
    "use strict";
    // The token arrives in the URL fragment (never sent to the server or written to logs), then lives in this tab only.
    (function () {
      const m = /token=([0-9a-f]+)/.exec(location.hash);
      if (m) { sessionStorage.setItem("mopsy-token", m[1]); history.replaceState(null, "", location.pathname); }
    })();
    const token = sessionStorage.getItem("mopsy-token") || "";

    const T = {
      zh: { machine: "这台电脑", memory: "内存", swap: "交换区", paging: "换页", pressure: "内存压力", pending: "等你批准", tasks: "agent 登记的任务",
            approve: "批准", deny: "拒绝", empty: "没有发现需要处理的东西。", scanning: "正在扫描…第一次可能要十几秒。", risk_none: "运行顺畅", risk_high: "内存紧张", risk_critical: "内存快用完了",
            confirm: (a, t, r) => `${a}「${t}」？\n\n风险：${r}`, destructive: "这个操作可能丢失未保存的数据。确定要继续吗？",
            asked: (a) => `${a} 请求`, why: "理由：", failed: "出错：", noToken: "这个页面缺少访问令牌。请打开 mopsy panel 打印的地址。",
            foot: "面板只在本机 127.0.0.1 上运行，只有 Mopsy 打开的这个标签页能操作；服务器通过你的 SSH 连接，服务器上不开端口。",
            offline: "连不上 Mopsy：mopsy panel 可能已经退出。", perSec: "/秒", expected: "预计", low: "低优先级", high: "高优先级", other: "其他用户", system: "系统", idle: "空闲", paused: "已暂停",
            all: "全部", addServer: "＋ 添加服务器", servers: "所有机器", open: "打开", remove: "移除", install: "在那台机器上安装 mopsy",
            leftovers: (n, b) => `${n} 个残留 · 可腾出 ${b}`, waiting: (n) => `${n} 个请求等你批准`, noLeftovers: "没有残留", connecting: "连接中…",
            name: "名字", target: "SSH 地址（不填就用名字）", add: "添加", cancel: "取消",
            addHint: "地址可以是 ~/.ssh/config 里的 Host，或 user@host。Mopsy 用你平时的 SSH 密钥登录，不会问密码；那台机器上要装有 mopsy（没装可以一键安装）。",
            added: "已添加，连上了。", notInstalled: "连上了，但那台机器上还没装 mopsy。", confirmRemove: (n) => `从列表里移除 ${n}？那台机器上什么都不会改动。`,
            confirmInstall: (n) => `在 ${n} 上运行 Mopsy 官方安装脚本，把 mopsy 装到那个用户的 ~/.local/bin？`, installing: "正在安装…", installed: "已安装。" },
      en: { machine: "This computer", memory: "Memory", swap: "Swap", paging: "Paging", pressure: "Memory pressure", pending: "Waiting for you", tasks: "Tasks agents registered",
            approve: "Approve", deny: "Deny", empty: "Nothing needs attention.", scanning: "Scanning… the first pass can take a few seconds.", risk_none: "Running smoothly", risk_high: "Memory is tight", risk_critical: "Almost out of memory",
            confirm: (a, t, r) => `${a} “${t}”?\n\nRisk: ${r}`, destructive: "This can lose unsaved data. Go ahead?",
            asked: (a) => `${a} asks`, why: "Why: ", failed: "Failed: ", noToken: "This page has no access token. Open the address mopsy panel printed.",
            foot: "The panel runs only on 127.0.0.1, and only the tab Mopsy opened can act. Servers are reached through your SSH; nothing listens on them.",
            offline: "Can't reach Mopsy: mopsy panel may have exited.", perSec: "/s", expected: "expects", low: "low priority", high: "high priority", other: "other user", system: "system", idle: "idle", paused: "paused",
            all: "All", addServer: "+ Add server", servers: "All machines", open: "Open", remove: "Remove", install: "Install mopsy there",
            leftovers: (n, b) => `${n} leftovers · ${b} to free`, waiting: (n) => `${n} waiting for you`, noLeftovers: "No leftovers", connecting: "Connecting…",
            name: "Name", target: "SSH target (defaults to the name)", add: "Add", cancel: "Cancel",
            addHint: "The target can be a Host from ~/.ssh/config or user@host. Mopsy logs in with your usual SSH keys and never asks for a password; the machine needs mopsy (one click installs it).",
            added: "Added and connected.", notInstalled: "Connected, but mopsy isn't installed there yet.", confirmRemove: (n) => `Remove ${n} from the list? Nothing changes on that machine.`,
            confirmInstall: (n) => `Run Mopsy's official installer on ${n}, putting mopsy in that user's ~/.local/bin?`, installing: "Installing…", installed: "Installed." },
    };
    let L = T.en, busy = false;
    // What is shown: "all" (every machine), "local" (this computer) or a server's name.
    let view = sessionStorage.getItem("mopsy-view") || "";
    let hosts = [], hostsEnabled = false, localState = null, adding = false;

    function el(tag, cls, text) { const e = document.createElement(tag); if (cls) e.className = cls; if (text !== undefined && text !== null) e.textContent = String(text); return e; }
    function bytes(n) {
      if (!n) return "0";
      const u = ["B", "K", "M", "G", "T"]; let i = 0, v = n;
      while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
      return (v >= 10 || i < 2 ? v.toFixed(0) : v.toFixed(1)) + u[i];
    }
    function pct(used, total) { return total ? Math.round(used / total * 100) : 0; }
    function level(used, total) { const f = total ? used / total : 0; return f > 0.9 ? "bad" : f > 0.75 ? "warn" : ""; }
    function toast(text) { const t = document.getElementById("toast"); t.textContent = text; clearTimeout(toast.timer); toast.timer = setTimeout(() => { t.textContent = ""; }, 6000); }
    function setView(v) { view = v; sessionStorage.setItem("mopsy-view", v); adding = false; refresh(true); }
    function prefix() { return view === "local" || view === "" ? "/api" : "/api/h/" + encodeURIComponent(view); }

    async function api(path, body) {
      const opts = { headers: { "X-Mopsy-Token": token } };
      if (body) { opts.method = "POST"; opts.headers["Content-Type"] = "application/json"; opts.body = JSON.stringify(body); }
      const r = await fetch(path, opts);
      const data = await r.json().catch(() => ({}));
      if (!r.ok) throw new Error(data.error || ("HTTP " + r.status));
      return data;
    }

    function bar(label, used, total, extra, lvl) {
      const row = el("div", "bar");
      row.append(el("span", "", label));
      const track = el("div", "track"), fill = el("div", "fill" + (lvl ? " " + lvl : ""));
      fill.style.width = (total ? Math.min(100, used / total * 100) : 0).toFixed(1) + "%";
      track.append(fill);
      track.setAttribute("role", "meter"); track.setAttribute("aria-label", label);
      track.setAttribute("aria-valuemin", "0"); track.setAttribute("aria-valuemax", String(total || 0)); track.setAttribute("aria-valuenow", String(used || 0));
      row.append(track, el("span", "val", extra));
      return row;
    }

    // MARK: one machine

    function renderMachine(s) {
      const m = s.machine, bars = document.getElementById("bars");
      document.getElementById("machine-h").textContent = view === "local" || view === "" ? L.machine : view;
      const swapLevel = m.swap_total && m.swap_used / m.swap_total > 0.75 ? "warn" : "";
      bars.replaceChildren(
        bar(L.memory, m.memory_used, m.memory_total, `${bytes(m.memory_used)} / ${bytes(m.memory_total)}`, level(m.memory_used, m.memory_total)),
        bar(L.swap, m.swap_used, m.swap_total, m.swap_total ? `${bytes(m.swap_used)} / ${bytes(m.swap_total)}` : "—", swapLevel),
        bar(L.paging, Math.min(m.paging, 64 << 20), 64 << 20, `${bytes(m.paging)}${L.perSec} · ${L.pressure} ${m.pressure}`, m.paging > (15 << 20) ? "bad" : m.paging > (2 << 20) ? "warn" : ""));
      const head = document.getElementById("headline");
      head.replaceChildren();
      if (m.headline) { head.append(el("strong", "", m.headline)); if (m.detail) head.append(el("span", "detail", m.detail)); }
      const chip = document.getElementById("risk");
      chip.hidden = false; chip.className = "chip " + m.risk; chip.textContent = L["risk_" + m.risk];
    }

    async function run(button, fn) {
      busy = true; button.disabled = true;
      try { const r = await fn(); if (r && r.message) toast(r.message); }
      catch (e) { toast(L.failed + e.message); }
      finally { busy = false; button.disabled = false; refresh(); }
    }

    function actionButton(r, a) {
      const b = el("button", a.risk >= 3 ? "danger" : "", a.title);
      b.title = a.risk_label;
      b.addEventListener("click", () => {
        let confirmed = false;
        if (a.risk >= 2) {
          if (!confirm(L.confirm(a.title, r.title, a.risk_label))) return;
          if (a.risk >= 3 && !confirm(L.destructive)) return;
          confirmed = true;
        }
        run(b, () => api(prefix() + "/act", { id: r.id, action: a.id, confirmed }));
      });
      return b;
    }

    function resourceRow(r) {
      const li = el("li"), left = el("div");
      const title = el("div", "title", r.title);
      if (r.owner !== "user") title.append(el("span", "badge", r.owner === "system" ? L.system : L.other));
      if (r.state === "paused" || r.state === "idle") title.append(el("span", "badge", L[r.state]));
      left.append(title);
      if (r.subtitle) left.append(el("div", "sub", r.subtitle));
      if (r.suggestion) {
        const s = r.suggestion;
        if (s.blockers && s.blockers.length) left.append(el("div", "why blocked", "✗ " + s.blockers[0]));
        else if (s.reasons && s.reasons.length) left.append(el("div", "why", s.reasons.slice(0, 3).join(" · ")));
      }
      const cost = el("div", "cost", r.memory ? bytes(r.memory) : r.disk ? bytes(r.disk) : "");
      if (r.cpu) cost.append(el("div", "sub", `CPU ${r.cpu}%`));
      li.append(left, cost);
      if (r.actions && r.actions.length) { const acts = el("div", "acts"); r.actions.forEach(a => acts.append(actionButton(r, a))); li.append(acts); }
      return li;
    }

    function renderPending(list) {
      const sec = document.getElementById("pending"), ul = document.getElementById("pending-list");
      document.getElementById("pending-h").textContent = L.pending;
      sec.hidden = list.length === 0;
      ul.replaceChildren(...list.map(p => {
        const li = el("li"), left = el("div");
        left.append(el("div", "title", `${L.asked(p.agent)}: ${p.action_title} “${p.resource_title}”`));
        left.append(el("div", "sub", p.risk_label));
        if (p.reason) left.append(el("div", "why", L.why + p.reason));
        const acts = el("div", "acts"), yes = el("button", "primary", L.approve), no = el("button", "", L.deny);
        yes.addEventListener("click", () => {
          let confirmed = false;
          if (p.risk >= 3) { if (!confirm(L.destructive)) return; confirmed = true; }
          run(yes, () => api(prefix() + "/approve", { id: p.id, confirmed }));
        });
        no.addEventListener("click", () => run(no, () => api(prefix() + "/deny", { id: p.id })));
        acts.append(yes, no);
        li.append(left, el("div"), acts);
        return li;
      }));
    }

    function renderTasks(list) {
      const sec = document.getElementById("tasks");
      document.getElementById("tasks-h").textContent = L.tasks;
      sec.hidden = list.length === 0;
      document.getElementById("task-list").replaceChildren(...list.map(t => {
        const li = el("li"), left = el("div");
        left.append(el("div", "title", t.name));
        const bits = [t.agent];
        if (t.priority !== "normal") bits.push(L[t.priority] || t.priority);
        if (t.note) bits.push(t.note);
        left.append(el("div", "sub", bits.join(" · ")));
        li.append(left, el("div", "cost", t.expected ? `${L.expected} ${bytes(t.expected)}` : ""));
        return li;
      }));
    }

    function renderHost(s) {
      renderMachine(s);
      renderPending(s.pending);
      const groups = document.getElementById("groups");
      groups.replaceChildren(...s.groups.map(g => {
        const sec = el("section"), id = "g-" + g.plugin.replace(/[^a-z0-9-]/gi, "");
        const h = el("h2", "", `${g.name} (${g.resources.length})`); h.id = id;
        sec.setAttribute("aria-labelledby", id);
        const ul = el("ul", "rows"); ul.replaceChildren(...g.resources.map(resourceRow));
        sec.append(h, ul);
        return sec;
      }));
      renderTasks(s.tasks);
      const empty = document.getElementById("empty");
      const first = s.scanning && s.groups.length === 0;
      empty.textContent = first ? L.scanning : L.empty; empty.hidden = !first && (s.groups.length > 0 || s.pending.length > 0);
    }
    // MARK: every machine

    /// The same summary the server makes for each of its hosts, for this computer.
    function summarize(s) {
      const m = s.machine, g = (id) => (s.groups.find(x => x.plugin === id) || { resources: [] }).resources;
      const left = g("leftovers");
      return { memory_used: m.memory_used, memory_total: m.memory_total, risk: m.risk, headline: m.headline || "",
               leftovers: left.length, leftover_bytes: left.reduce((a, r) => a + (r.memory || 0), 0),
               pending: s.pending.length, platform: s.platform, version: s.version };
    }

    function renderNav() {
      const nav = document.getElementById("hosts");
      const chip = (v, label, dot, value) => {
        const b = el("button", "", null);
        if (dot) b.append(el("span", "dot " + dot));
        b.append(el("span", "", label));
        if (value !== undefined) b.append(el("span", "pct", value));
        b.setAttribute("aria-current", String(view === v || (v === "local" && view === "")));
        b.addEventListener("click", () => setView(v));
        return b;
      };
      const items = [];
      if (hosts.length) items.push(chip("all", L.all));
      const ls = localState && summarize(localState);
      items.push(chip("local", L.machine, ls ? ls.risk : "", ls ? pct(ls.memory_used, ls.memory_total) + "%" : undefined));
      for (const h of hosts) {
        const s = h.summary || {};
        items.push(chip(h.name, h.name, h.status === "ok" ? s.risk : h.status, h.status === "ok" ? pct(s.memory_used, s.memory_total) + "%" : undefined));
      }
      if (hostsEnabled) {
        const add = el("button", "", L.addServer);
        add.addEventListener("click", () => { adding = true; renderAdd(); document.getElementById("add-name").focus(); });
        items.push(add);
      }
      nav.replaceChildren(...items);
    }

    function card(name, sub, s, status, error, remote) {
      const c = el("div", "card");
      c.tabIndex = 0;
      c.setAttribute("role", "button");
      const head = el("div", "name");
      head.append(el("span", "dot " + (status === "ok" ? s.risk : status)), el("span", "", name));
      c.append(head, el("div", "sub", sub));
      if (status === "ok") {
        const track = el("div", "track"), fill = el("div", "fill " + level(s.memory_used, s.memory_total));
        fill.style.width = pct(s.memory_used, s.memory_total) + "%";
        track.append(fill);
        c.append(el("div", "", `${L.memory} ${bytes(s.memory_used)} / ${bytes(s.memory_total)} · ${L["risk_" + s.risk]}`), track);
        c.append(el("div", "sub", s.leftovers ? L.leftovers(s.leftovers, bytes(s.leftover_bytes)) : L.noLeftovers));
        if (s.pending) c.append(el("div", "why blocked", L.waiting(s.pending)));
      } else if (status === "connecting") {
        c.append(el("div", "sub", L.connecting));
      } else {
        c.append(el("div", "err", error || "?"));
      }
      const acts = el("div", "acts");
      if (status !== "error") {
        const openB = el("button", "", L.open);
        openB.addEventListener("click", (e) => { e.stopPropagation(); setView(remote ? name : "local"); });
        acts.append(openB);
      }
      if (remote && error && /mopsy/.test(error) && /install|装/.test(error)) {
        const inst = el("button", "", L.install);
        inst.addEventListener("click", (e) => { e.stopPropagation(); install(name, inst); });
        acts.append(inst);
      }
      if (remote) {
        const rm = el("button", "danger", L.remove);
        rm.addEventListener("click", (e) => {
          e.stopPropagation();
          if (!confirm(L.confirmRemove(name))) return;
          run(rm, () => api("/api/hosts/remove", { name }));
        });
        acts.append(rm);
      }
      c.append(acts);
      const go = () => setView(remote ? name : "local");
      c.addEventListener("click", go);
      c.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); go(); } });
      return c;
    }

    function renderOverview() {
      document.getElementById("overview-h").textContent = L.servers;
      const cards = [];
      if (localState) {
        const s = summarize(localState);
        cards.push(card(L.machine, `${s.platform} · mopsy ${s.version}`, s, "ok", null, false));
      }
      for (const h of hosts) {
        const s = h.summary || {};
        cards.push(card(h.name, h.target + (s.platform ? ` · ${s.platform} · mopsy ${s.version}` : ""), s, h.status, h.error, true));
      }
      document.getElementById("cards").replaceChildren(...cards);
      const chip = document.getElementById("risk");
      chip.hidden = true;
    }

    async function install(name, button) {
      if (!confirm(L.confirmInstall(name))) return;
      toast(L.installing);
      run(button, async () => { await api("/api/hosts/install", { name }); return { message: L.installed }; });
    }

    function renderAdd() {
      const sec = document.getElementById("add");
      sec.hidden = !adding;
      document.getElementById("add-h").textContent = L.addServer.replace(/^[+＋]\s*/, "");
      document.getElementById("add-name-l").textContent = L.name;
      document.getElementById("add-target-l").textContent = L.target;
      document.getElementById("add-submit").textContent = L.add;
      document.getElementById("add-cancel").textContent = L.cancel;
      document.getElementById("add-hint").textContent = L.addHint;
    }

    async function submitAdd(e) {
      e.preventDefault();
      const name = document.getElementById("add-name").value.trim(), target = document.getElementById("add-target").value.trim();
      const out = document.getElementById("add-result"), button = document.getElementById("add-submit");
      button.disabled = true; out.textContent = L.connecting;
      try {
        const r = await api("/api/hosts/add", { name, target });
        if (r.status === "ok") { out.textContent = L.added; adding = false; document.getElementById("add-form").reset(); setView(name); }
        else if (r.not_installed) {
          out.replaceChildren(el("span", "", L.notInstalled + " "));
          const inst = el("button", "", L.install);
          inst.addEventListener("click", () => install(name, inst));
          out.append(inst);
        } else { out.textContent = L.failed + (r.error || "?"); }
      } catch (err) { out.textContent = L.failed + err.message; }
      finally { button.disabled = false; refresh(); }
    }

    // MARK: refresh

    async function refresh(changed) {
      if (busy) return;
      try {
        const [state, list] = await Promise.all([
          view === "local" || view === "" || view === "all" ? api("/api/state") : api(prefix() + "/state"),
          api("/api/hosts").catch(() => ({ hosts: [], enabled: false })),
        ]);
        hosts = list.hosts || []; hostsEnabled = !!list.enabled;
        if (view === "") view = hosts.length ? "all" : "local";
        if (view !== "all" && view !== "local" && !hosts.some(h => h.name === view)) view = "local";
        if (view === "local" || view === "all") localState = state;
        L = T[(localState || state).lang] || T.en;
        document.documentElement.lang = L === T.zh ? "zh-CN" : "en";
        const overview = view === "all";
        document.getElementById("overview").hidden = !overview;
        document.getElementById("host").hidden = overview;
        if (overview) renderOverview(); else renderHost(state);
        renderNav();
        renderAdd();
        document.getElementById("foot").textContent = `Mopsy ${(localState || state).version} · ${L.foot}`;
      } catch (e) {
        if (changed && view !== "local") { toast(L.failed + e.message); }
        else toast(e.message.startsWith("Missing") ? L.noToken : L.offline);
      }
    }

    document.addEventListener("DOMContentLoaded", () => {
      if (!token) { document.getElementById("empty").hidden = false; document.getElementById("empty").textContent = T.en.noToken + " / " + T.zh.noToken; return; }
      document.getElementById("add-form").addEventListener("submit", submitAdd);
      document.getElementById("add-cancel").addEventListener("click", () => { adding = false; renderAdd(); });
      refresh();
      setTimeout(refresh, 1500);
      setInterval(() => { if (!document.hidden) refresh(); }, 5000);
      document.addEventListener("visibilitychange", () => { if (!document.hidden) refresh(); });
    });
    """#
}
