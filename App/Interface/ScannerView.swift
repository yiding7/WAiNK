import SwiftUI
import AVFoundation

struct ScannerView: View {
    @StateObject private var scanner = Scanner()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingPlaces = false
    @State private var places: [Landmark] = []
    @State private var showingHistory = false
    @State private var viewport = CGSize.zero
    @GestureState private var touching = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image("ScannerBadge").resizable().scaledToFit().frame(width: 38, height: 38)
                    .accessibilityHidden(true)
                Text("AI 爽窥").font(.system(size: 23, weight: .heavy))
                Spacer()
                Button {
                    scanner.dismissScan()
                    showingHistory = true
                } label: {
                    Image(systemName: "clock.arrow.circlepath").frame(width: 44, height: 44)
                }.accessibilityLabel("扫描历史")
                Button(action: scanner.toggleSound) {
                    Image(systemName: scanner.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 44, height: 44)
                        .overlay(Circle().stroke(.white.opacity(0.17)))
                }.accessibilityLabel(Text(localized(scanner.muted ? "开启扫描音效" : "关闭扫描音效")))
            }.padding(.horizontal, 22).padding(.vertical, 10)

            Picker("扫描类型", selection: Binding(get: { scanner.mode }, set: scanner.setMode)) {
                Label("车辆", systemImage: "car").tag(ScanMode.vehicle)
                Label("地标", systemImage: "mappin").tag(ScanMode.landmark)
            }
            .pickerStyle(.segmented).padding(.horizontal, 22).padding(.bottom, 8)

            GeometryReader { g in
                let geometry = ViewfinderGeometry(size: g.size)
                ZStack {
                    ScannerTheme.midnight
                    CameraPreview(session: scanner.camera.session)
                    if let frame = scanner.frozen {
                        Image(decorative: frame, scale: 1).resizable().scaledToFill()
                            .frame(width: g.size.width, height: g.size.height).clipped()
                    }
                    LinearGradient(colors: [.black.opacity(0.30), .clear, .clear, .black.opacity(0.36)], startPoint: .top, endPoint: .bottom)
                    if isCameraAvailable {
                        reticle(geometry)
                    } else {
                        cameraMessage
                    }
                }
                .clipped()
                .overlay(alignment: .bottomTrailing) {
                    if let notice = scanner.notice { noticeOverlay(notice).padding(16) }
                }
                .onChange(of: g.size, initial: true) { _, newValue in viewport = newValue }
            }
            .overlay(Rectangle().strokeBorder(.white.opacity(0.13), lineWidth: 1))
            .padding(.horizontal, 10)

            controls.padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 14)
        }
        .foregroundStyle(.white).background(ScannerTheme.skyline.ignoresSafeArea())
        .sheet(isPresented: $showingPlaces) { LandmarkCatalogView(places: places) }
        .onAppear {
            if places.isEmpty, let resources = Bundle.main.resourceURL {
                places = (try? loadJSON("landmarks", in: resources)) ?? []
            }
        }
        .sheet(isPresented: $showingHistory) { ScanHistoryView(history: scanner.history) }
        .onChange(of: scenePhase, initial: true) { _, next in
            if next == .active { scanner.activate() }
            else { scanner.deactivate() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification, object: scanner.camera.session)) { _ in
            scanner.interrupted()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.interruptionEndedNotification, object: scanner.camera.session)) { _ in
            if scenePhase == .active { scanner.activate() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification, object: scanner.camera.session)) { _ in
            scanner.interrupted()
        }
    }

    private var isCameraAvailable: Bool {
        switch scanner.phase {
        case .denied, .unavailable, .starting: return false
        default: return true
        }
    }

    @ViewBuilder private func noticeOverlay(_ notice: ScanNotice) -> some View {
        switch notice {
        case .vehicle(let result):
            ViewThatFits(in: .vertical) {
                VehicleResultCard(result: result).fixedSize(horizontal: false, vertical: true)
                ScrollView { VehicleResultCard(result: result).frame(maxWidth: .infinity, alignment: .trailing) }
            }
        case .landmark(let place):
            ViewThatFits(in: .vertical) {
                LandmarkCard(place: place).fixedSize(horizontal: false, vertical: true)
                ScrollView { LandmarkCard(place: place) }
            }
        case .toast(let message):
            Text(message)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(ScannerTheme.midnight.opacity(0.94), in: RoundedRectangle(cornerRadius: 14))
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
                .onAppear { UIAccessibility.post(notification: .announcement, argument: message) }
        }
    }

    @ViewBuilder private var cameraMessage: some View {
        switch scanner.phase {
        case .denied:
            ContentUnavailableView {
                Label("需要相机权限", systemImage: "camera")
            } description: { Text("允许访问相机以扫描车辆和地标。") } actions: {
                Button("前往设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }.buttonStyle(.bordered).tint(ScannerTheme.rose)
            }
        case .unavailable:
            ContentUnavailableView {
                Label("相机暂不可用", systemImage: "camera.aperture")
            } description: { Text("请在配有后置相机的 iPhone 上重试。") } actions: {
                Button("重试", action: scanner.activate).buttonStyle(.bordered).tint(ScannerTheme.rose)
            }
        default: ProgressView("正在打开相机").tint(ScannerTheme.rose)
        }
    }

    private func reticle(_ geometry: ViewfinderGeometry) -> some View {
        let side = geometry.target.width
        let scanning = scanner.phase == .charging
        return ZStack {
            FinderCorners().stroke(.black.opacity(0.62), lineWidth: 4)
            FinderCorners().stroke(ScannerTheme.rose, lineWidth: 2)
            if scanning {
                Rectangle().fill(ScannerTheme.rose.opacity(0.65)).frame(height: 1)
                    .shadow(color: ScannerTheme.rose, radius: 4)
            } else if scanner.phase == .ready {
                Image(systemName: "plus").font(.system(size: 13, weight: .light)).shadow(radius: 2)
            }
        }
        .frame(width: side, height: side)
        // At lock, the marks coincide exactly with the sampled crop.
        .scaleEffect(scanner.phase == .ready && !reduceMotion ? 1.04 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: scanning ? 0.8 : 0.16), value: scanner.phase)
        .accessibilityHidden(true)
    }

    private var controls: some View {
        let geometry = ViewfinderGeometry(size: viewport)
        let enabled = scanner.phase == .ready || scanner.phase == .charging
        return VStack(alignment: .leading, spacing: 13) {
            if scanner.mode == .landmark && instruction == nil && !places.isEmpty {
                Button { showingPlaces = true } label: {
                    HStack(spacing: 5) {
                        Text("已收录 \(places.count) 处地标")
                        Image(systemName: "chevron.right").font(.caption2)
                    }
                }.font(.subheadline.weight(.medium)).foregroundStyle(ScannerTheme.mist)
            } else {
                Text(instruction.map(localized) ?? " ").font(.subheadline.weight(.medium)).foregroundStyle(ScannerTheme.mist)
                    .accessibilityHidden(instruction == nil)
            }
            controlLabel(scanner.phase == .charging ? "正在锁定" : scanner.phase == .reading ? "正在识别" : "按住扫描",
                         symbol: "viewfinder")
                .opacity(enabled || scanner.phase == .reading ? 1 : 0.35)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($touching) { _, isDown, _ in isDown = true })
                .onChange(of: touching) { _, isDown in
                    if isDown { scanner.press(geometry) } else { scanner.release(geometry) }
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("轻点两下开始扫描")
                .accessibilityAction { if enabled { scanner.accessibleScan(geometry) } }
        }
    }

    private var instruction: String? {
        switch scanner.phase {
        case .charging: return "提前松手即可取消"
        case .reading: return "画面已锁定，可以放下手机"
        default: return nil
        }
    }

    private func controlLabel(_ text: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title3.weight(.bold))
            Text(localized(text)).font(.headline)
        }
        .foregroundStyle(ScannerTheme.midnight).frame(maxWidth: .infinity).frame(height: 53)
        .background(ScannerTheme.signal, in: RoundedRectangle(cornerRadius: 13))
    }
}

private struct FinderCorners: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let arm = min(23, rect.width * 0.1)
        for x in [rect.minX, rect.maxX] {
            for y in [rect.minY, rect.maxY] {
                p.move(to: CGPoint(x: x + (x == rect.minX ? arm : -arm), y: y))
                p.addLine(to: CGPoint(x: x, y: y))
                p.addLine(to: CGPoint(x: x, y: y + (y == rect.minY ? arm : -arm)))
            }
        }
        return p
    }
}
