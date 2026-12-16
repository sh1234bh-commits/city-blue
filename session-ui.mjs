import {paint,gradeLabel} from './grade-ui.mjs?v=5g3h';
// Read-only summary of already authorized session rows. No network calls.
export function renderSummary(root,pc,sins,virtues,extra=null){
 const doc=root.ownerDocument;const el=(t,v)=>{const n=doc.createElement(t);if(v!==undefined)n.textContent=String(v);return n;};
 root.replaceChildren(el('h3',pc?.name??'활성 캐릭터 없음'));
 if(!pc){root.append(el('p','캐릭터 메뉴에서 등록하거나 관리하세요.'));return;}
 for(const [label,current,max,cls] of [['HP',pc.hp,pc.max_hp,'hp'],['SP',pc.sp,pc.max_sp,'sp']]){
 const p=el('p',`${label} ${current} / ${max}`),bar=el('progress');bar.className='cb-resource '+cls;bar.max=Math.max(1,Number(max)||1);bar.value=Math.max(0,Math.min(bar.max,Number(current)||0));bar.setAttribute('aria-label',label);root.append(p,bar);}
 for(const [title,labels,values] of [['7대 죄악',sins,pc.sins],['4대 가치관',virtues,pc.virtues]]){root.append(el('h4',title));for(const [k,label] of Object.entries(labels)){const row=el('div');row.className='cb-summary-stat';row.append(el('span',label),el('strong',extra?.effective?.[k]==null?(values?.[k]??'—'): `${values?.[k]??'—'} → ${extra.effective[k]}`));root.append(row);}}
 root.append(el('small',extra?.effective?'기본 → 최종':'기본 능력치 · 최종 조회 대기 또는 실패'));const gear=el('div');gear.className='cb-summary-gear';gear.append(el('h4','장착 장비'));if(!extra?.items)gear.append(el('small','장비 조회 대기 또는 실패'));else if(!extra.items.length)gear.append(el('small','장착 장비 없음'));else for(const item of extra.items){const line=el('div');line.append(paint(el('strong',item.snapshot?.name??'아이템'),item.snapshot),paint(el('small',gradeLabel(item.snapshot)),item.snapshot),el('small',(item.equipped_slots??[]).join(' · ')));if(item.durability_max!=null){line.append(el('small',`내구도 ${item.durability_current}/${item.durability_max}`));const bar=el('progress');bar.max=item.durability_max;bar.value=item.durability_current;bar.setAttribute('aria-label','내구도');line.append(bar)}gear.append(line)}root.append(gear);
}
export function resetTools(doc){for(const d of doc.querySelectorAll('.cb-tool'))d.open=false;const root=doc.getElementById('cbSummary');if(root){root.textContent='활성 캐릭터 없음';delete root.dataset.pc;}const log=doc.getElementById('log');if(log)log.textContent='';}
