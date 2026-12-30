import Network
import UIKit

/// Enters what Mobile Dive sends, in any language. It has no letters of its
/// own, so there is a button to the next keyboard.
@objc(KeyboardViewController)
final class KeyboardViewController: UIInputViewController {
    private let status = UILabel()
    private var wire: NWConnection?
    private var buffer = Data()
    private var beat: Timer?
    private var shows = false

    override func viewDidLoad() {
        super.viewDidLoad()
        status.font = .preferredFont(forTextStyle: .footnote)
        status.textColor = .secondaryLabel
        status.textAlignment = .center
        status.numberOfLines = 2
        let next = button("다른 키보드", "globe")
        next.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        let space = button("띄어쓰기", nil)
        space.addAction(UIAction { [weak self] _ in self?.textDocumentProxy.insertText(" ") }, for: .touchUpInside)
        let erase = button(nil, "delete.left")
        erase.accessibilityLabel = "지우기"
        erase.addAction(UIAction { [weak self] _ in self?.textDocumentProxy.deleteBackward() }, for: .touchUpInside)
        let enter = button(nil, "return")
        enter.accessibilityLabel = "줄바꿈"
        enter.addAction(UIAction { [weak self] _ in self?.textDocumentProxy.insertText("\n") }, for: .touchUpInside)
        let row = UIStackView(arrangedSubviews: [next, space, erase, enter])
        row.spacing = 6
        row.distribution = .fillProportionally
        let all = UIStackView(arrangedSubviews: [status, row])
        all.axis = .vertical
        all.spacing = 8
        all.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(all)
        let height = view.heightAnchor.constraint(equalToConstant: 110)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            height,
            row.heightAnchor.constraint(equalToConstant: 44),
            all.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            all.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            all.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        tell(false)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        shows = true
        connect()
        beat?.invalidate()
        beat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        shows = false
        beat?.invalidate()
        beat = nil
        wire?.cancel()
        wire = nil
        tell(false)
    }

    private func button(_ title: String?, _ symbol: String?) -> UIButton {
        var look = UIButton.Configuration.gray()
        look.title = title
        look.image = symbol.flatMap { UIImage(systemName: $0) }
        look.imagePadding = 5
        look.baseForegroundColor = .label
        return UIButton(configuration: look)
    }
    private func tell(_ ready: Bool) {
        status.text = !hasFullAccess ? "설정 > 일반 > 키보드에서 Mobile Dive의 전체 접근 허용을 켜 주세요"
            : ready ? "Mobile Dive가 입력할 준비가 됐어요" : "Mobile Dive 통화 중에만 입력해요"
    }

    private func tick() {
        guard shows else { return }
        if wire == nil { connect() } else if wire?.state == .ready { send(["beat": true]) }
    }
    private func connect() {
        guard shows, hasFullAccess, wire == nil else { return }
        let made = NWConnection(host: .ipv4(.loopback), port: 47892, using: .tcp)
        wire = made
        buffer = Data()
        made.stateUpdateHandler = { [weak self, weak made] state in
            MainActor.assumeIsolated {
                guard let self, let made, self.wire === made else { return }
                switch state {
                case .ready:
                    self.send(["hello": true])
                    self.tell(true)
                    self.read(made)
                case .waiting, .failed, .cancelled: self.lose(made)
                default: break
                }
            }
        }
        made.start(queue: .main)
    }
    private func lose(_ old: NWConnection) {
        guard wire === old else { return }
        wire = nil
        old.cancel()
        tell(false)
    }
    private func send(_ body: [String: Any]) {
        guard var line = try? JSONSerialization.data(withJSONObject: body) else { return }
        line.append(10)
        wire?.send(content: line, completion: .contentProcessed { _ in })
    }
    private func read(_ from: NWConnection) {
        from.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self, weak from] data, _, ended, error in
            MainActor.assumeIsolated {
                guard let self, let from, self.wire === from else { return }
                self.buffer.append(data ?? Data())
                while let end = self.buffer.firstIndex(of: 10) {
                    let line = Data(self.buffer[self.buffer.startIndex..<end])
                    self.buffer = Data(self.buffer[self.buffer.index(after: end)...])
                    guard let body = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                          let id = body["id"] as? String, let text = body["text"] as? String else { continue }
                    self.textDocumentProxy.insertText(text)
                    self.send(["done": id])
                }
                if ended || error != nil { self.lose(from) } else { self.read(from) }
            }
        }
    }
}
