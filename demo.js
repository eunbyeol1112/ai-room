// 서버 없이 화면을 체험하는 예시. 실제 AI 답변이 아니다
window.AIROOM_MOCK = (() => {
  let id = 0, cb = () => {}, n = 0; const now = () => new Date().toISOString(), uid = () => 'x' + (++n)
  const R = [['leader', '팀장', 'claude', '지시를 이해하고 담당을 정한다. 끝나면 결론을 한 번에 보고한다.'], ['content', '콘텐츠', 'muse', '콘텐츠 기획, 후킹 제목, 대본, SNS 글, 메타 광고 기획과 문구를 쓴다.'], ['confirm', '컨펌', 'muse', '콘텐츠와 디자인이 기획 의도와 타깃에 맞는지 확인한다.'], ['design', '디자인', 'gpt', '상세페이지, 배너, 카드뉴스, 기획전 디자인과 구성안을 만든다.'], ['image', '이미지', 'gpt', '배경, 연출 컷, 광고용 이미지를 만든다.'], ['video', '영상', 'claude', '컷 편집안, 자막, 효과음 구성, 영상 편집을 맡는다.'], ['analysis', '분석·운영', 'claude', '광고와 매출 분석, 보고서, 문서, 쇼핑몰 운영, 고객 답변 초안을 맡는다.'], ['build', '웹·자동화', 'gpt', '랜딩페이지, 업무용 도구, 반복 작업 프로그램을 만든다.'], ['check', '검수', 'claude', '사실, 숫자, 오탈자, 금지 표현을 확인한다. 만든 AI와 다른 AI가 맡는다.']]
  const NEW = [['gemini', '제미나이'], ['grok', '그록'], ['deepseek', '딥시크'], ['perplexity', '퍼플렉시티'], ['ollama', '올라마']]
  const s = { ais: [['claude', '클로드'], ['gpt', 'GPT'], ['muse', '뮤즈']].map(([key, name]) => ({ key, name, enabled: true })), workspace: { id: 'demo', name: '체험용 방', guide: '', draft: '' }, me: 'admin', roles: R.map(([key, name, engine, duties], i) => ({ key, name, engine, duties, enabled: true, sort: i })), picks: [], notes: [], intakes: {}, devices: [{ id: 'd', name: '회사 PC', engines: ['claude', 'gpt', 'muse'], online: true }], jobs: [] }, M = []
  const msg = (kind, body, o = {}) => { M.push({ id: ++id, kind, body, speaker: '', engine: null, job_id: null, created_at: now(), ...o }); cb() }
  const step = (kind, speaker, engine, output, o = {}) => ({ id: uid(), kind, speaker, engine, ran_on: null, instruction: '', status: 'queued', verdict: null, output: '', files: [], not_before: '2000-01-01', out: output, ...o })
  const wait = t => new Promise(r => setTimeout(r, t))
  async function run(j) {
    for (let i = 0; i < j.steps.length; i++) {
      const t = j.steps[i]; if (j.status !== 'open') return
      if (t.pick && !s.picks.some(k => k.topic === t.pick.topic)) { s.picks.push(t.pick); msg('system', `AI들이 정한 담당, ${t.pick.topic}: ${t.speaker} (${t.pick.reason})`) }
      t.status = 'running'; t.ran_on = t.engine; t.model = ({ claude: ['haiku', 'sonnet'], gpt: ['gpt-6-luna', 'gpt-6.2-sol'], muse: ['muse-ember-1.1', 'muse-spark-1.3'] }[t.engine] || ['', ''])[t.kind === 'review' ? 0 : 1]; cb(); await wait(t.kind === 'plan' ? 1600 : 2600); if (j.status !== 'open') return
      t.status = 'done'; t.output = t.out; if (t.note) s.notes.unshift({ id: ++n, engine: t.engine, body: t.note, ok: false })
      if (t.v) t.verdict = t.v; if (t.f) t.files = t.f
      if (t.kind === 'plan' || t.kind === 'report' || j.one) msg('ai', t.out, { speaker: t.speaker, engine: t.engine, job_id: j.id }); cb()
    }
    j.status = 'done'; cb()
  }
  msg('system', 'PC가 연결됐어요: 회사 PC')
  msg('ai', '안녕하세요, AI 팀장이에요. 할 일을 적으면 제가 담당을 나누고 결과를 모아서 알려드려요.', { speaker: '팀장', engine: 'claude' })
  return {
    async session() { return true }, async signIn() {}, async signUp() { return true }, async signOut() {}, watch(w, f) { cb = f; return () => { cb = () => {} } },
    async rpc(fn, a) {
      if (fn === 'my_workspaces') return [{ id: 'demo', name: s.workspace.name, role: 'admin' }]
      if (fn === 'create_workspace') { s.workspace.name = a.p_name; return 'demo' }
      if (fn === 'room_state') return JSON.parse(JSON.stringify({ ...s, messages: M.filter(m => m.id > a.p_after) }))
      if (fn === 'make_pair_code') return 'DEMO5CODE7'
      if (fn === 'save_workspace') Object.assign(s.workspace, { name: a.p_name, guide: a.p_guide, draft: '' })
      if (fn === 'save_role') Object.assign(s.roles.find(r => r.key === a.p_key), { engine: a.p_engine, enabled: a.p_enabled })
      if (fn === 'set_ai') s.ais.find(x => x.key === a.p_key).enabled = a.p_enabled
      if (fn === 'add_role') s.roles.push({ key: 'r' + String(++n).padStart(8, '0'), name: a.p_name, engine: a.p_engine, duties: a.p_duties, enabled: true, sort: 99 })
      if (fn === 'remove_role') s.roles = s.roles.filter(r => r.key !== a.p_key)
      if (fn === 'demo_ai') { const x = NEW[s.ais.length - 3]; if (x) { s.ais.push({ key: x[0], name: x[1], enabled: true }); s.devices[0].engines.push(x[0]); msg('system', '새 AI가 들어왔어요: ' + x[1] + '. @' + x[1] + ' 하고 부르면 답해요. [우리 팀]에서 역할도 맡길 수 있어요.') } }
      if (fn === 'save_intake') s.intakes[a.p_engine] = a.p_body
      if (fn === 'gather_start') s.ais.filter(x => x.enabled).slice(0, 3).forEach(x => { const j = { id: uid(), title: x.name + ' 기록 정리', status: 'open', created_at: now(), steps: [step('gather', x.name, x.key, '체험용 예시: 업무별 인수인계 문서가 여기에 정리돼요.')] }; s.jobs.unshift(j); run(j).then(() => { s.intakes[x.key] = '체험용 예시예요. ' + x.name + ' 앱에서 해온 업무가 여기에 정리돼요.'; msg('ai', '제 기록을 끝까지 읽고 해온 업무를 정리했어요. 이제 다른 AI도 찾아 읽을 수 있어요.', { speaker: x.name, engine: x.key }) }) })
      if (fn === 'merge_intakes') { const j = { id: uid(), title: '업무 정보 합치기', status: 'open', created_at: now(), steps: [step('merge', '팀장', 'claude', '체험용 예시: 모은 정보를 합쳤어요.')] }; s.jobs.unshift(j); run(j).then(() => { s.workspace.draft = '체험용 예시예요.\n\n회사와 제품\n- 붙여 넣은 답에서 뽑은 내용이 여기에 정리돼요.\n\n확인할 것\n- AI마다 다르게 알고 있는 내용이 여기에 모여요.'; msg('ai', '모은 업무 정보를 하나로 정리했어요. [우리 팀]에서 확인하고 저장하면 모든 AI가 이 내용을 읽고 일을 시작해요.', { speaker: '팀장', engine: 'claude' }) }) }
      if (fn === 'set_note') { if (a.p_keep) s.notes.find(k => k.id === a.p_id).ok = true; else s.notes = s.notes.filter(k => k.id !== a.p_id) }
      if (fn === 'set_pick') { if (a.p_engine) Object.assign(s.picks.find(k => k.topic === a.p_topic), { engine: a.p_engine, reason: '직접 정함' }); else s.picks = s.picks.filter(k => k.topic !== a.p_topic) }
      if (fn === 'cancel_job') { const j = s.jobs.find(j => j.id === a.p_job); j.status = 'cancelled'; j.steps.forEach(t => { if (/queued|running/.test(t.status)) t.status = 'skipped' }); msg('system', '업무를 멈췄어요: ' + j.title) }
      if (fn === 'send_message') {
        const b = a.p_body, j = { id: uid(), title: b.slice(0, 24), status: 'open', created_at: now(), steps: [] }
        const E = Object.fromEntries(s.ais.map(x => [x.name, x.key])), hit = [...s.roles.filter(r => r.key !== 'leader' && b.includes('@' + r.name)).map(r => [r.name, r.engine]), ...Object.entries(E).filter(([k]) => b.includes('@' + k))]
        if (hit.length) { j.one = true; j.steps = hit.map(([nm, e]) => step('work', nm, e, `체험용 예시 답변이에요. PC를 연결하면 ${nm} 역할의 실제 결과가 여기에 올라와요.`)) }
        else if (!/광고|소재|콘텐츠|디자인|배너|릴스|기획/.test(b)) {
          const tp = b.length > 12 ? '새로운 종류의 일' : b, known = s.picks.find(k => k.topic === tp), on = s.ais.filter(x => x.enabled), nm = k => s.ais.find(x => x.key === k).name, best = known?.engine || (on.find(x => x.key === 'claude') || on[0]).key
          j.steps = [step('plan', '팀장', 'claude', known ? `이 일은 지난번에 정한 대로 ${nm(best)}에게 맡길게요.` : '정해진 담당이 없는 일이에요. 누가 가장 잘할지 AI들이 서로 정할게요.'),
            ...(known ? [] : on.map(x => step('bid', x.name, x.key, JSON.stringify({ pick: best, score: 8, reason: x.key === best ? '예시 의견: 긴 글을 꼼꼼히 다루는 데 자신 있음' : '예시 의견: 이 일은 나보다 더 알맞음' })))),
            step('work', nm(best), best, '체험용 예시 결과예요.', known ? {} : { pick: { topic: tp, engine: best, reason: '예시 의견: 이 일은 나보다 더 알맞음' } }), step('report', '팀장', 'claude', `체험용 예시 보고예요. PC를 연결하면 ${nm(best)}의 실제 결과를 모아서 알려드려요.`)]
        } else j.steps = [step('plan', '팀장', 'claude', '콘텐츠가 기획하고 디자인이 구성안을 만들게요. 컨펌과 검수를 거쳐 한 번에 보고할게요.'),
          step('work', '콘텐츠', 'muse', '**타깃** 하루 종일 마우스를 쓰는 직장인\n\n**후킹 제목**\n1. 퇴근하고 손목부터 주무르는 사람?\n2. 마우스 8시간, 손목은 언제 쉬나요'),
          step('work', '디자인', 'gpt', '1. 첫 장: 큰 제목과 책상 위 손목 사진\n2. 둘째 장: 하루 사용 장면\n3. 셋째 장: 제품과 구매 안내', { f: ['광고소재_구성안_v1.md'] }),
          step('review', '컨펌', 'muse', '첫 장 제목이 길어요. 한 줄로 줄여 주세요.', { v: 'return' }),
          step('work', '디자인', 'gpt', '첫 장 제목을 "마우스 8시간, 손목은?"으로 줄였어요.', { f: ['광고소재_구성안_v2.md'], note: '예시: 광고 첫 장 제목은 한 줄로 쓰기로 했다' }),
          step('review', '컨펌', 'muse', '기획 의도와 맞아요.', { v: 'pass' }),
          step('review', '검수', 'claude', '효과를 단정하는 표현이 없어요.', { v: 'pass' }),
          step('report', '팀장', 'claude', '**광고 소재 구성안이 완성됐어요.**\n\n| 장 | 내용 |\n|---|---|\n| 1 | 마우스 8시간, 손목은? |\n| 2 | 하루 사용 장면 |\n| 3 | 제품과 구매 안내 |\n\n정해 주실 것: 첫 장에 쓸 손목 사진')]
        s.jobs.unshift(j); msg('user', b, { job_id: j.id }); setTimeout(() => run(j), 500)
      }
    }
  }
})()
