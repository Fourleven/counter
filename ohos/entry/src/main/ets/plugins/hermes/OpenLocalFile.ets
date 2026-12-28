/*
 * OpenLocalFile —— 把沙盒里的文件交给系统里能打开它的应用（"用其他应用打开"）
 *
 * 三个坑，缺一个就打不开：
 *  1. 沙盒路径不能直接用 file://，要 fileUri.getUriFromPath() 换成系统认的 uri；
 *  2. 不带给对端读权限的 flag，目标应用拿到 uri 也读不了，表现为"闪一下就退"；
 *  3. 不传 type（MIME），系统匹配不到应用，表现为"点了没反应"。
 */
import { common, Want, wantConstant } from '@kit.AbilityKit';
import { fileUri } from '@kit.CoreFileKit';

const MIME_BY_EXT: Map<string, string> = new Map<string, string>([
  ['pdf', 'application/pdf'],
  ['txt', 'text/plain'],
  ['log', 'text/plain'],
  ['md', 'text/markdown'],
  ['csv', 'text/csv'],
  ['json', 'application/json'],
  ['xml', 'application/xml'],
  ['html', 'text/html'],
  ['htm', 'text/html'],
  ['doc', 'application/msword'],
  ['docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'],
  ['xls', 'application/vnd.ms-excel'],
  ['xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'],
  ['ppt', 'application/vnd.ms-powerpoint'],
  ['pptx', 'application/vnd.openxmlformats-officedocument.presentationml.presentation'],
  ['epub', 'application/epub+zip'],
  ['zip', 'application/zip'],
  ['rar', 'application/vnd.rar'],
  ['7z', 'application/x-7z-compressed'],
  ['gz', 'application/gzip'],
  ['tar', 'application/x-tar'],
  ['apk', 'application/vnd.android.package-archive'],
  ['hap', 'application/octet-stream'],
  ['mp3', 'audio/mpeg'],
  ['wav', 'audio/x-wav'],
  ['m4a', 'audio/mp4'],
  ['aac', 'audio/aac'],
  ['ogg', 'audio/ogg'],
  ['flac', 'audio/flac'],
  ['amr', 'audio/amr'],
  ['mp4', 'video/mp4'],
  ['mov', 'video/quicktime'],
  ['mkv', 'video/x-matroska'],
  ['webm', 'video/webm'],
  ['3gp', 'video/3gpp'],
  ['png', 'image/png'],
  ['jpg', 'image/jpeg'],
  ['jpeg', 'image/jpeg'],
  ['gif', 'image/gif'],
  ['webp', 'image/webp'],
  ['bmp', 'image/bmp'],
  ['svg', 'image/svg+xml']
]);

export function guessMime(name: string): string {
  if (name == null) {
    return '';
  }
  const dot = name.lastIndexOf('.');
  if (dot < 0 || dot === name.length - 1) {
    return '';
  }
  const ext = name.substring(dot + 1).toLowerCase();
  const hit = MIME_BY_EXT.get(ext);
  return hit == null ? '' : hit;
}

export function openLocalFile(
  ctx: common.UIAbilityContext,
  path: string,
  mimeType: string
): Promise<void> {
  let uri = '';
  try {
    uri = fileUri.getUriFromPath(path);
  } catch (e) {
    uri = 'file://' + path;
  }
  let type = mimeType == null ? '' : mimeType.trim();
  if (type.length === 0) {
    type = guessMime(path);
  }
  const want: Want = {
    action: 'ohos.want.action.viewData',
    uri: uri,
    flags: wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION
  };
  if (type.length > 0) {
    want.type = type;
  }
  return ctx.startAbility(want);
}
