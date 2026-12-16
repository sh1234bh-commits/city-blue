import {itemArt,mountArtPicker} from './item-art.mjs?v=5g4g';
import {mountDurability} from './durability-policy.mjs?v=5g4d';
import {mountEquipment} from './equipment-policy.mjs?v=5g4e';
import {mountNumberControl} from './number-control.mjs?v=5g4b';
const labels={wrath:'분노',lust:'색욕',sloth:'나태',gluttony:'탐식',gloom:'우울',pride:'오만',envy:'질투',courage:'용기',wisdom:'지혜',temperance:'절제',justice:'정의',hp:'최대 HP',sp:'최대 SP',check:'판정 보정',advantage:'유리',disadvantage:'불리'};
const el=(tag,text,cls)=>{const n=document.createElement(tag);if(text!=null)n.textContent=text;if(cls)n.className=cls;return n};
const button=(text,fn)=>{const b=el('button',text);b.type='button';b.onclick=fn;return b};
const label=(text,n)=>{const l=el('label');l.append(el('span',text),n);return l};
const select=(entries,value)=>{const n=el('select');for(const [k,v] of entries)n.add(new Option(v,k));n.value=value;return n};
export function mountEditor(root,controls,gradeChoice,gradePreview,catalogRows=()=>[]){
 const tabs=['기본 정보','장비 설정','효과 설정','내구도','특수 정보','배포 관리'];const keys=[['image','name','category','subcategory','grade','description'],['slot','quantity'],['effects','condition'],['durability'],['creator','origin','price','memo','hidden'],[]];
 const nav=el('div',null,'editor-tabs'),body=el('div',null,'editor-body'),live=el('aside',null,'editor-preview');const panels=tabs.map((t,i)=>{const p=el('section',null,'editor-panel');p.append(el('h3',t));for(const k of keys[i])p.append(controls[k].parentElement);body.append(p);return p});root.replaceChildren(nav,body,live);root.classList.add('professional-editor');
 const buttons=tabs.map((t,i)=>button(t,()=>activate(i)));nav.append(...buttons);function activate(i){panels.forEach((p,j)=>p.hidden=i!==j);buttons.forEach((b,j)=>b.setAttribute('aria-pressed',String(i===j)))}activate(0);
 const art=mountArtPicker(panels[0],()=>preview());
 const equipment=mountEquipment(panels[1],catalogRows);
 const durability=mountDurability(panels[3]);
 panels[4].append(el('p','숨겨진 능력과 머리 전용 메모는 공개 미리보기에서 제외됩니다. 자동 발동은 지원하지 않습니다.'));
 panels[5].append(el('p','초안 저장 버튼으로 저장한 후 목록에서 해당 아이템을 선택하고 저장된 초안 공식 배포를 실행하세요. 등급 연결은 별도 RPC로 처리됩니다.'));
 const effects=el('div',null,'editor-effects');panels[2].append(el('h4','수치 효과'),el('p','장착 중 활성 효과만 적용됩니다. 그룹의 합산/최신 적용 방식은 기존 세션 설정을 따릅니다. 설명과 발동 조건은 수동 처리입니다.'),effects,button('효과 추가',()=>{add({target:'wrath',kind:'flat',value:0,enabled:true});preview()}));
 let invalid=null;const entries=[];
 function add(data){const row=el('div',null,'editor-effect');const t=select(Object.entries(labels),data.target),k=select([['flat','고정 수치'],['percent','백분율']],data.kind),num=mountNumberControl({label:'효과 수치',min:-100000,max:100000,sliderMin:-100,sliderMax:100,step:1,value:data.value}),v=num.input,g=el('input'),on=el('input');g.value=data.group??'';on.type='checkbox';on.checked=data.enabled!==false;const e={row,t,k,v,g,on,data,num};entries.push(e);row.append(label('대상',t),label('계산 방식',k),num.root,label('효과 그룹',g),label('활성화',on),button('삭제',()=>{entries.splice(entries.indexOf(e),1);row.remove();preview()}));effects.append(row);row.addEventListener('input',preview);row.addEventListener('change',preview)}
 function read(){if(invalid)throw Error(invalid);return entries.map(({t,k,v,g,on,data,num})=>{if(!Object.hasOwn(labels,t.value)||!['flat','percent'].includes(k.value)||v.value.trim()===''||!Number.isFinite(Number(v.value))||Math.abs(Number(v.value))>100000)throw Error('수치 효과 입력을 확인하세요.');return {...data,target:t.value,kind:k.value,value:num.read(),group:g.value||null,enabled:on.checked}})}
 function load(values){entries.length=0;effects.replaceChildren();invalid=null;if(!Array.isArray(values)||values.some(e=>!e||typeof e!=='object'||!Object.hasOwn(labels,e.target)||!['flat','percent'].includes(e.kind)||typeof e.value!=='number'||Object.keys(e).some(k=>!['target','kind','value','group','enabled'].includes(k)))){invalid='지원하지 않는 기존 효과 데이터입니다. 저장을 중단합니다.';effects.append(el('p',invalid));return}values.forEach(add);preview()}
 function preview(){live.replaceChildren(el('h3','실시간 공개 미리보기'));const image=el('div',null,'editor-image');image.append(itemArt({...art.read(),image:controls.image.value,category:controls.category.value,grade_snapshot:{name:gradePreview.dataset.gradeName,color:gradePreview.dataset.gradeColor}},true));const name=el('h3',controls.name.value||'이름 미지정');const grade=el('p',gradePreview.textContent);const c=gradePreview.style.color;name.style.color=c;grade.style.color=c;live.append(image,name,grade,el('p',controls.category.value),el('p',controls.description.value),el('p',controls.effects.value));try{for(const e of read())live.append(el('p',`${labels[e.target]} ${e.value>0?'+':''}${e.value}${e.kind==='percent'?'%':''}${e.enabled?'':' (비활성)'}`))}catch(e){live.append(el('p',e.message))}}
 root.addEventListener('input',preview);root.addEventListener('change',preview);return {load,read,preview,equipment,durability,art};
}
