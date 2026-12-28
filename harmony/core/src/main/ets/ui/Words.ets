// The app's own words in English and Simplified Chinese. Code holds the English; a word missing here shows as it is.
// Terms follow the Android app's Chinese. What people, models and servers write is never translated.

const CHINESE: Record<string, string> = {
  // Everywhere
  'Cancel': '取消',
  'Close': '关闭',
  'Back': '返回',
  'Next': '下一步',
  'Save': '保存',
  'Delete': '删除',
  'Remove': '移除',
  'Search': '搜索',
  'Settings': '设置',
  'Try Again': '再试一次',
  'More': '更多',
  'Copy': '复制',
  'Copied': '已复制',
  '{0}, expanded': '{0}，已展开',
  '{0}, collapsed': '{0}，已折叠',

  // Connecting
  'Connect to OpenCode': '连接到 OpenCode',
  'Run “opencode pair” on your computer, then scan the code it shows.': '在电脑上运行“opencode pair”，然后扫描显示的配对码。',
  'Scan Code': '扫码',
  'or enter it yourself': '或手动输入',
  'Pairing link or address': '配对链接或地址',
  'Password (optional)': '密码（可选）',
  'Connecting…': '正在连接…',
  'Connect': '连接',
  'Couldn’t read this pairing link': '无法读取此配对链接',
  'Enter a server address or a pairing link': '请输入服务器地址或配对链接',
  'Use HTTPS for a server outside your local network': '局域网以外的服务器请使用 HTTPS',
  'Use HTTPS for a server outside your local network.': '局域网以外的服务器请使用 HTTPS。',
  'The server rejected these credentials.': '服务器拒绝了这些凭据。',
  'Couldn’t reach the OpenCode server': '无法连接到 OpenCode 服务器',
  'The server returned HTTP {0}.': '服务器返回了 HTTP {0}。',
  'Update OpenCode on your computer to archive sessions.': '此服务器不支持归档。请更新电脑上的 OpenCode。',
  'OpenCode Server': 'OpenCode 服务器',
  'Server': '服务器',
  'Server {0}': '服务器 {0}',

  // Sessions
  'Sessions': '会话',
  'New Session': '新建会话',
  'Pinned': '已置顶',
  'Recents': '最近',
  'Results': '搜索结果',
  'No matching sessions': '没有匹配的会话',
  'No sessions yet': '暂无会话',
  'Archived': '已归档',
  'No archived sessions': '暂无已归档会话',
  'Unarchive': '取消归档',
  'Close Search': '关闭搜索',
  'Close Sessions': '关闭会话列表',
  'Reconnecting…': '正在重新连接…',
  'Sign-in failed': '登录失败',
  'Sign-in failed. Pair again in Settings.': '登录失败。请在“设置”中重新配对。',
  'Connecting to {0}…': '正在连接到 {0}…',
  'Pin': '置顶',
  'Unpin': '取消置顶',
  'Rename': '重命名',
  'Rename Session': '重命名会话',
  'Title': '标题',
  'Archive': '归档',
  'Delete Session?': '删除会话？',
  '“{0}” will be deleted from the server. This can’t be undone.': '“{0}”将从服务器上删除。此操作无法撤销。',
  '{0}, working': '{0}，工作中',
  '{0}, unread': '{0}，未读',

  // Projects and folders
  'Project': '项目',
  'Home': '主目录',
  'Browse Folders…': '浏览文件夹…',
  'Choose': '选择',
  'Couldn’t list this folder': '无法列出此文件夹的内容',

  // A conversation
  'Couldn’t load the session': '无法加载会话',
  'No Messages Yet': '暂无消息',
  'Starts in {0}': '将在 {0} 中开始',
  'Loading the session': '正在加载会话',
  'Copy Session ID': '复制会话 ID',
  'Compact': '压缩会话',
  'Fork': '创建分支会话',
  'Working': '工作中',
  'Interrupted': '已中断',
  'The run failed': '运行失败',
  'Failed': '失败',
  'Compacting context': '正在压缩上下文',
  'Context compacted': '上下文已压缩',
  'Context not compacted': '上下文未压缩',
  'Couldn’t send': '发送失败',
  'Used {0} tools': '已使用 {0} 个工具',
  '{0} failed': '{0} 个失败',

  // What a tool did, before the file or words it did it to
  'Read': '读取',
  'Edit': '编辑',
  'Write': '写入',
  'Shell': '命令',
  'Bash': '命令',
  'Glob': '查找文件',
  'Grep': '搜索内容',
  'List': '列出',
  'Webfetch': '读取网页',
  'Websearch': '搜索网页',
  'Task': '子任务',
  'Subagent': '子智能体',
  'Todowrite': '更新待办',
  'Skill': '技能',
  'Patch': '修改',
  'Apply patch': '修改',

  // Attachments
  'File': '文件',
  'Text': '文本',
  '{0} bytes': '{0} 字节',
  'Couldn’t open the file': '无法打开文件',
  'Couldn’t add the attachment': '无法添加附件',
  'Open attached image': '打开附带的图片',
  'Open attached image {0} of {1}': '打开附带的图片，第 {0} 张，共 {1} 张',

  // Writing a message
  'Message': '消息',
  'Add': '添加',
  'Camera': '相机',
  'Photos': '照片',
  'Files': '文件',
  'Remove {0}': '移除 {0}',
  'Send': '发送',
  'Stop': '停止',
  'Steer': '引导',
  'Model': '模型',
  'Choose model, {0}': '选择模型，{0}',
  'Search Models': '搜索模型',
  'Default': '默认',
  'None': '无',
  'Minimal': '极低',
  'Low': '低',
  'Medium': '中',
  'High': '高',
  'Xhigh': '极高',
  'Max': '最高',

  // Requests
  'Run this command?': '运行此命令？',
  'Edit this file?': '编辑此文件？',
  'Write this file?': '写入此文件？',
  'Read this file?': '读取此文件？',
  'Open this page?': '打开此网页？',
  'Use a folder outside the project?': '使用项目外的文件夹？',
  'Allow {0}?': '允许 {0}？',
  'and {0} more': '还有 {0} 项',
  'Deny': '拒绝',
  'Always': '始终允许',
  'Allow Once': '允许一次',
  'Question': '问题',
  '{0} of {1}': '{0}/{1}',
  'Yes': '是',
  'No': '否',
  'Your answer': '你的回答',
  'Or type your own answer': '或输入你自己的回答',
  'Dismiss': '忽略',

  // Settings
  'Servers': '服务器',
  'Add Server': '添加服务器',
  'Remove {0}?': '移除 {0}？',
  'This phone forgets its address and sign-in. Nothing changes on the computer.': '此手机将不再保留其地址和登录信息。电脑上的内容不会改变。',
  'Appearance': '外观',
  'System': '跟随系统',
  'Light': '浅色',
  'Dark': '深色',
  'About': '关于',
  'Version': '版本',
  'Developer': '开发者',
  'By Anomaly and its open source contributors': '由 Anomaly 及其开源贡献者开发',
  'OpenCode for iPhone and Android': 'OpenCode iPhone 版和 Android 版',
  'The apps this one is ported from, by Dan Smolsky, Kit Langton, Ryan Vogel, Adam Hearn and everyone who contributed':
    '本应用移植自这两款应用，由 Dan Smolsky、Kit Langton、Ryan Vogel、Adam Hearn 及所有贡献者开发',
  'OpenCode for HarmonyOS': 'OpenCode 鸿蒙版',
  'By Maurice Vanrumbeke and Claude 🙂': '由 Maurice Vanrumbeke 和 Claude 开发 🙂',
  'MIT License': 'MIT 许可证',
  'A personal experiment, not an official Anomaly app.': '这是个人实验项目，并非 Anomaly 官方应用。'
};

/** Views that read it draw again when the phone's language changes. */
@ObservedV2
export class Language {
  @Trace isChinese: boolean = false;

  /** Takes a tag such as `zh-Hans-CN`. */
  follow(tag: string | undefined): void {
    this.isChinese = (tag ?? '').toLowerCase().startsWith('zh');
  }
}

export const language: Language = new Language();

/** For the tests: every English text and its Chinese. */
export function translations(): Record<string, string> {
  return CHINESE;
}

const HTTP_FAILURE = /^The server returned HTTP (\d+)\.$/;

/** The app's own `english` in the reader's language, with `{0}`, `{1}` filled in. */
export function t(english: string, ...values: (string | number)[]): string {
  const failure = values.length === 0 ? english.match(HTTP_FAILURE) : null;
  if (failure !== null) {
    return t('The server returned HTTP {0}.', failure[1]);
  }
  const words = language.isChinese ? CHINESE[english] ?? english : english;
  return values.length === 0 ? words :
    words.replace(/\{(\d)\}/g, (_whole: string, index: string) => String(values[Number(index)]));
}
