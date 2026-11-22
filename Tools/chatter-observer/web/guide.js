// Prompt timing is an estimate on the host receipt clock, not a hardware clock.
let guideOwner=null,guideSeen=new Set(),guideAudio=null,guideResultSignature='',guideLastFrame=0;
const originalTitle=document.title;
let navigationMarker='',navigationOwner=null,navigationStarting=false;
function guideControls(){
 const busy=Boolean(state?.recording),disabled=!connected||acting||closed;
 $('guide-start').disabled=disabled||busy;
 $('guide-stop').disabled=disabled||!busy;
 for(const id of ['guide-target','guide-kind','guide-ahk-off','protect-navigation','guide-sound'])$(id).disabled=busy||acting;
 if(navigationMarker){
  if(!navigationStarting&&state?.session_id===navigationOwner&&!busy){navigationMarker='';navigationOwner=null;document.title=originalTitle;}
  else document.title=navigationMarker;
 }
 const received=[...new Set(events.filter(e=>e.stream==='windows'&&e.action==='down'&&(e.control.startsWith('XButton')||/^F(1[3-9]|2[0-4])$/.test(e.control)||e.control.startsWith('Browser'))).map(e=>e.control))];
 $('input-routing-note').textContent=received.length?'受信した入力名：'+received.join('、')+'。測る入力にこの名前を選んでください。':'まだ対象入力を受信していません。F15/F16の割り当てがある場合も、その名前で記録します。';
 if(busy)$('protection-status').textContent=state?.native?.navigation_protection?'誤操作防止：測定ページで有効 · 記録後に止めたイベント '+(state.native.navigation_blocked||0)+'件':'誤操作防止：OFF';
 else $('protection-status').textContent='測定停止中：入力は抑止していません。測定中も他のタブ・アプリでは通常どおり操作できます。';
}
async function beginMeasurement(guided){
 if(guided&&!$('guide-ahk-off').checked)throw Error('AHKを終了してから確認欄をチェックしてください。');
 if(guided&&$('guide-sound').checked){guideAudio=guideAudio||new AudioContext();await guideAudio.resume();}
 const marker=$('protect-navigation').checked?'Chatter Scope - measure '+Array.from(crypto.getRandomValues(new Uint32Array(2)),n=>n.toString(16).padStart(8,'0')).join(''):'';
 navigationMarker=marker;navigationOwner=null;navigationStarting=true;document.title=marker||originalTitle;
 try{
  const result=await api('/api/start',{keyboard:$('keyboard').value,scenario:$('scenario').value,delay:Number($('delay').value),duration:Number($('duration').value),note:$('note').value,navigation_title:marker,
   guide_kind:guided?$('guide-kind').value:'off',guide_target:$('guide-target').value,ahk_stopped:$('guide-ahk-off').checked});
  navigationOwner=result.session_id;guideOwner=guided?result.session_id:null;guideSeen=new Set();notice('');
 }catch(e){navigationMarker='';navigationOwner=null;document.title=originalTitle;throw e;}finally{navigationStarting=false;}
}
function guideTime(){return state?.phase==='armed'?-Math.max(0,state.countdown_ms-(performance.now()-receipt)):state?.recording?state.elapsed_ms+performance.now()-receipt:state?.elapsed_ms||0;}
function guideBeep(action){
 if(!guideAudio||!$('guide-sound').checked)return;
 const oscillator=guideAudio.createOscillator(),gain=guideAudio.createGain(),t=guideAudio.currentTime;
 oscillator.frequency.value=action==='down'?660:990;gain.gain.setValueAtTime(.08,t);gain.gain.exponentialRampToValueAtTime(.001,t+.07);
 oscillator.connect(gain);gain.connect(guideAudio.destination);oscillator.start(t);oscillator.stop(t+.075);
}
function drawGuide(now){
 if(now-guideLastFrame<30)return;guideLastFrame=now;
 const plan=state?.metadata?.guide,canvas=$('guide-canvas'),width=canvas.parentElement.clientWidth,height=175,ctx=canvasSize(canvas,width,height),hit=Math.max(65,width*.18),cy=90;
 ctx.clearRect(0,0,width,height);ctx.fillStyle='#152339';ctx.fillRect(0,0,width,height);
 ctx.strokeStyle='#8395b0';ctx.lineWidth=2;ctx.beginPath();ctx.moveTo(hit,25);ctx.lineTo(hit,150);ctx.stroke();
 ctx.strokeStyle='#34465f';ctx.beginPath();ctx.moveTo(0,cy);ctx.lineTo(width,cy);ctx.stroke();ctx.beginPath();ctx.arc(hit,cy,27,0,Math.PI*2);ctx.stroke();
 ctx.fillStyle='#cad4e4';ctx.font='13px Segoe UI';ctx.fillText('ここで操作',Math.max(3,hit-33),25);
 if(!plan){$('guide-instruction').textContent='印が判定線に重なったら、押す・離す';$('guide-progress').textContent='● 押す　○ 離す';return;}
 const t=guideTime(),scale=(width-hit-35)/2500,x=ms=>hit+(ms-t)*scale;
 for(const trial of plan.trials){if(plan.kind==='hold'){ctx.fillStyle='#e9954c66';ctx.fillRect(Math.max(hit,x(trial.down_ms)),cy-8,Math.max(0,Math.min(width,x(trial.up_ms))-Math.max(hit,x(trial.down_ms))),16);}}
 for(const cue of plan.cues){
  const cx=x(cue.t_ms);if(cx<-30||cx>width+30)continue;
  ctx.beginPath();ctx.arc(cx,cy,19,0,Math.PI*2);ctx.fillStyle=cue.action==='down'?'#f8a24b':'#152339';ctx.strokeStyle=cue.action==='down'?'#ffd399':'#71d8d4';ctx.lineWidth=4;ctx.fill();ctx.stroke();
  ctx.fillStyle='#e9f0fa';ctx.font='12px Segoe UI';ctx.fillText(cue.action==='down'?'押す':'離す',cx-13,cy+39);
 }
 const previous=[...plan.cues].reverse().find(c=>c.t_ms<=t),next=plan.cues.find(c=>c.t_ms>t);
 if(state?.recording){
  $('guide-instruction').textContent=t<0?'まもなく開始：'+Math.ceil(-t/1000):!previous?'リズムを見て準備':previous.action==='down'?'押す・次の水色の印まで保持':'離す・次の印を待つ';
  $('guide-progress').textContent=plan.target+' · 試行 '+(next?.trial||plan.trials.length)+' / '+plan.trials.length;
 }else{$('guide-instruction').textContent='測定終了 · 下の試行結果を確認してください';$('guide-progress').textContent=plan.target;}
 if(state?.session_id===guideOwner&&state?.recording&&state.phase==='recording'){
  for(const cue of plan.cues){if(cue.t_ms>t||guideSeen.has(cue.id))continue;guideSeen.add(cue.id);
   if(!document.hidden&&t-cue.t_ms<=150)guideBeep(cue.action);
   api('/api/guide-presentation',{session_id:guideOwner,cue_id:cue.id,shown_ms:t,hidden:document.hidden}).catch(e=>notice('合図の保存に失敗しました：'+e.message));
  }
 }
}
function renderGuideResults(){
 const guide=report?.guide,signature=JSON.stringify(guide);if(signature===guideResultSignature)return;guideResultSignature=signature;
 const table=$('guide-results');table.replaceChildren();if(!guide)return;
 for(const row of guide.rows){
  const tr=node('tr'),status={incomplete:'未完了',count_match:'回数一致',review:'要確認',excluded:'操作ミス・除外'}[row.status];
  for(const value of [row.trial+' / '+row.stream+' · '+row.device,row.down+' / '+row.expected_down,row.up+' / '+row.expected_up,status+(row.interior_ups?' / 保持区間のUp '+row.interior_ups+'件':''),!row.cues_complete?'表示未確認':row.cue_late?'表示遅延あり':'表示記録あり'])tr.append(node('td',String(value)));
  const cell=node('td'),select=node('select');select.setAttribute('aria-label','試行'+row.trial+'の操作確認');
  for(const [value,label]of [['unreviewed','未確認'],['as_instructed','指示どおり操作'],['mistake','押し間違い・除外']]){const option=node('option',label);option.value=value;select.append(option);}select.value=row.review;
  select.addEventListener('change',()=>act(async()=>{await api('/api/guide-review',{session_id:state.session_id,trial:row.trial,value:select.value});needAnalysis=true;}));cell.append(select);tr.append(cell);table.append(tr);
 }
}
$('guide-start').addEventListener('click',()=>act(()=>beginMeasurement(true)));
$('guide-stop').addEventListener('click',()=>act(()=>api('/api/stop',{})));
// DOM cancellation supplements the native shield; DOM events are not the recorded input.
for(const type of ['pointerdown','pointerup','mousedown','mouseup','auxclick'])document.addEventListener(type,e=>{if(state?.recording&&$('protect-navigation').checked&&(e.button===3||e.button===4)){e.preventDefault();e.stopPropagation();}},{capture:true,passive:false});
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&state?.recording){e.preventDefault();act(()=>api('/api/stop',{}));}else if(state?.recording&&$('protect-navigation').checked&&['BrowserBack','BrowserForward','BrowserHome'].includes(e.key))e.preventDefault();},true);
document.addEventListener('visibilitychange',()=>{if(document.hidden&&state?.recording&&state.metadata?.guide){api('/api/stop',{}).then(()=>notice('別タブへ移動したため、ガイド測定を中止・保存しました。')).catch(e=>notice(e.message));}});
guideControls();
