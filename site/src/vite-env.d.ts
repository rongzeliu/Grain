/// <reference types="vite/client" />
interface ImportMetaEnv {
  readonly VITE_DOWNLOAD_URL?: string;
}
declare module "virtual:recordings" {
  /** Served paths of the recordings in public/demo. */
  const files: string[];
  export default files;
}
