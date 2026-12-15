import { randomUUID } from 'node:crypto';
import { mkdir, readFile, rename, writeFile, unlink } from 'node:fs/promises';
import { join } from 'node:path';
import type { ProviderPersistence, ProviderTimelineItem } from '@getpaseo/plugin/server/provider';
import { ProviderEventSchema } from '@getpaseo/plugin/server/provider';

export interface StoredSession {
  version: 1;
  id: string;
  history: ProviderTimelineItem[];
}
const uuid=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

export function persistenceFor(id:string): ProviderPersistence {
  if (!uuid.test(id)) throw new Error('Invalid relay session ID');
  return {version:1,data:{kind:'script-relay',sessionId:id}};
}

export function persistenceId(value:ProviderPersistence):string {
  const data=value.data;
  if (value.version!==1 || !data || typeof data!=='object' || Array.isArray(data) ||
      data.kind!=='script-relay' || typeof data.sessionId!=='string' || !uuid.test(data.sessionId)) {
    throw new Error('Unsupported Script Relay persistence. Create a new session after upgrading.');
  }
  return data.sessionId;
}

export class SessionStore {
  readonly root:string;
  constructor(root:string) {this.root=root;}
  async load(value:ProviderPersistence):Promise<StoredSession> {
    const id=persistenceId(value);
    const stored=JSON.parse(await readFile(join(this.root,`${id}.json`),'utf8')) as StoredSession;
    if (stored.version!==1 || stored.id!==id || !Array.isArray(stored.history)) throw new Error('Corrupt relay session record');
    for(const item of stored.history)ProviderEventSchema.parse({type:'timeline.item',sessionId:'validate',item});
    return stored;
  }
  async create():Promise<StoredSession> {
    const record:StoredSession={version:1,id:randomUUID(),history:[]};
    await this.save(record);return record;
  }
  async save(record:StoredSession):Promise<void> {
    persistenceFor(record.id); // Validate before using it as a path component.
    await mkdir(this.root,{recursive:true});
    const path=join(this.root,`${record.id}.json`),temp=`${path}.tmp-${randomUUID()}`;
    try {
      await writeFile(temp,JSON.stringify(record),{encoding:'utf8',flag:'wx'});
      await rename(temp,path);
    } finally {await unlink(temp).catch((error:NodeJS.ErrnoException)=>{if(error.code!=='ENOENT')throw error;});}
  }
}
