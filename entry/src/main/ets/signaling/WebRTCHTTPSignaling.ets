import { http } from '@kit.NetworkKit'
import { webrtclog } from '@sdnetwork/ohrtc'
import { WebRTCError } from '@sdnetwork/ohrtc'

const TAG = "WebRTCHTTPSignaling"

export interface WebRTCSignalingEvents {
  onSignedIn(): void
  onPeerConnected(id: number, name: string): void
  onPeerDisconnected(id: number): void
  onMessageFromPeer(peerId: number, message: string): void
  onServerConnectionFailure(): void
  onDisconnected(): void
}

export enum WebRTCSignalingState {
  NOT_CONNECTED,
  CONNECTING,
  SIGNING_IN,
  CONNECTED,
  SIGNING_OUT,
  DISCONNECTED
}

export class WebRTCHTTPSignaling {
  private serverUrl: string = ""
  private serverPort: number = 8888
  private clientName: string = ""
  private myPeerId: number = -1
  private state: WebRTCSignalingState = WebRTCSignalingState.NOT_CONNECTED
  private events?: WebRTCSignalingEvents
  private httpRequest?: http.HttpRequest
  private isWaiting: boolean = false
  private peers: Map<number, string> = new Map()

  constructor() {
    this.httpRequest = http.createHttp()
  }

  public connect(serverUrl: string, port: number, clientName: string, events: WebRTCSignalingEvents): void {
    this.serverUrl = serverUrl
    this.serverPort = port
    this.clientName = clientName

    this.events = events
    this.state = WebRTCSignalingState.CONNECTING

    this.signIn()
  }

  private async signIn(): Promise<void> {
    try {
      const url = `http://${this.serverUrl}:${this.serverPort}/sign_in?${this.clientName}`
      webrtclog.debug(TAG, `Signing in to: ${url}`)

      const response = await this.httpRequest!.request(url, {
        method: http.RequestMethod.GET,
        readTimeout: 10000,
        connectTimeout: 10000
      })

      webrtclog.debug(TAG, `Sign in response code: ${response.responseCode}`)
      webrtclog.debug(TAG, `Sign in response type: ${typeof response.result}`)
      webrtclog.debug(TAG, `Sign in response result type: ${response.resultType}`)

      if (response.responseCode === 200) {
        let responseText = ""
        let peerId = -1

        // 鸿蒙HTTP库可能将response.headers作为对象返回
        if (typeof response.result === 'string') {
          responseText = response.result
          webrtclog.debug(TAG, `Using response.result as string`)
        } else if (response.result instanceof ArrayBuffer) {
          // 鸿蒙环境：将 ArrayBuffer 转换为字符串
          const uint8Array = new Uint8Array(response.result)
          let str = ""
          for (let i = 0; i < uint8Array.length; i++) {
            str += String.fromCharCode(uint8Array[i])
          }
          responseText = str
          webrtclog.debug(TAG, `Converted ArrayBuffer to string, length: ${responseText.length}`)
        } else {
          responseText = JSON.stringify(response.result)
          webrtclog.debug(TAG, `Using JSON.stringify`)
        }

        // 尝试从response.header获取Pragma（如果存在）
        if (response.header && typeof response.header === 'object') {
          webrtclog.debug(TAG, `Response header: ${JSON.stringify(response.header)}`)
          const headerObj: Record<string, Object> = response.header as Record<string, Object>
          const pragma = headerObj['Pragma'] || headerObj['pragma']
          if (pragma) {
            peerId = parseInt(pragma as string)
            webrtclog.debug(TAG, `✅ Found Pragma from header: ${peerId}`)
          }
        }

        // 如果还没有peerId，尝试从response字符串中解析
        if (peerId === -1) {
          const peerIdMatch = responseText.match(/Pragma: (\d+)/)
          if (peerIdMatch) {
            peerId = parseInt(peerIdMatch[1])
            webrtclog.debug(TAG, `✅ Found Pragma from body: ${peerId}`)
          }
        }

        // 解析peers - 响应体可能直接就是peer列表
        webrtclog.debug(TAG, `Parsing peers from response body...`)

        // 设置peer ID (必须在parsePeerList之前设置，否则无法正确过滤自己)
        if (peerId !== -1) {
          this.myPeerId = peerId
          webrtclog.debug(TAG, `✅ My peer ID: ${this.myPeerId}`)
        }

        this.parsePeerList(responseText)

        this.state = WebRTCSignalingState.CONNECTED
        this.events?.onSignedIn()

        // Start waiting for messages
        this.startWaiting()
      } else {
        webrtclog.error(TAG, `Sign in failed with status: ${response.responseCode}`)
        this.events?.onServerConnectionFailure()
        this.state = WebRTCSignalingState.DISCONNECTED
      }
    } catch (error) {
      webrtclog.error(TAG, `Sign in error: ${JSON.stringify(error)}`)
      this.events?.onServerConnectionFailure()
        this.state = WebRTCSignalingState.DISCONNECTED
    }
  }

  private async handleSignInResponse(response: string): Promise<void> {
    webrtclog.debug(TAG, `=== Sign in Response Start ===`)
    webrtclog.debug(TAG, `Full response length: ${response.length}`)
    webrtclog.debug(TAG, `Full response: ${response.substring(0, 500)}`)

    // Parse peer ID from Pragma header
    const peerIdMatch = response.match(/Pragma: (\d+)/)
    if (peerIdMatch) {
      this.myPeerId = parseInt(peerIdMatch[1])
      webrtclog.debug(TAG, `✅ My peer ID: ${this.myPeerId}`)
    } else {
      webrtclog.error(TAG, `❌ No Pragma header found in response`)
    }

    // Parse existing peers from response body
    const bodyEndIndex = response.indexOf('\r\n\r\n')
    webrtclog.debug(TAG, `Body end index: ${bodyEndIndex}`)

    if (bodyEndIndex !== -1) {
      const body = response.substring(bodyEndIndex + 4)
      webrtclog.debug(TAG, `Response body: "${body}"`)
      webrtclog.debug(TAG, `Body length: ${body.length}`)
      this.parsePeerList(body)
    } else {
      webrtclog.error(TAG, `❌ No body found in response (no \\r\\n\\r\\n)`)
    }

    webrtclog.debug(TAG, `Current peers count: ${this.peers.size}`)

    this.state = WebRTCSignalingState.CONNECTED
    this.events?.onSignedIn()

    // Start waiting for messages
    this.startWaiting()

    webrtclog.debug(TAG, `=== Sign in Response End ===`)
  }

  private parsePeerList(peerList: string): void {
    webrtclog.debug(TAG, `=== parsePeerList Start ===`)
    webrtclog.debug(TAG, `Peer list string: "${peerList}"`)
    webrtclog.debug(TAG, `Peer list length: ${peerList.length}`)

    const lines = peerList.split('\n')
    webrtclog.debug(TAG, `Lines count: ${lines.length}`)

    let peerCount = 0
    for (const line of lines) {
      if (line.trim()) {
        webrtclog.debug(TAG, `Processing line: "${line}"`)
        const parts = line.split(',')
        if (parts.length >= 2) {
          const name = parts[0]
          const id = parseInt(parts[1])
          const connected = parts.length >= 3 ? parts[2] === '1' : true

          webrtclog.debug(TAG, `Parsed: name=${name}, id=${id}, connected=${connected}`)

          if (id !== this.myPeerId && connected) {
            this.peers.set(id, name)
            this.events?.onPeerConnected(id, name)
            peerCount++
            webrtclog.debug(TAG, `✅ Added peer: ${name} (ID: ${id})`)
          } else if (id === this.myPeerId) {
            webrtclog.debug(TAG, `⊗ Skipped myself (ID: ${id})`)
          }
        }
      }
    }

    webrtclog.debug(TAG, `Total peers added: ${peerCount}`)
    webrtclog.debug(TAG, `=== parsePeerList End ===`)
  }

  private async startWaiting(): Promise<void> {
    if (this.state !== WebRTCSignalingState.CONNECTED || this.isWaiting) {
      return
    }

    this.isWaiting = true

    try {
      while (this.state === WebRTCSignalingState.CONNECTED) {
        await this.waitForMessages()
      }
    } catch (error) {
      webrtclog.error(TAG, `Wait error: ${JSON.stringify(error)}`)
    } finally {
      this.isWaiting = false
    }
  }

  private async waitForMessages(): Promise<void> {
    const url = `http://${this.serverUrl}:${this.serverPort}/wait?peer_id=${this.myPeerId}`
    webrtclog.debug(TAG, `Waiting for messages...`)

    try {
      const response = await this.httpRequest!.request(url, {
        method: http.RequestMethod.GET,
        readTimeout: 60000, // Long polling
        connectTimeout: 10000
      })

      if (response.responseCode === 200) {
        // 处理响应类型
        let responseText = ""
        if (typeof response.result === 'string') {
          responseText = response.result
        } else if (response.result instanceof ArrayBuffer) {
          // 鸿蒙环境：将 ArrayBuffer 转换为字符串
          const uint8Array = new Uint8Array(response.result)
          let str = ""
          for (let i = 0; i < uint8Array.length; i++) {
            str += String.fromCharCode(uint8Array[i])
          }
          responseText = str
        } else {
          responseText = JSON.stringify(response.result)
        }

        webrtclog.debug(TAG, `Wait response received, type: ${typeof response.result}, length: ${responseText.length}`)

        // 检查Content-Length是否匹配
        if (response.header && typeof response.header === 'object') {
          const headerObj: Record<string, Object> = response.header as Record<string, Object>
          const contentLength = headerObj['Content-Length'] || headerObj['content-length']
          if (contentLength) {
            const expectedLength = parseInt(contentLength as string)
            webrtclog.debug(TAG, `Content-Length: ${expectedLength}, 实际接收: ${responseText.length}`)
            if (responseText.length !== expectedLength) {
              webrtclog.error(TAG, `⚠️  响应长度不匹配！可能被截断`)
            }
          }
        }

        // 从response.header获取Pragma
        let peerId = -1
        if (response.header && typeof response.header === 'object') {
          webrtclog.debug(TAG, `Response header: ${JSON.stringify(response.header)}`)
          const headerObj: Record<string, Object> = response.header as Record<string, Object>
          const pragma = headerObj['Pragma'] || headerObj['pragma']
          if (pragma) {
            peerId = parseInt(pragma as string)
            webrtclog.debug(TAG, `✅ Pragma header: ${peerId}`)
          }
        }

        await this.handleWaitResponse(responseText, peerId)
      } else {
        webrtclog.error(TAG, `Wait failed with status: ${response.responseCode}`)
      }
    } catch (error) {
      webrtclog.error(TAG, `Wait request error: ${JSON.stringify(error)}`)
      // Retry after a short delay
      await new Promise<void>((resolve: Function) => setTimeout(resolve, 2000))
    }
  }

  private async handleWaitResponse(responseBody: string, peerId: number): Promise<void> {
    if (peerId === -1) {
      webrtclog.error(TAG, `No Pragma header in wait response`)
      return
    }

    webrtclog.debug(TAG, `handleWaitResponse: peerId=${peerId}, myPeerId=${this.myPeerId}, bodyLength=${responseBody.length}`)

    // responseBody直接就是消息内容或peer列表
    if (peerId === this.myPeerId) {
      // Notification about peer connection state change
      webrtclog.debug(TAG, `Peer list update received, parsing...`)
      this.parsePeerList(responseBody)
    } else {
      // Message from another peer
      webrtclog.debug(TAG, `📨 Message from peer ${peerId}: ${responseBody.substring(0, 100)}...`)
      this.events?.onMessageFromPeer(peerId, responseBody)
    }
  }

  public async sendMessageToPeer(peerId: number, message: string): Promise<boolean> {
    if (this.state !== WebRTCSignalingState.CONNECTED) {
      return false
    }

    try {
      const url = `http://${this.serverUrl}:${this.serverPort}/message?peer_id=${this.myPeerId}&to=${peerId}`

      const response = await this.httpRequest!.request(url, {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'text/plain',
          'Content-Length': message.length.toString()
        },
        extraData: message,
        readTimeout: 10000,
        connectTimeout: 10000
      })

      return response.responseCode === 200
    } catch (error) {
      webrtclog.error(TAG, `Send message error: ${JSON.stringify(error)}`)
      return false
    }
  }

  public async sendHangUp(peerId: number): Promise<boolean> {
    return this.sendMessageToPeer(peerId, "BYE")
  }

  public getPeers(): Map<number, string> {
    webrtclog.debug(TAG, `getPeers called, returning ${this.peers.size} peers`)
    this.peers.forEach((name: string, id: number) => {
      webrtclog.debug(TAG, `  - Peer ${id}: ${name}`)
    })
    return new Map(this.peers)  // Return a copy
  }

  public getMyPeerId(): number {
    return this.myPeerId
  }

  public isConnected(): boolean {
    return this.state === WebRTCSignalingState.CONNECTED
  }

  public async signOut(): Promise<void> {
    if (this.state === WebRTCSignalingState.NOT_CONNECTED ||
        this.state === WebRTCSignalingState.SIGNING_OUT ||
        this.state === WebRTCSignalingState.DISCONNECTED) {
      return
    }

    this.state = WebRTCSignalingState.SIGNING_OUT

    if (this.myPeerId !== -1) {
      try {
        const url = `http://${this.serverUrl}:${this.serverPort}/sign_out?peer_id=${this.myPeerId}`
        await this.httpRequest!.request(url, {
          method: http.RequestMethod.GET,
          readTimeout: 10000,
          connectTimeout: 10000
        })
      } catch (error) {
        webrtclog.error(TAG, `Sign out error: ${JSON.stringify(error)}`)
      }
    }

    this.disconnect()
  }

  public disconnect(): void {
    this.state = WebRTCSignalingState.DISCONNECTED
    this.myPeerId = -1
    this.peers.clear()
    this.events?.onDisconnected()
  }

  public async destroy(): Promise<void> {
    await this.signOut()

    if (this.httpRequest) {
      try {
        this.httpRequest.destroy()
      } catch (error) {
        webrtclog.error(TAG, `Destroy error: ${JSON.stringify(error)}`)
      }
      this.httpRequest = undefined
    }
  }
}
