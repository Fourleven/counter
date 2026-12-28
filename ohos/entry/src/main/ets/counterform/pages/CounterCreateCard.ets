/*
 * Counter 桌面卡片 · 2×2「创建」：问问 Hermes… / 新对话 / 语音 / 相机。
 * 不要数据，三个入口分别走 router 的 target（composer / voice / camera）。
 */
let counterCreateStorage: LocalStorage = new LocalStorage();

@Entry(counterCreateStorage)
@Component
struct CounterCreateCard {
  private newAction(target: string): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        'counter_widget_kind': 'new',
        'counter_widget_target': target,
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
      }
      .width('100%')

      Text('问问 Hermes…')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.widget_text'))
        .maxLines(1)
        .onClick(() => {
          this.newAction('composer');
        })

      Row({ space: 4 }) {
        Text('新对话')
          .fontSize(10)
          .fontColor($r('app.color.widget_muted'))
          .padding({ left: 5, right: 5, top: 2, bottom: 2 })
          .border({ width: 1, color: $r('app.color.widget_rule') })
          .borderRadius(10)
          .onClick(() => {
            this.newAction('composer');
          })
        Text('语音')
          .fontSize(10)
          .fontColor($r('app.color.widget_muted'))
          .padding({ left: 5, right: 5, top: 2, bottom: 2 })
          .border({ width: 1, color: $r('app.color.widget_rule') })
          .borderRadius(10)
          .onClick(() => {
            this.newAction('voice');
          })
        Text('相机')
          .fontSize(10)
          .fontColor($r('app.color.widget_muted'))
          .padding({ left: 5, right: 5, top: 2, bottom: 2 })
          .border({ width: 1, color: $r('app.color.widget_rule') })
          .borderRadius(10)
          .onClick(() => {
            this.newAction('camera');
          })
      }
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.SpaceBetween)
    .backgroundColor($r('app.color.widget_bg'))
  }
}
