import { readFile } from 'node:fs/promises';

const uuid=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

// Read each event independently. Never fall back to a stale allowlist.
export async function checkRoute(path:string, fields:Record<string,string>, relay:string) {
  let source:string;
  try { source=await readFile(path,'utf8'); } catch { return 'routing_unavailable'; }
  try {
    const {allowedTaskIds:tasks,approvedFinalDestinations:ids}=JSON.parse(source.replace(/^\uFEFF/,''));
    if (!Array.isArray(tasks) || !tasks.every(t=>typeof t==='string' && t.trim() && t===t.trim()) ||
        !Array.isArray(ids) || !ids.every(id=>typeof id==='string' && uuid.test(id))) return 'routing_invalid';
    if (!tasks.includes(fields.task_id)) return 'task_not_allowed';
    const target=fields.target_thread.toLowerCase();
    if (target===relay.toLowerCase()) return 'relay_loop';
    return ids.some(id=>id.toLowerCase()===target) ? null : 'destination_not_allowed';
  } catch { return 'routing_invalid'; }
}
