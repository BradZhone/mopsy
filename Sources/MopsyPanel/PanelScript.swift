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
            foot: "面板只在本机 127.0.0.1 上运行，只有 Mopsy 打开的这个标签页能操作。关掉运行 mopsy panel 的终端，面板就停了。",
            offline: "连不上 Mopsy：mopsy panel 可能已经退出。", perSec: "/秒", expected: "预计", low: "低优先级", high: "高优先级", other: "其他用户", system: "系统", idle: "空闲", paused: "已暂停" },
      en: { machine: "This computer", memory: "Memory", swap: "Swap", paging: "Paging", pressure: "Memory pressure", pending: "Waiting for you", tasks: "Tasks agents registered",
            approve: "Approve", deny: "Deny", empty: "Nothing needs attention.", scanning: "Scanning… the first pass can take a few seconds.", risk_none: "Running smoothly", risk_high: "Memory is tight", risk_critical: "Almost out of memory",
            confirm: (a, t, r) => `${a} “${t}”?\n\nRisk: ${r}`, destructive: "This can lose unsaved data. Go ahead?",
            asked: (a) => `${a} asks`, why: "Why: ", failed: "Failed: ", noToken: "This page has no access token. Open the address mopsy panel printed.",
            foot: "The panel runs only on 127.0.0.1, and only the tab Mopsy opened can act. Closing the terminal running mopsy panel stops it.",
            offline: "Can't reach Mopsy: mopsy panel may have exited.", perSec: "/s", expected: "expects", low: "low priority", high: "high priority", other: "other user", system: "system", idle: "idle", paused: "paused" },
    };
    let L = T.en, busy = false;

    function el(tag, cls, text) { const e = document.createElement(tag); if (cls) e.className = cls; if (text !== undefined && text !== null) e.textContent = String(text); return e; }
    function bytes(n) {
      if (!n) return "0";
      const u = ["B", "K", "M", "G", "T"]; let i = 0, v = n;
      while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
      return (v >= 10 || i < 2 ? v.toFixed(0) : v.toFixed(1)) + u[i];
    }
    function toast(text) { const t = document.getElementById("toast"); t.textContent = text; clearTimeout(toast.timer); toast.timer = setTimeout(() => { t.textContent = ""; }, 6000); }

    async function api(path, body) {
      const opts = { headers: { "X-Mopsy-Token": token } };
      if (body) { opts.method = "POST"; opts.headers["Content-Type"] = "application/json"; opts.body = JSON.stringify(body); }
      const r = await fetch(path, opts);
      const data = await r.json().catch(() => ({}));
      if (!r.ok) throw new Error(data.error || ("HTTP " + r.status));
      return data;
    }

    function bar(label, used, total, extra, level) {
      const row = el("div", "bar");
      row.append(el("span", "", label));
      const track = el("div", "track"), fill = el("div", "fill" + (level ? " " + level : ""));
      fill.style.width = (total ? Math.min(100, used / total * 100) : 0).toFixed(1) + "%";
      track.append(fill);
      track.setAttribute("role", "meter"); track.setAttribute("aria-label", label);
      track.setAttribute("aria-valuemin", "0"); track.setAttribute("aria-valuemax", String(total || 0)); track.setAttribute("aria-valuenow", String(used || 0));
      row.append(track, el("span", "val", extra));
      return row;
    }

    function renderMachine(s) {
      const m = s.machine, bars = document.getElementById("bars");
      document.getElementById("machine-h").textContent = L.machine;
      const memLevel = m.memory_used / m.memory_total > 0.9 ? "bad" : m.memory_used / m.memory_total > 0.75 ? "warn" : "";
      const swapLevel = m.swap_total && m.swap_used / m.swap_total > 0.75 ? "warn" : "";
      bars.replaceChildren(
        bar(L.memory, m.memory_used, m.memory_total, `${bytes(m.memory_used)} / ${bytes(m.memory_total)}`, memLevel),
        bar(L.swap, m.swap_used, m.swap_total, m.swap_total ? `${bytes(m.swap_used)} / ${bytes(m.swap_total)}` : "—", swapLevel),
        bar(L.paging, Math.min(m.paging, 64 << 20), 64 << 20, `${bytes(m.paging)}${L.perSec} · ${L.pressure} ${m.pressure}`, m.paging > (15 << 20) ? "bad" : m.paging > (2 << 20) ? "warn" : ""));
      const head = document.getElementById("headline");
      head.replaceChildren();
      if (m.headline) { head.append(el("strong", "", m.headline)); if (m.detail) head.append(el("span", "detail", m.detail)); }
      const chip = document.getElementById("risk");
      chip.className = "chip " + m.risk; chip.textContent = L["risk_" + m.risk];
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
        run(b, () => api("/api/act", { id: r.id, action: a.id, confirmed }));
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
          run(yes, () => api("/api/approve", { id: p.id, confirmed }));
        });
        no.addEventListener("click", () => run(no, () => api("/api/deny", { id: p.id })));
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

    function render(s) {
      L = T[s.lang] || T.en;
      document.documentElement.lang = s.lang === "zh" ? "zh-CN" : "en";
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
      document.getElementById("foot").textContent = `Mopsy ${s.version} · ${L.foot}`;
    }

    async function refresh() {
      if (busy) return;
      try { render(await api("/api/state")); }
      catch (e) { toast(e.message.startsWith("Missing") ? L.noToken : L.offline); }
    }

    document.addEventListener("DOMContentLoaded", () => {
      if (!token) { document.getElementById("empty").hidden = false; document.getElementById("empty").textContent = T.en.noToken + " / " + T.zh.noToken; return; }
      refresh();
      setTimeout(refresh, 1500);
      setInterval(() => { if (!document.hidden) refresh(); }, 5000);
      document.addEventListener("visibilitychange", () => { if (!document.hidden) refresh(); });
    });
    """#
}
