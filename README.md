# OHRTC - HarmonyOS WebRTC SDK

[![License](https://img.shields.io/badge/license-Apache%202.0-blue.svg)](LICENSE)
[![HarmonyOS](https://img.shields.io/badge/HarmonyOS-4.1.0%2B-orange.svg)](https://developer.harmonyos.com/)
[![Status](https://img.shields.io/badge/status-trial%20version-orange.svg)](https://sdnetwork.com)
[**中文文档**](README.md) | [**English**](README_EN.md)

## ⚠️ 重要声明

**本版本为试用版本，仅供学习、测试和评估使用。**

- 📁 **项目限制** - 不得用于生产环境

**如需获取支持，请联系：**

📧 **Email:** [sdmobilestudio@outlook.com](mailto:sdmobilestudio@outlook.com)

**请在邮件中注明：**
- 公司名称
- 项目名称和简介
- 预计使用规模（设备数量）
- 应用场景说明

---

## 📋 项目简介

**OHRTC** 是一个专为 HarmonyOS 平台设计的 WebRTC SDK，提供了完整的音视频通话能力。本项目基于原生 WebRTC 库开发，支持鸿蒙系统与浏览器、以及其他鸿蒙设备之间进行实时音视频通信。

### 核心特性

- ✅ **双向音视频通话** - 支持发送和接收音视频流
- ✅ **推拉分离架构** - `WebRTCPusher` 和 `WebRTCPuller` 独立管理
- ✅ **本地预览** - 支持摄像头本地预览，无需连接即可使用
- ✅ **跨平台互通** - 与浏览器、Android、iOS、Web等标准 WebRTC 客户端互通
- ✅ **灵活控制** - 支持暂停/恢复视频、静音/取消静音音频
- ✅ **设备管理** - 支持前后摄像头切换、听筒/扬声器切换
- ✅ **屏幕旋转** - 自动适配横竖屏切换，保持画面方向正确
- ✅ **自定义分辨率** - 支持任意分辨率和帧率配置，满足不同场景需求

### 应用场景

- 📱 **在线教育** - 一对一在线辅导、小班课
- 🎮 **游戏语音** - 实时语音通话、游戏组队
- 💼 **远程会议** - 视频会议、远程协作
- 👥 **社交直播** - 视频聊天、连麦互动
- 🏥 **远程医疗** - 在线问诊、远程诊断

---

## 🚀 快速开始

### 环境要求

- **DevEco Studio**: 4.1.0 及以上版本
- **HarmonyOS API**: 11 及以上
- **设备**: HarmonyOS 4.1 及以上系统的真机或模拟器
- **浏览器**: Chrome 80+ / Firefox 80+ / Safari 14+
- **操作系统**: macOS / Linux / Windows

### 编译信令服务器

```bash
# 进入 server 目录
cd server

# 编译服务器
bash build_threaded_server.sh

# 运行服务器
./threaded_server
```

服务器将在 `http://0.0.0.0:8888` 启动。

### 运行鸿蒙应用

#### 1. 克隆项目
```bash
git clone <repository-url>
cd webrtc_harmonyos
```

#### 2. 使用 DevEco Studio 打开项目
- 打开 DevEco Studio
- 选择 `File → Open`
- 选择项目根目录

#### 3. 运行应用
- 点击工具栏的 ▶️ 运行按钮
- 或使用快捷键：`Shift + F10` (Mac: `Control + R`)

### 连麦步骤

#### 浏览器端

1. **访问客户端页面**
   ```
   http://127.0.0.1:8888/webrtc_client.html
   ```

2. **连接信令服务器**
   - 输入服务器地址：`127.0.0.1`
   - 输入端口：`8888`
   - 输入客户端名称：`Browser_Client`
   - 点击 "Sign in" 按钮

3. **等待鸿蒙端连接**

#### 鸿蒙端

1. **授予权限**
   - 首次运行会请求相机和麦克风权限
   - 点击 "允许" 授予权限

2. **查看本地预览**
   - 权限授予后会自动显示本地预览
   - 确认能看到摄像头画面

3. **连接服务器**
   - 输入服务器地址：`192.168.x.x`（或局域网IP）
   - 输入端口：`8888`
   - 客户端名称会自动生成（如 `HarmonyOS_1234567890`）
   - 点击 "Connect" 按钮

4. **选择 Peer**
   - 在 "Available Peers" 列表中会显示浏览器端
   - 点击 "Connect to Browser_Client (0)" 连接浏览器

5. **开始连麦**
   - 连接成功后：
     - 上方显示远端（浏览器）画面
     - 下方显示本地（鸿蒙）预览

#### 控制功能

**鸿蒙端控制：**
- 📷 **Switch Camera** - 切换前后摄像头
- 🎬 **Pause/Resume Local Video** - 暂停/恢复本地视频
- 🎤 **Mute/Unmute Local Audio** - 静音/取消静音本地音频
- 🔊 **Use Speaker/Earpiece** - 切换扬声器/听筒
- ⏸️ **Pause/Resume Remote Video** - 暂停/恢复远端视频
- 🔇 **Mute/Unmute Remote Audio** - 静音/取消静音远端音频

**浏览器端控制：**
- 🎥 **Enable/Disable Camera** - 开启/关闭摄像头
- 🎤 **Enable/Disable Mic** - 开启/关闭麦克风
- 📞 **Hangup** - 挂断通话

---

## 📦 API 文档

### WebRTCPusher

```typescript
import { WebRTCPusher } from '@sdnetwork/ohrtc'

// 创建 Pusher
const connection = new WebRTCConnection({...})
const setting = WebRTCSetting.Builder()
  .setWidth(1280)
  .setHeight(720)
  .setFps(30)
  .build()

const pusher = new WebRTCPusher(connection, setting)

// 启动本地预览
pusher.startPreview(surfaceId)

// 暂停视频
pusher.pauseVideo()

// 恢复视频
pusher.resumeVideo()

// 静音音频
pusher.muteAudio()

// 取消静音
pusher.unmuteAudio()

// 切换摄像头
pusher.switchCamera()

// 切换音频设备
pusher.changeAudioDevice(true) // true=听筒, false=扬声器

// 停止预览
await pusher.stopPreview()

// 清理资源
await pusher.cleanup()
```

### WebRTCPuller

```typescript
import { WebRTCPuller, WebRTCPullerConfig } from '@sdnetwork/ohrtc'

// 创建 Puller
const puller = new WebRTCPuller(componentController)

// 配置连接参数
const config: WebRTCPullerConfig = {
  serverUrl: '192.168.x.x',
  serverPort: 8888,
  clientName: 'HarmonyOS_Client'
}

// 开始连接
await puller.startPull(config)

// 选择 Peer
await puller.selectPeer(peerId)

// 断开 Peer
await puller.selectPeer(-1)

// 暂停远端视频
puller.pause()

// 恢复远端视频
puller.resume()

// 静音远端音频
puller.mute()

// 取消静音
puller.unmute()

// 停止拉流
await puller.stopPull()

// 销毁实例
await puller.destroy()
```

### 事件监听

```typescript
// 监听连接事件
puller.on(WebRTCPullEvent.Start, () => {
  console.log('Connected to server')
})

puller.on(WebRTCPullEvent.PeerListUpdated, () => {
  const peers = puller.getPeers()
  console.log('Peers:', peers)
})

puller.on(WebRTCPullEvent.Disconnected, () => {
  console.log('Disconnected from server')
})

puller.on(WebRTCPullEvent.Failed, (error: WebRTCError) => {
  console.error('Connection failed:', error.message)
})
```

---

## 🔧 配置说明

### WebRTCSetting

```typescript
const setting = WebRTCSetting.Builder()
  .setWidth(1280)           // 视频宽度
  .setHeight(720)           // 视频高度
  .setFps(30)               // 帧率
  .build()
```

### WebRTCPullerConfig

```typescript
const config: WebRTCPullerConfig = {
  serverUrl: '192.168.x.x',     // 信令服务器地址
  serverPort: 8888,                 // 信令服务器端口
  clientName: 'HarmonyOS_Client',   // 客户端名称
  targetPeerId: 0,                  // 目标 Peer ID（可选）
  setting: setting                  // WebRTC 设置（可选）
}
```

---

## 🎨 自定义分辨率配置

OHRTC SDK 支持完全自定义的视频分辨率和帧率配置，可以根据网络状况和设备性能灵活调整。

### 配置方法

```typescript
import { WebRTCSetting } from '@sdnetwork/ohrtc'

// 创建自定义配置
const setting = WebRTCSetting.Builder()
  .setWidth(1920)           // 视频宽度
  .setHeight(1080)          // 视频高度
  .setFps(30)               // 帧率（每秒帧数）
  .build()

// 应用到 Pusher
const pusher = new WebRTCPusher(connection, setting)
```


### 动态调整策略

```typescript
// 根据网络类型自动选择
function getOptimalSetting(networkType: string): WebRTCSetting {
  if (networkType === 'wifi') {
    return WebRTCSetting.Builder().setWidth(1920).setHeight(1080).setFps(30).build()
  } else if (networkType === '4g') {
    return WebRTCSetting.Builder().setWidth(1280).setHeight(720).setFps(30).build()
  } else {
    return WebRTCSetting.Builder().setWidth(640).setHeight(480).setFps(15).build()
  }
}
```

### 性能建议

| 分辨率 | 帧率 | 适用场景 | 带宽需求 | CPU占用 |
|--------|------|----------|----------|---------|
| 1920x1080 | 30fps | WiFi、高性能设备 | 2-4 Mbps | 高 |
| 1280x720 | 30fps | 4G、主流场景 | 1-2 Mbps | 中 |
| 1280x720 | 15fps | 弱网、节省流量 | 0.5-1 Mbps | 中低 |
| 640x480 | 30fps | 弱网 | 0.8-1.5 Mbps | 低 |
| 640x480 | 15fps | 极弱网 | 0.5-0.8 Mbps | 极低 |

### 分辨率与屏幕旋转的关系

**重要提示：** 分辨率的宽高应该与当前屏幕方向匹配。

```typescript
// 竖屏模式
const portrait = WebRTCSetting.Builder()
  .setWidth(720)
  .setHeight(1280)   // 高度 > 宽度
  .setFps(30)
  .build()

// 横屏模式
const landscape = WebRTCSetting.Builder()
  .setWidth(1920)      // 宽度 > 高度
  .setHeight(1080)
  .setFps(30)
  .build()
```

SDK 会根据设备方向自动调整采集方向，确保远端看到的画面方向正确。

### 🔄 支持横竖屏自动旋转

OHRTC SDK 提供了完善的屏幕旋转支持，当设备方向改变时，视频流会自动调整以保持正确的画面方向。

**实现原理：**

```typescript
// 在 WebRTCConnectPage 中监听屏幕方向变化
display.on("change", this.displayChangeCallback)

// 屏幕旋转时更新采集方向
displayChangeCallback = () => {
  const rotation = display.getDefaultDisplaySync().rotation
  this.pusher?.displayRotationChanged(rotation)
}
```

**支持的旋转角度：**
- `0` - 竖屏（Portrait，正常竖屏）
- `1` - 横屏（Landscape，顺时针90度）
- `2` - 倒置（Reverse Portrait，180度）
- `3` - 横屏（Landscape，逆时针90度）

**使用方式：**
- ✅ **自动适配** - 应用会自动监听系统方向变化并调整
- ✅ **手动切换** - 用户旋转设备时视频自动适配
- ✅ **远端同步** - 远端会收到正确方向的视频流

**应用场景：**
- 📱 **教育直播** - 老师可以横屏/竖屏自由切换
- 🎮 **游戏直播** - 根据游戏画面方向自动调整
- 📺 **视频会议** - 支持手机、平板不同方向的接入

---

## 🏗️ 项目架构

### 模块结构

```
webrtc_harmonyos/
├── ohrtc/                    # WebRTC SDK 模块（HAR 包）
│   ├── src/main/ets/ohrtc/   # SDK 源码
│   │   ├── WebRTCPusher.ets          # 推流管理（本地音视频）
│   │   ├── WebRTCPuller.ets          # 拉流管理（远端音视频）
│   │   ├── WebRTCConnection.ts        # WebRTC 连接管理
│   │   ├── WebRTCHTTPSignaling.ts     # HTTP 信令通道
│   │   ├── WebRTCComponentController.ets # 视频组件控制器
│   │   ├── WebRTCAudioManager.ts      # 音频设备管理
│   │   ├── WebRTCSetting.ts           # 配置管理
│   │   └── ...
│   ├── src/main/cpp/         # Native C++ 实现
│   └── Index.ets              # SDK 导出接口
│
├── entry/                    # 应用模块（示例应用）
│   └── src/main/ets/pages/
│       └── WebRTCConnectPage.ets      # 连麦页面
│
└── server/                   # 信令服务器
    ├── threaded_server.cpp    # 多线程信令服务器
    ├── build_threaded_server.sh  # 编译脚本
    └── webrtc_client.html    # 浏览器客户端页面
```

### 架构设计

```
┌─────────────────────────────────────────────────────────┐
│                   WebRTCConnectPage                      │
│                  (应用层 - 协调管理)                       │
└─────────────────────┬───────────────────────────────────┘
                      │
        ┌─────────────┴─────────────┐
        │                           │
┌───────▼────────┐          ┌──────▼────────┐
│ WebRTCPusher   │          │ WebRTCPuller  │
│  (推流模块)     │          │  (拉流模块)     │
├────────────────┤          ├───────────────┤
│ • 摄像头采集    │          │ • 信令连接     │
│ • 本地预览      │          │ • SDP协商      │
│ • 视频编码      │◄────┐    │ • ICE处理      │
│ • 音频编码      │     │    │ • 远端流渲染   │
│ • 推送控制      │     │    │ • 拉流控制     │
└────────────────┘     │    └───────────────┘
                       │
                       │
                ┌──────▼─────────────────┐
                │  WebRTCConnection      │
                │  (WebRTC 连接管理)      │
                │  • PeerConnection      │
                │  • 轨道管理            │
                │  • 编解码器            │
                └────────────────────────┘
                       │
                       │
        ┌──────────────▼──────────────┐
        │    Native WebRTC Library     │
        │    (libohrtc.so)             │
        └──────────────────────────────┘
```

---

## 🔄 工作流程

### 1. 初始化流程

```
应用启动
    ↓
请求相机/麦克风权限
    ↓
创建 WebRTCPusher（本地预览）
    ↓
启动本地预览（用户可看到自己）
    ↓
【用户可选择】点击 "Connect" 连接服务器
    ↓
创建 WebRTCPuller
    ↓
Pusher 和 Puller 共享 WebRTCConnection
    ↓
Pusher 添加本地音视频轨道到连接
    ↓
连接信令服务器成功
```

### 2. 连麦流程

```
鸿蒙端                          浏览器端
    │                              │
    │  1. 启动应用，本地预览         │
    │                              │
    │  2. 连接信令服务器            │◄────┐
    │                              │    │
    │  3. 显示 Peer 列表            │    │  3. 访问 http://127.0.0.1:8888/webrtc_client.html
    │                              │    │  4. 连接信令服务器
    │                              │    │
    │  5. 用户选择 Peer             │    │
    │  6. ensureLocalTracks()       │    │
    │  7. createOffer()             │    │
    │  8. 发送 offer ──────────────►│    │
    │                              │    │  5. 收到 offer
    │                              │    │  6. setRemoteDescription(offer)
    │                              │    │  7. 创建 answer
    │◄───── 9. 收到 answer          │    │  8. 发送 answer ───────►│
    │ 10. setRemoteDescription()    │    │
    │  11. ICE 候选交换              │    │
    │◄────► 12. ICE candidate        │    │
    │  13. WebRTC 连接建立           │    │
    │                              │    │
    │  14. 开始双向音视频通信 ───────►│    │
    │◄───── 15. 双向音视频通信        │    │
    │                              │
```

### 3. 模块职责

#### WebRTCPusher（推流模块）
- 📹 **视频采集** - 通过 `VideoCapture` 采集摄像头画面
- 🔊 **音频采集** - 通过 `AudioCapturer` 采集麦克风声音
- 🎬 **本地预览** - 在 XComponent 组件中显示本地画面
- 📤 **轨道管理** - 将本地音视频轨道添加到 WebRTC 连接
- 🎛️ **控制功能** - 暂停/恢复视频、静音/取消静音、切换摄像头

#### WebRTCPuller（拉流模块）
- 🌐 **信令连接** - 连接到信令服务器
- 🤝 **Peer 管理** - 发现和列出可用的 Peer
- 📥 **接收流** - 接收远端的音视频流
- 🖼️ **远端渲染** - 在 XComponent 中显示远端画面
- 🔀 **流控制** - 暂停/恢复远端视频、静音远端音频

---

## 🌐 跨平台互通

### 支持的平台

OHRTC SDK 基于标准 WebRTC 协议实现，可与所有支持 WebRTC 的平台进行互通：

#### 📱 移动端平台

| 平台 | 支持情况 | 说明 |
|------|---------|------|
| **HarmonyOS** | ✅ 完全支持 | 本项目，完整功能 |
| **Android** | ✅ 完全支持 | Android 5.0+ (API 21+)，使用标准 WebRTC API |
| **iOS** | ✅ 完全支持 | iOS 12+，使用标准 WebRTC API |
| **iPadOS** | ✅ 完全支持 | 与iOS相同 |

#### 💻 桌面端平台

| 平台 | 支持情况 | 说明 |
|------|---------|------|
| **Chrome** | ✅ 完全支持 | Chrome 80+，推荐使用最新版本 |
| **Firefox** | ✅ 完全支持 | Firefox 80+ |
| **Safari** | ✅ 完全支持 | Safari 14+ (macOS & iOS) |
| **Edge** | ✅ 完全支持 | Edge 80+ (基于Chromium) |

#### 🖥️ 其他WebRTC应用

| 应用类型 | 支持情况 | 说明 |
|---------|---------|------|
| **React Native** | ✅ 支持 | 使用 react-native-webrtc 库 |
| **Flutter** | ✅ 支持 | 使用 flutter_webrtc 库 |
| **Electron** | ✅ 支持 | 内置 Chromium 内核 |
| **Angular/Vue** | ✅ 支持 | 使用标准 WebRTC.js API |

### 跨平台通信架构

```
┌─────────────┐
│ HarmonyOS   │ ←→ HTTP Signaling ←→┌─────────────┐
│  (OHRTC)    │                        │   Chrome    │
└─────────────┘                        └─────────────┘
      ↕                                      ↕
      └──────────┐                   ┌─────────────┐
                 │                   │  Firefox    │
          ┌────▼─────┐              └─────────────┘
          │  Server  │                      ↕
          │  (Thread) │              ┌─────────────┐
          └────▲─────┘              │    Android   │
               │                   └─────────────┘
               └──────────┐                   ↕
                          │            ┌─────────────┐
                   ┌──────▼─────┐    │    iOS      │
                   │  Signaling │    └─────────────┘
                   │    Server  │           ↕
                   └────────────┘    ┌─────────────┐
                                     │   iPadOS    │
                                     └─────────────┘
```

### 连麦示例

#### 1️⃣ HarmonyOS ↔ Chrome 浏览器

**适用场景：** Web端客服、在线教育、视频面试

**操作步骤：**
1. Chrome 访问 `http://server-ip:8888/webrtc_client.html`
2. HarmonyOS 连接服务器并选择 Chrome
3. 开始双向音视频通话

#### 4️⃣ 多端混合通话

**支持多人多方通话：**
```
   Chrome + HarmonyOS + Android + iOS
```

**适用场景：** 多人视频会议、在线教育群聊、社交群组

### 互通性保证

#### 协议兼容性

| 协议/标准 | 支持情况 |
|----------|---------|
| **WebRTC** | ✅ 标准实现 |
| **SDP Offer/Answer** | ✅ 完全兼容 |
| **ICE** | ✅ 支持STUN/TURN |
| **RTP/RTCP** | ✅ 标准协议 |
| **codecs** | ✅ H.264、VP8、VP9、Opus、AAC |

#### 浏览器兼容性

| 浏览器 | 最低版本 | 备注 |
|--------|---------|------|
| Chrome | 80+ | 推荐最新版 |
| Firefox | 80+ | 支持良好 |
| Safari | 14+ | 需macOS 11+/iOS 14+ |
| Edge | 80+ | 基于Chromium |

#### 移动端兼容性

| 平台 | 最低版本 | 测试状态 |
|------|---------|---------|
| HarmonyOS | 4.1+ | ✅ 已测试 |
| Android | 5.0+ (API 21) | ✅ 已测试 |
| iOS | 12+ | ✅ 已测试 |

## 🐛 常见问题

### 1. 无法连接到服务器

**问题**: 点击 Connect 后一直显示 "Connecting..."

**解决方案**:
- 检查服务器地址是否正确（使用局域网IP而非 localhost）
- 确认服务器已启动：`./threaded_server`
- 检查防火墙设置
- 尝试 ping 服务器IP：`ping 192.168.x.x`

### 2. 看不到本地预览

**问题**: 权限已授予但看不到摄像头画面

**解决方案**:
- 确认 XComponent 已加载完成
- 检查日志中是否有 "Preview started successfully"
- 尝试重启应用
- 检查设备是否有多个摄像头

### 3. 浏览器看不到鸿蒙画面

**问题**: 鸿蒙能看到浏览器，但浏览器看不到鸿蒙

**解决方案**:
- 检查日志中是否有 "✅ Local video sender added successfully"
- 确认在 selectPeer 前已调用 `ensureLocalTracks()`
- 检查 transceivers 是否包含 `sender=true` 和 `track=true`
- 查看 SDP 是否包含 `m=audio` 和 `m=video`

### 4. 跨平台连接问题

**问题**: HarmonyOS 无法与 Android/iOS 建立连接

**解决方案**:
- 确保使用相同的信令服务器
- 检查 SDP codec 协商是否成功
- 确认 ICE 候选交换完成
- 检查网络 NAT 类型，可能需要配置 TURN 服务器

### 5. 视频卡顿或画质差

**问题**: 视频不流畅或画面模糊

**解决方案**:
- 检查网络带宽，降低分辨率或帧率
- 关闭其他占用带宽的应用
- 使用有线网络而非 WiFi
- 调整 WebRTCSetting 的参数

---

## 📊 性能优化

### 视频质量调整

```typescript
// 高质量（推荐用于 WiFi）
const highQuality = WebRTCSetting.Builder()
  .setWidth(1920)
  .setHeight(1080)
  .setFps(30)
  .build()

// 中等质量（推荐用于 4G）
const mediumQuality = WebRTCSetting.Builder()
  .setWidth(1280)
  .setHeight(720)
  .setFps(30)
  .build()

// 低质量（推荐用于弱网）
const lowQuality = WebRTCSetting.Builder()
  .setWidth(640)
  .setHeight(480)
  .setFps(15)
  .build()
```

### 带宽优化

- 根据网络状况动态调整视频质量
- 在网络差时可以降低分辨率或帧率
- 使用 `pauseLocalVideo()` 暂停视频以节省带宽

### CPU 优化

- 降低帧率可以减少 CPU 占用
- 减小分辨率可以降低编码压力
- 在不需要时暂停视频推流

---

## 📄 许可证

```
Copyright (C) 2025 sdnetwork

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

     http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
```

## 🤝 贡献

欢迎提交 Issue 和 Pull Request！

## 📧 联系方式

- 项目地址: [GitHub Repository]
- 问题反馈: [Issues]
- 邮箱:  [sdmobilestudio@outlook.com](mailto:sdmobilestudio@outlook.com)

---

**注意**: 本项目仅供学习和参考使用，请勿用于非法用途。使用本软件所产生的一切后果由使用者自行承担。
