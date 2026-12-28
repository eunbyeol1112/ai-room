(() => {
'use strict'
const cfg = window.AIROOM || {}
const isDemo = window.AIROOM_DEMO === true || new URLSearchParams(location.search).has('demo') || !cfg.url
const app = document.getElementById('app')
let E = { claude: '클로드', gpt: 'GPT', muse: '뮤즈' }
const who = n => n === '팀장' ? 'AI 팀장' : n
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]))
const $ = (q, el = document) => el.querySelector(q)
const store = { get(k) { try { return localStorage.getItem('airoom.' + k) } catch { return null } }, set(k, v) { try { localStorage.setItem('airoom.' + k, v) } catch {} } }

// ---------- 서버 ----------
let sb = null
const MSG = { no_pc: 'PC 연결 프로그램을 먼저 켜 주세요. 이미 정리하는 중이면 끝날 때까지 기다려 주세요.', no_permission: '이 작업을 할 권한이 없어요.', bad_name: '이름은 띄어쓰기와 @ 없이 12자까지 쓸 수 있어요.', already: '지금 합치고 있어요. 조금만 기다려 주세요.', name_taken: '이미 쓰고 있는 이름이에요.', bad_length: '내용이 비어 있거나 너무 길어요.', too_many: '진행 중인 업무가 너무 많아요. 끝난 뒤 다시 보내 주세요.',
  invalid_credentials: '이메일이나 비밀번호가 맞지 않아요.', user_already_exists: '이미 가입한 이메일이에요. 로그인해 주세요.', email_not_confirmed: '메일로 받은 확인 링크를 먼저 눌러 주세요.', weak_password: '비밀번호를 8자 이상으로 정해 주세요.' }
const say = e => MSG[e?.code] || Object.entries(MSG).find(([k]) => (e?.message || '').includes(k))?.[1] || '연결이 불안정해요. 잠시 뒤 다시 시도해 주세요.'
const api = isDemo ? window.AIROOM_MOCK : {
  async rpc(fn, a) { const { data, error } = await sb.rpc(fn, a); if (error) throw error; return data },
  async signIn(email, password) { const { error } = await sb.auth.signInWithPassword({ email, password }); if (error) throw error },
  async signUp(email, password) { const { data, error } = await sb.auth.signUp({ email, password }); if (error) throw error; return !!data.session },
  async signOut() { await sb.auth.signOut() },
  async session() { return (await sb.auth.getSession()).data.session },
  watch(ws, cb) {
    const c = sb.channel('room-' + ws)
    for (const table of ['messages', 'steps', 'jobs']) c.on('postgres_changes', { event: '*', schema: 'public', table, filter: 'workspace_id=eq.' + ws }, cb)
    c.subscribe(); return () => sb.removeChannel(c)
  }
}

// ---------- 캐릭터 (직접 그린 그림) ----------
// 처음 셋은 정해진 모습, 새로 온 AI는 이름에 따라 모양과 색이 정해진다
function look(k) {
  const B = { claude: ['#F0A254', '#C46F1C', '#B5640F'], gpt: ['#58B898', '#23765D', '#1D7359'], muse: ['#A98AE3', '#6A48B3', '#6D49BC'] }
  if (B[k]) return { c: B[k], f: k }
  const P = [['#6FB1E0', '#2B6EA3', '#24638F'], ['#E68BA6', '#AE4567', '#A33C5E'], ['#D9C04F', '#8F7A12', '#7A6810'], ['#E3876E', '#A94A30', '#9E4129'], ['#77C4C9', '#2B7C82', '#256E74'], ['#9FA9B5', '#55616E', '#4C5763']]
  let h = 7; for (const ch of String(k)) h = (h * 31 + ch.charCodeAt(0)) >>> 0
  return { c: P[h % 6], f: ['round', 'square', 'tall'][(h >>> 4) % 3] }
}
function folk(engine, mode) {
  const L = look(engine), c = L.c, f = L.f
  const shape = { claude: 'M12 66V34a21 21 0 0 1 42 0v32z', gpt: 'M9 66q-2-40 24-42 26 2 24 42z', muse: 'M12 66q0-22 8-34l13-14 13 14q8 12 8 34z', round: 'M8 66V46a25 25 0 0 1 50 0v20z', square: 'M12 66V32q0-10 10-10h22q10 0 10 10v34z', tall: 'M16 66V30a17 17 0 0 1 34 0v36z' }[f]
  const top = { claude: `<path d="M33 13V5m0 0c6-5 11-2 11 1-4 3-8 2-11-1z" stroke="${c[1]}" stroke-width="2.5" fill="#7DB565" stroke-linejoin="round"/>`,
    gpt: `<path d="M14 28q2-15 21-14 17 1 18 12-18-6-39 2z" fill="${c[1]}"/><circle cx="36" cy="12" r="3" fill="${c[1]}"/>`,
    muse: `<path d="M14 40q0-21 19-21t19 21" fill="none" stroke="${c[1]}" stroke-width="4"/><rect x="9" y="37" width="8" height="13" rx="4" fill="${c[1]}"/><rect x="49" y="37" width="8" height="13" rx="4" fill="${c[1]}"/>`,
    round: `<path d="M17 27q-3-13 5-15 4 6 5 11zM49 27q3-13-5-15-4 6-5 11z" fill="${c[1]}"/>`,
    square: `<path d="M33 22V11" stroke="${c[1]}" stroke-width="3"/><circle cx="33" cy="9" r="4.5" fill="${c[1]}"/>`,
    tall: `<path d="M14 27h38l-5-8H19z" fill="${c[1]}"/>` }[f]
  const eyes = mode === 'off' ? `<path d="M22 43q3 3 6 0m10 0q3 3 6 0" stroke="#22313F" stroke-width="2.4" fill="none" stroke-linecap="round"/>`
    : `<circle cx="25" cy="42" r="2.6" fill="#22313F"/><circle cx="41" cy="42" r="2.6" fill="#22313F"/>`
  const lap = mode === 'work' ? `<path d="M13 70l3-15h34l3 15z" fill="#fff" stroke="#22313F" stroke-width="2" stroke-linejoin="round"/><circle cx="33" cy="62" r="2" fill="${c[1]}"/>` : ''
  return `<svg viewBox="0 0 66 70" aria-hidden="true"><ellipse cx="33" cy="67" rx="25" ry="4" fill="#22313F" opacity=".13"/><g class="bod"><path d="${shape}" fill="${c[0]}"/>${top}${eyes}<path d="M30 48q3 3 6 0" stroke="#22313F" stroke-width="2.2" fill="none" stroke-linecap="round"/></g>${lap}</svg>`
}
const hill = `<svg class="hill" viewBox="0 0 800 140" preserveAspectRatio="none" aria-hidden="true"><path d="M0 74Q180 44 390 66T800 58V140H0z" fill="var(--grass)"/><path d="M0 108Q240 88 470 104T800 98V140H0z" fill="var(--grass2)" opacity=".55"/></svg>`

// ---------- 글 표시: 전부 이스케이프한 뒤 간단한 서식만 ----------
function md(t) {
  const inl = s => esc(s).replace(/\*\*(.+?)\*\*/g, '<b>$1</b>').replace(/`([^`]+)`/g, '<b>$1</b>')
  const L = String(t ?? '').replace(/\r/g, '').split('\n'), o = []
  for (let i = 0; i < L.length; i++) {
    const s = L[i]
    if (/^```/.test(s)) { const b = []; while (++i < L.length && !/^```/.test(L[i])) b.push(L[i]); o.push(`<pre>${esc(b.join('\n'))}</pre>`) }
    else if (/^\s*\|.*\|\s*$/.test(s)) {
      const r = []; for (; i < L.length && /^\s*\|.*\|\s*$/.test(L[i]); i++) if (!/^[\s|:-]+$/.test(L[i])) r.push(L[i].trim().slice(1, -1).split('|').map(c => inl(c.trim())))
      i--; o.push(`<div class="tw"><table><tr>${(r[0] || []).map(c => `<th>${c}</th>`).join('')}</tr>${r.slice(1).map(x => `<tr>${x.map(c => `<td>${c}</td>`).join('')}</tr>`).join('')}</table></div>`)
    } else if (/^#{1,6}\s/.test(s)) o.push(`<h4>${inl(s.replace(/^#+\s*/, ''))}</h4>`)
    else if (/^\s*([-*•]|\d+[.)])\s/.test(s)) {
      const n = /^\s*\d/.test(s), re = n ? /^\s*(\d+)[.)]\s+/ : /^\s*[-*•]\s+/, b = [], st = n ? s.match(/\d+/)[0] : 1
      for (; i < L.length && re.test(L[i]); i++) b.push(`<li>${inl(L[i].replace(re, ''))}</li>`)
      if (!b.length) { o.push(`<p>${inl(s)}</p>`); continue }
      i--; o.push(n ? `<ol start="${st}">${b.join('')}</ol>` : `<ul>${b.join('')}</ul>`)
    } else if (s.trim() && !/^\s*-{3,}\s*$/.test(s)) { const b = [s]; while (L[i + 1]?.trim() && !/^(```|#{1,6}\s|\s*([-*•]|\d+[.)])\s|\s*\|)/.test(L[i + 1])) b.push(L[++i]); o.push(`<p>${b.map(inl).join('<br>')}</p>`) }
  }
  return `<div class="md">${o.join('')}</div>`
}

// ---------- 상태 ----------
let ws = null, S = null, msgs = new Map(), tab = 'chat', unwatch = null, timer = 0, busy = false, again = false, code = null
const opened = new Set()
function toast(t) { $('.toast')?.remove(); const d = document.createElement('div'); d.className = 'toast'; d.setAttribute('role', 'status'); d.textContent = t; document.body.append(d); setTimeout(() => d.remove(), 3200) }

// ---------- 처음 화면 ----------
function gate(html) {
  app.innerHTML = `<div class="gate"><div class="scene">${hill}<div class="folk">${['claude', 'gpt', 'muse'].map(e => `<div class="one">${folk(e)}<b>${E[e]}</b></div>`).join('')}</div></div><main>${html}</main></div>`
}
function login(mode = 'in', err = '') {
  gate(`<h1>${mode === 'in' ? 'AI 단톡방' : '계정 만들기'}</h1><p>클로드, GPT, 뮤즈에게 한 방에서 일을 맡기세요.</p>
  <form><label class="field"><span>이메일</span><input name="email" type="email" autocomplete="email" required></label>
  <label class="field"><span>비밀번호</span><input name="pw" type="password" minlength="8" autocomplete="${mode === 'in' ? 'current-password' : 'new-password'}" required></label>
  ${err ? `<div class="err" role="alert">${esc(err)}</div>` : ''}<button class="btn">${mode === 'in' ? '로그인' : '계정 만들기'}</button></form>
  <button class="btn text" data-sw>${mode === 'in' ? '계정 만들기' : '이미 계정이 있어요'}</button>`)
  $('[data-sw]').onclick = () => login(mode === 'in' ? 'up' : 'in')
  $('form').onsubmit = async ev => {
    ev.preventDefault(); const f = ev.target, b = $('.btn', f); b.disabled = true
    try {
      if (mode === 'in') await api.signIn(f.email.value, f.pw.value)
      else if (!await api.signUp(f.email.value, f.pw.value)) return login('in', '메일로 보낸 확인 링크를 누른 뒤 로그인해 주세요.')
      start()
    } catch (e) { login(mode, say(e)); $('[name=email]').value = f.email.value }
  }
}
function makeRoom(err = '') {
  gate(`<h1>방 만들기</h1><p>회사나 브랜드마다 방을 하나씩 만들어요. 자료와 대화는 방끼리 섞이지 않아요.</p>
  <form><label class="field"><span>방 이름</span><input name="n" maxlength="40" required placeholder="예: 우리 회사 마케팅"></label>${err ? `<div class="err" role="alert">${esc(err)}</div>` : ''}<button class="btn">방 만들기</button></form>
  ${ws ? '<button class="btn text" data-back>돌아가기</button>' : ''}`)
  if (ws) $('[data-back]').onclick = () => enter(ws)
  $('form').onsubmit = async ev => { ev.preventDefault(); $('.btn', ev.target).disabled = true; try { enter(await api.rpc('create_workspace', { p_name: ev.target.n.value })) } catch (e) { makeRoom(say(e)) } }
}
let rooms = []
async function start() {
  try {
    if (!await api.session()) return login()
    rooms = await api.rpc('my_workspaces', {})
    if (!rooms.length) return makeRoom()
    const last = store.get('ws'); enter(rooms.some(r => r.id === last) ? last : rooms[0].id)
  } catch (e) { login('in', say(e)) }
}

// ---------- 방 ----------
async function enter(id) {
  ws = id; store.set('ws', id); msgs.clear(); S = null; tab = 'chat'; code = null; unwatch?.()
  app.innerHTML = `<div class="shell">
  <nav class="nav" aria-label="메뉴"><div class="brand">AI 단톡방</div>${[['chat', '단톡방'], ['jobs', '업무'], ['team', '우리 팀']].map(([k, n]) => `<button data-tab="${k}">${n}</button>`).join('')}</nav>
  <div>${isDemo ? '<div class="demo">체험용 화면이에요. 답변은 미리 써 둔 예시예요.</div>' : ''}<header class="top"><h1></h1><button class="pc" data-tab="team"><i></i><span></span></button></header></div>
  <div class="body"><section class="pane chat" aria-label="단톡방"><div class="scene"></div><div class="log" tabindex="0"><div></div></div>
    <form class="say"><div><div class="chips"></div><div class="box"><textarea aria-label="지시 입력" placeholder="AI 팀에게 할 일을 적어 주세요" maxlength="4000" rows="1"></textarea><button class="btn">보내기</button></div></div></form></section>
    <section class="pane jobs" aria-label="업무"></section><section class="pane team" aria-label="우리 팀"></section></div></div>`
  app.querySelectorAll('[data-tab]').forEach(b => b.onclick = () => go(b.dataset.tab))
  const ta = $('.box textarea'), f = $('.say')
  const fit = () => { ta.style.height = '46px'; ta.style.height = Math.min(150, ta.scrollHeight + 2) + 'px' }
  ta.oninput = fit
  ta.onkeydown = e => { if (e.key === 'Enter' && !e.shiftKey && !e.isComposing && matchMedia('(pointer:fine)').matches) { e.preventDefault(); f.requestSubmit() } }
  f.onsubmit = async e => {
    e.preventDefault(); const t = ta.value.trim(), b = $('.box .btn'); if (!t || b.disabled) return
    b.disabled = true
    try { await api.rpc('send_message', { p_ws: ws, p_body: t }); ta.value = ''; fit(); await load(); bottom() } catch (x) { toast(say(x)) } finally { b.disabled = false; ta.focus() }
  }
  go('chat'); await load(); bottom(); team()
  unwatch = api.watch(ws, () => load())
}
function go(t) {
  tab = t; const wide = matchMedia('(min-width:1000px)').matches
  app.querySelectorAll('.nav [data-tab]').forEach(b => b.dataset.tab === t ? b.setAttribute('aria-current', 'page') : b.removeAttribute('aria-current'))
  for (const k of ['chat', 'jobs', 'team']) $('.pane.' + k).classList.toggle('show', k === t)
  $('.body').classList.toggle('two', wide && t === 'chat'); if (t === 'team') team()
}
addEventListener('resize', () => $('.shell') && go2())
const ink = e => look(e).c[2]
const go2 = () => $('.body').classList.toggle('two', matchMedia('(min-width:1000px)').matches && tab === 'chat')
const bottom = () => { const l = $('.log'); if (l) l.scrollTop = l.scrollHeight }
async function load() {
  if (busy) { again = true; return }
  busy = true; clearTimeout(timer); const id = ws
  try {
    const s = await api.rpc('room_state', { p_ws: id, p_after: Math.max(0, ...msgs.keys()) })
    if (id === ws && $('.shell')) { S = s; for (const m of s.messages) msgs.set(m.id, m); draw() }
  } catch (e) { if ((e?.message || '').includes('JWT')) return start(); $('.pc span') && ($('.pc span').textContent = '다시 연결 중') } finally { busy = false }
  if (again) { again = false; return load() }
  timer = setTimeout(load, document.hidden ? 30000 : S?.jobs.some(j => j.status === 'open') ? 4000 : 12000)
}
document.addEventListener('visibilitychange', () => { if (!document.hidden && $('.shell')) load() })

const cache = {}
const put = (q, h) => { if (cache[q]?.h === h && cache[q].el === $(q)) return false; const el = $(q); el.innerHTML = h; cache[q] = { h, el }; return true }
function draw() {
  $('.top h1').textContent = S.workspace.name
  E = Object.fromEntries(S.ais.map(a => [a.key, a.name]))
  const act = S.ais.filter(a => a.enabled).map(a => a.key)
  const on = S.devices.some(d => d.online), pc = $('.pc'); pc.classList.toggle('on', on)
  $('span', pc).textContent = on ? 'PC 연결됨' : S.devices.length ? 'PC 꺼짐' : 'PC 연결하기'
  const run = S.jobs.flatMap(j => j.steps).find(s => s.status === 'running')
  const open = S.jobs.filter(j => j.status === 'open').length
  const wait = S.me === 'admin' ? S.notes.filter(n => !n.ok).length + (S.workspace.draft ? 1 : 0) : 0
  put('.nav [data-tab=team]', '우리 팀' + (wait ? `<span class="count">${wait}</span>` : ''))
  put('.nav [data-tab=jobs]', '업무' + (open ? `<span class="count">${open}</span>` : ''))
  put('.chat .scene', hill + `<div class="folk ${act.length > 4 ? 'many' : ''}">${act.map(e => {
    const w = run && run.ran_on === e, off = !on || !S.devices.some(d => d.online && d.engines.includes(e))
    return `<button class="one ${w ? 'work' : ''}" data-at="${esc(E[e])}" aria-label="${esc(E[e])} 부르기">${w ? `<em>${esc(who(run.speaker))} 일하는 중</em>` : on && off ? '<em>연결 안 됨</em>' : ''}${folk(e, w ? 'work' : off ? 'off' : '')}<b>${esc(E[e])}</b></button>` }).join('')}</div>`)
  put('.chips', S.roles.filter(r => r.enabled).map(r => `<button type="button" data-at="${esc(r.name)}">@${esc(r.name)}</button>`).join(''))
  app.querySelectorAll('[data-at]').forEach(b => b.onclick = () => { const t = $('.box textarea'), a = '@' + b.dataset.at + ' '; if (!t.value.includes(a)) t.value = a + t.value; t.focus() })
  const l = $('.log'), near = l.scrollHeight - l.scrollTop - l.clientHeight < 90
  let day = '', h = ''; const last = {}
  for (const m of msgs.values()) if (m.kind === 'ai') last[m.job_id] = Math.max(last[m.job_id] || 0, m.id)
  for (const m of [...msgs.values()].sort((a, b) => a.id - b.id)) {
    const d = new Date(m.created_at), dd = d.toLocaleDateString('ko-KR', { month: 'long', day: 'numeric', weekday: 'short' }), tm = d.toLocaleTimeString('ko-KR', { hour: 'numeric', minute: '2-digit' })
    if (dd !== day) { h += `<p class="day">${dd}</p>`; day = dd }
    if (m.kind === 'system') { h += `<p class="note">${esc(m.body)}</p>`; continue }
    if (m.kind === 'user') { h += `<div class="msg me"><div class="bub">${esc(m.body)}</div><time>${tm}</time></div>`; continue }
    const j = S.jobs.find(j => j.id === m.job_id), many = j && j.steps.length > 1 && m.id === last[j.id]
    h += `<div class="msg"><div class="who" style="color:${ink(m.engine)}">${esc(who(m.speaker))}${m.speaker === E[m.engine] ? '' : `<small>${esc(E[m.engine] || '')}</small>`}</div><div class="bub">${md(m.body)}</div>${many ? `<button class="go" data-job="${j.id}"><b>${esc(j.title)}</b> 진행 과정 보기</button>` : ''}<time>${tm}</time></div>`
  }
  if (put('.log>div', h) && near) bottom()
  l.querySelectorAll('[data-job]').forEach(b => b.onclick = () => { if (!$('.body').classList.contains('two')) go('jobs'); $('#j' + b.dataset.job)?.scrollIntoView({ block: 'start' }) })
  jobs()
  if (tab === 'team' && !$('.team').contains(document.activeElement)) team()
}
const KIND = { plan: '업무 나누기', bid: '담당 정하기', work: '작업', review: '확인', report: '최종 보고', merge: '정보 합치기', gather: '기록 정리' }
function jobs() {
  const line = s => {
    const st = s.status === 'queued' ? (new Date(s.not_before) > new Date() ? new Date(s.not_before).toLocaleTimeString('ko-KR', { hour: 'numeric', minute: '2-digit' }) + '에 이어서' : '대기') : s.status === 'running' ? '진행 중' : s.status === 'failed' ? '멈춤' : s.status === 'skipped' ? '하지 않음' : s.verdict === 'return' ? '고쳐 달라고 돌려보냄' : s.verdict === 'pass' ? '통과' : '완료'
    const eng = s.ran_on || s.engine, swap = s.ran_on && s.ran_on !== s.engine && s.speaker !== '검수' ? ` (${esc(E[s.engine])} 대신)` : ''
    if (s.kind === 'bid') {
      let b = null; try { b = JSON.parse(s.output) } catch {}
      return `<li class="${s.status}"><div><b>${esc(s.speaker)}</b> <span>${b ? `${esc(E[b.pick] || b.pick)} 추천. ${esc(b.reason)}` : s.status === 'running' ? '누가 맡을지 생각하는 중' : s.status === 'skipped' ? '의견 없음' : '의견 대기'}</span></div></li>`
    }
    if (s.kind === 'gather' && s.output && /queued|running/.test(s.status)) return `<li class="running"><div><b>${esc(s.speaker)}</b> <span>${esc(s.output)}</span></div></li>`
    const body = s.output && s.status !== 'queued' ? `<div class="res">${md(s.output)}${s.files.length ? `<div class="md" style="margin-top:10px"><h4>만든 파일</h4><ul>${s.files.map(f => `<li>${esc(f)}</li>`).join('')}</ul></div>` : ''}</div>` : ''
    return `<li class="${s.status} ${s.verdict === 'return' ? 'back' : ''}">${body ? `<details data-s="${s.id}" ${opened.has(s.id) ? 'open' : ''}><summary>` : '<div>'}<b>${esc(who(s.speaker))}</b> <span>${s.speaker === E[eng] || !eng ? '' : esc(E[eng] || eng) + swap + ', '}${s.verdict ? '' : KIND[s.kind] + ' '}${st}</span>${body ? ` <span class="open-it">내용</span></summary>${body}</details>` : '</div>'}</li>`
  }
  const wait = S.jobs.some(j => j.status === 'open') && !S.devices.some(d => d.online)
  if (!put('.jobs', `<div class="wrap"><h2>업무</h2>${wait ? '<p class="empty">PC가 꺼져 있어서 기다리고 있어요. PC 연결 프로그램을 켜면 순서대로 처리해요.</p>' : ''}${S.jobs.length ? S.jobs.map(j => `<article class="job" id="j${j.id}"><header><h3>${esc(j.title)}</h3><span class="st ${j.status}">${{ open: j.steps.some(s => s.status === 'running') ? '진행 중' : '대기', done: '완료', failed: '멈춤', cancelled: '취소' }[j.status]}</span></header>
  <ol class="flow">${j.steps.map(line).join('')}</ol><footer><span>${new Date(j.created_at).toLocaleString('ko-KR', { month: 'numeric', day: 'numeric', hour: 'numeric', minute: '2-digit' })}</span>${j.status === 'open' ? `<button class="btn stop" data-stop="${j.id}">멈추기</button>` : ''}</footer></article>`).join('') : '<p class="empty">단톡방에 할 일을 적으면 팀장이 담당을 나누고, 진행 과정이 여기에 보여요.</p>'}</div>`)) return
  $('.jobs').querySelectorAll('details').forEach(d => d.ontoggle = () => opened[d.open ? 'add' : 'delete'](d.dataset.s))
  $('.jobs').querySelectorAll('[data-stop]').forEach(b => b.onclick = async () => { b.disabled = true; try { await api.rpc('cancel_job', { p_job: b.dataset.stop }); load() } catch (e) { toast(say(e)); b.disabled = false } })
}
const ASK = `너는 나와 오래 일한 담당자야. 네가 해온 업무를 다른 AI가 바로 이어받을 수 있게 인수인계 문서를 직접 정리해 줘.

먼저 훑어보기
- 지금 떠오르는 것만 쓰지 말고, 지난 대화, 메모리, 프로젝트, 만든 파일을 가능한 만큼 모두 찾아봐.
- 주제를 바꿔 가며 여러 번 검색해. 예: 광고, 매출 보고, 상세페이지, 배너와 이미지, 영상, SNS, 고객 응대, 주문과 배송, 가격과 행사, 자동화, 문서.
- 최근 것부터 가장 오래된 것까지 봐.

그다음 이 순서로 써 줘
1. 훑어본 범위 (언제부터 언제까지, 찾은 업무 대화 제목 목록, 못 본 부분)
2. 회사, 브랜드, 제품
3. 내가 맡은 일과 함께 일하는 사람
4. 판매 채널, 광고 매체, 기준 수치
5. 해온 업무를 하나씩 전부 (한 일, 과정, 내가 정한 방식, 고쳐 달라고 한 점과 이유, 결과물과 위치, 남은 일)
6. 말투와 결과물 규칙, 하면 안 되는 것
7. 반복 업무와 진행 중인 일
8. 서로 안 맞거나 확인이 필요한 내용

규칙
- 짧게 요약하지 마. 숫자, 이름, 날짜, 내가 한 말까지 구체적으로 써.
- 길면 나눠 쓰고 끝에 "이어서"라고 적어. 내가 "계속"이라고 하면 이어서 써. 다 끝나면 "끝"이라고 적어.
- 실제 기록에 있는 것만 써. 네가 제안만 한 것과 내가 정한 것을 구분해.
- 비밀번호, 계좌와 카드, 고객 개인정보, 사생활, 예전 회사 일은 빼.`
let gatherOpen = null
function gather(ad) {
  if (!ad) return ''
  const n = Object.keys(S.intakes).length, run = S.jobs.some(j => j.status === 'open' && j.steps.some(s => s.kind === 'merge')), d = S.workspace.draft
  if (d) return `<section class="first"><h2>정리한 업무 정보 확인</h2><p class="hint">틀린 내용은 고치고 "확인할 것"은 정리한 뒤 저장해 주세요. 저장해야 AI들이 읽기 시작해요.</p><form data-dr><label class="field"><span>모든 AI가 먼저 읽을 내용</span><textarea name="g" maxlength="8000" style="min-height:340px">${esc(d)}</textarea></label><div class="row"><button class="btn">이 내용으로 시작</button></div></form></section>`
  const open = gatherOpen ?? !S.workspace.guide
  const ing = S.jobs.some(j => j.status === 'open' && j.steps.some(s => s.kind === 'gather'))
  return `<details class="first" data-ga ${open ? 'open' : ''}><summary><h2>업무 정보 모으기</h2></summary><p class="hint">AI마다 해온 업무와 알고 있는 내용이 달라요. 각 AI가 자기 기록을 끝까지 읽고 직접 정리하면, 서로 찾아 읽고 이어서 일할 수 있어요.</p>
  <ol class="how"><li>AI 앱의 설정에서 내 데이터를 내려받아요.</li><li>PC 작업 폴더의 [각자 기록]에서 그 AI 이름 폴더에 받은 파일을 그대로 넣어요.</li><li>아래 버튼을 눌러요. 기록이 많으면 오래 걸리고, 한도가 차면 쉬었다가 이어서 해요.</li></ol>
  <div class="row"><button class="btn" data-gs ${ing ? 'disabled' : ''}>${ing ? '각자 정리하는 중' : 'AI들에게 정리 맡기기'}</button></div>
  <p class="hint">PC 없이 하려면 앱에 아래 질문을 보내고 받은 답을 붙여 넣으세요. 앱이 떠올린 내용만 담겨서 빠지는 일이 있을 수 있어요.</p>
  <div class="row"><button class="btn soft" data-cp>질문 복사하기</button></div>
  ${S.ais.filter(a => a.enabled).map(a => `<label class="field"><span>${esc(a.name)}가 아는 업무 ${S.intakes[a.key] ? '<small>저장됨</small>' : ''}</span><textarea data-in="${esc(a.key)}" maxlength="40000" style="min-height:84px" placeholder="정리가 끝나면 여기에 들어와요. 직접 붙여 넣어도 돼요">${esc(S.intakes[a.key] || '')}</textarea></label>`).join('')}
  <div class="row"><button class="btn" data-mg ${run || !n ? 'disabled' : ''}>${run ? '팀장이 합치는 중' : '하나로 합치기'}</button></div></details>`
}
function team() {
  if (!S) return
  const ad = S.me === 'admin', dis = ad ? '' : 'disabled'
  $('.team').innerHTML = `<div class="wrap">${S.devices.length ? gather(ad) : ''}<h2>PC 연결</h2>
  ${S.devices.map(d => `<div class="dev"><div><b>${esc(d.name)}</b><span>${d.online ? '켜짐' : '꺼짐'}${d.engines.length ? ', ' + d.engines.map(e => esc(E[e] || e)).join(', ') + ' 사용 가능' : ', 연결된 AI 없음'}</span></div>${ad ? `<button class="btn stop" data-rm="${d.id}">연결 해제</button>` : ''}</div>`).join('') || '<p class="empty">AI가 일하려면 PC를 연결해야 해요. PC에서 연결 프로그램을 켜고 아래 코드를 입력하세요.</p>'}
  ${code ? `<div class="code"><strong>${esc(code.slice(0, 5) + ' ' + code.slice(5))}</strong><span class="hint">10분 동안 한 번만 쓸 수 있어요</span></div>` : ''}
  ${ad ? `<div class="row"><button class="btn ${S.devices.length ? 'soft' : ''}" data-code>${code ? '새 코드 만들기' : '연결 코드 만들기'}</button></div>` : ''}
  ${S.devices.length ? '' : gather(ad)}
  <h2>AI</h2><p class="hint" style="margin-top:6px">PC에서 add-ai.cmd를 실행하면 다른 AI를 더 연결할 수 있어요. 연결되면 여기에 저절로 나타나요.</p>
  <div class="ais">${S.ais.map(a => `<label class="ai ${a.enabled ? '' : 'off'}">${folk(a.key, a.enabled ? '' : 'off')}<b>${esc(a.name)}</b><span>${S.devices.some(d => d.engines.includes(a.key)) ? '연결됨' : '연결 안 됨'}</span><input type="checkbox" data-ai="${esc(a.key)}" ${a.enabled ? 'checked' : ''} ${dis} aria-label="${esc(a.name)} 쓰기"></label>`).join('')}</div>
  ${isDemo && ad ? '<div class="row"><button class="btn soft" data-more>예시로 AI 하나 더 넣어 보기</button></div>' : ''}
  <h2>역할</h2><p class="hint" style="margin-top:6px">역할마다 맡길 AI를 바꿀 수 있어요. 쉬거나 연결되지 않은 AI의 일은 다른 AI가 대신해요.</p>
  <div style="margin-top:8px">${S.roles.map(r => `<div class="role ${r.enabled ? '' : 'off'}"><h3>${esc(who(r.name))}</h3><select data-r="${esc(r.key)}" aria-label="${esc(r.name)} 담당 AI" ${dis}>${Object.entries(E).map(([k, n]) => `<option value="${k}" ${k === r.engine ? 'selected' : ''}>${esc(n)}</option>`).join('')}</select><p>${esc(r.duties)}</p>${r.key === 'leader' ? '' : `<label><input type="checkbox" data-on="${esc(r.key)}" ${r.enabled ? 'checked' : ''} ${dis}> 이 역할 쓰기${ad && /^r[0-9a-f]{8}$/.test(r.key) ? `<button type="button" class="btn text" data-del="${esc(r.key)}">삭제</button>` : ''}</label>`}</div>`).join('')}</div>
  ${S.notes.length ? `<h2>함께 아는 것</h2><p class="hint" style="margin-top:6px">AI가 일하면서 알게 된 내용이에요. 저장한 것만 모든 AI가 읽어요.</p><div style="margin-top:8px">${S.notes.map(n => `<div class="dev"><div>${esc(n.body)}<span>${esc(E[n.engine] || '')}${n.ok ? ', 공유 중' : ', 확인 전'}</span></div>${ad ? `${n.ok ? '' : `<button class="btn soft" data-ok="${n.id}">저장</button>`}<button class="btn text" data-no="${n.id}">${n.ok ? '삭제' : '버리기'}</button>` : ''}</div>`).join('')}</div>` : ''}
  ${S.picks.length ? `<h2>AI들이 정한 담당</h2><p class="hint" style="margin-top:6px">역할에 없는 일은 AI들이 서로 의견을 내서 정하고, 다음부터 바로 맡아요.</p><div style="margin-top:8px">${S.picks.map(k => `<div class="role"><h3>${esc(k.topic)}</h3><select data-pk="${esc(k.topic)}" aria-label="${esc(k.topic)} 담당 AI" ${dis}>${Object.entries(E).map(([e, n]) => `<option value="${e}" ${e === k.engine ? 'selected' : ''}>${esc(n)}</option>`).join('')}</select><p>${esc(k.reason)}</p>${ad ? `<label><button type="button" class="btn text" style="margin:0;padding:0" data-re="${esc(k.topic)}">다음에 다시 정하기</button></label>` : ''}</div>`).join('')}</div>` : ''}
  ${ad ? `<details class="add"><summary>새 역할 만들기</summary><form data-nr><label class="field"><span>역할 이름</span><input name="n" maxlength="12" required placeholder="예: 번역"></label><label class="field"><span>맡길 AI</span><select name="e">${Object.entries(E).map(([k, n]) => `<option value="${k}">${esc(n)}</option>`).join('')}</select></label><label class="field"><span>하는 일</span><textarea name="d" maxlength="1000" required style="min-height:90px" placeholder="예: 상세페이지 문구를 영어와 일본어로 옮긴다"></textarea></label><div class="row"><button class="btn">역할 만들기</button></div></form></details>` : ''}
  <h2>우리 회사 기준</h2><form data-g><label class="field"><span>방 이름</span><input name="n" maxlength="40" required value="${esc(S.workspace.name)}" ${dis}></label>
  <label class="field"><span>모든 AI가 먼저 읽는 내용</span><textarea name="g" maxlength="8000" placeholder="예: 무엇을 파는 회사인지, 말투, 쓰면 안 되는 표현, 가격과 목표" ${dis}>${esc(S.workspace.guide)}</textarea></label>${ad ? '<div class="row"><button class="btn">기준 저장</button></div>' : ''}</form>
  <h2>계정</h2>${rooms.length > 1 ? `<label class="field"><span>다른 방으로 이동</span><select data-ws>${rooms.map(r => `<option value="${r.id}" ${r.id === ws ? 'selected' : ''}>${esc(r.name)}</option>`).join('')}</select></label>` : ''}<div class="row"><button class="btn soft" data-new>새 방 만들기</button><button class="btn text" data-out>로그아웃</button></div></div>`
  const T = $('.team'), act = (fn, ok) => async e => { const b = e.currentTarget; b.disabled = true; try { await fn(b); if (ok) toast(ok); await load() } catch (x) { toast(say(x)) } finally { b.disabled = false } }
  const save = (k, d) => { const r = S.roles.find(r => r.key === k), n = { ...r, ...d }; return api.rpc('save_role', { p_ws: ws, p_key: k, p_engine: n.engine, p_duties: n.duties, p_enabled: n.enabled }) }
  T.querySelectorAll('[data-r]').forEach(x => x.onchange = act(b => save(b.dataset.r, { engine: b.value }), '담당 AI를 바꿨어요'))
  T.querySelectorAll('[data-on]').forEach(x => x.onchange = act(b => save(b.dataset.on, { enabled: b.checked }), '저장했어요'))
  T.querySelectorAll('[data-ai]').forEach(x => x.onchange = act(b => api.rpc('set_ai', { p_ws: ws, p_key: b.dataset.ai, p_enabled: b.checked }).then(() => setTimeout(team, 300)), '저장했어요'))
  const ga = $('[data-ga]', T); if (ga) {
    ga.ontoggle = () => gatherOpen = ga.open
    $('[data-cp]', T).onclick = async () => { try { await navigator.clipboard.writeText(ASK); toast('질문을 복사했어요. AI 앱에 붙여 넣으세요') } catch { const t = document.createElement('textarea'); t.value = ASK; t.style.minHeight = '260px'; t.readOnly = true; t.className = 'manual'; if (!$('.manual', ga)) $('[data-cp]', T).parentNode.after(t); $('.manual', ga).select(); toast('아래 질문을 직접 복사해 주세요') } }
    ga.querySelectorAll('[data-in]').forEach(x => x.onchange = async () => { try { await api.rpc('save_intake', { p_ws: ws, p_engine: x.dataset.in, p_body: x.value }); S.intakes[x.dataset.in] = x.value; $('[data-mg]', T).disabled = false; toast('저장했어요') } catch (e) { toast(say(e)) } })
    $('[data-gs]', T).onclick = act(() => api.rpc('gather_start', { p_ws: ws }).then(() => setTimeout(team, 300)), 'AI들이 자기 기록을 읽기 시작해요')
    $('[data-mg]', T).onclick = act(() => api.rpc('merge_intakes', { p_ws: ws }).then(() => setTimeout(team, 300)), '팀장에게 맡겼어요')
  }
  const dr = $('[data-dr]', T); if (dr) dr.onsubmit = async e => { e.preventDefault(); try { await api.rpc('save_workspace', { p_ws: ws, p_name: S.workspace.name, p_guide: dr.g.value }); gatherOpen = false; toast('저장했어요. 이제 이 기준으로 일해요'); await load(); team() } catch (x) { toast(say(x)) } }
  T.querySelectorAll('[data-ok],[data-no]').forEach(x => x.onclick = act(b => api.rpc('set_note', { p_id: +(b.dataset.ok || b.dataset.no), p_keep: !!b.dataset.ok }).then(() => setTimeout(team, 300)), x.dataset.ok ? '이제 모든 AI가 읽어요' : '지웠어요'))
  T.querySelectorAll('[data-pk]').forEach(x => x.onchange = act(b => api.rpc('set_pick', { p_ws: ws, p_topic: b.dataset.pk, p_engine: b.value }), '담당을 바꿨어요'))
  T.querySelectorAll('[data-re]').forEach(x => x.onclick = act(b => api.rpc('set_pick', { p_ws: ws, p_topic: b.dataset.re, p_engine: null }).then(() => setTimeout(team, 300)), '다음에 AI들이 다시 정해요'))
  T.querySelectorAll('[data-del]').forEach(x => x.onclick = act(b => api.rpc('remove_role', { p_ws: ws, p_key: b.dataset.del }).then(() => setTimeout(team, 300)), '역할을 삭제했어요'))
  const nr = $('[data-nr]', T); if (nr) nr.onsubmit = async e => { e.preventDefault(); try { await api.rpc('add_role', { p_ws: ws, p_name: nr.n.value, p_engine: nr.e.value, p_duties: nr.d.value }); toast('역할을 만들었어요'); await load(); team() } catch (x) { toast(say(x)) } }
  const mo = $('[data-more]', T); if (mo) mo.onclick = async () => { await api.rpc('demo_ai', {}); await load(); team() }
  T.querySelectorAll('[data-rm]').forEach(x => x.onclick = act(b => api.rpc('remove_device', { p_device: b.dataset.rm }).then(() => setTimeout(team, 300)), '연결을 해제했어요'))
  if (ad) $('[data-code]', T).onclick = async () => { try { code = await api.rpc('make_pair_code', { p_ws: ws }); team() } catch (e) { toast(say(e)) } }
  $('[data-g]', T).onsubmit = async e => { e.preventDefault(); const f = e.target; try { await api.rpc('save_workspace', { p_ws: ws, p_name: f.n.value, p_guide: f.g.value }); const r = rooms.find(r => r.id === ws); if (r) r.name = f.n.value; toast('기준을 저장했어요'); load() } catch (x) { toast(say(x)) } }
  const w = $('[data-ws]', T); if (w) w.onchange = () => enter(w.value)
  $('[data-new]', T).onclick = () => { unwatch?.(); clearTimeout(timer); makeRoom() }
  $('[data-out]', T).onclick = async () => { unwatch?.(); clearTimeout(timer); await api.signOut(); ws = null; login() }
}
if (!isDemo) { sb = supabase.createClient(cfg.url, cfg.key); if ('serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(() => {}) }
start()
})()
