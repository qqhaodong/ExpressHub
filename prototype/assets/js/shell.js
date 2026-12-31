/* 原型外壳脚本：渲染左侧多层导航树、同步 iframe 跳转、右侧说明栏 */

(function () {
  const treeRoot = document.getElementById("tree-root");
  const iframe = document.getElementById("device-iframe");
  const searchInput = document.getElementById("nav-search");
  const crumbEl = document.getElementById("tb-crumb");
  const openAloneBtn = document.getElementById("open-alone");
  const stateBadge = document.getElementById("tb-state-badge");

  // PAGE_INDEX: id -> { node, kind: 'folder'|'page', parentId }
  const index = {};
  const flatOrder = [];

  function kindMeta(kind) {
    if (kind.indexOf("弹窗") >= 0) return { cls: "kb-modal", short: "弹窗", inspCls: "modal" };
    if (kind.indexOf("状态") >= 0 || kind.indexOf("结果") >= 0) return { cls: "kb-state", short: "状态", inspCls: "state" };
    if (kind.indexOf("Tab") >= 0) return { cls: "kb-tab", short: "Tab", inspCls: "" };
    return { cls: "kb-page", short: "页面", inspCls: "" };
  }

  // 构建目录索引
  NAV_FOLDERS.forEach(function (f) {
    index[f.id] = { data: f, isFolder: true, children: [], parentId: null };
  });
  NAV_PAGES.forEach(function (p) {
    index[p.id] = { data: p, isFolder: false, children: [], parentId: p.parent };
  });
  NAV_FOLDERS.forEach(function (f) {
    // 按注册顺序挂接直属页面的 folder 根
  });
  NAV_PAGES.forEach(function (p) {
    const entry = index[p.id];
    if (p.parent && index[p.parent]) {
      index[p.parent].children.push(entry);
    } else {
      NAV_FOLDERS.length; // 兜底忽略
    }
  });

  const rootOrder = NAV_FOLDERS.map(f => index[f.id]);

  function renderNode(entry) {
    const wrap = document.createElement("div");
    if (entry.isFolder) {
      wrap.className = "tree-folder";
      wrap.dataset.nodeKey = entry.data.id;
      const totalDesc = countPages(entry);
      wrap.innerHTML =
        '<div class="folder-row">' +
          '<span class="folder-caret">▼</span>' +
          '<span class="folder-ic">' + (entry.data.iconChar || "📁") + '</span>' +
          '<span style="flex:1">' + escapeHtml(entry.data.title) + '</span>' +
          '<span class="folder-count">' + totalDesc + '</span>' +
        '</div>' +
        '<div class="folder-children"></div>';
      wrap.querySelector(".folder-row").addEventListener("click", function () {
        wrap.classList.toggle("closed");
      });
      const box = wrap.querySelector(".folder-children");
      entry.children.forEach(ch => box.appendChild(renderNode(ch)));
      return wrap;
    }

    const p = entry.data;
    wrap.className = "tree-node";
    wrap.dataset.nodeId = p.id;
    const hasKids = entry.children.length > 0;
    const km = kindMeta(p.kind);
    const badge = (km.short === "页面") ? "" : '<span class="node-kind-badge ' + km.cls + '">' + km.short + '</span>';
    const caret = hasKids ? '<span class="node-caret" title="展开/收起子节点">▼</span>' : '<span class="node-caret" style="visibility:hidden">·</span>';
    wrap.innerHTML =
      '<div class="node-row" title="' + escapeHtml(p.title) + '">' +
        caret + badge +
        '<span class="node-title-text">' + escapeHtml(p.title) + '</span>' +
      '</div>' +
      '<div class="node-children"></div>';

    const rowEl = wrap.querySelector(".node-row");
    rowEl.addEventListener("click", function (e) {
      if (e.target.classList.contains("node-caret") && hasKids) {
        wrap.classList.toggle("closed-node");
        return;
      }
      selectPage(p.id, "");
    });
    const caretEl = wrap.querySelector(".node-caret");
    if (hasKids) {
      caretEl.addEventListener("mouseenter", function () { caretEl.style.cursor = "pointer"; });
    }
    const kidsBox = wrap.querySelector(".node-children");
    entry.children.forEach(ch => kidsBox.appendChild(renderNode(ch)));
    return wrap;
  }

  function countPages(folderEntry) {
    let n = 0;
    folderEntry.children.forEach(function (c) {
      if (c.isFolder) n += countPages(c);
      else { n += 1; n += countChildren(c); }
    });
    return n;
  }
  function countChildren(entry) {
    let n = 0;
    entry.children.forEach(function (c) { n += 1 + countChildren(c); });
    return n;
  }

  function escapeHtml(s) {
    return String(s || "").replace(/[&<>"']/g, function (ch) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[ch];
    });
  }

  const rootNodes = document.createElement("div");
  rootOrder.forEach(f => rootNodes.appendChild(renderNode(f)));
  treeRoot.appendChild(rootNodes);

  function findFolderOf(pageId) {
    const f = NAV_FOLDERS.find(fd => fd.default_page === pageId);
    if (f) return f.id;
    const p = NAV_PAGE_MAP[pageId];
    if (!p) return null;
    let cur = p.parent;
    while (cur) {
      if (index[cur] && index[cur].isFolder) return cur;
      cur = index[cur] ? index[cur].parentId : null;
    }
    // 三级节点可能挂在另一个页面下面，沿 parent 链找 folder
    let cur2 = p.parent;
    while (cur2) {
      if (index[cur2] && index[cur2].isFolder) return cur2.id;
      cur2 = index[cur2] ? index[cur2].parentId : null;
    }
    return null;
  }

  function expandAncestors(nodeId) {
    let cur = index[nodeId] ? index[nodeId].parentId : null;
    while (cur) {
      const el = findElementByKey(cur);
      if (el) {
        el.classList.remove("closed");
        el.classList.remove("closed-node");
      }
      cur = index[cur] ? index[cur].parentId : null;
    }
  }

  function findElementByKey(key) {
    return treeRoot.querySelector('[data-node-id="' + key + '"]') || treeRoot.querySelector('[data-node-key="' + key + '"]');
  }

  function renderInspector(p) {
    const km = kindMeta(p.kind);
    document.getElementById("insp-badge").textContent = p.kind;
    document.getElementById("insp-badge").className = "insp-badge " + km.inspCls;
    document.getElementById("insp-prd").textContent = "对应 PRD：" + p.prd;
    document.getElementById("insp-title").textContent = p.title;
    document.getElementById("insp-summary").textContent = p.summary;
    document.getElementById("insp-entry").textContent = p.entry;
    const ul = document.getElementById("insp-rules");
    ul.innerHTML = "";
    p.rules.forEach(function (r) {
      const li = document.createElement("li");
      li.textContent = r;
      ul.appendChild(li);
    });
    const rel = document.getElementById("insp-related");
    rel.innerHTML = "";
    p.related.forEach(function (pair) {
      const raw = pair[0];
      const label = pair[1];
      const idPart = raw.split("?")[0];
      const queryPart = raw.indexOf("?") >= 0 ? raw.substring(raw.indexOf("?") + 1) : "";
      if (!NAV_PAGE_MAP[idPart]) return;
      const btn = document.createElement("button");
      btn.className = "rel-btn";
      btn.innerHTML = "<span>" + escapeHtml(label) + "</span><span class='arrow'>›</span>";
      btn.addEventListener("click", function () {
        selectPage(idPart, queryPart);
      });
      rel.appendChild(btn);
    });
    document.getElementById("insp-file").textContent = "prototype/pages/" + p.file;
  }

  let currentId = null;
  let currentQuery = "";

  function selectPage(pageId, query) {
    const p = NAV_PAGE_MAP[pageId];
    if (!p) return;
    currentId = pageId;
    currentQuery = query || "";
    iframe.src = "pages/" + p.file + (query ? "?" + query : "");

    treeRoot.querySelectorAll(".node-row.active").forEach(el => el.classList.remove("active"));
    const el = findElementByKey(pageId);
    if (el) {
      el.querySelector(".node-row").classList.add("active");
      expandAncestors(pageId);
      setTimeout(() => el.scrollIntoView({ block: "nearest", behavior: "smooth" }), 30);
    }

    const chain = [];
    let cur = p.parent;
    while (cur && index[cur]) {
      chain.unshift(index[cur].data.title);
      cur = index[cur].parentId;
    }
    crumbEl.innerHTML = chain.map(c => "<span>" + escapeHtml(c) + "</span>").join('<span class="crumb-sep">/</span>') + '<span class="crumb-sep">/</span><b>' + escapeHtml(p.title) + "</b>";
    stateBadge.textContent = "节点 " + p.id + (query ? " ?" + query : "");
    renderInspector(p);
    try { history.replaceState(null, "", "#" + pageId + (query ? "?" + query : "")); } catch (e) {}
  }

  // 监听 iframe 内 postMessage 跳转（跨域 file:// 同样适用）
  window.addEventListener("message", function (e) {
    const d = e.data || {};
    if (d.type === "navigate" && d.pageId && NAV_PAGE_MAP[d.pageId]) {
      selectPage(d.pageId, d.query || "");
    }
  });

  openAloneBtn.addEventListener("click", function () {
    if (!currentId) return;
    const p = NAV_PAGE_MAP[currentId];
    window.open("pages/" + p.file + (currentQuery ? "?" + currentQuery : ""), "_blank");
  });

  document.getElementById("btn-expand-all").addEventListener("click", function () {
    treeRoot.querySelectorAll(".tree-folder, .tree-node").forEach(el => {
      el.classList.remove("closed");
      el.classList.remove("closed-node");
    });
  });
  document.getElementById("btn-collapse-all").addEventListener("click", function () {
    treeRoot.querySelectorAll(".tree-folder").forEach(el => el.classList.add("closed"));
  });

  // 搜索过滤
  searchInput.addEventListener("input", function () {
    const q = searchInput.value.trim().toLowerCase();
    if (!q) {
      treeRoot.style.display = "";
      let emptyTip = document.getElementById("tree-empty-tip");
      if (emptyTip) emptyTip.remove();
      return;
    }
    let matched = 0;
    treeRoot.querySelectorAll(".tree-node").forEach(function (el) {
      const id = el.dataset.nodeId;
      const p = NAV_PAGE_MAP[id];
      const hit = (p.title + " " + p.summary + " " + p.prd + " " + id).toLowerCase().indexOf(q) >= 0;
      el.style.display = hit ? "" : "none";
      if (hit) { matched++; expandAncestors(id); }
    });
    // 让有可见子节点的 folder 展开显示
    treeRoot.querySelectorAll(".tree-folder").forEach(function (fd) {
      const visibleChildren = Array.from(fd.querySelectorAll(".tree-node")).some(n => n.style.display !== "none");
      fd.style.display = visibleChildren ? "" : "none";
      if (visibleChildren) {
        fd.classList.remove("closed");
        fd.querySelectorAll(":scope > .folder-children > .tree-node").forEach(function (n) {
          // 若子节点或孙节点有命中，则展开中间父节点
        });
      }
    });
    // 展开所有中间节点的子容器，确保搜到的深层节点可见
    if (q) {
      treeRoot.querySelectorAll(".tree-node").forEach(n => n.classList.remove("closed-node"));
    }
    let tip = document.getElementById("tree-empty-tip");
    if (!matched) {
      if (!tip) {
        tip = document.createElement("div");
        tip.id = "tree-empty-tip";
        tip.className = "tree-empty";
        tip.textContent = "没有找到匹配「" + searchInput.value + "」的页面或弹窗";
        treeRoot.appendChild(tip);
      }
    } else if (tip) tip.remove();
  });

  function parseHash() {
    const hash = window.location.hash.replace(/^#/, "");
    let initId = "home-pending-loc";
    let initQ = "";
    if (hash) {
      const parts = hash.split("?");
      if (NAV_PAGE_MAP[parts[0]]) initId = parts[0];
      if (parts[1]) initQ = parts[1];
    }
    return { id: initId, q: initQ };
  }

  // 支持直接改 URL hash 定位（如 index.html#channels）
  window.addEventListener("hashchange", function () {
    const h = parseHash();
    if (h.id !== currentId || h.q !== currentQuery) {
      selectPage(h.id, h.q);
    }
  });

  // 初始化定位
  const init = parseHash();
  selectPage(init.id, init.q);
})();
