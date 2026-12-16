// Draft-only subset of cb_h1_node. No runtime evaluation.
export const fields={sin:{keys:['wrath','lust','sloth','gluttony','gloom','pride','envy'],views:['base','final','before']},virtue:{keys:['courage','wisdom','temperance','justice'],views:['base','final','before']},resource:{keys:['hp','sp','durability'],views:['current','max','ratio','before']}};
export const comparisons=['eq','ne','lt','le','gt','ge'];
export const literal=(value=0)=>({op:'literal',value});
export const reference=(source='sin',key=fields[source].keys[0],view=fields[source].views[0])=>({op:'ref',source,key,view});
export const comparison=(op='ge')=>({op,args:[reference(),literal()]});
export const equipped=(value=true)=>({op:'context_match',source:'item',key:'equipped',value});
export const exact=(n,keys)=>Object.keys(n).length===keys.length&&keys.every(k=>Object.hasOwn(n,k));
export function validNumber(n){if(!n||typeof n!=='object'||Array.isArray(n))return false;if(n.op==='literal')return exact(n,['op','value'])&&typeof n.value==='number'&&Number.isFinite(n.value);if(n.op==='ref'){const f=Object.hasOwn(fields,n.source)?fields[n.source]:null;return !!f&&exact(n,['op','source','key','view'])&&f.keys.includes(n.key)&&f.views.includes(n.view)}return false}
// Existing H.1 schema identifiers; no runtime lookup.
fields.session={keys:['turn','battle'],views:['current']};
fields.usage={keys:['used','remaining'],views:['current','before']};
export const slots=['머리','상의','하의','신발','손','눈1','눈2','머리1','머리2','뺨','얼굴','입1','입2','손1','손2','왼쪽 등','오른쪽 등','브로치1','브로치2','왼손','오른손'];
export const states=['requested','pending','approved','rolling','resolving','completed','rejected','cancelled','invalid','expired'];
export const rollStates=['not_executed','success','failure','critical_success','critical_failure'];
export const contextFields={item:{id:'uuid',grade_id:'uuid',equipped:'boolean',slot:slots},user:{id:'uuid',active:'boolean'},target:{id:'uuid',active:'boolean'},session:{id:'uuid'},activation:{state:states}};
export function context(source='item',key='equipped',value=true){return {op:'context_match',source,key,value}}
export function validContext(n){if(!n||!exact(n,['op','source','key','value'])||!Object.hasOwn(contextFields,n.source)||!Object.hasOwn(contextFields[n.source],n.key))return false;const t=contextFields[n.source][n.key];return t==='boolean'?typeof n.value==='boolean':t==='uuid'?typeof n.value==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(n.value):t.includes(n.value)}
export function validReference(n,ids=[]){return validNumber(n)||!!n&&n.op==='ref'&&exact(n,['op','source','key','view'])&&n.source==='roll'&&ids.includes(n.key)&&['current','final'].includes(n.view)}
