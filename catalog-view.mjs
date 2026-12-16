import {gradeKey} from './grade-ui.mjs?v=5g3h';
export const categories=['무기','방어구','장신구','소모품','재료','중요 아이템','기타'];
export function scope(row,admin){return admin?(row.archived?'archived':row.published?'published':'draft'):(row.owner_id?'personal':'official')}
export function filterRows(rows,{query='',category='',grade='',kind=''}={},admin=false){const q=query.trim().toLocaleLowerCase();return rows.filter(row=>{const d=row.draft??{};return (!q||[d.name,d.category,d.subcategory,d.grade,d.grade_snapshot?.name].some(v=>String(v??'').toLocaleLowerCase().includes(q)))&&(!category||d.category===category)&&(!grade||gradeKey(d)===grade)&&(!kind||scope(row,admin)===kind)})}
export function canEdit(row,admin){return !!row&&!row.archived&&admin&&!row.owner_id}
