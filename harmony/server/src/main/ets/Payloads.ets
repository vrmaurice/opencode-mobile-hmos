// The server's JSON, as far as the app reads it.

export interface SessionTime {
  created?: number;
  updated?: number;
  /** When its last run ended; unread while this is later than `viewed`. */
  idle?: number;
  viewed?: number;
  archived?: number;
}

export interface SessionLocation {
  directory: string;
}

export interface ModelRef {
  id: string;
  providerID: string;
  variant?: string;
}

export interface SessionInfo {
  id: string;
  projectID?: string;
  title?: string;
  time?: SessionTime;
  location?: SessionLocation;
  model?: ModelRef;
  parentID?: string;
  agent?: string;
  cost?: number;
}

export interface SessionPageInfo {
  sessions: SessionInfo[];
  next: string | undefined;
}

export interface ProjectIcon {
  url?: string;
}

export interface ProjectInfo {
  id: string;
  canonical: string;
  name?: string;
  icon?: ProjectIcon;
}

export interface JobInfo {
  type?: string;
}

export interface ToolContent {
  type: string;
  text?: string;
}

export interface ToolError {
  /** `aborted` when someone stopped the run or denied the request. */
  type?: string;
  message?: string;
}

export interface ToolState {
  status: string;
  input?: Record<string, Object>;
  content?: ToolContent[];
  error?: ToolError;
}

export interface MessagePart {
  type: string;
  text?: string;
  id?: string;
  name?: string;
  state?: ToolState;
}

export interface MessageFile {
  name?: string;
  uri?: string;
  mime?: string;
  /** Base64. */
  data?: string;
}

export interface MessageFailure {
  type?: string;
  message?: string;
}

export interface MessageInfo {
  id: string;
  type: string;
  text?: string;
  content?: MessagePart[];
  files?: MessageFile[];
  error?: MessageFailure;
  /** How a run ended, on an `idle` message: `succeeded`, `failed` or `interrupted`. */
  outcome?: string;
  /** A compaction's: `running`, `completed` or `failed`. */
  status?: string;
  /** A finished compaction's, in Markdown. */
  summary?: string;
  /** A notice's words; its `text` is for the model. */
  description?: string;
}

export interface InboxPayload {
  text?: string;
  files?: MessageFile[];
}

/** Something accepted that the agent hasn't reached: it joins the messages, with this ID, when it does. */
export interface InboxItem {
  id: string;
  type: string;
  payload?: InboxPayload;
}

export interface ModelVariant {
  id: string;
}

export interface ModelInfo {
  /** The catalog's key, which a session's `ModelRef` names. */
  id: string;
  /** What the provider calls it: several entries can share one. */
  modelID: string;
  providerID: string;
  name: string;
  /** `chat`, or what else it makes: `image`, `speech`, … Older servers list only chat models, without it. */
  type?: string;
  enabled?: boolean;
  variants?: ModelVariant[];
}

export interface PermissionInfo {
  id: string;
  sessionID: string;
  action: string;
  resources: string[];
  save?: string[];
  metadata?: Record<string, Object>;
}

export interface FormOption {
  value: string;
  label?: string;
  description?: string;
}

export interface FormField {
  key: string;
  type: string;
  title?: string;
  description?: string;
  required?: boolean;
  options?: FormOption[];
  custom?: boolean;
}

export interface FormInfo {
  id: string;
  sessionID: string;
  title?: string;
  fields: FormField[];
}
