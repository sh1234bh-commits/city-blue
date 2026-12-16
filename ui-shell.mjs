// Presentation only. Never grants access or changes session data.
export function createScreenRouter(doc){
 const roots=new Map(['auth','home','room'].map(id=>[id,doc.getElementById(id)]));
 if([...roots.values()].some(x=>!x))throw new Error('Missing screen root');
 const scenes=new Map(); let current=null, scene=null;
 function closeScene(){if(scene){scenes.get(scene).hidden=true;scene=null;} }
 function show(id){if(!roots.has(id))throw new Error('Unknown screen');closeScene();for(const [key,root] of roots)root.hidden=key!==id;current=id;doc.body.dataset.cbScreen=id;}
 function registerScene(id,element){if(!['combat','shop','npc','dialogue'].includes(id)||scenes.has(id)||!element||!roots.get('room').contains(element))throw new Error('Invalid scene root');element.hidden=true;scenes.set(id,element);}
 function openScene(id){if(current!=='room'||!scenes.has(id))return false;closeScene();scene=id;scenes.get(id).hidden=false;return true;}
 return Object.freeze({show,registerScene,openScene,closeScene,get screen(){return current;},get scene(){return scene;}});
}
