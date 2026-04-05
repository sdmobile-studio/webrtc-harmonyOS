import { router, window } from '@kit.ArkUI'
import abilityAccessCtrl from '@ohos.abilityAccessCtrl'
import {
  WebRTCPuller,
  WebRTCPullState,
  WebRTCPullEvent,
  WebRTCPullerConfig,
  WebRTCComponentController,
  WebRTCError,
  WebRTCPusher,
  WebRTCSetting,
  WebRTCConnection,
  WebRTCConnectionState,
  WebRTCConnectionObserver,
  RTCIceCandidate,
} from '@sdnetwork/ohrtc'
import { WebRTCHTTPSignaling, WebRTCSignalingEvents } from '../signaling/WebRTCHTTPSignaling'
import hilog from '@ohos.hilog'
import display from '@ohos.display'
import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'

const TAG = "WebRTCConnectPage"

interface PeerInfo {
  id: number
  name: string
}

interface ICECandidate {
  candidate: string
  sdpMid: string
  sdpMLineIndex: number
}

interface RemoteTrackEventData {
  type: string
  kind?: string
  candidate?: string
  sdpMid?: string
  sdpMLineIndex?: number
}

/**
 * 信令事件处理器
 */
class SignalingEventHandler implements WebRTCSignalingEvents {
  private page: WebRTCConnectPage

  constructor(page: WebRTCConnectPage) {
    this.page = page
  }

  onSignedIn(): void {
    hilog.info(0x0000, TAG, "Signed in successfully")
    this.page.status = 'Connected to server'
    this.page.updatePeerList()
    setTimeout(() => {
      this.page.updatePeerList()
      hilog.info(0x0000, TAG, 'Peer list refreshed')
    }, 1000)
  }

  onPeerConnected(id: number, name: string): void {
    hilog.info(0x0000, TAG, `Peer connected: ${id} - ${name}`)
    this.page.updatePeerList()
  }

  onPeerDisconnected(id: number): void {
    hilog.info(0x0000, TAG, `Peer disconnected: ${id}`)
    if (id === this.page.selectedPeerId) {
      this.page.pullFailed(new WebRTCError(WebRTCError.SIGNALING_PULL_CONNECTION_DROPPED.code, "Target peer disconnected"))
    }
    this.page.updatePeerList()
  }

  onMessageFromPeer = async (peerId: number, message: string): Promise<void> => {
    hilog.info(0x0000, TAG, `Message from peer ${peerId}: ${message.substring(0, 100)}...`)
    await this.page.handlePeerMessage(peerId, message)
  }

  onServerConnectionFailure(): void {
    hilog.error(0x0000, TAG, "Server connection failed")
    this.page.pullFailed(new WebRTCError(WebRTCError.SIGNALING_PULL_CONNECTION_DROPPED.code, "Server connection failed"))
  }

  onDisconnected(): void {
    hilog.info(0x0000, TAG, "Disconnected from server")
    this.page.status = 'Disconnected'
  }
}

/**
 * Pusher 连接观察者
 */
class PusherConnectionObserver implements WebRTCConnectionObserver {
  private iceCandidates: Array<ICECandidate>

  constructor(iceCandidates: Array<ICECandidate>) {
    this.iceCandidates = iceCandidates
  }

  didGenerateICECandidate(candidate: RTCIceCandidate): void {
    // Pusher 的 ICE 候选将缓存起来，等连接建立后发送
    hilog.debug(0x0000, TAG, 'Pusher ICE candidate generated, caching...')
    this.iceCandidates.push({
      candidate: candidate.candidate ?? '',
      sdpMid: candidate.sdpMid ?? '',
      sdpMLineIndex: candidate.sdpMLineIndex ?? 0
    })
  }

  didChangeState(connectionState: WebRTCConnectionState): void {
    hilog.debug(0x0000, TAG, `Pusher connection state changed: ${connectionState}`)
  }
}

/**
 * Puller 连接观察者
 */
class PullerConnectionObserver implements WebRTCConnectionObserver {
  private page: WebRTCConnectPage

  constructor(page: WebRTCConnectPage) {
    this.page = page
  }

  didGenerateICECandidate(candidate: RTCIceCandidate): void {
    // 通过信令发送 ICE candidate
    if (this.page.selectedPeerId !== -1) {
      const candidateMessage = JSON.stringify({
        candidate: candidate.candidate,
        sdpMid: candidate.sdpMid,
        sdpMLineIndex: candidate.sdpMLineIndex
      })
      this.page.sendMessageToPeer(this.page.selectedPeerId, candidateMessage)
      hilog.debug(0x0000, TAG, 'Sent ICE candidate to peer')
    }
  }

  didChangeState(connectionState: WebRTCConnectionState): void {
    hilog.debug(0x0000, TAG, `Puller connection state changed: ${connectionState}`)
  }
}

@Entry
@Component
struct WebRTCConnectPage {
  @State message: string = 'WebRTC Connect Page'
  @State serverUrl: string = '192.168.2.149'
  @State serverPort: string = '8888'
  @State clientName: string = 'HarmonyOS_Client'
  @State status: string = 'Disconnected'
  @State peerList: string = 'No peers available'
  @State selectedPeerId: number = -1
  @State peerArray: Array<PeerInfo> = []
  @State permissionGranted: boolean = false
  @State previewStarted: boolean = false
  @State localVideoEnabled: boolean = true
  @State localAudioEnabled: boolean = true
  @State remoteVideoPaused: boolean = false
  @State remoteAudioMuted: boolean = false
  @State useEarphone: boolean = false

  private puller?: WebRTCPuller
  private pusher?: WebRTCPusher
  private signaling?: WebRTCHTTPSignaling
  private mComponentController: WebRTCComponentController = new WebRTCComponentController()
  private previewController: XComponentController = new XComponentController()
  private displayChangeCallback?: () => void
  private atManager = abilityAccessCtrl.createAtManager()
  private appContext: common.Context = getContext(this) as common.Context
  private pendingICECandidates: Array<ICECandidate> = []

  async aboutToAppear(): Promise<void> {
    // Generate a unique client name
    this.clientName = `HarmonyOS_${Date.now()}`
    await this.requestPermissions()
    this.initPusher()
    this.startPreviewIfPossible()

    this.displayChangeCallback = () => {
      const rotation = display.getDefaultDisplaySync().rotation
      this.pusher?.displayRotationChanged(rotation)
    }
    display.on("change", this.displayChangeCallback)
  }

  onPageShow(): void {
    this.keepScreenOn(true)
  }

  onPageHide(): void {
    this.keepScreenOn(false)
    // 页面隐藏时清理资源（例如切换到后台）
    this.cleanupResources()
  }

  aboutToDisappear(): void {
    hilog.info(0x0000, TAG, '=== aboutToDisappear called, starting cleanup ===')

    // 移除屏幕旋转监听器
    if (this.displayChangeCallback) {
      display.off("change", this.displayChangeCallback)
      this.displayChangeCallback = undefined
    }

    // 同步清理，不使用 await（因为 aboutToDisappear 不能是 async）
    this.cleanupResources()

    hilog.info(0x0000, TAG, '=== aboutToDisappear completed ===')
  }

  /**
   * 同步清理资源（供 aboutToDisappear 调用）
   * 注意：由于不能使用 await，这里只做必要的清理
   */
  private cleanupResources(): void {
    hilog.info(0x0000, TAG, 'cleanupResources: Starting synchronous cleanup...')

    // 1. 先断开 peer 连接（防止发送 hangup 时崩溃）
    if (this.signaling && this.selectedPeerId !== -1) {
      try {
        // 发送 hangup 消息但不等待
        this.signaling.sendHangUp(this.selectedPeerId)
        hilog.info(0x0000, TAG, 'cleanupResources: Hangup sent to peer')
      } catch (error) {
        hilog.error(0x0000, TAG, `cleanupResources: Failed to send hangup: ${JSON.stringify(error)}`)
      }
      this.selectedPeerId = -1
    }

    // 2. 清理 Puller（不等待异步操作完成）
    if (this.puller) {
      try {
        // 调用 destroy 但不等待
        this.puller.destroy().catch((error:BusinessError) => {
          hilog.error(0x0000, TAG, `cleanupResources: Puller destroy error: ${JSON.stringify(error)}`)
        })
        this.puller = undefined
        hilog.info(0x0000, TAG, 'cleanupResources: Puller destroy initiated')
      } catch (error) {
        hilog.error(0x0000, TAG, `cleanupResources: Failed to cleanup puller: ${JSON.stringify(error)}`)
      }
    }

    // 3. 清理 Signaling
    if (this.signaling) {
      try {
        this.signaling.destroy().catch((error: BusinessError) => {
          hilog.error(0x0000, TAG, `cleanupResources: Signaling destroy error: ${JSON.stringify(error)}`)
        })
        this.signaling = undefined
        hilog.info(0x0000, TAG, 'cleanupResources: Signaling destroy initiated')
      } catch (error) {
        hilog.error(0x0000, TAG, `cleanupResources: Failed to cleanup signaling: ${JSON.stringify(error)}`)
      }
    }

    // 4. 清理 Pusher（不等待异步操作完成）
    if (this.pusher) {
      try {
        // 先停止预览
        if (this.pusher.isPreviewStarted()) {
          this.pusher.stopPreview().catch((error:BusinessError) => {
            hilog.error(0x0000, TAG, `cleanupResources: Stop preview error: ${JSON.stringify(error)}`)
          })
        }

        // 清理资源
        this.pusher.cleanup().catch((error: BusinessError) => {
          hilog.error(0x0000, TAG, `cleanupResources: Pusher cleanup error: ${JSON.stringify(error)}`)
        })
        this.pusher = undefined
        hilog.info(0x0000, TAG, 'cleanupResources: Pusher cleanup initiated')
      } catch (error) {
        hilog.error(0x0000, TAG, `cleanupResources: Failed to cleanup pusher: ${JSON.stringify(error)}`)
      }
    }

    // 5. 重置状态标志
    this.status = 'Disconnected'
    this.previewStarted = false
    this.permissionGranted = false
    this.peerArray = []
    this.peerList = 'No peers available'
    this.pendingICECandidates = []

    hilog.info(0x0000, TAG, 'cleanupResources: Synchronous cleanup completed')
  }

  async keepScreenOn(status: boolean) {
    try {
      let windowClass = await window.getLastWindow(getContext(this))
      await windowClass.setWindowKeepScreenOn(status)
    } catch (error) {
      hilog.error(0x0000, TAG, `Failed to set screen on: ${JSON.stringify(error)}`)
    }
  }

  private async startConnection(): Promise<void> {
    if (!this.permissionGranted) {
      await this.requestPermissions()
      if (!this.permissionGranted) {
        this.status = 'Camera/Microphone permission required'
        return
      }
    }

    // 确保预览已启动
    this.initPusher()
    this.startPreviewIfPossible()

    // 初始化 Puller
    this.initPuller()

    // 让 Pusher 和 Puller 共享同一个 connection
    if (this.pusher && this.puller) {
      const sharedConnection = this.puller.getConnection()
      this.pusher.setConnection(sharedConnection)
      hilog.info(0x0000, TAG, 'Pusher and Puller now share the same connection')

      // 立即添加本地轨道到共享的 connection
      hilog.info(0x0000, TAG, 'Adding local tracks to shared connection...')
      this.pusher.ensureLocalTracks()
    }

    // 初始化信令
    this.initSignaling()

    const port = parseInt(this.serverPort) || 8888

    // 创建事件处理器
    const eventHandler = new SignalingEventHandler(this)

    // 连接信令服务器
    this.signaling?.connect(this.serverUrl, port, this.clientName, eventHandler)

    this.status = 'Connecting...'
  }

  /**
   * 处理来自 peer 的消息
   */
  public async handlePeerMessage(peerId: number, message: string): Promise<void> {
    // 只处理来自目标 peer 的消息
    if (this.selectedPeerId !== -1 && peerId !== this.selectedPeerId) {
      hilog.debug(0x0000, TAG, `Ignoring message from non-target peer ${peerId}`)
      return
    }

    // 检查是否是 hangup 消息
    if (message === "BYE") {
      hilog.info(0x0000, TAG, `Peer ${peerId} hung up`)
      this.pullFailed(new WebRTCError(WebRTCError.SIGNALING_PULL_CONNECTION_DROPPED.code, "Peer hung up"))
      return
    }

    try {
      hilog.debug(0x0000, TAG, `Parsing message from peer ${peerId}, length: ${message.length}`)

      // 解析 JSON
      const data: Record<string, Object> = JSON.parse(message)
      const messageType = data["type"] as string
      hilog.debug(0x0000, TAG, `Message type: ${messageType}`)

      // 处理 SDP offer
      if (messageType === "offer") {
        hilog.debug(0x0000, TAG, "Received SDP offer")
        if (this.puller && data.sdp) {
          this.selectedPeerId = peerId

          const sdp: string = data.sdp as string
          hilog.debug(0x0000, TAG, `Setting remote description with SDP length: ${sdp.length}`)

          // 创建 answer
          const answer = await this.puller.handleOffer(sdp)
          if (answer) {
            hilog.debug(0x0000, TAG, "Sending answer...")
            const answerMessage = JSON.stringify({ type: "answer", sdp: answer })
            await this.signaling?.sendMessageToPeer(peerId, answerMessage)
            hilog.debug(0x0000, TAG, "Answer sent successfully")

            // 发送缓存的 ICE candidates
            await this.sendPendingICECandidates(peerId)
          }
        }
      }
      // 处理 SDP answer
      else if (messageType === "answer") {
        hilog.debug(0x0000, TAG, "Received SDP answer")
        if (this.puller && data.sdp) {
          const sdp: string = data.sdp as string
          await this.puller.handleAnswer(sdp)

          // 发送缓存的 ICE candidates
          await this.sendPendingICECandidates(peerId)
        }
      }
      // 处理 ICE candidate
      else if (data.candidate) {
        hilog.debug(0x0000, TAG, "Received ICE candidate")
        if (this.puller) {
          const candidate: string = data.candidate as string
          const sdpMid: string = (data.sdpMid ?? "") as string
          const sdpMLineIndex: number = (data.sdpMLineIndex ?? 0) as number
          await this.puller.handleICECandidate(candidate, sdpMid, sdpMLineIndex)
        }
      }
    } catch (error) {
      hilog.error(0x0000, TAG, `Failed to handle peer message: ${error ? error.toString() : 'undefined'}`)
    }
  }

  /**
   * 发送缓存的 ICE candidates
   */
  private async sendPendingICECandidates(peerId: number): Promise<void> {
    for (const ice of this.pendingICECandidates) {
      const candidateMessage = JSON.stringify({
        candidate: ice.candidate,
        sdpMid: ice.sdpMid,
        sdpMLineIndex: ice.sdpMLineIndex
      })
      await this.signaling?.sendMessageToPeer(peerId, candidateMessage)
      hilog.debug(0x0000, TAG, "Sent pending ICE candidate")
    }
    this.pendingICECandidates = []
  }

  private async stopConnection(): Promise<void> {
    hilog.info(0x0000, TAG, 'stopConnection: Starting...')

    try {
      // 先发送 hangup 消息给远端 peer
      if (this.signaling && this.selectedPeerId !== -1) {
        try {
          await this.signaling.sendHangUp(this.selectedPeerId)
          hilog.info(0x0000, TAG, 'stopConnection: Hangup sent successfully')
        } catch (error) {
          hilog.error(0x0000, TAG, `stopConnection: Failed to send hangup: ${JSON.stringify(error)}`)
        }
        this.selectedPeerId = -1
      }

      // 断开信令连接
      if (this.signaling) {
        try {
          await this.signaling.destroy()
          this.signaling = undefined
          hilog.info(0x0000, TAG, 'stopConnection: Signaling stopped successfully')
        } catch (error) {
          hilog.error(0x0000, TAG, `stopConnection: Error stopping signaling: ${JSON.stringify(error)}`)
          this.signaling = undefined
        }
      }

      // 停止拉流
      if (this.puller) {
        try {
          await this.puller.stopPull()
          this.puller = undefined
          hilog.info(0x0000, TAG, 'stopConnection: Puller stopped successfully')
        } catch (error) {
          hilog.error(0x0000, TAG, `stopConnection: Error stopping puller: ${JSON.stringify(error)}`)
          this.puller = undefined
        }
      }

      this.status = 'Disconnected'
      this.remoteVideoPaused = false
      this.remoteAudioMuted = false
      this.pendingICECandidates = []

      hilog.info(0x0000, TAG, 'stopConnection: Completed, local preview preserved')
    } catch (error) {
      hilog.error(0x0000, TAG, `stopConnection: Unexpected error: ${JSON.stringify(error)}`)
    }
  }

  /**
   * 退出并清理所有资源
   */
  private async exitAndCleanup(): Promise<void> {
    hilog.info(0x0000, TAG, 'exitAndCleanup: Starting exit process...')

    // 1. 移除屏幕旋转监听器
    if (this.displayChangeCallback) {
      display.off("change", this.displayChangeCallback)
      this.displayChangeCallback = undefined
    }

    // 2. 完全清理所有资源（等待完成）
    await this.stopAll()

    // 3. 关闭屏幕常亮
    try {
      await this.keepScreenOn(false)
    } catch (error) {
      hilog.error(0x0000, TAG, `exitAndCleanup: Failed to turn off screen: ${JSON.stringify(error)}`)
    }

    hilog.info(0x0000, TAG, 'exitAndCleanup: All resources cleaned up, exiting...')

    // 4. 返回上一页
    router.back()
  }

  /**
   * 完全停止所有功能（包括预览）
   */
  private async stopAll(): Promise<void> {
    hilog.info(0x0000, TAG, 'stopAll: Starting full cleanup...')

    try {
      // 1. 先断开 peer 连接
      if (this.signaling && this.selectedPeerId !== -1) {
        try {
          await this.signaling.sendHangUp(this.selectedPeerId)
          hilog.info(0x0000, TAG, 'stopAll: Hangup sent successfully')
        } catch (error) {
          hilog.error(0x0000, TAG, `stopAll: Failed to send hangup: ${JSON.stringify(error)}`)
        }
        this.selectedPeerId = -1
      }

      // 2. 停止信令
      if (this.signaling) {
        try {
          await this.signaling.destroy()
          this.signaling = undefined
          hilog.info(0x0000, TAG, 'stopAll: Signaling destroyed successfully')
        } catch (error) {
          hilog.error(0x0000, TAG, `stopAll: Error destroying signaling: ${JSON.stringify(error)}`)
          this.signaling = undefined
        }
      }

      // 3. 停止拉流
      if (this.puller) {
        try {
          await this.puller.destroy()
          this.puller = undefined
          hilog.info(0x0000, TAG, 'stopAll: Puller destroyed successfully')
        } catch (error) {
          hilog.error(0x0000, TAG, `stopAll: Error destroying puller: ${JSON.stringify(error)}`)
          this.puller = undefined
        }
      }

      // 4. 停止推流和预览
      if (this.pusher) {
        try {
          if (this.pusher.isPreviewStarted()) {
            await this.pusher.stopPreview()
            hilog.info(0x0000, TAG, 'stopAll: Preview stopped')
          }

          await this.pusher.cleanup()
          this.pusher = undefined
          hilog.info(0x0000, TAG, 'stopAll: Pusher cleaned up successfully')
        } catch (error) {
          hilog.error(0x0000, TAG, `stopAll: Error cleaning up pusher: ${JSON.stringify(error)}`)
          this.pusher = undefined
        }
      }

      // 5. 重置所有状态
      this.status = 'Disconnected'
      this.previewStarted = false
      this.localVideoEnabled = true
      this.localAudioEnabled = true
      this.remoteVideoPaused = false
      this.remoteAudioMuted = false
      this.useEarphone = false
      this.pendingICECandidates = []

      hilog.info(0x0000, TAG, 'stopAll: Full cleanup completed')
    } catch (error) {
      hilog.error(0x0000, TAG, `stopAll: Unexpected error during cleanup: ${JSON.stringify(error)}`)
    }
  }

  public updatePeerList(): void {
    hilog.info(0x0000, TAG, '=== updatePeerList called ===')

    if (!this.signaling) {
      hilog.error(0x0000, TAG, 'signaling is null!')
      return
    }

    hilog.info(0x0000, TAG, 'Calling getPeers...')
    const peersFromSignaling = this.signaling.getPeers()

    hilog.info(0x0000, TAG, `Got ${peersFromSignaling.size} peers from signaling`)

    // 打印原始peer数据
    let peerCount = 0
    peersFromSignaling.forEach((name, id) => {
      hilog.info(0x0000, TAG, `  原始peer ${peerCount}: id=${id}, name=${name}`)
      peerCount++
    })

    // 转换为数组以触发UI更新
    const peerArray: Array<PeerInfo> = []
    const peerEntries: string[] = []

    peersFromSignaling.forEach((name, id) => {
      const peerInfo: PeerInfo = { id: id, name: name }
      peerArray.push(peerInfo)
      peerEntries.push(`${id}: ${name}`)
      hilog.info(0x0000, TAG, `✅ 添加到peerArray: ${id} - ${name}`)
    })

    hilog.info(0x0000, TAG, `设置peerArray，长度: ${peerArray.length}`)
    this.peerArray = peerArray
    hilog.info(0x0000, TAG, `✅ peerArray已更新，长度: ${this.peerArray.length}`)

    if (this.peerArray.length === 0) {
      this.peerList = 'No peers available - 请先在浏览器访问 http://localhost:8080/webrtc_client.html 并连接'
      hilog.warn(0x0000, TAG, 'No peers found!')
    } else {
      this.peerList = peerEntries.join('\n')
    }

    hilog.info(0x0000, TAG, `=== updatePeerList end ===`)
  }

  private async selectPeer(peerId: number): Promise<void> {
    if (!this.puller) {
      hilog.error(0x0000, TAG, 'Cannot select peer: Puller not initialized')
      return
    }

    if (!this.pusher) {
      hilog.error(0x0000, TAG, 'Cannot select peer: Pusher not initialized')
      return
    }

    if (!this.signaling) {
      hilog.error(0x0000, TAG, 'Cannot select peer: Signaling not initialized')
      return
    }

    this.selectedPeerId = peerId
    hilog.info(0x0000, TAG, `========== Selecting peer ${peerId} ==========`)

    // 再次确保本地轨道已添加（幂等操作，如果已添加会跳过）
    hilog.info(0x0000, TAG, 'Ensuring local tracks are in connection...')
    this.pusher.ensureLocalTracks()

    // 等待一小段时间确保轨道已添加
    await new Promise<void>(resolve => setTimeout(resolve, 200))

    // 创建 offer（主动发起连接）
    hilog.info(0x0000, TAG, 'Creating offer and connecting to peer...')
    const offer = await this.puller.createOffer()
    if (offer) {
      const offerMessage = JSON.stringify({ type: "offer", sdp: offer })
      await this.signaling.sendMessageToPeer(peerId, offerMessage)
      hilog.info(0x0000, TAG, `Offer sent to peer ${peerId}`)
    }

    this.status = `Connected to peer ${peerId}`
    hilog.info(0x0000, TAG, `========== Peer ${peerId} selected successfully ==========`)
  }

  private async disconnectFromPeer(): Promise<void> {
    if (!this.signaling) {
      return
    }

    if (this.selectedPeerId !== -1) {
      await this.signaling.sendHangUp(this.selectedPeerId)
    }
    this.selectedPeerId = -1
    this.status = 'Connected to server, no peer selected'
    hilog.info(0x0000, TAG, 'Disconnected from peer')
  }

  private async requestPermissions(): Promise<void> {
    try {
      await this.atManager.requestPermissionsFromUser(this.appContext, [
        'ohos.permission.CAMERA',
        'ohos.permission.MICROPHONE'
      ])
      this.permissionGranted = true
      this.initPusher()
      this.startPreviewIfPossible()
    } catch (error) {
      this.permissionGranted = false
      hilog.error(0x0000, TAG, `Permission request failed: ${JSON.stringify(error)}`)
    }
  }

  private onPreviewLoaded(): void {
    this.initPusher()
    this.startPreviewIfPossible()
  }

  /**
   * 初始化 Pusher（本地预览和推流）
   */
  private initPusher(): void {
    if (!this.permissionGranted || this.pusher) {
      hilog.info(0x0000, TAG, `initPusher skipped - permissionGranted: ${this.permissionGranted}, pusher exists: ${!!this.pusher}`)
      return
    }

    hilog.info(0x0000, TAG, 'Creating WebRTCPusher for local preview...')

    // 创建 Pusher 连接观察者
    const pusherObserver = new PusherConnectionObserver(this.pendingICECandidates)

    // 创建独立的 connection 用于 Pusher
    const connection = new WebRTCConnection(pusherObserver)

    const setting: WebRTCSetting = WebRTCSetting.Builder().build()
    this.pusher = new WebRTCPusher(connection, setting)
    hilog.info(0x0000, TAG, 'WebRTCPusher created successfully')
  }

  /**
   * 初始化 Puller（拉取远端流）
   */
  private initPuller(): void {
    if (this.puller) {
      hilog.info(0x0000, TAG, 'Puller already exists')
      return
    }

    hilog.info(0x0000, TAG, 'Creating WebRTCPuller for remote stream...')
    this.puller = new WebRTCPuller(this.mComponentController)

    // 监听 Puller 事件
    this.puller.on(WebRTCPullEvent.RemoteTrackReceived, (data: RemoteTrackEventData) => {
      if (data.type === 'ice-candidate') {
        // 发送 ICE candidate 给远端
        if (this.selectedPeerId !== -1) {
          const candidateMessage = JSON.stringify({
            candidate: data.candidate,
            sdpMid: data.sdpMid,
            sdpMLineIndex: data.sdpMLineIndex
          })
          this.signaling?.sendMessageToPeer(this.selectedPeerId, candidateMessage)
          hilog.debug(0x0000, TAG, 'Sent ICE candidate to peer')
        }
      }
    })

    this.puller.on(WebRTCPullEvent.Failed, (error: WebRTCError) => {
      this.status = `Failed: ${error.message}`
      hilog.error(0x0000, TAG, `Pull failed: ${JSON.stringify(error)}`)
    })

    // 初始化 Puller
    this.puller.initialize({})

    hilog.info(0x0000, TAG, 'WebRTCPuller created successfully')
  }

  /**
   * 发送消息给 peer
   */
  public async sendMessageToPeer(peerId: number, message: string): Promise<boolean> {
    if (this.signaling) {
      return await this.signaling.sendMessageToPeer(peerId, message)
    }
    return false
  }

  /**
   * 初始化信令
   */
  private initSignaling(): void {
    if (this.signaling) {
      hilog.info(0x0000, TAG, 'Signaling already exists')
      return
    }

    hilog.info(0x0000, TAG, 'Creating WebRTCHTTPSignaling...')
    this.signaling = new WebRTCHTTPSignaling()
    hilog.info(0x0000, TAG, 'WebRTCHTTPSignaling created successfully')
  }

  /**
   * 拉流失败处理
   */
  public pullFailed(error: WebRTCError): void {
    this.status = `Failed: ${error.message}`
    hilog.error(0x0000, TAG, `Pull failed: ${JSON.stringify(error)}`)
  }

  private startPreviewIfPossible(): void {
    hilog.info(0x0000, TAG, `startPreviewIfPossible called - pusher: ${!!this.pusher}, previewStarted: ${this.previewStarted}`)

    if (!this.pusher) {
      hilog.warn(0x0000, TAG, 'Pusher not available, cannot start preview')
      return
    }

    const surfaceId = this.previewController.getXComponentSurfaceId()
    hilog.info(0x0000, TAG, `Surface ID: ${surfaceId ? 'available' : 'not available'}`)

    if (!surfaceId) {
      hilog.warn(0x0000, TAG, 'Surface ID not ready, will retry when XComponent loads')
      return
    }

    hilog.info(0x0000, TAG, 'Starting preview...')
    this.pusher.startPreview(surfaceId)
    this.previewStarted = true
    hilog.info(0x0000, TAG, 'Preview started successfully')
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Text(this.message)
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .margin({ top: 20 })

        Text(`Status: ${this.status}`)
          .fontSize(16)
          .fontColor(this.status.includes('Failed') ? Color.Red : Color.Green)

        Column({ space: 8 }) {
          Text('Server Configuration:')
            .fontSize(18)
            .fontWeight(FontWeight.Medium)

          Row({ space: 8 }) {
            Text('URL:')
              .width(60)
            TextInput({ text: this.serverUrl })
              .width(200)
              .onChange((value: string) => {
                this.serverUrl = value
              })
          }

          Row({ space: 8 }) {
            Text('Port:')
              .width(60)
            TextInput({ text: this.serverPort })
              .width(200)
              .type(InputType.Number)
              .onChange((value: string) => {
                this.serverPort = value
              })
          }

          Row({ space: 8 }) {
            Text('Name:')
              .width(60)
            TextInput({ text: this.clientName })
              .width(200)
              .onChange((value: string) => {
                this.clientName = value
              })
          }
        }
        .padding(16)
        .backgroundColor(Color.Grey)
        .borderRadius(8)
        .width('100%')

        Row({ space: 16 }) {
          Button('Connect')
            .enabled(this.status === 'Disconnected' && this.permissionGranted)
            .onClick(() => {
              this.startConnection()
            })

          Button('Disconnect from Server')
            .enabled(this.signaling !== undefined)
            .onClick(() => {
              this.stopConnection()
            })

          Button('Exit')
            .backgroundColor(Color.Red)
            .onClick(() => {
              this.exitAndCleanup()
            })
        }

        if (!this.permissionGranted) {
          Text('请先授予相机和麦克风权限')
            .fontSize(14)
            .fontColor(Color.Red)
        }

        Column({ space: 8 }) {
          Text('调试信息:')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)

          Text(`状态: ${this.status}`)
            .fontSize(14)

          Text(`Peers数量: ${this.peerArray.length}`)
            .fontSize(14)

          if (this.signaling) {
            Text(`My Peer ID: ${this.signaling.getMyPeerId()}`)
              .fontSize(14)
          }

          Text(`Peer列表内容:`)
            .fontSize(14)

          Text(this.peerList)
            .fontSize(12)
            .width('100%')
            .height(60)
            .backgroundColor(Color.White)
            .borderRadius(8)
            .padding(8)
        }
        .padding(16)
        .backgroundColor(Color.Yellow)
        .borderRadius(8)
        .width('100%')

        // ==================== 本地预览区域（Pusher） ====================
        if (this.permissionGranted) {
          Column({ space: 8 }) {
            Text('Local Preview (Pusher):')
              .fontSize(18)
              .fontWeight(FontWeight.Medium)

            XComponent({
              id: 'webrtcPreview',
              type: XComponentType.SURFACE,
              controller: this.previewController
            })
              .renderFit(RenderFit.RESIZE_FILL)
              .onLoad(() => {
                this.onPreviewLoaded()
              })
              .width('100%')
              .aspectRatio(16 / 9)
              .backgroundColor(Color.Black)

            if (!this.previewStarted) {
              Text('本地预览初始化中，请等待画面出现后再开始连麦')
                .fontSize(13)
                .fontColor(Color.Red)
            }

            Row({ space: 8 }) {
              Button('Switch Camera')
                .onClick(() => {
                  this.pusher?.switchCamera()
                })

              Button(this.previewStarted ? 'Stop Preview' : 'Start Preview')
                .onClick(() => {
                  if (this.previewStarted) {
                    this.pusher?.stopPreview()
                    this.previewStarted = false
                  } else {
                    this.startPreviewIfPossible()
                  }
                })
            }

            Button(this.localVideoEnabled ? 'Pause Local Video' : 'Resume Local Video')
              .onClick(() => {
                if (this.localVideoEnabled) {
                  this.pusher?.pauseVideo()
                } else {
                  this.pusher?.resumeVideo()
                }
                this.localVideoEnabled = !this.localVideoEnabled
              })

            Button(this.localAudioEnabled ? 'Mute Local Audio' : 'Unmute Local Audio')
              .onClick(() => {
                if (this.localAudioEnabled) {
                  this.pusher?.muteAudio()
                } else {
                  this.pusher?.unmuteAudio()
                }
                this.localAudioEnabled = !this.localAudioEnabled
              })

            Button(this.useEarphone ? 'Use Speaker' : 'Use Earpiece')
              .onClick(() => {
                this.pusher?.changeAudioDevice(!this.useEarphone)
                this.useEarphone = !this.useEarphone
              })
          }
          .padding(16)
          .backgroundColor('#E8F5E9')
          .borderRadius(8)
          .width('100%')
        }

        // ==================== 远端视频区域（Puller） ====================
        if (this.permissionGranted) {
          Column({ space: 8 }) {
            Text('Remote Video (Puller):')
              .fontSize(18)
              .fontWeight(FontWeight.Medium)

            XComponent({
              id: 'webrtcPuller',
              type: XComponentType.TEXTURE,
              controller: this.mComponentController
            })
              .width('100%')
              .aspectRatio(16 / 9)
              .backgroundColor(Color.Black)

            Text(this.selectedPeerId !== -1 ? `正在接收 Peer ${this.selectedPeerId} 的视频` : '连接 Peer 后将在这里显示远端视频')
              .fontSize(13)
              .fontColor(Color.White)
              .backgroundColor(0x444444)
              .borderRadius(6)
              .padding(8)
              .width('100%')

            // 远端流控制
            if (this.selectedPeerId !== -1) {
              Row({ space: 8 }) {
                Button(this.remoteVideoPaused ? 'Resume Remote Video' : 'Pause Remote Video')
                  .onClick(() => {
                    if (this.remoteVideoPaused) {
                      this.puller?.resume()
                    } else {
                      this.puller?.pause()
                    }
                    this.remoteVideoPaused = !this.remoteVideoPaused
                  })

                Button(this.remoteAudioMuted ? 'Unmute Remote Audio' : 'Mute Remote Audio')
                  .onClick(() => {
                    if (this.remoteAudioMuted) {
                      this.puller?.unmute()
                    } else {
                      this.puller?.mute()
                    }
                    this.remoteAudioMuted = !this.remoteAudioMuted
                  })
              }
            }
          }
          .padding(16)
          .backgroundColor('#E3F2FD')
          .borderRadius(8)
          .width('100%')
        }

        // ==================== Peer 列表 ====================
        if (this.signaling && this.signaling.isConnected()) {
          Column({ space: 8 }) {
            Text('Available Peers:')
              .fontSize(18)
              .fontWeight(FontWeight.Medium)

            Text(this.peerList)
              .fontSize(14)
              .width('100%')
              .height(100)
              .backgroundColor(Color.White)
              .borderRadius(8)
              .padding(8)

            if (this.peerArray.length > 0) {
              Column({ space: 8 }) {
                ForEach(this.peerArray, (peer: PeerInfo) => {
                  Button(`Connect to ${peer.name} (${peer.id})`)
                    .enabled(this.selectedPeerId === -1 && this.previewStarted)
                    .onClick(() => {
                      this.selectPeer(peer.id)
                    })
                })
              }
            }

            if (this.selectedPeerId !== -1) {
              Button('Disconnect from Peer')
                .onClick(() => {
                  this.disconnectFromPeer()
                })
            }
          }
          .padding(16)
          .backgroundColor(Color.Grey)
          .borderRadius(8)
          .width('100%')
        }

        Blank()
      }
      .width('100%')
      .padding(16)
    }
    .scrollBar(BarState.Auto)
    .width('100%')
    .height('100%')
  }
}
