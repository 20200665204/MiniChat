// SPDX-License-Identifier: GPL-3.0
import AVFoundation
import UIKit

@MainActor
final class AntigravityQRScannerViewController: UIViewController {
    var onPairURL: ((URL) -> Void)?

    private let captureSession = AVCaptureSession()
    private let metadataQueue = DispatchQueue(label: "io.github.minichat.focus.qr")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var captureDevice: AVCaptureDevice?
    private var didConfigureSession = false
    private var didDeliverResult = false

    private let previewContainer = UIView()
    private let viewfinder = UIView()
    private let hintLabel = UILabel()
    private let statusLabel = UILabel()
    private let torchButton = UIButton(type: .system)
    private let pasteButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureUI()
        checkCameraPermissionAndStart()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = previewContainer.bounds
        updateVideoOrientation()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.previewLayer?.frame = self?.previewContainer.bounds ?? .zero
            self?.updateVideoOrientation()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopCapture()
    }

    private func configureUI() {
        let safe = view.safeAreaLayoutGuide

        previewContainer.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.backgroundColor = .black
        view.addSubview(previewContainer)

        let closeButton = makeOverlayButton(symbol: "xmark", label: "关闭扫码") { [weak self] in
            self?.dismiss(animated: true)
        }
        torchButton.translatesAutoresizingMaskIntoConstraints = false
        var torchCfg = UIButton.Configuration.filled()
        torchCfg.image = UIImage(systemName: "flashlight.off.fill")
        torchCfg.cornerStyle = .capsule
        torchCfg.baseBackgroundColor = UIColor.black.withAlphaComponent(0.55)
        torchCfg.baseForegroundColor = .white
        torchButton.configuration = torchCfg
        torchButton.accessibilityLabel = "开关补光灯"
        torchButton.isHidden = true
        torchButton.addAction(UIAction { [weak self] _ in self?.toggleTorch() }, for: .touchUpInside)

        viewfinder.translatesAutoresizingMaskIntoConstraints = false
        viewfinder.backgroundColor = .clear
        viewfinder.layer.borderColor = UIColor.white.withAlphaComponent(0.85).cgColor
        viewfinder.layer.borderWidth = 2
        viewfinder.layer.cornerRadius = 20
        viewfinder.isUserInteractionEnabled = false

        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.text = "扫描桌面端 Antigravity 设置 → Environments → Remote Control 二维码"
        hintLabel.textColor = .white
        hintLabel.font = .preferredFont(forTextStyle: .subheadline)
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true

        var pasteCfg = UIButton.Configuration.filled()
        pasteCfg.title = "从剪贴板粘贴配对链接"
        pasteCfg.image = UIImage(systemName: "doc.on.clipboard")
        pasteCfg.imagePadding = 8
        pasteCfg.cornerStyle = .capsule
        pasteCfg.baseBackgroundColor = UIColor.white.withAlphaComponent(0.18)
        pasteCfg.baseForegroundColor = .white
        pasteButton.configuration = pasteCfg
        pasteButton.translatesAutoresizingMaskIntoConstraints = false
        pasteButton.addAction(UIAction { [weak self] _ in self?.pastePairingLink() }, for: .touchUpInside)

        let manualButton = UIButton(type: .system)
        var manualCfg = UIButton.Configuration.plain()
        manualCfg.title = "手动输入 /r/ 链接"
        manualCfg.baseForegroundColor = UIColor.white.withAlphaComponent(0.85)
        manualButton.configuration = manualCfg
        manualButton.translatesAutoresizingMaskIntoConstraints = false
        manualButton.addAction(UIAction { [weak self] _ in self?.promptManualLink() }, for: .touchUpInside)

        for child in [closeButton, torchButton, viewfinder, hintLabel, statusLabel, pasteButton, manualButton] {
            view.addSubview(child)
        }

        let boxWidth = viewfinder.widthAnchor.constraint(equalToConstant: 240)
        boxWidth.priority = .defaultHigh

        NSLayoutConstraint.activate([
            previewContainer.topAnchor.constraint(equalTo: view.topAnchor),
            previewContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            previewContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            previewContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            closeButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            closeButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),

            torchButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            torchButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            torchButton.widthAnchor.constraint(equalToConstant: 44),
            torchButton.heightAnchor.constraint(equalToConstant: 44),

            viewfinder.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            viewfinder.centerYAnchor.constraint(equalTo: safe.centerYAnchor, constant: -28),
            boxWidth,
            viewfinder.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, multiplier: 0.68),
            viewfinder.widthAnchor.constraint(lessThanOrEqualTo: safe.heightAnchor, multiplier: 0.48),
            viewfinder.heightAnchor.constraint(equalTo: viewfinder.widthAnchor),

            hintLabel.topAnchor.constraint(equalTo: viewfinder.bottomAnchor, constant: 18),
            hintLabel.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
            hintLabel.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),

            statusLabel.topAnchor.constraint(equalTo: hintLabel.bottomAnchor, constant: 8),
            statusLabel.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),

            manualButton.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12),
            manualButton.centerXAnchor.constraint(equalTo: safe.centerXAnchor),

            pasteButton.bottomAnchor.constraint(equalTo: manualButton.topAnchor, constant: -8),
            pasteButton.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            pasteButton.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 20),
            pasteButton.trailingAnchor.constraint(lessThanOrEqualTo: safe.trailingAnchor, constant: -20),
        ])
    }

    private func makeOverlayButton(symbol: String, label: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        var cfg = UIButton.Configuration.filled()
        cfg.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
        cfg.cornerStyle = .capsule
        cfg.baseBackgroundColor = UIColor.black.withAlphaComponent(0.55)
        cfg.baseForegroundColor = .white
        button.configuration = cfg
        button.accessibilityLabel = label
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func checkCameraPermissionAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startCaptureIfNeeded()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if granted {
                        self.startCaptureIfNeeded()
                    } else {
                        self.showStatus("未获得相机权限，可使用下方「从剪贴板粘贴配对链接」。")
                    }
                }
            }
        default:
            showStatus("相机权限已关闭，可在系统设置开启，或直接粘贴配对链接。")
        }
    }

    private func startCaptureIfNeeded() {
        guard !didConfigureSession else {
            let session = captureSession
            metadataQueue.async {
                if !session.isRunning { session.startRunning() }
            }
            return
        }
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              captureSession.canAddInput(input) else {
            showStatus("当前设备无法启用后置相机，请使用下方粘贴配对链接。")
            return
        }

        captureDevice = device
        torchButton.isHidden = !device.hasTorch

        let output = AVCaptureMetadataOutput()
        guard captureSession.canAddOutput(output) else {
            showStatus("无法初始化二维码识别，请使用下方粘贴配对链接。")
            return
        }

        captureSession.beginConfiguration()
        captureSession.addInput(input)
        captureSession.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: metadataQueue)
        if output.availableMetadataObjectTypes.contains(.qr) {
            output.metadataObjectTypes = [.qr]
        }
        captureSession.commitConfiguration()

        let layer = AVCaptureVideoPreviewLayer(session: captureSession)
        layer.videoGravity = .resizeAspectFill
        layer.frame = previewContainer.bounds
        previewContainer.layer.addSublayer(layer)
        previewLayer = layer
        didConfigureSession = true
        updateVideoOrientation()

        let session = captureSession
        metadataQueue.async {
            session.startRunning()
        }
    }

    private func stopCapture() {
        if let device = captureDevice, device.hasTorch, device.torchMode == .on {
            try? device.lockForConfiguration()
            device.torchMode = .off
            device.unlockForConfiguration()
        }
        let session = captureSession
        metadataQueue.async {
            if session.isRunning { session.stopRunning() }
        }
    }

    private func updateVideoOrientation() {
        guard let connection = previewLayer?.connection,
              connection.isVideoOrientationSupported,
              let orientation = view.window?.windowScene?.interfaceOrientation else {
            return
        }
        switch orientation {
        case .portrait: connection.videoOrientation = .portrait
        case .portraitUpsideDown: connection.videoOrientation = .portraitUpsideDown
        case .landscapeLeft: connection.videoOrientation = .landscapeLeft
        case .landscapeRight: connection.videoOrientation = .landscapeRight
        default: break
        }
    }

    private func toggleTorch() {
        guard let device = captureDevice, device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            let nextOn = device.torchMode != .on
            device.torchMode = nextOn ? .on : .off
            device.unlockForConfiguration()
            var cfg = torchButton.configuration
            cfg?.image = UIImage(systemName: nextOn ? "flashlight.on.fill" : "flashlight.off.fill")
            torchButton.configuration = cfg
        } catch {
            showStatus("无法切换补光灯。")
        }
    }

    private func pastePairingLink() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            showStatus("剪贴板为空。请先在桌面端复制 Remote Control 链接。")
            return
        }
        handleScannedText(text, source: "剪贴板")
    }

    private func promptManualLink() {
        let alert = UIAlertController(
            title: "输入 Antigravity 配对链接",
            message: "支持 antigravity.google.com/r/... 或终端输出的整段配对文本。",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "https://antigravity.google.com/r/..."
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "连接", style: .default) { [weak self] _ in
            let raw = alert.textFields?.first?.text ?? ""
            self?.handleScannedText(raw, source: "输入")
        })
        present(alert, animated: true)
    }

    private func handleScannedText(_ raw: String, source: String) {
        guard !didDeliverResult else { return }
        guard let url = AntigravityPairingLink.extract(from: raw) else {
            showStatus("\(source)内容不是有效的 Antigravity 链接（需为 antigravity.google.com）。")
            return
        }
        didDeliverResult = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        stopCapture()
        let callback = onPairURL
        dismiss(animated: true) {
            callback?(url)
        }
    }

    private func showStatus(_ message: String) {
        statusLabel.text = message
        statusLabel.isHidden = false
    }
}

extension AntigravityQRScannerViewController: AVCaptureMetadataOutputObjectsDelegate {
    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let readable = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              readable.type == .qr,
              let value = readable.stringValue,
              !value.isEmpty else {
            return
        }
        Task { @MainActor [weak self] in
            self?.handleScannedText(value, source: "二维码")
        }
    }
}
