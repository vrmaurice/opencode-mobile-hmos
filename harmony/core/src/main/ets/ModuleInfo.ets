export interface ModuleInfo {
  name: string;
  uses: string[];
}

export const coreModule: ModuleInfo = {
  name: 'core',
  uses: []
};
