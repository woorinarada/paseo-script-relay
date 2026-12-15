export const HEADER = '[RELAY v1]';
export const DEFAULT_PAYLOAD_LIMIT = 500;
const keys = ['event_id','source_server','source_agent','task_id','target_thread','status','action'];
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
export function validateNotification(text:string, limit=DEFAULT_PAYLOAD_LIMIT) {
  const reject=(reason:string)=>({valid:false as const,reason});
  if (!/^\[RELAY v1\](?:\r?\n|$)/.test(text)) return reject('missing_or_invalid_header');
  // Inspect the body separately; the complete received string is still forwarded.
  // A transport-looking suffix is not proof of sender identity.
  const body=text.replace(/\r?\n\r?\n<paseo-message\b[^\r\n]*\/>\s*$/,'');
  const payloadCharacterCount=Array.from(body).length;
  if(payloadCharacterCount>=limit)return reject('payload_too_long');
  const fields:Record<string,string>=Object.create(null);
  for(const line of body.split(/\r?\n/).slice(1)) {
    if(!line.trim())continue;
    const match=/^([a-z_]+):[ \t]*(\S[^\r\n]*)$/.exec(line);
    if(!match || !keys.includes(match[1]) || Object.hasOwn(fields,match[1]))return reject('invalid_or_duplicate_field');
    fields[match[1]]=match[2].trim();
  }
  if(keys.some(key=>!fields[key]))return reject('missing_field');
  if(['event_id','source_agent','target_thread'].some(key=>!uuid.test(fields[key])))return reject('invalid_uuid');
  if(!['running','completed','failed','blocked','waiting_input','cancelled'].includes(fields.status))return reject('invalid_status');
  return {valid:true as const,fields,payloadCharacterCount};
}
