import { router } from '@kit.ArkUI';

@Entry
@Component
struct Index {
  @State message: string = 'WebRTC';

  aboutToAppear(): void {

  }

  build() {
    List() {
      ListItem() {
        Row(){
          Column() {
            Text(this.message)
              .fontSize(40)
              .margin({ top: 100})
              .fontWeight(FontWeight.Bold)

            Text("WebRTC 连接:")
              .alignSelf(ItemAlign.Start)
              .margin({ top: 30, left: 30, right: 30 })
              .fontSize(18)
              .fontWeight(FontWeight.Medium)

            Button("WebRTC 连接")
              .onClick(() => {
                router.pushUrl({url: "pages/WebRTCConnectPage"})
              })
              .margin({ top: 10, bottom:10 })
              .borderRadius(8)
              .backgroundColor(0x4CAF50)
              .fontColor(0xffffff)
              .width(300)
              .height(40)

          }
        }.width('100%')
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor("#ddd")

  }
}
