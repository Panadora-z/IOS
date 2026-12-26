(() => {
  'use strict';

  const $ = (id) => document.getElementById(id);
  let token = sessionStorage.getItem('panadora_token') || '';
  let activeProject = null;

  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('/sw.js').catch(() => {});
  }

  function toast(msg) {
    const el = $('toast');
    el.textContent = msg;
    el.style.display = 'block';
    clearTimeout(toast._t);
    toast._t = setTimeout(() => { el.style.display = 'none'; }, 2800);
  }

  function esc(s) {
    return String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  }

  function vnd(n) {
    return Number(n || 0).toLocaleString('vi-VN') + ' VND';
  }

  async function api(path, opts = {}) {
    const headers = Object.assign({}, opts.headers || {});
    if (token) headers['Authorization'] = 'Bearer ' + token;
    if (opts.body && !(opts.body instanceof FormData) && !headers['Content-Type']) {
      headers['Content-Type'] = 'application/json';
    }
    const res = await fetch(path, Object.assign({}, opts, { headers }));
    if (res.status === 401 && path !== '/api/auth/login') {
      token = '';
      sessionStorage.removeItem('panadora_token');
      $('loginOverlay').classList.remove('hidden');
      throw new Error('Phiên đã hết hạn, vui lòng nhập lại PIN.');
    }
    const ct = res.headers.get('content-type') || '';
    const data = ct.includes('application/json') ? await res.json() : await res.text();
    if (!res.ok) throw new Error((data && data.error) || `HTTP ${res.status}`);
    return data;
  }

  // --- Auth ---
  async function tryLogin() {
    $('pinErr').textContent = '';
    try {
      const r = await api('/api/auth/login', { method: 'POST', body: JSON.stringify({ pin: $('pinInput').value.trim() }) });
      token = r.token;
      sessionStorage.setItem('panadora_token', token);
      $('pinInput').value = '';
      $('loginOverlay').classList.add('hidden');
      await initApp();
      toast('Đã kết nối Panadora!');
    } catch (e) {
      $('pinErr').textContent = e.message;
    }
  }
  $('pinSubmitBtn').onclick = tryLogin;
  $('pinInput').addEventListener('keydown', (e) => { if (e.key === 'Enter') tryLogin(); });
  $('logoutBtn').onclick = () => {
    token = '';
    sessionStorage.removeItem('panadora_token');
    $('loginOverlay').classList.remove('hidden');
  };

  // --- Tabs ---
  document.querySelectorAll('nav.bottom-nav button').forEach((btn) => {
    btn.onclick = () => {
      document.querySelectorAll('nav.bottom-nav button').forEach((b) => b.classList.remove('active'));
      document.querySelectorAll('.tab-panel').forEach((p) => p.classList.remove('active'));
      btn.classList.add('active');
      $('tab-' + btn.dataset.tab).classList.add('active');
      if (btn.dataset.tab === 'projects') loadProjects();
      if (btn.dataset.tab === 'quote') loadActiveProject();
    };
  });

  // --- Init ---
  async function initApp() {
    await Promise.all([loadNics(), loadStaticLists(), loadActiveProject(), loadProjects()]);
  }

  async function loadNics() {
    const nics = await api('/api/nics');
    const sel = $('nicSelect');
    sel.innerHTML = nics.map((n) => `<option value="${esc(n.id)}">${esc(n.name)} (${esc(n.ipAddress)}/${n.prefixLength})</option>`).join('') || '<option value="">Không có NIC</option>';
  }

  async function loadStaticLists() {
    const [tpls, banks] = await Promise.all([api('/api/rtsp/templates'), api('/api/banks')]);
    $('rtspFamily').innerHTML = tpls.map((t) => `<option value="${esc(t.familyId)}">${esc(t.familyId)} (${t.defaultPort})</option>`).join('');
    $('qBank').innerHTML = banks.map((b) => `<option value="${esc(b.bin)}">${esc(b.shortName)} — ${esc(b.fullName)} (${esc(b.bin)})</option>`).join('');
  }

  // --- Tab 1: Scan & Protocols ---
  $('refreshNicsBtn').onclick = () => loadNics().then(() => toast('Đã làm mới card mạng.'));
  $('scanBtn').onclick = async () => {
    $('scanBtn').disabled = true;
    $('scanList').innerHTML = '<div class="item"><span class="item-meta">Đang quét mạng LAN...</span></div>';
    try {
      const devs = await api('/api/scan', {
        method: 'POST',
        body: JSON.stringify({ nicId: $('nicSelect').value, preset: $('presetSelect').value, customRange: $('customRange').value.trim() })
      });
      if (!devs.length) {
        $('scanList').innerHTML = '<div class="item"><span class="item-meta">Không tìm thấy thiết bị nào.</span></div>';
      } else {
        $('scanList').innerHTML = devs.map((d, i) => `
          <div class="item" data-idx="${i}">
            <div>
              <div class="item-title">${esc(d.ipAddress)} <span class="badge">${esc(d.effectiveVendor)}</span></div>
              <div class="item-meta">MAC: ${esc(d.macAddress || '-')} • Cổng: ${esc(d.openPortsSummary || '-')}</div>
            </div>
            <button data-pick="${i}" style="min-height:34px;padding:4px 10px">Chọn</button>
          </div>`).join('');
        $('scanList').querySelectorAll('button[data-pick]').forEach((b) => {
          b.onclick = () => {
            const d = devs[Number(b.dataset.pick)];
            $('devHost').value = d.ipAddress;
            $('devPort').value = d.openPorts.includes(80) ? 80 : (d.openPorts[0] || 80);
            $('devPass').value = '';
            toast(`Đã chọn ${d.ipAddress}`);
          };
        });
      }
    } catch (e) {
      $('scanList').innerHTML = `<div class="item"><span class="item-meta" style="color:var(--err)">${esc(e.message)}</span></div>`;
    } finally {
      $('scanBtn').disabled = false;
    }
  };

  async function callDevice(endpoint, allowBasic = false) {
    $('devOut').textContent = 'Đang truy vấn thiết bị...';
    try {
      const res = await api(endpoint, {
        method: 'POST',
        body: JSON.stringify({
          host: $('devHost').value.trim(),
          port: Number($('devPort').value) || 80,
          username: $('devUser').value.trim(),
          password: $('devPass').value,
          allowCleartextBasic: allowBasic
        })
      });
      if (res.requiresBasicAuthOptIn && !allowBasic) {
        if (confirm(`Thiết bị ${$('devHost').value.trim()} chỉ hỗ trợ HTTP Basic (mật khẩu dạng rõ trên LAN). Cho phép gửi riêng cho thiết bị này?`)) {
          return callDevice(endpoint, true);
        }
      }
      $('devOut').textContent = `[${res.protocol}] ${res.success ? 'THÀNH CÔNG' : 'THẤT BẠI'}\nHãng: ${res.manufacturer}\nModel: ${res.model}\nFW: ${res.firmwareVersion}\nSerial: ${res.serialNumber}\nGhi chú: ${res.message}`;
    } catch (e) {
      $('devOut').textContent = 'Lỗi: ' + e.message;
    }
  }
  $('btnOnvif').onclick = () => callDevice('/api/device/onvif');
  $('btnIsapi').onclick = () => callDevice('/api/device/isapi');
  $('btnDahua').onclick = () => callDevice('/api/device/dahua');
  $('btnRtsp').onclick = async () => {
    $('devOut').textContent = 'Đang kiểm tra RTSP TCP...';
    try {
      const r = await api('/api/device/rtsp', {
        method: 'POST',
        body: JSON.stringify({
          familyId: $('rtspFamily').value,
          host: $('devHost').value.trim(),
          port: 554,
          username: $('devUser').value.trim(),
          password: $('devPass').value,
          saveToProject: true
        })
      });
      $('devOut').textContent = `URL: ${r.rtspUrlRedacted}\nKết quả: ${r.passed ? 'ĐẠT' : 'CHƯA ĐẠT'} | Codec: ${r.detectedCodec || '-'}\nTCP: ${r.tcpReachable} | OPTIONS: ${r.rtspOptionsOk} | DESCRIBE: ${r.rtspDescribeOk}\n${r.message}`;
    } catch (e) { $('devOut').textContent = 'Lỗi: ' + e.message; }
  };

  // --- Tab 2: Projects ---
  async function loadActiveProject() {
    const data = await api('/api/projects/active');
    activeProject = data.project;
    $('headerProj').textContent = `Dự án: ${activeProject.name}`;
    $('pName').value = activeProject.name || '';
    $('pClient').value = activeProject.clientName || '';
    $('pPhone').value = activeProject.phone || '';
    renderQuote(data.project, data.totals);
  }

  async function loadProjects() {
    const [idx, wars] = await Promise.all([api('/api/projects'), api('/api/warranties')]);
    $('projList').innerHTML = idx.map((p) => `
      <div class="item ${activeProject && p.id === activeProject.id ? 'selected' : ''}">
        <div>
          <div class="item-title">${esc(p.name)}</div>
          <div class="item-meta">${esc(p.clientName || 'Chưa có KH')} • ${p.deviceCount} thiết bị</div>
        </div>
        <button data-act="${esc(p.id)}" style="min-height:34px;padding:4px 10px">Mở</button>
      </div>`).join('');
    $('projList').querySelectorAll('button[data-act]').forEach((b) => {
      b.onclick = async () => {
        await api(`/api/projects/${encodeURIComponent(b.dataset.act)}/activate`, { method: 'POST' });
        await loadActiveProject();
        await loadProjects();
        toast('Đã chuyển dự án.');
      };
    });

    $('warrantyList').innerHTML = wars.length
      ? wars.map((w) => `<div class="item"><div><div class="item-title">${esc(w.item.itemName)}</div><div class="item-meta">${esc(w.item.projectName)} • Còn ${w.daysRemaining} ngày</div></div><span class="badge ${w.status === 0 ? 'err' : w.status === 1 ? 'warn' : 'ok'}">${w.status === 0 ? 'Hết hạn' : w.status === 1 ? 'Sắp hết' : 'Còn BH'}</span></div>`).join('')
      : '<div class="item"><span class="item-meta">Chưa có thiết bị theo dõi bảo hành.</span></div>';
  }

  $('saveProjBtn').onclick = async () => {
    await api('/api/projects/active', {
      method: 'PUT',
      body: JSON.stringify({ name: $('pName').value, clientName: $('pClient').value, phone: $('pPhone').value })
    });
    await loadActiveProject();
    await loadProjects();
    toast('Đã lưu dự án.');
  };
  $('newProjBtn').onclick = async () => {
    await api('/api/projects', { method: 'POST', body: JSON.stringify({ name: `Công trình ${new Date().toLocaleDateString('vi-VN')}` }) });
    await loadActiveProject();
    await loadProjects();
    toast('Đã tạo dự án mới.');
  };
  $('exportCsvBtn').onclick = () => { window.location.href = `/api/materials/csv?token=${encodeURIComponent(token)}`; };

  // --- Tab 3: Tools ---
  $('btnPing').onclick = async () => {
    $('diagOut').textContent = 'Đang TCP Ping...';
    const firstPort = Number(($('diagPorts').value.match(/\d+/) || [80])[0]);
    const r = await api('/api/diag/ping', { method: 'POST', body: JSON.stringify({ host: $('diagHost').value.trim(), port: firstPort, count: 4 }) });
    $('diagOut').textContent = `TCP Ping ${r.host}:${r.port} — Nhận ${r.received}/${r.sent} (Mất ${r.lossPercent}%)\nMin ${r.minMs} | Avg ${r.avgMs} | Max ${r.maxMs} | Jitter ${r.jitterMs} ms\n${r.diagnosticHint}`;
  };
  $('btnPorts').onclick = async () => {
    $('diagOut').textContent = 'Đang kiểm tra cổng...';
    const r = await api('/api/diag/ports', { method: 'POST', body: JSON.stringify({ host: $('diagHost').value.trim(), ports: $('diagPorts').value }) });
    $('diagOut').textContent = r.map((x) => `Port ${x.port} (${x.serviceName}): ${x.isOpen ? 'MỞ ' + x.latencyMs + 'ms' : 'Đóng'}`).join('\n');
  };
  $('btnCgnat').onclick = async () => {
    $('diagOut').textContent = 'Đang kiểm tra CGNAT / Traceroute...';
    const r = await api('/api/diag/cgnat', { method: 'POST', body: JSON.stringify({ target: $('diagHost').value.trim() || '1.1.1.1' }) });
    $('diagOut').textContent = `Public IP: ${r.publicIp || 'Offline'}\n[${r.confidence}] ${r.explanation}\n` + r.hops.map((h) => `Hop ${h.ttl}: ${h.address} (${h.latencyMs}ms)`).join('\n');
  };
  $('btnDoh').onclick = async () => {
    $('diagOut').textContent = 'Đang truy vấn DoH...';
    const r = await api('/api/diag/doh', { method: 'POST', body: JSON.stringify({ domain: $('diagHost').value.trim() || 'cloudflare.com', recordType: 'A' }) });
    $('diagOut').textContent = r.success ? `${r.domain} (${r.latencyMs}ms):\n${r.answers.join('\n')}` : `Lỗi: ${r.error}`;
  };
  $('btnCalcHdd').onclick = async () => {
    try {
      const r = await api('/api/calc/storage', {
        method: 'POST',
        body: JSON.stringify({
          cameraCount: Number($('hddCams').value), resolutionMp: Number($('hddMp').value),
          fps: Number($('hddFps').value), codec: Number($('hddCodec').value),
          hoursPerDay: 24, retentionDays: Number($('hddDays').value),
          includeAudio: true, customBitrateMbpsPerCam: 0,
          raid: Number($('hddRaid').value), driveCount: Number($('hddDrives').value), driveSizeTb: Number($('hddSize').value)
        })
      });
      $('hddOut').textContent = `Bitrate/cam: ${r.bitrateMbpsPerCamera} Mbps | Tổng: ${r.totalBandwidthMbps} Mbps\nMỗi ngày: ${r.dailyStorageGb} GB | Cần: ${r.requiredUsableTb} TB\nKhả dụng RAID: ${r.raidUsableCapacityTb} TB → ${r.capacitySufficient ? 'ĐỦ ✓' : 'THIẾU (cần ≥ ' + r.recommendedMinDrives + ' ổ)'}`;
    } catch (e) { $('hddOut').textContent = 'Lỗi: ' + e.message; }
  };
  $('btnSubnet').onclick = async () => {
    const r = await api('/api/calc/subnet', { method: 'POST', body: JSON.stringify({ cidr: $('subCidr').value.trim() }) });
    $('subOut').textContent = r.isValid
      ? `CIDR: ${r.cidrNotation} | Mask: ${r.subnetMask}\nNet: ${r.networkAddress} | Broadcast: ${r.broadcastAddress}\nHost: ${r.firstUsableHost} — ${r.lastUsableHost} (${r.usableHostCount})`
      : 'Lỗi: ' + r.error;
  };
  $('btnOui').onclick = async () => {
    const r = await api('/api/oui/' + encodeURIComponent($('ouiMac').value.trim()));
    $('subOut').textContent = r.vendor || 'Không tìm thấy tiền tố MAC trong bảng OUI.';
  };
  $('btnCat').onclick = async () => {
    const cams = await api('/api/catalog/cameras?q=' + encodeURIComponent($('catSearch').value.trim()));
    $('catList').innerHTML = cams.slice(0, 20).map((c) => `
      <div class="item"><div><div class="item-title">${esc(c.brand)} ${esc(c.model)}</div><div class="item-meta">${c.widthPx}x${c.heightPx} • ${esc(c.lensesSummary)} • ${esc(c.poeSpec)}</div></div></div>`).join('') || '<div class="item"><span class="item-meta">Không có kết quả.</span></div>';
  };

  // --- Tab 4: Quote & VietQR ---
  function renderQuote(proj, t) {
    const activeLines = (proj.quote.lines || []).filter((l) => !l.isDeleted);
    $('quoteLines').innerHTML = activeLines.map((l) => `
      <div class="item">
        <div>
          <div class="item-title">${esc(l.name)}</div>
          <div class="item-meta">${l.quantity} ${esc(l.unit)} × ${vnd(l.unitPrice)} = <b>${vnd(l.lineTotal)}</b></div>
        </div>
        <button class="danger" data-del="${esc(l.id)}" style="min-height:34px;padding:4px 10px">Xóa</button>
      </div>`).join('') || '<div class="item"><span class="item-meta">Chưa có dòng báo giá nào.</span></div>';

    $('quoteLines').querySelectorAll('button[data-del]').forEach((b) => {
      b.onclick = async () => {
        const res = await api(`/api/quote/line/${encodeURIComponent(b.dataset.del)}`, { method: 'DELETE' });
        renderQuote(res.project, res.totals);
      };
    });

    $('quoteTotals').textContent = `Tạm tính: ${vnd(t.subtotal)}\nChiết khấu: -${vnd(t.discountTotal)}\nVAT: ${vnd(t.vatAmount)}\nTỔNG CỘNG: ${vnd(t.grandTotal)}\nTiền cọc: ${vnd(t.depositAmount)} | Còn lại: ${vnd(t.balanceDue)}`;
    $('qDisc').value = proj.quote.discountPercent || 0;
    $('qVat').value = proj.quote.vatPercent || 8;
    $('qVatOn').value = String(Boolean(proj.quote.vatEnabled));
    $('qDep').value = proj.quote.depositAmount || 0;
    if (proj.contractor.bankBin) $('qBank').value = proj.contractor.bankBin;
    $('qAcct').value = proj.contractor.bankAccountNumber || '';

    if (proj.contractor.bankAccountNumber) {
      $('qrWrap').innerHTML = `<img src="/api/quote/vietqr?token=${encodeURIComponent(token)}&ts=${Date.now()}" alt="VietQR" /><div class="item-meta" style="margin-top:6px">VietQR EMVCo chuẩn NAPAS</div>`;
    } else {
      $('qrWrap').innerHTML = '<div class="item-meta">Nhập số tài khoản để hiển thị mã VietQR nhận cọc.</div>';
    }
  }

  $('btnAddLine').onclick = async () => {
    const name = $('qLineName').value.trim();
    if (!name) return;
    const res = await api('/api/quote/line', {
      method: 'POST',
      body: JSON.stringify({ name, unit: 'Cái', quantity: Number($('qLineQty').value) || 1, unitPrice: Number($('qLinePrice').value) || 0, warrantyMonths: 24 })
    });
    $('qLineName').value = '';
    renderQuote(res.project, res.totals);
  };
  $('btnSaveQuote').onclick = async () => {
    const res = await api('/api/quote/settings', {
      method: 'PUT',
      body: JSON.stringify({
        discountPercent: Number($('qDisc').value) || 0,
        vatEnabled: $('qVatOn').value === 'true',
        vatPercent: Number($('qVat').value) || 8,
        depositAmount: Number($('qDep').value) || 0,
        bankBin: $('qBank').value,
        bankAccountNumber: $('qAcct').value.trim()
      })
    });
    renderQuote(res.project, res.totals);
    toast('Đã cập nhật báo giá & VietQR!');
  };
  $('btnPdfQuote').onclick = () => { window.location.href = `/api/export/quote-pdf?token=${encodeURIComponent(token)}`; };
  $('btnPdfAcc').onclick = () => { window.location.href = `/api/export/acceptance-pdf?token=${encodeURIComponent(token)}`; };
  $('btnXlsx').onclick = () => { window.location.href = `/api/export/quote-xlsx?token=${encodeURIComponent(token)}`; };

  // --- Tab 5: Backup & Logs ---
  $('btnExpBak').onclick = async () => {
    try {
      const res = await fetch('/api/backup/export', {
        method: 'POST',
        headers: { 'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json' },
        body: JSON.stringify({ passphrase: $('bakPass').value })
      });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const blob = await res.blob();
      const a = document.createElement('a');
      a.href = URL.createObjectURL(blob);
      a.download = `Panadora-backup-${new Date().toISOString().slice(0, 10)}.panabak`;
      a.click();
      toast('Đã tải bản sao lưu.');
    } catch (e) { $('bakOut').textContent = 'Lỗi: ' + e.message; }
  };

  $('btnImpBak').onclick = async () => {
    const f = $('bakFile').files[0];
    if (!f) { toast('Chọn tệp .panabak trước.'); return; }
    const fd = new FormData();
    fd.append('file', f);
    fd.append('passphrase', $('bakPass').value);
    try {
      const s = await api('/api/backup/import', { method: 'POST', body: fd });
      $('bakOut').textContent = `Gộp thành công!\nDự án mới: ${s.projectsAdded} | Đã gộp: ${s.projectsMerged} | Vật tư: ${s.materialsMerged}\n` + (s.warnings && s.warnings.length ? '⚠ ' + s.warnings.join('\n') : '');
      await loadActiveProject();
    } catch (e) { $('bakOut').textContent = 'Lỗi: ' + e.message; }
  };

  $('btnLoadLogs').onclick = async () => {
    const r = await api('/api/logs');
    $('logOut').textContent = r.text;
  };
  $('btnClearLogs').onclick = async () => {
    await api('/api/logs', { method: 'DELETE' });
    $('logOut').textContent = '(Đã xóa nhật ký lỗi)';
  };

  // Boot
  if (token) {
    $('loginOverlay').classList.add('hidden');
    initApp().catch(() => { $('loginOverlay').classList.remove('hidden'); });
  }
})();
