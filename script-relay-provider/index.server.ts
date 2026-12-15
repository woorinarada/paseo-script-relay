import type { PluginServerContext } from '@getpaseo/plugin/server';
import { createScriptProvider } from './server/provider.ts';

export default function contribute(server: PluginServerContext) {
  server.registerProvider(createScriptProvider());
  return () => {};
}
