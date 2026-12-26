// Deterministic native bridge double; loading, composition, rendering, search and layout run in real WebKit.
(() => {
  // This fixture queries Chinese accessibility labels on every host locale.
  window.promptShelfLanguage = {preference:'zh-Hans', resolved:'zh-Hans', revision:0}
  const n = window.fixtureCount
  const prompts = Array.from({length:n}, (_, i) => ({
    id: 'case-'+i, title:(i===n-1?'终点样例':i%3?'复核关键证据':'规划交接与协作')+' '+String(i).padStart(5,'0'),
    folder:i%2?'plan':'study', tags:i%3?'U3, 英文, review':'协作, 计划',
    body:'区分现有证据、推论和有待验证的问题。\n\n' + '请保留假设、关键数字、限制和每项结果的原始出处。'.repeat(i%17===0?70:3+i%5) + '\n结论 '+i,
    updated:new Date(1797000000000-i*1000).toISOString(), pinned:i<4,
  }))
  const library = {prompts,folders:[{id:'main',name:'常用指令'},{id:'plan',parent:'main',name:'目标与规划'},{id:'study',name:'项目工作流'}]}
  const fixture = window.fixture = {library,actions:[],drafts:[],references:[],appearance:'light',shortcut:'⌃⌥P',revision:0,presentation:null,hasArchive:false}
  window.webkit = {messageHandlers: {workspace: {postMessage: async raw => {
    const req=JSON.parse(raw), action=req.action
    fixture.actions.push(action)
    if (action === 'copy') fixture.copied=req.text
    if (action === 'savePrompt') {
      const i = prompts.findIndex(x=>x.id===req.prompt.id)
      if(i<0) prompts.unshift(req.prompt)
      else prompts[i]=req.prompt
      return JSON.stringify(req.prompt)
    }
    if (action === 'importPrompts') { prompts.push(...req.prompts); return JSON.stringify(req.prompts) }
    if (action === 'presentation') { const route = fixture.presentation; fixture.presentation=null; return JSON.stringify(route) }
    return JSON.stringify(fixture[action]??null)
  }}}}
})()
