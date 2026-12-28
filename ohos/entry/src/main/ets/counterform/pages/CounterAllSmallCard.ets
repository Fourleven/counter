/*
 * Counter 桌面卡片 · 2×2「状态」：当前 + 看板 + 定时
 * 顶行「在线 · 我的电脑」/ 主行最要紧的一件 / 底行「看板 2 · 定时 08:00」。
 */
let counterAllSmallStorage: LocalStorage = new LocalStorage();

@Entry(counterAllSmallStorage)
@Component
struct CounterAllSmallCard {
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

  build() {
    Column() {
      Row() {
        Image($r('app.media.counter_mark'))
          .width(20)
          .height(20)
          .objectFit(ImageFit.Contain)
        Blank()
        Text(this.head)
          .fontSize(11)
          .fontColor($r('app.color.widget_muted'))
          .maxLines(1)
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

      Text(this.bottom)
        .fontSize(11)
        .fontColor($r('app.color.widget_muted'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.SpaceBetween)
    .backgroundColor($r('app.color.widget_bg'))
    .onClick(() => {
      this.openAction();
    })
  }
}
