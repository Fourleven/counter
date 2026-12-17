/*
 * Counter 桌面卡片 · 2×4「状态」：当前 + 看板 + 定时
 * 顶行「在线 · 我的电脑」/ 主行最要紧的一件 / 细线下面两栏：看板 · 定时。
 */
let counterAllWideStorage: LocalStorage = new LocalStorage();

@Entry(counterAllWideStorage)
@Component
struct CounterAllWideCard {
  @LocalStorageProp('mode') mode: string = 'idle';
  @LocalStorageProp('head') head: string = '';
  @LocalStorageProp('big') big: string = '暂无动态';
  @LocalStorageProp('sub') sub: string = '全部空闲';
  @LocalStorageProp('left') left: string = '';
  @LocalStorageProp('right') right: string = '';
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

      Column({ space: 6 }) {
        Row()
          .width('100%')
          .height(1)
          .backgroundColor($r('app.color.widget_rule'))
        Row() {
          Text(this.left)
            .fontSize(11)
            .fontColor($r('app.color.widget_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.right)
            .fontSize(11)
            .fontColor($r('app.color.widget_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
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
