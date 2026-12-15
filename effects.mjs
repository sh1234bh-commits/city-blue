export const stats=['wrath','lust','sloth','gluttony','gloom','pride','envy','courage','wisdom','temperance','justice'];
export function calculate(base,effects,limits={},groups={}) {
 const valid=new Set([...stats,'hp','sp','check','advantage','disadvantage']);
 const active=effects.filter(e=>e.enabled!==false && !e.manual);
 for(const e of active) if(!valid.has(e.target)||!['flat','percent'].includes(e.kind)||!Number.isFinite(e.value)||!Number.isSafeInteger(e.order)) throw Error('Invalid effect');
 const buckets=new Map(), chosen=[];
 for(const e of active){if(!e.group){chosen.push(e);continue;}const k=JSON.stringify([e.target,e.kind,e.group]);if(!buckets.has(k))buckets.set(k,[]);buckets.get(k).push(e);}
 for(const es of buckets.values()){const mode=groups[es[0].group]??'sum';if(mode==='latest'){chosen.push(es.reduce((a,b)=>b.order>=a.order?b:a));}else if(mode==='sum')chosen.push(...es);else throw Error('Unsupported group mode');}
 const calc=(key,b)=>{const es=chosen.filter(e=>e.target===key);const p=es.filter(e=>e.kind==='percent').reduce((s,e)=>s+e.value,0);const f=es.filter(e=>e.kind==='flat').reduce((s,e)=>s+e.value,0);const l=limits[key]??{};if(l.min!=null&&l.max!=null&&l.min>l.max)throw Error('Invalid limits');return Math.min(l.max??Infinity,Math.max(l.min??-Infinity,Math.floor(b*(100+p)/100+f)));};
 const effective=Object.fromEntries(stats.map(k=>{if(!Number.isFinite(base[k]))throw Error('Missing stat '+k);return [k,calc(k,base[k])]}));
 const advantage=calc('advantage',0)-calc('disadvantage',0);
 return {effective,maxHp:calc('hp',effective.sloth*5+effective.courage),maxSp:calc('sp',effective.gloom*5),check:calc('check',0),rollMode:advantage>0?'advantage':advantage<0?'disadvantage':'normal'};
}
