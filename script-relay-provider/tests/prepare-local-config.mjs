import {writeFile} from 'node:fs/promises';
const path=new URL('../server/location.local.json',import.meta.url);
try {await writeFile(path,'{"configPath":""}\n',{flag:'wx'});}
catch(error){if(error.code!=='EEXIST')throw error;}
