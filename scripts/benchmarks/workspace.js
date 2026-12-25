const q = s=>document.querySelector(s)
const frame=()=>new Promise(r=>requestAnimationFrame(r))
const pause=ms=>new Promise(r=>setTimeout(r,ms))
const until=async(test, label)=>{
  let end=performance.now()+20000
  while(!test()){ if(performance.now()>end) throw Error('Timeout: '+label);await pause(7) }
}
const visible=()=>document.querySelectorAll('.note').length
const entry=()=>q('.note-body textarea')
const filter=()=>q('input[aria-label="筛选当前列表"]')
function input(el,value){
  if(!el)throw Error('missing editable field')
  Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el),'value').set.call(el,value)
  el.dispatchEvent(new InputEvent('input',{bubbles:true,data:value.slice(-1),inputType:'insertText'}))
}
async function timed(act,valid){
  await frame()
  const begin=performance.now()
  act()
  await Promise.resolve()
  document.body.getBoundingClientRect()
  results.dispatchAndLayout.push(+(performance.now()-begin).toFixed(2))
  // A pair of animation frames gives WebKit time to commit React changes and do layout.
  await frame();await frame()
  if(valid)await until(valid,'render')
  document.body.getBoundingClientRect()
  return +(performance.now()-begin).toFixed(1)
}
const n=window.fixtureCount
const results={dispatchAndLayout:[],count:n,width:innerWidth,height:innerHeight}
await until(()=>q('.body-input')&&q('[aria-label="连续浏览"]'),'split')
await pause(190)
results.splitDOM=document.getElementsByTagName('*').length
results.splitInputs=[]
const split=q('.body-input')
split.focus()
for(let i=0;i<8;i++)results.splitInputs.push(await timed(()=>input(split,split.value+'文')))
await until(()=>window.fixture.actions.includes('savePrompt'),'save')
results.browseOpen=await timed(()=>q('[aria-label="连续浏览"]').click(),()=>entry()&&visible()===n)
await pause(120)
results.browseDOM=document.getElementsByTagName('*').length
results.liveFields=document.querySelectorAll('.note textarea').length
results.activeStart=[...document.querySelectorAll('.note')].slice(0,10).filter(el=>el.querySelector('button.note-copy')).length
const scroll=q('.notes-scroll')
const first=entry()
first.focus()
results.browseInputs=[]
for(let i=0;i<12;i++)results.browseInputs.push(await timed(()=>input(first,first.value+'验')))
results.firstClipped=first.scrollHeight-first.clientHeight
results.focusKept=document.activeElement===first
results.scrollHeight=scroll.scrollHeight
results.endFrames=0
scroll.scrollTop=scroll.scrollHeight
const last='#note-case-'+(n-1)
while(!q(last+' button.note-copy')&&results.endFrames<30){await frame();results.endFrames++}
await frame();await frame()
results.lastVisible=!!q(last+' button.note-copy') && q(last).getBoundingClientRect().top<scroll.getBoundingClientRect().bottom
results.heightDrift=scroll.scrollHeight-results.scrollHeight
q(last+' button.note-copy')?.click()
await until(()=>window.fixture.copied?.endsWith('结论 '+(n-1)),'last copy')
results.filter=await timed(()=>input(filter(),'终点样例'),()=>visible()===1)
results.clear=await timed(()=>input(filter(),''),()=>visible()===n)
results.refresh=await timed(()=>window.dispatchEvent(new Event('promptshelf-library-changed')))
results.actions=window.fixture.actions
return JSON.stringify(results)
