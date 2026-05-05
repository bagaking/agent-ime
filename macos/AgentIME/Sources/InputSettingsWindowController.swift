import Cocoa

final class InputSettingsWindowController: NSWindowController {
    static let shared = InputSettingsWindowController()

    private let visibleLimitPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let densityPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let leftRightPagingButton = NSButton(
        checkboxWithTitle: "启用左右键和符号键翻页",
        target: nil,
        action: nil
    )
    private let promptCandidatesButton = NSButton(checkboxWithTitle: "显示 prompt 候选", target: nil, action: nil)
    private let usageHistoryButton = NSButton(checkboxWithTitle: "启用使用记忆", target: nil, action: nil)
    private let diagnosticsButton = NSButton(checkboxWithTitle: "启用诊断记录", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private var onSave: ((InputSettings) -> Void)?

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 306),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "AgentIME 设置"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildContent()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(settings: InputSettings, onSave: @escaping (InputSettings) -> Void) {
        self.onSave = onSave
        apply(settings)
        showWindow(nil)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildContent() {
        guard let contentView = window?.contentView else {
            return
        }

        visibleLimitPopUp.addItems(withTitles: (1...9).map(String.init))
        densityPopUp.addItem(withTitle: "紧凑")
        densityPopUp.addItem(withTitle: "舒适")

        let visibleLimitLabel = NSTextField(labelWithString: "候选数量")
        let densityLabel = NSTextField(labelWithString: "候选布局")
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingMiddle

        let saveButton = NSButton(title: "保存", target: self, action: #selector(saveSettings(_:)))
        saveButton.bezelStyle = .rounded
        let reloadButton = NSButton(title: "重新加载", target: self, action: #selector(reloadSettings(_:)))
        reloadButton.bezelStyle = .rounded
        let revealButton = NSButton(
            title: "显示配置文件",
            target: self,
            action: #selector(revealSettingsFile(_:))
        )
        revealButton.bezelStyle = .rounded

        [
            visibleLimitLabel,
            visibleLimitPopUp,
            densityLabel,
            densityPopUp,
            leftRightPagingButton,
            promptCandidatesButton,
            usageHistoryButton,
            diagnosticsButton,
            statusLabel,
            saveButton,
            reloadButton,
            revealButton,
        ].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview($0)
        }

        NSLayoutConstraint.activate([
            visibleLimitLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
            visibleLimitLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 28),
            visibleLimitPopUp.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
            visibleLimitPopUp.centerYAnchor.constraint(equalTo: visibleLimitLabel.centerYAnchor),
            visibleLimitPopUp.widthAnchor.constraint(equalToConstant: 110),

            densityLabel.leadingAnchor.constraint(equalTo: visibleLimitLabel.leadingAnchor),
            densityLabel.topAnchor.constraint(equalTo: visibleLimitLabel.bottomAnchor, constant: 24),
            densityPopUp.trailingAnchor.constraint(equalTo: visibleLimitPopUp.trailingAnchor),
            densityPopUp.centerYAnchor.constraint(equalTo: densityLabel.centerYAnchor),
            densityPopUp.widthAnchor.constraint(equalTo: visibleLimitPopUp.widthAnchor),

            leftRightPagingButton.leadingAnchor.constraint(equalTo: visibleLimitLabel.leadingAnchor),
            leftRightPagingButton.topAnchor.constraint(equalTo: densityLabel.bottomAnchor, constant: 24),
            promptCandidatesButton.leadingAnchor.constraint(equalTo: visibleLimitLabel.leadingAnchor),
            promptCandidatesButton.topAnchor.constraint(equalTo: leftRightPagingButton.bottomAnchor, constant: 12),
            usageHistoryButton.leadingAnchor.constraint(equalTo: visibleLimitLabel.leadingAnchor),
            usageHistoryButton.topAnchor.constraint(equalTo: promptCandidatesButton.bottomAnchor, constant: 12),
            diagnosticsButton.leadingAnchor.constraint(equalTo: visibleLimitLabel.leadingAnchor),
            diagnosticsButton.topAnchor.constraint(equalTo: usageHistoryButton.bottomAnchor, constant: 12),

            statusLabel.leadingAnchor.constraint(equalTo: visibleLimitLabel.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
            statusLabel.bottomAnchor.constraint(equalTo: saveButton.topAnchor, constant: -14),

            revealButton.leadingAnchor.constraint(equalTo: visibleLimitLabel.leadingAnchor),
            revealButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -22),
            reloadButton.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -10),
            reloadButton.centerYAnchor.constraint(equalTo: saveButton.centerYAnchor),
            saveButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
            saveButton.bottomAnchor.constraint(equalTo: revealButton.bottomAnchor),
            saveButton.widthAnchor.constraint(equalToConstant: 78),
        ])
    }

    private func apply(_ settings: InputSettings) {
        visibleLimitPopUp.selectItem(withTitle: String(settings.visibleCandidateLimit))
        densityPopUp.selectItem(at: settings.candidateLayoutDensity == .compact ? 0 : 1)
        leftRightPagingButton.state = settings.leftRightPagingEnabled ? .on : .off
        promptCandidatesButton.state = settings.promptCandidatesEnabled ? .on : .off
        usageHistoryButton.state = settings.usageHistoryEnabled ? .on : .off
        diagnosticsButton.state = settings.diagnosticsEnabled ? .on : .off
        updateStatus()
    }

    private func currentSettings() -> InputSettings {
        InputSettings(
            visibleCandidateLimit: Int(visibleLimitPopUp.titleOfSelectedItem ?? "9") ?? 9,
            candidateLayoutDensity: densityPopUp.indexOfSelectedItem == 0 ? .compact : .comfortable,
            leftRightPagingEnabled: leftRightPagingButton.state == .on,
            promptCandidatesEnabled: promptCandidatesButton.state == .on,
            usageHistoryEnabled: usageHistoryButton.state == .on,
            diagnosticsEnabled: diagnosticsButton.state == .on
        )
    }

    private func updateStatus(_ text: String? = nil) {
        if let text {
            statusLabel.stringValue = text
            return
        }

        statusLabel.stringValue = InputSettings.userSettingsURL?.path ?? "未找到用户配置目录"
    }

    @objc private func saveSettings(_ sender: Any?) {
        let settings = currentSettings()
        do {
            try settings.saveUserSettings()
            onSave?(settings)
            updateStatus("已保存: \(InputSettings.userSettingsURL?.path ?? "")")
        } catch {
            updateStatus("保存失败: \(error.localizedDescription)")
            NSSound.beep()
        }
    }

    @objc private func reloadSettings(_ sender: Any?) {
        apply(InputSettings.loadDefault())
    }

    @objc private func revealSettingsFile(_ sender: Any?) {
        guard let url = InputSettings.userSettingsURL else {
            NSSound.beep()
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
