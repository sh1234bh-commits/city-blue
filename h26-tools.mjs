import {checkTree} from './h2-tree.mjs';
export function checkedCondition(text,scope){const n=JSON.parse(text);const errors=checkTree(n,scope);if(errors.length)throw Error(errors.join(' / '));return n}
export function dcDiagnostic(final,dc){if(!Number.isFinite(final)||!Number.isFinite(dc))return null;return {final,dc,margin:final-dc,meetsDC:final>=dc}}
export function publicationStatus(pointer,catalog){if(!pointer||!catalog||catalog.archived||!catalog.published)return 'unavailable';return pointer.catalog_version===catalog.version?'aligned':'review_required'}
