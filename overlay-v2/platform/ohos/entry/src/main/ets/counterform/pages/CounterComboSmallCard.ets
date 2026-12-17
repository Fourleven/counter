/*
 * Counter 桌面卡片 · 2×2「状态 · 创建」：状态卡 + 右上角一个「＋」（点它新对话）。
 * 「＋」自己挂 onClick，其余部分走整卡（分开挂，免得事件冒泡互相打架）。
 */
let counterComboSmallStorage: LocalStorage = new LocalStorage();

@Entry(counterComboSmallStorage)
@Component
struct CounterComboSmallCard {
  @LocalStorageProp('mode') mode: string = 'idle';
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
        Text('＋')
          .fontSize(13)
          .fontColor($r('app.color.widget_muted'))
          .padding({ left: 7, right: 7, top: 1, bottom: 1 })
          .border({ width: 1, color: $r('app.color.widget_rule') })
          .borderRadius(10)
          .onClick(() => {
            this.newAction();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column({ space: 2 }) {
        Text(this.big)
          .fontSize(17)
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

      Text(this.bottom)
        .fontSize(11)
        .fontColor($r('app.color.widget_muted'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .onClick(() => {
          this.openAction();
        })
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.SpaceBetween)
    .backgroundColor($r('app.color.widget_bg'))
  }
}
