/*
 * Counter 桌面卡片 · 2×4「状态 · 创建」：状态卡 + 右上角「＋ 新对话」。
 * 底行左「在线 · 我的电脑」，右「看板 2 · 定时 08:00」。
 */
let counterComboWideStorage: LocalStorage = new LocalStorage();

@Entry(counterComboWideStorage)
@Component
struct CounterComboWideCard {
  @LocalStorageProp('mode') mode: string = 'idle';
  @LocalStorageProp('head') head: string = '';
  @LocalStorageProp('big') big: string = '暂无动态';
  @LocalStorageProp('sub') sub: string = '全部空闲';
  @LocalStorageProp('bottom') bottom: string = '';
  @LocalStorageProp('sid') sid: string = '';

  private bigColor(): Resource {
    if (this.mode === 'need') return $r('app.color.widget_accent');
    if (this.mode === 'offline' || this.mode === 'setup') return $r('app.color.widget_muted');
    return $r('app.color.widget_text');
  }

  private openAction(): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        'counter_widget_kind': this.mode === 'need' ? 'need' : 'home',
        'counter_widget_sid': this.mode === 'need' ? this.sid : ''
      }
    });
  }

  private newAction(): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        'counter_widget_kind': 'new',
        'counter_widget_target': 'composer',
        'counter_widget_sid': ''
      }
    });
  }

  build() {
    Column() {
      Row() {
        Image($r('app.media.counter_mark'))
          .width(20)
          .height(20)
          .objectFit(ImageFit.Contain)
        Blank()
        Text('＋ 新对话')
          .fontSize(11)
          .fontColor($r('app.color.widget_muted'))
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
          .border({ width: 1, color: $r('app.color.widget_rule') })
          .borderRadius(11)
          .onClick(() => {
            this.newAction();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column({ space: 2 }) {
        Text(this.big)
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.bigColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.sub)
          .fontSize(12)
          .fontColor($r('app.color.widget_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .onClick(() => {
        this.openAction();
      })

      Column({ space: 6 }) {
        Row()
          .width('100%')
          .height(1)
          .backgroundColor($r('app.color.widget_rule'))
        Row() {
          Text(this.head)
            .fontSize(11)
            .fontColor($r('app.color.widget_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.bottom)
            .fontSize(11)
            .fontColor($r('app.color.widget_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.openAction();
        })
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.SpaceBetween)
    .backgroundColor($r('app.color.widget_bg'))
  }
}
