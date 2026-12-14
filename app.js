import {createClient} from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm';
import {URL,KEY} from './config.js';
const db=createClient(URL,KEY), $=id=>document.getElementById(id);
let user=null, active=null, channel=null, room=null, generation=0;
const notice=s=>$('notice').textContent=s;
function check(r){if(r.error)throw r.error;return r.data;}
function show(id){for(const x of ['auth','home','room'])$(x).hidden=x!==id;}
function bind(id,fn){$(id).onclick=async()=>{const b=$(id);b.disabled=true;try{await fn()}catch(e){notice(e.message||String(e))}finally{b.disabled=false}}}
async function stop(){generation++;active=null;room=null;if(channel){const c=channel;channel=null;await db.removeChannel(c)}}
async function lobby(){await stop();show('home');const p=check(await db.from('profiles').select('nickname').eq('id',user.id).maybeSingle());$('nick').value=p?.nickname||'';const rows=check(await db.from('sessions').select('id,name,status').order('created_at',{ascending:false}));$('rooms').replaceChildren(...rows.map(r=>{const b=document.createElement('button');b.textContent=r.name+' · '+r.status;b.onclick=()=>enter(r.id).catch(e=>notice(e.message));return b}));notice('온라인 · 로비');}
async function profile(){const nickname=$('nick').value.trim();if(!nickname)throw Error('닉네임을 입력하세요.');check(await db.from('profiles').upsert({id:user.id,nickname}));}
async function refresh(){const id=active,g=generation;if(!id)return;const [s,m,l]=await Promise.all([db.from('sessions').select('*').eq('id',id).single(),db.from('session_members').select('user_id,role,profiles(nickname)').eq('session_id',id),db.from('messages').select('id,content,created_at,sender_id,profiles(nickname)').eq('session_id',id).order('created_at',{ascending:false}).limit(200)]);if(g!==generation)return;room=check(s);const members=check(m), logs=check(l);$('roomTitle').textContent=room.name;$('meta').textContent='초대 코드: '+room.invite_code+' · '+room.status;$('gm').hidden=room.owner_id!==user.id;$('members').replaceChildren(...members.map(m=>{const li=document.createElement('li');li.textContent=(m.profiles?.nickname||'참가자')+' · '+(m.role==='gm'?'머리':'플레이어');return li}));$('log').textContent=logs.reverse().map(m=>(m.profiles?.nickname||'참가자')+': '+m.content).join('\n');$('log').scrollTop=$('log').scrollHeight;$('message').disabled=room.status==='closed';}
async function enter(id){await stop();active=id;show('room');await refresh();channel=db.channel('room-'+id).on('postgres_changes',{event:'*',schema:'public',table:'sessions',filter:'id=eq.'+id},update).on('postgres_changes',{event:'*',schema:'public',table:'session_members',filter:'session_id=eq.'+id},update).on('postgres_changes',{event:'INSERT',schema:'public',table:'messages',filter:'session_id=eq.'+id},update).on('postgres_changes',{event:'UPDATE',schema:'public',table:'profiles'},update).subscribe(status=>{notice('실시간 연결: '+status);if(status==='SUBSCRIBED')update()});}
function update(){refresh().catch(e=>notice(e.message))}
setInterval(()=>{if(active)update()},10000);
bind('signup',async()=>{const email=$('email').value.trim(),password=$('password').value;if(password.length<8)throw Error('비밀번호는 8자 이상으로 설정하세요.');const d=check(await db.auth.signUp({email,password,options:{emailRedirectTo:location.href.split('#')[0].split('?')[0]}}));if(!d.session)notice('이메일 인증 링크를 확인한 후 로그인하세요.');else{user=d.user;await lobby()}});
bind('login',async()=>{const d=check(await db.auth.signInWithPassword({email:$('email').value.trim(),password:$('password').value}));user=d.user;$('password').value='';await lobby()});
bind('logout',async()=>{await stop();check(await db.auth.signOut());user=null;show('auth');notice('로그아웃 완료')});
bind('profile',async()=>{await profile();notice('닉네임 저장 완료')});
bind('create',async()=>{await profile();const n=$('title').value.trim();if(!n)throw Error('세션 이름을 입력하세요.');await enter(check(await db.rpc('create_session',{p_name:n})))});
bind('join',async()=>{await profile();await enter(check(await db.rpc('join_session',{p_invite_code:$('code').value.trim()})))});
bind('leave',lobby);bind('copy',async()=>{await navigator.clipboard.writeText(room.invite_code);notice('초대 코드 복사 완료')});
bind('send',async()=>{const content=$('message').value.trim();if(!content)return;check(await db.from('messages').insert({session_id:active,sender_id:user.id,content}));$('message').value='';await refresh()});
$('message').addEventListener('keydown',e=>{if(e.key==='Enter'&&!e.isComposing)$('send').click()});
async function status(p_status){check(await db.rpc('set_session_status',{p_session_id:active,p_status}));await refresh()}
bind('start',()=>status('playing'));bind('close',async()=>{if(confirm('세션을 종료할까요?'))await status('closed')});
try{const d=check(await db.auth.getSession());user=d.session?.user;if(user)await lobby();else{show('auth');notice('로그인하거나 회원가입하세요.')}}catch(e){show('auth');notice(e.message)}
