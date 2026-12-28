/*
 * PortDocumentPreviewPlugin —— hermes/document_preview 的鸿蒙实现
 *
 * Dart 侧用到两个方法：
 *   renderViewerPdfPage {key, page} -> {pngBytes: Uint8List, pageCount: int}
 *   openGeneratedFile {storageKey, expectedSize, expectedSha256, ...}
 *
 * PDF 用 HMS 的 PDFKit（@hms.officeservice.pdfservice）逐页渲染成 PixelMap，
 * 再压成 PNG 交回 Dart。Dart 侧把文件写在 cacheDir/pdf_viewer/<key>.pdf。
 */
import {
  FlutterPluginBinding,
  MethodCall,
  MethodChannel,
  MethodResult,
  BinaryMessenger,
  StandardMethodCodec
} from '@ohos/flutter_ohos';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import pdfService from '@hms.officeservice.pdfservice';
import { hlog, herr } from './Hlog';
import { BasePlugin, HermesHost } from './HermesNativePlugins';
import { openLocalFile } from './OpenLocalFile';

export class PortDocumentPreviewPlugin extends BasePlugin {
  private docKey: string = '';
  private doc: pdfService.PdfDocument | null = null;

  channelName(): string {
    return 'hermes/document_preview';
  }

  className(): string {
    return 'PortDocumentPreviewPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.appContext = binding.getApplicationContext();
    const messenger: BinaryMessenger = binding.getBinaryMessenger();
    this.channel = new MethodChannel(messenger, this.channelName(), StandardMethodCodec.INSTANCE);
    this.channel.setMethodCallHandler(this);
    hlog(this.className() + ' attached');
  }

  handle(call: MethodCall, result: MethodResult): void {
    hlog('document_preview.' + call.method);
    try {
      switch (call.method) {
        case 'renderViewerPdfPage':
          this.renderPage(call, result);
          break;
        case 'renderPdfPage':
          this.renderCachedPdfPage(call, result);
          break;
        case 'openGeneratedFile':
          this.openGeneratedFile(call, result);
          break;
        default:
          herr('unhandled document_preview method ' + call.method);
          result.notImplemented();
          break;
      }
    } catch (e) {
      herr('document_preview ' + call.method + ' failed: ' + JSON.stringify(e));
      result.error('preview_failed', String(e), null);
    }
  }

  private ctx(): common.UIAbilityContext | null {
    return HermesHost.abilityContext;
  }

  private pdfPath(key: string): string {
    const app = this.appContext;
    const base = app == null ? '' : app.cacheDir;
    return base + '/pdf_viewer/' + key + '.pdf';
  }

  private ensureDoc(key: string): pdfService.PdfDocument {
    if (this.doc != null && this.docKey === key) {
      return this.doc;
    }
    if (this.doc != null) {
      try {
        this.doc.releaseDocument();
      } catch (e) {
        // 换文档时释放失败不挡住新的
      }
      this.doc = null;
    }
    const doc = new pdfService.PdfDocument();
    const path = this.pdfPath(key);
    const parsed = doc.loadDocument(path);
    hlog('pdf load ' + path + ' result=' + parsed);
    this.doc = doc;
    this.docKey = key;
    return doc;
  }

  /// 聊天里下载好的 PDF：Dart 只给连接键/文件键，真实文件在
  /// <filesDir>/generated_media/<connectionKey>/<fileKey>.<ext>
  private resolveGeneratedPath(conn: string, fileKey: string): string {
    const app = this.appContext;
    if (app == null || conn == null || fileKey == null) {
      return '';
    }
    const dir = app.filesDir + '/generated_media/' + conn;
    try {
      const names: string[] = fs.listFileSync(dir);
      for (const name of names) {
        if (name === fileKey || name.startsWith(fileKey + '.')) {
          return dir + '/' + name;
        }
      }
    } catch (e) {
      herr('list generated dir failed: ' + JSON.stringify(e));
    }
    return '';
  }

  private renderCachedPdfPage(call: MethodCall, result: MethodResult): void {
    const conn: string = call.argument('generatedConnectionKey') as string;
    const fileKey: string = call.argument('generatedFileKey') as string;
    const page: number = call.argument('page') as number;
    const path = this.resolveGeneratedPath(conn, fileKey);
    if (path.length === 0) {
      herr('pdf cache miss conn=' + conn + ' key=' + fileKey);
      result.error('not_found', 'cached pdf not found', null);
      return;
    }
    const index = page == null ? 0 : page;
    try {
      const doc = this.ensureDoc(path);
      const count = doc.getPageCount();
      if (index < 0 || index >= count) {
        result.error('bad_page', 'page out of range', null);
        return;
      }
      const pdfPage = doc.getPage(index);
      const pixelMap = pdfPage.getPagePixelMap();
      this.encodePng(pixelMap)
        .then((png: Uint8Array) => {
          pixelMap.release();
          const out: Map<string, Object> = new Map<string, Object>();
          out.set('pngBytes', png);
          out.set('pageCount', count);
          hlog('pdf(cache) page ' + index + '/' + count + ' png=' + png.length + 'B');
          result.success(out);
        })
        .catch((e: Object) => {
          herr('pdf encode failed: ' + JSON.stringify(e));
          result.error('encode_failed', String(e), null);
        });
    } catch (e) {
      herr('pdf(cache) render failed: ' + JSON.stringify(e));
      result.error('render_failed', String(e), null);
    }
  }

  private renderPage(call: MethodCall, result: MethodResult): void {
    const key: string = call.argument('key') as string;
    const page: number = call.argument('page') as number;
    if (key == null || key.length === 0) {
      result.error('bad_key', 'empty key', null);
      return;
    }
    try {
      const doc = this.ensureDoc(key);
      const count = doc.getPageCount();
      const index = page == null ? 0 : page;
      if (index < 0 || index >= count) {
        result.error('bad_page', 'page out of range', null);
        return;
      }
      const pdfPage = doc.getPage(index);
      const pixelMap = pdfPage.getPagePixelMap();
      this.encodePng(pixelMap)
        .then((png: Uint8Array) => {
          pixelMap.release();
          const out: Map<string, Object> = new Map<string, Object>();
          out.set('pngBytes', png);
          out.set('pageCount', count);
          hlog('pdf page ' + index + '/' + count + ' png=' + png.length + 'B');
          result.success(out);
        })
        .catch((e: Object) => {
          herr('pdf encode failed: ' + JSON.stringify(e));
          result.error('encode_failed', String(e), null);
        });
    } catch (e) {
      herr('pdf render failed: ' + JSON.stringify(e));
      result.error('render_failed', String(e), null);
    }
  }

  private async encodePng(pixelMap: image.PixelMap): Promise<Uint8Array> {
    const packer = image.createImagePacker();
    try {
      const buffer = await packer.packing(pixelMap, { format: 'image/png', quality: 100 });
      return new Uint8Array(buffer);
    } finally {
      packer.release();
    }
  }

  private openGeneratedFile(call: MethodCall, result: MethodResult): void {
    const path: string = call.argument('path') as string;
    const mimeType: string = call.argument('mimeType') as string;
    const ctx = this.ctx();
    if (ctx == null || path == null || path.length === 0) {
      // Dart 侧按失败处理即可：找不到可打开的本地文件
      result.error('not_available', 'no path on ohos', null);
      return;
    }
    hlog('openGeneratedFile path=' + path + ' mime=' + mimeType);
    openLocalFile(ctx, path, mimeType)
      .then(() => result.success(null))
      .catch((e: Object) => {
        herr('openGeneratedFile failed: ' + JSON.stringify(e));
        result.error('open_failed', String(e), null);
      });
  }
}
