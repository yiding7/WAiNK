# AI 爽窥

[English](README.md) · 简体中文

![](https://cdn.thetab.com/uploads/2026/11/claudias-canva-chaos-viii-19-940x480.png)

AI 爽窥 (WAiNK) 是一款模仿 GTA6 的 iPhone 小玩具。用后置相机对准一辆车，按住扫描键 1 秒，即可查看识别出的品牌、车系、代际、估算车色和游戏风格的性能评分。提前松手即可取消。

切换到 **地标**，可以识别亚洲、欧洲和北美的 41 处地标。点已收录地标的数量，可按名称或城市查看目录。扫描成功后会显示地标名称、所在城市和一句介绍。

仅支持运行 **iOS 17 或更高版本**的 iPhone。界面文本只支持英文和简体中文，可在 iOS 系统设置里切换应用语言。

## 编译并安装到 iPhone

1. 在 Mac 上安装支持你手机当前 iOS 版本的 Xcode。在 Xcode 设置中添加 Apple 账户，以便为应用签名。
2. 克隆仓库并打开随附的工程。模型和数据均已内置。

   ```sh
   git clone https://github.com/yiding7/WAiNK.git
   cd WAiNK
   open WAiNK.xcodeproj
   ```

3. 连接并解锁 iPhone，按提示信任这台 Mac。如果 Xcode 提示需要开发者模式，请在手机的 **设置 → 隐私与安全性 → 开发者模式** 中开启，并按提示重启。
4. 在 Xcode 中选择 **WAiNK** 工程，再选择 **WAiNK** 应用 target。打开 **Signing & Capabilities**，勾选 **Automatically manage signing**，并选择自己的开发团队。如果该团队无法使用当前 Bundle Identifier，请改为唯一的标识符。
5. 选择 **WAiNK** scheme，将运行目标设为自己的 iPhone。按 **⌘R** 编译、安装并启动。首次打开时允许访问相机。安装完成后即可断开连接，在飞行模式下扫描。

## 技术实现

- **相机与界面：** SwiftUI 显示扫描界面和历史记录，AVFoundation 提供相机画面，Core ML 和 Apple Vision 在设备上执行识别。
- **车辆：** YOLO11n 定位准星附近的车辆，AutoVision 识别车身外观，Vision 读取尾标并匹配内置的品牌和车系词表。速度、加速、公路操控、越野操控和车体强度这五项游戏评分来自本地评分表。
- **地标：** 转换为 Core ML 的 Google Landmarks 图像编码器将准星内的目标和较大范围的画面与内置参考特征比对。文字识别也可以匹配地标名称。

## 隐私

扫描完全离线，首次启动也可以使用。不采集任何用户数据，无需后端或 API Key，也不使用分析统计服务。相机画面只在内存中处理。只有成功的识别结果和扫描时间会保存在 iPhone 的应用本地历史记录中。

## 仅限个人使用

本项目仅供个人娱乐。车辆和地标都可能识别错误，车辆参数、性能估算和评分也可能有误，不能作为现实决策的可靠依据。当然也不能复制车钥匙。

WAiNK 是非官方爱好者项目，与 Take-Two Interactive 和 Rockstar Games 无关。第三方模型和参考素材保留各自的许可。[模型许可和图片署名](App/Resources)
