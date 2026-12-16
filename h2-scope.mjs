// Draft context, supplied by the owning editor; no runtime or permission checks.
export function scope(rolls=[],phase='before',id=null){
 if(!Array.isArray(rolls)||rolls.some(r=>!r||typeof r.id!=='string'||!r.id||!Number.isInteger(r.count)||r.count<1||r.count>20)||new Set(rolls.map(r=>r.id)).size!==rolls.length)throw Error('roll definitions');
 const i=rolls.findIndex(r=>r.id===id);
 if(!['before','guard','classification','after'].includes(phase)||(['guard','classification'].includes(phase)&&i<0))throw Error('scope');
 const allowed=phase==='before'?[]:phase==='guard'?rolls.slice(0,i):phase==='classification'?[rolls[i]]:rolls;
 return {rollIds:allowed.map(r=>r.id),rollCounts:Object.fromEntries(allowed.filter(r=>r.mode==='general').map(r=>[r.id,r.count])),classification:phase==='classification'};
}
export function mountDraftLink(host){const a=host.ownerDocument.createElement('a');a.href='h2-preview.html';a.textContent='스킬 조건 편집 실험 (저장 없음)';host.append(a);return a}
