import { ModuleInfo, coreModule } from 'core';
import { serverModule } from 'server';

export const systemModule: ModuleInfo = {
  name: 'system',
  uses: [coreModule.name, serverModule.name]
};
