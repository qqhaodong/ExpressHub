const PAGE_FILE_MAP = {"home-pending-loc": "01-home-pending-loc.html", "home-pending-flat": "01-home-pending-flat.html", "modal-group-rule": "01-modal-group-rule.html", "modal-filter": "01-modal-filter.html", "modal-group-codes": "01-modal-group-codes.html", "home-action-menu": "01-home-action-menu.html", "modal-add-tracking": "01-modal-add-tracking.html", "home-pending-empty": "01-home-pending-empty.html", "home-pending-phone": "01-home-pending-phone.html", "home-transit": "01-home-transit.html", "home-picked": "01-home-picked.html", "home-search": "01-home-search.html", "home-refreshing": "01-home-refreshing.html", "home-pull-refreshing": "01-home-pull-refreshing.html", "home-refresh-fail-result": "01-home-refresh-fail-result.html", "home-refresh-warning": "01-home-refresh-warning.html", "detail-pending": "02-detail-pending.html", "modal-mark-picked": "02-modal-mark-picked.html", "modal-share": "02-modal-share.html", "detail-pending-nocode": "02-detail-pending-nocode.html", "modal-edit-code": "02-modal-edit-code.html", "detail-transit": "02-detail-transit.html", "detail-picked": "02-detail-picked.html", "detail-manual": "02-detail-manual.html", "modal-open-official": "02-modal-open-official.html", "channels": "03-channels.html", "modal-bind-method": "03-modal-bind-method.html", "modal-account-limit": "03-modal-account-limit.html", "modal-manual-cookie": "03-modal-manual-cookie.html", "modal-unbind": "03-modal-unbind.html", "webview-login": "03-webview-login.html", "modal-cookie-success": "03-modal-cookie-success.html", "modal-duplicate-account": "03-modal-duplicate-account.html", "modal-captcha": "03-modal-captcha.html", "modal-cookie-expired": "03-modal-cookie-expired.html", "channels-all-bound": "03-channels-all-bound.html", "modal-refresh-progress": "04-modal-refresh-progress.html", "refresh-result": "04-refresh-result.html", "sync-settings": "04-sync-settings.html", "settings": "05-settings.html", "phones": "05-phones.html", "modal-add-phone": "05-modal-add-phone.html", "notification-settings": "05-notification-settings.html", "privacy-data": "05-privacy-data.html", "modal-clear-data": "05-modal-clear-data.html", "about-help": "05-about-help.html"};
/* 子页面公共交互桥接（由构建脚本在顶部注入 PAGE_FILE_MAP） */

function go(pageId, query) {
  const file = (typeof PAGE_FILE_MAP !== "undefined" && PAGE_FILE_MAP[pageId]);
  if (window.parent && window.parent !== window) {
    window.parent.postMessage({ type: "navigate", pageId: pageId, query: query || "" }, "*");
  } else if (file) {
    window.location.href = file + (query ? "?" + query : "");
  }
}

function goToast(pageId, query, msg) {
  if (msg) {
    try { sessionStorage.setItem("toast_msg", msg); } catch (e) {}
  }
  go(pageId, query || "");
}

function toast(msg) {
  if (!msg) return;
  let wrap = document.getElementById("toast-wrap");
  if (!wrap) {
    wrap = document.createElement("div");
    wrap.id = "toast-wrap";
    wrap.className = "toast-wrap";
    document.body.appendChild(wrap);
  }
  const el = document.createElement("div");
  el.className = "toast-msg";
  el.textContent = msg;
  wrap.appendChild(el);
  setTimeout(() => {
    el.style.opacity = "0";
    el.style.transition = "opacity .25s";
    setTimeout(() => el.remove(), 260);
  }, 2100);
}

function copyText(text, msg) {
  const done = () => toast(msg || ("已复制：" + text));
  if (navigator.clipboard && navigator.clipboard.writeText) {
    navigator.clipboard.writeText(text).then(done).catch(() => fallbackCopy(text, done));
  } else {
    fallbackCopy(text, done);
  }
}

function fallbackCopy(text, cb) {
  try {
    const ta = document.createElement("textarea");
    ta.value = text;
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    document.execCommand("copy");
    document.body.removeChild(ta);
  } catch (e) {}
  if (cb) cb();
}

function getQuery(name) {
  return new URLSearchParams(window.location.search).get(name);
}

document.addEventListener("click", function (e) {
  const t = e.target;

  // 1. 弹窗背景遮罩点击关闭（仅点击遮罩本身，不点在卡片内）
  const mask = t.closest("[data-mask-close]");
  if (mask && !t.closest(".sheet, .dialog")) {
    go(mask.getAttribute("data-mask-close"));
    return;
  }

  // 2. 显式跳转优先（避免触发外层卡片/分组的点击）
  const navEl = t.closest("[data-nav]");
  if (navEl) {
    e.preventDefault();
    go(navEl.getAttribute("data-nav"), navEl.getAttribute("data-query") || "");
    return;
  }

  // 3. 复制
  const copyEl = t.closest("[data-copy]");
  if (copyEl) {
    e.stopPropagation();
    copyText(copyEl.getAttribute("data-copy"), copyEl.getAttribute("data-copy-msg"));
    return;
  }

  // 4. 纯提示
  const toastEl = t.closest("[data-toast]");
  if (toastEl) {
    toast(toastEl.getAttribute("data-toast"));
    return;
  }

  // 5. 动作（页面自定义 PAGE_ACTIONS）
  const actEl = t.closest("[data-action]");
  if (actEl) {
    const name = actEl.getAttribute("data-action");
    if (window.PAGE_ACTIONS && typeof window.PAGE_ACTIONS[name] === "function") {
      window.PAGE_ACTIONS[name](actEl);
    }
    return;
  }

  // 6. 分组折叠/展开
  const toggleGroup = t.closest("[data-toggle-group]");
  if (toggleGroup) {
    const box = toggleGroup.closest("[data-group-box]");
    if (box) box.classList.toggle("collapsed");
    return;
  }

  // 7. 开关
  const sw = t.closest("[data-switch]");
  if (sw) {
    sw.classList.toggle("on");
    if (sw.getAttribute("data-switch-toast")) {
      toast(sw.classList.contains("on") ? "已开启：" + sw.getAttribute("data-switch-toast") : "已关闭：" + sw.getAttribute("data-switch-toast"));
    }
    return;
  }

  // 8. 单选卡片
  const opt = t.closest("[data-option]");
  if (opt) {
    const grp = opt.getAttribute("data-option-group");
    document.querySelectorAll('[data-option-group="' + grp + '"]').forEach(function (sib) {
      sib.classList.remove("selected");
    });
    opt.classList.add("selected");
    if (typeof window.onOptionSelect === "function") {
      window.onOptionSelect(grp, opt.getAttribute("data-option"));
    }
    return;
  }

  // 9. 多选筛选标签
  const chip = t.closest("[data-check-chip]");
  if (chip) {
    chip.classList.toggle("selected");
    if (typeof window.onFilterChange === "function") window.onFilterChange();
    return;
  }

  // 10. FAQ 折叠
  const faq = t.closest("[data-faq]");
  if (faq) {
    faq.closest(".faq-item").classList.toggle("open");
    return;
  }
});

// 应用用户给尾号设置的自定义备注（在「手机号尾号与备注」页修改后全局分组标题联动）
(function applyCustomTailNotes() {
  try {
    document.querySelectorAll("[data-phone-note-for]").forEach(function (el) {
      const tail = el.getAttribute("data-phone-note-for");
      const custom = sessionStorage.getItem("note_" + tail);
      if (custom) {
        const suffix = el.getAttribute("data-note-suffix") || "";
        el.textContent = custom + suffix;
      }
    });
  } catch (e) {}
})();

// 页面加载后处理跨页 Toast
(function flushPendingToast() {
  try {
    const m = sessionStorage.getItem("toast_msg");
    if (m) {
      sessionStorage.removeItem("toast_msg");
      setTimeout(() => toast(m), 160);
    }
  } catch (e) {}
})();

window.addEventListener("DOMContentLoaded", function () {
  try {
    document.querySelectorAll("[data-phone-note-for]").forEach(function (el) {
      const tail = el.getAttribute("data-phone-note-for");
      const custom = sessionStorage.getItem("note_" + tail);
      if (custom) {
        const suffix = el.getAttribute("data-note-suffix") || "";
        el.textContent = custom + suffix;
      }
    });
  } catch (e) {}
});

// 向父窗口上报当前页面已就绪
if (window.parent && window.parent !== window) {
  window.parent.postMessage({ type: "pageReady", href: window.location.href }, "*");
}

/* ================= 手动添加单号的本地会话数据引擎 ================= */
function escHtml(s) {
  return String(s == null ? "" : s).replace(/[&<>"']/g, function (c) {
    return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
  });
}

function getManualItems() {
  try { return JSON.parse(sessionStorage.getItem("manual_items_v1") || "[]"); } catch (e) { return []; }
}

function saveManualItems(arr) {
  try { sessionStorage.setItem("manual_items_v1", JSON.stringify(arr)); } catch (e) {}
}

function renderManualCardHTML(p) {
  const grp = p.group || "pending";
  const target = "detail-manual";
  const q = "mid=" + encodeURIComponent(p.id);
  let badgeClass = "st-pending", badgeText = p.status_label || "待取件";
  if (grp === "transit") { badgeClass = "st-transit"; badgeText = p.status_label || "运输中"; }
  if (grp === "picked") { badgeClass = "st-picked"; badgeText = "已取件"; }

  let foot = "";
  if (grp === "pending") {
    const codeTxt = p.code ? escHtml(p.code) : "待补码";
    foot = '<div class="pc-code-row"><div class="code-box"><span class="code-label">取件码</span><span class="code-val" style="font-size:18px">' + codeTxt + '</span></div>' +
      (p.code ? '<button class="btn-copy" data-copy="' + escHtml(p.code) + '" data-copy-msg="已复制取件码 ' + escHtml(p.code) + '">复制</button>' : '') + '</div>' +
      '<div class="pc-sub">' + escHtml(p.sub_info || "手动录入 · 仅本机保存") + '</div>';
  } else if (grp === "transit") {
    foot = '<div class="pc-eta-row"><span class="eta-badge">手动跟踪 · 单号尾号 ' + escHtml(p.tracking.slice(-4)) + '</span><span class="pc-chevron">›</span></div>' +
      '<div class="pc-sub">' + escHtml(p.sub_info || "手动录入 · 可到驿站后在详情补填取件码") + '</div>';
  } else {
    foot = '<div class="pc-picked-row"><span class="code-archived">取件码 ' + escHtml(p.code || "—") + '</span><span class="picked-way">手动标记</span></div>' +
      '<div class="pc-sub">' + escHtml(p.sub_info || "刚刚 取件 · 手动标记") + '</div>';
  }

  const locText = p.location ? escHtml(p.location) : "取件地点待补充（点详情填写）";
  const tailHtml = p.phone_tail ? '<span class="phone-tail-pill">尾号 ' + escHtml(p.phone_tail) + '</span>' : '<span class="phone-tail-pill" style="background:#F3F4F6;color:#6B7280">尾号待确认</span>';

  return '<div class="package-card" data-nav="' + target + '" data-query="' + q + '" style="--ch-color:#475569">' +
    '<div class="pc-inner">' +
      '<div class="pc-row1">' +
        '<span class="ch-badge" style="background:#475569;color:#fff"><span class="ch-mini-ic" style="background:#fff;color:#334155">手</span>手动单号</span>' +
        '<span class="acct-tag">本机录入</span>' +
        '<span class="pc-courier">' + escHtml(p.courier || "快递") + '</span>' +
        '<span class="pc-spacer"></span><span class="status-pill ' + badgeClass + '">' + badgeText + '</span>' +
      '</div>' +
      '<div class="pc-title">' + escHtml(p.title || ("手动单号 " + p.tracking.slice(-6))) + '</div>' +
      '<div class="pc-loc"><span class="pc-loc-text" style="color:#6E6E73">📍 ' + locText + '</span>' + tailHtml + '</div>' +
      foot +
    '</div></div>';
}

function injectManualPackages() {
  const slots = document.querySelectorAll("[data-manual-slot]");
  const all = getManualItems();
  slots.forEach(function (slot) {
    const grp = slot.getAttribute("data-manual-slot");
    const items = all.filter(x => (x.group || "pending") === grp);
    if (items.length) {
      const cards = items.map(renderManualCardHTML).join("");
      slot.innerHTML =
        '<div class="group-l1" data-group-box style="margin:0 12px 10px;background:#E5E9F0">' +
          '<div class="group-l1-head" data-toggle-group>' +
            '<span class="g-badge-icon" style="background:#475569;color:#fff;font-weight:800;font-size:13px;width:32px;height:32px;border-radius:9px;display:flex;align-items:center;justify-content:center">手</span>' +
            '<div class="g-title-wrap"><div class="g-title">手动添加的单号</div><div class="g-sub">本机手动维护 · 共 ' + items.length + ' 件（点标题可折叠）</div></div>' +
            '<span class="g-chevron"><svg class="ic" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m18 15-6-6-6 6"/></svg></span>' +
          '</div>' +
          '<div class="group-l1-body"><div style="padding:0 2px">' + cards + '</div></div>' +
        '</div>';
    } else {
      slot.innerHTML = "";
    }
  });
  // 角标数量同步：基础 8 / 5 / 4 + 手动各状态数 + 本次会话手动标记自动归档数
  const segEls = document.querySelectorAll(".seg-item .seg-count");
  if (segEls.length === 3) {
    const pAdd = all.filter(x => (x.group || "pending") === "pending").length;
    const tAdd = all.filter(x => x.group === "transit").length;
    let kAdd = all.filter(x => x.group === "picked").length;
    if (sessionStorage.getItem("picked_added_p1") === "1") kAdd++;
    if (sessionStorage.getItem("picked_added_p8") === "1") kAdd++;
    segEls[0].textContent = String(8 + pAdd);
    segEls[1].textContent = String(5 + tAdd);
    segEls[2].textContent = String(4 + kAdd);
  }
}

// 立即执行一次（配合 DOMContentLoaded 兜底）
injectManualPackages();


/* ================= 首页真实下拉刷新手势（支持鼠标拖拽与手指滑动） ================= */
(function initPullToRefresh() {
  document.querySelectorAll('[data-ptr="true"]').forEach(function (sa) {
    const head = document.createElement("div");
    head.className = "ptr-head";
    head.innerHTML = '<span class="ptr-arrow">↓</span><span class="ptr-text">下拉即可刷新快递</span>';
    sa.insertBefore(head, sa.firstChild);

    let startY = 0, startX = 0, active = false, pulling = false, triggered = false;

    function resetHead() {
      head.style.transition = "height .2s ease";
      head.style.height = "0px";
    }

    sa.addEventListener("pointerdown", function (e) {
      if (triggered) return;
      if (e.pointerType === "mouse" && e.button !== 0) return;
      if (sa.scrollTop > 2) return;
      if (e.target.closest("button, input, select, textarea, a")) return;
      active = true; pulling = false;
      startY = e.clientY; startX = e.clientX;
    });

    sa.addEventListener("pointermove", function (e) {
      if (!active || triggered) return;
      const dy = e.clientY - startY;
      const dx = Math.abs(e.clientX - startX);
      if (sa.scrollTop > 2 && dy > 0) { active = false; resetHead(); return; }
      if (!pulling && dy > 8 && dy > dx) {
        pulling = true;
        try { sa.setPointerCapture(e.pointerId); } catch (err) {}
      }
      if (pulling) {
        e.preventDefault();
        sa.scrollTop = 0;
        const h = Math.min(dy * 0.55, 86);
        head.style.transition = "none";
        head.style.height = h + "px";
        const arrow = head.querySelector(".ptr-arrow");
        const txt = head.querySelector(".ptr-text");
        if (h >= 58) {
          arrow.textContent = "↑";
          arrow.style.transform = "rotate(180deg)";
          txt.textContent = "松开立即刷新全部账号";
        } else {
          arrow.textContent = "↓";
          arrow.style.transform = "rotate(0deg)";
          txt.textContent = "下拉即可刷新快递";
        }
      }
    });

    function onEnd() {
      if (!active) return;
      active = false;
      if (pulling && !triggered) {
        const h = parseFloat(head.style.height || "0");
        if (h >= 58) {
          triggered = true;
          head.style.transition = "height .2s ease";
          head.style.height = "52px";
          head.innerHTML = '<div class="spinner" style="width:16px;height:16px;border-width:2px"></div><span>正在启动刷新…</span>';
          setTimeout(function () { go("home-pull-refreshing", "ptr=1"); }, 240);
          return;
        }
      }
      pulling = false;
      resetHead();
    }
    sa.addEventListener("pointerup", onEnd);
    sa.addEventListener("pointercancel", onEnd);
  });
})();
