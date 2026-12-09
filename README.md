# WAiNK

English · [简体中文](README.zh-CN.md)

![](https://cdn.thetab.com/uploads/2026/11/claudias-canva-chaos-viii-19-940x480.png)

WAiNK is a personal iPhone toy inspired by the WAiNK app in **Grand Theft Auto VI**. Point the rear camera at a car and hold the scan button for one seconds. The result can show the make, model, generation, estimated paint color and game-style performance ratings. Release early to cancel.

Switch to **Landmarks** to identify 41 landmarks across Asia, Europe and North America. Tap the supported-landmarks count to browse by name or city. A successful scan shows the landmark’s name, city and a one-sentence introduction.

WAiNK runs only on iPhone with **iOS 17 or later**. The interface supports English and Simplified Chinese. Choose the app’s language in iOS Settings.

## Build and install on your iPhone

1. On a Mac, install an Xcode version that supports your iPhone’s iOS version. Add your Apple Account in Xcode settings so it can sign the app.
2. Clone the repository and open the included project. The models and data are already bundled.

   ```sh
   git clone https://github.com/yiding7/WAiNK.git
   cd WAiNK
   open WAiNK.xcodeproj
   ```

3. Connect and unlock your iPhone. Trust the Mac if prompted. If Xcode requests Developer Mode, enable it under **Settings → Privacy & Security → Developer Mode** on the phone and follow the restart prompts.
4. In Xcode, select the **WAiNK** project, then the **WAiNK** app target. Under **Signing & Capabilities**, enable **Automatically manage signing** and choose your team. If the bundle identifier is unavailable to your team, change it to a unique identifier.
5. Select the **WAiNK** scheme and your physical iPhone as the run destination. Press **⌘R** to build, install and launch. Allow camera access on first launch. After installation you can disconnect the phone and scan in airplane mode.

## How it works

- **Camera and interface.** SwiftUI presents the scanner and history. AVFoundation supplies the camera frame. Core ML and Apple Vision run recognition on the device.
- **Vehicles.** YOLO11n locates the car nearest the crosshair. AutoVision classifies its appearance, and Vision reads badges against a bundled brand and model dictionary. Game-style scores for speed, acceleration, road handling, off-road handling and strength come from a local ratings table.
- **Landmarks.** A Google Landmarks image encoder converted to Core ML compares the target and a wider view against bundled reference features. Text recognition can also match a landmark’s name.

## Privacy

Scanning works entirely offline, including on first launch. WAiNK collects no user data and uses no backend, API keys or analytics. Camera images are processed in memory. Only successful results and their timestamps are saved in the app’s local history on your iPhone.

## Personal use

This project is for personal use only. It can misidentify vehicles and landmarks. Vehicle specifications, estimated performance and scores can be wrong and are unreliable for real-world decisions. And no, it cannot copy car keys.

WAiNK is an unofficial fan project with no affiliation with Take-Two Interactive or Rockstar Games. Third-party models and reference materials retain their respective licenses. [Model licenses and image credits](App/Resources)
