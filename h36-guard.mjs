export function draftGuard(snapshot){let baseline=snapshot();return {dirty:()=>snapshot()!==baseline,clean:()=>{baseline=snapshot()},capture:()=>snapshot(),accept:value=>{baseline=value}}}
