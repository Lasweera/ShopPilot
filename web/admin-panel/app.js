'use strict';
// ShopPilot Super Admin panel. No libraries; every piece of text goes in as text, never as HTML.

const API = '/api/v1/admin';
const root = document.getElementById('app');
const session = {
  get token() { try { return sessionStorage.getItem('sp-admin-token'); } catch { return null; } },
  set token(v) { try { v ? sessionStorage.setItem('sp-admin-token', v) : sessionStorage.removeItem('sp-admin-token'); } catch { /* private window */ } },
  get admin() { try { return JSON.parse(sessionStorage.getItem('sp-admin') || 'null'); } catch { return null; } },
  set admin(v) { try { v ? sessionStorage.setItem('sp-admin', JSON.stringify(v)) : sessionStorage.removeItem('sp-admin'); } catch { /* private window */ } },
};

function h(tag, attrs, ...kids) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === undefined || v === null || v === false) continue;
    if (k === 'class') el.className = v;
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
    else if (k === 'value') el.value = v;
    else el.setAttribute(k, v === true ? '' : v);
  }
  for (const kid of kids.flat()) if (kid !== null && kid !== undefined && kid !== false) put(el, kid.nodeType ? kid : String(kid));
  return el;
}

/** Adds things to a page, skipping the empty ones. */
const put = (el, ...kids) => el.append(...kids.flat().filter((k) => k !== null && k !== undefined && k !== false));

const money = (n, c = 'LKR') => `${c} ${Number(n).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
const when = (d) => (d ? new Date(d).toLocaleString() : '');
const day = (d) => (d ? new Date(d).toLocaleDateString() : '');
const pill = (text, kind) => h('span', { class: `pill ${kind}` }, text);
const statusPill = (s) => pill(s.replace(/_/g, ' ').toLowerCase().replace(/^./, (c) => c.toUpperCase()), { ACTIVE: 'ok', APPROVED: 'ok', VERIFIED: 'ok', SUSPENDED: 'warn', SUBMITTED: 'warn', PAYMENT_SUBMITTED: 'warn', REVOKED: 'bad', REJECTED: 'bad', NONE: 'mute' }[s] || 'mute');

async function api(path, options = {}) {
  const res = await fetch(API + path, {
    method: options.method || 'GET',
    headers: { 'content-type': 'application/json', ...(session.token ? { authorization: `Bearer ${session.token}` } : {}) },
    body: options.body ? JSON.stringify(options.body) : undefined,
  });
  let data = null;
  try { data = await res.json(); } catch { /* no body */ }
  if (res.status === 401 && session.token && path !== '/login') {
    signOut('Your session ended. Sign in again.');
    throw new Error('Signed out');
  }
  if (!res.ok) throw new Error(Array.isArray(data?.message) ? data.message.join(', ') : data?.message || `Something went wrong (${res.status})`);
  return data;
}

// ---- dialogs ----

function dialog(build) {
  const d = h('dialog');
  const close = () => { d.close(); d.remove(); };
  d.append(...build(close).filter(Boolean));
  d.addEventListener('cancel', () => d.remove());
  document.body.append(d);
  d.showModal();
  return d;
}

/** Asks for a reason before something serious. */
function askReason({ title, text, action, danger, needsCheck, onDone }) {
  dialog((close) => {
    const reason = h('textarea', { id: 'reason', rows: 3, maxlength: 300, required: true });
    const check = needsCheck ? h('input', { type: 'checkbox', id: 'sure' }) : null;
    const error = h('p', { class: 'error', role: 'alert' });
    const go = h('button', { class: `btn ${danger ? 'danger' : 'primary'}`, type: 'button' }, action);
    go.addEventListener('click', async () => {
      error.textContent = '';
      if (reason.value.trim().length < 3) { error.textContent = 'Write a reason.'; return; }
      if (check && !check.checked) { error.textContent = 'Tick the box to confirm.'; return; }
      go.disabled = true;
      try { await onDone(reason.value.trim()); close(); } catch (e) { error.textContent = e.message; go.disabled = false; }
    });
    return [
      h('h2', {}, title), h('p', {}, text),
      h('label', { for: 'reason' }, 'Reason (kept in the audit trail)'), reason,
      check && h('label', { class: 'check', for: 'sure' }, check, needsCheck),
      error,
      h('div', { class: 'row' }, go, h('button', { class: 'btn', type: 'button', onclick: close }, 'Cancel')),
    ];
  });
}

function confirmApprove(p, onDone) {
  dialog((close) => {
    const check = h('input', { type: 'checkbox', id: 'seen' });
    const error = h('p', { class: 'error', role: 'alert' });
    const go = h('button', { class: 'btn primary', type: 'button' }, 'Approve and issue licence');
    go.addEventListener('click', async () => {
      if (!check.checked) { error.textContent = 'Tick the box to confirm.'; return; }
      go.disabled = true;
      try { await onDone(); close(); } catch (e) { error.textContent = e.message; go.disabled = false; }
    });
    return [
      h('h2', {}, 'Approve this payment?'),
      h('p', {}, `${p.business.name}: ${p.plan}, order ${p.orderReference}`),
      h('p', {}, `Bank reference ${p.bankReference}, ${money(p.amount, p.currency)}`),
      p.duplicateReference && h('p', { class: 'error' }, 'This bank reference has been used more than once. Check the bank carefully.'),
      h('label', { class: 'check', for: 'seen' }, check, `I have seen ${money(p.expectedAmount, p.currency)} credited in the bank account with this reference. A slip alone is not proof.`),
      error,
      h('div', { class: 'row' }, go, h('button', { class: 'btn', type: 'button', onclick: close }, 'Cancel')),
    ];
  });
}

function refundDialog(l, done) {
  dialog((close) => {
    const amount = h('input', { id: 'amt', inputmode: 'decimal', required: true });
    const reason = h('textarea', { id: 'why', rows: 3, maxlength: 300 });
    const ref = h('input', { id: 'ref', maxlength: 80 });
    const error = h('p', { class: 'error', role: 'alert' });
    const go = h('button', { class: 'btn primary', type: 'button' }, 'Record refund');
    go.addEventListener('click', async () => {
      const n = Number(amount.value);
      if (!(n > 0)) { error.textContent = 'Enter the amount.'; return; }
      if (reason.value.trim().length < 3) { error.textContent = 'Write a reason.'; return; }
      go.disabled = true;
      try { await api(`/orders/${l.orderId}/refund`, { method: 'POST', body: { amount: n, reason: reason.value.trim(), reference: ref.value.trim() || undefined } }); close(); done(); } catch (e) { error.textContent = e.message; go.disabled = false; }
    });
    return [h('h2', {}, `Record a refund for ${l.business.name}`), h('p', { class: 'note' }, 'Only after the money has gone back to the customer at the bank.'),
      h('label', { for: 'amt' }, 'Amount refunded'), amount, h('label', { for: 'why' }, 'Reason (kept in the audit trail)'), reason, h('label', { for: 'ref' }, 'Bank reference of the refund (optional)'), ref, error,
      h('div', { class: 'row' }, go, h('button', { class: 'btn', type: 'button', onclick: close }, 'Cancel'))];
  });
}

async function exportBusinesses() {
  try {
    const rows = await api('/export/businesses');
    const cell = (v) => `"${String(v ?? '').replace(/"/g, '""')}"`;
    const head = ['business', 'owner', 'email', 'registered', 'licence', 'plan'];
    const csv = [head.join(','), ...rows.map((r) => head.map((k) => cell(r[k])).join(','))].join('\r\n');
    const a = h('a', { href: URL.createObjectURL(new Blob(['\uFEFF' + csv], { type: 'text/csv' })), download: `businesses-${new Date().toISOString().slice(0, 10)}.csv` });
    document.body.append(a); a.click(); a.remove();
  } catch (e) { alert(e.message); }
}

async function showSlip(id) {
  try {
    const { data } = await api(`/payments/${id}/receipt`);
    const type = data.startsWith('/9j/') ? 'jpeg' : 'png';
    dialog((close) => [h('h2', {}, 'Transfer slip'), h('img', { src: `data:image/${type};base64,${data}`, alt: 'Photo of the transfer slip' }), h('div', { class: 'row' }, h('button', { class: 'btn', onclick: close }, 'Close'))]);
  } catch (e) { alert(e.message); }
}

// ---- screens ----

const isTop = () => session.admin?.role === 'SUPER_ADMIN';
const can = (...roles) => isTop() || roles.includes(session.admin?.role);

const screens = {
  async dashboard(el) {
    const d = await api('/dashboard');
    const stat = (n, label, go) => h('button', { class: 'card', style: 'text-align:left;cursor:pointer', onclick: () => go && show(go) }, h('div', { class: 'stat' }, n), h('div', { class: 'stat-label' }, label));
    put(el, 
      h('h1', {}, 'Dashboard'),
      h('div', { class: 'cards' },
        stat(d.paymentsToCheck, 'Payments to check', can('FINANCE') ? 'payments' : null),
        stat(d.pendingPayments, 'Orders waiting for payment'),
        stat(d.activeLicenses, 'Active licences', 'licences'),
        stat(d.businesses, 'Registered businesses', 'businesses')),
      h('h2', {}, 'Recently issued'),
      d.recent.length ? table(['Business', 'Plan', 'Issued'], d.recent.map((r) => [r.business, r.plan, when(r.issuedAt)])) : h('p', { class: 'empty' }, 'No licences yet.'));
  },

  async payments(el) {
    let status = 'SUBMITTED';
    const holder = h('div');
    const load = async () => {
      holder.replaceChildren(h('p', { class: 'note' }, 'Loading…'));
      const rows = await api('/payments' + (status ? `?status=${status}` : ''));
      holder.replaceChildren(rows.length ? h('div', { class: 'table-wrap' }, table(
        ['Sent', 'Business', 'Order', 'Bank reference', 'Amount', 'Status', ''],
        rows.map((p) => [
          when(p.createdAt),
          p.business.name,
          h('span', {}, p.orderReference, h('br'), h('span', { class: 'note' }, p.plan)),
          h('span', {}, p.bankReference, p.duplicateReference && [' ', pill('Used before', 'bad')], h('br'), h('span', { class: 'note' }, `Transfer ${day(p.transferDate)}`)),
          h('span', {}, money(p.amount, p.currency), p.amount !== p.expectedAmount && [h('br'), pill(`Price ${money(p.expectedAmount, p.currency)}`, 'warn')]),
          h('span', {}, statusPill(p.status), p.reason && h('div', { class: 'note' }, p.reason)),
          h('div', { class: 'row' },
            p.hasReceipt && h('button', { class: 'btn', onclick: () => showSlip(p.id) }, 'Slip'),
            p.status === 'SUBMITTED' && h('button', { class: 'btn primary', onclick: () => confirmApprove(p, async () => { await api(`/payments/${p.id}/approve`, { method: 'POST' }); load(); }) }, 'Approve'),
            p.status === 'SUBMITTED' && h('button', { class: 'btn danger', onclick: () => askReason({ title: 'Reject this payment', text: `${p.business.name} will see the reason and can send new details.`, action: 'Reject', danger: true, onDone: async (reason) => { await api(`/payments/${p.id}/reject`, { method: 'POST', body: { reason } }); load(); } }) }, 'Reject')),
        ]))) : h('p', { class: 'empty' }, 'Nothing here.'));
    };
    const filter = h('select', { id: 'status', 'aria-label': 'Show' },
      ...[['SUBMITTED', 'Waiting to be checked'], ['APPROVED', 'Approved'], ['REJECTED', 'Rejected'], ['', 'All']].map(([v, t]) => h('option', { value: v }, t)));
    filter.addEventListener('change', () => { status = filter.value; load(); });
    put(el, h('div', { class: 'row spread' }, h('h1', {}, 'Payments'), h('div', {}, filter)), h('p', { class: 'note' }, 'Approve only after you have seen the money in the bank account.'), holder);
    await load();
  },

  async businesses(el) {
    const holder = h('div');
    const load = async (q = '') => {
      const rows = await api('/businesses' + (q ? `?q=${encodeURIComponent(q)}` : ''));
      holder.replaceChildren(rows.length ? h('div', { class: 'table-wrap' }, table(['Business', 'Owner', 'Registered', 'Licence', 'Devices', ''],
        rows.map((b) => [b.name, b.owner ? h('span', {}, b.owner.name, h('br'), h('span', { class: 'note' }, b.owner.email)) : '', day(b.createdAt), h('span', {}, statusPill(b.licenseStatus), b.plan && h('div', { class: 'note' }, b.plan)), b.devices,
          b.licenseId && h('button', { class: 'btn', onclick: () => show('licence', b.licenseId) }, 'Open')]))) : h('p', { class: 'empty' }, 'No businesses match.'));
    };
    const search = h('input', { type: 'search', placeholder: 'Search by business name or owner email', 'aria-label': 'Search' });
    let timer;
    search.addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(() => load(search.value.trim()), 300); });
    put(el, h('div', { class: 'row spread' }, h('h1', {}, 'Businesses'), isTop() && h('button', { class: 'btn', onclick: exportBusinesses }, 'Export (CSV)')), search, h('div', { style: 'height:12px' }), holder);
    await load();
  },

  async licences(el) {
    const rows = await api('/licenses');
    put(el, h('h1', {}, 'Licences'), rows.length ? h('div', { class: 'table-wrap' }, table(['Business', 'Plan', 'Status', 'Issued', ''],
      rows.map((l) => [l.business.name, l.plan, statusPill(l.status), when(l.issuedAt), h('button', { class: 'btn', onclick: () => show('licence', l.id) }, 'Open')]))) : h('p', { class: 'empty' }, 'No licences yet.'));
  },

  async licence(el, id) {
    const l = await api(`/licenses/${id}`);
    const reload = () => show('licence', id);
    const refunds = await api(`/licenses/${id}/refunds`);
    const actions = [];
    if (l.status === 'ACTIVE' && can('SUPPORT', 'FINANCE')) actions.push(h('button', { class: 'btn', onclick: async () => { const { key } = await api(`/licenses/${id}/resend`, { method: 'POST' }); dialog((close) => [h('h2', {}, 'Licence key'), h('p', { class: 'note' }, 'Send this to the owner. Treat it like a password.'), h('textarea', { rows: 6, readonly: true }, key), h('div', { class: 'row' }, h('button', { class: 'btn', onclick: close }, 'Close'))]); } }, 'Show licence key'));
    if (isTop() && l.status === 'ACTIVE') actions.push(h('button', { class: 'btn danger', onclick: () => askReason({ title: 'Suspend this licence', text: `${l.business.name} will be locked out of shop work the next time its devices check in.`, action: 'Suspend', danger: true, onDone: async (reason) => { await api(`/licenses/${id}/suspend`, { method: 'POST', body: { reason } }); reload(); } }) }, 'Suspend'));
    if (isTop() && l.status === 'SUSPENDED') actions.push(h('button', { class: 'btn primary', onclick: () => askReason({ title: 'Reactivate this licence', text: 'The shop can work again.', action: 'Reactivate', onDone: async (reason) => { await api(`/licenses/${id}/reactivate`, { method: 'POST', body: { reason } }); reload(); } }) }, 'Reactivate'));
    if (isTop() && l.status !== 'REVOKED') actions.push(h('button', { class: 'btn danger', onclick: () => askReason({ title: 'Revoke this licence', text: 'Revoking is for exceptional cases and cannot be undone.', action: 'Revoke', danger: true, needsCheck: 'I understand this cannot be undone.', onDone: async (reason) => { await api(`/licenses/${id}/revoke`, { method: 'POST', body: { reason } }); reload(); } }) }, 'Revoke'));
    put(el, 
      h('div', { class: 'row spread' }, h('h1', {}, l.business.name), statusPill(l.status)),
      h('p', {}, `${l.plan.name}: up to ${l.plan.maxDevices} device(s), ${l.plan.maxUsers} user(s), ${l.plan.maxBranches} branch(es)`),
      l.reason && h('p', { class: 'error' }, `Reason: ${l.reason}`),
      h('div', { class: 'row' }, actions, h('button', { class: 'btn', onclick: () => show('licences') }, 'Back')),
      h('h2', {}, 'Refunds'),
      refunds.length ? table(['When', 'Amount', 'Reason', 'Bank reference', 'By'], refunds.map((r) => [when(r.createdAt), money(r.amount, r.currency), r.reason, r.reference || '', r.adminEmail])) : h('p', { class: 'note' }, 'None recorded.'),
      can('FINANCE') && l.status !== 'REVOKED' && h('div', { class: 'row', style: 'margin-top:8px' }, h('button', { class: 'btn', onclick: () => refundDialog(l, reload) }, 'Record a refund')),
      h('p', { class: 'note' }, 'This records a refund you have already made at the bank. ShopPilot does not move money.'),
      h('h2', {}, 'Devices'),
      l.devices.length ? table(['Device', 'Last user', 'Last seen', 'Status', ''], l.devices.map((d) => [d.name, d.lastUser || '', when(d.lastSeenAt), d.revokedAt ? pill('Deactivated', 'mute') : pill('Active', 'ok'),
        !d.revokedAt && can('SUPPORT') && h('button', { class: 'btn danger', onclick: () => askReason({ title: `Deactivate ${d.name}`, text: 'This device stops working at its next check. Other devices are not affected.', action: 'Deactivate', danger: true, onDone: async (reason) => { await api(`/devices/${l.business.id}/${encodeURIComponent(d.id)}/deactivate`, { method: 'POST', body: { reason } }); reload(); } }) }, 'Deactivate')])) : h('p', { class: 'note' }, 'No devices yet.'),
      h('h2', {}, 'History'),
      table(['When', 'What', 'By', 'Reason'], l.events.map((e) => [when(e.createdAt), e.type.replace(/_/g, ' ').toLowerCase(), e.actor, e.reason || ''])));
  },

  async support(el) {
    let status = 'OPEN';
    const holder = h('div');
    const load = async () => {
      const rows = await api('/support' + (status ? `?status=${status}` : ''));
      holder.replaceChildren(rows.length ? h('div', { class: 'table-wrap' }, table(['Received', 'From', 'Business', 'About', 'Message', 'Status', ''],
        rows.map((r) => [when(r.createdAt), h('span', {}, r.name || '', h('br'), h('span', { class: 'note' }, r.email)), r.business || '', r.category.toLowerCase(), h('span', {}, r.message, r.note && h('div', { class: 'note' }, `Note: ${r.note}`)), statusPill(r.status),
          h('div', { class: 'row' },
            r.status !== 'IN_PROGRESS' && h('button', { class: 'btn', onclick: () => setStatus(r, 'IN_PROGRESS') }, 'Working on it'),
            r.status !== 'CLOSED' && h('button', { class: 'btn primary', onclick: () => setStatus(r, 'CLOSED') }, 'Close'))]))) : h('p', { class: 'empty' }, 'Nothing here.'));
    };
    const setStatus = (r, to) => dialog((close) => {
      const note = h('textarea', { rows: 3, maxlength: 500 });
      const error = h('p', { class: 'error', role: 'alert' });
      const go = h('button', { class: 'btn primary', type: 'button' }, 'Save');
      go.addEventListener('click', async () => { try { await api(`/support/${r.id}`, { method: 'POST', body: { status: to, note: note.value.trim() || undefined } }); close(); load(); } catch (e) { error.textContent = e.message; } });
      return [h('h2', {}, to === 'CLOSED' ? 'Close this request' : 'Mark as in progress'), h('label', {}, 'Note (optional, for the team)'), note, error, h('div', { class: 'row' }, go, h('button', { class: 'btn', type: 'button', onclick: close }, 'Cancel'))];
    });
    const filter = h('select', { 'aria-label': 'Show' }, ...[['OPEN', 'Open'], ['IN_PROGRESS', 'In progress'], ['CLOSED', 'Closed'], ['', 'All']].map(([v, t]) => h('option', { value: v }, t)));
    filter.addEventListener('change', () => { status = filter.value; load(); });
    put(el, h('div', { class: 'row spread' }, h('h1', {}, 'Support requests'), h('div', {}, filter)), holder);
    await load();
  },

  async plans(el) {
    const plans = await api('/plans');
    const form = () => dialog((close) => {
      const f = Object.fromEntries(['code', 'name', 'amount', 'currency', 'maxDevices', 'maxUsers', 'maxBranches'].map((k) => [k, h('input', { id: k, required: true })]));
      f.currency.value = 'LKR'; f.maxDevices.value = 2; f.maxUsers.value = 5; f.maxBranches.value = 1;
      const error = h('p', { class: 'error', role: 'alert' });
      const save = h('button', { class: 'btn primary', type: 'button' }, 'Save plan');
      save.addEventListener('click', async () => {
        try {
          await api('/plans', { method: 'PUT', body: { code: f.code.value.trim(), name: f.name.value.trim(), amount: Number(f.amount.value), currency: f.currency.value.trim(), maxDevices: Number(f.maxDevices.value), maxUsers: Number(f.maxUsers.value), maxBranches: Number(f.maxBranches.value), active: true } });
          close(); show('plans');
        } catch (e) { error.textContent = e.message; }
      });
      return [h('h2', {}, 'New or changed plan'), h('p', { class: 'note' }, 'Using an existing code changes that plan. Prices never change licences already sold.'),
        ...[['code', 'Code (letters, numbers, dashes)'], ['name', 'Name'], ['amount', 'Price'], ['currency', 'Currency'], ['maxDevices', 'Devices'], ['maxUsers', 'Users'], ['maxBranches', 'Branches']].flatMap(([k, t]) => [h('label', { for: k }, t), f[k]]),
        error, h('div', { class: 'row' }, save, h('button', { class: 'btn', type: 'button', onclick: close }, 'Cancel'))];
    });
    put(el, h('div', { class: 'row spread' }, h('h1', {}, 'Plans'), isTop() && h('button', { class: 'btn primary', onclick: form }, 'Add or change a plan')),
      plans.length ? table(['Code', 'Name', 'Price', 'Devices', 'Users', 'Branches', 'On sale'], plans.map((p) => [p.code, p.name, money(p.amount, p.currency), p.maxDevices, p.maxUsers, p.maxBranches, p.active ? 'Yes' : 'No'])) : h('p', { class: 'empty' }, 'No plans yet.'));
  },

  async audit(el) {
    const holder = h('div');
    const load = async (q = '') => {
      const rows = await api('/audit' + (q ? `?q=${encodeURIComponent(q)}` : ''));
      holder.replaceChildren(rows.length ? h('div', { class: 'table-wrap' }, table(['When', 'Admin', 'Action', 'Target', 'Detail', 'From'], rows.map((a) => [when(a.createdAt), a.adminEmail, a.action.replace(/_/g, ' ').toLowerCase(), a.target || '', a.detail || '', a.ip || '']))) : h('p', { class: 'empty' }, 'Nothing found.'));
    };
    const search = h('input', { type: 'search', placeholder: 'Search by action or admin', 'aria-label': 'Search' });
    let timer;
    search.addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(() => load(search.value.trim()), 300); });
    put(el, h('h1', {}, 'Audit trail'), search, h('div', { style: 'height:12px' }), holder);
    await load();
  },
};

function table(head, rows) {
  return h('table', {}, h('thead', {}, h('tr', {}, head.map((t) => h('th', {}, t)))), h('tbody', {}, rows.map((r) => h('tr', {}, r.map((c) => h('td', {}, c))))));
}

// ---- shell ----

const NAV = [['dashboard', 'Dashboard', []], ['payments', 'Payments', ['FINANCE']], ['businesses', 'Businesses', ['SUPPORT', 'FINANCE']], ['licences', 'Licences', ['SUPPORT', 'FINANCE']], ['support', 'Support', ['SUPPORT']], ['plans', 'Plans', []], ['audit', 'Audit trail', ['FINANCE']]];
let current = 'dashboard';

async function show(name, arg) {
  current = name === 'licence' ? 'licences' : name;
  renderShell();
  const main = document.getElementById('main');
  try {
    await screens[name](main, arg);
  } catch (e) {
    if (e.message !== 'Signed out') main.replaceChildren(h('p', { class: 'error', role: 'alert' }, e.message), h('button', { class: 'btn', onclick: () => show(name, arg) }, 'Try again'));
  }
}

function renderShell() {
  const main = h('main', { id: 'main', tabindex: '-1' });
  const admin = session.admin;
  root.replaceChildren(h('div', { class: 'shell' },
    h('nav', { 'aria-label': 'Main' },
      h('div', { class: 'brand' }, 'ShopPilot Admin'),
      NAV.filter(([, , roles]) => can(...roles)).map(([key, label]) => h('button', { 'aria-current': key === current ? 'page' : null, onclick: () => show(key) }, label)),
      h('div', { class: 'who' }, admin?.name, h('br'), admin?.role.replace('_', ' ').toLowerCase(), h('br'), h('button', { class: 'btn', style: 'margin-top:8px', onclick: () => signOut() }, 'Sign out'))),
    main));
}

function signOut(message) {
  session.token = null;
  session.admin = null;
  renderLogin(message);
}

function renderLogin(message) {
  const email = h('input', { id: 'email', type: 'email', autocomplete: 'username', required: true });
  const password = h('input', { id: 'password', type: 'password', autocomplete: 'current-password', required: true });
  const code = h('input', { id: 'code', inputmode: 'numeric', autocomplete: 'one-time-code', maxlength: 6, required: true });
  const error = h('p', { class: 'error', role: 'alert' }, message || '');
  const go = h('button', { class: 'btn primary', type: 'submit' }, 'Sign in');
  const form = h('form', {}, h('label', { for: 'email' }, 'Email'), email, h('label', { for: 'password' }, 'Password'), password,
    h('label', { for: 'code' }, 'Six-digit code from your authenticator app'), code, error, go);
  form.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    go.disabled = true;
    error.textContent = '';
    try {
      const r = await api('/login', { method: 'POST', body: { email: email.value.trim(), password: password.value, code: code.value.trim() } });
      session.token = r.token;
      session.admin = r.admin;
      show('dashboard');
    } catch (e) {
      error.textContent = e.message;
      go.disabled = false;
      password.value = '';
      code.value = '';
    }
  });
  root.replaceChildren(h('div', { class: 'login' }, h('h1', {}, 'ShopPilot Admin'), h('p', { class: 'note' }, 'For the ShopPilot operator only.'), form));
  email.focus();
}

if (session.token && session.admin) show('dashboard');
else renderLogin();
